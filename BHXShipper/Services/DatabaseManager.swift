import Foundation
import SQLite3

struct PendingDeletion: Equatable {
    let tableName: String
    let recordId: String
    let deletedAt: Date
}

final class DatabaseManager {
    static let shared = DatabaseManager()

    private var db: OpaquePointer?
    private let lock = NSLock()
    private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private init() {
        openDatabase()
        createTables()
    }

    deinit {
        if let db = db {
            sqlite3_close(db)
        }
    }

    private func databaseURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Database", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("bhx_shipper.sqlite")
    }

    private func openDatabase() {
        let path = databaseURL().path
        if sqlite3_open_v2(path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            print("[DB] Failed to open database at \(path)")
        }
        exec("PRAGMA journal_mode = WAL;")
        exec("PRAGMA foreign_keys = ON;")
    }

    private func exec(_ sql: String) {
        guard let db = db else { return }
        var errMsg: UnsafeMutablePointer<Int8>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            if let errMsg = errMsg {
                print("[DB] SQL Error: \(String(cString: errMsg))")
                sqlite3_free(errMsg)
            }
        }
    }

    private func createTables() {
        let customersSQL = """
        CREATE TABLE IF NOT EXISTS customers (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL DEFAULT '',
            phone TEXT NOT NULL DEFAULT '',
            zalo_name TEXT NOT NULL DEFAULT '',
            zalo_link TEXT NOT NULL DEFAULT '',
            address TEXT NOT NULL DEFAULT '',
            latitude REAL,
            longitude REAL,
            map_url TEXT NOT NULL DEFAULT '',
            note TEXT NOT NULL DEFAULT '',
            severity TEXT NOT NULL DEFAULT 'neutral',
            ai_warning_summary TEXT NOT NULL DEFAULT '',
            tags_json TEXT NOT NULL DEFAULT '[]',
            house_image_local_paths_json TEXT NOT NULL DEFAULT '[]',
            house_image_cloud_urls_json TEXT NOT NULL DEFAULT '[]',
            loyalty_barcode TEXT NOT NULL DEFAULT '',
            loyalty_barcode_format TEXT NOT NULL DEFAULT 'CODE128',
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_customers_phone ON customers(phone);
        CREATE INDEX IF NOT EXISTS idx_customers_sync ON customers(sync_status);
        """

        let ordersSQL = """
        CREATE TABLE IF NOT EXISTS orders (
            id TEXT PRIMARY KEY,
            customer_id TEXT,
            batch_capture_id TEXT,
            order_type TEXT NOT NULL DEFAULT 'GIAO_HANG',
            payment_method TEXT NOT NULL DEFAULT 'TIEN_MAT',
            status TEXT NOT NULL DEFAULT 'CHO_NOP_TIEN',
            invoice_code TEXT NOT NULL DEFAULT '',
            delivery_code TEXT NOT NULL DEFAULT '',
            delivery_slot TEXT NOT NULL DEFAULT '',
            summary TEXT NOT NULL DEFAULT '',
            delivery_time REAL NOT NULL,
            total_amount INTEGER NOT NULL DEFAULT 0,
            collect_amount INTEGER NOT NULL DEFAULT 0,
            transfer_amount INTEGER NOT NULL DEFAULT 0,
            points_used INTEGER NOT NULL DEFAULT 0,
            customer_name_hint TEXT NOT NULL DEFAULT '',
            customer_phone_hint TEXT NOT NULL DEFAULT '',
            customer_phone_last4 TEXT NOT NULL DEFAULT '',
            receiver_name TEXT NOT NULL DEFAULT '',
            receiver_phone TEXT NOT NULL DEFAULT '',
            delivery_address TEXT NOT NULL DEFAULT '',
            cashier_name TEXT NOT NULL DEFAULT '',
            handover_time REAL,
            local_image_path TEXT,
            cloud_image_url TEXT,
            original_batch_image_path TEXT,
            ocr_status TEXT NOT NULL DEFAULT 'DONE',
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            note TEXT NOT NULL DEFAULT '',
            staff_code TEXT NOT NULL DEFAULT '',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_orders_delivery_time ON orders(delivery_time DESC);
        CREATE INDEX IF NOT EXISTS idx_orders_invoice_code ON orders(invoice_code);
        CREATE INDEX IF NOT EXISTS idx_orders_delivery_code ON orders(delivery_code);
        CREATE INDEX IF NOT EXISTS idx_orders_customer_id ON orders(customer_id);
        CREATE INDEX IF NOT EXISTS idx_orders_sync ON orders(sync_status);
        """

        let deletionsSQL = """
        CREATE TABLE IF NOT EXISTS pending_deletions (
            table_name TEXT NOT NULL,
            record_id TEXT NOT NULL,
            deleted_at REAL NOT NULL,
            PRIMARY KEY (table_name, record_id)
        );
        """

        exec(customersSQL)
        exec(ordersSQL)
        exec(deletionsSQL)

        // Migration an toàn cho máy iPhone đã cài bản cũ (bỏ qua nếu cột đã tồn tại)
        execSilent("ALTER TABLE customers ADD COLUMN loyalty_barcode TEXT NOT NULL DEFAULT '';")
        execSilent("ALTER TABLE customers ADD COLUMN loyalty_barcode_format TEXT NOT NULL DEFAULT 'CODE128';")

        deduplicateCustomersByPhoneInternal()
        deduplicateOrdersByInvoiceCodeInternal()
        exec("CREATE UNIQUE INDEX IF NOT EXISTS idx_customers_phone_unique ON customers(phone) WHERE phone != '';")
        exec("CREATE UNIQUE INDEX IF NOT EXISTS idx_orders_invoice_code_unique ON orders(invoice_code) WHERE invoice_code != '';")
    }

    private func execSilent(_ sql: String) {
        guard let db = db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    /// Tự động dọn đơn trùng mã hóa đơn OV (nếu có từ bản cũ) trước khi khóa UNIQUE INDEX
    private func deduplicateOrdersByInvoiceCodeInternal() {
        let all = fetchAllOrders()
        let withCode = all.filter { !$0.invoiceCode.normalizedOVCode.isEmpty }
        let grouped = Dictionary(grouping: withCode, by: { $0.invoiceCode.normalizedOVCode })

        for (_, group) in grouped where group.count > 1 {
            // Ưu tiên giữ đơn đã nộp tiền / có ảnh hóa đơn / mới cập nhật nhất
            let sorted = group.sorted { a, b in
                if (a.status == .handedOver) != (b.status == .handedOver) { return a.status == .handedOver }
                if (a.localImagePath != nil) != (b.localImagePath != nil) { return a.localImagePath != nil }
                return a.updatedAt > b.updatedAt
            }
            for dup in sorted.dropFirst() {
                deleteOrderRowOnly(id: dup.id)
                enqueueDeletion(table: "orders", recordId: dup.id)
            }
        }
    }

    private func deleteOrderRowOnly(id: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "DELETE FROM orders WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, id)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    /// Tự động gộp các khách hàng trùng SĐT (nếu có dữ liệu cũ trước khi áp dụng ràng buộc 1 SĐT = 1 khách hàng)
    private func deduplicateCustomersByPhoneInternal() {
        let all = fetchAllCustomers()
        let withPhone = all.filter { !$0.normalizedPhone.isEmpty }
        let grouped = Dictionary(grouping: withPhone, by: { $0.normalizedPhone })

        for (phone, group) in grouped where group.count > 1 {
            // Giữ bản ghi cũ nhất (hoặc bản ghi đã có tên đầy đủ đầu tiên) làm bản ghi chuẩn duy nhất
            let sorted = group.sorted { a, b in
                let aHasName = !a.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let bHasName = !b.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if aHasName != bHasName { return aHasName }
                return a.createdAt < b.createdAt
            }
            guard var canonical = sorted.first else { continue }
            canonical.phone = phone

            for dup in sorted.dropFirst() {
                if canonical.address.isEmpty && !dup.address.isEmpty { canonical.address = dup.address }
                if canonical.zaloName.isEmpty && !dup.zaloName.isEmpty { canonical.zaloName = dup.zaloName }
                if canonical.latitude == nil, let lat = dup.latitude, let lng = dup.longitude {
                    canonical.latitude = lat
                    canonical.longitude = lng
                }
                if canonical.note.isEmpty && !dup.note.isEmpty {
                    canonical.note = dup.note
                    canonical.severity = dup.severity
                    canonical.aiWarningSummary = dup.aiWarningSummary
                }
                for tag in dup.tags where !canonical.tags.contains(tag) {
                    canonical.tags.append(tag)
                }
                for path in dup.houseImageLocalPaths where !canonical.houseImageLocalPaths.contains(path) {
                    canonical.houseImageLocalPaths.append(path)
                }
                for url in dup.houseImageCloudUrls where !canonical.houseImageCloudUrls.contains(url) {
                    canonical.houseImageCloudUrls.append(url)
                }

                // Chuyển toàn bộ đơn hàng của bản ghi trùng về bản ghi chuẩn
                relinkOrders(fromCustomerId: dup.id, toCustomerId: canonical.id)
                deleteCustomerRowOnly(id: dup.id)
                enqueueDeletion(table: "customers", recordId: dup.id)
            }
            canonical.updatedAt = Date()
            canonical.syncStatus = .pending
            upsertCustomer(canonical)
        }
    }

    func relinkOrders(fromCustomerId oldId: String, toCustomerId newId: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE orders SET customer_id = ?, sync_status = 'PENDING', updated_at = ? WHERE customer_id = ?;", -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, newId)
            sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
            bindText(stmt, 3, oldId)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    // MARK: - Pending Deletions & Force Resync

    func enqueueDeletion(table: String, recordId: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }
        let sql = "INSERT OR REPLACE INTO pending_deletions (table_name, record_id, deleted_at) VALUES (?, ?, ?);"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, table)
            bindText(stmt, 2, recordId)
            sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func fetchPendingDeletions() -> [PendingDeletion] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }
        var stmt: OpaquePointer?
        var results: [PendingDeletion] = []
        let sql = "SELECT table_name, record_id, deleted_at FROM pending_deletions ORDER BY deleted_at ASC;"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(PendingDeletion(
                    tableName: columnString(stmt, 0),
                    recordId: columnString(stmt, 1),
                    deletedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))
                ))
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    func removePendingDeletion(table: String, recordId: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "DELETE FROM pending_deletions WHERE table_name = ? AND record_id = ?;", -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, table)
            bindText(stmt, 2, recordId)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func markAllRecordsPendingSync() {
        lock.lock()
        defer { lock.unlock() }
        let now = Date().timeIntervalSince1970
        exec("UPDATE customers SET sync_status = 'PENDING', updated_at = \(now);")
        exec("UPDATE orders SET sync_status = 'PENDING', updated_at = \(now);")
    }

    private func deleteCustomerRowOnly(id: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "DELETE FROM customers WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, id)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    // MARK: - Helpers

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value = value {
            sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindDouble(_ stmt: OpaquePointer?, _ index: Int32, _ value: Double?) {
        if let value = value {
            sqlite3_bind_double(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }

    private func columnOptionalString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    private func columnOptionalDouble(_ stmt: OpaquePointer?, _ index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, index)
    }

    private func encodeStringArray(_ array: [String]) -> String {
        guard let data = try? JSONEncoder().encode(array),
              let str = String(data: data, encoding: .utf8) else { return "[]" }
        return str
    }

    private func decodeStringArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return arr
    }

    // MARK: - Customers CRUD

    func fetchAllCustomers() -> [Customer] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, name, phone, zalo_name, zalo_link, address, latitude, longitude, map_url,
               note, severity, ai_warning_summary, tags_json, house_image_local_paths_json,
               house_image_cloud_urls_json, loyalty_barcode, loyalty_barcode_format,
               sync_status, created_at, updated_at
        FROM customers
        ORDER BY updated_at DESC;
        """
        var stmt: OpaquePointer?
        var results: [Customer] = []

        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(parseCustomer(stmt))
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    func fetchPendingSyncCustomers() -> [Customer] {
        fetchAllCustomers().filter { $0.syncStatus == .pending || $0.syncStatus == .failed }
    }

    func upsertCustomer(_ customer: Customer) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }

        let sql = """
        INSERT INTO customers (
            id, name, phone, zalo_name, zalo_link, address, latitude, longitude, map_url,
            note, severity, ai_warning_summary, tags_json, house_image_local_paths_json,
            house_image_cloud_urls_json, loyalty_barcode, loyalty_barcode_format,
            sync_status, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            name = excluded.name,
            phone = excluded.phone,
            zalo_name = excluded.zalo_name,
            zalo_link = excluded.zalo_link,
            address = excluded.address,
            latitude = excluded.latitude,
            longitude = excluded.longitude,
            map_url = excluded.map_url,
            note = excluded.note,
            severity = excluded.severity,
            ai_warning_summary = excluded.ai_warning_summary,
            tags_json = excluded.tags_json,
            house_image_local_paths_json = excluded.house_image_local_paths_json,
            house_image_cloud_urls_json = excluded.house_image_cloud_urls_json,
            loyalty_barcode = excluded.loyalty_barcode,
            loyalty_barcode_format = excluded.loyalty_barcode_format,
            sync_status = excluded.sync_status,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, customer.id)
            bindText(stmt, 2, customer.name)
            bindText(stmt, 3, customer.phone.normalizedVNPhone)
            bindText(stmt, 4, customer.zaloName)
            bindText(stmt, 5, customer.zaloLink)
            bindText(stmt, 6, customer.address)
            bindDouble(stmt, 7, customer.latitude)
            bindDouble(stmt, 8, customer.longitude)
            bindText(stmt, 9, customer.mapUrl)
            bindText(stmt, 10, customer.note)
            bindText(stmt, 11, customer.severity.rawValue)
            bindText(stmt, 12, customer.aiWarningSummary)
            bindText(stmt, 13, encodeStringArray(customer.tags))
            bindText(stmt, 14, encodeStringArray(customer.houseImageLocalPaths))
            bindText(stmt, 15, encodeStringArray(customer.houseImageCloudUrls))
            bindText(stmt, 16, customer.loyaltyBarcode.trimmingCharacters(in: .whitespacesAndNewlines))
            bindText(stmt, 17, customer.loyaltyBarcodeFormat.rawValue)
            bindText(stmt, 18, customer.syncStatus.rawValue)
            sqlite3_bind_double(stmt, 19, customer.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 20, customer.updatedAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func deleteCustomer(id: String) {
        lock.lock()
        if let db = db {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM customers WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, id)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)

            // Detach customer_id on linked orders AND mark them PENDING so Supabase updates too!
            var detachStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "UPDATE orders SET customer_id = NULL, sync_status = 'PENDING', updated_at = ? WHERE customer_id = ?;", -1, &detachStmt, nil) == SQLITE_OK {
                sqlite3_bind_double(detachStmt, 1, Date().timeIntervalSince1970)
                bindText(detachStmt, 2, id)
                sqlite3_step(detachStmt)
            }
            sqlite3_finalize(detachStmt)
        }
        lock.unlock()
        enqueueDeletion(table: "customers", recordId: id)
    }

    private func parseCustomer(_ stmt: OpaquePointer?) -> Customer {
        Customer(
            id: columnString(stmt, 0),
            name: columnString(stmt, 1),
            phone: columnString(stmt, 2),
            zaloName: columnString(stmt, 3),
            zaloLink: columnString(stmt, 4),
            address: columnString(stmt, 5),
            latitude: columnOptionalDouble(stmt, 6),
            longitude: columnOptionalDouble(stmt, 7),
            mapUrl: columnString(stmt, 8),
            note: columnString(stmt, 9),
            severity: CustomerSeverity(rawValue: columnString(stmt, 10)) ?? .neutral,
            aiWarningSummary: columnString(stmt, 11),
            tags: decodeStringArray(columnString(stmt, 12)),
            houseImageLocalPaths: decodeStringArray(columnString(stmt, 13)),
            houseImageCloudUrls: decodeStringArray(columnString(stmt, 14)),
            loyaltyBarcode: columnString(stmt, 15),
            loyaltyBarcodeFormat: LoyaltyBarcodeFormat(rawValue: columnString(stmt, 16)) ?? .code128,
            syncStatus: SyncStatus(rawValue: columnString(stmt, 17)) ?? .pending,
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 18)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 19))
        )
    }

    // MARK: - Orders CRUD

    func fetchAllOrders() -> [Order] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, customer_id, batch_capture_id, order_type, payment_method, status,
               invoice_code, delivery_code, delivery_slot, summary, delivery_time,
               total_amount, collect_amount, transfer_amount, points_used,
               customer_name_hint, customer_phone_hint, customer_phone_last4,
               receiver_name, receiver_phone, delivery_address,
               cashier_name, handover_time,
               local_image_path, cloud_image_url, original_batch_image_path,
               ocr_status, sync_status, note, staff_code, created_at, updated_at
        FROM orders
        ORDER BY delivery_time DESC, created_at DESC;
        """
        var stmt: OpaquePointer?
        var results: [Order] = []

        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(parseOrder(stmt))
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    func fetchPendingSyncOrders() -> [Order] {
        fetchAllOrders().filter { $0.syncStatus == .pending || $0.syncStatus == .failed }
    }

    func upsertOrder(_ order: Order) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }

        let sql = """
        INSERT INTO orders (
            id, customer_id, batch_capture_id, order_type, payment_method, status,
            invoice_code, delivery_code, delivery_slot, summary, delivery_time,
            total_amount, collect_amount, transfer_amount, points_used,
            customer_name_hint, customer_phone_hint, customer_phone_last4,
            receiver_name, receiver_phone, delivery_address,
            cashier_name, handover_time,
            local_image_path, cloud_image_url, original_batch_image_path,
            ocr_status, sync_status, note, staff_code, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            customer_id = excluded.customer_id,
            batch_capture_id = excluded.batch_capture_id,
            order_type = excluded.order_type,
            payment_method = excluded.payment_method,
            status = excluded.status,
            invoice_code = excluded.invoice_code,
            delivery_code = excluded.delivery_code,
            delivery_slot = excluded.delivery_slot,
            summary = excluded.summary,
            delivery_time = excluded.delivery_time,
            total_amount = excluded.total_amount,
            collect_amount = excluded.collect_amount,
            transfer_amount = excluded.transfer_amount,
            points_used = excluded.points_used,
            customer_name_hint = excluded.customer_name_hint,
            customer_phone_hint = excluded.customer_phone_hint,
            customer_phone_last4 = excluded.customer_phone_last4,
            receiver_name = excluded.receiver_name,
            receiver_phone = excluded.receiver_phone,
            delivery_address = excluded.delivery_address,
            cashier_name = excluded.cashier_name,
            handover_time = excluded.handover_time,
            local_image_path = excluded.local_image_path,
            cloud_image_url = excluded.cloud_image_url,
            original_batch_image_path = excluded.original_batch_image_path,
            ocr_status = excluded.ocr_status,
            sync_status = excluded.sync_status,
            note = excluded.note,
            staff_code = excluded.staff_code,
            updated_at = excluded.updated_at;
        """

        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, order.id)
            bindText(stmt, 2, order.customerId)
            bindText(stmt, 3, order.batchCaptureId)
            bindText(stmt, 4, order.orderType.rawValue)
            bindText(stmt, 5, order.paymentMethod.rawValue)
            bindText(stmt, 6, order.status.rawValue)
            bindText(stmt, 7, order.invoiceCode.normalizedOVCode)
            bindText(stmt, 8, order.deliveryCode.trimmingCharacters(in: .whitespacesAndNewlines))
            bindText(stmt, 9, order.deliverySlot)
            bindText(stmt, 10, order.summary)
            sqlite3_bind_double(stmt, 11, order.deliveryTime.timeIntervalSince1970)
            sqlite3_bind_int64(stmt, 12, Int64(order.totalAmount))
            sqlite3_bind_int64(stmt, 13, Int64(order.collectAmount))
            sqlite3_bind_int64(stmt, 14, Int64(order.transferAmount))
            sqlite3_bind_int64(stmt, 15, Int64(order.pointsUsed))
            bindText(stmt, 16, order.customerNameHint)
            bindText(stmt, 17, order.customerPhoneHint.normalizedVNPhone)
            bindText(stmt, 18, order.customerPhoneLast4)
            bindText(stmt, 19, order.receiverName)
            bindText(stmt, 20, order.receiverPhone.normalizedVNPhone)
            bindText(stmt, 21, order.deliveryAddress)
            bindText(stmt, 22, order.cashierName)
            bindDouble(stmt, 23, order.handoverTime?.timeIntervalSince1970)
            bindText(stmt, 24, order.localImagePath)
            bindText(stmt, 25, order.cloudImageUrl)
            bindText(stmt, 26, order.originalBatchImagePath)
            bindText(stmt, 27, order.ocrStatus.rawValue)
            bindText(stmt, 28, order.syncStatus.rawValue)
            bindText(stmt, 29, order.note)
            bindText(stmt, 30, order.staffCode)
            sqlite3_bind_double(stmt, 31, order.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 32, order.updatedAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func deleteOrder(id: String) {
        lock.lock()
        if let db = db {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM orders WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, id)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        lock.unlock()
        enqueueDeletion(table: "orders", recordId: id)
    }

    private func parseOrder(_ stmt: OpaquePointer?) -> Order {
        let handoverInterval = columnOptionalDouble(stmt, 22)
        return Order(
            id: columnString(stmt, 0),
            customerId: columnOptionalString(stmt, 1),
            batchCaptureId: columnOptionalString(stmt, 2),
            orderType: OrderType(rawValue: columnString(stmt, 3)) ?? .delivery,
            paymentMethod: PaymentMethod(rawValue: columnString(stmt, 4)) ?? .cash,
            status: OrderStatus(rawValue: columnString(stmt, 5)) ?? .pendingHandover,
            invoiceCode: columnString(stmt, 6),
            deliveryCode: columnString(stmt, 7),
            deliverySlot: columnString(stmt, 8),
            summary: columnString(stmt, 9),
            deliveryTime: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 10)),
            totalAmount: Int(sqlite3_column_int64(stmt, 11)),
            collectAmount: Int(sqlite3_column_int64(stmt, 12)),
            transferAmount: Int(sqlite3_column_int64(stmt, 13)),
            pointsUsed: Int(sqlite3_column_int64(stmt, 14)),
            customerNameHint: columnString(stmt, 15),
            customerPhoneHint: columnString(stmt, 16),
            customerPhoneLast4: columnString(stmt, 17),
            receiverName: columnString(stmt, 18),
            receiverPhone: columnString(stmt, 19),
            deliveryAddress: columnString(stmt, 20),
            cashierName: columnString(stmt, 21),
            handoverTime: handoverInterval.map { Date(timeIntervalSince1970: $0) },
            localImagePath: columnOptionalString(stmt, 23),
            cloudImageUrl: columnOptionalString(stmt, 24),
            originalBatchImagePath: columnOptionalString(stmt, 25),
            ocrStatus: OcrStatus(rawValue: columnString(stmt, 26)) ?? .done,
            syncStatus: SyncStatus(rawValue: columnString(stmt, 27)) ?? .pending,
            note: columnString(stmt, 28),
            staffCode: columnString(stmt, 29),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 30)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 31))
        )
    }

    // MARK: - Backup Export

    struct BackupPayload: Codable {
        let exportedAt: Date
        let customers: [Customer]
        let orders: [Order]
    }

    func exportBackupJSON() -> Data? {
        let payload = BackupPayload(
            exportedAt: Date(),
            customers: fetchAllCustomers(),
            orders: fetchAllOrders()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(payload)
    }
}
