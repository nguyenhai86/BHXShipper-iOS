import Foundation
import UIKit

struct SyncSummary {
    var syncedCashiers: Int = 0
    var syncedCustomers: Int = 0
    var syncedCustomerPhotos: Int = 0
    var syncedBatches: Int = 0
    var syncedOrders: Int = 0
    var syncedPromises: Int = 0
    var syncedInterests: Int = 0
    var deletedRecords: Int = 0
    var failedCount: Int = 0
    var errorMessage: String? = nil

    var totalSynced: Int {
        syncedCashiers + syncedCustomers + syncedCustomerPhotos + syncedBatches + syncedOrders + syncedPromises + syncedInterests + deletedRecords
    }
}

struct PullSummary {
    var restoredCashiers: Int = 0
    var restoredCustomers: Int = 0
    var restoredCustomerPhotos: Int = 0
    var restoredBatches: Int = 0
    var restoredOrders: Int = 0
    var restoredPromises: Int = 0
    var restoredInterests: Int = 0
    var skippedLocalNewer: Int = 0
    var errorMessage: String? = nil

    var totalRestored: Int {
        restoredCashiers + restoredCustomers + restoredCustomerPhotos + restoredBatches + restoredOrders + restoredPromises + restoredInterests
    }
}

/// Đồng bộ 2 chiều đầy đủ cả 5 bảng SQLite <-> Supabase PostgreSQL theo đúng thứ tự phụ thuộc Khóa ngoại:
/// - DELETE (Con -> Cha): orders -> handover_batches -> customer_photos -> customers -> cashiers
/// - PUSH UPSERT (Cha -> Con): cashiers -> customers -> customer_photos -> handover_batches -> orders
/// - PULL RESTORE (Cha -> Con): cashiers -> customers -> customer_photos -> handover_batches -> orders
final class SupabaseSyncService {
    static let shared = SupabaseSyncService()

    private init() {}

