import Foundation
import SwiftUI
import UIKit
import CoreLocation

extension AppStore {
    // MARK: - Hẹn hàng & Nợ hàng khách (`customer_promises` — FK8, FK9, FK10)

    var openPromises: [CustomerPromise] {
        customerPromises
            .filter { $0.isOpen }
            .sorted { a, b in
                if a.kind != b.kind { return a.kind == .owedItem }
                return (a.dueDate ?? a.createdAt) < (b.dueDate ?? b.createdAt)
            }
    }

    var openOwedItemPromises: [CustomerPromise] {
        openPromises.filter { $0.kind == .owedItem }
    }

    var openRestockPromises: [CustomerPromise] {
        openPromises.filter { $0.kind == .restockAlert }
    }

    func promises(for customer: Customer) -> [CustomerPromise] {
        let cleanPhone = customer.normalizedPhone
        return customerPromises
            .filter { p in
                p.customerId == customer.id ||
                (!cleanPhone.isEmpty && p.customerPhone?.normalizedVNPhone == cleanPhone)
            }
            .sorted { a, b in
                if a.isCompleted != b.isCompleted { return !a.isCompleted }
                return a.updatedAt > b.updatedAt
            }
    }

    func promises(for order: Order) -> [CustomerPromise] {
        customerPromises
            .filter { $0.orderId == order.id }
            .sorted { a, b in
                if a.isCompleted != b.isCompleted { return !a.isCompleted }
                return a.updatedAt > b.updatedAt
            }
    }

    func customer(forPromise promise: CustomerPromise) -> Customer? {
        if let cid = promise.customerId, let byId = customer(forId: cid) {
            return byId
        }
        if let phone = promise.customerPhone?.normalizedVNPhone, !phone.isEmpty {
            return customers.first { $0.normalizedPhone == phone }
        }
        return nil
    }

    func order(forPromise promise: CustomerPromise) -> Order? {
        guard let oid = promise.orderId, !oid.isEmpty else { return nil }
        return orders.first { $0.id == oid }
    }

    /// Lưu ghi chú Hẹn hàng / Nợ hàng — tự bảo toàn FK8 (`customer_id`), FK9 (`customer_phone`), FK10 (`order_id`)
    func savePromise(_ promise: CustomerPromise, newCustomerPhone: String? = nil) {
        var updated = promise
        updated.itemName = updated.itemName.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.note = updated.note.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.customerNameSnapshot = updated.customerNameSnapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.itemName.isEmpty else { return }

        // Giải quyết FK8 & FK9 hợp lệ với bảng `customers`
        var resolvedCustomer: Customer? = customer(forId: updated.customerId)
        if resolvedCustomer == nil, let rawPhone = (newCustomerPhone ?? updated.customerPhone)?.normalizedVNPhone, rawPhone.count >= 9 {
            if let existing = customers.first(where: { $0.normalizedPhone == rawPhone }) {
                resolvedCustomer = existing
            } else {
                let fallbackName = updated.customerNameSnapshot.isEmpty ? "Khách \(rawPhone.phoneLast4)" : updated.customerNameSnapshot
                if let res = upsertCustomerFromOrderInfo(name: fallbackName, phone: rawPhone, address: "") {
                    resolvedCustomer = res.customer
                }
            }
        }

        if let cust = resolvedCustomer {
            updated.customerId = cust.id
            updated.customerPhone = cust.normalizedPhone.isEmpty ? nil : cust.normalizedPhone
            if updated.customerNameSnapshot.isEmpty {
                updated.customerNameSnapshot = cust.name
            }
        } else {
            updated.customerId = nil
            updated.customerPhone = nil
        }

        // Đảm bảo FK10 (`order_id`) tồn tại trong `orders`
        if let oid = updated.orderId, !orders.contains(where: { $0.id == oid }) {
            updated.orderId = nil
        }

        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomerPromise(updated)
        reloadAll()
        showToast(updated.kind == .owedItem ? "Đã ghi nợ hàng khách" : "Đã ghi hẹn có hàng")
    }

    func togglePromiseCompleted(_ promise: CustomerPromise) {
        var updated = promise
        updated.isCompleted.toggle()
        updated.completedAt = updated.isCompleted ? Date() : nil
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomerPromise(updated)
        reloadAll()
        showToast(updated.isCompleted ? "Đã xong: \(updated.itemName)" : "Đã mở lại: \(updated.itemName)")
    }

