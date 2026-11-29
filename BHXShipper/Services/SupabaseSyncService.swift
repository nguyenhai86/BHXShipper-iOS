import Foundation

struct SyncSummary {
    var syncedCustomers: Int = 0
    var syncedOrders: Int = 0
    var deletedCount: Int = 0
    var failedCount: Int = 0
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
                // Cắt bớt URL cũ nếu người dùng vừa xóa bớt ảnh nhà trên máy
                var cloudUrls = Array(customer.houseImageCloudUrls.prefix(customer.houseImageLocalPaths.count))
                for (index, localPath) in customer.houseImageLocalPaths.enumerated() {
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
            "shipping_fee": o.shippingFee,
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
}
