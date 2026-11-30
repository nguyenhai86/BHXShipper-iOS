import Foundation

struct SyncSummary {
    var syncedCustomers: Int = 0
    var syncedOrders: Int = 0
    var deletedCount: Int = 0
    var failedCount: Int = 0
    var errorMessage: String? = nil
}

struct PullSummary {
    var restoredCustomers: Int = 0
    var restoredOrders: Int = 0
    var skippedLocalNewer: Int = 0
    var errorMessage: String? = nil
}

final class SupabaseSyncService {
    static let shared = SupabaseSyncService()

    private init() {}

    /// Đồng bộ đầy đủ 3 chiều thay đổi: XÓA (DELETE) + CẬP NHẬT / THÊM MỚI (UPSERT on_conflict=id) + ẢNH
    func syncPending(settings: AppSettings) async -> SyncSummary {
        var summary = SyncSummary()
        guard settings.isSupabaseConfigured else {
            summary.errorMessage = "Chưa bật hoặc chưa cấu hình Supabase trong Cài đặt."
            return summary
        }

        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()

        // 1. Xử lý các bản ghi đã XÓA trên iPhone (xóa orders trước, customers sau để không vướng khóa ngoại)
        let pendingDeletions = DatabaseManager.shared.fetchPendingDeletions()
            .sorted { a, b in
                if a.tableName == b.tableName { return a.deletedAt < b.deletedAt }
                return a.tableName == "orders"
            }

        for item in pendingDeletions {
            do {
                try await deleteRow(table: item.tableName, id: item.recordId, baseURL: baseURL, apiKey: apiKey)
                DatabaseManager.shared.removePendingDeletion(table: item.tableName, recordId: item.recordId)
                summary.deletedCount += 1
            } catch {
                summary.failedCount += 1
                summary.errorMessage = error.localizedDescription
            }
        }

        // 2. Đồng bộ Khách hàng (INSERT mới + UPDATE thay đổi tên, SĐT, ghi chú, màu AI, tọa độ, ảnh nhà)
        let pendingCustomers = DatabaseManager.shared.fetchPendingSyncCustomers()
        for var customer in pendingCustomers {
            do {
                var cloudUrls = customer.houseImageCloudUrls
                for (index, localPath) in customer.houseImageLocalPaths.enumerated() where !localPath.isEmpty {
                    if index < cloudUrls.count && !cloudUrls[index].isEmpty {
                        continue
                    }
                    if let data = ImageStorageService.shared.loadJPEGData(relativePath: localPath) {
                        let fileName = URL(fileURLWithPath: localPath).lastPathComponent
                        let remotePath = "\(customer.id)/\(fileName)"
                        let publicUrl = try await uploadImage(
                            data: data,
                            bucket: "house-photos",
                            remotePath: remotePath,
                            baseURL: baseURL,
                            apiKey: apiKey
                        )
                        if index < cloudUrls.count {
                            cloudUrls[index] = publicUrl
                        } else {
                            cloudUrls.append(publicUrl)
                        }
                    }
                }

                customer.houseImageCloudUrls = cloudUrls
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

        // 3. Đồng bộ Đơn hàng (INSERT mới + UPDATE mọi thay đổi trạng thái, nộp thu ngân, thanh toán, sửa số tiền, hủy đơn...)
        let pendingOrders = DatabaseManager.shared.fetchPendingSyncOrders()
        for var order in pendingOrders {
            do {
                if let localPath = order.localImagePath,
                   (order.cloudImageUrl == nil || order.cloudImageUrl?.isEmpty == true),
                   let data = ImageStorageService.shared.loadJPEGData(relativePath: localPath) {
                    let fileName = URL(fileURLWithPath: localPath).lastPathComponent
                    let remotePath = "\(order.id)/\(fileName)"
                    let publicUrl = try await uploadImage(
                        data: data,
                        bucket: "receipts",
                        remotePath: remotePath,
                        baseURL: baseURL,
                        apiKey: apiKey
                    )
                    order.cloudImageUrl = publicUrl
                }

                try await upsertOrderRow(order, baseURL: baseURL, apiKey: apiKey)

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

        return summary
    }

    func testConnection(settings: AppSettings) async -> Result<String, Error> {
        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !baseURL.isEmpty, !apiKey.isEmpty,
              let url = URL(string: "\(baseURL)/rest/v1/orders?select=id&limit=1") else {
            return .failure(NSError(domain: "Supabase", code: 400, userInfo: [NSLocalizedDescriptionKey: "Vui lòng nhập đầy đủ Supabase URL và Publishable / Anon Key."]))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyAuthHeaders(to: &request, apiKey: apiKey)
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw NSError(domain: "Supabase", code: 500, userInfo: [NSLocalizedDescriptionKey: "Không nhận được phản hồi từ Supabase."])
            }
            if (200...299).contains(http.statusCode) {
                return .success("Kết nối Supabase thành công! Bảng dữ liệu đã sẵn sàng.")
            } else {
                let body = String(data: data, encoding: .utf8) ?? ""
                throw NSError(domain: "Supabase", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Lỗi HTTP \(http.statusCode): \(body.prefix(240))"])
            }
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Private REST & Storage Calls

    /// Hỗ trợ chuẩn cả Supabase Publishable Key mới (sb_publishable_...) lẫn Legacy Anon JWT Key (eyJ...)
    private func applyAuthHeaders(to request: inout URLRequest, apiKey: String) {
        let cleanKey = apiKey.components(separatedBy: .whitespacesAndNewlines).joined()
        request.setValue(cleanKey, forHTTPHeaderField: "apikey")
        if cleanKey.hasPrefix("eyJ") {
            request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        }
    }

    private func normalizedBaseURL(_ raw: String) -> String {
        let cleaned = raw.components(separatedBy: .whitespacesAndNewlines).joined()
        if let components = URLComponents(string: cleaned),
           let scheme = components.scheme,
           let host = components.host,
           !host.isEmpty {
            return "\(scheme)://\(host)"
        }
        var s = cleaned
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    private func deleteRow(table: String, id: String, baseURL: String, apiKey: String) async throws {
        guard let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(baseURL)/rest/v1/\(table)?id=eq.\(encodedId)") else {
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        applyAuthHeaders(to: &request, apiKey: apiKey)
        request.timeoutInterval = 20

        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseDelete", code: status, userInfo: [NSLocalizedDescriptionKey: "Xóa trên Supabase thất bại (\(status)): \(msg.prefix(200))"])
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

        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseStorage", code: status, userInfo: [NSLocalizedDescriptionKey: "Upload ảnh thất bại (\(status)): \(msg.prefix(200))"])
        }

        return "\(baseURL)/storage/v1/object/public/\(bucket)/\(remotePath)"
    }

    private func upsertCustomerRow(_ c: Customer, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/customers?on_conflict=id") else { return }

        // Gửi rõ NSNull() cho trường bị xóa trắng để Supabase cập nhật xóa sạch thay vì giữ giá trị cũ
        let payload: [String: Any] = [
            "id": c.id,
            "name": c.name,
            "phone": c.normalizedPhone,
            "zalo_name": c.zaloName,
            "zalo_link": c.effectiveZaloURL,
            "address": c.address,
            "latitude": c.latitude ?? NSNull(),
            "longitude": c.longitude ?? NSNull(),
            "map_url": c.mapUrl,
            "note": c.note,
            "severity": c.severity.rawValue,
            "ai_warning_summary": c.aiWarningSummary,
            "tags": c.tags,
            "house_image_cloud_urls": c.houseImageCloudUrls,
            "loyalty_barcode": c.loyaltyBarcode,
            "loyalty_barcode_format": c.loyaltyBarcodeFormat.rawValue,
            "created_at": c.createdAt.iso8601String,
            "updated_at": c.updatedAt.iso8601String
        ]

        try await postUpsert(url: url, payload: payload, apiKey: apiKey)
    }

    private func upsertOrderRow(_ o: Order, baseURL: String, apiKey: String) async throws {
        guard let url = URL(string: "\(baseURL)/rest/v1/orders?on_conflict=id") else { return }

        let payload: [String: Any] = [
            "id": o.id,
            "customer_id": o.customerId ?? NSNull(),
            "batch_capture_id": o.batchCaptureId ?? NSNull(),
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
            "handover_time": o.handoverTime?.iso8601String ?? NSNull(),
            "cloud_image_url": o.cloudImageUrl ?? NSNull(),
            "ocr_status": o.ocrStatus.rawValue,
            "note": o.note,
            "staff_code": o.staffCode,
            "created_at": o.createdAt.iso8601String,
            "updated_at": o.updatedAt.iso8601String
        ]

        try await postUpsert(url: url, payload: payload, apiKey: apiKey)
    }

    private func postUpsert(url: URL, payload: [String: Any], apiKey: String) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyAuthHeaders(to: &request, apiKey: apiKey)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Dùng return=representation để xác minh chắc chắn Supabase đã INSERT/UPDATE thành công dòng dữ liệu (không bị RLS chặn im lặng!)
        request.setValue("resolution=merge-duplicates,return=representation", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 25
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseREST", code: status, userInfo: [NSLocalizedDescriptionKey: "Cập nhật bảng thất bại (\(status)): \(msg.prefix(240))"])
        }

        if let arr = try? JSONSerialization.jsonObject(with: respData) as? [[String: Any]], arr.isEmpty {
            throw NSError(
                domain: "SupabaseRLS",
                code: 403,
                userInfo: [NSLocalizedDescriptionKey: "Supabase không cập nhật dòng (kiểm tra tắt RLS hoặc chạy lại SQL trong Cài đặt)."]
            )
        }
    }

    // MARK: - 2-Way Sync: Pull / Restore All Customers & Orders from Supabase

    func pullFromSupabase(settings: AppSettings) async -> PullSummary {
        var summary = PullSummary()
        guard settings.isSupabaseConfigured else {
            summary.errorMessage = "Chưa bật hoặc chưa cấu hình Supabase trong Cài đặt."
            return summary
        }

        let baseURL = normalizedBaseURL(settings.supabaseUrl)
        let apiKey = settings.supabaseAnonKey.components(separatedBy: .whitespacesAndNewlines).joined()

        do {
            // 1. Tải toàn bộ Customers từ Supabase
            let remoteCustomerDicts = try await fetchAllRows(table: "customers", orderBy: "updated_at.desc", baseURL: baseURL, apiKey: apiKey)
            let localCustomers = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllCustomers().map { ($0.id, $0) })

            for row in remoteCustomerDicts {
                guard let remote = parseRemoteCustomer(row) else { continue }
                if let local = localCustomers[remote.id] {
                    // Không ghi đè nếu máy đang có thay đổi cục bộ mới hơn chưa đẩy lên
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    var merged = remote
                    merged.houseImageLocalPaths = local.houseImageLocalPaths
                    merged.syncStatus = .synced
                    DatabaseManager.shared.upsertCustomer(merged)
                } else {
                    DatabaseManager.shared.upsertCustomer(remote)
                }
                summary.restoredCustomers += 1
            }

            // 2. Tải toàn bộ Orders từ Supabase
            let remoteOrderDicts = try await fetchAllRows(table: "orders", orderBy: "delivery_time.desc", baseURL: baseURL, apiKey: apiKey)
            let localOrders = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchAllOrders().map { ($0.id, $0) })

            for row in remoteOrderDicts {
                guard let remote = parseRemoteOrder(row) else { continue }
                if let local = localOrders[remote.id] {
                    if local.syncStatus == .pending && local.updatedAt > remote.updatedAt {
                        summary.skippedLocalNewer += 1
                        continue
                    }
                    var merged = remote
                    merged.localImagePath = local.localImagePath
                    merged.originalBatchImagePath = local.originalBatchImagePath
                    merged.syncStatus = .synced
                    DatabaseManager.shared.upsertOrder(merged)
                } else {
                    DatabaseManager.shared.upsertOrder(remote)
                }
                summary.restoredOrders += 1
            }
        } catch {
            summary.errorMessage = error.localizedDescription
        }

        return summary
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

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw NSError(domain: "SupabasePull", code: 500, userInfo: [NSLocalizedDescriptionKey: "Không nhận được phản hồi từ Supabase."])
            }
            // HTTP 416 Range Not Satisfiable = hết dữ liệu
            if http.statusCode == 416 { break }
            guard (200...299).contains(http.statusCode) else {
                let msg = String(data: data, encoding: .utf8) ?? ""
                throw NSError(domain: "SupabasePull", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Tải bảng \(table) lỗi (\(http.statusCode)): \(msg.prefix(200))"])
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
        if let d = plain.date(from: str) { return d }
        return nil
    }

    private func parseRemoteCustomer(_ row: [String: Any]) -> Customer? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        return Customer(
            id: id,
            name: row["name"] as? String ?? "",
            phone: (row["phone"] as? String ?? "").normalizedVNPhone,
            zaloName: row["zalo_name"] as? String ?? "",
            zaloLink: row["zalo_link"] as? String ?? "",
            address: row["address"] as? String ?? "",
            latitude: row["latitude"] as? Double,
            longitude: row["longitude"] as? Double,
            mapUrl: row["map_url"] as? String ?? "",
            note: row["note"] as? String ?? "",
            severity: CustomerSeverity(rawValue: row["severity"] as? String ?? "neutral") ?? .neutral,
            aiWarningSummary: row["ai_warning_summary"] as? String ?? "",
            tags: row["tags"] as? [String] ?? [],
            houseImageLocalPaths: [],
            houseImageCloudUrls: row["house_image_cloud_urls"] as? [String] ?? [],
            loyaltyBarcode: row["loyalty_barcode"] as? String ?? "",
            loyaltyBarcodeFormat: LoyaltyBarcodeFormat(rawValue: row["loyalty_barcode_format"] as? String ?? "CODE128") ?? .code128,
            syncStatus: .synced,
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }

    private func parseRemoteOrder(_ row: [String: Any]) -> Order? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        return Order(
            id: id,
            customerId: row["customer_id"] as? String,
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
            note: row["note"] as? String ?? "",
            staffCode: row["staff_code"] as? String ?? "",
            createdAt: parseSupabaseISO8601(row["created_at"]) ?? Date(),
            updatedAt: parseSupabaseISO8601(row["updated_at"]) ?? Date()
        )
    }
}
