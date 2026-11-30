import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var store: AppStore

    @State private var selectedDate: Date = Date()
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
                VStack(spacing: 14) {
                    quickSearchRow
                    dateRow
                    heroCashCard
                    compactStatsStrip

                    if !cashierBreakdown.isEmpty {
                        cashierSection
                    }

                    if store.settings.isSupabaseConfigured && store.pendingSyncCount > 0 {
                        minimalSyncBanner
                    }

                    dayOrdersSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 90)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("BHX Shipper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await store.syncNow() }
                    } label: {
                        if store.isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: store.settings.isSupabaseConfigured
                                  ? (store.pendingSyncCount > 0 ? "icloud.and.arrow.up" : "checkmark.icloud")
                                  : "internaldrive")
                                .foregroundColor(store.settings.isSupabaseConfigured
                                                 ? (store.pendingSyncCount > 0 ? .orange : .green)
                                                 : .secondary)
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
                    title: "GHÉP ẢNH \(selectedDate.shortDateVN)",
                    allowScopeFilter: true
                )
            }
            .sheet(item: $cashierCollageTarget) { item in
                let cashierOrders = dayOrders.filter { $0.status == .handedOver && $0.cashierName == item.cashierName }
                ReceiptCollageSheet(
                    orders: cashierOrders,
                    title: "THU NGÂN \(item.cashierName)",
                    cashierName: item.cashierName,
                    allowScopeFilter: false
                )
            }
            .sheet(isPresented: $showQuickSearch) {
                QuickSearchView(initialMode: quickSearchMode)
            }
        }
    }

    // MARK: - Minimalist Subviews

    private var quickSearchRow: some View {
        HStack(spacing: 8) {
            Button {
                quickSearchMode = .all
                showQuickSearch = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text("Tìm nhanh mã OV, 4 số cuối, khách...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(10)
            }
            .buttonStyle(.plain)

            Button {
                quickSearchMode = .customers
                showQuickSearch = true
            } label: {
                Image(systemName: "person.text.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 40, height: 38)
                    .background(Color(.secondarySystemGroupedBackground))
                    .foregroundColor(.accentColor)
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)
        }
    }

    private var dateRow: some View {
        HStack(spacing: 8) {
            pillDateButton("Hôm nay", active: Calendar.current.isDateInToday(selectedDate)) {
                selectedDate = Date()
            }
            pillDateButton("Hôm qua", active: Calendar.current.isDateInYesterday(selectedDate)) {
                selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
            }
            Spacer()
            DatePicker("", selection: $selectedDate, displayedComponents: .date)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "vi_VN"))
        }
    }

    private func pillDateButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Color.accentColor : Color(.secondarySystemGroupedBackground))
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var heroCashCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tiền cần nộp / Đưa két")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.white.opacity(0.88))
                Spacer()
                Text("\(pendingDayOrders.count) đơn chờ nộp")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.20))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }

            Text(cashHoldingToday.vndFormatted)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundColor(.white)

            let personalCKPending = pendingDayOrders.filter { $0.paymentMethod == .bankTransferShipper }
            if !personalCKPending.isEmpty {
                let ckTotal = personalCKPending.reduce(0) { $0 + $1.collectAmount }
                Text("Gồm \(personalCKPending.count) đơn CK cá nhân cần đưa két: \(ckTotal.vndFormatted)")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(Color(red: 1.0, green: 0.94, blue: 0.72))
            }

            if cashHoldingAll > cashHoldingToday {
                HStack {
                    Text("Tổng nhiều ngày: \(cashHoldingAll.vndFormatted) (\(allPendingOrders.count) đơn)")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.9))
                    Spacer()
                    Button("Nộp hết") {
                        handoverAllPending = true
                        showHandoverSheet = true
                    }
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.white)
                    .underline()
                }
            }

            HStack(spacing: 10) {
                Button {
                    handoverAllPending = false
                    showHandoverSheet = true
                } label: {
                    Label("Giao thu ngân", systemImage: "banknote")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.white)
                        .foregroundColor(cashHoldingToday > 0 ? .orange : .gray)
                        .cornerRadius(10)
                }
                .disabled(pendingDayOrders.isEmpty)

                Button {
                    showDailyCollageSheet = true
                } label: {
                    Label("Ghép ảnh (\(dayOrders.count))", systemImage: "photo.stack")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.22))
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .disabled(dayOrders.isEmpty)
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: cashHoldingToday > 0
                    ? [Color.orange, Color(red: 0.86, green: 0.36, blue: 0.12)]
                    : [Color(red: 0.0, green: 0.55, blue: 0.30), Color(red: 0.0, green: 0.42, blue: 0.24)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(16)
    }

    private var compactStatsStrip: some View {
        HStack(spacing: 0) {
            metricCell(label: "Tổng đơn", value: "\(dayOrders.count)", color: .primary)
            Divider().frame(height: 28)
            metricCell(label: "Đã nộp", value: compactVND(handedOverToday), color: .green)
            Divider().frame(height: 28)
            metricCell(label: "CK siêu thị", value: "\(bankTransferCount)", color: .blue)
            Divider().frame(height: 28)
            metricCell(label: "Tại ST", value: "\(storePickupCount)", color: .teal)
        }
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }

    private func metricCell(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func compactVND(_ amount: Int) -> String {
        if amount >= 1_000_000 {
            return String(format: "%.1ftr", Double(amount) / 1_000_000.0)
        } else if amount >= 1_000 {
            return "\(amount / 1_000)k"
        }
        return "\(amount)đ"
    }

    private var cashierSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Đã nộp thu ngân")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.secondary)

            VStack(spacing: 0) {
                ForEach(cashierBreakdown) { item in
                    HStack {
                        Text(item.cashierName)
                            .font(.subheadline.weight(.semibold))
                        Text("(\(item.orderCount) đơn)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(item.totalAmount.vndFormatted)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.green)
                        Button {
                            cashierCollageTarget = item
                        } label: {
                            Image(systemName: "photo.stack")
                                .font(.caption)
                                .padding(6)
                                .background(Color.accentColor.opacity(0.12))
                                .foregroundColor(.accentColor)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    if item.id != cashierBreakdown.last?.id {
                        Divider().padding(.leading, 12)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(12)
        }
    }

    private var minimalSyncBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "icloud.and.arrow.up")
                .foregroundColor(.orange)
            Text("\(store.pendingSyncCount) mục chờ đồng bộ Supabase")
                .font(.caption.weight(.medium))
            Spacer()
            Button("Đồng bộ") {
                Task { await store.syncNow() }
            }
            .font(.caption.weight(.bold))
            .disabled(store.isSyncing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(10)
    }

    private var dayOrdersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Đơn trong ngày (\(dayOrders.count))")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.secondary)

            if dayOrders.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "camera.viewfinder")
                        .font(.title)
                        .foregroundColor(.secondary)
                    Text("Chưa có đơn ngày \(selectedDate.shortDateVN)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(12)
            } else {
                VStack(spacing: 8) {
                    ForEach(dayOrders.prefix(15)) { order in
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
