import Foundation
import BackgroundTasks
import Network

final class BackgroundSyncManager: @unchecked Sendable {
    static let shared = BackgroundSyncManager()
    static let nightSyncTaskIdentifier = "com.bhxshipper.app.nightsync"
    static let networkPathChangedNotification = Notification.Name("BHXNetworkPathChangedNotification")

    private let monitor = NWPathMonitor()
    private let cellularMonitor = NWPathMonitor(requiredInterfaceType: .cellular)
    private let monitorQueue = DispatchQueue(label: "com.bhxshipper.networkmonitor")
    private(set) var isOnWiFi: Bool = false
    private(set) var isConnected: Bool = false
    private(set) var hasCellularAvailable: Bool = false

    private init() {
        startNetworkMonitoring()
    }

    private func startNetworkMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let wasConnected = self.isConnected
            let wasWiFi = self.isOnWiFi
            self.isConnected = (path.status == .satisfied)
            self.isOnWiFi = path.usesInterfaceType(.wifi)
            if self.isConnected && (!wasConnected || wasWiFi != self.isOnWiFi) {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: Self.networkPathChangedNotification, object: nil)
                }
            }
        }
        monitor.start(queue: monitorQueue)

        cellularMonitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let wasAvail = self.hasCellularAvailable
            self.hasCellularAvailable = (path.status == .satisfied)
            if self.hasCellularAvailable && !wasAvail {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: Self.networkPathChangedNotification, object: nil)
                }
            }
        }
        cellularMonitor.start(queue: monitorQueue)
    }

    /// Đăng ký BGProcessingTask khi khởi chạy App (gọi trong BHXShipperApp.init)
    func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.nightSyncTaskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleNightSyncTask(processingTask)
        }
    }

    /// Đặt lịch chạy ngầm vào khung giờ khuya (mặc định 23:00 khi có Wi-Fi & mạng)
    func scheduleNightSync(settings: AppSettings) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.nightSyncTaskIdentifier)
        guard settings.isSupabaseConfigured && settings.nightSyncEnabled else { return }

        let request = BGProcessingTaskRequest(identifier: Self.nightSyncTaskIdentifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false

        let calendar = Calendar.current
        let now = Date()
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = settings.nightSyncHour
        components.minute = settings.nightSyncMinute
        components.second = 0

        var targetDate = calendar.date(from: components) ?? now.addingTimeInterval(3600)
        if targetDate <= now {
            targetDate = calendar.date(byAdding: .day, value: 1, to: targetDate) ?? now.addingTimeInterval(3600 * 6)
        }
        request.earliestBeginDate = targetDate

        do {
            try BGTaskScheduler.shared.submit(request)
            print("[BackgroundSync] Scheduled night sync for \(targetDate.shortDateTimeVN)")
        } catch {
            print("[BackgroundSync] Could not schedule night sync: \(error.localizedDescription)")
        }
    }

    private func handleNightSyncTask(_ task: BGProcessingTask) {
        let settings = AppSettings.load()
        // Lên lịch luôn cho đêm tiếp theo
        scheduleNightSync(settings: settings)

        let syncWork = Task {
            if !settings.forceCellularOnly && settings.syncWifiOnly && !self.isOnWiFi {
                task.setTaskCompleted(success: true)
                return
            }
            let summary = await SupabaseSyncService.shared.syncAllPending(settings: settings)
            var updatedSettings = settings
            if summary.failedCount == 0 {
                updatedSettings.lastSyncDate = Date()
                updatedSettings.save()
            }
            task.setTaskCompleted(success: summary.failedCount == 0)
        }

        task.expirationHandler = {
            syncWork.cancel()
            task.setTaskCompleted(success: false)
        }
    }
}
