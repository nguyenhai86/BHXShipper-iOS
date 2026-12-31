import Foundation
import SwiftUI
import UIKit
import CoreLocation

extension AppStore {
    // MARK: - 1. Cashiers CRUD (FK1 handover_batches.cashier_id & FK7 orders.cashier_id)

    var defaultSafeDepositCashier: Cashier {
        if let found = cashiers.first(where: { $0.isSafeDeposit || $0.id == Cashier.safeDepositId }) {
            return found
        }
        let fallback = Cashier.defaultSafeDeposit()
        DatabaseManager.shared.upsertCashier(fallback)
        reloadAll()
        return fallback
    }

    /// Danh sách thu ngân đang làm việc + mục mặc định "Đưa két" (dùng cho bảng chọn Nộp tiền)
    var activeCashiers: [Cashier] {
        cashiers.filter { $0.isSafeDeposit || $0.isActive }
    }

    /// Danh sách thu ngân đã nghỉ việc (ẩn khỏi bảng Nộp tiền nhưng vẫn giữ nguyên 100% lịch sử cũ)
    var archivedCashiers: [Cashier] {
        cashiers.filter { !$0.isSafeDeposit && !$0.isActive }
    }

    func cashier(forId id: String?) -> Cashier? {
        guard let id = id, !id.isEmpty else { return nil }
        return cashiersById[id]
    }

    @discardableResult
    func findOrCreateCashier(named rawName: String, isSafeDeposit: Bool = false) -> Cashier {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return defaultSafeDepositCashier }

