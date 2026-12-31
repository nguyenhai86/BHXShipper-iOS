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

    private static let isoLock = NSLock()
    private static let isoWithFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let complaintMarkerRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\s*\[\[KM_PA:([^\]]*)\]\]\s*$"#
    )

    // MARK: - 1. PUSH ALL PENDING (7 Tables + Pending Deletions — Batch Upsert + Parallel Image Uploads)

    func syncAllPending(settings: AppSettings) async -> SyncSummary {
        var summary = SyncSummary()
        guard settings.isSupabaseConfigured else {
            summary.errorMessage = "Chưa bật hoặc chưa cấu hình Supabase."
            return summary
        }

        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()

        // BƯỚC 1: Xóa bản ghi trên Cloud theo thứ tự CON -> CHA (gộp batch theo từng bảng -> 1 request/bảng thay vì N request!)
        let deleteOrder = ["customer_interests", "customer_promises", "orders", "handover_batches", "customer_photos", "customers", "cashiers"]
        let pendingDeletes = DatabaseManager.shared.fetchPendingDeletions()
        if !pendingDeletes.isEmpty {
            let grouped = Dictionary(grouping: pendingDeletes, by: { $0.tableName })
            for table in deleteOrder {
                guard let items = grouped[table], !items.isEmpty else { continue }
                let ids = items.map { $0.recordId }
                do {
                    try await deleteRemoteBatch(table: table, ids: ids, baseURL: baseURL, apiKey: apiKey)
                    DatabaseManager.shared.performInTransaction {
                        for id in ids {
                            DatabaseManager.shared.removePendingDeletion(table: table, recordId: id)
                        }
                    }
                    summary.deletedRecords += ids.count
                } catch {
                    // Fallback xóa từng dòng nếu batch gặp lỗi riêng lẻ
                    for del in items {
                        do {
                            try await deleteRemoteRow(table: del.tableName, id: del.recordId, baseURL: baseURL, apiKey: apiKey)
                            DatabaseManager.shared.removePendingDeletion(table: del.tableName, recordId: del.recordId)
                            summary.deletedRecords += 1
                        } catch {
                            summary.failedCount += 1
                            summary.errorMessage = error.localizedDescription
                        }
                    }
                }
            }
        }

        // Đọc toàn bộ bản ghi cần đẩy 1 lần (tránh quét thừa nếu bảng trống)
        var pendingCashiers = DatabaseManager.shared.fetchPendingSyncCashiers()
        var pendingCustomers = DatabaseManager.shared.fetchPendingSyncCustomers()
        var pendingPhotos = DatabaseManager.shared.fetchPendingSyncCustomerPhotos()
        var pendingBatches = DatabaseManager.shared.fetchPendingSyncHandoverBatches()
        var pendingOrders = DatabaseManager.shared.fetchPendingSyncOrders()
        var pendingPromises = DatabaseManager.shared.fetchPendingSyncCustomerPromises()
        var pendingInterests = DatabaseManager.shared.fetchPendingSyncCustomerInterests()

        let hasAnyChildPending = !pendingPhotos.isEmpty || !pendingBatches.isEmpty || !pendingOrders.isEmpty || !pendingPromises.isEmpty || !pendingInterests.isEmpty

        // BƯỚC 2: Batch đẩy `cashiers`
        if !pendingCashiers.isEmpty {
            if await batchUpsertIfPossible(
                table: "cashiers",
                payloads: pendingCashiers.map(cashierPayload),
                baseURL: baseURL,
                apiKey: apiKey
            ) {
                DatabaseManager.shared.performInTransaction {
                    for i in pendingCashiers.indices {
                        pendingCashiers[i].syncStatus = .synced
                        DatabaseManager.shared.upsertCashier(pendingCashiers[i])
                    }
                }
                summary.syncedCashiers += pendingCashiers.count
            } else {
                for var cashier in pendingCashiers {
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
            }
        }

        // BƯỚC 3: Batch đẩy `customers`
        if !pendingCustomers.isEmpty {
            if await batchUpsertIfPossible(
                table: "customers",
                payloads: pendingCustomers.map(customerPayload),
                baseURL: baseURL,
                apiKey: apiKey
            ) {
                DatabaseManager.shared.performInTransaction {
                    for i in pendingCustomers.indices {
                        pendingCustomers[i].syncStatus = .synced
                        DatabaseManager.shared.upsertCustomer(pendingCustomers[i])
                    }
                }
                summary.syncedCustomers += pendingCustomers.count
            } else {
                for var customer in pendingCustomers {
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
            }
        }

        // Chỉ tải cache Cha khi thực sự có bảng Con cần đẩy (tiết kiệm 4 truy vấn SQLite khi chỉ sửa khách/thu ngân!)
        var allLocalCashiers: [String: Cashier] = [:]
        var allLocalCustomersById: [String: Customer] = [:]
        var allLocalCustomersByPhone: [String: Customer] = [:]
        var allLocalBatches: [String: HandoverBatch] = [:]
        if hasAnyChildPending {
            let localCashiersArr = DatabaseManager.shared.fetchAllCashiers()
            let localCustomersArr = DatabaseManager.shared.fetchAllCustomers()
            let localBatchesArr = DatabaseManager.shared.fetchAllHandoverBatches()
            allLocalCashiers = Dictionary(localCashiersArr.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            allLocalCustomersById = Dictionary(localCustomersArr.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            allLocalCustomersByPhone = Dictionary(
                localCustomersArr.compactMap { c -> (String, Customer)? in
                    let p = c.normalizedPhone
                    return p.isEmpty ? nil : (p, c)
                },
                uniquingKeysWith: { _, last in last }
            )
            allLocalBatches = Dictionary(localBatchesArr.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        }

        // BƯỚC 4: Đẩy `customer_photos` (+ upload song song tối đa 3 ảnh nhà vào bucket `house-photos`)
        if !pendingPhotos.isEmpty {
            let uploadedUrls = await uploadImagesConcurrently(
                items: pendingPhotos.compactMap { ph -> (String, Data, String, String)? in
                    guard let localPath = ph.localPath,
                          (ph.cloudUrl == nil || ph.cloudUrl?.isEmpty == true),
                          let data = ImageStorageService.shared.prepareJPEGForCloudUpload(relativePath: localPath, folder: .housePhotos) else {
                        return nil
                    }
                    let fileName = URL(fileURLWithPath: localPath).lastPathComponent
                    return (ph.id, data, "house-photos", "\(ph.customerId)/\(fileName)")
                },
                baseURL: baseURL,
                apiKey: apiKey
            )
            for i in pendingPhotos.indices {
                if let url = uploadedUrls[pendingPhotos[i].id] {
                    pendingPhotos[i].cloudUrl = url
                }
            }
            if await batchUpsertIfPossible(
                table: "customer_photos",
                payloads: pendingPhotos.map(customerPhotoPayload),
                baseURL: baseURL,
                apiKey: apiKey
            ) {
                DatabaseManager.shared.performInTransaction {
                    for i in pendingPhotos.indices {
                        pendingPhotos[i].syncStatus = .synced
                        DatabaseManager.shared.upsertCustomerPhoto(pendingPhotos[i])
                    }
                }
                summary.syncedCustomerPhotos += pendingPhotos.count
            } else {
                for var photo in pendingPhotos {
                    do {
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
            }
        }

        // BƯỚC 5: Đẩy `handover_batches` (+ upload song song ảnh ghép)
        if !pendingBatches.isEmpty {
            let uploadedCollages = await uploadImagesConcurrently(
                items: pendingBatches.compactMap { b -> (String, Data, String, String)? in
                    guard let localPath = b.collageLocalPath,
                          (b.collageCloudUrl == nil || b.collageCloudUrl?.isEmpty == true),
                          let data = ImageStorageService.shared.prepareJPEGForCloudUpload(relativePath: localPath, folder: .collages) else {
                        return nil
                    }
                    let fileName = URL(fileURLWithPath: localPath).lastPathComponent
                    return (b.id, data, "collages", "\(b.id)/\(fileName)")
                },
                baseURL: baseURL,
                apiKey: apiKey
            )
            for i in pendingBatches.indices {
                if let url = uploadedCollages[pendingBatches[i].id] {
                    pendingBatches[i].collageCloudUrl = url
                }
            }
            if await batchUpsertIfPossible(
                table: "handover_batches",
                payloads: pendingBatches.map(handoverBatchPayload),
                baseURL: baseURL,
                apiKey: apiKey
            ) {
                DatabaseManager.shared.performInTransaction {
                    for i in pendingBatches.indices {
                        pendingBatches[i].syncStatus = .synced
                        DatabaseManager.shared.upsertHandoverBatch(pendingBatches[i])
                    }
                }
                summary.syncedBatches += pendingBatches.count
            } else {
                for var batch in pendingBatches {
                    do {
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
            }
        }

        // BƯỚC 6: Đẩy `orders` (+ upload song song 3 ảnh bill cùng lúc + gộp 1 batch POST thay vì N POST tuần tự!)
        if !pendingOrders.isEmpty {
            let uploadedReceipts = await uploadImagesConcurrently(
                items: pendingOrders.compactMap { o -> (String, Data, String, String)? in
                    guard let localPath = o.localImagePath,
                          (o.cloudImageUrl == nil || o.cloudImageUrl?.isEmpty == true),
                          let data = ImageStorageService.shared.prepareJPEGForCloudUpload(relativePath: localPath, folder: .receipts) else {
                        return nil
                    }
                    let fileName = URL(fileURLWithPath: localPath).lastPathComponent
                    return (o.id, data, "receipts", "\(o.id)/\(fileName)")
                },
                baseURL: baseURL,
                apiKey: apiKey
            )
            for i in pendingOrders.indices {
                if let url = uploadedReceipts[pendingOrders[i].id] {
                    pendingOrders[i].cloudImageUrl = url
                }
            }

            if await batchUpsertIfPossible(
                table: "orders",
                payloads: pendingOrders.map { orderPayload($0, legacyFallback: false) },
                baseURL: baseURL,
                apiKey: apiKey
            ) {
                DatabaseManager.shared.performInTransaction {
                    for i in pendingOrders.indices {
                        pendingOrders[i].syncStatus = .synced
                        DatabaseManager.shared.upsertOrder(pendingOrders[i])
                    }
                }
                summary.syncedOrders += pendingOrders.count
            } else {
                // Fallback an toàn tự phục hồi FK 23503 hoặc bảng cũ thiếu cột phản ánh km cho từng đơn
                for var order in pendingOrders {
                    do {
                        do {
                            try await upsertOrderRow(order, baseURL: baseURL, apiKey: apiKey)
                        } catch {
                            if isForeignKeyViolation(error) {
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
            }
        }

        // BƯỚC 7: Batch đẩy `customer_promises`
        if !pendingPromises.isEmpty {
            if await batchUpsertIfPossible(
                table: "customer_promises",
                payloads: pendingPromises.map(customerPromisePayload),
                baseURL: baseURL,
                apiKey: apiKey
            ) {
                DatabaseManager.shared.performInTransaction {
                    for i in pendingPromises.indices {
                        pendingPromises[i].syncStatus = .synced
                        DatabaseManager.shared.upsertCustomerPromise(pendingPromises[i])
                    }
                }
                summary.syncedPromises += pendingPromises.count
            } else {
                let allLocalOrdersById = Dictionary(DatabaseManager.shared.fetchAllOrders().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
                for var promise in pendingPromises {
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
            }
        }

        // BƯỚC 8: Batch đẩy `customer_interests`
        if !pendingInterests.isEmpty {
            if await batchUpsertIfPossible(
                table: "customer_interests",
                payloads: pendingInterests.map(customerInterestPayload),
                baseURL: baseURL,
                apiKey: apiKey
            ) {
                DatabaseManager.shared.performInTransaction {
                    for i in pendingInterests.indices {
                        pendingInterests[i].syncStatus = .synced
                        DatabaseManager.shared.upsertCustomerInterest(pendingInterests[i])
                    }
                }
                summary.syncedInterests += pendingInterests.count
            } else {
                for var interest in pendingInterests {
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
            }
        }

        if summary.failedCount > 0 {
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "SupabaseSyncService.syncAllPending",
                message: "Đồng bộ lên Cloud có \(summary.failedCount) mục lỗi",
                detail: summary.errorMessage,
                metadata: [
                    "synced": "\(summary.totalSynced)",
                    "failed": "\(summary.failedCount)"
                ]
            )
        }
        return summary
    }

    /// Upload song song tối đa 3 ảnh lên Supabase Storage (nhanh gấp 3 lần trên 4G/Wi-Fi khi vừa quét nhiều đơn)
    private func uploadImagesConcurrently(
        items: [(id: String, data: Data, bucket: String, remotePath: String)],
        baseURL: String,
        apiKey: String
    ) async -> [String: String] {
        guard !items.isEmpty else { return [:] }
        var results: [String: String] = [:]
        let maxConcurrency = min(3, items.count)
        await withTaskGroup(of: (String, String?).self) { group in
            var nextIdx = 0
            func enqueue(_ idx: Int) {
                let it = items[idx]
                group.addTask {
                    let url = try? await self.uploadImage(
                        data: it.data,
                        bucket: it.bucket,
                        remotePath: it.remotePath,
                        baseURL: baseURL,
                        apiKey: apiKey
                    )
                    return (it.id, url)
                }
            }
            while nextIdx < maxConcurrency {
                enqueue(nextIdx)
                nextIdx += 1
            }
            for await (id, url) in group {
                if let url = url { results[id] = url }
                if nextIdx < items.count {
                    enqueue(nextIdx)
                    nextIdx += 1
                }
            }
        }
        return results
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
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "SupabaseSyncService.testConnection",
                message: "Kiểm tra kết nối Supabase thất bại",
                detail: error.localizedDescription
            )
            return .failure(error)
        }
    }

    // MARK: - 3. PULL / DELTA SYNC (7-Day Default Window + Zero Eager House Photos + On-Demand Loaders)

    /// Kéo dữ liệu từ Supabase:
    /// - Khi `deltaSince != nil`: CHỈ kéo các dòng có `updated_at >= deltaSince - 60s` (Delta Sync siêu nhẹ <60ms!)
    /// - Khi kéo lần đầu (`deltaSince == nil`): `orders` & `handover_batches` mặc định CHỈ tải 7 ngày gần nhất!
    /// - `customer_photos` (ảnh nhà khách): KHÔNG tải hàng loạt; CHỈ tải theo nhu cầu khi bấm vào từng khách hàng!
    func pullFromSupabase(
        settings: AppSettings,
        deltaSince: Date? = nil,
        recentOrdersDays: Int = 7,
        includeAllHistory: Bool = false
    ) async -> PullSummary {
        var summary = PullSummary()
        guard settings.isSupabaseConfigured else {
            summary.errorMessage = "Chưa cấu hình Supabase."
            return summary
        }

        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()

        let deltaQuery: String? = deltaSince.map { since in
            let safeDate = since.addingTimeInterval(-60)
            return "updated_at=gte.\(postgrestEncodedTimestamp(safeDate))"
        }
        let recentCutoffDate: Date = {
            let cal = Calendar.current
            let startToday = cal.startOfDay(for: Date())
            return cal.date(byAdding: .day, value: -max(0, recentOrdersDays - 1), to: startToday)
                ?? Date().addingTimeInterval(-TimeInterval(recentOrdersDays) * 86_400)
        }()
        let recentCutoffEncoded = postgrestEncodedTimestamp(recentCutoffDate)

        let cashiersQuery = deltaQuery ?? ""
        let customersQuery = deltaQuery ?? ""
        let batchesQuery: String = {
            if let dq = deltaQuery { return dq }
            return includeAllHistory ? "" : "handover_time=gte.\(recentCutoffEncoded)"
        }()
        let ordersQuery: String = {
            if let dq = deltaQuery { return dq }
            return includeAllHistory ? "" : "delivery_time=gte.\(recentCutoffEncoded)"
        }()
        let promisesQuery = deltaQuery ?? ""
        let interestsQuery = deltaQuery ?? ""

        do {
            // Tải SONG SONG 6 bảng cốt lõi (bỏ tải hàng loạt `customer_photos` -> chỉ tải khi bấm vào khách hàng!)
            async let remoteCashiersTask = fetchAllRows(table: "cashiers", orderBy: "updated_at.desc", extraQuery: cashiersQuery, baseURL: baseURL, apiKey: apiKey)
            async let remoteCustomersTask = fetchAllRows(table: "customers", orderBy: "updated_at.desc", extraQuery: customersQuery, baseURL: baseURL, apiKey: apiKey)
            async let remoteBatchesTask = fetchAllRows(table: "handover_batches", orderBy: "handover_time.desc", extraQuery: batchesQuery, baseURL: baseURL, apiKey: apiKey)
            async let remoteOrdersTask = fetchAllRows(table: "orders", orderBy: "delivery_time.desc", extraQuery: ordersQuery, baseURL: baseURL, apiKey: apiKey)
            async let remotePromisesTask = fetchAllRows(table: "customer_promises", orderBy: "updated_at.desc", extraQuery: promisesQuery, baseURL: baseURL, apiKey: apiKey)
            async let remoteInterestsTask = fetchAllRows(table: "customer_interests", orderBy: "updated_at.desc", extraQuery: interestsQuery, baseURL: baseURL, apiKey: apiKey)

            let (remoteCashiers, remoteCustomers, remoteBatches, remoteOrders, remotePromises, remoteInterests) = try await (
                remoteCashiersTask,
                remoteCustomersTask,
                remoteBatchesTask,
                remoteOrdersTask,
                remotePromisesTask,
                remoteInterestsTask
            )

            // Parse JSON sang struct Swift trước rồi gom toàn bộ ghi SQLite vào 1 Transaction duy nhất
            let parsedCashiers = remoteCashiers.compactMap(parseRemoteCashier)
            let parsedCustomers = remoteCustomers.compactMap(parseRemoteCustomer)
            let parsedBatches = remoteBatches.compactMap(parseRemoteHandoverBatch)
            let parsedOrders = remoteOrders.compactMap(parseRemoteOrder)
            let parsedPromises = remotePromises.compactMap(parseRemoteCustomerPromise)
            let parsedInterests = remoteInterests.compactMap(parseRemoteCustomerInterest)

            let localCashiers = parsedCashiers.isEmpty ? [:] : Dictionary(DatabaseManager.shared.fetchAllCashiers().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            let localCustomers = parsedCustomers.isEmpty ? [:] : Dictionary(DatabaseManager.shared.fetchAllCustomers().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            let localBatches = parsedBatches.isEmpty ? [:] : Dictionary(DatabaseManager.shared.fetchAllHandoverBatches().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            let localOrders = parsedOrders.isEmpty ? [:] : Dictionary(DatabaseManager.shared.fetchAllOrders().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            let localPromises = parsedPromises.isEmpty ? [:] : Dictionary(DatabaseManager.shared.fetchAllCustomerPromises().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            let localInterests = parsedInterests.isEmpty ? [:] : Dictionary(DatabaseManager.shared.fetchAllCustomerInterests().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })

            // Lọc chỉ các dòng thực sự mới hoặc thay đổi (bỏ qua ghi đĩa nếu local đã SYNCED & khớp updatedAt!)
            var cashiersToWrite: [Cashier] = []
            for remote in parsedCashiers {
                if let local = localCashiers[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 && local.name == remote.name && local.isActive == remote.isActive {
                        continue
                    }
                }
                cashiersToWrite.append(remote)
            }

            var customersToWrite: [Customer] = []
            for remote in parsedCustomers {
                if let local = localCustomers[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 {
                        continue
                    }
                }
                customersToWrite.append(remote)
            }

            var batchesToWrite: [HandoverBatch] = []
            for var remote in parsedBatches {
                if let local = localBatches[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 {
                        continue
                    }
                    remote.collageLocalPath = local.collageLocalPath
                }
                batchesToWrite.append(remote)
            }

            var ordersToWrite: [Order] = []
            for var remote in parsedOrders {
                if let local = localOrders[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 {
                        continue
                    }
                    remote.localImagePath = local.localImagePath
                    remote.originalBatchImagePath = local.originalBatchImagePath
                }
                ordersToWrite.append(remote)
            }

            // Tránh lỗi SQLite rc=19 (FOREIGN KEY constraint failed) khi lịch hẹn/chào hàng gắn với đơn cũ >7 ngày chưa tải về máy
            var knownCustomerIds = Set<String>()
            var knownCustomerPhones = Set<String>()
            var knownOrderIds = Set<String>()
            if !parsedPromises.isEmpty || !parsedInterests.isEmpty {
                let existingCustomers = localCustomers.isEmpty ? DatabaseManager.shared.fetchAllCustomers() : Array(localCustomers.values)
                for c in existingCustomers {
                    knownCustomerIds.insert(c.id)
                    let p = c.normalizedPhone
                    if !p.isEmpty { knownCustomerPhones.insert(p) }
                }
                for c in customersToWrite {
                    knownCustomerIds.insert(c.id)
                    let p = c.normalizedPhone
                    if !p.isEmpty { knownCustomerPhones.insert(p) }
                }
                if !parsedPromises.isEmpty {
                    let existingOrders = localOrders.isEmpty ? DatabaseManager.shared.fetchAllOrders() : Array(localOrders.values)
                    for o in existingOrders { knownOrderIds.insert(o.id) }
                    for o in ordersToWrite { knownOrderIds.insert(o.id) }
                }
            }

            var promisesToWrite: [CustomerPromise] = []
            for var remote in parsedPromises {
                if let local = localPromises[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 {
                        continue
                    }
                }
                if let cid = remote.customerId, !knownCustomerIds.contains(cid) {
                    remote.customerId = nil
                }
                if let phone = remote.customerPhone {
                    let cleanPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
                    if cleanPhone.isEmpty || !knownCustomerPhones.contains(cleanPhone) {
                        remote.customerPhone = nil
                    } else {
                        remote.customerPhone = cleanPhone
                    }
                }
                if let oid = remote.orderId, !knownOrderIds.contains(oid) {
                    remote.orderId = nil
                }
                promisesToWrite.append(remote)
            }

            var interestsToWrite: [CustomerInterest] = []
            for var remote in parsedInterests {
                if let local = localInterests[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 {
                        continue
                    }
                }
                if let cid = remote.customerId, !knownCustomerIds.contains(cid) {
                    remote.customerId = nil
                }
                if let phone = remote.customerPhone {
                    let cleanPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
                    if cleanPhone.isEmpty || !knownCustomerPhones.contains(cleanPhone) {
                        remote.customerPhone = nil
                    } else {
                        remote.customerPhone = cleanPhone
                    }
                }
                interestsToWrite.append(remote)
            }

            let anyToWrite = !cashiersToWrite.isEmpty || !customersToWrite.isEmpty ||
                !batchesToWrite.isEmpty || !ordersToWrite.isEmpty || !promisesToWrite.isEmpty || !interestsToWrite.isEmpty

            if anyToWrite {
                // Ghi theo đúng thứ tự FK Cha -> Con trong 1 Transaction SQLite nguyên tử duy nhất
                DatabaseManager.shared.performInTransaction {
                    for item in cashiersToWrite { DatabaseManager.shared.upsertCashier(item) }
                    for item in customersToWrite { DatabaseManager.shared.upsertCustomer(item) }
                    for item in batchesToWrite { DatabaseManager.shared.upsertHandoverBatch(item) }
                    for item in ordersToWrite { DatabaseManager.shared.upsertOrder(item) }
                    for item in promisesToWrite { DatabaseManager.shared.upsertCustomerPromise(item) }
                    for item in interestsToWrite { DatabaseManager.shared.upsertCustomerInterest(item) }
                }
            }

            summary.restoredCashiers = cashiersToWrite.count
            summary.restoredCustomers = customersToWrite.count
            summary.restoredCustomerPhotos = 0
            summary.restoredBatches = batchesToWrite.count
            summary.restoredOrders = ordersToWrite.count
            summary.restoredPromises = promisesToWrite.count
            summary.restoredInterests = interestsToWrite.count
        } catch {
            summary.errorMessage = error.localizedDescription
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "SupabaseSyncService.pullFromSupabase",
                message: "Tải dữ liệu từ Cloud thất bại",
                detail: error.localizedDescription
            )
        }

        return summary
    }

    /// Tải thêm các đơn cũ hơn (trước mốc `before`) theo yêu cầu khi người dùng kéo xuống / cần xem lịch sử cũ
    func pullOlderOrders(
        settings: AppSettings,
        before: Date,
        limit: Int = 80
    ) async -> (restoredCount: Int, fetchedCount: Int, oldestFetchedDate: Date?, hasMore: Bool, errorMessage: String?) {
        guard settings.isSupabaseConfigured else {
            return (0, 0, nil, false, "Chưa cấu hình Supabase.")
        }
        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()
        let beforeEncoded = postgrestEncodedTimestamp(before)

        do {
            let remoteRows = try await fetchAllRows(
                table: "orders",
                orderBy: "delivery_time.desc",
                extraQuery: "delivery_time=lt.\(beforeEncoded)",
                maxRows: limit,
                baseURL: baseURL,
                apiKey: apiKey
            )
            let parsedOrders = remoteRows.compactMap(parseRemoteOrder)
            let oldestDate = parsedOrders.map(\.deliveryTime).min()
            let hasMore = remoteRows.count >= limit

            guard !parsedOrders.isEmpty else {
                return (0, 0, nil, false, nil)
            }

            let localOrders = Dictionary(DatabaseManager.shared.fetchAllOrders().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            var ordersToWrite: [Order] = []
            for var remote in parsedOrders {
                if let local = localOrders[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt { continue }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 { continue }
                    remote.localImagePath = local.localImagePath
                    remote.originalBatchImagePath = local.originalBatchImagePath
                }
                ordersToWrite.append(remote)
            }

            // Kéo kèm các đợt nộp tiền tương ứng nếu đơn cũ tham chiếu batch chưa có trên máy
            let localBatchIds = Set(DatabaseManager.shared.fetchAllHandoverBatches().map(\.id))
            let missingBatchIds = Array(Set(ordersToWrite.compactMap(\.handoverBatchId).filter { !$0.isEmpty && !localBatchIds.contains($0) }))
            var batchesToWrite: [HandoverBatch] = []
            if !missingBatchIds.isEmpty {
                let joined = missingBatchIds.map { "\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" }.joined(separator: ",")
                if let encoded = joined.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                    let remoteBatchRows = (try? await fetchAllRows(
                        table: "handover_batches",
                        orderBy: "handover_time.desc",
                        extraQuery: "id=in.(\(encoded))",
                        maxRows: missingBatchIds.count,
                        baseURL: baseURL,
                        apiKey: apiKey
                    )) ?? []
                    batchesToWrite = remoteBatchRows.compactMap(parseRemoteHandoverBatch)
                }
            }

            if !ordersToWrite.isEmpty || !batchesToWrite.isEmpty {
                DatabaseManager.shared.performInTransaction {
                    for b in batchesToWrite { DatabaseManager.shared.upsertHandoverBatch(b) }
                    for o in ordersToWrite { DatabaseManager.shared.upsertOrder(o) }
                }
            }

            return (ordersToWrite.count, parsedOrders.count, oldestDate, hasMore, nil)
        } catch {
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "SupabaseSyncService.pullOlderOrders",
                message: "Tải thêm đơn cũ từ Cloud thất bại",
                detail: error.localizedDescription
            )
            return (0, 0, nil, true, error.localizedDescription)
        }
    }

    /// Tải toàn bộ các đơn có đánh dấu phản ánh lệch km (siêu nhẹ, đảm bảo tổng hợp cuối tháng đủ 100%)
    func pullDistanceComplaintOrders(settings: AppSettings) async -> (restoredCount: Int, errorMessage: String?) {
        guard settings.isSupabaseConfigured else { return (0, "Chưa cấu hình Supabase.") }
        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()

        do {
            let rows = try await fetchAllRows(
                table: "orders",
                orderBy: "delivery_time.desc",
                extraQuery: "needs_distance_complaint=eq.true",
                baseURL: baseURL,
                apiKey: apiKey
            )
            let parsed = rows.compactMap(parseRemoteOrder)
            guard !parsed.isEmpty else { return (0, nil) }

            let localOrders = Dictionary(DatabaseManager.shared.fetchAllOrders().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            var toWrite: [Order] = []
            for var remote in parsed {
                if let local = localOrders[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt { continue }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 { continue }
                    remote.localImagePath = local.localImagePath
                    remote.originalBatchImagePath = local.originalBatchImagePath
                }
                toWrite.append(remote)
            }
            if !toWrite.isEmpty {
                DatabaseManager.shared.performInTransaction {
                    for o in toWrite { DatabaseManager.shared.upsertOrder(o) }
                }
            }
            return (toWrite.count, nil)
        } catch {
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "SupabaseSyncService.pullDistanceComplaintOrders",
                message: "Tải danh sách phản ánh lệch km thất bại",
                detail: error.localizedDescription
            )
            return (0, error.localizedDescription)
        }
    }

    /// Tải danh sách ảnh nhà (`customer_photos`) THEO YÊU CẦU chỉ khi người dùng bấm mở đúng khách hàng đó!
    func pullCustomerPhotos(
        settings: AppSettings,
        customerId: String,
        customerPhone: String?
    ) async -> (restoredCount: Int, errorMessage: String?) {
        guard settings.isSupabaseConfigured, !customerId.isEmpty else { return (0, nil) }
        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()

        let cleanPhone = (customerPhone ?? "").normalizedVNPhone
        let safeId = postgrestEncodedValue(customerId)
        let filterQuery: String
        if !cleanPhone.isEmpty {
            let safePhone = postgrestEncodedValue(cleanPhone)
            filterQuery = "or=(customer_id.eq.\(safeId),customer_phone.eq.\(safePhone))"
        } else {
            filterQuery = "customer_id=eq.\(safeId)"
        }

        do {
            let rows = try await fetchAllRows(
                table: "customer_photos",
                orderBy: "sort_order.asc",
                extraQuery: filterQuery,
                baseURL: baseURL,
                apiKey: apiKey
            )
            let parsed = rows.compactMap(parseRemoteCustomerPhoto)
            guard !parsed.isEmpty else { return (0, nil) }

            let localPhotos = Dictionary(DatabaseManager.shared.fetchAllCustomerPhotos().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            var toWrite: [CustomerPhoto] = []
            for var remote in parsed {
                if let local = localPhotos[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt { continue }
                    if local.syncStatus == .synced && abs(local.updatedAt.timeIntervalSince(remote.updatedAt)) < 0.5 && local.cloudUrl == remote.cloudUrl {
                        continue
                    }
                    remote.localPath = local.localPath
                }
                toWrite.append(remote)
            }
            if !toWrite.isEmpty {
                DatabaseManager.shared.performInTransaction {
                    for p in toWrite { DatabaseManager.shared.upsertCustomerPhoto(p) }
                }
            }
            return (toWrite.count, nil)
        } catch {
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "SupabaseSyncService.pullCustomerPhotos",
                message: "Tải ảnh nhà khách từ Cloud thất bại",
                detail: error.localizedDescription
            )
            return (0, error.localizedDescription)
        }
    }

    private func postgrestEncodedTimestamp(_ date: Date) -> String {
        let raw = date.iso8601String
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~:")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    private func postgrestEncodedValue(_ raw: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    // MARK: - Private Upsert Payloads (Exact 100% Schema Parity)

    private func jsonNullable<T>(_ value: T?) -> Any {
        if let value = value { return value }
        return NSNull()
    }

    private func cashierPayload(_ c: Cashier) -> [String: Any] {
        [
            "id": c.id,
            "name": c.name,
            "is_safe_deposit": c.isSafeDeposit,
            "is_active": c.isSafeDeposit ? true : c.isActive,
            "created_at": c.createdAt.iso8601String,
            "updated_at": c.updatedAt.iso8601String
        ]
    }

    private func upsertCashierRow(_ c: Cashier, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/cashiers?on_conflict=id") else { return }
        try await postUpsert(url: url, payload: cashierPayload(c), apiKey: apiKey)
    }

    private func customerPayload(_ c: Customer) -> [String: Any] {
        let cleanPhone = c.normalizedPhone
        return [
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
    }

    private func upsertCustomerRow(_ c: Customer, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customers?on_conflict=id") else { return }
        try await postUpsert(url: url, payload: customerPayload(c), apiKey: apiKey)
    }

    private func customerPhotoPayload(_ p: CustomerPhoto) -> [String: Any] {
        let fkPhone = (p.customerPhone ?? "").normalizedVNPhone
        return [
            "id": p.id,
            "customer_id": p.customerId,
            "customer_phone": jsonNullable(fkPhone.isEmpty ? nil : fkPhone),
            "cloud_url": jsonNullable(p.cloudUrl),
            "sort_order": p.sortOrder,
            "created_at": p.createdAt.iso8601String,
            "updated_at": p.updatedAt.iso8601String
        ]
    }

    private func upsertCustomerPhotoRow(_ p: CustomerPhoto, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customer_photos?on_conflict=id") else { return }
        try await postUpsert(url: url, payload: customerPhotoPayload(p), apiKey: apiKey)
    }

    private func handoverBatchPayload(_ b: HandoverBatch) -> [String: Any] {
        [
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
    }

    private func upsertHandoverBatchRow(_ b: HandoverBatch, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/handover_batches?on_conflict=id") else { return }
        try await postUpsert(url: url, payload: handoverBatchPayload(b), apiKey: apiKey)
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
        guard let regex = Self.complaintMarkerRegex,
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let fullRange = Range(match.range, in: raw) else {
            return raw
        }
        return String(raw[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractComplaintMarker(from raw: String) -> (cleanNote: String, flagged: Bool, sys: Double?, act: Double?, resolved: Bool, cNote: String) {
        guard raw.contains("[[KM_PA:"),
              let regex = Self.complaintMarkerRegex,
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

    private func orderPayload(_ o: Order, legacyFallback: Bool) -> [String: Any] {
        let fkPhone = (o.customerPhone ?? "").normalizedVNPhone
        let cleanNote = stripComplaintMarker(from: o.note)
        var payload: [String: Any] = [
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
            "note": legacyFallback ? encodeComplaintFallbackNote(baseNote: cleanNote, order: o) : cleanNote,
            "staff_code": o.staffCode,
            "customer_paid": o.customerPaid,
            "created_at": o.createdAt.iso8601String,
            "updated_at": o.updatedAt.iso8601String
        ]
        if !legacyFallback {
            payload["needs_distance_complaint"] = o.needsDistanceComplaint
            payload["system_distance_km"] = o.systemDistanceKm.map { $0 as Any } ?? NSNull()
            payload["actual_distance_km"] = o.actualDistanceKm.map { $0 as Any } ?? NSNull()
            payload["distance_complaint_note"] = o.distanceComplaintNote
            payload["distance_complaint_resolved"] = o.distanceComplaintResolved
        }
        return payload
    }

    private func upsertOrderRow(_ o: Order, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/orders?on_conflict=id") else { return }
        do {
            try await postUpsert(url: url, payload: orderPayload(o, legacyFallback: false), apiKey: apiKey)
        } catch {
            if isMissingDistanceColumnError(error) {
                try await postUpsert(url: url, payload: orderPayload(o, legacyFallback: true), apiKey: apiKey)
            } else {
                throw error
            }
        }
    }

    private func customerPromisePayload(_ p: CustomerPromise) -> [String: Any] {
        let fkPhone = (p.customerPhone ?? "").normalizedVNPhone
        return [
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
    }

    private func upsertCustomerPromiseRow(_ p: CustomerPromise, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customer_promises?on_conflict=id") else { return }
        try await postUpsert(url: url, payload: customerPromisePayload(p), apiKey: apiKey)
    }

    private func customerInterestPayload(_ item: CustomerInterest) -> [String: Any] {
        let fkPhone = (item.customerPhone ?? "").normalizedVNPhone
        return [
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
    }

    private func upsertCustomerInterestRow(_ item: CustomerInterest, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customer_interests?on_conflict=id") else { return }
        try await postUpsert(url: url, payload: customerInterestPayload(item), apiKey: apiKey)
    }

    /// Đẩy nhanh cả đợt (tối đa 80 dòng/POST) dùng `return=minimal` — nhanh gấp 10-20 lần trên 4G!
    private func batchUpsertIfPossible(
        table: String,
        payloads: [[String: Any]],
        baseURL: String,
        apiKey: String
    ) async -> Bool {
        guard !payloads.isEmpty,
              let url = URL(string: "\(baseURL)/rest/v1/\(table)?on_conflict=id") else { return false }
        let chunkSize = 80
        var offset = 0
        while offset < payloads.count {
            let end = min(offset + chunkSize, payloads.count)
            let slice = Array(payloads[offset..<end])
            do {
                try await postBatchUpsert(url: url, payloads: slice, apiKey: apiKey)
            } catch {
                return false
            }
            offset = end
        }
        return true
    }

    private func postBatchUpsert(url: URL, payloads: [[String: Any]], apiKey: String) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyAuthHeaders(to: &request, apiKey: apiKey)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 30
        request.httpBody = try JSONSerialization.data(withJSONObject: payloads)

        let (respData, response) = try await CellularHTTPClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseREST", code: status, userInfo: [NSLocalizedDescriptionKey: "Batch upsert lỗi (\(status)): \(msg.prefix(200))"])
        }
    }

    // MARK: - Private Network & Parsers

    private func deleteRemoteBatch(table: String, ids: [String], baseURL: String, apiKey: String) async throws {
        let chunkSize = 80
        var offset = 0
        while offset < ids.count {
            let slice = Array(ids[offset..<min(offset + chunkSize, ids.count)])
            let joined = slice.map { "\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" }.joined(separator: ",")
            guard let encoded = joined.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "\(baseURL)/rest/v1/\(table)?id=in.(\(encoded))") else {
                offset += chunkSize
                continue
            }
            var request = URLRequest(url: url)
            request.httpMethod = "DELETE"
            applyAuthHeaders(to: &request, apiKey: apiKey)
            request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            request.timeoutInterval = 25

            let (respData, response) = try await CellularHTTPClient.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) || http.statusCode == 404 else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let msg = String(data: respData, encoding: .utf8) ?? ""
                throw NSError(domain: "SupabaseDelete", code: status, userInfo: [NSLocalizedDescriptionKey: "Xóa batch \(table) lỗi (\(status)): \(msg.prefix(180))"])
            }
            offset += chunkSize
        }
    }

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
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 25
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (respData, response) = try await CellularHTTPClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseREST", code: status, userInfo: [NSLocalizedDescriptionKey: "Upsert lỗi (\(status)): \(msg.prefix(200))"])
        }
    }

    private func fetchAllRows(
        table: String,
        orderBy: String,
        extraQuery: String = "",
        maxRows: Int? = nil,
        baseURL: String,
        apiKey: String
    ) async throws -> [[String: Any]] {
        var allRows: [[String: Any]] = []
        let defaultPageSize = 1000
        var offset = 0
        let querySuffix = extraQuery.isEmpty ? "" : "&\(extraQuery)"

        while true {
            let remaining = maxRows.map { max(0, $0 - allRows.count) }
            if let rem = remaining, rem <= 0 { break }
            let pageSize = remaining.map { min(defaultPageSize, $0) } ?? defaultPageSize

            guard let url = URL(string: "\(baseURL)/rest/v1/\(table)?select=*&order=\(orderBy)\(querySuffix)") else { break }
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
                if (http.statusCode == 404 || msg.contains("PGRST205")) &&
                    (table == "customer_promises" || table == "customer_interests") {
                    return []
                }
                throw NSError(domain: "SupabasePull", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Tải \(table) lỗi (\(http.statusCode)): \(msg.prefix(180))"])
            }
            guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { break }
            allRows.append(contentsOf: rows)
            if rows.count < pageSize { break }
            if let cap = maxRows, allRows.count >= cap { break }
            offset += pageSize
        }
        return allRows
    }

    private func parseSupabaseISO8601(_ value: Any?) -> Date? {
        guard let str = value as? String, !str.isEmpty else { return nil }
        Self.isoLock.lock()
        let parsed = Self.isoWithFrac.date(from: str) ?? Self.isoPlain.date(from: str)
        Self.isoLock.unlock()
        return parsed
    }

    private func parseRemoteCashier(_ row: [String: Any]) -> Cashier? {
        guard let id = row["id"] as? String, !id.isEmpty,
              let name = row["name"] as? String, !name.isEmpty else { return nil }
        let isSafe = row["is_safe_deposit"] as? Bool ?? false
        let isActive = isSafe ? true : (row["is_active"] as? Bool ?? true)
        return Cashier(
            id: id,
            name: name,
            isSafeDeposit: isSafe,
            isActive: isActive,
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
