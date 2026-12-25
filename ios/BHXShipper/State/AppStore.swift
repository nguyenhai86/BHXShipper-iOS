import Foundation
import SwiftUI
import UIKit
import CoreLocation

/// Trung tâm Toast tách biệt hoàn toàn khỏi AppStore -> hiện/ẩn thông báo 0 redraw lại 5 tab chính!
@MainActor
final class BHXToastCenter: ObservableObject {
    static let shared = BHXToastCenter()
    @Published var message: String? = nil
    private var dismissTask: Task<Void, Never>? = nil

    private init() {}

    func show(_ text: String) {
        message = text
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled, let self = self else { return }
            if self.message == text {
                self.message = nil
            }
        }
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
    @Published var isLoadingOlderOrders: Bool = false
    @Published var hasMoreOlderOrdersOnCloud: Bool = true
    @Published var lastSyncMessage: String? = nil

    var autoSyncDebounceTask: Task<Void, Never>? = nil
    var reminderDebounceTask: Task<Void, Never>? = nil
    var lastAutoForegroundSyncAt: Date = .distantPast
    var oldestCloudOrderCursor: Date? = nil
    var loadedHousePhotoCustomerIds: Set<String> = []
    var loadedComplaintsHistoryFromCloud: Bool = false

    // O(1) chỉ mục tra cứu trong bộ nhớ (loại bỏ quét mảng O(N×M) khi cuộn danh sách đơn & khách!)
    private(set) var customersById: [String: Customer] = [:]
    private(set) var customersByPhone: [String: Customer] = [:]
    private(set) var photosByCustomerId: [String: [CustomerPhoto]] = [:]
    private(set) var photosByPhone: [String: [CustomerPhoto]] = [:]
    private(set) var cashiersById: [String: Cashier] = [:]
    private(set) var batchesById: [String: HandoverBatch] = [:]
    private(set) var ordersById: [String: Order] = [:]
    private(set) var ordersByOVCode: [String: Order] = [:]
    private(set) var ordersByCustomerId: [String: [Order]] = [:]
    private(set) var ordersByPhone: [String: [Order]] = [:]
    private(set) var ordersByDayKey: [Int: [Order]] = [:]
    private(set) var allPendingHandoverOrders: [Order] = []
    private(set) var allPendingHandoverAmount: Int = 0
    private(set) var orderSearchIndex: [String: String] = [:]
    private(set) var promisesByOrderId: [String: [CustomerPromise]] = [:]
    private(set) var promisesByCustomerId: [String: [CustomerPromise]] = [:]
    private(set) var promisesByPhone: [String: [CustomerPromise]] = [:]

    /// V6.0: Trạng thái chuyến đi giao trong ngày & máy đếm tờ tiền nộp két (lưu cục bộ)
    @Published var deliveryRun: DeliveryRunState = DeliveryRunState.loadForToday()
    @Published var cashCounter: CashDenominationCounter = CashDenominationCounter.load()

    /// Bộ đệm 48h lưu thông tin từ ảnh App BHX khi người dùng gửi ảnh App TRƯỚC hóa đơn giấy (không tạo đơn)
    @Published var pendingAppInfos: [PendingAppDeliveryInfo] = []
    let pendingAppInfoStorageKey = "bhx_pending_app_delivery_infos_v1"

    private static let legacyCashiersMigratedKey = "bhx_migrated_legacy_cashiers_v4"

    static func dayKey(for date: Date, calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return (comps.year ?? 0) * 10_000 + (comps.month ?? 0) * 100 + (comps.day ?? 0)
    }

    init() {
        loadPendingAppInfos()
        migrateLegacySettingsCashiersIfNeeded()
        reloadAll()
    }