    /// Chuẩn hóa Project URL (loại bỏ path thừa tránh lỗi PGRST125)
    private func normalizedBaseURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let withScheme = trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")
            ? trimmed
            : "https://\(trimmed)"
        if let comp = URLComponents(string: withScheme),
           let scheme = comp.scheme,
           let host = comp.host, !host.isEmpty {
            let portPart = comp.port.map { ":\($0)" } ?? ""
            return "\(scheme)://\(host)\(portPart)"
        }
        return withScheme.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    /// Hỗ trợ chuẩn Supabase Publishable Key mới (`sb_publishable_...` — chỉ gửi `apikey`, KHÔNG gửi `Bearer`) lẫn Legacy JWT (`eyJ...`)
    private func applyAuthHeaders(to request: inout URLRequest, apiKey: String) {
        request.setValue(apiKey, forHTTPHeaderField: "apikey")
        if apiKey.hasPrefix("eyJ") {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
    }

    // MARK: - 1. PUSH ALL PENDING (5 Tables + Pending Deletions in Strict FK Order)

    func syncAllPending(settings: AppSettings) async -> SyncSummary {
        var summary = SyncSummary()
        guard settings.isSupabaseConfigured else {
            summary.errorMessage = "Chưa bật hoặc chưa cấu hình Supabase."
            return summary
        }

        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()

        // BƯỚC 1: Xóa bản ghi trên Cloud theo thứ tự CON -> CHA (tránh vi phạm FK!)
        let deleteOrder = ["customer_interests", "customer_promises", "orders", "handover_batches", "customer_photos", "customers", "cashiers"]
        let pendingDeletes = DatabaseManager.shared.fetchPendingDeletions()
            .sorted { a, b in
                let ia = deleteOrder.firstIndex(of: a.tableName) ?? 0
                let ib = deleteOrder.firstIndex(of: b.tableName) ?? 0
                return ia < ib
            }
        for del in pendingDeletes {
            do {
                try await deleteRemoteRow(table: del.tableName, id: del.recordId, baseURL: baseURL, apiKey: apiKey)
                DatabaseManager.shared.removePendingDeletion(table: del.tableName, recordId: del.recordId)
                summary.deletedRecords += 1
            } catch {
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        // BƯỚC 2: Đẩy `cashiers` (Bảng cha cho handover_batches & orders)
        for var cashier in DatabaseManager.shared.fetchPendingSyncCashiers() {
            do {
                try await upsertCashierRow(cashier, baseURL: baseURL, apiKey: apiKey)
                cashier.syncStatus = .synced
                DatabaseManager.shared.upsertCashier(cashier)
                summary.syncedCashiers += 1
            } catch {
                cashier.syncStatus = .failed
                DatabaseManager.shared.upsertCashier(cashier)
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        // BƯỚC 3: Đẩy `customers` (Bảng cha cho customer_photos & orders qua FK phone/id)
        for var customer in DatabaseManager.shared.fetchPendingSyncCustomers() {
            do {
                try await upsertCustomerRow(customer, baseURL: baseURL, apiKey: apiKey)
                customer.syncStatus = .synced
                DatabaseManager.shared.upsertCustomer(customer)
                summary.syncedCustomers += 1
            } catch {
                customer.syncStatus = .failed
                DatabaseManager.shared.upsertCustomer(customer)
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        // Cache đọc nhanh bảng Cha cục bộ để tự động phục hồi (self-heal) nếu Supabase vừa reset / thiếu bản ghi Cha (lỗi FK 23503)
        let allLocalCashiers = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCashiers().map { ($0.id, $0) })
        let allLocalCustomersById = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCustomers().map { ($0.id, $0) })
        let allLocalCustomersByPhone = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCustomers().compactMap { c -> (String, Customer)? in
            let p = c.normalizedPhone
            return p.isEmpty ? nil : (p, c)
        })
        let allLocalBatches = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllHandoverBatches().map { ($0.id, $0) })

        // BƯỚC 4: Đẩy `customer_photos` (+ upload ảnh nhà vào bucket `house-photos`)
        for var photo in DatabaseManager.shared.fetchPendingSyncCustomerPhotos() {
            do {
                if let localPath = photo.localPath,
                   (photo.cloudUrl == nil || photo.cloudUrl?.isEmpty == true),
                   let data = ImageStorageService.shared.prepareJPEGForCloudUpload(relativePath: localPath, folder: .housePhotos) {
                    let fileName = URL(fileURLWithPath: localPath).lastPathComponent
                    let remotePath = "\(photo.customerId)/\(fileName)"
                    photo.cloudUrl = try await uploadImage(
                        data: data,
                        bucket: "house-photos",
                        remotePath: remotePath,
                        baseURL: baseURL,
                        apiKey: apiKey
                    )
                }
                do {
                    try await upsertCustomerPhotoRow(photo, baseURL: baseURL, apiKey: apiKey)
                } catch {
                    if isForeignKeyViolation(error), let parentCust = allLocalCustomersById[photo.customerId] {
                        try await upsertCustomerRow(parentCust, baseURL: baseURL, apiKey: apiKey)
                        try await upsertCustomerPhotoRow(photo, baseURL: baseURL, apiKey: apiKey)
                    } else {
                        throw error
                    }
                }
                photo.syncStatus = .synced
                DatabaseManager.shared.upsertCustomerPhoto(photo)
                summary.syncedCustomerPhotos += 1
            } catch {
                photo.syncStatus = .failed
                DatabaseManager.shared.upsertCustomerPhoto(photo)
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        // BƯỚC 5: Đẩy `handover_batches` (+ upload ảnh ghép vào bucket `collages` — không chặn lưu bản ghi đợt nộp nếu ảnh ghép lỗi)
        for var batch in DatabaseManager.shared.fetchPendingSyncHandoverBatches() {
            do {
                if let localPath = batch.collageLocalPath,
                   (batch.collageCloudUrl == nil || batch.collageCloudUrl?.isEmpty == true),
                   let data = ImageStorageService.shared.prepareJPEGForCloudUpload(relativePath: localPath, folder: .collages) {
                    let fileName = URL(fileURLWithPath: localPath).lastPathComponent
                    let remotePath = "\(batch.id)/\(fileName)"
                    if let uploaded = try? await uploadImage(
                        data: data,
                        bucket: "collages",
                        remotePath: remotePath,
                        baseURL: baseURL,
                        apiKey: apiKey
                    ) {
                        batch.collageCloudUrl = uploaded
                    }
                }
                do {
                    try await upsertHandoverBatchRow(batch, baseURL: baseURL, apiKey: apiKey)
                } catch {
                    if isForeignKeyViolation(error), let parentCashier = allLocalCashiers[batch.cashierId] {
                        try await upsertCashierRow(parentCashier, baseURL: baseURL, apiKey: apiKey)
                        try await upsertHandoverBatchRow(batch, baseURL: baseURL, apiKey: apiKey)
                    } else {
                        throw error
                    }
                }
                batch.syncStatus = .synced
                DatabaseManager.shared.upsertHandoverBatch(batch)
                summary.syncedBatches += 1
            } catch {
                batch.syncStatus = .failed
                DatabaseManager.shared.upsertHandoverBatch(batch)
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        // BƯỚC 6: Đẩy `orders` (+ tự động đẩy bù bản ghi Cha nếu gặp lỗi FK 23503 do Supabase vừa reset!)
        for var order in DatabaseManager.shared.fetchPendingSyncOrders() {
            do {
                if let localPath = order.localImagePath,
                   (order.cloudImageUrl == nil || order.cloudImageUrl?.isEmpty == true),
                   let data = ImageStorageService.shared.prepareJPEGForCloudUpload(relativePath: localPath, folder: .receipts) {
                    let fileName = URL(fileURLWithPath: localPath).lastPathComponent
                    let remotePath = "\(order.id)/\(fileName)"
                    order.cloudImageUrl = try await uploadImage(
                        data: data,
                        bucket: "receipts",
                        remotePath: remotePath,
                        baseURL: baseURL,
                        apiKey: apiKey
                    )
                }
                do {
                    try await upsertOrderRow(order, baseURL: baseURL, apiKey: apiKey)
                } catch {
                    if isForeignKeyViolation(error) {
                        // Tự đẩy bù đầy đủ Cha (Cashier -> Customer -> HandoverBatch) theo đúng thứ tự FK rồi thử lại ngay!
                        if let cid = order.cashierId, let c = allLocalCashiers[cid] {
                            try? await upsertCashierRow(c, baseURL: baseURL, apiKey: apiKey)
                        }
                        if let bid = order.handoverBatchId, let b = allLocalBatches[bid] {
                            if let bc = allLocalCashiers[b.cashierId] {
                                try? await upsertCashierRow(bc, baseURL: baseURL, apiKey: apiKey)
                            }
                            try? await upsertHandoverBatchRow(b, baseURL: baseURL, apiKey: apiKey)
                        }
                        if let custId = order.customerId, let cust = allLocalCustomersById[custId] {
                            try? await upsertCustomerRow(cust, baseURL: baseURL, apiKey: apiKey)
                        } else if let fkPhone = order.customerPhone?.normalizedVNPhone, let cust = allLocalCustomersByPhone[fkPhone] {
                            try? await upsertCustomerRow(cust, baseURL: baseURL, apiKey: apiKey)
                        }
                        try await upsertOrderRow(order, baseURL: baseURL, apiKey: apiKey)
                    } else {
                        throw error
                    }
                }
                order.syncStatus = .synced
                DatabaseManager.shared.upsertOrder(order)
                summary.syncedOrders += 1
            } catch {
                order.syncStatus = .failed
                DatabaseManager.shared.upsertOrder(order)
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        // BƯỚC 7: Đẩy `customer_promises` (Hẹn hàng / Nợ hàng — FK8 customer_id, FK9 customer_phone, FK10 order_id)
        let allLocalOrdersById = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllOrders().map { ($0.id, $0) })
        for var promise in DatabaseManager.shared.fetchPendingSyncCustomerPromises() {
            do {
                do {
                    try await upsertCustomerPromiseRow(promise, baseURL: baseURL, apiKey: apiKey)
                } catch {
                    if isForeignKeyViolation(error) {
                        if let custId = promise.customerId, let cust = allLocalCustomersById[custId] {
                            try? await upsertCustomerRow(cust, baseURL: baseURL, apiKey: apiKey)
                        } else if let fkPhone = promise.customerPhone?.normalizedVNPhone, let cust = allLocalCustomersByPhone[fkPhone] {
                            try? await upsertCustomerRow(cust, baseURL: baseURL, apiKey: apiKey)
                        }
                        if let ordId = promise.orderId, let ord = allLocalOrdersById[ordId] {
                            try? await upsertOrderRow(ord, baseURL: baseURL, apiKey: apiKey)
                        }
                        try await upsertCustomerPromiseRow(promise, baseURL: baseURL, apiKey: apiKey)
                    } else {
                        throw error
                    }
                }
                promise.syncStatus = .synced
                DatabaseManager.shared.upsertCustomerPromise(promise)
                summary.syncedPromises += 1
            } catch {
                promise.syncStatus = .failed
                DatabaseManager.shared.upsertCustomerPromise(promise)
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        // BƯỚC 8: Đẩy `customer_interests` (Khách tiềm năng / Chào hàng — FK11 customer_id, FK12 customer_phone)
        for var interest in DatabaseManager.shared.fetchPendingSyncCustomerInterests() {
            do {
                do {
                    try await upsertCustomerInterestRow(interest, baseURL: baseURL, apiKey: apiKey)
                } catch {
                    if isForeignKeyViolation(error) {
                        if let custId = interest.customerId, let cust = allLocalCustomersById[custId] {
                            try? await upsertCustomerRow(cust, baseURL: baseURL, apiKey: apiKey)
                        } else if let fkPhone = interest.customerPhone?.normalizedVNPhone, let cust = allLocalCustomersByPhone[fkPhone] {
                            try? await upsertCustomerRow(cust, baseURL: baseURL, apiKey: apiKey)
                        }
                        try await upsertCustomerInterestRow(interest, baseURL: baseURL, apiKey: apiKey)
                    } else {
                        throw error
                    }
                }
                interest.syncStatus = .synced
                DatabaseManager.shared.upsertCustomerInterest(interest)
                summary.syncedInterests += 1
            } catch {
                interest.syncStatus = .failed
                DatabaseManager.shared.upsertCustomerInterest(interest)
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        return summary
    }

    /// Nhận diện lỗi vi phạm Khóa ngoại từ PostgreSQL/PostgREST (HTTP 409 / code 23503)
    private func isForeignKeyViolation(_ error: Error) -> Bool {
        let msg = error.localizedDescription
        return msg.contains("23503") || msg.contains("409") || msg.localizedCaseInsensitiveContains("foreign key")
    }

    // MARK: - 2. TEST CONNECTION

    func testConnection(settings: AppSettings) async -> Result<String, Error> {
        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !baseURL.isEmpty, !apiKey.isEmpty,
              let url = URL(string: "\(baseURL)/rest/v1/orders?select=id&limit=1") else {
            return .failure(NSError(domain: "Supabase", code: 400, userInfo: [NSLocalizedDescriptionKey: "Thiếu Supabase URL hoặc Key."]))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyAuthHeaders(to: &request, apiKey: apiKey)
        request.timeoutInterval = 15

        do {
            let (data, response) = try await CellularHTTPClient.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw NSError(domain: "Supabase", code: 500, userInfo: [NSLocalizedDescriptionKey: "Không nhận được phản hồi."])
            }
            if (200...299).contains(http.statusCode) {
                return .success("Kết nối Supabase thành công!")
            } else {
                let body = String(data: data, encoding: .utf8) ?? ""
                throw NSError(domain: "Supabase", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode): \(body.prefix(200))"])
            }
        } catch {
            return .failure(error)
        }
    }

    // MARK: - 3. PULL / RESTORE ALL 6 TABLES (Parent -> Child FK Order)

    func pullFromSupabase(settings: AppSettings) async -> PullSummary {
        var summary = PullSummary()
        guard settings.isSupabaseConfigured else {
            summary.errorMessage = "Chưa cấu hình Supabase."
            return summary
        }

        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()

        do {
            // 1. Cashiers
            let remoteCashiers = try await fetchAllRows(table: "cashiers", orderBy: "updated_at.desc", baseURL: baseURL, apiKey: apiKey)
            let localCashiers = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCashiers().map { ($0.id, $0) })
            for row in remoteCashiers {
                guard let remote = parseRemoteCashier(row) else { continue }
                if let local = localCashiers[remote.id], local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                    summary.skippedLocalNewer += 1
                    continue
                }
                DatabaseManager.shared.upsertCashier(remote)
                summary.restoredCashiers += 1
            }

            // 2. Customers
            let remoteCustomers = try await fetchAllRows(table: "customers", orderBy: "updated_at.desc", baseURL: baseURL, apiKey: apiKey)
            let localCustomers = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCustomers().map { ($0.id, $0) })
            for row in remoteCustomers {
                guard let remote = parseRemoteCustomer(row) else { continue }
                if let local = localCustomers[remote.id], local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                    summary.skippedLocalNewer += 1
                    continue
                }
                DatabaseManager.shared.upsertCustomer(remote)
                summary.restoredCustomers += 1
            }

            // 3. Customer Photos
            let remotePhotos = try await fetchAllRows(table: "customer_photos", orderBy: "sort_order.asc", baseURL: baseURL, apiKey: apiKey)
            let localPhotos = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCustomerPhotos().map { ($0.id, $0) })
            for row in remotePhotos {
                guard var remote = parseRemoteCustomerPhoto(row) else { continue }
                if let local = localPhotos[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    remote.localPath = local.localPath
                }
                DatabaseManager.shared.upsertCustomerPhoto(remote)
                summary.restoredCustomerPhotos += 1
            }

            // 4. Handover Batches
            let remoteBatches = try await fetchAllRows(table: "handover_batches", orderBy: "handover_time.desc", baseURL: baseURL, apiKey: apiKey)
            let localBatches = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllHandoverBatches().map { ($0.id, $0) })
            for row in remoteBatches {
                guard var remote = parseRemoteHandoverBatch(row) else { continue }
                if let local = localBatches[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    remote.collageLocalPath = local.collageLocalPath
                }
                DatabaseManager.shared.upsertHandoverBatch(remote)
                summary.restoredBatches += 1
            }

            // 5. Orders
            let remoteOrders = try await fetchAllRows(table: "orders", orderBy: "delivery_time.desc", baseURL: baseURL, apiKey: apiKey)
            let localOrders = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllOrders().map { ($0.id, $0) })
            for row in remoteOrders {
                guard var remote = parseRemoteOrder(row) else { continue }
                if let local = localOrders[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    remote.localImagePath = local.localImagePath
                    remote.originalBatchImagePath = local.originalBatchImagePath
                }
                DatabaseManager.shared.upsertOrder(remote)
                summary.restoredOrders += 1
            }

            // 6. Customer Promises (Hẹn hàng & Nợ hàng)
            let remotePromises = try await fetchAllRows(table: "customer_promises", orderBy: "updated_at.desc", baseURL: baseURL, apiKey: apiKey)
            let localPromises = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCustomerPromises().map { ($0.id, $0) })
            for row in remotePromises {
                guard let remote = parseRemoteCustomerPromise(row) else { continue }
                if let local = localPromises[remote.id], local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                    summary.skippedLocalNewer += 1
                    continue
                }
                DatabaseManager.shared.upsertCustomerPromise(remote)
                summary.restoredPromises += 1
            }

            // 7. Customer Interests (Khách tiềm năng / Chào hàng)
            let remoteInterests = try await fetchAllRows(table: "customer_interests", orderBy: "updated_at.desc", baseURL: baseURL, apiKey: apiKey)
            let localInterests = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCustomerInterests().map { ($0.id, $0) })
            for row in remoteInterests {
                guard let remote = parseRemoteCustomerInterest(row) else { continue }
                if let local = localInterests[remote.id], local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                    summary.skippedLocalNewer += 1
                    continue
                }
                DatabaseManager.shared.upsertCustomerInterest(remote)
                summary.restoredInterests += 1
            }
        } catch {
            summary.errorMessage = error.localizedDescription
        }

        return summary
    }

    // MARK: - Private Upsert Payloads (Exact 100% Schema Parity)

    private func jsonNullable<T>(_ value: T?) -> Any {
        if let value = value { return value }
        return NSNull()
    }

    private func upsertCashierRow(_ c: Cashier, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/cashiers?on_conflict=id") else { return }
        let payload: [String: Any] = [
            "id": c.id,
            "name": c.name,
            "is_safe_deposit": c.isSafeDeposit,
            "created_at": c.createdAt.iso8601String,
            "updated_at": c.updatedAt.iso8601String
        ]
        try await postUpsert(url: url, payload: payload, apiKey: apiKey)
    }

    private func upsertCustomerRow(_ c: Customer, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customers?on_conflict=id") else { return }
        let cleanPhone = c.normalizedPhone
        let payload: [String: Any] = [
            "id": c.id,
            "name": c.name,
            "phone": jsonNullable(cleanPhone.isEmpty ? nil : cleanPhone),
            "zalo_name": c.zaloName,
            "zalo_link": c.effectiveZaloURL,
            "has_no_zalo": c.hasNoZalo,
            "address": c.address,
            "latitude": jsonNullable(c.latitude),
            "longitude": jsonNullable(c.longitude),
            "map_url": c.mapUrl,
            "note": c.note,
            "severity": c.severity.rawValue,
            "ai_warning_summary": c.aiWarningSummary,
            "tags": c.tags,
            "loyalty_barcode": c.loyaltyBarcode,
            "loyalty_barcode_format": c.loyaltyBarcodeFormat.rawValue,
            "created_at": c.createdAt.iso8601String,
            "updated_at": c.updatedAt.iso8601String
        ]
        try await postUpsert(url: url, payload: payload, apiKey: apiKey)
    }

    private func upsertCustomerPhotoRow(_ p: CustomerPhoto, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customer_photos?on_conflict=id") else { return }
        let fkPhone = (p.customerPhone ?? "").normalizedVNPhone
        let payload: [String: Any] = [
            "id": p.id,
            "customer_id": p.customerId,
            "customer_phone": jsonNullable(fkPhone.isEmpty ? nil : fkPhone),
            "cloud_url": jsonNullable(p.cloudUrl),
            "sort_order": p.sortOrder,
            "created_at": p.createdAt.iso8601String,
            "updated_at": p.updatedAt.iso8601String
        ]
        try await postUpsert(url: url, payload: payload, apiKey: apiKey)
    }

    private func upsertHandoverBatchRow(_ b: HandoverBatch, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/handover_batches?on_conflict=id") else { return }
        let payload: [String: Any] = [
            "id": b.id,
            "cashier_id": b.cashierId,
            "cashier_name": b.cashierName,
            "total_amount": b.totalAmount,
            "order_count": b.orderCount,
            "collage_cloud_url": jsonNullable(b.collageCloudUrl),
            "handover_time": b.handoverTime.iso8601String,
            "note": b.note,
            "created_at": b.createdAt.iso8601String,
            "updated_at": b.updatedAt.iso8601String
        ]
        try await postUpsert(url: url, payload: payload, apiKey: apiKey)
    }

    /// Mã hóa gọn thông tin phản ánh km vào cuối `note` CHỈ khi bảng Supabase chưa có 5 cột mới (tự động fallback 0 lỗi)
    private func encodeComplaintFallbackNote(baseNote: String, order: Order) -> String {
        let cleanBase = stripComplaintMarker(from: baseNote)
        guard order.needsDistanceComplaint else { return cleanBase }
        let sStr = order.systemDistanceKm.map { $0.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int($0))" : String(format: "%.1f", $0) } ?? ""
        let aStr = order.actualDistanceKm.map { $0.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int($0))" : String(format: "%.1f", $0) } ?? ""
        let rStr = order.distanceComplaintResolved ? "1" : "0"
        let encodedNote = order.distanceComplaintNote
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let marker = "[[KM_PA:s=\(sStr);a=\(aStr);r=\(rStr);n=\(encodedNote)]]"
        return cleanBase.isEmpty ? marker : "\(cleanBase)\n\(marker)"
    }

    private func stripComplaintMarker(from raw: String) -> String {
        guard let range = raw.range(of: #"\s*\[\[KM_PA:[^\]]*\]\]\s*$"#, options: .regularExpression) else {
            return raw
        }
        return String(raw[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractComplaintMarker(from raw: String) -> (cleanNote: String, flagged: Bool, sys: Double?, act: Double?, resolved: Bool, cNote: String) {
        guard let regex = try? NSRegularExpression(pattern: #"\s*\[\[KM_PA:([^\]]*)\]\]\s*$"#),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let fullRange = Range(match.range, in: raw),
              let innerRange = Range(match.range(at: 1), in: raw) else {
            return (raw, false, nil, nil, false, "")
        }
        let clean = String(raw[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let inner = String(raw[innerRange])
        var sys: Double? = nil
        var act: Double? = nil
        var resolved = false
        var cNote = ""
        for part in inner.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let k = String(kv[0])
            let v = String(kv[1])
            switch k {
            case "s": sys = Double(v)
            case "a": act = Double(v)
            case "r": resolved = (v == "1")
            case "n": cNote = v.removingPercentEncoding ?? v
            default: break
            }
        }
        return (clean, true, sys, act, resolved, cNote)
    }

    private func isMissingDistanceColumnError(_ error: Error) -> Bool {
        let msg = error.localizedDescription.lowercased()
        return msg.contains("needs_distance_complaint")
            || msg.contains("system_distance_km")
            || msg.contains("actual_distance_km")
            || msg.contains("distance_complaint")
            || msg.contains("pgrst204")
            || msg.contains("schema cache")
    }

    private func upsertOrderRow(_ o: Order, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/orders?on_conflict=id") else { return }
        let fkPhone = (o.customerPhone ?? "").normalizedVNPhone
        let cleanNote = stripComplaintMarker(from: o.note)
        let basePayload: [String: Any] = [
            "id": o.id,
            "customer_id": jsonNullable(o.customerId),
            "customer_phone": jsonNullable(fkPhone.isEmpty ? nil : fkPhone),
            "handover_batch_id": jsonNullable(o.handoverBatchId),
            "cashier_id": jsonNullable(o.cashierId),
            "batch_capture_id": jsonNullable(o.batchCaptureId),
            "order_type": o.orderType.rawValue,
            "payment_method": o.paymentMethod.rawValue,
            "status": o.status.rawValue,
            "invoice_code": o.invoiceCode.normalizedOVCode,
            "delivery_code": o.deliveryCode,
            "delivery_slot": o.deliverySlot,
            "summary": o.summary,
            "delivery_time": o.deliveryTime.iso8601String,
            "total_amount": o.totalAmount,
            "collect_amount": o.collectAmount,
            "transfer_amount": o.transferAmount,
            "points_used": o.pointsUsed,
            "customer_name_hint": o.customerNameHint,
            "customer_phone_hint": o.customerPhoneHint,
            "customer_phone_last4": o.customerPhoneLast4,
            "receiver_name": o.receiverName,
            "receiver_phone": o.receiverPhone,
            "delivery_address": o.deliveryAddress,
            "cashier_name": o.cashierName,
            "handover_time": jsonNullable(o.handoverTime?.iso8601String),
            "cloud_image_url": jsonNullable(o.cloudImageUrl),
            "ocr_status": o.ocrStatus.rawValue,
            "note": cleanNote,
            "staff_code": o.staffCode,
            "customer_paid": o.customerPaid,
            "created_at": o.createdAt.iso8601String,
            "updated_at": o.updatedAt.iso8601String
        ]

        var fullPayload = basePayload
        fullPayload["needs_distance_complaint"] = o.needsDistanceComplaint
        fullPayload["system_distance_km"] = o.systemDistanceKm.map { $0 as Any } ?? NSNull()
        fullPayload["actual_distance_km"] = o.actualDistanceKm.map { $0 as Any } ?? NSNull()
        fullPayload["distance_complaint_note"] = o.distanceComplaintNote
        fullPayload["distance_complaint_resolved"] = o.distanceComplaintResolved

        do {
            try await postUpsert(url: url, payload: fullPayload, apiKey: apiKey)
        } catch {
            if isMissingDistanceColumnError(error) {
                var fallbackPayload = basePayload
                fallbackPayload["note"] = encodeComplaintFallbackNote(baseNote: cleanNote, order: o)
                try await postUpsert(url: url, payload: fallbackPayload, apiKey: apiKey)
            } else {
                throw error
            }
        }
    }

    private func upsertCustomerPromiseRow(_ p: CustomerPromise, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customer_promises?on_conflict=id") else { return }
        let fkPhone = (p.customerPhone ?? "").normalizedVNPhone
        let payload: [String: Any] = [
            "id": p.id,
            "customer_id": jsonNullable(p.customerId),
            "customer_phone": jsonNullable(fkPhone.isEmpty ? nil : fkPhone),
            "order_id": jsonNullable(p.orderId),
            "kind": p.kind.rawValue,
            "item_name": p.itemName,
            "customer_name_snapshot": p.customerNameSnapshot,
            "note": p.note,
            "due_date": jsonNullable(p.dueDate?.iso8601String),
            "is_completed": p.isCompleted,
            "completed_at": jsonNullable(p.completedAt?.iso8601String),
            "created_at": p.createdAt.iso8601String,
            "updated_at": p.updatedAt.iso8601String
        ]
        try await postUpsert(url: url, payload: payload, apiKey: apiKey)
    }

    private func upsertCustomerInterestRow(_ item: CustomerInterest, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customer_interests?on_conflict=id") else { return }
        let fkPhone = (item.customerPhone ?? "").normalizedVNPhone
        let payload: [String: Any] = [
            "id": item.id,
            "customer_id": jsonNullable(item.customerId),
            "customer_phone": jsonNullable(fkPhone.isEmpty ? nil : fkPhone),
            "customer_name_snapshot": item.customerNameSnapshot,
            "product_name": item.productName,
            "product_key": item.effectiveProductKey,
            "note": item.note,
            "is_high_priority": item.isHighPriority,
            "last_contacted_at": jsonNullable(item.lastContactedAt?.iso8601String),
            "created_at": item.createdAt.iso8601String,
            "updated_at": item.updatedAt.iso8601String
        ]
        try await postUpsert(url: url, payload: payload, apiKey: apiKey)
    }

    // MARK: - Private Network & Parsers

    private func deleteRemoteRow(table: String, id: String, baseURL: String, apiKey: String) async throws {
        guard let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(baseURL)/rest/v1/\(table)?id=eq.\(encodedId)") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        applyAuthHeaders(to: &request, apiKey: apiKey)
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 20

        let (respData, response) = try await CellularHTTPClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseDelete", code: status, userInfo: [NSLocalizedDescriptionKey: "Xóa \(table) lỗi (\(status)): \(msg.prefix(180))"])
        }
    }

    private func uploadImage(data: Data, bucket: String, remotePath: String, baseURL: String, apiKey: String) async throws -> String {
        guard let url = URL(string: "\(baseURL)/storage/v1/object/\(bucket)/\(remotePath)") else {
            throw NSError(domain: "Supabase", code: 400, userInfo: [NSLocalizedDescriptionKey: "URL storage không hợp lệ"])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyAuthHeaders(to: &request, apiKey: apiKey)
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue("true", forHTTPHeaderField: "x-upsert")
        request.timeoutInterval = 45
        request.httpBody = data

        let (respData, response) = try await CellularHTTPClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseStorage", code: status, userInfo: [NSLocalizedDescriptionKey: "Upload ảnh lỗi (\(status)): \(msg.prefix(180))"])
        }
        return "\(baseURL)/storage/v1/object/public/\(bucket)/\(remotePath)"
    }

    private func postUpsert(url: URL, payload: [String: Any], apiKey: String) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyAuthHeaders(to: &request, apiKey: apiKey)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=representation", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 25
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (respData, response) = try await CellularHTTPClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseREST", code: status, userInfo: [NSLocalizedDescriptionKey: "Upsert lỗi (\(status)): \(msg.prefix(200))"])
        }
        if let arr = try? JSONSerialization.jsonObject(with: respData) as? [[String: Any]], arr.isEmpty {
            throw NSError(domain: "SupabaseRLS", code: 403, userInfo: [NSLocalizedDescriptionKey: "Supabase không cập nhật dòng (hãy chạy lại SQL V4)."])
        }
    }

    private func fetchAllRows(table: String, orderBy: String, baseURL: String, apiKey: String) async throws -> [[String: Any]] {
        var allRows: [[String: Any]] = []
        let pageSize = 500
        var offset = 0

        while true {
            guard let url = URL(string: "\(baseURL)/rest/v1/\(table)?select=*&order=\(orderBy)") else { break }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            applyAuthHeaders(to: &request, apiKey: apiKey)
            request.setValue("\(offset)-\(offset + pageSize - 1)", forHTTPHeaderField: "Range")
            request.setValue("items", forHTTPHeaderField: "Range-Unit")
            request.timeoutInterval = 30

            let (data, response) = try await CellularHTTPClient.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw NSError(domain: "SupabasePull", code: 500, userInfo: [NSLocalizedDescriptionKey: "Không nhận được phản hồi."])
            }
            if http.statusCode == 416 { break }
            guard (200...299).contains(http.statusCode) else {
                let msg = String(data: data, encoding: .utf8) ?? ""
                throw NSError(domain: "SupabasePull", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Tải \(table) lỗi (\(http.statusCode)): \(msg.prefix(180))"])
            }
            guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { break }
            allRows.append(contentsOf: rows)
            if rows.count < pageSize { break }
            offset += pageSize
        }
        return allRows
    }

    private func parseSupabaseISO8601(_ value: Any?) -> Date? {
        guard let str = value as? String, !str.isEmpty else { return nil }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: str) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: str)
    }

    private func parseRemoteCashier(_ row: [String: Any]) -> Cashier? {
        guard let id = row["id"] as? String, !id.isEmpty,
              let name = row["name"] as? String, !name.isEmpty else { return nil }
        return Cashier(
            id: id,
            name: name,
            isSafeDeposit: row["is_safe_deposit"] as? Bool ?? false,
            syncStatus: .synced,
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }

    private func parseRemoteCustomer(_ row: [String: Any]) -> Customer? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        return Customer(
            id: id,
            name: row["name"] as? String ?? "",
            phone: (row["phone"] as? String ?? "").normalizedVNPhone,
            zaloName: row["zalo_name"] as? String ?? "",
            zaloLink: row["zalo_link"] as? String ?? "",
            hasNoZalo: row["has_no_zalo"] as? Bool ?? false,
            address: row["address"] as? String ?? "",
            latitude: row["latitude"] as? Double,
            longitude: row["longitude"] as? Double,
            mapUrl: row["map_url"] as? String ?? "",
            note: row["note"] as? String ?? "",
            severity: CustomerSeverity(rawValue: row["severity"] as? String ?? "neutral") ?? .neutral,
            aiWarningSummary: row["ai_warning_summary"] as? String ?? "",
            tags: row["tags"] as? [String] ?? [],
            loyaltyBarcode: row["loyalty_barcode"] as? String ?? "",
            loyaltyBarcodeFormat: LoyaltyBarcodeFormat(rawValue: row["loyalty_barcode_format"] as? String ?? "CODE128") ?? .code128,
            syncStatus: .synced,
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }

    private func parseRemoteCustomerPhoto(_ row: [String: Any]) -> CustomerPhoto? {
        guard let id = row["id"] as? String, !id.isEmpty,
              let customerId = row["customer_id"] as? String, !customerId.isEmpty else { return nil }
        let rawPhone = (row["customer_phone"] as? String)?.normalizedVNPhone
        return CustomerPhoto(
            id: id,
            customerId: customerId,
            customerPhone: (rawPhone?.isEmpty == false) ? rawPhone : nil,
            localPath: nil,
            cloudUrl: row["cloud_url"] as? String,
            sortOrder: row["sort_order"] as? Int ?? 0,
            syncStatus: .synced,
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }

    private func parseRemoteHandoverBatch(_ row: [String: Any]) -> HandoverBatch? {
        guard let id = row["id"] as? String, !id.isEmpty,
              let cashierId = row["cashier_id"] as? String, !cashierId.isEmpty else { return nil }
        return HandoverBatch(
            id: id,
            cashierId: cashierId,
            cashierName: row["cashier_name"] as? String ?? "",
            totalAmount: row["total_amount"] as? Int ?? 0,
            orderCount: row["order_count"] as? Int ?? 0,
            collageLocalPath: nil,
            collageCloudUrl: row["collage_cloud_url"] as? String,
            handoverTime: parseSupabaseISO8601(row["handover_time"]) ?? Date(),
            note: row["note"] as? String ?? "",
            syncStatus: .synced,
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }

    private func parseRemoteDouble(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private func parseRemoteOrder(_ row: [String: Any]) -> Order? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        let rawFKPhone = (row["customer_phone"] as? String)?.normalizedVNPhone
        let rawNote = row["note"] as? String ?? ""
        let marker = extractComplaintMarker(from: rawNote)
        let hasNativeCol = row["needs_distance_complaint"] != nil && !(row["needs_distance_complaint"] is NSNull)
        let needsComplaint = hasNativeCol ? (row["needs_distance_complaint"] as? Bool ?? false) : marker.flagged
        let sysKm = hasNativeCol ? parseRemoteDouble(row["system_distance_km"]) : marker.sys
        let actKm = hasNativeCol ? parseRemoteDouble(row["actual_distance_km"]) : marker.act
        let cNote = hasNativeCol ? (row["distance_complaint_note"] as? String ?? "") : marker.cNote
        let cResolved = hasNativeCol ? (row["distance_complaint_resolved"] as? Bool ?? false) : marker.resolved

        return Order(
            id: id,
            customerId: row["customer_id"] as? String,
            customerPhone: (rawFKPhone?.isEmpty == false) ? rawFKPhone : nil,
            handoverBatchId: row["handover_batch_id"] as? String,
            cashierId: row["cashier_id"] as? String,
            batchCaptureId: row["batch_capture_id"] as? String,
            orderType: OrderType(rawValue: row["order_type"] as? String ?? "GIAO_HANG") ?? .delivery,
            paymentMethod: PaymentMethod(rawValue: row["payment_method"] as? String ?? "TIEN_MAT") ?? .cash,
            status: OrderStatus(rawValue: row["status"] as? String ?? "CHO_NOP_TIEN") ?? .pendingHandover,
            invoiceCode: (row["invoice_code"] as? String ?? "").normalizedOVCode,
            deliveryCode: row["delivery_code"] as? String ?? "",
            deliverySlot: row["delivery_slot"] as? String ?? "",
            summary: row["summary"] as? String ?? "",
            deliveryTime: parseSupabaseISO8601(row["delivery_time"]) ?? Date(),
            totalAmount: row["total_amount"] as? Int ?? 0,
            collectAmount: row["collect_amount"] as? Int ?? 0,
            transferAmount: row["transfer_amount"] as? Int ?? 0,
            pointsUsed: row["points_used"] as? Int ?? 0,
            customerNameHint: row["customer_name_hint"] as? String ?? "",
            customerPhoneHint: (row["customer_phone_hint"] as? String ?? "").normalizedVNPhone,
            customerPhoneLast4: row["customer_phone_last4"] as? String ?? "",
            receiverName: row["receiver_name"] as? String ?? "",
            receiverPhone: (row["receiver_phone"] as? String ?? "").normalizedVNPhone,
            deliveryAddress: row["delivery_address"] as? String ?? "",
            cashierName: row["cashier_name"] as? String ?? "",
            handoverTime: parseSupabaseISO8601(row["handover_time"]),
            localImagePath: nil,
            cloudImageUrl: row["cloud_image_url"] as? String,
            originalBatchImagePath: nil,
            ocrStatus: OcrStatus(rawValue: row["ocr_status"] as? String ?? "DONE") ?? .done,
            syncStatus: .synced,
            note: marker.cleanNote,
            staffCode: row["staff_code"] as? String ?? "",
            customerPaid: row["customer_paid"] as? Bool ?? true,
            needsDistanceComplaint: needsComplaint,
            systemDistanceKm: sysKm,
            actualDistanceKm: actKm,
            distanceComplaintNote: cNote,
            distanceComplaintResolved: cResolved,
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }

    private func parseRemoteCustomerPromise(_ row: [String: Any]) -> CustomerPromise? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        let rawFKPhone = (row["customer_phone"] as? String)?.normalizedVNPhone
        return CustomerPromise(
            id: id,
            customerId: row["customer_id"] as? String,
            customerPhone: (rawFKPhone?.isEmpty == false) ? rawFKPhone : nil,
            orderId: row["order_id"] as? String,
            kind: CustomerPromiseKind(rawValue: row["kind"] as? String ?? "HEN_CO_HANG") ?? .restockAlert,
            itemName: row["item_name"] as? String ?? "",
            customerNameSnapshot: row["customer_name_snapshot"] as? String ?? "",
            note: row["note"] as? String ?? "",
            dueDate: parseSupabaseISO8601(row["due_date"]),
            isCompleted: row["is_completed"] as? Bool ?? false,
            completedAt: parseSupabaseISO8601(row["completed_at"]),
            syncStatus: .synced,
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }

    private func parseRemoteCustomerInterest(_ row: [String: Any]) -> CustomerInterest? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        let rawFKPhone = (row["customer_phone"] as? String)?.normalizedVNPhone
        let pName = row["product_name"] as? String ?? ""
        let rawKey = row["product_key"] as? String ?? ""
        return CustomerInterest(
            id: id,
            customerId: row["customer_id"] as? String,
            customerPhone: (rawFKPhone?.isEmpty == false) ? rawFKPhone : nil,
            customerNameSnapshot: row["customer_name_snapshot"] as? String ?? "",
            productName: pName,
            productKey: rawKey.isEmpty ? CustomerInterest.makeProductKey(from: pName) : rawKey,
            note: row["note"] as? String ?? "",
            isHighPriority: row["is_high_priority"] as? Bool ?? false,
            lastContactedAt: parseSupabaseISO8601(row["last_contacted_at"]),
            syncStatus: .synced,
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }
}