    func deletePromise(_ promise: CustomerPromise) {
        DatabaseManager.shared.deleteCustomerPromise(id: promise.id)
        reloadAll()
        showToast("Đã xóa ghi chú")
    }

    // MARK: - Khách tiềm năng / Chào hàng (`customer_interests` — FK11, FK12)

    /// Danh sách nhóm món hàng tự gom (kết hợp Khách tiềm năng + Hẹn có hàng đang mở)
    var salesProductGroups: [SalesProductGroup] {
        var displayByKey: [String: String] = [:]
        var interestCounts: [String: Int] = [:]
        var restockCounts: [String: Int] = [:]

        for item in customerInterests {
            let key = item.effectiveProductKey
            guard !key.isEmpty else { continue }
            interestCounts[key, default: 0] += 1
            if displayByKey[key] == nil || (!item.productName.isEmpty && item.productName.count > (displayByKey[key]?.count ?? 0) && displayByKey[key] == key) {
                displayByKey[key] = item.productName
            }
        }

        // Đếm thêm các khách đang "Hẹn có hàng" khớp theo tên món (trùng key hoặc chứa từ khóa món)
        let openRestocks = openRestockPromises
        for promise in openRestocks {
            let pNorm = CustomerInterest.makeProductKey(from: promise.itemName)
            guard !pNorm.isEmpty else { continue }
            var matchedAnyKey = false
            for key in interestCounts.keys {
                if pNorm == key || pNorm.contains(key) || key.contains(pNorm) {
                    restockCounts[key, default: 0] += 1
                    matchedAnyKey = true
                }
            }
            if !matchedAnyKey {
                restockCounts[pNorm, default: 0] += 1
                if displayByKey[pNorm] == nil {
                    displayByKey[pNorm] = promise.itemName.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        let allKeys = Set(interestCounts.keys).union(restockCounts.keys)
        return allKeys.map { key in
            SalesProductGroup(
                productKey: key,
                displayName: displayByKey[key] ?? key,
                interestCount: interestCounts[key] ?? 0,
                restockPromiseCount: restockCounts[key] ?? 0
            )
        }
        .sorted { a, b in
            if a.totalCount != b.totalCount { return a.totalCount > b.totalCount }
            return a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
        }
    }

    /// Gợi ý tên món hàng đã từng lưu (ưu tiên món phổ biến nhất để không gõ lệch chính tả)
    var savedSalesProductNames: [String] {
        salesProductGroups.map { $0.displayName }
    }

    func interests(for customer: Customer) -> [CustomerInterest] {
        let cleanPhone = customer.normalizedPhone
        return customerInterests
            .filter { item in
                item.customerId == customer.id ||
                (!cleanPhone.isEmpty && item.customerPhone?.normalizedVNPhone == cleanPhone)
            }
            .sorted { a, b in
                if a.isHighPriority != b.isHighPriority { return a.isHighPriority }
                return a.productName.localizedCaseInsensitiveCompare(b.productName) == .orderedAscending
            }
    }

    func customer(forInterest interest: CustomerInterest) -> Customer? {
        if let cid = interest.customerId, let byId = customer(forId: cid) {
            return byId
        }
        if let phone = interest.customerPhone?.normalizedVNPhone, !phone.isEmpty {
            return customers.first { $0.normalizedPhone == phone }
        }
        return nil
    }

    /// Chuẩn hóa tên món hiển thị theo tên chuẩn đã có nếu trùng `productKey` (VD: "sua chua" -> "Sữa chua")
    func canonicalProductName(for rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let key = CustomerInterest.makeProductKey(from: trimmed)
        // Nếu người dùng gõ có dấu hoặc chữ hoa đẹp thì giữ, còn nếu gõ không dấu mà đã có bản có dấu thì lấy bản có dấu
        if let existing = customerInterests.first(where: { $0.effectiveProductKey == key }) {
            let trimmedIsPlainASCII = (trimmed.lowercased() == key)
            let existingHasDiacritics = (existing.productName.lowercased() != key)
            if trimmedIsPlainASCII && existingHasDiacritics {
                return existing.productName
            }
        }
        return trimmed
    }

    /// Lưu 1 mục Khách tiềm năng — tự bảo toàn FK11/FK12 & gộp nếu cùng khách + cùng món
    func saveInterest(_ interest: CustomerInterest, newCustomerPhone: String? = nil, silent: Bool = false) {
        var updated = interest
        let trimmedProduct = canonicalProductName(for: updated.productName)
        guard !trimmedProduct.isEmpty else { return }

        updated.productName = trimmedProduct
        updated.productKey = CustomerInterest.makeProductKey(from: trimmedProduct)
        updated.note = updated.note.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.customerNameSnapshot = updated.customerNameSnapshot.trimmingCharacters(in: .whitespacesAndNewlines)

        // Giải quyết FK11 & FK12 hợp lệ với bảng `customers`
        var resolvedCustomer: Customer? = customer(forId: updated.customerId)
        if resolvedCustomer == nil, let rawPhone = (newCustomerPhone ?? updated.customerPhone)?.normalizedVNPhone, rawPhone.count >= 9 {
            if let existing = customers.first(where: { $0.normalizedPhone == rawPhone }) {
                resolvedCustomer = existing
            } else {
                let fallbackName = updated.customerNameSnapshot.isEmpty ? "Khách \(rawPhone.phoneLast4)" : updated.customerNameSnapshot
                if let res = upsertCustomerFromOrderInfo(name: fallbackName, phone: rawPhone, address: "") {
                    resolvedCustomer = res.customer
                }
            }
        }

        if let cust = resolvedCustomer {
            updated.customerId = cust.id
            updated.customerPhone = cust.normalizedPhone.isEmpty ? nil : cust.normalizedPhone
            if updated.customerNameSnapshot.isEmpty {
                updated.customerNameSnapshot = cust.name
            }
        } else {
            updated.customerId = nil
            updated.customerPhone = nil
        }

        // Chống trùng (cùng 1 khách + cùng 1 productKey): tự gộp vào bản ghi đã có
        if let cid = updated.customerId,
           let duplicate = customerInterests.first(where: {
               $0.id != updated.id &&
               $0.customerId == cid &&
               $0.effectiveProductKey == updated.productKey
           }) {
            updated.id = duplicate.id
            updated.createdAt = duplicate.createdAt
            if updated.note.isEmpty { updated.note = duplicate.note }
            if updated.lastContactedAt == nil { updated.lastContactedAt = duplicate.lastContactedAt }
            updated.isHighPriority = updated.isHighPriority || duplicate.isHighPriority
        }

        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomerInterest(updated)
        reloadAll()
        if !silent {
            showToast("Đã lưu chào hàng: \(updated.productName)")
        }
    }

    /// Gắn nhanh 1 món hàng cho nhiều khách cùng lúc
    @discardableResult
    func saveInterestsForCustomers(
        customerIds: [String],
        productName: String,
        note: String,
        isHighPriority: Bool
    ) -> Int {
        let canonical = canonicalProductName(for: productName)
        guard !canonical.isEmpty else { return 0 }
        var savedCount = 0
        for cid in customerIds {
            guard let cust = customer(forId: cid) else { continue }
            let item = CustomerInterest(
                customerId: cust.id,
                customerPhone: cust.normalizedPhone.isEmpty ? nil : cust.normalizedPhone,
                customerNameSnapshot: cust.name,
                productName: canonical,
                productKey: CustomerInterest.makeProductKey(from: canonical),
                note: note,
                isHighPriority: isHighPriority
            )
            saveInterest(item, silent: true)
            savedCount += 1
        }
        if savedCount > 0 {
            showToast("Đã lưu \(savedCount) khách cho \(canonical)")
        }
        return savedCount
    }

    /// Tự động ghi nhận "Đã mời hôm nay" khi bấm Gọi / Zalo hoặc vuốt đánh dấu
    func markInterestContacted(_ interest: CustomerInterest, silent: Bool = true) {
        var updated = interest
        updated.lastContactedAt = Date()
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomerInterest(updated)
        reloadAll()
        if !silent {
            showToast("Đã đánh dấu mời hôm nay")
        }
    }

    /// Đặt lại trạng thái chưa mời hôm nay (trong trường hợp bấm nhầm)
    func resetInterestContacted(_ interest: CustomerInterest) {
        var updated = interest
        updated.lastContactedAt = nil
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomerInterest(updated)
        reloadAll()
        showToast("Đã đặt lại chưa mời")
    }

    func toggleInterestHighPriority(_ interest: CustomerInterest) {
        var updated = interest
        updated.isHighPriority.toggle()
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomerInterest(updated)
        reloadAll()
    }

    func deleteInterest(_ interest: CustomerInterest) {
        DatabaseManager.shared.deleteCustomerInterest(id: interest.id)
        reloadAll()
        showToast("Đã xóa khỏi danh sách chào hàng")
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

}