    /// Di chuyển danh sách tên thu ngân cũ trong AppSettings (V3) sang bảng `cashiers` (V4) đúng 1 lần duy nhất
    private func migrateLegacySettingsCashiersIfNeeded() {
        if UserDefaults.standard.bool(forKey: Self.legacyCashiersMigratedKey) {
            return
        }
        defer {
            UserDefaults.standard.set(true, forKey: Self.legacyCashiersMigratedKey)
        }
        guard !settings.savedCashierNames.isEmpty else { return }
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

    private func buildOrderSearchText(for o: Order) -> String {
        let cust: Customer? = {
            if let cid = o.customerId, let c = customersById[cid] { return c }
            if let fk = o.customerPhone?.normalizedVNPhone, !fk.isEmpty, let c = customersByPhone[fk] { return c }
            let h = o.customerPhoneHint.normalizedVNPhone
            if !h.isEmpty, let c = customersByPhone[h] { return c }
            return nil
        }()
        return [
            o.invoiceCode,
            o.deliveryCode,
            o.summary,
            o.cashierName,
            o.customerNameHint,
            o.customerPhoneHint,
            o.customerPhoneLast4,
            o.receiverName,
            o.receiverPhone,
            o.deliveryAddress,
            o.note,
            cust?.name ?? "",
            cust?.phone ?? ""
        ].joined(separator: " ").vietnameseNormalized
    }

    private func rebuildOrderIndexes() {
        let cal = Calendar.current
        var oById: [String: Order] = Dictionary(minimumCapacity: orders.count)
        var oByOV: [String: Order] = Dictionary(minimumCapacity: orders.count)
        var oByCust: [String: [Order]] = [:]
        var oByPhone: [String: [Order]] = [:]
        var oByDay: [Int: [Order]] = [:]
        var oPending: [Order] = []
        var oPendingAmt = 0
        var oSearch: [String: String] = Dictionary(minimumCapacity: orders.count)
        for o in orders {
            oById[o.id] = o
            let normOV = o.invoiceCode.normalizedOVCode
            if !normOV.isEmpty && oByOV[normOV] == nil {
                oByOV[normOV] = o
            }
            if let cid = o.customerId, !cid.isEmpty {
                oByCust[cid, default: []].append(o)
            }
            let p1 = o.customerPhone?.normalizedVNPhone ?? ""
            if !p1.isEmpty {
                oByPhone[p1, default: []].append(o)
            }
            let p2 = o.customerPhoneHint.normalizedVNPhone
            if !p2.isEmpty && p2 != p1 {
                oByPhone[p2, default: []].append(o)
            }
            oByDay[Self.dayKey(for: o.deliveryTime, calendar: cal), default: []].append(o)
            if o.needsCashHandover {
                oPending.append(o)
                oPendingAmt += o.collectAmount
            }
            oSearch[o.id] = buildOrderSearchText(for: o)
        }
        ordersById = oById
        ordersByOVCode = oByOV
        ordersByCustomerId = oByCust
        ordersByPhone = oByPhone
        ordersByDayKey = oByDay
        allPendingHandoverOrders = oPending
        allPendingHandoverAmount = oPendingAmt
        orderSearchIndex = oSearch
    }

    func rebuildPhotoIndexes() {
        var pByCust: [String: [CustomerPhoto]] = [:]
        var pByPhone: [String: [CustomerPhoto]] = [:]
        let sortedPhotos = customerPhotos.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.createdAt < $1.createdAt
        }
        for ph in sortedPhotos {
            pByCust[ph.customerId, default: []].append(ph)
            if let phone = ph.customerPhone?.normalizedVNPhone, !phone.isEmpty {
                pByPhone[phone, default: []].append(ph)
            }
        }
        photosByCustomerId = pByCust
        photosByPhone = pByPhone
    }

