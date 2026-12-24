import Foundation
import SwiftUI
import UIKit
import CoreLocation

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

    var autoSyncDebounceTask: Task<Void, Never>? = nil
    var lastAutoForegroundSyncAt: Date = .distantPast

    /// V6.0: Trạng thái chuyến đi giao trong ngày & máy đếm tờ tiền nộp két (lưu cục bộ)
    @Published var deliveryRun: DeliveryRunState = DeliveryRunState.loadForToday()
    @Published var cashCounter: CashDenominationCounter = CashDenominationCounter.load()

    /// Bộ đệm 48h lưu thông tin từ ảnh App BHX khi người dùng gửi ảnh App TRƯỚC hóa đơn giấy (không tạo đơn)
    @Published var pendingAppInfos: [PendingAppDeliveryInfo] = []
    let pendingAppInfoStorageKey = "bhx_pending_app_delivery_infos_v1"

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
        scheduleDebouncedAutoPushIfEligible()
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


    // MARK: - V6.0: Máy đếm mệnh giá tiền nộp két

    func updateCashCounter(_ mutate: (inout CashDenominationCounter) -> Void) {
        var copy = cashCounter
        mutate(&copy)
        cashCounter = copy
        copy.save()
    }

}
