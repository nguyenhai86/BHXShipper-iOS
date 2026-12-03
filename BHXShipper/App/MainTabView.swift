import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var store: AppStore

    @State private var selectedTab: Int = 0
    @State private var showCaptureSheet: Bool = false
    @State private var showDeepLinkDebtsSheet: Bool = false
    @State private var showDeepLinkPromisesSheet: Bool = false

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

            // Nút tròn tối giản Chụp đơn ở góc dưới phải (chỉ hiện trên Tổng quan & Đơn hàng)
            if selectedTab == 0 || selectedTab == 1 {
                HStack {
                    Spacer()
                    Button {
                        showCaptureSheet = true
                    } label: {
                        Image(systemName: "camera.viewfinder")
                            .font(.title2.weight(.semibold))
                            .frame(width: 56, height: 56)
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .clipShape(Circle())
                            .shadow(color: Color.accentColor.opacity(0.38), radius: 8, y: 4)
                    }
                    .accessibilityLabel("Chụp đơn mới")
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
        .sheet(isPresented: $showDeepLinkDebtsSheet) {
            UnpaidCustomerOrdersSheet()
        }
        .sheet(isPresented: $showDeepLinkPromisesSheet) {
            CustomerPromisesSheet()
        }
        .onChange(of: store.activeDeepLink) { link in
            guard let link = link else { return }
            selectedTab = 0
            switch link {
            case .dashboard:
                break
            case .capture:
                showCaptureSheet = true
            case .debts:
                showDeepLinkDebtsSheet = true
            case .promises:
                showDeepLinkPromisesSheet = true
            }
            store.activeDeepLink = nil
        }
    }
}
