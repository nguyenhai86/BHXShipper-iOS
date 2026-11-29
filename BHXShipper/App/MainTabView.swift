import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var store: AppStore

    @State private var selectedTab: Int = 0
    @State private var showCaptureSheet: Bool = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                DashboardView()
                    .tabItem {
                        Label("Tổng quan", systemImage: "chart.pie.fill")
                    }
                    .tag(0)

                OrdersListView()
                    .tabItem {
                        Label("Đơn hàng", systemImage: "doc.text.fill")
                    }
                    .tag(1)

                CustomersListView()
                    .tabItem {
                        Label("Khách hàng", systemImage: "person.2.fill")
                    }
                    .tag(2)

                SettingsView()
                    .tabItem {
                        Label("Cài đặt", systemImage: "gearshape.fill")
                    }
                    .tag(3)
            }

            // Chỉ hiện nút nổi Chụp đơn trên Tab Tổng quan & Đơn hàng (ẩn ở Cài đặt & Khách hàng để không che giao diện)
            if selectedTab == 0 || selectedTab == 1 {
                HStack {
                    Spacer()
                    Button {
                        showCaptureSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "camera.viewfinder")
                                .font(.title3.weight(.bold))
                            Text("Chụp đơn")
                                .font(.subheadline.weight(.bold))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 13)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .shadow(color: Color.accentColor.opacity(0.45), radius: 8, y: 4)
                    }
                    .padding(.trailing, 18)
                    .padding(.bottom, 74)
                }
                .ignoresSafeArea(.keyboard)
            }

            // Global Toast Banner
            if let toast = store.toastMessage {
                VStack {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.82))
                        .clipShape(Capsule())
                        .shadow(radius: 6)
                        .padding(.top, 12)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
            }
        }
        .sheet(isPresented: $showCaptureSheet) {
            CaptureOrderView()
        }
    }
}
