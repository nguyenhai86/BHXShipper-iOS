import Foundation
import SwiftUI
import UIKit
import CoreLocation

/// Dữ liệu nháp cho từng đơn được AI/OCR bóc tách (hỗ trợ nhiều đơn trong 1 ảnh, kèm gợi ý tự ghép)
struct DraftScannedOrder: Identifiable {
    let id = UUID()
    var isSelected: Bool = true
    var sourceType: GeminiImageSourceType

    var invoiceCode: String = ""
    var deliveryCode: String = ""
    var deliverySlot: String = ""
    var summary: String = ""
    var deliveryTime: Date = Date()

    var orderType: OrderType = .delivery
    var paymentMethod: PaymentMethod = .cash
    var status: OrderStatus = .pendingHandover
    var totalAmount: Int = 0
    var collectAmount: Int = 0
    var transferAmount: Int = 0
    var pointsUsed: Int = 0

    var customerNameHint: String = ""
    var customerPhoneHint: String = ""
    var customerPhoneLast4: String = ""
    var receiverName: String = ""
    var receiverPhone: String = ""
    var deliveryAddress: String = ""
    var note: String = ""
    var staffCode: String = ""
    /// Khách hàng đã trả tiền cho shipper chưa (mặc định true = đã trả)
    var customerPaid: Bool = true

    /// Ảnh đã cắt + xoay thẳng đứng (cho hóa đơn giấy)
    var croppedImage: UIImage? = nil
    /// Ảnh gốc của chính tấm chụp chứa đơn này
    var sourceOriginalImage: UIImage? = nil
    var useCroppedImage: Bool = true

    /// Tự động ghép với đơn có sẵn (giữa hóa đơn giấy <-> ảnh chụp màn hình app BHX)
    var matchedExistingOrderId: String? = nil
    var matchReason: String? = nil
    var mergeWithExisting: Bool = false

    /// Cảnh báo trùng hóa đơn giấy (khóa không cho lưu trùng mã OV)
    var duplicateWarning: String? = nil
    var isDuplicateBlocked: Bool = false

    /// Thông báo trường hợp ngoại lệ (5 loại ngoại lệ chuẩn V4.0)
    var exceptionWarning: String? = nil

    /// Khách hàng khớp trong danh bạ
    var matchedCustomerId: String? = nil

    /// ID bộ đệm thông tin App BHX gửi trước đó
    var matchedPendingAppInfoId: String? = nil

    /// Nguồn bóc tách ("AI" hoặc "Offline") + lý do nếu bị rơi về Offline + text Vision thô để quét lại AI 1 chạm
    var ocrEngineLabel: String = ""
    var aiFallbackReason: String? = nil
    var visionRawText: String = ""
}

enum CustomerLinkOutcome {
    case created
    case updated
    case linkedUnchanged
}

/// Bộ đệm tạm 48h cho thông tin giao hàng từ Ảnh App BHX khi gửi TRƯỚC hóa đơn giấy (KHÔNG tạo đơn!)
struct PendingAppDeliveryInfo: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var invoiceCode: String = ""
    var deliveryCode: String = ""
    var deliverySlot: String = ""
    var customerName: String = ""
    var customerPhone: String = ""
    var customerPhoneLast4: String = ""
    var receiverName: String = ""
    var receiverPhone: String = ""
    var deliveryAddress: String = ""
    var note: String = ""
    var createdAt: Date = Date()
}

struct CashierBreakdownItem: Identifiable {
    var id: String { cashierId ?? cashierName }
    let cashierId: String?
    let cashierName: String
    let orderCount: Int
    let totalAmount: Int
}

/// Đối soát túi tiền thực tế so với số tiền phải nộp shop (khớp tuyệt đối từng đồng!)
struct ShiftCashReconciliation {
    /// Tổng tiền phải nộp shop (mọi đơn đang Chờ nộp)
    let totalPendingToShop: Int
    let pendingOrderCount: Int
    /// Tiền mặt đang cầm trong túi (đơn chờ nộp Tiền mặt & khách ĐÃ trả)
    let cashInPocketExpected: Int
    let cashInPocketOrderCount: Int
    /// Tiền đang nằm trong TK cá nhân shipper (đơn chờ nộp CK cá nhân & khách ĐÃ trả)
    let personalBankExpected: Int
    let personalBankOrderCount: Int
    /// Khách chưa trả thuộc nhóm đang Chờ nộp (nằm trong Tổng phải nộp shop)
    let unpaidInsidePending: Int
    let unpaidInsidePendingCount: Int
    /// Tiền shipper đã tự ứng nộp trước cho shop, giờ đang chờ khách trả lại
    let advancedForHandedOverDebts: Int
    let advancedDebtsCount: Int

    var totalCustomerDebtAll: Int { unpaidInsidePending + advancedForHandedOverDebts }
    var isBalanced: Bool {
        (cashInPocketExpected + personalBankExpected + unpaidInsidePending) == totalPendingToShop
    }
}

enum AnalyticsPeriod: String, CaseIterable, Identifiable {
    case thisWeek = "Tuần này"
    case thisMonth = "Tháng này"
    case lastMonth = "Tháng trước"
    var id: String { rawValue }
}

struct PeriodAnalyticsSummary {
    let period: AnalyticsPeriod
    let dateRangeText: String
    let totalOrders: Int
    let deliveryCount: Int
    let storePickupCount: Int
    let bankTransferStoreCount: Int
    let cancelledCount: Int
    let activeDaysCount: Int
    let totalOrderValue: Int
    let totalHandedOverAmount: Int
    let totalPendingAmount: Int
    let totalOwedAmount: Int
    let cashierBreakdowns: [CashierBreakdownItem]
    let dailyPoints: [DailyChartPoint]
    let shiftBuckets: [ShiftHourBucket]
}

/// Checklist Chốt ca cuối ngày (chỉ hiện các mục còn tồn đọng)
struct ShiftClosingChecklist {
    let priorDaysPendingOrders: [Order]
    let todayUnlinkedOrders: [Order]
    let openPromisesCount: Int
    let openOwedItemsCount: Int
    let unpaidDebtCount: Int
    let totalOwedAmount: Int

    var priorDaysPendingAmount: Int {
        priorDaysPendingOrders.reduce(0) { $0 + $1.collectAmount }
    }

    var isAllClear: Bool {
        priorDaysPendingOrders.isEmpty && todayUnlinkedOrders.isEmpty && openPromisesCount == 0 && unpaidDebtCount == 0
    }
}

@MainActor
final class AppStore: ObservableObject {
    // 7 bảng chuẩn hóa V5
    @Published var cashiers: [Cashier] = []
    @Published var customers: [Customer] = []
    @Published var customerPhotos: [CustomerPhoto] = []
    @Published var handoverBatches: [HandoverBatch] = []
    @Published var orders: [Order] = []
    @Published var customerPromises: [CustomerPromise] = []
    @Published var customerInterests: [CustomerInterest] = []

    @Published var pendingDeletionCount: Int = 0
    @Published var settings: AppSettings = AppSettings.load()

    @Published var isSyncing: Bool = false
    @Published var lastSyncMessage: String? = nil
    @Published var toastMessage: String? = nil

    /// V6.0: Trạng thái chuyến đi giao trong ngày & máy đếm tờ tiền nộp két (lưu cục bộ)
    @Published var deliveryRun: DeliveryRunState = DeliveryRunState.loadForToday()
    @Published var cashCounter: CashDenominationCounter = CashDenominationCounter.load()

    /// Bộ đệm 48h lưu thông tin từ ảnh App BHX khi người dùng gửi ảnh App TRƯỚC hóa đơn giấy (không tạo đơn)
    @Published var pendingAppInfos: [PendingAppDeliveryInfo] = []
    private let pendingAppInfoStorageKey = "bhx_pending_app_delivery_infos_v1"

    init() {
        loadPendingAppInfos()
        migrateLegacySettingsCashiersIfNeeded()
        reloadAll()
    }