    private func rebuildPromiseIndexes() {
        var prByOrd: [String: [CustomerPromise]] = [:]
        var prByCust: [String: [CustomerPromise]] = [:]
        var prByPhone: [String: [CustomerPromise]] = [:]
        let sortedPromises = customerPromises.sorted { a, b in
            if a.isCompleted != b.isCompleted { return !a.isCompleted }
            return a.updatedAt > b.updatedAt
        }
        for pr in sortedPromises {
            if let oid = pr.orderId, !oid.isEmpty {
                prByOrd[oid, default: []].append(pr)
            }
            if let cid = pr.customerId, !cid.isEmpty {
                prByCust[cid, default: []].append(pr)
            }
            if let phone = pr.customerPhone?.normalizedVNPhone, !phone.isEmpty {
                prByPhone[phone, default: []].append(pr)
            }
        }
        promisesByOrderId = prByOrd
        promisesByCustomerId = prByCust
        promisesByPhone = prByPhone
    }

    private func rebuildLookupIndexes() {
        var cById: [String: Customer] = Dictionary(minimumCapacity: customers.count)
        var cByPhone: [String: Customer] = Dictionary(minimumCapacity: customers.count)
        for c in customers {
            cById[c.id] = c
            let p = c.normalizedPhone
            if !p.isEmpty { cByPhone[p] = c }
        }
        customersById = cById
        customersByPhone = cByPhone

        rebuildPhotoIndexes()

        cashiersById = Dictionary(cashiers.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        batchesById = Dictionary(handoverBatches.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })

        rebuildOrderIndexes()
        rebuildPromiseIndexes()
    }

    /// Cập nhật tức thì 1 đơn ngay trong RAM (< 1ms) thay vì đọc lại cả 7 bảng SQLite trên main thread!
    func applyOrderUpdateInMemory(_ updated: Order) {
        if let idx = orders.firstIndex(where: { $0.id == updated.id }) {
            orders[idx] = updated
        } else {
            orders.insert(updated, at: 0)
        }
        rebuildOrderIndexes()
        scheduleDebouncedReminderRefresh()
        scheduleDebouncedAutoPushIfEligible()
    }

    /// Cập nhật tức thì nhiều đơn ngay trong RAM (< 1ms)
    func applyOrderUpdatesInMemory(_ updatedOrders: [Order]) {
        guard !updatedOrders.isEmpty else { return }
        let byId = Dictionary(updatedOrders.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        for idx in orders.indices {
            if let replacement = byId[orders[idx].id] {
                orders[idx] = replacement
            }
        }
        rebuildOrderIndexes()
        scheduleDebouncedReminderRefresh()
        scheduleDebouncedAutoPushIfEligible()
    }

    /// Cập nhật tức thì 1 lời hẹn/nợ hàng ngay trong RAM (< 1ms)
    func applyPromiseUpdateInMemory(_ updated: CustomerPromise) {
        if let idx = customerPromises.firstIndex(where: { $0.id == updated.id }) {
            customerPromises[idx] = updated
        } else {
            customerPromises.insert(updated, at: 0)
        }
        rebuildPromiseIndexes()
        scheduleDebouncedReminderRefresh()
        scheduleDebouncedAutoPushIfEligible()
    }

    func removePromiseInMemory(id: String) {
        customerPromises.removeAll { $0.id == id }
        pendingDeletionCount = DatabaseManager.shared.fetchPendingDeletions().count
        rebuildPromiseIndexes()
        scheduleDebouncedReminderRefresh()
        scheduleDebouncedAutoPushIfEligible()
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
        rebuildLookupIndexes()
        scheduleDebouncedReminderRefresh()
        scheduleDebouncedAutoPushIfEligible()
    }

    private func scheduleDebouncedReminderRefresh() {
        reminderDebounceTask?.cancel()
        reminderDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let self = self else { return }
            self.refreshDebtReminderNotification()
        }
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
        if settings.supabaseUrl != newSettings.supabaseUrl {
            oldestCloudOrderCursor = nil
            hasMoreOlderOrdersOnCloud = true
            loadedHousePhotoCustomerIds.removeAll()
            loadedComplaintsHistoryFromCloud = false
        }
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


    // MARK: - V6.0: Máy đếm mệnh giá tiền nộp két

    func updateCashCounter(_ mutate: (inout CashDenominationCounter) -> Void) {
        var copy = cashCounter
        mutate(&copy)
        cashCounter = copy
        copy.save()
    }

}
