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
            VStack {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(BHXTheme.emerald)
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .strokeBorder(vibe.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.06), lineWidth: 0.7)
                )
                .clipShape(Capsule())
                .shadow(color: Color.black.opacity(vibe.isDark ? 0.28 : 0.08), radius: 14, y: 5)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                Spacer()
            }
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: toastCenter.message)
            .allowsHitTesting(false)
        }
    }
}
