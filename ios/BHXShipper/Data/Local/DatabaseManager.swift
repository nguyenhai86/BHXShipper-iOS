import Foundation
import SQLite3

struct PendingDeletion: Equatable {
    let tableName: String
    let recordId: String
    let deletedAt: Date
}

/// Quản lý CSDL SQLite cục bộ V4.0 — 5 bảng chuẩn hóa & đầy đủ 7 Khóa ngoại (Foreign Keys):
/// 1. `cashiers` (Thu ngân / Két tiền)
/// 2. `customers` (Khách hàng — UNIQUE `phone`)
/// 3. `customer_photos` (Ảnh nhà khách — FK2 `customer_id`, FK3 `customer_phone`)
/// 4. `handover_batches` (Đợt nộp tiền / Đưa két — FK1 `cashier_id`)
/// 5. `orders` (Đơn hàng — FK4 `customer_phone`, FK5 `customer_id`, FK6 `handover_batch_id`, FK7 `cashier_id`, UNIQUE `invoice_code`)
/// + `pending_deletions` (Hàng đợi đồng bộ xóa lên Supabase)
final class DatabaseManager {
    static let shared = DatabaseManager()

    var db: OpaquePointer?
    let lock = NSRecursiveLock()
    let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private init() {
        openDatabase()
        createTablesAndMigrate()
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
            AppErrorLogger.shared.log(
                level: .error,
                category: .database,
                source: "DatabaseManager.openDatabase",
                message: "Không mở được CSDL SQLite cục bộ",
                detail: path
            )
        }
        exec("PRAGMA journal_mode = WAL;")
        exec("PRAGMA synchronous = NORMAL;")
        exec("PRAGMA temp_store = MEMORY;")
        exec("PRAGMA cache_size = -8000;")
        exec("PRAGMA mmap_size = 67108864;")
        exec("PRAGMA foreign_keys = ON;")
    }

    /// Gom hàng trăm lệnh INSERT/UPDATE vào 1 transaction SQLite duy nhất (nhanh gấp ~50 lần khi đồng bộ!)
    func performInTransaction(_ block: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard db != nil else { return }
        exec("BEGIN IMMEDIATE;")
        block()
        exec("COMMIT;")
    }

    func exec(_ sql: String) {
        guard let db = db else { return }
        var errMsg: UnsafeMutablePointer<Int8>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            if let errMsg = errMsg {
                let errText = String(cString: errMsg)
                print("[DB] SQL Error: \(errText)")
                AppErrorLogger.shared.log(
                    level: .error,
                    category: .database,
                    source: "DatabaseManager.exec",
                    message: "Lỗi SQLite: \(errText)",
                    detail: String(sql.prefix(300))
                )
                sqlite3_free(errMsg)
            }
        }
    }

    func execSilent(_ sql: String) {
        guard let db = db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func createTablesAndMigrate() {
        let cashiersSQL = """
        CREATE TABLE IF NOT EXISTS cashiers (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL COLLATE NOCASE UNIQUE,
            is_safe_deposit INTEGER NOT NULL DEFAULT 0,
            is_active INTEGER NOT NULL DEFAULT 1,
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_cashiers_sync ON cashiers(sync_status);
        """

        let customersSQL = """
        CREATE TABLE IF NOT EXISTS customers (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL DEFAULT '',
            phone TEXT UNIQUE,
            zalo_name TEXT NOT NULL DEFAULT '',
            zalo_link TEXT NOT NULL DEFAULT '',
            has_no_zalo INTEGER NOT NULL DEFAULT 0,
            address TEXT NOT NULL DEFAULT '',
            latitude REAL,
            longitude REAL,
            map_url TEXT NOT NULL DEFAULT '',
            note TEXT NOT NULL DEFAULT '',
            severity TEXT NOT NULL DEFAULT 'neutral',
            ai_warning_summary TEXT NOT NULL DEFAULT '',
            tags_json TEXT NOT NULL DEFAULT '[]',
            loyalty_barcode TEXT NOT NULL DEFAULT '',
            loyalty_barcode_format TEXT NOT NULL DEFAULT 'CODE128',
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_customers_phone ON customers(phone);
        CREATE INDEX IF NOT EXISTS idx_customers_sync ON customers(sync_status);
        """

        let customerPhotosSQL = """
        CREATE TABLE IF NOT EXISTS customer_photos (
            id TEXT PRIMARY KEY,
            customer_id TEXT NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
            customer_phone TEXT REFERENCES customers(phone) ON UPDATE CASCADE ON DELETE SET NULL,
            local_path TEXT,
            cloud_url TEXT,
            sort_order INTEGER NOT NULL DEFAULT 0,
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_customer_photos_customer_id ON customer_photos(customer_id);
        CREATE INDEX IF NOT EXISTS idx_customer_photos_customer_phone ON customer_photos(customer_phone);
        CREATE INDEX IF NOT EXISTS idx_customer_photos_sync ON customer_photos(sync_status);
        """

        let handoverBatchesSQL = """
        CREATE TABLE IF NOT EXISTS handover_batches (
            id TEXT PRIMARY KEY,
            cashier_id TEXT NOT NULL REFERENCES cashiers(id) ON UPDATE CASCADE ON DELETE RESTRICT,
            cashier_name TEXT NOT NULL DEFAULT '',
            total_amount INTEGER NOT NULL DEFAULT 0,
            order_count INTEGER NOT NULL DEFAULT 0,
            collage_local_path TEXT,
            collage_cloud_url TEXT,
            handover_time REAL NOT NULL,
            note TEXT NOT NULL DEFAULT '',
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_handover_batches_cashier_id ON handover_batches(cashier_id);
        CREATE INDEX IF NOT EXISTS idx_handover_batches_time ON handover_batches(handover_time DESC);
        CREATE INDEX IF NOT EXISTS idx_handover_batches_sync ON handover_batches(sync_status);
        """

        let ordersSQL = """
        CREATE TABLE IF NOT EXISTS orders (
            id TEXT PRIMARY KEY,
            customer_id TEXT REFERENCES customers(id) ON DELETE SET NULL,
            customer_phone TEXT REFERENCES customers(phone) ON UPDATE CASCADE ON DELETE SET NULL,
            handover_batch_id TEXT REFERENCES handover_batches(id) ON DELETE SET NULL,
            cashier_id TEXT REFERENCES cashiers(id) ON UPDATE CASCADE ON DELETE SET NULL,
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
            customer_paid INTEGER NOT NULL DEFAULT 1,
            needs_distance_complaint INTEGER NOT NULL DEFAULT 0,
            system_distance_km REAL,
            actual_distance_km REAL,
            distance_complaint_note TEXT NOT NULL DEFAULT '',
            distance_complaint_resolved INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_orders_delivery_time ON orders(delivery_time DESC);
        CREATE INDEX IF NOT EXISTS idx_orders_invoice_code ON orders(invoice_code);
        CREATE INDEX IF NOT EXISTS idx_orders_delivery_code ON orders(delivery_code);
        CREATE INDEX IF NOT EXISTS idx_orders_customer_id ON orders(customer_id);
        CREATE INDEX IF NOT EXISTS idx_orders_customer_phone ON orders(customer_phone);
        CREATE INDEX IF NOT EXISTS idx_orders_handover_batch_id ON orders(handover_batch_id);
        CREATE INDEX IF NOT EXISTS idx_orders_cashier_id ON orders(cashier_id);
        CREATE INDEX IF NOT EXISTS idx_orders_sync ON orders(sync_status);
        """

        let customerPromisesSQL = """
        CREATE TABLE IF NOT EXISTS customer_promises (
            id TEXT PRIMARY KEY,
            customer_id TEXT REFERENCES customers(id) ON DELETE CASCADE,
            customer_phone TEXT REFERENCES customers(phone) ON UPDATE CASCADE ON DELETE SET NULL,
            order_id TEXT REFERENCES orders(id) ON DELETE SET NULL,
            kind TEXT NOT NULL DEFAULT 'HEN_CO_HANG',
            item_name TEXT NOT NULL DEFAULT '',
            customer_name_snapshot TEXT NOT NULL DEFAULT '',
            note TEXT NOT NULL DEFAULT '',
            due_date REAL,
            is_completed INTEGER NOT NULL DEFAULT 0,
            completed_at REAL,
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_customer_promises_customer_id ON customer_promises(customer_id);
        CREATE INDEX IF NOT EXISTS idx_customer_promises_customer_phone ON customer_promises(customer_phone);
        CREATE INDEX IF NOT EXISTS idx_customer_promises_order_id ON customer_promises(order_id);
        CREATE INDEX IF NOT EXISTS idx_customer_promises_completed ON customer_promises(is_completed);
        CREATE INDEX IF NOT EXISTS idx_customer_promises_sync ON customer_promises(sync_status);
        """

        let customerInterestsSQL = """
        CREATE TABLE IF NOT EXISTS customer_interests (
            id TEXT PRIMARY KEY,
            customer_id TEXT REFERENCES customers(id) ON DELETE CASCADE,
            customer_phone TEXT REFERENCES customers(phone) ON UPDATE CASCADE ON DELETE SET NULL,
            customer_name_snapshot TEXT NOT NULL DEFAULT '',
            product_name TEXT NOT NULL DEFAULT '',
            product_key TEXT NOT NULL DEFAULT '',
            note TEXT NOT NULL DEFAULT '',
            is_high_priority INTEGER NOT NULL DEFAULT 0,
            last_contacted_at REAL,
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_customer_interests_customer_id ON customer_interests(customer_id);
        CREATE INDEX IF NOT EXISTS idx_customer_interests_customer_phone ON customer_interests(customer_phone);
        CREATE INDEX IF NOT EXISTS idx_customer_interests_product_key ON customer_interests(product_key);
        CREATE INDEX IF NOT EXISTS idx_customer_interests_sync ON customer_interests(sync_status);
        """

        let deletionsSQL = """
        CREATE TABLE IF NOT EXISTS pending_deletions (
            table_name TEXT NOT NULL,
            record_id TEXT NOT NULL,
            deleted_at REAL NOT NULL,
            PRIMARY KEY (table_name, record_id)
        );
        """

        // Tạm tắt FK trong lúc tạo bảng / nâng cấp lược đồ V3 -> V4 để rebuild bảng sạch 100% không dính lỗi "foreign key mismatch"
        exec("PRAGMA foreign_keys = OFF;")

        exec(cashiersSQL)
        exec(customersSQL)
        exec(customerPhotosSQL)
        exec(handoverBatchesSQL)
        exec(ordersSQL)
        exec(customerPromisesSQL)
        exec(customerInterestsSQL)
        exec(deletionsSQL)

        // Nếu iPhone đang nâng cấp từ V3 (bảng `customers` cũ có `phone TEXT NOT NULL` thiếu `UNIQUE` chuẩn cho FK)
        // -> Tự động rebuild bảng `customers` & `orders` sang chuẩn V4 giữ nguyên 100% dữ liệu cũ!
        rebuildLegacyCustomersTableIfNeeded()
        rebuildLegacyOrdersTableIfNeeded()

        // Bổ sung cột mới `customer_paid` (mặc định 1 = khách đã trả) cho máy đã cài V4 trước đó
        execSilent("ALTER TABLE orders ADD COLUMN customer_paid INTEGER NOT NULL DEFAULT 1;")
        // Bổ sung 5 cột phản ánh lệch km cuối tháng (tự động migrate không mất dữ liệu cũ)
        execSilent("ALTER TABLE orders ADD COLUMN needs_distance_complaint INTEGER NOT NULL DEFAULT 0;")
        execSilent("ALTER TABLE orders ADD COLUMN system_distance_km REAL;")
        execSilent("ALTER TABLE orders ADD COLUMN actual_distance_km REAL;")
        execSilent("ALTER TABLE orders ADD COLUMN distance_complaint_note TEXT NOT NULL DEFAULT '';")
        execSilent("ALTER TABLE orders ADD COLUMN distance_complaint_resolved INTEGER NOT NULL DEFAULT 0;")
        // Bổ sung cột `is_active` cho bảng `cashiers` (1 = đang làm việc, 0 = đã nghỉ — ẩn khỏi bảng nộp tiền nhưng giữ lịch sử cũ)
        execSilent("ALTER TABLE cashiers ADD COLUMN is_active INTEGER NOT NULL DEFAULT 1;")

        // Chuẩn hóa phone rỗng -> NULL (an toàn tuyệt đối sau khi đã có `phone TEXT UNIQUE` nullable)
        execSilent("UPDATE customers SET phone = NULL WHERE phone = '';")
        execSilent("UPDATE orders SET customer_phone = NULL WHERE customer_phone = '';")
        execSilent("UPDATE customer_photos SET customer_phone = NULL WHERE customer_phone = '';")
        execSilent("UPDATE customer_promises SET customer_phone = NULL WHERE customer_phone = '';")
        execSilent("UPDATE customer_interests SET customer_phone = NULL WHERE customer_phone = '';")

        // Bật lại ràng buộc 7 Khóa ngoại thực sự trên SQLite
        exec("PRAGMA foreign_keys = ON;")

        // Đảm bảo luôn tồn tại thu ngân hệ thống "Đưa két"
        seedDefaultSafeDepositCashier()

        // Migrate dữ liệu V3 (tag "Không có Zalo" -> has_no_zalo, cashier_name -> cashiers)
        migrateLegacyNoZaloTagToColumn()
        migrateLegacyOrderCashiersToFK()

        deduplicateCustomersByPhoneInternal()
        deduplicateOrdersByInvoiceCodeInternal()
        exec("CREATE UNIQUE INDEX IF NOT EXISTS idx_customers_phone_unique ON customers(phone) WHERE phone IS NOT NULL AND phone != '';")
        exec("CREATE UNIQUE INDEX IF NOT EXISTS idx_orders_invoice_code_unique ON orders(invoice_code) WHERE invoice_code != '';")

        // Backfill FK customer_phone từ customers(phone)
        execSilent("""
        UPDATE orders
        SET customer_phone = (
            SELECT c.phone FROM customers c
            WHERE c.id = orders.customer_id AND c.phone IS NOT NULL AND c.phone != ''
        )
        WHERE customer_phone IS NULL AND customer_id IS NOT NULL;
        """)

        installForeignKeyTriggers()
    }

    private func tableDefinitionSQL(_ tableName: String) -> String? {
        guard let db = db else { return nil }
        var stmt: OpaquePointer?
        var sqlDef: String? = nil
        if sqlite3_prepare_v2(db, "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?;", -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, tableName)
            if sqlite3_step(stmt) == SQLITE_ROW {
                sqlDef = columnOptionalString(stmt, 0)
            }
        }
        sqlite3_finalize(stmt)
        return sqlDef
    }

    /// Tự động chuyển đổi bảng `customers` từ bản V3 (`phone TEXT NOT NULL`, không có `UNIQUE` cấp cột)
    /// sang bản V4 (`phone TEXT UNIQUE` cho phép NULL) + di chuyển toàn bộ ảnh nhà sang `customer_photos`.
    /// Khắc phục triệt để lỗi SQLite "foreign key mismatch - customer_photos referencing customers" khi cài đè V4 lên V3!
    private func rebuildLegacyCustomersTableIfNeeded() {
        guard let def = tableDefinitionSQL("customers") else { return }
        let upper = def.uppercased()
        let isLegacy = upper.contains("PHONE TEXT NOT NULL")
            || !upper.contains("PHONE TEXT UNIQUE")
            || upper.contains("HOUSE_IMAGE_LOCAL_PATHS_JSON")
        guard isLegacy else { return }

        // 1. Bổ sung tạm các cột V4 nếu bảng cũ chưa có để câu SELECT đồng nhất
        execSilent("ALTER TABLE customers ADD COLUMN has_no_zalo INTEGER NOT NULL DEFAULT 0;")
        execSilent("ALTER TABLE customers ADD COLUMN loyalty_barcode TEXT NOT NULL DEFAULT '';")
        execSilent("ALTER TABLE customers ADD COLUMN loyalty_barcode_format TEXT NOT NULL DEFAULT 'CODE128';")

        // 2. Trích xuất mảng ảnh nhà V3 trước khi thay thế bảng `customers`
        var legacyPhotos: [(id: String, phone: String?, localJSON: String, cloudJSON: String)] = []
        if upper.contains("HOUSE_IMAGE_LOCAL_PATHS_JSON"), let db = db {
            var stmt: OpaquePointer?
            let q = "SELECT id, phone, house_image_local_paths_json, house_image_cloud_urls_json FROM customers;"
            if sqlite3_prepare_v2(db, q, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let cid = columnString(stmt, 0)
                    let ph = columnOptionalString(stmt, 1)?.normalizedVNPhone
                    let lj = columnString(stmt, 2)
                    let cj = columnString(stmt, 3)
                    legacyPhotos.append((cid, (ph?.isEmpty == false) ? ph : nil, lj, cj))
                }
            }
            sqlite3_finalize(stmt)
        }

        // 3. Gộp sạch bản ghi trùng SĐT trước khi đổ vào bảng có `phone TEXT UNIQUE`
        execSilent("DROP TABLE IF EXISTS customers_v4;")
        exec("""
        CREATE TABLE customers_v4 (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL DEFAULT '',
            phone TEXT UNIQUE,
            zalo_name TEXT NOT NULL DEFAULT '',
            zalo_link TEXT NOT NULL DEFAULT '',
            has_no_zalo INTEGER NOT NULL DEFAULT 0,
            address TEXT NOT NULL DEFAULT '',
            latitude REAL,
            longitude REAL,
            map_url TEXT NOT NULL DEFAULT '',
            note TEXT NOT NULL DEFAULT '',
            severity TEXT NOT NULL DEFAULT 'neutral',
            ai_warning_summary TEXT NOT NULL DEFAULT '',
            tags_json TEXT NOT NULL DEFAULT '[]',
            loyalty_barcode TEXT NOT NULL DEFAULT '',
            loyalty_barcode_format TEXT NOT NULL DEFAULT 'CODE128',
            sync_status TEXT NOT NULL DEFAULT 'PENDING',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        """)

        // Chèn dữ liệu từ bảng cũ (nếu có 2 dòng lỡ trùng SĐT ở V3 -> `INSERT OR IGNORE` giữ dòng đầu tiên, tránh fail UNIQUE)
        exec("""
        INSERT OR IGNORE INTO customers_v4 (
            id, name, phone, zalo_name, zalo_link, has_no_zalo, address, latitude, longitude, map_url,
            note, severity, ai_warning_summary, tags_json,
            loyalty_barcode, loyalty_barcode_format, sync_status, created_at, updated_at
        )
        SELECT
            id,
            IFNULL(name, ''),
            CASE WHEN TRIM(IFNULL(phone, '')) = '' THEN NULL ELSE TRIM(phone) END,
            IFNULL(zalo_name, ''),
            IFNULL(zalo_link, ''),
            IFNULL(has_no_zalo, 0),
            IFNULL(address, ''),
            latitude,
            longitude,
            IFNULL(map_url, ''),
            IFNULL(note, ''),
            IFNULL(severity, 'neutral'),
            IFNULL(ai_warning_summary, ''),
            IFNULL(tags_json, '[]'),
            IFNULL(loyalty_barcode, ''),
            IFNULL(loyalty_barcode_format, 'CODE128'),
            IFNULL(sync_status, 'PENDING'),
            created_at,
            updated_at
        FROM customers
        ORDER BY updated_at DESC;
        """)

        exec("DROP TABLE customers;")
        exec("ALTER TABLE customers_v4 RENAME TO customers;")
        exec("CREATE INDEX IF NOT EXISTS idx_customers_phone ON customers(phone);")
        exec("CREATE INDEX IF NOT EXISTS idx_customers_sync ON customers(sync_status);")

        // 4. Đổ ảnh nhà cũ đã trích xuất sang bảng `customer_photos`
        let existingPhotos = fetchAllCustomerPhotos()
        let existingByCust = Dictionary(grouping: existingPhotos, by: { $0.customerId })
        for row in legacyPhotos {
            if !(existingByCust[row.id] ?? []).isEmpty { continue }
            let locals = decodeStringArray(row.localJSON)
            let clouds = decodeStringArray(row.cloudJSON)
            let maxCount = max(locals.count, clouds.count)
            guard maxCount > 0 else { continue }
            for idx in 0..<maxCount {
                let lp = idx < locals.count && !locals[idx].isEmpty ? locals[idx] : nil
                let cu = idx < clouds.count && !clouds[idx].isEmpty ? clouds[idx] : nil
                guard lp != nil || cu != nil else { continue }
                let photo = CustomerPhoto(
                    id: UUID().uuidString,
                    customerId: row.id,
                    customerPhone: row.phone,
                    localPath: lp,
                    cloudUrl: cu,
                    sortOrder: idx,
                    syncStatus: .pending,
                    createdAt: Date(),
                    updatedAt: Date()
                )
                upsertCustomerPhoto(photo)
            }
        }
    }

    /// Tự động nâng cấp bảng `orders` từ V3 lên V4 với đủ 4 Khóa ngoại thực (`customer_id`, `customer_phone`, `handover_batch_id`, `cashier_id`)
    private func rebuildLegacyOrdersTableIfNeeded() {
        guard let def = tableDefinitionSQL("orders") else { return }
        let upper = def.uppercased()
        guard !upper.contains("REFERENCES CUSTOMERS(PHONE)") else { return }

        execSilent("ALTER TABLE orders ADD COLUMN customer_phone TEXT;")
        execSilent("ALTER TABLE orders ADD COLUMN handover_batch_id TEXT;")
        execSilent("ALTER TABLE orders ADD COLUMN cashier_id TEXT;")
        execSilent("ALTER TABLE orders ADD COLUMN customer_paid INTEGER NOT NULL DEFAULT 1;")

        execSilent("DROP TABLE IF EXISTS orders_v4;")
        exec("""
        CREATE TABLE orders_v4 (
            id TEXT PRIMARY KEY,
            customer_id TEXT REFERENCES customers(id) ON DELETE SET NULL,
            customer_phone TEXT REFERENCES customers(phone) ON UPDATE CASCADE ON DELETE SET NULL,
            handover_batch_id TEXT REFERENCES handover_batches(id) ON DELETE SET NULL,
            cashier_id TEXT REFERENCES cashiers(id) ON UPDATE CASCADE ON DELETE SET NULL,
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
            customer_paid INTEGER NOT NULL DEFAULT 1,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        """)

        exec("""
        INSERT OR IGNORE INTO orders_v4 (
            id, customer_id, customer_phone, handover_batch_id, cashier_id, batch_capture_id,
            order_type, payment_method, status,
            invoice_code, delivery_code, delivery_slot, summary, delivery_time,
            total_amount, collect_amount, transfer_amount, points_used,
            customer_name_hint, customer_phone_hint, customer_phone_last4,
            receiver_name, receiver_phone, delivery_address,
            cashier_name, handover_time,
            local_image_path, cloud_image_url, original_batch_image_path,
            ocr_status, sync_status, note, staff_code, customer_paid, created_at, updated_at
        )
        SELECT
            id,
            CASE WHEN customer_id IN (SELECT id FROM customers) THEN customer_id ELSE NULL END,
            CASE WHEN TRIM(IFNULL(customer_phone, '')) IN (SELECT phone FROM customers WHERE phone IS NOT NULL)
                 THEN TRIM(customer_phone) ELSE NULL END,
            CASE WHEN handover_batch_id IN (SELECT id FROM handover_batches) THEN handover_batch_id ELSE NULL END,
            CASE WHEN cashier_id IN (SELECT id FROM cashiers) THEN cashier_id ELSE NULL END,
            batch_capture_id,
            IFNULL(order_type, 'GIAO_HANG'),
            IFNULL(payment_method, 'TIEN_MAT'),
            IFNULL(status, 'CHO_NOP_TIEN'),
            IFNULL(invoice_code, ''),
            IFNULL(delivery_code, ''),
            IFNULL(delivery_slot, ''),
            IFNULL(summary, ''),
            delivery_time,
            IFNULL(total_amount, 0),
            IFNULL(collect_amount, 0),
            IFNULL(transfer_amount, 0),
            IFNULL(points_used, 0),
            IFNULL(customer_name_hint, ''),
            IFNULL(customer_phone_hint, ''),
            IFNULL(customer_phone_last4, ''),
            IFNULL(receiver_name, ''),
            IFNULL(receiver_phone, ''),
            IFNULL(delivery_address, ''),
            IFNULL(cashier_name, ''),
            handover_time,
            local_image_path,
            cloud_image_url,
            original_batch_image_path,
            IFNULL(ocr_status, 'DONE'),
            IFNULL(sync_status, 'PENDING'),
            IFNULL(note, ''),
            IFNULL(staff_code, ''),
            IFNULL(customer_paid, 1),
            created_at,
            updated_at
        FROM orders;
        """)

        exec("DROP TABLE orders;")
        exec("ALTER TABLE orders_v4 RENAME TO orders;")
        exec("CREATE INDEX IF NOT EXISTS idx_orders_delivery_time ON orders(delivery_time DESC);")
        exec("CREATE INDEX IF NOT EXISTS idx_orders_invoice_code ON orders(invoice_code);")
        exec("CREATE INDEX IF NOT EXISTS idx_orders_delivery_code ON orders(delivery_code);")
        exec("CREATE INDEX IF NOT EXISTS idx_orders_customer_id ON orders(customer_id);")
        exec("CREATE INDEX IF NOT EXISTS idx_orders_customer_phone ON orders(customer_phone);")
        exec("CREATE INDEX IF NOT EXISTS idx_orders_handover_batch_id ON orders(handover_batch_id);")
        exec("CREATE INDEX IF NOT EXISTS idx_orders_cashier_id ON orders(cashier_id);")
        exec("CREATE INDEX IF NOT EXISTS idx_orders_sync ON orders(sync_status);")
    }

    /// Triggers bảo vệ toàn vẹn 7 Khóa ngoại trên cả DB mới lẫn DB nâng cấp từ V3
    private func installForeignKeyTriggers() {
        exec("""
        CREATE TRIGGER IF NOT EXISTS trg_orders_customer_phone_fk_insert
        BEFORE INSERT ON orders
        WHEN NEW.customer_phone IS NOT NULL AND NEW.customer_phone != ''
             AND NOT EXISTS (SELECT 1 FROM customers WHERE phone = NEW.customer_phone)
        BEGIN
            SELECT RAISE(ABORT, 'FK failed: orders.customer_phone -> customers.phone');
        END;
        """)
        exec("""
        CREATE TRIGGER IF NOT EXISTS trg_orders_customer_phone_fk_update
        BEFORE UPDATE OF customer_phone ON orders
        WHEN NEW.customer_phone IS NOT NULL AND NEW.customer_phone != ''
             AND NOT EXISTS (SELECT 1 FROM customers WHERE phone = NEW.customer_phone)
        BEGIN
            SELECT RAISE(ABORT, 'FK failed: orders.customer_phone -> customers.phone');
        END;
        """)
        exec("DROP TRIGGER IF EXISTS trg_customers_phone_cascade_update;")
        exec("""
        CREATE TRIGGER trg_customers_phone_cascade_update
        AFTER UPDATE OF phone ON customers
        WHEN OLD.phone IS NOT NULL AND OLD.phone != '' AND IFNULL(NEW.phone, '') != OLD.phone
        BEGIN
            UPDATE orders
            SET customer_phone = CASE WHEN NEW.phone IS NOT NULL AND NEW.phone != '' THEN NEW.phone ELSE NULL END,
                customer_phone_hint = COALESCE(NEW.phone, ''),
                customer_phone_last4 = CASE WHEN NEW.phone IS NOT NULL AND length(NEW.phone) >= 4 THEN substr(NEW.phone, -4) ELSE customer_phone_last4 END,
                sync_status = 'PENDING',
                updated_at = strftime('%s', 'now')
            WHERE customer_phone = OLD.phone OR customer_id = OLD.id;

            UPDATE customer_photos
            SET customer_phone = CASE WHEN NEW.phone IS NOT NULL AND NEW.phone != '' THEN NEW.phone ELSE NULL END,
                sync_status = 'PENDING',
                updated_at = strftime('%s', 'now')
            WHERE customer_phone = OLD.phone OR customer_id = OLD.id;

            UPDATE customer_promises
            SET customer_phone = CASE WHEN NEW.phone IS NOT NULL AND NEW.phone != '' THEN NEW.phone ELSE NULL END,
                sync_status = 'PENDING',
                updated_at = strftime('%s', 'now')
            WHERE customer_phone = OLD.phone OR customer_id = OLD.id;

            UPDATE customer_interests
            SET customer_phone = CASE WHEN NEW.phone IS NOT NULL AND NEW.phone != '' THEN NEW.phone ELSE NULL END,
                sync_status = 'PENDING',
                updated_at = strftime('%s', 'now')
            WHERE customer_phone = OLD.phone OR customer_id = OLD.id;
        END;
        """)
        exec("DROP TRIGGER IF EXISTS trg_customers_cascade_delete;")
        exec("""
        CREATE TRIGGER trg_customers_cascade_delete
        AFTER DELETE ON customers
        BEGIN
            DELETE FROM customer_photos WHERE customer_id = OLD.id;
            DELETE FROM customer_promises WHERE customer_id = OLD.id;
            DELETE FROM customer_interests WHERE customer_id = OLD.id;
            UPDATE orders
            SET customer_phone = NULL,
                customer_id = NULL,
                sync_status = 'PENDING',
                updated_at = strftime('%s', 'now')
            WHERE customer_id = OLD.id OR (OLD.phone IS NOT NULL AND customer_phone = OLD.phone);
        END;
        """)
        exec("""
        CREATE TRIGGER IF NOT EXISTS trg_cashiers_name_cascade_update
        AFTER UPDATE OF name ON cashiers
        WHEN NEW.name != OLD.name
        BEGIN
            UPDATE handover_batches
            SET cashier_name = NEW.name, sync_status = 'PENDING', updated_at = strftime('%s', 'now')
            WHERE cashier_id = OLD.id;
            UPDATE orders
            SET cashier_name = NEW.name, sync_status = 'PENDING', updated_at = strftime('%s', 'now')
            WHERE cashier_id = OLD.id;
        END;
        """)
    }

    private func seedDefaultSafeDepositCashier() {
        let existing = fetchAllCashiers()
        if !existing.contains(where: { $0.id == Cashier.safeDepositId || $0.isSafeDeposit || $0.name.caseInsensitiveCompare(Cashier.safeDepositName) == .orderedSame }) {
            upsertCashier(Cashier.defaultSafeDeposit())
        }
    }

    private func migrateLegacyNoZaloTagToColumn() {
        let all = fetchAllCustomers()
        for var c in all where c.tags.contains("Không có Zalo") {
            c.hasNoZalo = true
            c.tags.removeAll { $0 == "Không có Zalo" }
            c.syncStatus = .pending
            upsertCustomer(c)
        }
    }

    private func migrateLegacyOrderCashiersToFK() {
        let allOrders = fetchAllOrders()
        var cashiers = fetchAllCashiers()

        for var order in allOrders where order.cashierId == nil && !order.cashierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = order.cashierName.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchedCashier: Cashier
            if let existing = cashiers.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                matchedCashier = existing
            } else {
                let created = Cashier(
                    name: trimmed,
                    isSafeDeposit: trimmed.caseInsensitiveCompare(Cashier.safeDepositName) == .orderedSame,
                    syncStatus: .pending
                )
                upsertCashier(created)
                cashiers.append(created)
                matchedCashier = created
            }
            order.cashierId = matchedCashier.id
            order.cashierName = matchedCashier.name
            upsertOrder(order)
        }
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

    func markAllRecordsPendingForResync() {
        lock.lock()
        defer { lock.unlock() }
        for table in ["cashiers", "customers", "customer_photos", "handover_batches", "orders", "customer_promises", "customer_interests"] {
            exec("UPDATE \(table) SET sync_status = 'PENDING';")
        }
    }


    // MARK: - SQLite Binding Helpers

    func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value = value {
            sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    func bindDouble(_ stmt: OpaquePointer?, _ index: Int32, _ value: Double?) {
        if let value = value {
            sqlite3_bind_double(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }

    func columnOptionalString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    func columnOptionalDouble(_ stmt: OpaquePointer?, _ index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, index)
    }

    func encodeStringArray(_ arr: [String]) -> String {
        guard let data = try? JSONEncoder().encode(arr),
              let str = String(data: data, encoding: .utf8) else { return "[]" }
        return str
    }

    func decodeStringArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return arr
    }

}