    /// Di chuyển danh sách tên thu ngân cũ trong AppSettings (V3) sang bảng `cashiers` (V4) 1 lần duy nhất
    private func migrateLegacySettingsCashiersIfNeeded() {
        let existing = DatabaseManager.shared.fetchAllCashiers()
        for rawName in settings.savedCashierNames {
            let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if !existing.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                let isSafe = trimmed.vietnameseNormalized.contains("ket")
                let c = Cashier(
                    id: isSafe ? Cashier.safeDepositId : UUID().uuidString,
                    name: trimmed,
                    isSafeDeposit: isSafe,
                    syncStatus: .pending,
                    createdAt: Date(),
                    updatedAt: Date()
                )
                DatabaseManager.shared.upsertCashier(c)
            }
        }
    }

    func reloadAll() {
        cashiers = DatabaseManager.shared.fetchAllCashiers()
        customers = DatabaseManager.shared.fetchAllCustomers()
        customerPhotos = DatabaseManager.shared.fetchAllCustomerPhotos()
        handoverBatches = DatabaseManager.shared.fetchAllHandoverBatches()
        orders = DatabaseManager.shared.fetchAllOrders()
        customerPromises = DatabaseManager.shared.fetchAllCustomerPromises()
        customerInterests = DatabaseManager.shared.fetchAllCustomerInterests()
        pendingDeletionCount = DatabaseManager.shared.fetchPendingDeletions().count
        refreshDebtReminderNotification()
    }

    func updateSettings(_ newSettings: AppSettings) {
        let syncConfigChanged =
            settings.cloudSyncEnabled != newSettings.cloudSyncEnabled ||
            settings.nightSyncEnabled != newSettings.nightSyncEnabled ||
            settings.nightSyncHour != newSettings.nightSyncHour ||
            settings.nightSyncMinute != newSettings.nightSyncMinute ||
            settings.supabaseUrl != newSettings.supabaseUrl
        let reminderChanged =
            settings.debtReminderEnabled != newSettings.debtReminderEnabled ||
            settings.debtReminderHour != newSettings.debtReminderHour ||
            settings.debtReminderMinute != newSettings.debtReminderMinute
        settings = newSettings
        settings.save()
        CellularHTTPClient.shared.forceCellularOnly = settings.forceCellularOnly
        if syncConfigChanged {
            BackgroundSyncManager.shared.scheduleNightSync(settings: settings)
        }
        if reminderChanged {
            refreshDebtReminderNotification()
        }
    }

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
        reloadAll()
        if updated.customerPaid {
            showToast("Đã thu tiền khách")
        } else {
            let hhmm = String(format: "%02d:%02d", settings.debtReminderHour, settings.debtReminderMinute)
            showToast(settings.debtReminderEnabled ? "Đánh dấu khách nợ • Nhắc lúc \(hhmm)" : "Đã đánh dấu khách chưa trả")
        }
    }

    func refreshDebtReminderNotification() {
        DebtReminderNotificationService.shared.rescheduleDailyReminder(
            orders: orders,
            customers: customers,
            promises: customerPromises,
            settings: settings
        )
    }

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

    func cashier(forId id: String?) -> Cashier? {
        guard let id = id, !id.isEmpty else { return nil }
        return cashiers.first { $0.id == id }
    }

    @discardableResult
    func findOrCreateCashier(named rawName: String, isSafeDeposit: Bool = false) -> Cashier {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return defaultSafeDepositCashier }

        if let existing = cashiers.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let isSafe = isSafeDeposit || trimmed.vietnameseNormalized == "dua ket"
        let newCashier = Cashier(
            id: isSafe ? Cashier.safeDepositId : UUID().uuidString,
            name: trimmed,
            isSafeDeposit: isSafe,
            syncStatus: .pending,
            createdAt: Date(),
            updatedAt: Date()
        )
        DatabaseManager.shared.upsertCashier(newCashier)
        reloadAll()
        return cashiers.first(where: { $0.id == newCashier.id }) ?? newCashier
    }

    func saveCashier(_ cashier: Cashier) {
        var updated = cashier
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.name.isEmpty else { return }
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCashier(updated)
        reloadAll()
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
            showToast("Không thể xóa — đã có đợt nộp tiền gắn với \(cashier.name)")
        }
        return ok
    }

    // MARK: - 2. Customer Photos CRUD (FK2 customer_id & FK3 customer_phone)

    func photos(for customer: Customer) -> [CustomerPhoto] {
        let cleanPhone = customer.normalizedPhone
        return customerPhotos
            .filter { photo in
                photo.customerId == customer.id ||
                (!cleanPhone.isEmpty && photo.customerPhone?.normalizedVNPhone == cleanPhone)
            }
            .sorted {
                if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                return $0.createdAt < $1.createdAt
            }
    }

    @discardableResult
    func addCustomerPhoto(image: UIImage, for customer: Customer) -> CustomerPhoto? {
        guard let relPath = ImageStorageService.shared.saveImage(
            image,
            folder: .housePhotos,
            fileName: "house_\(customer.id.prefix(8))_\(UUID().uuidString.prefix(6))",
            maxDimension: 1200,
            quality: 0.68
        ) else {
            return nil
        }

        let currentPhotos = photos(for: customer)
        let nextOrder = (currentPhotos.map { $0.sortOrder }.max() ?? -1) + 1
        let cleanPhone = customer.normalizedPhone
        let photo = CustomerPhoto(
            id: UUID().uuidString,
            customerId: customer.id,
            customerPhone: cleanPhone.isEmpty ? nil : cleanPhone,
            localPath: relPath,
            cloudUrl: nil,
            sortOrder: nextOrder,
            syncStatus: .pending,
            createdAt: Date(),
            updatedAt: Date()
        )
        DatabaseManager.shared.upsertCustomerPhoto(photo)
        reloadAll()
        return photo
    }

    /// Lưu liên tiếp 1–10 ảnh nhà khách trong 1 đợt chụp (nén gọn 1200px, đồng bộ thứ tự & chỉ reload 1 lần)
    @discardableResult
    func addCustomerPhotos(_ images: [UIImage], for customer: Customer) -> Int {
        guard !images.isEmpty else { return 0 }
        let cleanPhone = customer.normalizedPhone
        var nextOrder = (photos(for: customer).map { $0.sortOrder }.max() ?? -1) + 1
        var saved = 0

        for image in images {
            guard let relPath = ImageStorageService.shared.saveImage(
                image,
                folder: .housePhotos,
                fileName: "house_\(customer.id.prefix(8))_\(UUID().uuidString.prefix(6))",
                maxDimension: 1200,
                quality: 0.68
            ) else { continue }

            let photo = CustomerPhoto(
                id: UUID().uuidString,
                customerId: customer.id,
                customerPhone: cleanPhone.isEmpty ? nil : cleanPhone,
                localPath: relPath,
                cloudUrl: nil,
                sortOrder: nextOrder,
                syncStatus: .pending,
                createdAt: Date(),
                updatedAt: Date()
            )
            DatabaseManager.shared.upsertCustomerPhoto(photo)
            nextOrder += 1
            saved += 1
        }

        if saved > 0 {
            reloadAll()
            let label = customer.name.isEmpty ? "khách" : customer.name
            showToast("Đã lưu \(saved) ảnh nhà \(label)")
        }
        return saved
    }

    /// Cập nhật nhanh tọa độ GPS 1 chạm (giữ nguyên địa chỉ chữ, cập nhật link Google Maps & đánh dấu chờ đồng bộ Cloud)
    func updateCustomerGPS(_ customer: Customer, latitude: Double, longitude: Double) {
        var updated = customer
        updated.latitude = latitude
        updated.longitude = longitude
        updated.mapUrl = String(format: "https://www.google.com/maps?q=%.6f,%.6f", latitude, longitude)
        saveCustomer(updated)
        let label = updated.name.isEmpty ? "khách" : updated.name
        showToast("Đã lưu GPS nhà \(label)")
    }

    /// Tìm hoặc tự tạo hồ sơ khách hàng từ đơn hàng khi cần lưu GPS / chụp ảnh nhà 1 chạm
    func resolveOrCreateCustomer(for order: Order) -> Customer? {
        if let existing = customer(forOrder: order) {
            return existing
        }
        let cleanPhone = order.customerPhoneHint.normalizedVNPhone
        guard cleanPhone.count >= 9 else { return nil }
        if let linked = upsertCustomerFromOrderInfo(
            name: order.customerNameHint,
            phone: cleanPhone,
            address: order.deliveryAddress
        ) {
            var updatedOrder = order
            updatedOrder.customerId = linked.customer.id
            updatedOrder.customerPhone = linked.customer.normalizedPhone.isEmpty ? nil : linked.customer.normalizedPhone
            saveOrder(updatedOrder)
            return customer(forId: linked.customer.id) ?? linked.customer
        }
        return nil
    }

    /// Khách hàng còn thiếu tọa độ GPS hoặc chưa có ảnh nhà
    func isCustomerMissingLocationOrPhoto(_ customer: Customer) -> Bool {
        !customer.hasCoordinates || photos(for: customer).isEmpty
    }

    /// Các đơn khách đang nợ tiền (dùng cho cảnh báo tức thì khi chụp đơn mới)
    func unpaidOrders(for customer: Customer) -> [Order] {
        let custOrders = orders(for: customer)
        return custOrders.filter { $0.isCustomerOwing }
    }

    /// Các mục Hẹn hàng / Nợ hàng đang mở của 1 khách hàng
    func openPromises(for customer: Customer) -> [CustomerPromise] {
        promises(for: customer).filter { $0.isOpen }
    }

    func deleteCustomerPhoto(_ photo: CustomerPhoto) {
        if let path = photo.localPath {
            ImageStorageService.shared.deleteImage(relativePath: path)
        }
        DatabaseManager.shared.deleteCustomerPhoto(id: photo.id)
        reloadAll()
    }

    // MARK: - 3. Handover Batches (FK1 cashier_id, FK6 orders.handover_batch_id, FK7 orders.cashier_id)

    func batch(forId id: String?) -> HandoverBatch? {
        guard let id = id, !id.isEmpty else { return nil }
        return handoverBatches.first { $0.id == id }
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

    // MARK: - 48h Pending App Delivery Info Cache & Duplicate Pre-Check

    /// Kiểm tra nhanh mã OV đã tồn tại kèm ảnh bill hay chưa (chặn gửi Gemini ngay ở Giai đoạn 1 để 0 tốn lượt API!)
    func hasExistingOrderWithReceiptImage(invoiceCode: String) -> Bool {
        let norm = invoiceCode.normalizedOVCode
        guard norm.isValidBHXInvoiceCode else { return false }
        return orders.contains { order in
            order.invoiceCode.normalizedOVCode == norm &&
            (order.localImagePath != nil || !(order.cloudImageUrl ?? "").isEmpty)
        }
    }

    /// Đánh dấu / Bỏ đánh dấu "Không có Zalo" bằng cột chuẩn `hasNoZalo`
    func toggleCustomerNoZalo(_ customer: Customer) {
        var updated = customer
        updated.hasNoZalo.toggle()
        saveCustomer(updated)
        showToast(updated.hasNoZalo ? "Đã đánh dấu Không Zalo" : "Đã bật lại Zalo")
    }

    private func loadPendingAppInfos() {
        guard let data = UserDefaults.standard.data(forKey: pendingAppInfoStorageKey),
              let decoded = try? JSONDecoder().decode([PendingAppDeliveryInfo].self, from: data) else {
            pendingAppInfos = []
            return
        }
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        pendingAppInfos = decoded.filter { $0.createdAt >= cutoff }
    }

    private func persistPendingAppInfos() {
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        pendingAppInfos = pendingAppInfos.filter { $0.createdAt >= cutoff }
        if let data = try? JSONEncoder().encode(pendingAppInfos) {
            UserDefaults.standard.set(data, forKey: pendingAppInfoStorageKey)
        }
    }

    private func storePendingAppInfo(from draft: DraftScannedOrder) -> Bool {
        let hasUsefulInfo =
            !draft.invoiceCode.isEmpty ||
            !draft.deliveryCode.isEmpty ||
            !draft.deliverySlot.isEmpty ||
            !draft.receiverName.isEmpty ||
            !draft.receiverPhone.isEmpty ||
            !draft.deliveryAddress.isEmpty ||
            !draft.note.isEmpty ||
            !draft.customerPhoneLast4.isEmpty
        guard hasUsefulInfo else { return false }

        let normInv = draft.invoiceCode.normalizedOVCode
        let last4 = draft.customerPhoneLast4.count == 4 ? draft.customerPhoneLast4 : draft.customerPhoneHint.phoneLast4

        pendingAppInfos.removeAll { existing in
            if !normInv.isEmpty && existing.invoiceCode == normInv { return true }
            if !draft.deliveryCode.isEmpty && existing.deliveryCode == draft.deliveryCode { return true }
            return false
        }

        let item = PendingAppDeliveryInfo(
            invoiceCode: normInv,
            deliveryCode: draft.deliveryCode,
            deliverySlot: draft.deliverySlot,
            customerName: draft.customerNameHint,
            customerPhone: draft.customerPhoneHint.normalizedVNPhone,
            customerPhoneLast4: last4,
            receiverName: draft.receiverName,
            receiverPhone: draft.receiverPhone.normalizedVNPhone,
            deliveryAddress: draft.deliveryAddress,
            note: draft.note,
            createdAt: Date()
        )
        pendingAppInfos.insert(item, at: 0)
        if pendingAppInfos.count > 60 {
            pendingAppInfos = Array(pendingAppInfos.prefix(60))
        }
        persistPendingAppInfos()
        return true
    }

    private func findMatchingPendingAppInfo(
        invoiceCode: String,
        deliveryCode: String = "",
        phoneLast4: String,
        nameHint: String
    ) -> PendingAppDeliveryInfo? {
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        let active = pendingAppInfos.filter { $0.createdAt >= cutoff }
        guard !active.isEmpty else { return nil }

        let normInv = invoiceCode.normalizedOVCode
        if !normInv.isEmpty, let exact = active.first(where: { $0.invoiceCode == normInv }) {
            return exact
        }

        let cleanDelCode = deliveryCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanDelCode.isEmpty, let exactDel = active.first(where: { $0.deliveryCode == cleanDelCode }) {
            return exactDel
        }

        if phoneLast4.count == 4 {
            let matches = active.filter { info in
                guard info.customerPhoneLast4 == phoneLast4 else { return false }
                if !normInv.isEmpty && !info.invoiceCode.isEmpty && info.invoiceCode != normInv {
                    return false
                }
                return true
            }
            if matches.isEmpty { return nil }

            let nameMatched = matches.filter { customerNamesMatch($0.customerName, nameHint) }
            if nameMatched.count == 1 {
                return nameMatched.first
            }
            if matches.count == 1, let only = matches.first {
                // Nếu chỉ có đúng 1 ảnh App cùng 4 số cuối trong kho đệm 48h: chỉ ghép khi không mâu thuẫn tên
                let hasBothNames = !only.customerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                    !nameHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if !hasBothNames || customerNamesMatch(only.customerName, nameHint) {
                    return only
                }
            }
            return nil
        }
        return nil
    }

    private func consumePendingAppInfo(id: String?) {
        guard let id = id, !id.isEmpty else { return }
        pendingAppInfos.removeAll { $0.id == id }
        persistPendingAppInfos()
    }

    func removePendingAppInfo(id: String) {
        pendingAppInfos.removeAll { $0.id == id }
        persistPendingAppInfos()
    }

    func clearAllPendingAppInfos() {
        pendingAppInfos.removeAll()
        persistPendingAppInfos()
        showToast("Đã xóa kho đệm App BHX")
    }

    // MARK: - Pending Sync Count & Cloud Cleanup (7 bảng)

    var pendingSyncCount: Int {
        let pCashiers = cashiers.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pCustomers = customers.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pPhotos = customerPhotos.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pBatches = handoverBatches.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pOrders = orders.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pPromises = customerPromises.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pInterests = customerInterests.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        return pCashiers + pCustomers + pPhotos + pBatches + pOrders + pPromises + pInterests + pendingDeletionCount
    }

    func forceResyncAll() async {
        DatabaseManager.shared.markAllRecordsPendingForResync()
        reloadAll()
        await syncNow(silentIfNotConfigured: false)
    }

    func pullFromCloud() async {
        guard settings.isSupabaseConfigured else {
            showToast("Chưa bật Supabase trong Cài đặt")
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let summary = await SupabaseSyncService.shared.pullFromSupabase(settings: settings)
        reloadAll()

        if let err = summary.errorMessage {
            lastSyncMessage = "Lỗi tải về: \(err)"
            showToast("Lỗi tải dữ liệu từ Cloud")
        } else {
            var updated = settings
            updated.lastSyncDate = Date()
            updateSettings(updated)
            let promiseText = summary.restoredPromises > 0 ? ", \(summary.restoredPromises) hẹn/nợ" : ""
            let interestText = summary.restoredInterests > 0 ? ", \(summary.restoredInterests) chào hàng" : ""
            lastSyncMessage = "Tải về \(summary.restoredOrders) đơn, \(summary.restoredCustomers) khách, \(summary.restoredCustomerPhotos) ảnh, \(summary.restoredBatches) đợt nộp\(promiseText)\(interestText)."
            showToast("Đã tải \(summary.totalRestored) mục từ Cloud")
            if settings.phoneContactsSyncEnabled && summary.restoredCustomers > 0 {
                Task {
                    _ = await PhoneContactsSyncService.shared.syncAllCustomers(customers)
                }
            }
        }
    }

    /// Tính dung lượng ảnh cục bộ có thể dọn an toàn (CHỈ các ảnh đã lên Supabase Cloud)
    func cleanableSyncedImageStats(olderThanDays: Int) -> (fileCount: Int, totalBytes: Int64) {
        let cutoff = olderThanDays > 0
            ? (Calendar.current.date(byAdding: .day, value: -olderThanDays, to: Date()) ?? Date())
            : Date.distantFuture
        var count = 0
        var bytes: Int64 = 0

        for order in orders where order.syncStatus == .synced && !(order.cloudImageUrl ?? "").isEmpty {
            if olderThanDays > 0 && order.deliveryTime > cutoff { continue }
            if let local = order.localImagePath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                if sz > 0 { count += 1; bytes += sz }
            }
            if let orig = order.originalBatchImagePath, !orig.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: orig)
                if sz > 0 { count += 1; bytes += sz }
            }
        }

        for photo in customerPhotos where photo.syncStatus == .synced && !(photo.cloudUrl ?? "").isEmpty {
            if olderThanDays > 0 && photo.updatedAt > cutoff { continue }
            if let local = photo.localPath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                if sz > 0 { count += 1; bytes += sz }
            }
        }

        for batch in handoverBatches where batch.syncStatus == .synced && !(batch.collageCloudUrl ?? "").isEmpty {
            if olderThanDays > 0 && batch.handoverTime > cutoff { continue }
            if let local = batch.collageLocalPath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                if sz > 0 { count += 1; bytes += sz }
            }
        }

        return (count, bytes)
    }

    @discardableResult
    func cleanSyncedLocalImages(olderThanDays: Int) -> (deletedFiles: Int, freedBytes: Int64) {
        let cutoff = olderThanDays > 0
            ? (Calendar.current.date(byAdding: .day, value: -olderThanDays, to: Date()) ?? Date())
            : Date.distantFuture
        var deletedFiles = 0
        var freedBytes: Int64 = 0

        for var order in orders where order.syncStatus == .synced && !(order.cloudImageUrl ?? "").isEmpty {
            if olderThanDays > 0 && order.deliveryTime > cutoff { continue }
            var changed = false
            if let local = order.localImagePath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                ImageStorageService.shared.deleteImage(relativePath: local)
                order.localImagePath = nil
                if sz > 0 { deletedFiles += 1; freedBytes += sz }
                changed = true
            }
            if let orig = order.originalBatchImagePath, !orig.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: orig)
                ImageStorageService.shared.deleteImage(relativePath: orig)
                order.originalBatchImagePath = nil
                if sz > 0 { deletedFiles += 1; freedBytes += sz }
                changed = true
            }
            if changed {
                DatabaseManager.shared.upsertOrder(order)
            }
        }

        for var photo in customerPhotos where photo.syncStatus == .synced && !(photo.cloudUrl ?? "").isEmpty {
            if olderThanDays > 0 && photo.updatedAt > cutoff { continue }
            if let local = photo.localPath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                ImageStorageService.shared.deleteImage(relativePath: local)
                photo.localPath = nil
                if sz > 0 { deletedFiles += 1; freedBytes += sz }
                DatabaseManager.shared.upsertCustomerPhoto(photo)
            }
        }

        for var batch in handoverBatches where batch.syncStatus == .synced && !(batch.collageCloudUrl ?? "").isEmpty {
            if olderThanDays > 0 && batch.handoverTime > cutoff { continue }
            if let local = batch.collageLocalPath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                ImageStorageService.shared.deleteImage(relativePath: local)
                batch.collageLocalPath = nil
                if sz > 0 { deletedFiles += 1; freedBytes += sz }
                DatabaseManager.shared.upsertHandoverBatch(batch)
            }
        }

        reloadAll()
        if deletedFiles > 0 {
            showToast("Đã giải phóng \(ImageStorageService.formatBytes(freedBytes)) (\(deletedFiles) ảnh)")
        } else {
            showToast("Không có ảnh đã lên Cloud cần dọn")
        }
        return (deletedFiles, freedBytes)
    }

    // MARK: - 4. Customer Lookup, Strict Phone FK & CRUD

    func customer(forId id: String?) -> Customer? {
        guard let id = id, !id.isEmpty else { return nil }
        return customers.first { $0.id == id }
    }

    /// Tra cứu đúng 1 khách hàng của đơn qua FK4 (`customerPhone`), dự phòng FK5 (`customerId`)
    func customer(forOrder order: Order) -> Customer? {
        if let fkPhone = order.customerPhone?.normalizedVNPhone, !fkPhone.isEmpty {
            if let byPhone = customers.first(where: { $0.normalizedPhone == fkPhone }) {
                return byPhone
            }
        }
        return customer(forId: order.customerId)
    }

    /// Chuẩn hóa tên khách thành mảng từ nguyên không dấu, loại bỏ danh xưng đầu (`A/C`, `Anh`, `Chị`, `Cô`, `Chú`, `Bác`, `Em`, `Ông`, `Bà`)
    func normalizedCustomerNameTokens(_ raw: String) -> [String] {
        let normalized = raw.vietnameseNormalized
        let rawTokens = normalized.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let leadingHonorifics: Set<String> = [
            "a", "c", "ac", "anh", "chi", "co", "chu", "bac", "em", "ong", "ba", "mr", "ms", "mrs"
        ]
        var idx = 0
        while idx < rawTokens.count && leadingHonorifics.contains(rawTokens[idx]) {
            idx += 1
        }
        return Array(rawTokens[idx...])
    }

    /// Khoảng cách chỉnh sửa Levenshtein (chỉ dùng cho tầng 3 khi OCR sai đúng 1 ký tự ở tên >= 4 chữ cái)
    private func levenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = (a[i - 1] == b[j - 1]) ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }

    /// So khớp tên chặt theo từ nguyên (VD: "A/C Diễm" khớp "Chị Huỳnh Thị Kiều Diễm", không khớp nhầm "An" với "Thành")
    /// Khi `allowOneCharTypo == true` (tầng 3 kèm điều kiện trùng khớp chính xác 4 số cuối): cho phép sai 1 ký tự OCR trên từ >= 4 chữ cái (VD "Duyem" ~ "Duyen")
    func customerNamesMatch(_ lhs: String, _ rhs: String, allowOneCharTypo: Bool = false) -> Bool {
        let tokensA = normalizedCustomerNameTokens(lhs)
        let tokensB = normalizedCustomerNameTokens(rhs)
        guard !tokensA.isEmpty, !tokensB.isEmpty else { return false }

        let shorter = tokensA.count <= tokensB.count ? tokensA : tokensB
        let longer = tokensA.count <= tokensB.count ? tokensB : tokensA

        // Tránh khớp nhầm khi 1 bên chỉ có mỗi chữ lót chung chung như "Thị" / "Văn" / "Khách"
        let genericOnly: Set<String> = ["thi", "van", "khach", "le", "hang"]
        if shorter.count == 1 && genericOnly.contains(shorter[0]) {
            return false
        }

        let longerSet = Set(longer)
        if shorter.allSatisfy({ longerSet.contains($0) }) {
            return true
        }
        guard allowOneCharTypo else { return false }

        return shorter.allSatisfy { token in
            if longerSet.contains(token) { return true }
            guard token.count >= 4 else { return false }
            return longer.contains { candidate in
                candidate.count >= 4 && abs(candidate.count - token.count) <= 1 && levenshteinDistance(token, candidate) == 1
            }
        }
    }

    /// Tìm khách hàng khớp chặt theo 4 tầng:
    /// - Tầng 1: SĐT đầy đủ (>= 9 số)
    /// - Tầng 3: Trùng chính xác 4 số cuối + trùng tên (ưu tiên khớp tuyệt đối; dự phòng cho phép sai 1 ký tự OCR nếu duy nhất 1 khách khớp!)
    func findMatchingCustomer(phone: String, last4: String, nameHint: String) -> Customer? {
        let cleanPhone = phone.normalizedVNPhone
        if cleanPhone.count >= 9 {
            if let exact = customers.first(where: { $0.normalizedPhone == cleanPhone }) {
                return exact
            }
        }

        let targetLast4 = last4.count == 4 ? last4 : cleanPhone.phoneLast4
        guard targetLast4.count == 4 else { return nil }

        let strictMatches = customers.filter { cust in
            cust.phoneLast4 == targetLast4 && customerNamesMatch(cust.name, nameHint, allowOneCharTypo: false)
        }
        if strictMatches.count == 1 {
            return strictMatches.first
        }
        if !strictMatches.isEmpty {
            return nil // Có >= 2 khách trùng tên & 4 số cuối -> không tự đoán!
        }

        // Dự phòng sai 1 ký tự OCR (VD "Duyem" vs "Duyen") — CHỈ nhận khi trùng đúng 4 số cuối & DUY NHẤT 1 khách!
        let fuzzyMatches = customers.filter { cust in
            cust.phoneLast4 == targetLast4 && customerNamesMatch(cust.name, nameHint, allowOneCharTypo: true)
        }
        return fuzzyMatches.count == 1 ? fuzzyMatches.first : nil
    }

    /// Tầng 2 (MỚI): Nhận diện khách tự động cho ảnh App BHX bị che SĐT (icon con mắt gạch chéo)
    /// Khớp theo Họ tên đầy đủ (>= 2 từ) HOẶC Tên + Địa chỉ trùng số nhà/đường -> CHỈ nhận khi khớp DUY NHẤT 1 khách có SĐT!
    func findCustomerForHiddenPhoneAppCard(name: String, address: String) -> Customer? {
        let nameTokens = normalizedCustomerNameTokens(name)
        guard !nameTokens.isEmpty else { return nil }

        let addressStopWords: Set<String> = [
            "phuong", "xa", "quan", "huyen", "tinh", "thanh", "pho", "tp", "duong", "hem", "to", "khu", "ap", "thon", "so", "viet", "nam"
        ]
        func meaningfulAddressTokens(_ raw: String) -> Set<String> {
            let parts = raw.vietnameseNormalized
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 2 && !addressStopWords.contains($0) }
            return Set(parts)
        }

        let targetAddrTokens = meaningfulAddressTokens(address)
        let eligible = customers.filter { $0.normalizedPhone.count >= 9 }

        // Nhánh A: Họ tên đầy đủ (>= 2 từ không phải danh xưng)
        if nameTokens.count >= 2 {
            let fullMatches = eligible.filter { cust in
                let custTokens = normalizedCustomerNameTokens(cust.name)
                return custTokens.count >= 2 && customerNamesMatch(cust.name, name, allowOneCharTypo: false)
            }
            if fullMatches.count == 1 {
                return fullMatches.first
            }
            if fullMatches.count > 1 && targetAddrTokens.count >= 2 {
                let narrowed = fullMatches.filter { cust in
                    meaningfulAddressTokens(cust.address).intersection(targetAddrTokens).count >= 2
                }
                if narrowed.count == 1 {
                    return narrowed.first
                }
            }
        }

        // Nhánh B: Tên ngắn + Địa chỉ khớp rõ (>= 2 từ địa chỉ khác từ chung như số nhà + tên đường)
        if targetAddrTokens.count >= 2 {
            let addrMatches = eligible.filter { cust in
                customerNamesMatch(cust.name, name, allowOneCharTypo: false) &&
                meaningfulAddressTokens(cust.address).intersection(targetAddrTokens).count >= 2
            }
            if addrMatches.count == 1 {
                return addrMatches.first
            }
        }
        return nil
    }

    /// Gợi ý khách hàng phù hợp nhất cho nháp trước khi bấm Lưu (dùng cho nút Gán khách ngay tại CaptureOrderView)
    func suggestedCustomers(phoneLast4: String, phoneHint: String, nameHint: String) -> [Customer] {
        let targetLast4 = phoneLast4.count == 4 ? phoneLast4 : phoneHint.phoneLast4
        var scored: [(customer: Customer, score: Int)] = []
        for cust in customers {
            var score = 0
            let sameLast4 = targetLast4.count == 4 && cust.phoneLast4 == targetLast4
            let sameName = !nameHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                customerNamesMatch(cust.name, nameHint, allowOneCharTypo: true)
            if sameLast4 && sameName {
                score = 3
            } else if sameLast4 {
                score = 2
            } else if sameName {
                score = 1
            }
            if score > 0 {
                scored.append((cust, score))
            }
        }
        return scored
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                return a.customer.name.localizedCompare(b.customer.name) == .orderedAscending
            }
            .map { $0.customer }
    }

    /// Gợi ý khách hàng phù hợp nhất cho 1 đơn (đẩy lên đầu ListView khi người dùng bấm Gán khách)
    func suggestedCustomers(for order: Order) -> [Customer] {
        let targetLast4 = order.customerPhoneLast4.count == 4
            ? order.customerPhoneLast4
            : order.customerPhoneHint.phoneLast4
        let hintName = order.customerNameHint

        var scored: [(customer: Customer, score: Int)] = []
        for cust in customers {
            var score = 0
            let sameLast4 = targetLast4.count == 4 && cust.phoneLast4 == targetLast4
            let sameName = !hintName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && customerNamesMatch(cust.name, hintName)
            if sameLast4 && sameName {
                score = 3
            } else if sameLast4 {
                score = 2
            } else if sameName {
                score = 1
            }
            if score > 0 {
                scored.append((cust, score))
            }
        }
        return scored
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                return a.customer.name.localizedCompare(b.customer.name) == .orderedAscending
            }
            .map { $0.customer }
    }

    /// Gán (hoặc gỡ) 1 khách hàng từ danh bạ vào đơn hàng — bảo toàn FK4 (`customer_phone`) & FK5 (`customer_id`)
    func assignCustomer(_ customer: Customer?, to order: Order) {
        var updated = order
        if let cust = customer {
            let cleanPhone = cust.normalizedPhone
            updated.customerId = cust.id
            updated.customerPhone = cleanPhone.isEmpty ? nil : cleanPhone
            if !cust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                updated.customerNameHint = cust.name
            }
            if !cleanPhone.isEmpty {
                updated.customerPhoneHint = cleanPhone
                if cleanPhone.phoneLast4.count == 4 {
                    updated.customerPhoneLast4 = cleanPhone.phoneLast4
                }
            }
            if updated.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                !cust.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                updated.deliveryAddress = cust.address
            }
            saveOrder(updated)
            showToast("Đã gán: \(cust.name.isEmpty ? cleanPhone : cust.name)")
        } else {
            updated.customerId = nil
            updated.customerPhone = nil
            updated.customerPhoneHint = ""
            updated.updatedAt = Date()
            updated.syncStatus = .pending
            DatabaseManager.shared.upsertOrder(updated)
            reloadAll()
            showToast("Đã gỡ liên kết khách")
        }
    }

    /// Liên kết khách hàng hiện có theo SĐT — KHÔNG tạo mới / KHÔNG ghi thừa nếu dữ liệu đã đủ & không đổi!
    @discardableResult
    func upsertCustomerFromOrderInfo(
        name: String,
        phone: String,
        address: String
    ) -> (customer: Customer, outcome: CustomerLinkOutcome)? {
        let cleanPhone = phone.normalizedVNPhone
        guard cleanPhone.count >= 9 else { return nil }

        let cleanName = name.cleanedBHXCustomerName
        let cleanAddr = address.cleanedBHXAddress

        if var existing = customers.first(where: { $0.normalizedPhone == cleanPhone }) {
            var changed = false
            if existing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !cleanName.isEmpty {
                existing.name = cleanName
                changed = true
            }
            if existing.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !cleanAddr.isEmpty {
                existing.address = cleanAddr
                changed = true
            }
            if changed {
                existing.updatedAt = Date()
                existing.syncStatus = .pending
                saveCustomer(existing)
                return (customers.first(where: { $0.id == existing.id }) ?? existing, .updated)
            }
            return (existing, .linkedUnchanged)
        } else {
            let newCustomer = Customer(
                name: cleanName.isEmpty ? "Khách \(cleanPhone.phoneLast4)" : cleanName,
                phone: cleanPhone,
                zaloLink: "https://zalo.me/\(cleanPhone)",
                address: cleanAddr,
                syncStatus: .pending,
                createdAt: Date(),
                updatedAt: Date()
            )
            saveCustomer(newCustomer)
            return (customers.first(where: { $0.id == newCustomer.id }) ?? newCustomer, .created)
        }
    }

    func findDuplicatePhoneCustomer(phone: String, excludingId: String? = nil) -> Customer? {
        let cleanPhone = phone.normalizedVNPhone
        guard !cleanPhone.isEmpty else { return nil }
        return customers.first { c in
            c.normalizedPhone == cleanPhone && c.id != excludingId
        }
    }

    /// Lưu khách hàng và trả về bản ghi chính thức sau khi áp dụng quy tắc UNIQUE `phone` (gộp nếu trùng SĐT)
    @discardableResult
    func saveCustomer(_ customer: Customer) -> Customer {
        let previousPhone = customers.first(where: { $0.id == customer.id })?.normalizedPhone
        var updated = customer
        updated.name = updated.name.cleanedBHXCustomerName
        updated.address = updated.address.cleanedBHXAddress
        updated.phone = updated.phone.normalizedVNPhone
        if updated.zaloLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !updated.phone.isEmpty {
            updated.zaloLink = "https://zalo.me/\(updated.phone)"
        }

        // Ràng buộc nghiệp vụ: 1 SĐT = 1 Khách hàng duy nhất -> gộp + chuyển toàn bộ đơn & ảnh nhà sang chủ SĐT
        if !updated.phone.isEmpty,
           var existing = findDuplicatePhoneCustomer(phone: updated.phone, excludingId: updated.id) {
            if existing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !updated.name.isEmpty {
                existing.name = updated.name
            }
            if existing.address.isEmpty && !updated.address.isEmpty { existing.address = updated.address }
            if existing.zaloName.isEmpty && !updated.zaloName.isEmpty { existing.zaloName = updated.zaloName }
            if updated.hasNoZalo { existing.hasNoZalo = true }
            if existing.latitude == nil, let lat = updated.latitude, let lng = updated.longitude {
                existing.latitude = lat
                existing.longitude = lng
            }
            if existing.mapUrl.isEmpty && !updated.mapUrl.isEmpty { existing.mapUrl = updated.mapUrl }
            if !updated.note.isEmpty && existing.note.isEmpty {
                existing.note = updated.note
                existing.severity = updated.severity
                existing.aiWarningSummary = updated.aiWarningSummary
            }
            if existing.loyaltyBarcode.isEmpty && !updated.loyaltyBarcode.isEmpty {
                existing.loyaltyBarcode = updated.loyaltyBarcode
                existing.loyaltyBarcodeFormat = updated.loyaltyBarcodeFormat
            }
            for tag in updated.tags where !existing.tags.contains(tag) {
                existing.tags.append(tag)
            }
            existing.updatedAt = Date()
            existing.syncStatus = .pending
            DatabaseManager.shared.upsertCustomer(existing)
            DatabaseManager.shared.relinkCustomerChildren(
                fromCustomerId: updated.id,
                toCustomerId: existing.id,
                toPhone: existing.normalizedPhone.isEmpty ? nil : existing.normalizedPhone
            )
            reloadAll()
            linkUnlinkedOrders(for: existing)
            let mergedResult = customers.first(where: { $0.id == existing.id }) ?? existing
            PhoneContactsSyncService.shared.syncUpsertCustomer(
                mergedResult,
                previousPhone: previousPhone,
                enabled: settings.phoneContactsSyncEnabled
            )
            showToast("Đã gộp vào \(existing.name) (\(existing.phone))")
            return mergedResult
        }

        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomer(updated)
        reloadAll()
        linkUnlinkedOrders(for: updated)
        let savedResult = customers.first(where: { $0.id == updated.id }) ?? updated
        PhoneContactsSyncService.shared.syncUpsertCustomer(
            savedResult,
            previousPhone: previousPhone,
            enabled: settings.phoneContactsSyncEnabled
        )
        return savedResult
    }

    private func linkUnlinkedOrders(for customer: Customer) {
        let phone = customer.normalizedPhone
        let last4 = customer.phoneLast4
        guard !phone.isEmpty else { return }

        var anyChanged = false
        for var order in orders where (order.customerId == nil || order.customerPhone == nil) {
            let phoneMatch = (!order.customerPhoneHint.isEmpty && order.customerPhoneHint.normalizedVNPhone == phone)
            let idMatch = (order.customerId == customer.id)
            let last4Match = (
                order.customerId == nil &&
                order.customerPhoneLast4 == last4 &&
                last4.count == 4 &&
                customerNamesMatch(customer.name, order.customerNameHint)
            )
            if phoneMatch || idMatch || last4Match {
                order.customerId = customer.id
                order.customerPhone = phone
                if order.customerPhoneHint.isEmpty { order.customerPhoneHint = phone }
                if order.customerPhoneLast4.isEmpty { order.customerPhoneLast4 = last4 }
                if order.deliveryAddress.isEmpty && !customer.address.isEmpty {
                    order.deliveryAddress = customer.address
                }
                order.updatedAt = Date()
                order.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(order)
                anyChanged = true
            }
        }
        if anyChanged {
            reloadAll()
        }
    }

    func deleteCustomer(_ customer: Customer) {
        for photo in photos(for: customer) {
            if let path = photo.localPath {
                ImageStorageService.shared.deleteImage(relativePath: path)
            }
        }
        // DatabaseManager tự ON DELETE CASCADE xóa customer_photos + SET NULL trên orders + enqueueDeletion!
        DatabaseManager.shared.deleteCustomer(id: customer.id)
        PhoneContactsSyncService.shared.syncDeleteCustomer(customer, enabled: settings.phoneContactsSyncEnabled)
        reloadAll()
    }

    /// Đồng bộ toàn bộ khách hàng hiện có trong app sang Danh bạ iPhone (Thêm/Cập nhật, không xóa liên hệ cá nhân)
    func syncAllCustomersToPhoneContacts() async {
        let result = await PhoneContactsSyncService.shared.syncAllCustomers(customers)
        if result.permissionDenied {
            showToast("Hãy cấp quyền Danh bạ trong Cài đặt iPhone")
        } else if result.failed > 0 {
            showToast("Đã đồng bộ \(result.synced) khách (\(result.failed) lỗi)")
        } else {
            showToast("Đã đồng bộ \(result.synced) khách vào nhóm Bách Hóa Xanh")
        }
    }

    /// Dọn sạch dữ liệu rác cũ (tên lặp "Anh Anh / Chị Chị", địa chỉ lặp đôi phường/tỉnh, "Tính" -> "Tỉnh", ghi chú nút "Chọn Bắt đầu giao", năm OCR sai)
    @discardableResult
    func cleanLegacyDirtyData() -> (customersFixed: Int, ordersFixed: Int) {
        var customersFixed = 0
        var ordersFixed = 0
        let now = Date()
        let cal = Calendar.current
        let twoDaysAhead = cal.date(byAdding: .day, value: 2, to: now) ?? now
        let currentYear = cal.component(.year, from: now)

        for var cust in customers {
            let newName = cust.name.cleanedBHXCustomerName
            let newAddr = cust.address.cleanedBHXAddress
            let newNote = cust.note.cleanedBHXNote
            if newName != cust.name || newAddr != cust.address || newNote != cust.note {
                cust.name = newName
                cust.address = newAddr
                cust.note = newNote
                cust.updatedAt = now
                cust.syncStatus = .pending
                DatabaseManager.shared.upsertCustomer(cust)
                customersFixed += 1
            }
        }

        for var ord in orders {
            var changed = false
            let newCustName = ord.customerNameHint.cleanedBHXCustomerName
            let newRecvName = ord.receiverName.cleanedBHXCustomerName
            let newAddr = ord.deliveryAddress.cleanedBHXAddress
            let newNote = ord.note.cleanedBHXNote
            if newCustName != ord.customerNameHint { ord.customerNameHint = newCustName; changed = true }
            if newRecvName != ord.receiverName { ord.receiverName = newRecvName; changed = true }
            if newAddr != ord.deliveryAddress { ord.deliveryAddress = newAddr; changed = true }
            if newNote != ord.note { ord.note = newNote; changed = true }

            // Tự sửa ngày giao bị OCR đọc nhầm năm tương lai (VD 2028 -> 2026)
            if ord.deliveryTime > twoDaysAhead {
                var comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: ord.deliveryTime)
                comps.year = currentYear
                if let fixed = cal.date(from: comps) {
                    ord.deliveryTime = fixed
                    changed = true
                }
            }
            // Tự sửa điểm sử dụng vô lý từ lỗi Offline OCR cũ (pointsUsed >= totalAmount khi vẫn thu tiền)
            if ord.totalAmount > 0 && ord.collectAmount > 0 && ord.pointsUsed > 0 {
                if ord.pointsUsed >= ord.totalAmount ||
                    (ord.pointsUsed == ord.collectAmount && abs(ord.totalAmount - ord.collectAmount) < ord.pointsUsed / 2) {
                    ord.pointsUsed = 0
                    changed = true
                }
            }
            if ord.totalAmount == 0 && ord.collectAmount > 0 {
                ord.totalAmount = ord.collectAmount
                changed = true
            }

            if changed {
                ord.updatedAt = now
                ord.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(ord)
                ordersFixed += 1
            }
        }

        let batchesFixed = reconcileHandoverBatches()
        if customersFixed > 0 || ordersFixed > 0 || batchesFixed > 0 {
            reloadAll()
            let batchPart = batchesFixed > 0 ? ", \(batchesFixed) đợt nộp" : ""
            showToast("Đã làm sạch \(customersFixed) khách, \(ordersFixed) đơn\(batchPart)")
        } else {
            showToast("Dữ liệu đã sạch sẵn rồi!")
        }
        return (customersFixed, ordersFixed)
    }

    func orders(for customer: Customer) -> [Order] {
        let cleanPhone = customer.normalizedPhone
        let last4 = customer.phoneLast4
        return orders.filter { order in
            if !cleanPhone.isEmpty && order.customerPhone?.normalizedVNPhone == cleanPhone { return true }
            if order.customerId == customer.id { return true }
            if !cleanPhone.isEmpty && order.customerPhoneHint.normalizedVNPhone == cleanPhone { return true }
            if last4.count == 4 && order.customerPhoneLast4 == last4 && customerNamesMatch(customer.name, order.customerNameHint) {
                return true
            }
            return false
        }
    }

    // MARK: - 5. Order CRUD (FK4 customer_phone, FK5 customer_id, FK6 handover_batch_id, FK7 cashier_id)

    func findDuplicateInvoiceOrder(invoiceCode: String, excludingId: String? = nil) -> Order? {
        let norm = invoiceCode.normalizedOVCode
        guard !norm.isEmpty else { return nil }
        return orders.first { $0.invoiceCode.normalizedOVCode == norm && $0.id != excludingId }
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
        reloadAll()
        showToast("Đã khôi phục đơn → \(restoredStatus.displayName)")
    }

    // MARK: - 2-Way Auto-Match & Merge Engine (Bill giấy <-> Ảnh chụp màn hình App BHX)

    func buildReviewDrafts(
        from analysis: GeminiImageAnalysisResult,
        originalImage: UIImage,
        preCroppedImage: UIImage? = nil
    ) -> [DraftScannedOrder] {
        var drafts: [DraftScannedOrder] = []

        for item in analysis.items {
            var invCode = (item.invoiceCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var delCode = (item.deliveryCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            if invCode.uppercased().contains("_SOOL_") {
                let parts = invCode.components(separatedBy: "_SOOL_")
                invCode = parts.first ?? invCode
                if delCode.isEmpty, parts.count > 1 {
                    delCode = parts[1]
                }
            }
            invCode = invCode.normalizedOVCode

            // QUY TẮC BẮT BUỘC: Hóa đơn giấy phải có Số CT bắt đầu bằng OV và đủ 17 ký tự
            if analysis.sourceType == .receiptPhoto && !invCode.isValidBHXInvoiceCode {
                continue
            }

            let isStorePickup: Bool
            if let pickup = item.isStorePickup {
                isStorePickup = pickup
            } else if let hasShipLine = item.hasShippingFeeLine {
                isStorePickup = !hasShipLine
            } else {
                isStorePickup = false
            }

            let orderType: OrderType = isStorePickup ? .storePickup : .delivery
            let transferAmt = item.transferAmount ?? 0
            let rawPM = (item.paymentMethod ?? "").vietnameseNormalized

            let isBankTransferStore: Bool = {
                if rawPM.contains("chuyen") || rawPM.contains("transfer") || rawPM.contains("ck") {
                    return true
                }
                if item.hasBankTransferLine == true {
                    return true
                }
                if transferAmt > 0 && (item.collectAmount == nil || item.collectAmount == 0) {
                    return true
                }
                return false
            }()

            let totalAmt = item.totalAmount ?? (transferAmt > 0 ? transferAmt : (item.collectAmount ?? 0))
            let collectAmt: Int
            if let explicitCollect = item.collectAmount {
                collectAmt = explicitCollect
            } else if isBankTransferStore {
                collectAmt = 0
            } else {
                collectAmt = totalAmt
            }

            let paymentMethod: PaymentMethod = (isBankTransferStore && collectAmt == 0) ? .bankTransferStore : .cash
            let autoStatus = Order.defaultStatus(
                orderType: orderType,
                paymentMethod: paymentMethod,
                collectAmount: collectAmt
            )

            let parsedDate = Date.fromBHXString(item.deliveryTimeText) ?? Date()
            var cleanPhone = (item.customerPhone ?? "").normalizedVNPhone
            var last4 = (item.customerPhoneLast4?.filter({ $0.isNumber })).flatMap({ $0.count == 4 ? $0 : nil })
                ?? (cleanPhone.count >= 4 ? cleanPhone.phoneLast4 : "")
            let custName = (item.customerName ?? "").cleanedBHXCustomerName
            let cleanAddr = (item.deliveryAddress ?? "").cleanedBHXAddress

            // Tầng 2 (MỚI): Nếu ảnh App BHX bị che SĐT (icon con mắt gạch) -> tự tra danh bạ theo Tên đầy đủ / Tên + Địa chỉ trước khi ghép đơn!
            var hiddenPhoneMatchedCustomer: Customer? = nil
            if analysis.sourceType == .appScreenshot && cleanPhone.count < 9 {
                if let byNameAddr = findCustomerForHiddenPhoneAppCard(name: custName, address: cleanAddr) {
                    hiddenPhoneMatchedCustomer = byNameAddr
                    cleanPhone = byNameAddr.normalizedPhone
                    if last4.count != 4 && cleanPhone.count >= 4 {
                        last4 = cleanPhone.phoneLast4
                    }
                }
            }

            let cropped: UIImage?
            if analysis.sourceType == .receiptPhoto {
                if let alreadyCropped = preCroppedImage {
                    cropped = alreadyCropped
                } else {
                    let allBoxes = analysis.items.compactMap { $0.boundingBox }.filter { $0.count == 4 }
                    cropped = ImageStorageService.shared.cropAndRotateReceipt(
                        from: originalImage,
                        boundingBox: item.boundingBox,
                        rotationDegrees: item.rotationDegrees ?? 0,
                        siblingBoxes: allBoxes
                    )
                }
            } else {
                cropped = nil
            }

            let (matchedOrder, reason, matchException) = findExistingOrderToMerge(
                sourceType: analysis.sourceType,
                invoiceCode: invCode,
                deliveryCode: delCode,
                phoneLast4: last4,
                customerName: custName,
                collectAmount: collectAmt,
                deliveryTime: parsedDate
            )

            var dupWarning: String? = nil
            var isDupBlocked = false
            if let existing = matchedOrder,
               analysis.sourceType == .receiptPhoto,
               !invCode.isEmpty,
               existing.invoiceCode.normalizedOVCode == invCode,
               (existing.localImagePath != nil || !(existing.cloudImageUrl ?? "").isEmpty) {
                dupWarning = "Trùng \(invCode) — không lưu trùng"
                isDupBlocked = true
            }

            var resolvedDelCode = delCode
            var resolvedSlot = item.deliverySlot ?? ""
            var resolvedCustName = custName
            var resolvedPhone = cleanPhone
            var resolvedLast4 = last4
            var resolvedReceiverName = (item.receiverName ?? "").cleanedBHXCustomerName
            var resolvedReceiverPhone = (item.receiverPhone ?? "").normalizedVNPhone
            var resolvedAddress = (item.deliveryAddress ?? "").cleanedBHXAddress
            var resolvedNote = (item.note ?? "").cleanedBHXNote
            var matchedPendingInfoId: String? = nil
            var finalMatchReason = isDupBlocked ? nil : reason
            var exceptionNote: String? = isDupBlocked ? nil : matchException

            var resolvedOrderType = orderType
            var resolvedStatus = autoStatus

            if analysis.sourceType == .receiptPhoto && !isDupBlocked && matchedOrder == nil,
               let pendingInfo = findMatchingPendingAppInfo(
                invoiceCode: invCode,
                deliveryCode: delCode,
                phoneLast4: last4,
                nameHint: custName
               ) {
                if !pendingInfo.invoiceCode.isEmpty && !invCode.isEmpty && pendingInfo.invoiceCode != invCode {
                    exceptionNote = "Trùng •••\(last4) nhưng khác Mã OV (\(pendingInfo.invoiceCode))"
                } else {
                    matchedPendingInfoId = pendingInfo.id
                    if resolvedDelCode.isEmpty { resolvedDelCode = pendingInfo.deliveryCode }
                    if resolvedSlot.isEmpty { resolvedSlot = pendingInfo.deliverySlot }
                    if !pendingInfo.customerName.isEmpty { resolvedCustName = pendingInfo.customerName }
                    if resolvedPhone.isEmpty { resolvedPhone = pendingInfo.customerPhone }
                    if resolvedLast4.isEmpty { resolvedLast4 = pendingInfo.customerPhoneLast4 }
                    if resolvedReceiverName.isEmpty { resolvedReceiverName = pendingInfo.receiverName }
                    if resolvedReceiverPhone.isEmpty { resolvedReceiverPhone = pendingInfo.receiverPhone }
                    if resolvedAddress.isEmpty { resolvedAddress = pendingInfo.deliveryAddress }
                    if !pendingInfo.note.isEmpty {
                        resolvedNote = resolvedNote.isEmpty ? pendingInfo.note : "\(resolvedNote)\n\(pendingInfo.note)"
                    }
                    // Nếu ghép được ảnh App giao hàng (có Mã ĐGH / Địa chỉ / Mốc giao) -> chắc chắn là GIAO_HANG!
                    if !pendingInfo.deliveryCode.isEmpty || !pendingInfo.deliveryAddress.isEmpty || !pendingInfo.deliverySlot.isEmpty {
                        resolvedOrderType = .delivery
                        resolvedStatus = Order.defaultStatus(
                            orderType: .delivery,
                            paymentMethod: paymentMethod,
                            collectAmount: collectAmt
                        )
                    }
                    finalMatchReason = "Ghép từ kho đệm App BHX"
                    if !invCode.isEmpty && pendingInfo.invoiceCode == invCode &&
                        last4.count == 4 && pendingInfo.customerPhoneLast4.count == 4 && last4 != pendingInfo.customerPhoneLast4 {
                        exceptionNote = "Trùng OV nhưng SĐT App khác •••\(last4)"
                    }
                }
            }

            let hadFullPhoneBeforeCustomerMatch = resolvedPhone.count >= 9 && hiddenPhoneMatchedCustomer == nil
            let matchedCustomer = hiddenPhoneMatchedCustomer ?? findMatchingCustomer(phone: resolvedPhone, last4: resolvedLast4, nameHint: resolvedCustName)
            if let existingCust = matchedCustomer {
                if hiddenPhoneMatchedCustomer != nil {
                    if !existingCust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && resolvedCustName.isEmpty {
                        resolvedCustName = existingCust.name
                    }
                    if resolvedAddress.isEmpty && !existingCust.address.isEmpty {
                        resolvedAddress = existingCust.address
                    }
                    if finalMatchReason == nil {
                        finalMatchReason = "Tự tìm SĐT từ danh bạ (\(existingCust.name))"
                    }
                } else if hadFullPhoneBeforeCustomerMatch {
                    if existingCust.normalizedPhone == resolvedPhone,
                       !resolvedCustName.isEmpty,
                       !existingCust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !customerNamesMatch(existingCust.name, resolvedCustName) {
                        exceptionNote = exceptionNote ?? "SĐT đã lưu '\(existingCust.name)' ≠ '\(resolvedCustName)'"
                    }
                } else if analysis.sourceType == .receiptPhoto && matchedPendingInfoId == nil {
                    // Tầng 2: Không có ảnh App trong kho đệm → tự gán khi trùng 4 số cuối + trùng tên khách hàng!
                    if !existingCust.normalizedPhone.isEmpty {
                        resolvedPhone = existingCust.normalizedPhone
                    }
                    if !existingCust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        resolvedCustName = existingCust.name
                    }
                    if resolvedAddress.isEmpty && !existingCust.address.isEmpty {
                        resolvedAddress = existingCust.address
                    }
                    if finalMatchReason == nil {
                        finalMatchReason = "Khớp •••\(resolvedLast4) + tên (\(existingCust.name))"
                    }
                }
            } else if analysis.sourceType == .receiptPhoto && !hadFullPhoneBeforeCustomerMatch && resolvedLast4.count == 4 {
                let multiSameLast4AndName = customers.filter {
                    $0.phoneLast4 == resolvedLast4 && customerNamesMatch($0.name, resolvedCustName)
                }
                if multiSameLast4AndName.count > 1 {
                    exceptionNote = exceptionNote ?? "Có \(multiSameLast4AndName.count) khách trùng •••\(resolvedLast4) & tên — chọn tay trong đơn"
                }
            }

            let draft = DraftScannedOrder(
                isSelected: !isDupBlocked,
                sourceType: analysis.sourceType,
                invoiceCode: invCode,
                deliveryCode: resolvedDelCode,
                deliverySlot: resolvedSlot,
                summary: item.summary ?? "",
                deliveryTime: parsedDate,
                orderType: resolvedOrderType,
                paymentMethod: paymentMethod,
                status: resolvedStatus,
                totalAmount: totalAmt,
                collectAmount: collectAmt,
                transferAmount: transferAmt,
                pointsUsed: item.pointsUsed ?? 0,
                customerNameHint: resolvedCustName,
                customerPhoneHint: resolvedPhone,
                customerPhoneLast4: resolvedLast4,
                receiverName: resolvedReceiverName,
                receiverPhone: resolvedReceiverPhone,
                deliveryAddress: resolvedAddress,
                note: resolvedNote,
                staffCode: item.staffCode ?? "",
                croppedImage: cropped,
                sourceOriginalImage: originalImage,
                useCroppedImage: true,
                matchedExistingOrderId: matchedOrder?.id,
                matchReason: finalMatchReason,
                mergeWithExisting: matchedOrder != nil && !isDupBlocked,
                duplicateWarning: dupWarning,
                isDuplicateBlocked: isDupBlocked,
                exceptionWarning: exceptionNote,
                matchedCustomerId: matchedCustomer?.id,
                matchedPendingAppInfoId: matchedPendingInfoId
            )
            drafts.append(draft)
        }

        return drafts
    }

    func mergeDraftsWithinBatch(_ incoming: [DraftScannedOrder]) -> [DraftScannedOrder] {
        var result: [DraftScannedOrder] = []
        // Lưu lại các thẻ App BHX đã từng ghép trong cùng đợt để nếu 1 khách có 2 bill giấy cùng chuyến -> bill thứ 2 vẫn được gán đủ SĐT & địa chỉ!
        var usedAppCardsByLast4: [String: [DraftScannedOrder]] = [:]

        for draft in incoming {
            let draftOV = draft.invoiceCode.normalizedOVCode
            let draftLast4 = draft.customerPhoneLast4

            var matchedIndex: Int? = nil
            var matchByOV = false
            var conflictingOVFound = false
            var ambiguousLast4Count = 0

            if !draftOV.isEmpty {
                matchedIndex = result.firstIndex { existing in
                    existing.sourceType != draft.sourceType &&
                    !existing.invoiceCode.isEmpty &&
                    existing.invoiceCode.normalizedOVCode == draftOV
                }
                if matchedIndex != nil { matchByOV = true }
            }

            if matchedIndex == nil && !draft.deliveryCode.isEmpty {
                matchedIndex = result.firstIndex { existing in
                    existing.sourceType != draft.sourceType &&
                    !existing.deliveryCode.isEmpty &&
                    existing.deliveryCode == draft.deliveryCode
                }
            }

            if matchedIndex == nil && draftLast4.count == 4 {
                var last4Candidates: [Int] = []
                for (idx, existing) in result.enumerated() {
                    guard existing.sourceType != draft.sourceType,
                          existing.customerPhoneLast4 == draftLast4 else { continue }
                    let existOV = existing.invoiceCode.normalizedOVCode
                    if !existOV.isEmpty && !draftOV.isEmpty && existOV != draftOV {
                        conflictingOVFound = true
                        continue
                    }
                    last4Candidates.append(idx)
                }
                ambiguousLast4Count = last4Candidates.count
                // Ưu tiên ứng viên khớp cả tên (VD: "A/C Nha" khớp "Chị NGUYEN THI CAM NHA") trước khi fallback phần tử đầu
                let nameMatched = last4Candidates.filter { idx in
                    customerNamesMatch(result[idx].customerNameHint, draft.customerNameHint, allowOneCharTypo: true)
                }
                matchedIndex = nameMatched.first ?? last4Candidates.first
            }

            if let matchIdx = matchedIndex {
                var merged = result[matchIdx]
                let receiptPart = (merged.sourceType == .receiptPhoto) ? merged : draft
                let appPart = (merged.sourceType == .appScreenshot) ? merged : draft

                if appPart.customerPhoneLast4.count == 4 {
                    usedAppCardsByLast4[appPart.customerPhoneLast4, default: []].append(appPart)
                }

                merged.sourceType = .receiptPhoto
                merged.croppedImage = receiptPart.croppedImage
                merged.sourceOriginalImage = receiptPart.sourceOriginalImage
                merged.useCroppedImage = receiptPart.useCroppedImage

                merged.invoiceCode = !receiptPart.invoiceCode.isEmpty ? receiptPart.invoiceCode : appPart.invoiceCode
                merged.deliveryCode = !appPart.deliveryCode.isEmpty ? appPart.deliveryCode : receiptPart.deliveryCode
                merged.deliverySlot = !appPart.deliverySlot.isEmpty ? appPart.deliverySlot : receiptPart.deliverySlot
                merged.summary = !receiptPart.summary.isEmpty ? receiptPart.summary : appPart.summary
                merged.deliveryTime = receiptPart.deliveryTime
                let appHasDeliveryEvidence = appPart.orderType == .delivery &&
                    (!appPart.deliveryCode.isEmpty || !appPart.deliveryAddress.isEmpty || !appPart.deliverySlot.isEmpty)
                merged.orderType = appHasDeliveryEvidence ? .delivery : receiptPart.orderType
                merged.paymentMethod = receiptPart.paymentMethod
                merged.status = Order.defaultStatus(
                    orderType: merged.orderType,
                    paymentMethod: merged.paymentMethod,
                    collectAmount: receiptPart.collectAmount
                )
                merged.ocrEngineLabel = receiptPart.ocrEngineLabel
                merged.aiFallbackReason = receiptPart.aiFallbackReason
                merged.visionRawText = receiptPart.visionRawText
                merged.totalAmount = receiptPart.totalAmount
                merged.collectAmount = receiptPart.collectAmount
                merged.transferAmount = receiptPart.transferAmount
                merged.pointsUsed = receiptPart.pointsUsed
                merged.staffCode = receiptPart.staffCode

                merged.customerNameHint = !appPart.customerNameHint.isEmpty ? appPart.customerNameHint : receiptPart.customerNameHint
                merged.customerPhoneHint = !appPart.customerPhoneHint.isEmpty ? appPart.customerPhoneHint : receiptPart.customerPhoneHint
                merged.customerPhoneLast4 = !receiptPart.customerPhoneLast4.isEmpty ? receiptPart.customerPhoneLast4 : appPart.customerPhoneLast4
                merged.receiverName = !appPart.receiverName.isEmpty ? appPart.receiverName : receiptPart.receiverName
                merged.receiverPhone = !appPart.receiverPhone.isEmpty ? appPart.receiverPhone : receiptPart.receiverPhone
                merged.deliveryAddress = !appPart.deliveryAddress.isEmpty ? appPart.deliveryAddress : receiptPart.deliveryAddress
                if !appPart.note.isEmpty {
                    merged.note = receiptPart.note.isEmpty ? appPart.note : "\(receiptPart.note)\n\(appPart.note)"
                }
                if let cid = appPart.matchedCustomerId ?? receiptPart.matchedCustomerId {
                    merged.matchedCustomerId = cid
                }
                merged.matchReason = matchByOV
                    ? "Khớp OV"
                    : "Khớp •••\(merged.customerPhoneLast4)"

                if matchByOV &&
                    receiptPart.customerPhoneLast4.count == 4 &&
                    appPart.customerPhoneLast4.count == 4 &&
                    receiptPart.customerPhoneLast4 != appPart.customerPhoneLast4 {
                    merged.exceptionWarning = "Trùng OV nhưng khác 4 số cuối (\(receiptPart.customerPhoneLast4) ≠ \(appPart.customerPhoneLast4))"
                } else if ambiguousLast4Count > 1 {
                    merged.exceptionWarning = "\(ambiguousLast4Count) đơn cùng •••\(draftLast4) — kiểm tra lại"
                } else {
                    merged.exceptionWarning = appPart.exceptionWarning ?? receiptPart.exceptionWarning
                }
                result[matchIdx] = merged
            } else {
                var unmatched = draft
                // Nghiệp vụ khách đặt 2 bill cùng chuyến với 1 ảnh App BHX: tự chia sẻ SĐT, tên đầy đủ & địa chỉ sang bill thứ 2!
                if unmatched.sourceType == .receiptPhoto,
                   unmatched.customerPhoneHint.count < 9,
                   draftLast4.count == 4,
                   let reusableApps = usedAppCardsByLast4[draftLast4],
                   let sameCustomerApp = reusableApps.first(where: {
                       customerNamesMatch($0.customerNameHint, unmatched.customerNameHint, allowOneCharTypo: true)
                   }) {
                    if !sameCustomerApp.customerNameHint.isEmpty { unmatched.customerNameHint = sameCustomerApp.customerNameHint }
                    if !sameCustomerApp.customerPhoneHint.isEmpty { unmatched.customerPhoneHint = sameCustomerApp.customerPhoneHint }
                    if unmatched.deliveryAddress.isEmpty && !sameCustomerApp.deliveryAddress.isEmpty {
                        unmatched.deliveryAddress = sameCustomerApp.deliveryAddress
                    }
                    if unmatched.matchedCustomerId == nil {
                        unmatched.matchedCustomerId = sameCustomerApp.matchedCustomerId
                    }
                    if unmatched.matchReason == nil {
                        unmatched.matchReason = "Cùng khách •••\(draftLast4) (\(sameCustomerApp.customerNameHint))"
                    }
                } else if conflictingOVFound && unmatched.sourceType == .appScreenshot {
                    unmatched.exceptionWarning = "Trùng •••\(draftLast4) nhưng khác Mã OV"
                }
                result.append(unmatched)
            }
        }

        for i in result.indices {
            if result[i].sourceType == .appScreenshot &&
                result[i].matchedExistingOrderId == nil &&
                result[i].exceptionWarning == nil {
                result[i].exceptionWarning = "Chưa khớp Mã OV hoặc •••4 số đơn nào"
            }
        }

        return result
    }

    private func findExistingOrderToMerge(
        sourceType: GeminiImageSourceType,
        invoiceCode: String,
        deliveryCode: String,
        phoneLast4: String,
        customerName: String,
        collectAmount: Int,
        deliveryTime: Date
    ) -> (order: Order?, reason: String?, exception: String?) {
        if !invoiceCode.isEmpty {
            if let exact = orders.first(where: { $0.invoiceCode.normalizedOVCode == invoiceCode }) {
                var exc: String? = nil
                let existingLast4 = exact.customerPhoneLast4.count == 4 ? exact.customerPhoneLast4 : exact.customerPhoneHint.phoneLast4
                if phoneLast4.count == 4 && existingLast4.count == 4 && phoneLast4 != existingLast4 {
                    exc = "Trùng OV nhưng khác 4 số cuối (\(existingLast4) ≠ \(phoneLast4))"
                }
                return (exact, "Khớp OV", exc)
            }
        }

        if !deliveryCode.isEmpty {
            if let exact = orders.first(where: { $0.deliveryCode == deliveryCode }) {
                return (exact, "Khớp ĐGH", nil)
            }
        }

        if phoneLast4.count == 4 {
            var conflictingOV = false
            let candidates = orders.filter { order in
                let sameLast4 = (order.customerPhoneLast4 == phoneLast4 || order.customerPhoneHint.phoneLast4 == phoneLast4)
                let within48h = abs(order.deliveryTime.timeIntervalSince(deliveryTime)) <= 48 * 3600
                guard sameLast4 && within48h else { return false }

                if !invoiceCode.isEmpty && !order.invoiceCode.isEmpty && order.invoiceCode.normalizedOVCode != invoiceCode {
                    conflictingOV = true
                    return false
                }

                if sourceType == .appScreenshot {
                    return order.deliveryAddress.isEmpty || order.customerPhoneHint.isEmpty || order.deliveryCode.isEmpty || order.customerId == nil
                } else {
                    return order.localImagePath == nil
                }
            }

            if let best = candidates.first(where: { order in
                if collectAmount > 0 && order.collectAmount > 0 && abs(order.collectAmount - collectAmount) <= 1000 {
                    return true
                }
                if customerNamesMatch(order.customerNameHint, customerName, allowOneCharTypo: true) {
                    return true
                }
                return false
            }) ?? candidates.first {
                let exc = candidates.count > 1 ? "\(candidates.count) đơn trùng •••\(phoneLast4)" : nil
                return (best, "Khớp •••\(phoneLast4)", exc)
            }

            if conflictingOV && sourceType == .appScreenshot {
                return (nil, nil, "Trùng •••\(phoneLast4) nhưng khác Mã OV")
            }
        }

        return (nil, nil, nil)
    }

    func commitReviewDrafts(_ drafts: [DraftScannedOrder], originalImage: UIImage) -> (savedNew: Int, merged: Int, savedCustomersOnly: Int) {
        let selected = drafts.filter { d in
            guard d.isSelected && !d.isDuplicateBlocked else { return false }
            if d.sourceType == .receiptPhoto && !d.invoiceCode.isValidBHXInvoiceCode {
                return false
            }
            return true
        }
        guard !selected.isEmpty else { return (0, 0, 0) }

        let receiptDrafts = selected.filter { $0.sourceType == .receiptPhoto }
        let receiptDraftsCount = receiptDrafts.count
        let batchId = receiptDraftsCount > 1 ? UUID().uuidString : nil

        // Chỉ lưu thêm ảnh chụp gốc (nén gọn 1400px/0.65) cho những ảnh chứa >= 2 hóa đơn đặt cạnh nhau;
        // 1 ảnh chỉ có 1 hóa đơn -> KHÔNG lưu trùng bản gốc thứ 2 để tiết kiệm 50% dung lượng!
        var sourceImageCounts: [ObjectIdentifier: Int] = [:]
        for d in receiptDrafts {
            let src = d.sourceOriginalImage ?? originalImage
            sourceImageCounts[ObjectIdentifier(src), default: 0] += 1
        }
        var savedBatchPathBySource: [ObjectIdentifier: String] = [:]

        var savedNew = 0
        var mergedCount = 0
        var savedCustomersOnly = 0
        var seenInvoiceCodesInCommit: Set<String> = []

        for draft in selected {
            let normInv = draft.invoiceCode.normalizedOVCode
            if !normInv.isEmpty && draft.sourceType == .receiptPhoto {
                if seenInvoiceCodesInCommit.contains(normInv) { continue }
                seenInvoiceCodesInCommit.insert(normInv)
            }

            var savedReceiptPath: String? = nil
            var originalBatchPath: String? = nil
            if draft.sourceType == .receiptPhoto {
                let fallbackOrig = draft.sourceOriginalImage ?? originalImage
                let srcId = ObjectIdentifier(fallbackOrig)
                if (sourceImageCounts[srcId] ?? 0) > 1 {
                    if let cachedPath = savedBatchPathBySource[srcId] {
                        originalBatchPath = cachedPath
                    } else if let createdBatchPath = ImageStorageService.shared.saveImage(
                        fallbackOrig,
                        folder: .receipts,
                        fileName: "batch_\(UUID().uuidString.prefix(12))",
                        maxDimension: 1400,
                        quality: 0.65
                    ) {
                        savedBatchPathBySource[srcId] = createdBatchPath
                        originalBatchPath = createdBatchPath
                    }
                }

                let rawChosen = (draft.useCroppedImage ? draft.croppedImage : nil) ?? fallbackOrig
                let trimmedImage = draft.useCroppedImage && draft.croppedImage != nil
                    ? rawChosen
                    : ImageStorageService.shared.trimBackgroundAroundReceipt(rawChosen)
                savedReceiptPath = ImageStorageService.shared.saveImage(
                    trimmedImage,
                    folder: .receipts,
                    fileName: "receipt_\(UUID().uuidString)",
                    maxDimension: 1280,
                    quality: 0.68
                )
            }

            var resolvedCustomerId = draft.matchedCustomerId
            var resolvedCustomerPhone: String? = customer(forId: draft.matchedCustomerId).flatMap {
                $0.normalizedPhone.isEmpty ? nil : $0.normalizedPhone
            }
            var updatedCustomerFromApp = false
            if draft.customerPhoneHint.count >= 9 {
                if let res = upsertCustomerFromOrderInfo(
                    name: draft.customerNameHint,
                    phone: draft.customerPhoneHint,
                    address: draft.deliveryAddress
                ) {
                    resolvedCustomerId = res.customer.id
                    let p = res.customer.normalizedPhone
                    resolvedCustomerPhone = p.isEmpty ? nil : p
                    updatedCustomerFromApp = (res.outcome == .created || res.outcome == .updated)
                }
            }

            if draft.mergeWithExisting,
               let existingId = draft.matchedExistingOrderId,
               var existing = orders.first(where: { $0.id == existingId }) {
                if !draft.invoiceCode.isEmpty { existing.invoiceCode = draft.invoiceCode.normalizedOVCode }
                if !draft.deliveryCode.isEmpty { existing.deliveryCode = draft.deliveryCode }
                if !draft.deliverySlot.isEmpty { existing.deliverySlot = draft.deliverySlot }
                if !draft.customerNameHint.isEmpty && (existing.customerNameHint.isEmpty || draft.sourceType == .appScreenshot) {
                    existing.customerNameHint = draft.customerNameHint
                }
                if !draft.customerPhoneHint.isEmpty { existing.customerPhoneHint = draft.customerPhoneHint }
                if !draft.customerPhoneLast4.isEmpty { existing.customerPhoneLast4 = draft.customerPhoneLast4 }
                if !draft.receiverName.isEmpty { existing.receiverName = draft.receiverName }
                if !draft.receiverPhone.isEmpty { existing.receiverPhone = draft.receiverPhone }
                if !draft.deliveryAddress.isEmpty { existing.deliveryAddress = draft.deliveryAddress }
                if !draft.note.isEmpty {
                    existing.note = existing.note.isEmpty ? draft.note : "\(existing.note)\n\(draft.note)"
                }
                if let cid = resolvedCustomerId { existing.customerId = cid }
                if let cPhone = resolvedCustomerPhone { existing.customerPhone = cPhone }

                if draft.sourceType == .receiptPhoto {
                    if !draft.summary.isEmpty { existing.summary = draft.summary }
                    existing.deliveryTime = draft.deliveryTime
                    existing.orderType = draft.orderType
                    existing.paymentMethod = draft.paymentMethod
                    existing.totalAmount = draft.totalAmount
                    existing.collectAmount = draft.collectAmount
                    existing.transferAmount = draft.transferAmount
                    existing.pointsUsed = draft.pointsUsed
                    if !draft.staffCode.isEmpty { existing.staffCode = draft.staffCode }
                    if let newImg = savedReceiptPath {
                        existing.localImagePath = newImg
                        existing.cloudImageUrl = nil
                    }
                    if let bPath = originalBatchPath { existing.originalBatchImagePath = bPath }
                    existing.ocrStatus = .done
                    if existing.status != .handedOver && existing.status != .cancelled {
                        existing.status = draft.status
                    }
                } else {
                    if existing.status != .paidOnline && existing.collectAmount == 0 && draft.collectAmount > 0 {
                        existing.collectAmount = draft.collectAmount
                        if existing.totalAmount == 0 {
                            existing.totalAmount = draft.totalAmount
                        }
                    }
                }

                existing.updatedAt = Date()
                existing.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(existing)
                mergedCount += 1
            } else if draft.sourceType == .appScreenshot {
                // QUY TẮC BẮT BUỘC: Ảnh App BHX tuyệt đối KHÔNG tạo đơn mới
                let cached = storePendingAppInfo(from: draft)
                if updatedCustomerFromApp || cached {
                    savedCustomersOnly += 1
                }
            } else {
                let newOrder = Order(
                    id: UUID().uuidString,
                    customerId: resolvedCustomerId,
                    customerPhone: resolvedCustomerPhone,
                    handoverBatchId: nil,
                    cashierId: nil,
                    batchCaptureId: batchId,
                    orderType: draft.orderType,
                    paymentMethod: draft.paymentMethod,
                    status: draft.status,
                    invoiceCode: draft.invoiceCode.normalizedOVCode,
                    deliveryCode: draft.deliveryCode,
                    deliverySlot: draft.deliverySlot,
                    summary: draft.summary,
                    deliveryTime: draft.deliveryTime,
                    totalAmount: draft.totalAmount,
                    collectAmount: draft.collectAmount,
                    transferAmount: draft.transferAmount,
                    pointsUsed: draft.pointsUsed,
                    customerNameHint: draft.customerNameHint,
                    customerPhoneHint: draft.customerPhoneHint,
                    customerPhoneLast4: draft.customerPhoneLast4,
                    receiverName: draft.receiverName,
                    receiverPhone: draft.receiverPhone,
                    deliveryAddress: draft.deliveryAddress,
                    cashierName: "",
                    handoverTime: nil,
                    localImagePath: savedReceiptPath,
                    cloudImageUrl: nil,
                    originalBatchImagePath: originalBatchPath,
                    ocrStatus: .done,
                    syncStatus: .pending,
                    note: draft.note,
                    staffCode: draft.staffCode,
                    customerPaid: draft.customerPaid,
                    createdAt: Date(),
                    updatedAt: Date()
                )
                DatabaseManager.shared.upsertOrder(newOrder)
                consumePendingAppInfo(id: draft.matchedPendingAppInfoId)
                savedNew += 1
            }
        }

        reloadAll()
        BackgroundSyncManager.shared.scheduleNightSync(settings: settings)
        return (savedNew, mergedCount, savedCustomersOnly)
    }

    // MARK: - Analytics for Dashboard

    func orders(on date: Date) -> [Order] {
        let cal = Calendar.current
        return orders.filter { cal.isDate($0.deliveryTime, inSameDayAs: date) }
    }

    func cashierBreakdown(for dayOrders: [Order]) -> [CashierBreakdownItem] {
        let handedOver = dayOrders.filter { $0.status == .handedOver && !$0.cashierName.isEmpty }
        let grouped = Dictionary(grouping: handedOver, by: { $0.cashierId ?? $0.cashierName })
        return grouped.compactMap { _, list in
            guard let first = list.first else { return nil }
            let resolvedName = cashier(forId: first.cashierId)?.name ?? first.cashierName
            return CashierBreakdownItem(
                cashierId: first.cashierId,
                cashierName: resolvedName,
                orderCount: list.count,
                totalAmount: list.reduce(0) { $0 + $1.collectAmount }
            )
        }.sorted { $0.totalAmount > $1.totalAmount }
    }

    /// Tổng hợp thống kê Tuần này / Tháng này / Tháng trước
    func periodAnalytics(for period: AnalyticsPeriod, referenceDate: Date = Date()) -> PeriodAnalyticsSummary {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Tuần bắt đầu từ Thứ 2 (chuẩn Việt Nam)

        let startDate: Date
        let endDate: Date
        switch period {
        case .thisWeek:
            let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: referenceDate)
            startDate = cal.date(from: comps) ?? cal.startOfDay(for: referenceDate)
            endDate = cal.date(byAdding: .day, value: 7, to: startDate) ?? referenceDate
        case .thisMonth:
            let comps = cal.dateComponents([.year, .month], from: referenceDate)
            startDate = cal.date(from: comps) ?? cal.startOfDay(for: referenceDate)
            endDate = cal.date(byAdding: .month, value: 1, to: startDate) ?? referenceDate
        case .lastMonth:
            let thisComps = cal.dateComponents([.year, .month], from: referenceDate)
            let startOfThisMonth = cal.date(from: thisComps) ?? cal.startOfDay(for: referenceDate)
            startDate = cal.date(byAdding: .month, value: -1, to: startOfThisMonth) ?? startOfThisMonth
            endDate = startOfThisMonth
        }

        let df = DateFormatter()
        df.dateFormat = "dd/MM"
        let displayEnd = cal.date(byAdding: .day, value: -1, to: endDate) ?? endDate
        let rangeText = "\(df.string(from: startDate)) – \(df.string(from: displayEnd))"

        let periodOrders = orders.filter { $0.deliveryTime >= startDate && $0.deliveryTime < endDate }
        let activeOrders = periodOrders.filter { $0.status != .cancelled }
        let uniqueDays = Set(activeOrders.map { cal.startOfDay(for: $0.deliveryTime) })

        let deliveryCount = activeOrders.filter { $0.orderType == .delivery }.count
        let storePickupCount = activeOrders.filter { $0.orderType == .storePickup }.count
        let ckStoreCount = activeOrders.filter { $0.paymentMethod == .bankTransferStore && $0.collectAmount == 0 }.count
        let cancelledCount = periodOrders.filter { $0.status == .cancelled }.count

        let totalValue = activeOrders.reduce(0) { $0 + ($1.totalAmount > 0 ? $1.totalAmount : $1.collectAmount) }
        let handedOverAmt = activeOrders.filter { $0.status == .handedOver }.reduce(0) { $0 + $1.collectAmount }
        let pendingAmt = activeOrders.filter { $0.needsCashHandover }.reduce(0) { $0 + $1.collectAmount }
        let owedAmt = activeOrders.filter { $0.isCustomerOwing }.reduce(0) { $0 + $1.customerOwedAmount }

        // Tạo dữ liệu biểu đồ theo ngày (Swift Charts)
        let dailyPoints: [DailyChartPoint] = {
            let groupedByDay = Dictionary(grouping: activeOrders) { cal.startOfDay(for: $0.deliveryTime) }
            let dayFmt = DateFormatter()
            dayFmt.locale = Locale(identifier: "vi_VN")
            dayFmt.dateFormat = period == .thisWeek ? "EEE" : "dd"

            var pts: [DailyChartPoint] = []
            var cursor = startDate
            let maxCursor = period == .thisWeek ? endDate : min(endDate, cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: referenceDate)) ?? endDate)
            let effectiveEnd = period == .lastMonth ? endDate : max(maxCursor, startDate)

            while cursor < effectiveEnd {
                let dayList = groupedByDay[cursor] ?? []
                let amt = dayList.reduce(0) { $0 + $1.collectAmount }
                let rawLabel = dayFmt.string(from: cursor)
                    .replacingOccurrences(of: "Th ", with: "T")
                pts.append(DailyChartPoint(
                    date: cursor,
                    label: rawLabel,
                    orderCount: dayList.count,
                    totalAmount: amt
                ))
                guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = next
            }
            return pts
        }()

        // Phân bổ theo khung ca trong ngày (Sáng / Chiều / Tối)
        let morningCount = activeOrders.filter {
            let h = cal.component(.hour, from: $0.deliveryTime)
            return h >= 5 && h < 12
        }.count
        let afternoonCount = activeOrders.filter {
            let h = cal.component(.hour, from: $0.deliveryTime)
            return h >= 12 && h < 18
        }.count
        let eveningCount = activeOrders.filter {
            let h = cal.component(.hour, from: $0.deliveryTime)
            return h >= 18 || h < 5
        }.count
        let shiftBuckets: [ShiftHourBucket] = [
            ShiftHourBucket(id: "morning", label: "Sáng (6–12h)", orderCount: morningCount, color: .orange),
            ShiftHourBucket(id: "afternoon", label: "Chiều (12–18h)", orderCount: afternoonCount, color: Color(red: 0.0, green: 0.56, blue: 0.31)),
            ShiftHourBucket(id: "evening", label: "Tối (18–23h)", orderCount: eveningCount, color: .indigo)
        ]

        return PeriodAnalyticsSummary(
            period: period,
            dateRangeText: rangeText,
            totalOrders: activeOrders.count,
            deliveryCount: deliveryCount,
            storePickupCount: storePickupCount,
            bankTransferStoreCount: ckStoreCount,
            cancelledCount: cancelledCount,
            activeDaysCount: uniqueDays.count,
            totalOrderValue: totalValue,
            totalHandedOverAmount: handedOverAmt,
            totalPendingAmount: pendingAmt,
            totalOwedAmount: owedAmt,
            cashierBreakdowns: cashierBreakdown(for: activeOrders),
            dailyPoints: dailyPoints,
            shiftBuckets: shiftBuckets
        )
    }

    // MARK: - V6.0: Buồng lái Đi giao (Active Delivery Run & Nearest-Neighbor Optimizer)

    func ensureDeliveryRunIsToday() {
        if !deliveryRun.isToday {
            deliveryRun = DeliveryRunState()
            deliveryRun.save()
        }
    }

    /// Toàn bộ đơn giao hàng hợp lệ trong ngày hôm nay (loại đơn hủy và đơn nhận tại siêu thị)
    var todayDeliverableOrders: [Order] {
        orders(on: Date()).filter { $0.status != .cancelled && $0.orderType == .delivery }
    }

    /// Tổng đơn hợp lệ hôm nay (cho thanh tiến độ mục tiêu ngày)
    var todayActiveOrdersCount: Int {
        orders(on: Date()).filter { $0.status != .cancelled }.count
    }

    /// Số tiền thưởng ước tính hôm nay (nếu shipper bật cấu hình thưởng/đơn trong Cài đặt)
    var todayEstimatedBonusAmount: Int {
        guard settings.estimatedBonusPerOrder > 0 else { return 0 }
        return todayDeliverableOrders.count * settings.estimatedBonusPerOrder
    }

    /// Kiểm tra một đơn có phải khung giao gấp (Siêu tốc / 30 phút) để ưu tiên lên đầu tuyến
    func isUrgentDeliveryOrder(_ order: Order) -> Bool {
        let norm = order.deliverySlot.vietnameseNormalized
        return norm.contains("sieu toc") || norm.contains("30 phut") || norm.contains("gap")
    }

    /// Danh sách đơn đang nằm trong chuyến đi giao hiện tại (giữ đúng thứ tự đã sắp xếp; nếu chưa khởi tạo thì tự lấy các đơn giao hôm nay)
    var activeDeliveryRunOrders: [Order] {
        let lookup = Dictionary(uniqueKeysWithValues: orders.map { ($0.id, $0) })
        if deliveryRun.isToday && !deliveryRun.orderedOrderIds.isEmpty {
            let valid = deliveryRun.orderedOrderIds.compactMap { id -> Order? in
                guard let ord = lookup[id], ord.status != .cancelled else { return nil }
                return ord
            }
            if !valid.isEmpty {
                return valid
            }
        }
        return todayDeliverableOrders.sorted { a, b in
            let aUrg = isUrgentDeliveryOrder(a)
            let bUrg = isUrgentDeliveryOrder(b)
            if aUrg != bUrg { return aUrg }
            return a.deliveryTime < b.deliveryTime
        }
    }

    func isOrderDeliveredInRun(_ orderId: String) -> Bool {
        deliveryRun.isToday && deliveryRun.deliveredOrderIds.contains(orderId)
    }

    /// Khởi tạo hoặc cập nhật chuyến đi giao (hỗ trợ chạy ngay cho các đơn được chọn từ Danh sách đơn hoặc toàn bộ đơn giao hôm nay)
    func startOrSyncDeliveryRun(orderIds: [String]? = nil, from currentLocation: CLLocationCoordinate2D? = nil) {
        ensureDeliveryRunIsToday()
        let lookup = Dictionary(uniqueKeysWithValues: orders.map { ($0.id, $0) })

        if let customIds = orderIds, !customIds.isEmpty {
            let validIds = customIds.filter { id in
                guard let ord = lookup[id] else { return false }
                return ord.status != .cancelled
            }
            deliveryRun.orderedOrderIds = validIds
            deliveryRun.startedAt = deliveryRun.startedAt ?? Date()
            deliveryRun.isGPSOptimized = false
        } else {
            // Đồng bộ thêm các đơn giao mới quét trong hôm nay mà chưa có trong chuyến
            let existingSet = Set(deliveryRun.orderedOrderIds)
            var currentIds = deliveryRun.orderedOrderIds.filter { id in
                guard let ord = lookup[id] else { return false }
                return ord.status != .cancelled
            }
            let todayIds = todayDeliverableOrders
                .sorted { $0.deliveryTime < $1.deliveryTime }
                .map { $0.id }
            for id in todayIds where !existingSet.contains(id) {
                currentIds.append(id)
            }
            deliveryRun.orderedOrderIds = currentIds
            if deliveryRun.startedAt == nil && !currentIds.isEmpty {
                deliveryRun.startedAt = Date()
            }
        }

        if let loc = currentLocation {
            reoptimizeDeliveryRun(from: loc, silent: true)
        } else {
            deliveryRun.save()
        }
    }

    /// Tối ưu hóa lộ trình giao hàng bằng thuật toán Nearest-Neighbor từ vị trí GPS hiện tại:
    /// 1) Giữ nguyên các điểm đã giao xong ở đầu/cuối lịch sử
    /// 2) Ưu tiên đơn giao gấp (Siêu tốc / 30 phút) lên đầu nhóm chưa giao
    /// 3) Sắp xếp các điểm có tọa độ GPS từ gần -> xa nối tiếp nhau
    /// 4) Đưa các điểm chưa có GPS xuống cuối để dễ theo dõi & bổ sung tọa độ
    func reoptimizeDeliveryRun(from startCoord: CLLocationCoordinate2D, silent: Bool = false) {
        ensureDeliveryRunIsToday()
        let currentOrders = activeDeliveryRunOrders
        guard !currentOrders.isEmpty else { return }

        let delivered = currentOrders.filter { deliveryRun.deliveredOrderIds.contains($0.id) }
        let remaining = currentOrders.filter { !deliveryRun.deliveredOrderIds.contains($0.id) }

        func coord(for order: Order) -> CLLocationCoordinate2D? {
            guard let cust = customer(forOrder: order),
                  let lat = cust.latitude,
                  let lng = cust.longitude else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lng)
        }

        func sortNearestNeighbor(_ pool: [Order], start: CLLocationCoordinate2D) -> ([Order], CLLocationCoordinate2D) {
            var withGPS = pool.filter { coord(for: $0) != nil }
            let withoutGPS = pool.filter { coord(for: $0) == nil }
            var ordered: [Order] = []
            var cursor = CLLocation(latitude: start.latitude, longitude: start.longitude)

            while !withGPS.isEmpty {
                var bestIdx = 0
                var bestDist = CLLocationDistance.greatestFiniteMagnitude
                for (idx, ord) in withGPS.enumerated() {
                    if let c = coord(for: ord) {
                        let d = cursor.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
                        if d < bestDist {
                            bestDist = d
                            bestIdx = idx
                        }
                    }
                }
                let picked = withGPS.remove(at: bestIdx)
                ordered.append(picked)
                if let c = coord(for: picked) {
                    cursor = CLLocation(latitude: c.latitude, longitude: c.longitude)
                }
            }
            ordered.append(contentsOf: withoutGPS)
            return (ordered, cursor.coordinate)
        }

        let urgentPool = remaining.filter { isUrgentDeliveryOrder($0) }
        let normalPool = remaining.filter { !isUrgentDeliveryOrder($0) }

        let (sortedUrgent, afterUrgentCoord) = sortNearestNeighbor(urgentPool, start: startCoord)
        let (sortedNormal, _) = sortNearestNeighbor(normalPool, start: afterUrgentCoord)

        let combined = sortedUrgent + sortedNormal + delivered
        deliveryRun.orderedOrderIds = combined.map { $0.id }
        deliveryRun.isGPSOptimized = true
        if deliveryRun.startedAt == nil {
            deliveryRun.startedAt = Date()
        }
        deliveryRun.save()

        if !silent {
            let gpsCount = remaining.filter { coord(for: $0) != nil }.count
            showToast(gpsCount > 0 ? "Đã sắp tuyến tối ưu \(gpsCount) điểm có GPS!" : "Chưa có điểm nào gắn GPS để tối ưu")
        }
    }

    func moveDeliveryRunStops(from source: IndexSet, to destination: Int) {
        ensureDeliveryRunIsToday()
        var ids = activeDeliveryRunOrders.map { $0.id }
        ids.move(fromOffsets: source, toOffset: destination)
        deliveryRun.orderedOrderIds = ids
        deliveryRun.isGPSOptimized = false
        deliveryRun.save()
    }

    func markOrderDeliveredInRun(_ orderId: String, delivered: Bool = true) {
        ensureDeliveryRunIsToday()
        if !deliveryRun.orderedOrderIds.contains(orderId) {
            deliveryRun.orderedOrderIds = activeDeliveryRunOrders.map { $0.id }
            if !deliveryRun.orderedOrderIds.contains(orderId) {
                deliveryRun.orderedOrderIds.append(orderId)
            }
        }
        if delivered {
            deliveryRun.deliveredOrderIds.insert(orderId)
        } else {
            deliveryRun.deliveredOrderIds.remove(orderId)
        }
        if deliveryRun.startedAt == nil {
            deliveryRun.startedAt = Date()
        }
        deliveryRun.save()
    }

    func toggleOrderDeliveredInRun(_ orderId: String) {
        let nowDelivered = !isOrderDeliveredInRun(orderId)
        markOrderDeliveredInRun(orderId, delivered: nowDelivered)
    }

    func toggleOrderInDeliveryRun(_ orderId: String) {
        ensureDeliveryRunIsToday()
        var ids = activeDeliveryRunOrders.map { $0.id }
        if let idx = ids.firstIndex(of: orderId) {
            ids.remove(at: idx)
            deliveryRun.deliveredOrderIds.remove(orderId)
        } else {
            ids.append(orderId)
        }
        deliveryRun.orderedOrderIds = ids
        deliveryRun.save()
    }

    func resetDeliveryRun() {
        deliveryRun = DeliveryRunState()
        deliveryRun.save()
        showToast("Đã làm mới chuyến giao hôm nay")
    }

    // MARK: - V6.0: Máy đếm mệnh giá tiền nộp két

    func updateCashCounter(_ mutate: (inout CashDenominationCounter) -> Void) {
        var copy = cashCounter
        mutate(&copy)
        cashCounter = copy
        copy.save()
    }

    // MARK: - Sync Orchestration (6 bảng, 2 chiều)

    func syncNow(silentIfNotConfigured: Bool = false) async {
        guard settings.isSupabaseConfigured else {
            if !silentIfNotConfigured {
                lastSyncMessage = "Chưa bật Supabase trong Cài đặt."
                showToast("Chưa bật Supabase")
            }
            return
        }
        guard !isSyncing else { return }

        isSyncing = true
        defer { isSyncing = false }

        let summary = await SupabaseSyncService.shared.syncAllPending(settings: settings)
        reloadAll()

        if summary.failedCount == 0 {
            var updated = settings
            updated.lastSyncDate = Date()
            updateSettings(updated)
            let promiseText = summary.syncedPromises > 0 ? ", \(summary.syncedPromises) hẹn/nợ" : ""
            let interestText = summary.syncedInterests > 0 ? ", \(summary.syncedInterests) chào hàng" : ""
            lastSyncMessage = summary.totalSynced > 0
                ? "Đã đồng bộ \(summary.syncedOrders) đơn, \(summary.syncedCustomers) khách, \(summary.syncedCustomerPhotos) ảnh, \(summary.syncedBatches) đợt nộp\(promiseText)\(interestText)."
                : "Dữ liệu đã mới nhất."
            if !silentIfNotConfigured {
                showToast(summary.totalSynced > 0 ? "Đã đồng bộ \(summary.totalSynced) mục" : "Dữ liệu đã mới nhất")
            }
        } else {
            lastSyncMessage = "Đồng bộ \(summary.totalSynced) xong, \(summary.failedCount) lỗi: \(summary.errorMessage ?? "")"
            if !silentIfNotConfigured {
                showToast("\(summary.failedCount) mục lỗi — sẽ tự thử lại")
            }
        }
    }

    func triggerIdleWiFiSyncIfEligible() {
        guard settings.isSupabaseConfigured, pendingSyncCount > 0 else { return }
        if !settings.forceCellularOnly && settings.syncWifiOnly && !BackgroundSyncManager.shared.isOnWiFi {
            return
        }
        Task {
            await syncNow(silentIfNotConfigured: true)
        }
    }
}
