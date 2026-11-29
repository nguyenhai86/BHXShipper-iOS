import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var store: AppStore

    @State private var selectedDate: Date = Date()
    @State private var showDatePicker = false
    @State private var showHandoverSheet = false
    @State private var handoverAllPending = false
    @State private var showDailyCollageSheet = false
    @State private var showQuickSearch = false
    @State private var quickSearchMode: QuickSearchMode = .all
    @State private var cashierCollageTarget: CashierBreakdownItem? = nil

    private var dayOrders: [Order] {
        store.orders(on: selectedDate)
    }

    private var pendingDayOrders: [Order] {
        dayOrders.filter { $0.needsCashHandover }
    }

    private var allPendingOrders: [Order] {
        store.orders.filter { $0.needsCashHandover }
    }

    private var cashHoldingToday: Int {
        pendingDayOrders.reduce(0) { $0 + $1.collectAmount }
    }

    private var cashHoldingAll: Int {
        allPendingOrders.reduce(0) { $0 + $1.collectAmount }
    }

    private var handedOverToday: Int {
        dayOrders.filter { $0.status == .handedOver }.reduce(0) { $0 + $1.collectAmount }
    }

    private var bankTransferCount: Int {
        dayOrders.filter { $0.status == .paidOnline }.count
    }

    private var storePickupCount: Int {
        dayOrders.filter { $0.orderType == .storePickup }.count
    }

    private var cashierBreakdown: [CashierBreakdownItem] {
        store.cashierBreakdown(for: dayOrders)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    quickSearchLauncherBar
                    dateSelectorBar
                    cashHoldingCard
                    dailyCollageActionCard
                    statsGrid
                    cashierBreakdownSection
                    cloudSyncStatusCard
                    recentOrdersSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("BHX Shipper")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        quickSearchMode = .all
                        showQuickSearch = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await store.syncNow() }
                    } label: {
                        if store.isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: store.pendingSyncCount > 0 ? "icloud.and.arrow.up" : "checkmark.icloud")
                                .foregroundColor(store.pendingSyncCount > 0 ? .orange : .green)
                        }
                    }
                }
            }
            .sheet(isPresented: $showHandoverSheet) {
                let target = handoverAllPending ? allPendingOrders : pendingDayOrders
                CashierHandoverSheet(ordersToHandover: target)
            }
            .sheet(isPresented: $showDailyCollageSheet) {
                ReceiptCollageSheet(
                    orders: dayOrders,
                    title: "TỔNG HỢP HÓA ĐƠN BHX — \(selectedDate.shortDateVN)",
                    subtitle: "Tổng hợp cuối ngày • \(dayOrders.count) đơn",
                    allowScopeFilter: true
                )
            }
            .sheet(item: $cashierCollageTarget) { item in
                let cashierOrders = dayOrders.filter { $0.status == .handedOver && $0.cashierName == item.cashierName }
                ReceiptCollageSheet(
                    orders: cashierOrders,
                    title: "BÀN GIAO THU NGÂN — \(selectedDate.shortDateVN)",
                    cashierName: item.cashierName,
                    allowScopeFilter: false
                )
            }
            .sheet(isPresented: $showQuickSearch) {
                QuickSearchView(initialMode: quickSearchMode)
            }
        }
    }

    // MARK: - Subviews

    private var quickSearchLauncherBar: some View {
        HStack(spacing: 10) {
            Button {
                quickSearchMode = .all
                showQuickSearch = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.accentColor)
                    Text("Tìm nhanh đơn, mã OV, 4 số cuối...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(12)
            }
            .buttonStyle(.plain)

            Button {
                quickSearchMode = .customers
                showQuickSearch = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "person.text.rectangle.fill")
                    Text("Khách")
                        .font(.caption.weight(.bold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.accentColor.opacity(0.14))
                .foregroundColor(.accentColor)
                .cornerRadius(12)
            }
            .buttonStyle(.plain)
        }
    }

    private var dailyCollageActionCard: some View {
        Button {
            showDailyCollageSheet = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.title2)
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.accentColor)
                    .cornerRadius(10)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Ghép ảnh hóa đơn cuối ngày (\(dayOrders.count) đơn)")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.primary)
                    Text("Ghép gọn ảnh hóa đơn, đánh số 1, 2, 3... & tải 1 click")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(14)
        }
        .buttonStyle(.plain)
        .disabled(dayOrders.isEmpty)
        .opacity(dayOrders.isEmpty ? 0.55 : 1.0)
    }

    private var dateSelectorBar: some View {
        HStack(spacing: 8) {
            quickDateButton("Hôm nay", isSelected: Calendar.current.isDateInToday(selectedDate)) {
                selectedDate = Date()
            }
            quickDateButton("Hôm qua", isSelected: Calendar.current.isDateInYesterday(selectedDate)) {
                selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
            }
            Spacer()
            DatePicker("", selection: $selectedDate, displayedComponents: .date)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "vi_VN"))
        }
    }

    private func quickDateButton(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? Color.accentColor : Color(.secondarySystemGroupedBackground))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var cashHoldingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Tiền mặt đang cầm (\(selectedDate.shortDateVN))", systemImage: "banknote.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white.opacity(0.92))
                Spacer()
                Text("\(pendingDayOrders.count) đơn chờ nộp")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.22))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }

            Text(cashHoldingToday.vndFormatted)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundColor(.white)

            if cashHoldingAll > cashHoldingToday {
                Text("Tổng cộng tất cả các ngày chưa nộp: \(cashHoldingAll.vndFormatted) (\(allPendingOrders.count) đơn)")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.9))
            }

            HStack(spacing: 10) {
                Button {
                    handoverAllPending = false
                    showHandoverSheet = true
                } label: {
                    Label("Giao thu ngân hôm nay", systemImage: "person.badge.clock.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.white)
                        .foregroundColor(cashHoldingToday > 0 ? .orange : .gray)
                        .cornerRadius(10)
                }
                .disabled(pendingDayOrders.isEmpty)

                if cashHoldingAll > cashHoldingToday {
                    Button {
                        handoverAllPending = true
                        showHandoverSheet = true
                    } label: {
                        Text("Nộp tất cả")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.24))
                            .foregroundColor(.white)
                            .cornerRadius(10)
                    }
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: cashHoldingToday > 0
                    ? [Color.orange, Color(red: 0.88, green: 0.36, blue: 0.10)]
                    : [Color(red: 0.0, green: 0.55, blue: 0.30), Color(red: 0.0, green: 0.42, blue: 0.24)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
    }

    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            statTile(
                title: "Tổng đơn ngày",
                value: "\(dayOrders.count)",
                subtitle: "Giao: \(dayOrders.filter { $0.orderType == .delivery }.count) • ST: \(storePickupCount)",
                icon: "doc.text.fill",
                color: .accentColor
            )
            statTile(
                title: "Đã giao thu ngân",
                value: handedOverToday.vndFormatted,
                subtitle: "\(dayOrders.filter { $0.status == .handedOver }.count) đơn đã nộp",
                icon: "checkmark.seal.fill",
                color: .green
            )
            statTile(
                title: "Chuyển khoản",
                value: "\(bankTransferCount) đơn",
                subtitle: "Không thu tiền mặt",
                icon: "creditcard.fill",
                color: .blue
            )
            statTile(
                title: "Nhận tại siêu thị",
                value: "\(storePickupCount) đơn",
                subtitle: "Chỉ lưu vết đối chiếu",
                icon: "building.2.fill",
                color: .teal
            )
        }
    }

    private func statTile(title: String, value: String, subtitle: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
            }
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private var cashierBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Đã giao tiền theo thu ngân")
                .font(.headline)

            if cashierBreakdown.isEmpty {
                Text("Chưa có lượt giao tiền cho thu ngân trong ngày \(selectedDate.shortDateVN).")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(12)
            } else {
                VStack(spacing: 0) {
                    ForEach(cashierBreakdown) { item in
                        HStack {
                            Image(systemName: "person.circle.fill")
                                .font(.title2)
                                .foregroundColor(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.cashierName)
                                    .font(.subheadline.weight(.semibold))
                                Text("\(item.orderCount) đơn hàng")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(item.totalAmount.vndFormatted)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(.green)
                                Button {
                                    cashierCollageTarget = item
                                } label: {
                                    Label("Ghép ảnh", systemImage: "photo.stack")
                                        .font(.caption2.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        .padding(12)
                        if item.id != cashierBreakdown.last?.id {
                            Divider().padding(.leading, 48)
                        }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(12)
            }
        }
    }

    private var cloudSyncStatusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: store.settings.isSupabaseConfigured ? "icloud.fill" : "internaldrive.fill")
                .font(.title2)
                .foregroundColor(store.settings.isSupabaseConfigured ? .blue : .gray)

            VStack(alignment: .leading, spacing: 3) {
                if store.settings.isSupabaseConfigured {
                    Text(store.pendingSyncCount > 0
                         ? "Còn \(store.pendingSyncCount) mục chờ đẩy lên Supabase"
                         : "Đã đồng bộ tất cả lên Supabase")
                        .font(.subheadline.weight(.semibold))
                    Text(store.settings.nightSyncEnabled
                         ? String(format: "Tự đồng bộ chạy ngầm lúc %02d:%02d", store.settings.nightSyncHour, store.settings.nightSyncMinute)
                         : "Đồng bộ thủ công / khi rảnh")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Text("Đang lưu cục bộ siêu nhanh trên iPhone")
                        .font(.subheadline.weight(.semibold))
                    Text("Bạn có thể bật đồng bộ Supabase sau trong tab Cài đặt.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            if store.settings.isSupabaseConfigured {
                Button("Đồng bộ") {
                    Task { await store.syncNow() }
                }
                .font(.caption.weight(.bold))
                .buttonStyle(.borderedProminent)
                .disabled(store.isSyncing)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }

    private var recentOrdersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Đơn trong ngày (\(dayOrders.count))")
                    .font(.headline)
                Spacer()
            }

            if dayOrders.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "camera.viewfinder")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("Chưa có đơn nào trong ngày \(selectedDate.shortDateVN)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text("Bấm nút Chụp đơn ở thanh dưới để chụp hóa đơn hoặc nhập ảnh app giao hàng.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(12)
            } else {
                VStack(spacing: 10) {
                    ForEach(dayOrders.prefix(10)) { order in
                        NavigationLink {
                            OrderDetailView(orderId: order.id)
                        } label: {
                            OrderRowCard(order: order, linkedCustomer: store.customer(forId: order.customerId))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
