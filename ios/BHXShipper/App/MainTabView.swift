import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject private var store: AppStore

    @State private var selectedTab: Int = 0
    @State private var showCaptureSheet: Bool = false

    init() {
        // Ẩn TabBar mặc định để dùng thanh Floating Glass Dock V6.0 mà vẫn giữ nguyên trạng thái NavigationStack từng tab
        UITabBar.appearance().isHidden = true
    }

    private var pendingHandoverCount: Int {
        store.allPendingHandoverOrders.count
    }

    private var openSalesAttentionCount: Int {
        store.openRestockPromises.count
    }

    private var dockItems: [BHXDockTabItem] {
        [
            BHXDockTabItem(tag: 0, title: "Tổng quan", icon: "chart.pie.fill", badgeCount: store.unpaidCustomerOrders.count),
            BHXDockTabItem(tag: 1, title: "Đơn hàng", icon: "doc.text.fill", badgeCount: pendingHandoverCount),
            BHXDockTabItem(tag: 2, title: "Chào hàng", icon: "megaphone.fill", badgeCount: openSalesAttentionCount),
            BHXDockTabItem(tag: 3, title: "Khách", icon: "person.2.fill", badgeCount: 0),
            BHXDockTabItem(tag: 4, title: "Cài đặt", icon: "gearshape.fill", badgeCount: 0)
        ]
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            BHXAuroraBackground()

            TabView(selection: $selectedTab) {
                DashboardView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(0)

                OrdersListView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(1)

                SalesLeadsView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(2)

                CustomersListView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(3)

                SettingsView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(4)
            }

            // Thanh điều hướng kính mờ lăng kính nổi + nút Chụp AI vòng Hologram
            FloatingGlassDock(
                selectedTab: $selectedTab,
                items: dockItems,
                onCaptureTap: {
                    showCaptureSheet = true
                }
            )
            .ignoresSafeArea(.keyboard)

            // Global Toast Banner tách biệt khỏi AppStore -> 0 redraw 5 tab chính!
            BHXToastOverlayView()
        }
        .sheet(isPresented: $showCaptureSheet) {
            CaptureOrderView()
        }
    }
}

private struct BHXToastOverlayView: View {
    @ObservedObject private var toastCenter = BHXToastCenter.shared
    @Environment(\.bhxVisualVibe) private var vibe

    var body: some View {
        if let toast = toastCenter.message {
            let accent = BHXTheme.accentColor(for: vibe)
            VStack {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(BHXTheme.neonEmerald)
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(red: 0.04, green: 0.08, blue: 0.16).opacity(0.92))
                .overlay(
                    Capsule()
                        .strokeBorder(accent.opacity(0.65), lineWidth: 1.0)
                )
                .clipShape(Capsule())
                .shadow(color: accent.opacity(0.32), radius: 12, y: 4)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                Spacer()
            }
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.spring(response: 0.28, dampingFraction: 0.8), value: toastCenter.message)
            .allowsHitTesting(false)
        }
    }
}
