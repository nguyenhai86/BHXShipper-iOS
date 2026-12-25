import Foundation
import SwiftUI
import UIKit
import CoreLocation

extension AppStore {
    // MARK: - Khách chưa trả tiền (Shipper ứng trước cho shop) & Nhắc iPhone hằng ngày

    /// Toàn bộ đơn khách chưa trả tiền trên MỌI NGÀY (bao gồm cả hôm trước + hôm nay)
    var unpaidCustomerOrders: [Order] {
        orders
            .filter { $0.isCustomerOwing }
            .sorted { $0.deliveryTime < $1.deliveryTime }
    }

    var totalCustomerOwedAmount: Int {
        unpaidCustomerOrders.reduce(0) { $0 + $1.customerOwedAmount }
    }

    var olderUnpaidCustomerOrdersCount: Int {
        let cal = Calendar.current
        return unpaidCustomerOrders.filter { !cal.isDateInToday($0.deliveryTime) }.count
    }

    func toggleOrderCustomerPaid(_ order: Order) {
        var updated = order
        updated.customerPaid.toggle()
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertOrder(updated)
        applyOrderUpdateInMemory(updated)
        if updated.customerPaid {
            showToast("Đã thu tiền khách")
        } else {
            let hhmm = String(format: "%02d:%02d", settings.debtReminderHour, settings.debtReminderMinute)
            showToast(settings.debtReminderEnabled ? "Đánh dấu khách nợ • Nhắc lúc \(hhmm)" : "Đã đánh dấu khách chưa trả")
        }
    }

    // MARK: - Phản ánh lệch km cuối tháng

    var distanceComplaintOrders: [Order] {
        orders
            .filter { $0.needsDistanceComplaint }
            .sorted { $0.deliveryTime > $1.deliveryTime }
    }

    var unresolvedDistanceComplaintCount: Int {
        orders.filter { $0.needsDistanceComplaint && !$0.distanceComplaintResolved }.count
    }

    func toggleOrderDistanceComplaint(_ order: Order) {
        var updated = order
        updated.needsDistanceComplaint.toggle()
        if !updated.needsDistanceComplaint {
            updated.distanceComplaintResolved = false
        }
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertOrder(updated)
        applyOrderUpdateInMemory(updated)
        showToast(updated.needsDistanceComplaint ? "Đã tích phản ánh lệch km cuối tháng" : "Đã bỏ tích phản ánh km")
    }

    func updateOrderDistanceComplaint(
        _ order: Order,
        needsComplaint: Bool,
        systemKm: Double?,
        actualKm: Double?,
        note: String,
        resolved: Bool
    ) {
        var updated = order
        updated.needsDistanceComplaint = needsComplaint
        updated.systemDistanceKm = systemKm
        updated.actualDistanceKm = actualKm
        updated.distanceComplaintNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.distanceComplaintResolved = needsComplaint ? resolved : false
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertOrder(updated)
        applyOrderUpdateInMemory(updated)
        showToast("Đã lưu thông tin phản ánh km")
    }

    func markDistanceComplaintsResolved(orderIds: [String], resolved: Bool) {
        let idSet = Set(orderIds)
        var changed: [Order] = []
        let now = Date()
        for var ord in orders where idSet.contains(ord.id) {
            ord.distanceComplaintResolved = resolved
            ord.updatedAt = now
            ord.syncStatus = .pending
            changed.append(ord)
        }
        if !changed.isEmpty {
            DatabaseManager.shared.performInTransaction {
                for ord in changed {
                    DatabaseManager.shared.upsertOrder(ord)
                }
            }
            applyOrderUpdatesInMemory(changed)
        }
        showToast(resolved ? "Đã đánh dấu \(changed.count) đơn đã phản ánh xong" : "Đã mở lại trạng thái chờ phản ánh")
    }

    func refreshDebtReminderNotification() {
        DebtReminderNotificationService.shared.rescheduleDailyReminder(
            orders: orders,
            customers: customers,
            promises: customerPromises,
            settings: settings
        )
    }


    // MARK: - 5. Order CRUD (FK4 customer_phone, FK5 customer_id, FK6 handover_batch_id, FK7 cashier_id)

    func findDuplicateInvoiceOrder(invoiceCode: String, excludingId: String? = nil) -> Order? {
        let norm = invoiceCode.normalizedOVCode
        guard !norm.isEmpty else { return nil }
        if let fastHit = ordersByOVCode[norm], fastHit.id != excludingId {
            return fastHit
        }
        if excludingId != nil {
            return orders.first { $0.invoiceCode.normalizedOVCode == norm && $0.id != excludingId }
        }
        return nil
    }

