import SwiftUI

@main
struct BHXShipperApp: App {
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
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
                .onOpenURL { url in
                    store.handleDeepLink(url)
                }
                .onChange(of: scenePhase) { newPhase in
                    switch newPhase {
                    case .active:
                        store.refreshDebtReminderNotification()
                        store.refreshWidgetSnapshot()
                        store.triggerIdleWiFiSyncIfEligible()
                    case .background:
                        store.refreshWidgetSnapshot()
                        BackgroundSyncManager.shared.scheduleNightSync(settings: store.settings)
                    default:
                        break
                    }
                }
        }
    }
}
