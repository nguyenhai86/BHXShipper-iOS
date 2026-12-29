import SwiftUI

@main
struct BHXShipperApp: App {
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Ghi nhật ký lỗi toàn hệ thống (bao gồm cả Crash / UncaughtException)
        AppErrorLogger.shared.installGlobalExceptionHandler()
        // Đăng ký BGProcessingTask để đồng bộ Cloud chạy ngầm vào ban khuya
        BackgroundSyncManager.shared.registerBackgroundTasks()
        // Đăng ký delegate thông báo nhắc thu tiền khách chưa trả
        DebtReminderNotificationService.shared.configureDelegate()
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: "vi_VN"))
                .environment(\.bhxVisualVibe, store.settings.visualVibe)
                .environment(\.bhxLiteMode, store.settings.liteModeEnabled)
                .preferredColorScheme(store.settings.visualVibe.isDark ? .dark : .light)
                .tint(BHXTheme.accentColor(for: store.settings.visualVibe))
                .onChange(of: scenePhase) { newPhase in
                    switch newPhase {
                    case .active:
                        store.refreshDebtReminderNotification()
                        store.triggerIdleWiFiSyncIfEligible()
                    case .background:
                        BackgroundSyncManager.shared.scheduleNightSync(settings: store.settings)
                    default:
                        break
                    }
                }
        }
    }
}
