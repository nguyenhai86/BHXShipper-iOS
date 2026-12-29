import Foundation
import SQLite3

extension DatabaseManager {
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
               ocr_status, sync_status, note, staff_code, customer_paid,
               needs_distance_complaint, system_distance_km, actual_distance_km,
               distance_complaint_note, distance_complaint_resolved,
               created_at, updated_at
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
            ocr_status, sync_status, note, staff_code, customer_paid,
            needs_distance_complaint, system_distance_km, actual_distance_km,
            distance_complaint_note, distance_complaint_resolved,
            created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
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
            needs_distance_complaint = excluded.needs_distance_complaint,
            system_distance_km = excluded.system_distance_km,
            actual_distance_km = excluded.actual_distance_km,
            distance_complaint_note = excluded.distance_complaint_note,
            distance_complaint_resolved = excluded.distance_complaint_resolved,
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
            sqlite3_bind_int(stmt, 35, order.needsDistanceComplaint ? 1 : 0)
            bindDouble(stmt, 36, order.systemDistanceKm)
            bindDouble(stmt, 37, order.actualDistanceKm)
            bindText(stmt, 38, order.distanceComplaintNote)
            sqlite3_bind_int(stmt, 39, order.distanceComplaintResolved ? 1 : 0)
            sqlite3_bind_double(stmt, 40, order.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 41, order.updatedAt.timeIntervalSince1970)
            let rc = sqlite3_step(stmt)
            if rc != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                print("[DB] upsertOrder FAILED (rc=\(rc)): \(err)")
                AppErrorLogger.shared.log(
                    level: .error,
                    category: .database,
                    source: "DatabaseManager.upsertOrder",
                    message: "Lưu đơn hàng thất bại (rc=\(rc)): \(err)",
                    detail: "orderId=\(order.id), ov=\(order.invoiceCode)"
                )
            }
        } else {
            let err = String(cString: sqlite3_errmsg(db))
            print("[DB] upsertOrder PREPARE FAILED: \(err)")
            AppErrorLogger.shared.log(
                level: .error,
                category: .database,
                source: "DatabaseManager.upsertOrder",
                message: "Chuẩn bị SQL lưu đơn hàng thất bại: \(err)",
                detail: "orderId=\(order.id)"
            )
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

    func parseOrder(_ stmt: OpaquePointer?) -> Order {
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
            needsDistanceComplaint: sqlite3_column_int(stmt, 34) != 0,
            systemDistanceKm: columnOptionalDouble(stmt, 35),
            actualDistanceKm: columnOptionalDouble(stmt, 36),
            distanceComplaintNote: columnString(stmt, 37),
            distanceComplaintResolved: sqlite3_column_int(stmt, 38) != 0,
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 39)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 40))
        )
    }


    // MARK: - Deduplication Helpers

    func deduplicateOrdersByInvoiceCodeInternal() {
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

    func deleteOrderRowOnly(id: String) {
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

}
