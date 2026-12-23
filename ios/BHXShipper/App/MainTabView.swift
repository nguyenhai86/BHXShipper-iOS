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
        store.orders.filter { $0.needsCashHandover }.count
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

            // Thanh điều hướng kính mờ nổi + nút Chụp AI đồng bộ cùng hàng
            FloatingGlassDock(
                selectedTab: $selectedTab,
                items: dockItems,
                onCaptureTap: {
                    showCaptureSheet = true
                }
            )
            .ignoresSafeArea(.keyboard)

            // Global Toast Banner hiện đại (nổi phía trên, kính mờ sắc nét)
            if let toast = store.toastMessage {
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(BHXTheme.mintHighlight)
                        Text(toast)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.86))
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.28, dampingFraction: 0.8), value: store.toastMessage)
            }
        }
        .sheet(isPresented: $showCaptureSheet) {
            CaptureOrderView()
        }
    }
}