    func saveOrder(_ order: Order) {
        var updated = order
        updated.invoiceCode = updated.invoiceCode.normalizedOVCode
        if !updated.invoiceCode.isEmpty,
           let dup = findDuplicateInvoiceOrder(invoiceCode: updated.invoiceCode, excludingId: updated.id) {
            showToast("Trùng mã \(dup.invoiceCode) — không thể lưu")
            return
        }
        updated.customerPhoneHint = updated.customerPhoneHint.normalizedVNPhone
        if !updated.customerPhoneHint.isEmpty {
            updated.customerPhoneLast4 = updated.customerPhoneHint.phoneLast4
        }
        updated.receiverPhone = updated.receiverPhone.normalizedVNPhone
        updated.updatedAt = Date()
        updated.syncStatus = .pending

        // Nếu đơn không còn ở trạng thái Đã nộp (VD đổi về Chờ nộp / Đã CK / Lưu vết / Đã hủy) -> gỡ khỏi đợt nộp cũ
        if updated.status != .handedOver {
            updated.handoverBatchId = nil
            updated.cashierId = nil
            updated.cashierName = ""
            updated.handoverTime = nil
        }

        // FK7: Đảm bảo cashierId hợp lệ nếu có cashierName
        let trimmedCashier = updated.cashierName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCashier.isEmpty {
            if updated.cashierId == nil || cashier(forId: updated.cashierId) == nil {
                let c = findOrCreateCashier(named: trimmedCashier)
                updated.cashierId = c.id
                updated.cashierName = c.name
            }
            // Nếu đơn đang gắn đợt nộp cũ của thu ngân KHÁC -> gỡ handoverBatchId cũ để đợt cũ đối soát lại chính xác!
            if let oldBatchId = updated.handoverBatchId,
               let oldBatch = batch(forId: oldBatchId),
               oldBatch.cashierId != updated.cashierId {
                updated.handoverBatchId = nil
            }
        } else {
            updated.cashierId = nil
        }

        // FK4 + FK5: Mỗi đơn chỉ thuộc về DUY NHẤT 1 khách hàng qua SĐT (`customerPhone -> customers.phone`)
        // Khi điền hoặc sửa SĐT trong đơn -> tự động liên kết/cập nhật/tạo khách hàng!
        if updated.customerPhoneHint.count >= 9 {
            if let linked = upsertCustomerFromOrderInfo(
                name: updated.customerNameHint,
                phone: updated.customerPhoneHint,
                address: updated.deliveryAddress
            ) {
                updated.customerId = linked.customer.id
                updated.customerPhone = linked.customer.normalizedPhone.isEmpty ? nil : linked.customer.normalizedPhone
                if !linked.customer.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    updated.customerNameHint = linked.customer.name
                }
                if updated.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !linked.customer.address.isEmpty {
                    updated.deliveryAddress = linked.customer.address
                }
            }
        } else {
            if let existingById = customer(forId: updated.customerId) {
                let p = existingById.normalizedPhone
                updated.customerPhone = p.isEmpty ? nil : p
                if updated.customerPhoneHint.isEmpty && !p.isEmpty {
                    updated.customerPhoneHint = p
                    updated.customerPhoneLast4 = p.phoneLast4
                }
            } else if let matched = findMatchingCustomer(
                phone: updated.customerPhoneHint,
                last4: updated.customerPhoneLast4,
                nameHint: updated.customerNameHint
            ) {
                updated.customerId = matched.id
                let p = matched.normalizedPhone
                updated.customerPhone = p.isEmpty ? nil : p
                if !p.isEmpty {
                    updated.customerPhoneHint = p
                    updated.customerPhoneLast4 = p.phoneLast4
                }
            } else {
                updated.customerPhone = nil
            }
        }

        DatabaseManager.shared.upsertOrder(updated)
        reconcileHandoverBatches()
        reloadAll()
    }

    func deleteOrder(_ order: Order) {
        ImageStorageService.shared.deleteImage(relativePath: order.localImagePath)
        DatabaseManager.shared.deleteOrder(id: order.id)
        reconcileHandoverBatches()
        reloadAll()
    }

    func cancelOrder(_ order: Order, reason: String = "") {
        var updated = order
        updated.status = .cancelled
        updated.handoverBatchId = nil
        updated.cashierId = nil
        updated.cashierName = ""
        updated.handoverTime = nil
        updated.customerPaid = true
        if !reason.isEmpty {
            updated.note = updated.note.isEmpty ? "Hủy: \(reason)" : "\(updated.note)\nHủy: \(reason)"
        }
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertOrder(updated)
        reconcileHandoverBatches()
        reloadAll()
    }

    /// Khôi phục đơn lỡ bấm Hủy về trạng thái chuẩn theo loại đơn & số tiền
    func restoreCancelledOrder(_ order: Order) {
        guard order.status == .cancelled else { return }
        var updated = order
        let restoredStatus = Order.defaultStatus(
            orderType: updated.orderType,
            paymentMethod: updated.paymentMethod,
            collectAmount: updated.collectAmount
        )
        updated.status = restoredStatus
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertOrder(updated)
        applyOrderUpdateInMemory(updated)
        showToast("Đã khôi phục đơn → \(restoredStatus.displayName)")
    }

}