        if var existing = cashiers.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            if !existing.isSafeDeposit && !existing.isActive {
                existing.isActive = true
                existing.updatedAt = Date()
                existing.syncStatus = .pending
                DatabaseManager.shared.upsertCashier(existing)
                reloadAll()
                showToast("Đã khôi phục thu ngân \(existing.name) về Đang làm việc")
                return cashiersById[existing.id] ?? existing
            }
            return existing
        }
        let isSafe = isSafeDeposit || trimmed.vietnameseNormalized == "dua ket"
        let newCashier = Cashier(
            id: isSafe ? Cashier.safeDepositId : UUID().uuidString,
            name: trimmed,
            isSafeDeposit: isSafe,
            isActive: true,
            syncStatus: .pending,
            createdAt: Date(),
            updatedAt: Date()
        )
        DatabaseManager.shared.upsertCashier(newCashier)
        reloadAll()
        return cashiersById[newCashier.id] ?? newCashier
    }

    func saveCashier(_ cashier: Cashier) {
        var updated = cashier
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.name.isEmpty else { return }
        if updated.isSafeDeposit || updated.id == Cashier.safeDepositId {
            updated.isActive = true
        }
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCashier(updated)
        reloadAll()
    }

    /// Chuyển thu ngân sang "Đã nghỉ" (ẩn khỏi bảng nộp tiền, giữ nguyên 100% lịch sử nộp cũ) hoặc "Khôi phục làm lại"
    func setCashierActive(_ cashier: Cashier, isActive: Bool) {
        if cashier.isSafeDeposit || cashier.id == Cashier.safeDepositId {
            showToast("Không thể ẩn mục mặc định Đưa két")
            return
        }
        var updated = cashier
        updated.isActive = isActive
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCashier(updated)
        reloadAll()
        if isActive {
            showToast("Đã khôi phục \(cashier.name) vào danh sách Đang làm việc")
        } else {
            showToast("Đã chuyển \(cashier.name) sang Đã nghỉ (vẫn giữ nguyên lịch sử cũ)")
        }
    }

    @discardableResult
    func deleteCashier(_ cashier: Cashier) -> Bool {
        if cashier.isSafeDeposit || cashier.id == Cashier.safeDepositId {
            showToast("Không thể xóa mục mặc định Đưa két")
            return false
        }
        let ok = DatabaseManager.shared.deleteCashier(id: cashier.id)
        if ok {
            reloadAll()
            showToast("Đã xóa \(cashier.name)")
        } else {
            showToast("Đã có đợt nộp tiền gắn với \(cashier.name) — hãy bấm 'Nghỉ việc' để ẩn mà vẫn giữ lịch sử!")
        }
        return ok
    }


    // MARK: - 3. Handover Batches (FK1 cashier_id, FK6 orders.handover_batch_id, FK7 orders.cashier_id)

    func batch(forId id: String?) -> HandoverBatch? {
        guard let id = id, !id.isEmpty else { return nil }
        return batchesById[id]
    }

    func orders(inBatch batchId: String) -> [Order] {
        orders.filter { $0.handoverBatchId == batchId }
    }

    func batches(on date: Date) -> [HandoverBatch] {
        let cal = Calendar.current
        return handoverBatches.filter { cal.isDate($0.handoverTime, inSameDayAs: date) }
    }

    /// Giao tiền cho thu ngân / Đưa két (1 hoặc nhiều đơn) -> Tạo bản ghi `HandoverBatch` + gắn đủ FK1, FK6, FK7!
    @discardableResult
    func handoverOrders(
        orderIds: [String],
        cashier: Cashier,
        collageImage: UIImage? = nil,
        note: String = "",
        customTimestamp: Date = Date()
    ) -> HandoverBatch? {
        let targetOrders = orders.filter { orderIds.contains($0.id) }
        guard !targetOrders.isEmpty else { return nil }

        // Đảm bảo thu ngân tồn tại trong bảng `cashiers` trước khi gắn FK
        let persistedCashier = cashiers.first(where: { $0.id == cashier.id })
            ?? findOrCreateCashier(named: cashier.name, isSafeDeposit: cashier.isSafeDeposit)

        let now = customTimestamp
        let totalAmount = targetOrders.reduce(0) { $0 + $1.collectAmount }
        let batchId = UUID().uuidString

        var collagePath: String? = nil
        if let img = collageImage {
            collagePath = ImageStorageService.shared.saveImage(
                img,
                folder: .collages,
                fileName: "collage_\(batchId.prefix(8))",
                maxDimension: 1600,
                quality: 0.72
            )
        }

        let batch = HandoverBatch(
            id: batchId,
            cashierId: persistedCashier.id,
            cashierName: persistedCashier.name,
            totalAmount: totalAmount,
            orderCount: targetOrders.count,
            collageLocalPath: collagePath,
            collageCloudUrl: nil,
            handoverTime: now,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            syncStatus: .pending,
            createdAt: now,
            updatedAt: now
        )
        DatabaseManager.shared.upsertHandoverBatch(batch)

        for var order in targetOrders {
            order.cashierId = persistedCashier.id
            order.cashierName = persistedCashier.name
            order.handoverBatchId = batch.id
            order.handoverTime = now
            order.status = .handedOver
            order.updatedAt = now
            order.syncStatus = .pending
            DatabaseManager.shared.upsertOrder(order)
        }

        // Đối soát lại các đợt cũ phòng trường hợp có đơn được chuyển từ đợt khác sang -> không bao giờ cộng đúp!
        reconcileHandoverBatches()
        reloadAll()
        showToast("Đã nộp \(persistedCashier.name) • \(totalAmount.vndFormatted) (\(now.shortTimeVN))")
        return batch
    }

    /// Tự động đối soát lại tổng tiền & số đơn của toàn bộ `HandoverBatch` theo đơn thực tế:
    /// - Chặn tuyệt đối lỗi cộng đúp khi sửa tiền, đổi thu ngân, hủy đơn hoặc xóa đơn đã nộp!
    /// - Tự xóa các đợt nộp rỗng (0 đơn) và dọn ảnh ghép thừa.
    @discardableResult
    func reconcileHandoverBatches() -> Int {
        let liveBatches = DatabaseManager.shared.fetchAllHandoverBatches()
        let liveOrders = DatabaseManager.shared.fetchAllOrders()
        let now = Date()
        var fixedCount = 0

        for var batch in liveBatches {
            let linked = liveOrders.filter { $0.handoverBatchId == batch.id && $0.status == .handedOver }
            if linked.isEmpty {
                if let collage = batch.collageLocalPath {
                    ImageStorageService.shared.deleteImage(relativePath: collage)
                }
                DatabaseManager.shared.deleteHandoverBatch(id: batch.id)
                fixedCount += 1
            } else {
                let realTotal = linked.reduce(0) { $0 + $1.collectAmount }
                let realCount = linked.count
                if batch.totalAmount != realTotal || batch.orderCount != realCount {
                    batch.totalAmount = realTotal
                    batch.orderCount = realCount
                    batch.updatedAt = now
                    batch.syncStatus = .pending
                    DatabaseManager.shared.upsertHandoverBatch(batch)
                    fixedCount += 1
                }
            }
        }
        return fixedCount
    }

    /// Tính bảng Đối soát túi tiền thực tế (Tiền mặt trong túi + Tiền TK cá nhân + Khách nợ chờ nộp == Tổng phải nộp shop)
    var shiftCashReconciliation: ShiftCashReconciliation {
        let pending = orders.filter { $0.needsCashHandover }
        let totalPending = pending.reduce(0) { $0 + $1.collectAmount }

        let paidCashPending = pending.filter { $0.customerPaid && $0.paymentMethod != .bankTransferShipper }
        let paidBankPending = pending.filter { $0.customerPaid && $0.paymentMethod == .bankTransferShipper }
        let unpaidPending = pending.filter { !$0.customerPaid }
        let advancedHandedOver = unpaidCustomerOrders.filter { $0.status == .handedOver }

        return ShiftCashReconciliation(
            totalPendingToShop: totalPending,
            pendingOrderCount: pending.count,
            cashInPocketExpected: paidCashPending.reduce(0) { $0 + $1.collectAmount },
            cashInPocketOrderCount: paidCashPending.count,
            personalBankExpected: paidBankPending.reduce(0) { $0 + $1.collectAmount },
            personalBankOrderCount: paidBankPending.count,
            unpaidInsidePending: unpaidPending.reduce(0) { $0 + $1.collectAmount },
            unpaidInsidePendingCount: unpaidPending.count,
            advancedForHandedOverDebts: advancedHandedOver.reduce(0) { $0 + $1.customerOwedAmount },
            advancedDebtsCount: advancedHandedOver.count
        )
    }

    /// Checklist Chốt ca cuối ngày: rà đơn tồn ngày trước, đơn hôm nay chưa gắn khách & hẹn/nợ hàng
    var shiftClosingChecklist: ShiftClosingChecklist {
        let cal = Calendar.current
        let today = Date()
        let priorPending = orders.filter { $0.needsCashHandover && !cal.isDateInToday($0.deliveryTime) }
        let todayUnlinked = orders.filter {
            cal.isDate($0.deliveryTime, inSameDayAs: today) &&
            $0.status != .cancelled &&
            $0.customerId == nil &&
            ($0.customerPhone ?? "").isEmpty
        }
        return ShiftClosingChecklist(
            priorDaysPendingOrders: priorPending,
            todayUnlinkedOrders: todayUnlinked,
            openPromisesCount: openPromises.count,
            openOwedItemsCount: openOwedItemPromises.count,
            unpaidDebtCount: unpaidCustomerOrders.count,
            totalOwedAmount: totalCustomerOwedAmount
        )
    }

    /// Khôi phục dữ liệu từ file JSON đã sao lưu (hỗ trợ mở trực tiếp qua fileImporter của iOS)
    func importBackupJSON(from url: URL) -> Result<DatabaseManager.ImportBackupSummary, Error> {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            let summary = try DatabaseManager.shared.importBackupJSON(data: data)
            reconcileHandoverBatches()
            reloadAll()
            if summary.totalImported > 0 {
                showToast("Đã nhập \(summary.ordersImported) đơn, \(summary.customersImported) khách, \(summary.batchesImported) đợt nộp")
            } else {
                showToast("Dữ liệu trên máy đã mới nhất (không có mục mới hơn)")
            }
            return .success(summary)
        } catch {
            showToast("Không đọc được file JSON")
            return .failure(error)
        }
    }

    /// Overload tiện lợi theo tên thu ngân (tự tìm hoặc tạo mới trong bảng `cashiers`)
    @discardableResult
    func handoverOrders(
        orderIds: [String],
        cashierName: String,
        collageImage: UIImage? = nil,
        note: String = "",
        customTimestamp: Date = Date()
    ) -> HandoverBatch? {
        let cashier = findOrCreateCashier(named: cashierName)
        return handoverOrders(
            orderIds: orderIds,
            cashier: cashier,
            collageImage: collageImage,
            note: note,
            customTimestamp: customTimestamp
        )
    }

}
