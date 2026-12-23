import Foundation
import SQLite3

extension DatabaseManager {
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

    func parseCustomer(_ stmt: OpaquePointer?) -> Customer {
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


    func deduplicateCustomersByPhoneInternal() {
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

    func deleteCustomerRowOnly(id: String) {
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

}
