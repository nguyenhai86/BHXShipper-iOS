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

    private var db: OpaquePointer?
    private let lock = NSLock()
    private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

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

    private func execSilent(_ sql: String) {
        guard let db = db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func createTablesAndMigrate() {
        let cashiersSQL = """
        CREATE TABLE IF NOT EXISTS cashiers (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL COLLATE NOCASE UNIQUE,
            is_safe_deposit INTEGER NOT NULL DEFAULT 0,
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

    // MARK: - Deduplication Helpers

    private func deduplicateOrdersByInvoiceCodeInternal() {
        let all = fetchAllOrders()
        let withCode = all.filter { !$0.invoiceCode.normalizedOVCode.isEmpty }
        let grouped = Dictionary(grouping: withCode, by: { $0.invoiceCode.normalizedOVCode })

        for (_, group) in grouped where group.count > 1 {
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

    private func deduplicateCustomersByPhoneInternal() {
        let all = fetchAllCustomers()
        let withPhone = all.filter { !$0.normalizedPhone.isEmpty }
        let grouped = Dictionary(grouping: withPhone, by: { $0.normalizedPhone })

        for (phone, group) in grouped where group.count > 1 {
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
                if dup.hasNoZalo { canonical.hasNoZalo = true }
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
                relinkCustomerChildren(fromCustomerId: dup.id, toCustomerId: canonical.id, toPhone: phone)
                deleteCustomerRowOnly(id: dup.id)
                enqueueDeletion(table: "customers", recordId: dup.id)
            }
            canonical.updatedAt = Date()
            canonical.syncStatus = .pending
            upsertCustomer(canonical)
        }
    }

    func relinkCustomerChildren(fromCustomerId oldId: String, toCustomerId newId: String, toPhone: String?) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }
        let cleanPhone = (toPhone ?? "").normalizedVNPhone
        let fkPhone: String? = cleanPhone.isEmpty ? nil : cleanPhone

        var orderStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE orders SET customer_id = ?, customer_phone = ?, sync_status = 'PENDING', updated_at = ? WHERE customer_id = ?;", -1, &orderStmt, nil) == SQLITE_OK {
            bindText(orderStmt, 1, newId)
            bindText(orderStmt, 2, fkPhone)
            sqlite3_bind_double(orderStmt, 3, Date().timeIntervalSince1970)
            bindText(orderStmt, 4, oldId)
            sqlite3_step(orderStmt)
        }
        sqlite3_finalize(orderStmt)

        var photoStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE customer_photos SET customer_id = ?, customer_phone = ?, sync_status = 'PENDING', updated_at = ? WHERE customer_id = ?;", -1, &photoStmt, nil) == SQLITE_OK {
            bindText(photoStmt, 1, newId)
            bindText(photoStmt, 2, fkPhone)
            sqlite3_bind_double(photoStmt, 3, Date().timeIntervalSince1970)
            bindText(photoStmt, 4, oldId)
            sqlite3_step(photoStmt)
        }
        sqlite3_finalize(photoStmt)

        var promiseStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE customer_promises SET customer_id = ?, customer_phone = ?, sync_status = 'PENDING', updated_at = ? WHERE customer_id = ?;", -1, &promiseStmt, nil) == SQLITE_OK {
            bindText(promiseStmt, 1, newId)
            bindText(promiseStmt, 2, fkPhone)
            sqlite3_bind_double(promiseStmt, 3, Date().timeIntervalSince1970)
            bindText(promiseStmt, 4, oldId)
            sqlite3_step(promiseStmt)
        }
        sqlite3_finalize(promiseStmt)

        var interestStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE customer_interests SET customer_id = ?, customer_phone = ?, sync_status = 'PENDING', updated_at = ? WHERE customer_id = ?;", -1, &interestStmt, nil) == SQLITE_OK {
            bindText(interestStmt, 1, newId)
            bindText(interestStmt, 2, fkPhone)
            sqlite3_bind_double(interestStmt, 3, Date().timeIntervalSince1970)
            bindText(interestStmt, 4, oldId)
            sqlite3_step(interestStmt)
        }
        sqlite3_finalize(interestStmt)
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

    // MARK: - 1. Cashiers CRUD

    func fetchAllCashiers() -> [Cashier] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, name, is_safe_deposit, sync_status, created_at, updated_at
        FROM cashiers
        ORDER BY is_safe_deposit DESC, name COLLATE NOCASE ASC;
        """
        var stmt: OpaquePointer?
        var results: [Cashier] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(Cashier(
                    id: columnString(stmt, 0),
                    name: columnString(stmt, 1),
                    isSafeDeposit: sqlite3_column_int(stmt, 2) != 0,
                    syncStatus: SyncStatus(rawValue: columnString(stmt, 3)) ?? .pending,
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
                ))
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    func fetchPendingSyncCashiers() -> [Cashier] {
        fetchAllCashiers().filter { $0.syncStatus == .pending || $0.syncStatus == .failed }
    }

    func upsertCashier(_ cashier: Cashier) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }

        let sql = """
        INSERT INTO cashiers (id, name, is_safe_deposit, sync_status, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            name = excluded.name,
            is_safe_deposit = excluded.is_safe_deposit,
            sync_status = excluded.sync_status,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, cashier.id)
            bindText(stmt, 2, cashier.name.trimmingCharacters(in: .whitespacesAndNewlines))
            sqlite3_bind_int(stmt, 3, cashier.isSafeDeposit ? 1 : 0)
            bindText(stmt, 4, cashier.syncStatus.rawValue)
            sqlite3_bind_double(stmt, 5, cashier.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 6, cashier.updatedAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    /// Xóa thu ngân — trả về false nếu đang bị ràng buộc FK1 (`handover_batches`)
    @discardableResult
    func deleteCashier(id: String) -> Bool {
        lock.lock()
        guard let db = db else { lock.unlock(); return false }
        var stmt: OpaquePointer?
        var ok = false
        if sqlite3_prepare_v2(db, "DELETE FROM cashiers WHERE id = ? AND is_safe_deposit = 0;", -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, id)
            let rc = sqlite3_step(stmt)
            ok = (rc == SQLITE_DONE && sqlite3_changes(db) > 0)
        }
        sqlite3_finalize(stmt)
        lock.unlock()
        if ok {
            enqueueDeletion(table: "cashiers", recordId: id)
        }
        return ok
    }

    // MARK: - 2. Customers CRUD

    func fetchAllCustomers() -> [Customer] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, name, phone, zalo_name, zalo_link, has_no_zalo, address, latitude, longitude, map_url,
               note, severity, ai_warning_summary, tags_json,
               loyalty_barcode, loyalty_barcode_format, sync_status, created_at, updated_at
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
            id, name, phone, zalo_name, zalo_link, has_no_zalo, address, latitude, longitude, map_url,
            note, severity, ai_warning_summary, tags_json,
            loyalty_barcode, loyalty_barcode_format, sync_status, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            name = excluded.name,
            phone = excluded.phone,
            zalo_name = excluded.zalo_name,
            zalo_link = excluded.zalo_link,
            has_no_zalo = excluded.has_no_zalo,
            address = excluded.address,
            latitude = excluded.latitude,
            longitude = excluded.longitude,
            map_url = excluded.map_url,
            note = excluded.note,
            severity = excluded.severity,
            ai_warning_summary = excluded.ai_warning_summary,
            tags_json = excluded.tags_json,
            loyalty_barcode = excluded.loyalty_barcode,
            loyalty_barcode_format = excluded.loyalty_barcode_format,
            sync_status = excluded.sync_status,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, customer.id)
            bindText(stmt, 2, customer.name)
            let cleanPhone = customer.phone.normalizedVNPhone
            bindText(stmt, 3, cleanPhone.isEmpty ? nil : cleanPhone)
            bindText(stmt, 4, customer.zaloName)
            bindText(stmt, 5, customer.zaloLink)
            sqlite3_bind_int(stmt, 6, customer.hasNoZalo ? 1 : 0)
            bindText(stmt, 7, customer.address)
            bindDouble(stmt, 8, customer.latitude)
            bindDouble(stmt, 9, customer.longitude)
            bindText(stmt, 10, customer.mapUrl)
            bindText(stmt, 11, customer.note)
            bindText(stmt, 12, customer.severity.rawValue)
            bindText(stmt, 13, customer.aiWarningSummary)
            bindText(stmt, 14, encodeStringArray(customer.tags))
            bindText(stmt, 15, customer.loyaltyBarcode.trimmingCharacters(in: .whitespacesAndNewlines))
            bindText(stmt, 16, customer.loyaltyBarcodeFormat.rawValue)
            bindText(stmt, 17, customer.syncStatus.rawValue)
            sqlite3_bind_double(stmt, 18, customer.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 19, customer.updatedAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func deleteCustomer(id: String) {
        let childPhotos = fetchPhotos(forCustomerId: id)
        for p in childPhotos {
            enqueueDeletion(table: "customer_photos", recordId: p.id)
        }
        let childPromises = fetchAllCustomerPromises().filter { $0.customerId == id }
        for pr in childPromises {
            enqueueDeletion(table: "customer_promises", recordId: pr.id)
        }
        let childInterests = fetchAllCustomerInterests().filter { $0.customerId == id }
        for item in childInterests {
            enqueueDeletion(table: "customer_interests", recordId: item.id)
        }
        lock.lock()
        if let db = db {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM customers WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, id)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        lock.unlock()
        enqueueDeletion(table: "customers", recordId: id)
    }

    private func parseCustomer(_ stmt: OpaquePointer?) -> Customer {
        Customer(
            id: columnString(stmt, 0),
            name: columnString(stmt, 1),
            phone: columnOptionalString(stmt, 2) ?? "",
            zaloName: columnString(stmt, 3),
            zaloLink: columnString(stmt, 4),
            hasNoZalo: sqlite3_column_int(stmt, 5) != 0,
            address: columnString(stmt, 6),
            latitude: columnOptionalDouble(stmt, 7),
            longitude: columnOptionalDouble(stmt, 8),
            mapUrl: columnString(stmt, 9),
            note: columnString(stmt, 10),
            severity: CustomerSeverity(rawValue: columnString(stmt, 11)) ?? .neutral,
            aiWarningSummary: columnString(stmt, 12),
            tags: decodeStringArray(columnString(stmt, 13)),
            loyaltyBarcode: columnString(stmt, 14),
            loyaltyBarcodeFormat: LoyaltyBarcodeFormat(rawValue: columnString(stmt, 15)) ?? .code128,
            syncStatus: SyncStatus(rawValue: columnString(stmt, 16)) ?? .pending,
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 17)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 18))
        )
    }

    // MARK: - 3. Customer Photos CRUD (FK2 customer_id + FK3 customer_phone)

    func fetchAllCustomerPhotos() -> [CustomerPhoto] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, customer_id, customer_phone, local_path, cloud_url, sort_order, sync_status, created_at, updated_at
        FROM customer_photos
        ORDER BY sort_order ASC, created_at ASC;
        """
        var stmt: OpaquePointer?
        var results: [CustomerPhoto] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let ph = columnOptionalString(stmt, 2)?.normalizedVNPhone
                results.append(CustomerPhoto(
                    id: columnString(stmt, 0),
                    customerId: columnString(stmt, 1),
                    customerPhone: (ph?.isEmpty == false) ? ph : nil,
                    localPath: columnOptionalString(stmt, 3),
                    cloudUrl: columnOptionalString(stmt, 4),
                    sortOrder: Int(sqlite3_column_int(stmt, 5)),
                    syncStatus: SyncStatus(rawValue: columnString(stmt, 6)) ?? .pending,
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8))
                ))
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    func fetchPhotos(forCustomerId customerId: String) -> [CustomerPhoto] {
        fetchAllCustomerPhotos().filter { $0.customerId == customerId }
    }

    func fetchPendingSyncCustomerPhotos() -> [CustomerPhoto] {
        fetchAllCustomerPhotos().filter { $0.syncStatus == .pending || $0.syncStatus == .failed }
    }

    func upsertCustomerPhoto(_ photo: CustomerPhoto) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }

        let sql = """
        INSERT INTO customer_photos (
            id, customer_id, customer_phone, local_path, cloud_url, sort_order, sync_status, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            customer_id = excluded.customer_id,
            customer_phone = excluded.customer_phone,
            local_path = excluded.local_path,
            cloud_url = excluded.cloud_url,
            sort_order = excluded.sort_order,
            sync_status = excluded.sync_status,
            updated_at = excluded.updated_at;
        """
        let cleanPhone = (photo.customerPhone ?? "").normalizedVNPhone
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, photo.id)
            bindText(stmt, 2, photo.customerId)
            bindText(stmt, 3, cleanPhone.isEmpty ? nil : cleanPhone)
            bindText(stmt, 4, photo.localPath)
            bindText(stmt, 5, photo.cloudUrl)
            sqlite3_bind_int(stmt, 6, Int32(photo.sortOrder))
            bindText(stmt, 7, photo.syncStatus.rawValue)
            sqlite3_bind_double(stmt, 8, photo.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 9, photo.updatedAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func deleteCustomerPhoto(id: String) {
        lock.lock()
        if let db = db {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM customer_photos WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, id)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        lock.unlock()
        enqueueDeletion(table: "customer_photos", recordId: id)
    }

    // MARK: - 4. Handover Batches CRUD (FK1 cashier_id)

    func fetchAllHandoverBatches() -> [HandoverBatch] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, cashier_id, cashier_name, total_amount, order_count,
               collage_local_path, collage_cloud_url, handover_time, note, sync_status, created_at, updated_at
        FROM handover_batches
        ORDER BY handover_time DESC;
        """
        var stmt: OpaquePointer?
        var results: [HandoverBatch] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(HandoverBatch(
                    id: columnString(stmt, 0),
                    cashierId: columnString(stmt, 1),
                    cashierName: columnString(stmt, 2),
                    totalAmount: Int(sqlite3_column_int64(stmt, 3)),
                    orderCount: Int(sqlite3_column_int(stmt, 4)),
                    collageLocalPath: columnOptionalString(stmt, 5),
                    collageCloudUrl: columnOptionalString(stmt, 6),
                    handoverTime: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7)),
                    note: columnString(stmt, 8),
                    syncStatus: SyncStatus(rawValue: columnString(stmt, 9)) ?? .pending,
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 10)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 11))
                ))
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    func fetchPendingSyncHandoverBatches() -> [HandoverBatch] {
        fetchAllHandoverBatches().filter { $0.syncStatus == .pending || $0.syncStatus == .failed }
    }

    func upsertHandoverBatch(_ batch: HandoverBatch) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }

        let sql = """
        INSERT INTO handover_batches (
            id, cashier_id, cashier_name, total_amount, order_count,
            collage_local_path, collage_cloud_url, handover_time, note, sync_status, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            cashier_id = excluded.cashier_id,
            cashier_name = excluded.cashier_name,
            total_amount = excluded.total_amount,
            order_count = excluded.order_count,
            collage_local_path = excluded.collage_local_path,
            collage_cloud_url = excluded.collage_cloud_url,
            handover_time = excluded.handover_time,
            note = excluded.note,
            sync_status = excluded.sync_status,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, batch.id)
            bindText(stmt, 2, batch.cashierId)
            bindText(stmt, 3, batch.cashierName)
            sqlite3_bind_int64(stmt, 4, Int64(batch.totalAmount))
            sqlite3_bind_int(stmt, 5, Int32(batch.orderCount))
            bindText(stmt, 6, batch.collageLocalPath)
            bindText(stmt, 7, batch.collageCloudUrl)
            sqlite3_bind_double(stmt, 8, batch.handoverTime.timeIntervalSince1970)
            bindText(stmt, 9, batch.note)
            bindText(stmt, 10, batch.syncStatus.rawValue)
            sqlite3_bind_double(stmt, 11, batch.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 12, batch.updatedAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func deleteHandoverBatch(id: String) {
        lock.lock()
        if let db = db {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM handover_batches WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, id)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        lock.unlock()
        enqueueDeletion(table: "handover_batches", recordId: id)
    }

    // MARK: - 5. Orders CRUD (FK4 customer_phone, FK5 customer_id, FK6 handover_batch_id, FK7 cashier_id)

    func fetchAllOrders() -> [Order] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, customer_id, customer_phone, handover_batch_id, cashier_id, batch_capture_id,
               order_type, payment_method, status,
               invoice_code, delivery_code, delivery_slot, summary, delivery_time,
               total_amount, collect_amount, transfer_amount, points_used,
               customer_name_hint, customer_phone_hint, customer_phone_last4,
               receiver_name, receiver_phone, delivery_address,
               cashier_name, handover_time,
               local_image_path, cloud_image_url, original_batch_image_path,
               ocr_status, sync_status, note, staff_code, customer_paid, created_at, updated_at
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
            id, customer_id, customer_phone, handover_batch_id, cashier_id, batch_capture_id,
            order_type, payment_method, status,
            invoice_code, delivery_code, delivery_slot, summary, delivery_time,
            total_amount, collect_amount, transfer_amount, points_used,
            customer_name_hint, customer_phone_hint, customer_phone_last4,
            receiver_name, receiver_phone, delivery_address,
            cashier_name, handover_time,
            local_image_path, cloud_image_url, original_batch_image_path,
            ocr_status, sync_status, note, staff_code, customer_paid, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            customer_id = excluded.customer_id,
            customer_phone = excluded.customer_phone,
            handover_batch_id = excluded.handover_batch_id,
            cashier_id = excluded.cashier_id,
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
            customer_paid = excluded.customer_paid,
            updated_at = excluded.updated_at;
        """

        let fkPhone: String? = {
            let clean = (order.customerPhone ?? "").normalizedVNPhone
            return clean.isEmpty ? nil : clean
        }()

        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, order.id)
            bindText(stmt, 2, order.customerId)
            bindText(stmt, 3, fkPhone)
            bindText(stmt, 4, order.handoverBatchId)
            bindText(stmt, 5, order.cashierId)
            bindText(stmt, 6, order.batchCaptureId)
            bindText(stmt, 7, order.orderType.rawValue)
            bindText(stmt, 8, order.paymentMethod.rawValue)
            bindText(stmt, 9, order.status.rawValue)
            bindText(stmt, 10, order.invoiceCode.normalizedOVCode)
            bindText(stmt, 11, order.deliveryCode.trimmingCharacters(in: .whitespacesAndNewlines))
            bindText(stmt, 12, order.deliverySlot)
            bindText(stmt, 13, order.summary)
            sqlite3_bind_double(stmt, 14, order.deliveryTime.timeIntervalSince1970)
            sqlite3_bind_int64(stmt, 15, Int64(order.totalAmount))
            sqlite3_bind_int64(stmt, 16, Int64(order.collectAmount))
            sqlite3_bind_int64(stmt, 17, Int64(order.transferAmount))
            sqlite3_bind_int64(stmt, 18, Int64(order.pointsUsed))
            bindText(stmt, 19, order.customerNameHint)
            bindText(stmt, 20, order.customerPhoneHint.normalizedVNPhone)
            bindText(stmt, 21, order.customerPhoneLast4)
            bindText(stmt, 22, order.receiverName)
            bindText(stmt, 23, order.receiverPhone.normalizedVNPhone)
            bindText(stmt, 24, order.deliveryAddress)
            bindText(stmt, 25, order.cashierName)
            bindDouble(stmt, 26, order.handoverTime?.timeIntervalSince1970)
            bindText(stmt, 27, order.localImagePath)
            bindText(stmt, 28, order.cloudImageUrl)
            bindText(stmt, 29, order.originalBatchImagePath)
            bindText(stmt, 30, order.ocrStatus.rawValue)
            bindText(stmt, 31, order.syncStatus.rawValue)
            bindText(stmt, 32, order.note)
            bindText(stmt, 33, order.staffCode)
            sqlite3_bind_int(stmt, 34, order.customerPaid ? 1 : 0)
            sqlite3_bind_double(stmt, 35, order.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 36, order.updatedAt.timeIntervalSince1970)
            let rc = sqlite3_step(stmt)
            if rc != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                print("[DB] upsertOrder FAILED (rc=\(rc)): \(err)")
            }
        } else {
            let err = String(cString: sqlite3_errmsg(db))
            print("[DB] upsertOrder PREPARE FAILED: \(err)")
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
        let handoverInterval = columnOptionalDouble(stmt, 25)
        let rawFKPhone = columnOptionalString(stmt, 2)?.normalizedVNPhone
        return Order(
            id: columnString(stmt, 0),
            customerId: columnOptionalString(stmt, 1),
            customerPhone: (rawFKPhone?.isEmpty == false) ? rawFKPhone : nil,
            handoverBatchId: columnOptionalString(stmt, 3),
            cashierId: columnOptionalString(stmt, 4),
            batchCaptureId: columnOptionalString(stmt, 5),
            orderType: OrderType(rawValue: columnString(stmt, 6)) ?? .delivery,
            paymentMethod: PaymentMethod(rawValue: columnString(stmt, 7)) ?? .cash,
            status: OrderStatus(rawValue: columnString(stmt, 8)) ?? .pendingHandover,
            invoiceCode: columnString(stmt, 9),
            deliveryCode: columnString(stmt, 10),
            deliverySlot: columnString(stmt, 11),
            summary: columnString(stmt, 12),
            deliveryTime: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 13)),
            totalAmount: Int(sqlite3_column_int64(stmt, 14)),
            collectAmount: Int(sqlite3_column_int64(stmt, 15)),
            transferAmount: Int(sqlite3_column_int64(stmt, 16)),
            pointsUsed: Int(sqlite3_column_int64(stmt, 17)),
            customerNameHint: columnString(stmt, 18),
            customerPhoneHint: columnString(stmt, 19),
            customerPhoneLast4: columnString(stmt, 20),
            receiverName: columnString(stmt, 21),
            receiverPhone: columnString(stmt, 22),
            deliveryAddress: columnString(stmt, 23),
            cashierName: columnString(stmt, 24),
            handoverTime: handoverInterval.map { Date(timeIntervalSince1970: $0) },
            localImagePath: columnOptionalString(stmt, 26),
            cloudImageUrl: columnOptionalString(stmt, 27),
            originalBatchImagePath: columnOptionalString(stmt, 28),
            ocrStatus: OcrStatus(rawValue: columnString(stmt, 29)) ?? .done,
            syncStatus: SyncStatus(rawValue: columnString(stmt, 30)) ?? .pending,
            note: columnString(stmt, 31),
            staffCode: columnString(stmt, 32),
            customerPaid: sqlite3_column_int(stmt, 33) != 0,
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 34)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 35))
        )
    }

    // MARK: - SQLite Binding Helpers

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value = value {
            sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, SQLITE_TRANSIENT)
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

    private func encodeStringArray(_ arr: [String]) -> String {
        guard let data = try? JSONEncoder().encode(arr),
              let str = String(data: data, encoding: .utf8) else { return "[]" }
        return str
    }

    private func decodeStringArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return arr
    }

    // MARK: - 6. Customer Promises CRUD (FK8 customer_id, FK9 customer_phone, FK10 order_id)

    func fetchAllCustomerPromises() -> [CustomerPromise] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, customer_id, customer_phone, order_id, kind, item_name, customer_name_snapshot,
               note, due_date, is_completed, completed_at, sync_status, created_at, updated_at
        FROM customer_promises
        ORDER BY is_completed ASC, created_at DESC;
        """
        var stmt: OpaquePointer?
        var results: [CustomerPromise] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let rawPhone = columnOptionalString(stmt, 2)?.normalizedVNPhone
                let dueInterval = columnOptionalDouble(stmt, 8)
                let completedInterval = columnOptionalDouble(stmt, 10)
                results.append(CustomerPromise(
                    id: columnString(stmt, 0),
                    customerId: columnOptionalString(stmt, 1),
                    customerPhone: (rawPhone?.isEmpty == false) ? rawPhone : nil,
                    orderId: columnOptionalString(stmt, 3),
                    kind: CustomerPromiseKind(rawValue: columnString(stmt, 4)) ?? .restockAlert,
                    itemName: columnString(stmt, 5),
                    customerNameSnapshot: columnString(stmt, 6),
                    note: columnString(stmt, 7),
                    dueDate: dueInterval.map { Date(timeIntervalSince1970: $0) },
                    isCompleted: sqlite3_column_int(stmt, 9) != 0,
                    completedAt: completedInterval.map { Date(timeIntervalSince1970: $0) },
                    syncStatus: SyncStatus(rawValue: columnString(stmt, 11)) ?? .pending,
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 12)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 13))
                ))
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    func fetchPendingSyncCustomerPromises() -> [CustomerPromise] {
        fetchAllCustomerPromises().filter { $0.syncStatus == .pending || $0.syncStatus == .failed }
    }

    func upsertCustomerPromise(_ promise: CustomerPromise) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }

        let sql = """
        INSERT INTO customer_promises (
            id, customer_id, customer_phone, order_id, kind, item_name, customer_name_snapshot,
            note, due_date, is_completed, completed_at, sync_status, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            customer_id = excluded.customer_id,
            customer_phone = excluded.customer_phone,
            order_id = excluded.order_id,
            kind = excluded.kind,
            item_name = excluded.item_name,
            customer_name_snapshot = excluded.customer_name_snapshot,
            note = excluded.note,
            due_date = excluded.due_date,
            is_completed = excluded.is_completed,
            completed_at = excluded.completed_at,
            sync_status = excluded.sync_status,
            updated_at = excluded.updated_at;
        """
        let cleanPhone = (promise.customerPhone ?? "").normalizedVNPhone
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, promise.id)
            bindText(stmt, 2, promise.customerId)
            bindText(stmt, 3, cleanPhone.isEmpty ? nil : cleanPhone)
            bindText(stmt, 4, promise.orderId)
            bindText(stmt, 5, promise.kind.rawValue)
            bindText(stmt, 6, promise.itemName.trimmingCharacters(in: .whitespacesAndNewlines))
            bindText(stmt, 7, promise.customerNameSnapshot.trimmingCharacters(in: .whitespacesAndNewlines))
            bindText(stmt, 8, promise.note.trimmingCharacters(in: .whitespacesAndNewlines))
            bindDouble(stmt, 9, promise.dueDate?.timeIntervalSince1970)
            sqlite3_bind_int(stmt, 10, promise.isCompleted ? 1 : 0)
            bindDouble(stmt, 11, promise.completedAt?.timeIntervalSince1970)
            bindText(stmt, 12, promise.syncStatus.rawValue)
            sqlite3_bind_double(stmt, 13, promise.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 14, promise.updatedAt.timeIntervalSince1970)
            let rc = sqlite3_step(stmt)
            if rc != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                print("[DB] upsertCustomerPromise FAILED (rc=\(rc)): \(err)")
            }
        }
        sqlite3_finalize(stmt)
    }

    func deleteCustomerPromise(id: String) {
        lock.lock()
        if let db = db {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM customer_promises WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, id)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        lock.unlock()
        enqueueDeletion(table: "customer_promises", recordId: id)
    }

    // MARK: - 7. Customer Interests CRUD (Khách tiềm năng / Chào hàng — FK11 customer_id, FK12 customer_phone)

    func fetchAllCustomerInterests() -> [CustomerInterest] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, customer_id, customer_phone, customer_name_snapshot,
               product_name, product_key, note, is_high_priority,
               last_contacted_at, sync_status, created_at, updated_at
        FROM customer_interests
        ORDER BY is_high_priority DESC, updated_at DESC;
        """
        var stmt: OpaquePointer?
        var results: [CustomerInterest] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let rawPhone = columnOptionalString(stmt, 2)?.normalizedVNPhone
                let contactedInterval = columnOptionalDouble(stmt, 8)
                let pName = columnString(stmt, 4)
                let rawKey = columnString(stmt, 5)
                results.append(CustomerInterest(
                    id: columnString(stmt, 0),
                    customerId: columnOptionalString(stmt, 1),
                    customerPhone: (rawPhone?.isEmpty == false) ? rawPhone : nil,
                    customerNameSnapshot: columnString(stmt, 3),
                    productName: pName,
                    productKey: rawKey.isEmpty ? CustomerInterest.makeProductKey(from: pName) : rawKey,
                    note: columnString(stmt, 6),
                    isHighPriority: sqlite3_column_int(stmt, 7) != 0,
                    lastContactedAt: contactedInterval.map { Date(timeIntervalSince1970: $0) },
                    syncStatus: SyncStatus(rawValue: columnString(stmt, 9)) ?? .pending,
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 10)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 11))
                ))
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    func fetchPendingSyncCustomerInterests() -> [CustomerInterest] {
        fetchAllCustomerInterests().filter { $0.syncStatus == .pending || $0.syncStatus == .failed }
    }

    func upsertCustomerInterest(_ interest: CustomerInterest) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return }

        let sql = """
        INSERT INTO customer_interests (
            id, customer_id, customer_phone, customer_name_snapshot,
            product_name, product_key, note, is_high_priority,
            last_contacted_at, sync_status, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            customer_id = excluded.customer_id,
            customer_phone = excluded.customer_phone,
            customer_name_snapshot = excluded.customer_name_snapshot,
            product_name = excluded.product_name,
            product_key = excluded.product_key,
            note = excluded.note,
            is_high_priority = excluded.is_high_priority,
            last_contacted_at = excluded.last_contacted_at,
            sync_status = excluded.sync_status,
            updated_at = excluded.updated_at;
        """
        let cleanPhone = (interest.customerPhone ?? "").normalizedVNPhone
        let trimmedProduct = interest.productName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normKey = CustomerInterest.makeProductKey(from: trimmedProduct)
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, interest.id)
            bindText(stmt, 2, interest.customerId)
            bindText(stmt, 3, cleanPhone.isEmpty ? nil : cleanPhone)
            bindText(stmt, 4, interest.customerNameSnapshot.trimmingCharacters(in: .whitespacesAndNewlines))
            bindText(stmt, 5, trimmedProduct)
            bindText(stmt, 6, normKey)
            bindText(stmt, 7, interest.note.trimmingCharacters(in: .whitespacesAndNewlines))
            sqlite3_bind_int(stmt, 8, interest.isHighPriority ? 1 : 0)
            bindDouble(stmt, 9, interest.lastContactedAt?.timeIntervalSince1970)
            bindText(stmt, 10, interest.syncStatus.rawValue)
            sqlite3_bind_double(stmt, 11, interest.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 12, interest.updatedAt.timeIntervalSince1970)
            let rc = sqlite3_step(stmt)
            if rc != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                print("[DB] upsertCustomerInterest FAILED (rc=\(rc)): \(err)")
            }
        }
        sqlite3_finalize(stmt)
    }

    func deleteCustomerInterest(id: String) {
        lock.lock()
        if let db = db {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM customer_interests WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, id)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        lock.unlock()
        enqueueDeletion(table: "customer_interests", recordId: id)
    }

    // MARK: - Full 7-Table Backup Export & Safe Import

    struct BackupPayload: Codable {
        let exportedAt: Date
        let cashiers: [Cashier]
        let customers: [Customer]
        let customerPhotos: [CustomerPhoto]
        let handoverBatches: [HandoverBatch]
        let orders: [Order]
        let customerPromises: [CustomerPromise]
        let customerInterests: [CustomerInterest]

        init(
            exportedAt: Date,
            cashiers: [Cashier],
            customers: [Customer],
            customerPhotos: [CustomerPhoto],
            handoverBatches: [HandoverBatch],
            orders: [Order],
            customerPromises: [CustomerPromise],
            customerInterests: [CustomerInterest]
        ) {
            self.exportedAt = exportedAt
            self.cashiers = cashiers
            self.customers = customers
            self.customerPhotos = customerPhotos
            self.handoverBatches = handoverBatches
            self.orders = orders
            self.customerPromises = customerPromises
            self.customerInterests = customerInterests
        }

        enum CodingKeys: String, CodingKey {
            case exportedAt, cashiers, customers, customerPhotos, handoverBatches, orders, customerPromises, customerInterests
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            exportedAt = (try? c.decode(Date.self, forKey: .exportedAt)) ?? Date()
            cashiers = (try? c.decodeIfPresent([Cashier].self, forKey: .cashiers)) ?? []
            customers = (try? c.decodeIfPresent([Customer].self, forKey: .customers)) ?? []
            customerPhotos = (try? c.decodeIfPresent([CustomerPhoto].self, forKey: .customerPhotos)) ?? []
            handoverBatches = (try? c.decodeIfPresent([HandoverBatch].self, forKey: .handoverBatches)) ?? []
            orders = (try? c.decodeIfPresent([Order].self, forKey: .orders)) ?? []
            customerPromises = (try? c.decodeIfPresent([CustomerPromise].self, forKey: .customerPromises)) ?? []
            customerInterests = (try? c.decodeIfPresent([CustomerInterest].self, forKey: .customerInterests)) ?? []
        }
    }

    struct ImportBackupSummary {
        var cashiersImported: Int = 0
        var customersImported: Int = 0
        var photosImported: Int = 0
        var batchesImported: Int = 0
        var ordersImported: Int = 0
        var promisesImported: Int = 0
        var interestsImported: Int = 0

        var totalImported: Int {
            cashiersImported + customersImported + photosImported + batchesImported + ordersImported + promisesImported + interestsImported
        }
    }

    func exportBackupJSON() -> Data? {
        let payload = BackupPayload(
            exportedAt: Date(),
            cashiers: fetchAllCashiers(),
            customers: fetchAllCustomers(),
            customerPhotos: fetchAllCustomerPhotos(),
            handoverBatches: fetchAllHandoverBatches(),
            orders: fetchAllOrders(),
            customerPromises: fetchAllCustomerPromises(),
            customerInterests: fetchAllCustomerInterests()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(payload)
    }

    /// Khôi phục an toàn từ file sao lưu JSON (theo đúng thứ tự Cha -> Con bảo toàn toàn bộ 10 Khóa ngoại, không ghi đè mất dữ liệu mới hơn)
    func importBackupJSON(data: Data) throws -> ImportBackupSummary {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(BackupPayload.self, from: data)

        var summary = ImportBackupSummary()

        // 1. Cashiers (xử lý trùng UNIQUE name bằng bản đồ ánh xạ ID)
        let existingCashiers = fetchAllCashiers()
        var cashierIdByName: [String: String] = [:]
        var validCashierIds = Set<String>()
        for c in existingCashiers {
            cashierIdByName[c.name.lowercased()] = c.id
            validCashierIds.insert(c.id)
        }
        var cashierIdRemap: [String: String] = [:]

        for var c in payload.cashiers {
            let trimmedName = c.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else { continue }
            let nameKey = trimmedName.lowercased()
            if let existingId = cashierIdByName[nameKey], existingId != c.id {
                cashierIdRemap[c.id] = existingId
                continue
            }
            c.name = trimmedName
            c.syncStatus = .pending
            upsertCashier(c)
            cashierIdByName[nameKey] = c.id
            validCashierIds.insert(c.id)
            summary.cashiersImported += 1
        }

        // 2. Customers (xử lý trùng UNIQUE phone bằng bản đồ ánh xạ ID)
        let existingCustomers = fetchAllCustomers()
        var customerById: [String: Customer] = [:]
        var customerIdByPhone: [String: String] = [:]
        for cust in existingCustomers {
            customerById[cust.id] = cust
            if !cust.normalizedPhone.isEmpty {
                customerIdByPhone[cust.normalizedPhone] = cust.id
            }
        }
        var customerIdRemap: [String: String] = [:]

        for var cust in payload.customers {
            let cleanPhone = cust.phone.normalizedVNPhone
            if !cleanPhone.isEmpty, let existingId = customerIdByPhone[cleanPhone], existingId != cust.id {
                customerIdRemap[cust.id] = existingId
                continue
            }
            if let existing = customerById[cust.id], existing.updatedAt > cust.updatedAt {
                continue
            }
            cust.phone = cleanPhone
            cust.syncStatus = .pending
            upsertCustomer(cust)
            customerById[cust.id] = cust
            if !cleanPhone.isEmpty {
                customerIdByPhone[cleanPhone] = cust.id
            }
            summary.customersImported += 1
        }

        // 3. Customer Photos (FK2 customer_id, FK3 customer_phone)
        let existingPhotoIds = Set(fetchAllCustomerPhotos().map { $0.id })
        for var photo in payload.customerPhotos {
            let mappedCustId = customerIdRemap[photo.customerId] ?? photo.customerId
            guard let parent = customerById[mappedCustId] else { continue }
            if existingPhotoIds.contains(photo.id) { continue }
            photo.customerId = parent.id
            photo.customerPhone = parent.normalizedPhone.isEmpty ? nil : parent.normalizedPhone
            photo.syncStatus = .pending
            upsertCustomerPhoto(photo)
            summary.photosImported += 1
        }

        // 4. Handover Batches (FK1 cashier_id)
        let existingBatchesById = Dictionary(uniqueKeysWithValues: fetchAllHandoverBatches().map { ($0.id, $0) })
        var validBatchIds = Set(existingBatchesById.keys)
        for var batch in payload.handoverBatches {
            let mappedCashierId = cashierIdRemap[batch.cashierId] ?? batch.cashierId
            guard validCashierIds.contains(mappedCashierId) else { continue }
            if let existing = existingBatchesById[batch.id], existing.updatedAt > batch.updatedAt {
                continue
            }
            batch.cashierId = mappedCashierId
            batch.syncStatus = .pending
            upsertHandoverBatch(batch)
            validBatchIds.insert(batch.id)
            summary.batchesImported += 1
        }

        // 5. Orders (FK4 customer_phone, FK5 customer_id, FK6 handover_batch_id, FK7 cashier_id, UNIQUE invoice_code)
        let existingOrders = fetchAllOrders()
        var existingOrderById = Dictionary(uniqueKeysWithValues: existingOrders.map { ($0.id, $0) })
        var existingOrderByOV: [String: Order] = [:]
        for o in existingOrders {
            let norm = o.invoiceCode.normalizedOVCode
            if !norm.isEmpty { existingOrderByOV[norm] = o }
        }
        var orderIdRemap: [String: String] = [:]

        for var ord in payload.orders {
            let normOV = ord.invoiceCode.normalizedOVCode
            if !normOV.isEmpty, let byOV = existingOrderByOV[normOV], byOV.id != ord.id {
                orderIdRemap[ord.id] = byOV.id
                if byOV.updatedAt >= ord.updatedAt { continue }
                ord.id = byOV.id
            } else if let byId = existingOrderById[ord.id], byId.updatedAt > ord.updatedAt {
                continue
            }

            if let cid = ord.customerId {
                let mappedCid = customerIdRemap[cid] ?? cid
                if let parentCust = customerById[mappedCid] {
                    ord.customerId = parentCust.id
                    ord.customerPhone = parentCust.normalizedPhone.isEmpty ? nil : parentCust.normalizedPhone
                } else {
                    ord.customerId = nil
                    ord.customerPhone = nil
                }
            } else if let cPhone = ord.customerPhone?.normalizedVNPhone, !cPhone.isEmpty,
                      let mappedCid = customerIdByPhone[cPhone] {
                ord.customerId = mappedCid
                ord.customerPhone = cPhone
            } else {
                ord.customerPhone = nil
            }

            if let bId = ord.handoverBatchId, !validBatchIds.contains(bId) {
                ord.handoverBatchId = nil
            }
            if let cashId = ord.cashierId {
                let mappedCash = cashierIdRemap[cashId] ?? cashId
                ord.cashierId = validCashierIds.contains(mappedCash) ? mappedCash : nil
            }

            ord.invoiceCode = normOV
            ord.syncStatus = .pending
            upsertOrder(ord)
            existingOrderById[ord.id] = ord
            if !normOV.isEmpty { existingOrderByOV[normOV] = ord }
            summary.ordersImported += 1
        }

        // 6. Customer Promises (FK8 customer_id, FK9 customer_phone, FK10 order_id)
        let existingPromiseById = Dictionary(uniqueKeysWithValues: fetchAllCustomerPromises().map { ($0.id, $0) })
        for var pr in payload.customerPromises {
            if let existing = existingPromiseById[pr.id], existing.updatedAt > pr.updatedAt {
                continue
            }
            if let cid = pr.customerId {
                let mappedCid = customerIdRemap[cid] ?? cid
                if let parentCust = customerById[mappedCid] {
                    pr.customerId = parentCust.id
                    pr.customerPhone = parentCust.normalizedPhone.isEmpty ? nil : parentCust.normalizedPhone
                } else {
                    pr.customerId = nil
                    pr.customerPhone = nil
                }
            } else {
                pr.customerPhone = nil
            }
            if let oid = pr.orderId {
                let mappedOid = orderIdRemap[oid] ?? oid
                pr.orderId = existingOrderById[mappedOid] != nil ? mappedOid : nil
            }
            pr.syncStatus = .pending
            upsertCustomerPromise(pr)
            summary.promisesImported += 1
        }

        // 7. Customer Interests (FK11 customer_id, FK12 customer_phone)
        let existingInterestById = Dictionary(uniqueKeysWithValues: fetchAllCustomerInterests().map { ($0.id, $0) })
        for var item in payload.customerInterests {
            if let existing = existingInterestById[item.id], existing.updatedAt > item.updatedAt {
                continue
            }
            if let cid = item.customerId {
                let mappedCid = customerIdRemap[cid] ?? cid
                if let parentCust = customerById[mappedCid] {
                    item.customerId = parentCust.id
                    item.customerPhone = parentCust.normalizedPhone.isEmpty ? nil : parentCust.normalizedPhone
                } else {
                    item.customerId = nil
                    item.customerPhone = nil
                }
            } else {
                item.customerPhone = nil
            }
            item.productKey = CustomerInterest.makeProductKey(from: item.productName)
            item.syncStatus = .pending
            upsertCustomerInterest(item)
            summary.interestsImported += 1
        }

        return summary
    }
}
