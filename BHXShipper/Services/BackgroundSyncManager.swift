import Foundation
import BackgroundTasks
import Network

final class BackgroundSyncManager {
    static let shared = BackgroundSyncManager()
    static let nightSyncTaskIdentifier = "com.bhxshipper.app.nightsync"

    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.bhxshipper.networkmonitor")
    private(set) var isOnWiFi: Bool = false
    private(set) var isConnected: Bool = false

    private init() {
        startNetworkMonitoring()
    }

    private func startNetworkMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.isConnected = (path.status == .satisfied)
            self?.isOnWiFi = path.usesInterfaceType(.wifi)
        }
        monitor.start(queue: monitorQueue)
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
            if settings.syncWifiOnly && !self.isOnWiFi {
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
