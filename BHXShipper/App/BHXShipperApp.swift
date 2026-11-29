import SwiftUI

@main
struct BHXShipperApp: App {
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Đăng ký BGProcessingTask để đồng bộ Cloud chạy ngầm vào ban khuya
        BackgroundSyncManager.shared.registerBackgroundTasks()
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: "vi_VN"))
                .onChange(of: scenePhase) { newPhase in
                    switch newPhase {
                    case .active:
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
