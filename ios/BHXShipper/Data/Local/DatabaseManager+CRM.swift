import Foundation
import SQLite3

extension DatabaseManager {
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
                AppErrorLogger.shared.log(
                    level: .error,
                    category: .database,
                    source: "DatabaseManager.upsertCustomerPromise",
                    message: "Lưu lịch hẹn khách thất bại (rc=\(rc)): \(err)",
                    detail: "id=\(promise.id)"
                )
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
                AppErrorLogger.shared.log(
                    level: .error,
                    category: .database,
                    source: "DatabaseManager.upsertCustomerInterest",
                    message: "Lưu khách tiềm năng thất bại (rc=\(rc)): \(err)",
                    detail: "id=\(interest.id)"
                )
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
