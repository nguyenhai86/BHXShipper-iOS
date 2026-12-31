import Foundation
import SQLite3

extension DatabaseManager {
    // MARK: - 1. Cashiers CRUD

    func fetchAllCashiers() -> [Cashier] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = db else { return [] }

        let sql = """
        SELECT id, name, is_safe_deposit, is_active, sync_status, created_at, updated_at
        FROM cashiers
        ORDER BY is_safe_deposit DESC, is_active DESC, name COLLATE NOCASE ASC;
        """
        var stmt: OpaquePointer?
        var results: [Cashier] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let isSafe = sqlite3_column_int(stmt, 2) != 0
                let isActive = isSafe ? true : (sqlite3_column_int(stmt, 3) != 0)
                results.append(Cashier(
                    id: columnString(stmt, 0),
                    name: columnString(stmt, 1),
                    isSafeDeposit: isSafe,
                    isActive: isActive,
                    syncStatus: SyncStatus(rawValue: columnString(stmt, 4)) ?? .pending,
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6))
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
        INSERT INTO cashiers (id, name, is_safe_deposit, is_active, sync_status, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            name = excluded.name,
            is_safe_deposit = excluded.is_safe_deposit,
            is_active = excluded.is_active,
            sync_status = excluded.sync_status,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, cashier.id)
            bindText(stmt, 2, cashier.name.trimmingCharacters(in: .whitespacesAndNewlines))
            sqlite3_bind_int(stmt, 3, cashier.isSafeDeposit ? 1 : 0)
            sqlite3_bind_int(stmt, 4, (cashier.isSafeDeposit || cashier.isActive) ? 1 : 0)
            bindText(stmt, 5, cashier.syncStatus.rawValue)
            sqlite3_bind_double(stmt, 6, cashier.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 7, cashier.updatedAt.timeIntervalSince1970)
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

}
