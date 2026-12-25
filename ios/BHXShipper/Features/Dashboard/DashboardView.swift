import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedDate: Date = Date()
    @State private var lastActiveDayStart: Date = Calendar.current.startOfDay(for: Date())
    @State private var showHandoverSheet = false
    @State private var handoverAllPending = false
    @State private var showDailyCollageSheet = false
    @State private var showQuickSearch = false
    @State private var quickSearchMode: QuickSearchMode = .all
    @State private var cashierCollageTarget: CashierBreakdownItem? = nil
    @State private var previewBatchCollage: (image: UIImage, title: String)? = nil
    @State private var showUnpaidDebtSheet = false
    @State private var showPromisesSheet = false
    @State private var showCashReconcileSheet = false
    @State private var cashReconcileInitialMode: CashReconcileMode = .overview
    @State private var showPeriodAnalyticsSheet = false
    @State private var showDeliveryCockpit = false
    @State private var deliveryCockpitInitialTab: DeliveryCockpitTab = .cockpit
    @State private var expandedCashierGroupIds: Set<String> = []
    @State private var showDistanceComplaintsSheet = false

    private var dayOrders: [Order] {
        store.orders(on: selectedDate)
    }

    private var collageEligibleDayOrders: [Order] {
        dayOrders.filter { $0.status != .cancelled }
    }

    private var dayBatches: [HandoverBatch] {
        store.batches(on: selectedDate)
    }

    private var pendingDayOrders: [Order] {
        dayOrders.filter { $0.needsCashHandover }
    }

    private var allPendingOrders: [Order] {
        store.allPendingHandoverOrders
    }

    private var cashHoldingToday: Int {
        pendingDayOrders.reduce(0) { $0 + $1.collectAmount }
    }

    private var cashHoldingAll: Int {
        store.allPendingHandoverAmount
    }

    private var handedOverToday: Int {
        dayOrders.filter { $0.status == .handedOver }.reduce(0) { $0 + $1.collectAmount }
    }

    private var activeDayOrders: [Order] {
        dayOrders.filter { $0.status != .cancelled }
    }

    private var cancelledDayCount: Int {
        dayOrders.filter { $0.status == .cancelled }.count
    }

    private var bankTransferCount: Int {
        activeDayOrders.filter {
            $0.status == .paidOnline || ($0.paymentMethod == .bankTransferStore && $0.collectAmount == 0)
        }.count
    }

    private var storePickupCount: Int {
        activeDayOrders.filter { $0.orderType == .storePickup }.count
    }

    private var cashierBreakdown: [CashierBreakdownItem] {
        store.cashierBreakdown(for: dayOrders)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 13) {
                    shiftHeaderBar
                    quickSearchRow
                    dateRow
                    heroCashCard
                    deliveryMissionCard

                    if Calendar.current.isDateInToday(selectedDate) && store.settings.dailyOrderGoal > 0 {
                        dailyGoalStripCard
                    }

                    if store.unresolvedDistanceComplaintCount > 0 {
                        distanceComplaintsShortcutCard
                    }

                    if !store.unpaidCustomerOrders.isEmpty {
                        unpaidCustomerDebtCard
                    }

                    if !store.openPromises.isEmpty {
                        openPromisesCard
                    }

                    compactStatsStrip

                    if !dayBatches.isEmpty {
                        handoverBatchesSection
                    } else if !cashierBreakdown.isEmpty {
                        cashierSection
                    }

                    dayOrdersSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 108)
            }
            .bhxAuroraScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: $showDeliveryCockpit) {
                DeliveryCockpitView(initialTab: deliveryCockpitInitialTab)
            }
            .sheet(isPresented: $showDistanceComplaintsSheet) {
                NavigationStack {
                    DistanceComplaintsView(isSheet: true)
                }
            }
            .sheet(isPresented: $showCashReconcileSheet) {
                CashReconciliationSheet(
                    initialMode: cashReconcileInitialMode,
                    onOpenDebts: {
                        showUnpaidDebtSheet = true
                    },
                    onOpenPromises: {
                        showPromisesSheet = true
                    },
                    onHandoverAll: {
                        handoverAllPending = true
                        showHandoverSheet = true
                    }
                )
            }
            .sheet(isPresented: $showPeriodAnalyticsSheet) {
                PeriodAnalyticsSheet()
            }
            .sheet(isPresented: $showHandoverSheet) {
                let target = handoverAllPending ? allPendingOrders : pendingDayOrders
                CashierHandoverSheet(ordersToHandover: target)
            }
            .sheet(isPresented: $showDailyCollageSheet) {
                ReceiptCollageSheet(
                    orders: collageEligibleDayOrders,
                    title: "GHÉP ẢNH \(selectedDate.shortDateVN)",
                    allowScopeFilter: true
                )
            }
            .sheet(item: $cashierCollageTarget) { item in
                let cashierOrders = dayOrders.filter {
                    $0.status == .handedOver &&
                    (item.cashierId != nil ? $0.cashierId == item.cashierId : $0.cashierName == item.cashierName)
                }
                ReceiptCollageSheet(
                    orders: cashierOrders,
                    title: item.cashierName,
                    cashierName: item.cashierName,
                    allowScopeFilter: false
                )
            }
            .sheet(isPresented: $showQuickSearch) {
                QuickSearchView(initialMode: quickSearchMode)
            }
            .sheet(isPresented: $showUnpaidDebtSheet) {
                UnpaidCustomerOrdersSheet()
            }
            .sheet(isPresented: $showPromisesSheet) {
                CustomerPromisesSheet()
            }
            .sheet(isPresented: Binding(
                get: { previewBatchCollage != nil },
                set: { if !$0 { previewBatchCollage = nil } }
            )) {
                if let item = previewBatchCollage {
                    ZoomableImageView(image: item.image, title: item.title)
                }
            }
            .onAppear {
                refreshSelectedDateIfNewDay()
                store.ensureDeliveryRunIsToday()
            }
            .onChange(of: scenePhase) { newPhase in
                if newPhase == .active {
                    refreshSelectedDateIfNewDay()
                    store.ensureDeliveryRunIsToday()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                refreshSelectedDateIfNewDay()
                store.ensureDeliveryRunIsToday()
            }
        }
    }

    private func refreshSelectedDateIfNewDay() {
        let todayStart = Calendar.current.startOfDay(for: Date())
        if !Calendar.current.isDate(lastActiveDayStart, inSameDayAs: todayStart) {
            lastActiveDayStart = todayStart
            selectedDate = Date()
        }
    }

    // MARK: - Subviews

    private var shiftHeaderBar: some View {
        let vibe = store.settings.visualVibe
        let accent = BHXTheme.accentColor(for: vibe)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: BHXTheme.shiftIconName)
                        .font(.caption.weight(.bold))
                        .foregroundColor(BHXTheme.neonAmber)
                    Text(BHXTheme.shiftGreeting)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    if store.settings.forceCellularOnly {
                        Text("4G")
                            .font(.system(size: 9, weight: .heavy))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(BHXTheme.neonEmerald.opacity(0.18))
                            .foregroundColor(vibe.isDark ? BHXTheme.neonEmerald : BHXTheme.deepEmerald)
                            .clipShape(Capsule())
                    }
                }
                Text("BHX Shipper")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(BHXTheme.titleGradient(for: vibe))
            }

            Spacer()

            HStack(spacing: 7) {
                // Nút đổi giao diện Hyper-Aurora V8 1 chạm (Cyber -> Hyper -> Pha Lê)
                Button {
                    BHXHaptic.light()
                    var nextSettings = store.settings
                    nextSettings.visualVibe = vibe.next
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                        store.updateSettings(nextSettings)
                    }
                    store.showToast("Giao diện: \(nextSettings.visualVibe.displayName)")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: vibe.iconName)
                            .font(.caption.weight(.bold))
                        Text(vibe.shortLabel)
                            .font(.caption2.weight(.heavy))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .foregroundColor(accent)
                    .bhxModernCard(cornerRadius: 19)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đổi phong cách giao diện")

                // Nút 1 chạm bật/tắt Chế độ Siêu Nhẹ (tiết kiệm pin tối đa khi đi giao cả ngày)
                Button {
                    BHXHaptic.light()
                    var nextSettings = store.settings
                    nextSettings.liteModeEnabled.toggle()
                    store.updateSettings(nextSettings)
                    store.showToast(nextSettings.liteModeEnabled ? "Đã bật Chế độ Siêu Nhẹ (tiết kiệm pin)" : "Đã tắt Siêu Nhẹ — bật hiệu ứng Cực Quang")
                } label: {
                    Image(systemName: store.settings.liteModeEnabled ? "bolt.batteryblock.fill" : "bolt.batteryblock")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .foregroundColor(store.settings.liteModeEnabled ? BHXTheme.neonEmerald : .secondary)
                        .bhxModernCard(cornerRadius: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bật/tắt Chế độ Siêu Nhẹ")

                Button {
                    BHXHaptic.light()
                    deliveryCockpitInitialTab = .map
                    showDeliveryCockpit = true
                } label: {
                    Image(systemName: "map.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .foregroundColor(BHXTheme.neonCyan)
                        .bhxModernCard(cornerRadius: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bản đồ địa bàn")

                Button {
                    BHXHaptic.light()
                    showPeriodAnalyticsSheet = true
                } label: {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .foregroundColor(BHXTheme.neonEmerald)
                        .bhxModernCard(cornerRadius: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thống kê biểu đồ")
            }
        }
        .padding(.top, 2)
    }

    private var quickSearchRow: some View {
        HStack(spacing: 8) {
            Button {
                quickSearchMode = .all
                showQuickSearch = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(BHXTheme.accentColor(for: store.settings.visualVibe))
                    Text("Tìm tên, SĐT, mã OV...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .bhxModernCard(cornerRadius: 13)
            }
            .buttonStyle(.plain)

            Button {
                showPromisesSheet = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "shippingbox.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 42, height: 40)
                        .foregroundColor(store.openPromises.isEmpty ? .indigo : .purple)
                        .bhxModernCard(cornerRadius: 13)
                    if !store.openPromises.isEmpty {
                        Text("\(store.openPromises.count)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Color.purple)
                            .clipShape(Capsule())
                            .offset(x: 4, y: -4)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hẹn & Nợ hàng")

            Button {
                quickSearchMode = .customers
                showQuickSearch = true
            } label: {
                Image(systemName: "person.text.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 42, height: 40)
                    .foregroundColor(BHXTheme.neonEmerald)
                    .bhxModernCard(cornerRadius: 13)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tìm khách hàng")
        }
    }

    private var dateRow: some View {
        HStack(spacing: 8) {
            pillDateButton("Hôm nay", active: Calendar.current.isDateInToday(selectedDate)) {
                BHXHaptic.light()
                selectedDate = Date()
            }
            pillDateButton("Hôm qua", active: Calendar.current.isDateInYesterday(selectedDate)) {
                BHXHaptic.light()
                selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
            }
            Spacer()
            DatePicker("", selection: $selectedDate, displayedComponents: .date)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "vi_VN"))
        }
    }

    private func pillDateButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        let accent = BHXTheme.accentColor(for: store.settings.visualVibe)
        return Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(
                    active
                        ? AnyShapeStyle(BHXTheme.captureOrbGradient(for: store.settings.visualVibe))
                        : AnyShapeStyle(Color.clear)
                )
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(active ? Color.white.opacity(0.35) : Color.primary.opacity(0.14), lineWidth: 0.9)
                )
                .shadow(color: active ? accent.opacity(0.40) : .clear, radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    private var heroCashCard: some View {
        let totalShiftCash = cashHoldingToday + handedOverToday
        let handoverRatio: Double = totalShiftCash > 0 ? min(1.0, Double(handedOverToday) / Double(totalShiftCash)) : 1.0
        let rec = store.shiftCashReconciliation

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: cashHoldingToday > 0 ? "banknote.fill" : "checkmark.seal.fill")
                    Text(cashHoldingToday > 0 ? "Tiền cần nộp shop" : "Đã nộp đủ hôm nay")
                }
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white.opacity(0.94))

                Spacer()

                Button {
                    BHXHaptic.light()
                    cashReconcileInitialMode = .overview
                    showCashReconcileSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "equal.circle.fill")
                        Text("Đối soát")
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.22))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Text("\(pendingDayOrders.count) đơn")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.22))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }

            Text(cashHoldingToday.vndFormatted)
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)

            // Thanh tiến độ nộp tiền ca hiện tại
            if totalShiftCash > 0 {
                VStack(spacing: 4) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.22))
                            Capsule().fill(Color.white)
                                .frame(width: max(6, geo.size.width * handoverRatio))
                        }
                    }
                    .frame(height: 5)

                    HStack {
                        Text("Đã nộp: \(handedOverToday.vndFormatted)")
                        Spacer()
                        Text("\(Int((handoverRatio * 100).rounded()))%")
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(0.88))
                }
            }

            // Dải tách 3 nguồn tiền nhỏ gọn bên trong thẻ Hero
            if rec.totalPendingToShop > 0 {
                HStack(spacing: 6) {
                    heroMiniPill(icon: "banknote", text: "TM \(compactVND(rec.cashInPocketExpected))")
                    if rec.personalBankExpected > 0 {
                        heroMiniPill(icon: "building.columns", text: "CK \(compactVND(rec.personalBankExpected))")
                    }
                    if rec.unpaidInsidePending > 0 {
                        heroMiniPill(icon: "exclamationmark.circle", text: "Nợ \(compactVND(rec.unpaidInsidePending))")
                    }
                    Spacer(minLength: 0)
                }
            }

            if cashHoldingAll > cashHoldingToday {
                HStack {
                    Text("Gồm đơn cũ: \(cashHoldingAll.vndFormatted) (\(allPendingOrders.count))")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundColor(.white.opacity(0.95))
                    Spacer()
                    Button("Nộp hết") {
                        handoverAllPending = true
                        showHandoverSheet = true
                    }
                    .font(.caption2.weight(.heavy))
                    .foregroundColor(.white)
                    .underline()
                }
            }

            HStack(spacing: 8) {
                Button {
                    BHXHaptic.medium()
                    handoverAllPending = false
                    showHandoverSheet = true
                } label: {
                    Label("Nộp tiền", systemImage: "banknote.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.white)
                        .foregroundColor(cashHoldingToday > 0 ? BHXTheme.deepAmber : .gray)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(pendingDayOrders.isEmpty)

                Button {
                    BHXHaptic.light()
                    cashReconcileInitialMode = .cashCounter
                    showCashReconcileSheet = true
                } label: {
                    Label("Đếm tiền", systemImage: "square.grid.3x3.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.22))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    showDailyCollageSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.stack")
                        Text("\(collageEligibleDayOrders.count)")
                            .monospacedDigit()
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(width: 68)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.22))
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(collageEligibleDayOrders.isEmpty)
                .accessibilityLabel("Ghép ảnh tổng hợp")
            }
        }
        .padding(16)
        .background(BHXTheme.heroGradient(for: store.settings.visualVibe, pendingCash: cashHoldingToday > 0))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .bhxHoloBorder(cornerRadius: 20, lineWidth: 1.8)
        .shadow(
            color: (cashHoldingToday > 0 ? BHXTheme.neonAmber : BHXTheme.accentColor(for: store.settings.visualVibe)).opacity(0.36),
            radius: 16,
            y: 7
        )
    }

    private func heroMiniPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(.system(size: 11, weight: .bold))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.18))
        .foregroundColor(.white)
        .clipShape(Capsule())
    }

    private var distanceComplaintsShortcutCard: some View {
        let pending = store.distanceComplaintOrders.filter { !$0.distanceComplaintResolved }
        let totalMissingKm = pending.compactMap { $0.distanceGapKm }.filter { $0 > 0 }.reduce(0, +)
        return Button {
            BHXHaptic.light()
            showDistanceComplaintsSheet = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "flag.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(BHXTheme.neonAmber)
                    .frame(width: 34, height: 34)
                    .background(BHXTheme.neonAmber.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Phản ánh lệch km cuối tháng")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.primary)
                    let kmPart = totalMissingKm > 0 ? String(format: " • Thiếu +%.1f km", totalMissingKm) : ""
                    Text("\(pending.count) đơn chờ gửi cấp trên\(kmPart)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(BHXTheme.neonAmber)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .bhxModernCard(cornerRadius: 15, accentStrip: BHXTheme.neonAmber)
        }
        .buttonStyle(.plain)
    }

    /// Thẻ Chuyến Đi Giao & Bản đồ Địa bàn V6.0 (lối vào 1 chạm ngay trên Tổng quan)
    private var deliveryMissionCard: some View {
        let run = store.activeDeliveryRunOrders
        let done = run.filter { store.isOrderDeliveredInRun($0.id) }.count
        let leftOrders = run.filter { !store.isOrderDeliveredInRun($0.id) }
        let leftCash = leftOrders.reduce(0) { $0 + ($1.status == .paidOnline ? 0 : $1.collectAmount) }
        let gpsCustomersCount = store.customers.filter { $0.hasCoordinates }.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    BHXTheme.cockpitGradient
                    Image(systemName: "bicycle")
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white)
                }
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(run.isEmpty ? "Buồng lái Đi giao & Bản đồ" : "Chuyến giao hôm nay")
                            .font(.subheadline.weight(.bold))
                        if !run.isEmpty {
                            Text("\(done)/\(run.count)")
                                .font(.caption2.weight(.heavy))
                                .monospacedDigit()
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(leftOrders.isEmpty ? Color.green.opacity(0.16) : BHXTheme.emerald.opacity(0.14))
                                .foregroundColor(leftOrders.isEmpty ? .green : BHXTheme.emerald)
                                .clipShape(Capsule())
                        }
                    }

                    if run.isEmpty {
                        Text("Địa bàn có \(gpsCustomersCount) nhà đã lưu GPS • Chạm để mở bản đồ")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    } else if leftOrders.isEmpty {
                        Text("Đã giao xong toàn bộ \(run.count) điểm — sẵn sàng nộp thu ngân!")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.green)
                    } else {
                        Text("Còn \(leftOrders.count) điểm • Thu thêm \(leftCash.vndFormatted)")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }

            if !run.isEmpty {
                ProgressView(value: Double(done), total: Double(max(1, run.count)))
                    .tint(leftOrders.isEmpty ? .green : BHXTheme.emerald)
            }

            HStack(spacing: 8) {
                Button {
                    BHXHaptic.medium()
                    deliveryCockpitInitialTab = .cockpit
                    showDeliveryCockpit = true
                } label: {
                    Label(leftOrders.isEmpty && !run.isEmpty ? "Xem chuyến giao" : "Vào Buồng lái", systemImage: "play.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(BHXTheme.emerald)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    BHXHaptic.light()
                    deliveryCockpitInitialTab = .map
                    showDeliveryCockpit = true
                } label: {
                    Label("Bản đồ tuyến", systemImage: "map.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue.opacity(0.14))
                        .foregroundColor(.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(13)
        .bhxModernCard(cornerRadius: 18, accentStrip: BHXTheme.emerald)
    }

    /// Thanh tiến độ Mục tiêu đơn trong ngày & Ước tính thưởng
    private var dailyGoalStripCard: some View {
        let count = store.todayActiveOrdersCount
        let goal = max(1, store.settings.dailyOrderGoal)
        let ratio = min(1.0, Double(count) / Double(goal))
        let reached = count >= goal
        let bonus = store.todayEstimatedBonusAmount

        return VStack(spacing: 7) {
            HStack {
                Label(
                    reached ? "Đạt mục tiêu ngày!" : "Mục tiêu hôm nay",
                    systemImage: reached ? "trophy.fill" : "flag.checkered"
                )
                .font(.caption.weight(.bold))
                .foregroundColor(reached ? BHXTheme.emerald : .primary)

                Spacer()

                if bonus > 0 {
                    Text("+\(bonus.vndFormatted)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(BHXTheme.emerald.opacity(0.14))
                        .foregroundColor(BHXTheme.emerald)
                        .clipShape(Capsule())
                }

                Text("\(count)/\(goal) đơn")
                    .font(.caption.weight(.heavy))
                    .monospacedDigit()
                    .foregroundColor(reached ? BHXTheme.emerald : .orange)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemGray5))
                    Capsule()
                        .fill(reached ? BHXTheme.emeraldGradient : BHXTheme.amberGradient)
                        .frame(width: max(6, geo.size.width * ratio))
                }
            }
            .frame(height: 6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .bhxModernCard(cornerRadius: 14)
    }

    /// Cảnh báo gom toàn bộ đơn khách chưa trả tiền (cả hôm nay + những ngày hôm trước)
    private var unpaidCustomerDebtCard: some View {
        let count = store.unpaidCustomerOrders.count
        let totalOwed = store.totalCustomerOwedAmount
        let olderCount = store.olderUnpaidCustomerOrdersCount

        return Button {
            showUnpaidDebtSheet = true
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Color.red.opacity(0.14)
                    Image(systemName: "bell.badge.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.red)
                }
                .frame(width: 38, height: 38)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("Khách chưa trả (\(count))")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.red)
                        if olderCount > 0 {
                            Text("• \(olderCount) cũ")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.orange)
                        }
                    }
                    Text(totalOwed.vndFormatted)
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(.primary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(Color.red.opacity(0.08))
            .overlay(
                RoundedRectangle(cornerRadius: 13)
                    .stroke(Color.red.opacity(0.32), lineWidth: 1)
            )
            .cornerRadius(13)
        }
        .buttonStyle(.plain)
    }

    /// Cảnh báo gom toàn bộ Hẹn có hàng & Nợ hàng khách chưa xử lý
    private var openPromisesCard: some View {
        let open = store.openPromises
        let owedCount = store.openOwedItemPromises.count
        let restockCount = store.openRestockPromises.count
        let first = open.first
        let firstCustName: String = {
            guard let p = first else { return "" }
            if let c = store.customer(forPromise: p), !c.name.isEmpty { return c.name }
            return p.customerNameSnapshot
        }()
        let tint: Color = owedCount > 0 ? .purple : .indigo

        return Button {
            showPromisesSheet = true
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    tint.opacity(0.14)
                    Image(systemName: owedCount > 0 ? "shippingbox.fill" : "megaphone.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(tint)
                }
                .frame(width: 38, height: 38)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("Hẹn / Nợ hàng (\(open.count))")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(tint)
                        if owedCount > 0 && restockCount > 0 {
                            Text("• \(owedCount) nợ, \(restockCount) hẹn")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                    }
                    if let p = first {
                        let prefix = firstCustName.isEmpty ? "" : "\(firstCustName): "
                        Text("\(prefix)\(p.itemName)")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(tint.opacity(0.08))
            .overlay(
                RoundedRectangle(cornerRadius: 13)
                    .stroke(tint.opacity(0.32), lineWidth: 1)
            )
            .cornerRadius(13)
        }
        .buttonStyle(.plain)
    }

    private var compactStatsStrip: some View {
        HStack(spacing: 0) {
            metricCell(
                icon: "doc.text.fill",
                label: cancelledDayCount > 0 ? "Đơn (\(cancelledDayCount) hủy)" : "Đơn",
                value: "\(activeDayOrders.count)",
                color: .primary
            )
            Divider().frame(height: 28)
            metricCell(icon: "checkmark.seal.fill", label: "Đã nộp", value: compactVND(handedOverToday), color: .green)
            Divider().frame(height: 28)
            metricCell(icon: "creditcard.fill", label: "CK ST", value: "\(bankTransferCount)", color: .blue)
            Divider().frame(height: 28)
            metricCell(icon: "building.2.fill", label: "Tại ST", value: "\(storePickupCount)", color: .teal)
        }
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }

    private func metricCell(icon: String, label: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundColor(color.opacity(0.85))
                Text(value)
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundColor(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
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

    private struct GroupedDayHandover: Identifiable {
        let id: String
        let cashierId: String
        let cashierName: String
        let isSafeDeposit: Bool
        let batches: [HandoverBatch]
        var totalAmount: Int { batches.reduce(0) { $0 + $1.totalAmount } }
        var totalOrders: Int { batches.reduce(0) { $0 + $1.orderCount } }
        var latestTime: Date { batches.map { $0.handoverTime }.max() ?? Date() }
    }

    private var groupedDayBatches: [GroupedDayHandover] {
        let grouped = Dictionary(grouping: dayBatches, by: { $0.cashierId })
        return grouped.compactMap { cid, list -> GroupedDayHandover? in
            guard let first = list.first else { return nil }
            let resolvedCashier = store.cashier(forId: cid)
            let name = resolvedCashier?.name ?? first.cashierName
            let isSafe = resolvedCashier?.isSafeDeposit ?? (cid == Cashier.safeDepositId)
            return GroupedDayHandover(
                id: cid,
                cashierId: cid,
                cashierName: name,
                isSafeDeposit: isSafe,
                batches: list.sorted { $0.handoverTime > $1.handoverTime }
            )
        }.sorted { $0.totalAmount > $1.totalAmount }
    }

    /// Đợt nộp tiền trong ngày — gom gọn theo từng thu ngân + ghi chú rõ nếu có đơn ngày trước nộp bù hôm nay
    private var handoverBatchesSection: some View {
        let groups = groupedDayBatches
        let batchesTotal = dayBatches.reduce(0) { $0 + $1.totalAmount }
        let batchIds = Set(dayBatches.map { $0.id })
        let cal = Calendar.current
        let priorDayAmt = store.orders
            .filter { ord in
                guard let bid = ord.handoverBatchId, batchIds.contains(bid), ord.status == .handedOver else { return false }
                return !cal.isDate(ord.deliveryTime, inSameDayAs: selectedDate)
            }
            .reduce(0) { $0 + $1.collectAmount }

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundColor(.green)
                Text("Đợt nộp (\(dayBatches.count) • \(batchesTotal.vndFormatted))")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                Spacer()
                if priorDayAmt > 0 {
                    Text("+\(compactVND(priorDayAmt)) ngày trước")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.14))
                        .foregroundColor(.orange)
                        .clipShape(Capsule())
                }
            }

            VStack(spacing: 0) {
                ForEach(groups) { group in
                    let isMulti = group.batches.count > 1
                    let isExpanded = expandedCashierGroupIds.contains(group.id)

                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Image(systemName: group.isSafeDeposit ? "lock.shield.fill" : "person.crop.circle.fill")
                                .foregroundColor(group.isSafeDeposit ? .orange : .green)
                                .font(.subheadline)

                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Text(group.cashierName)
                                        .font(.subheadline.weight(.semibold))
                                    if isMulti {
                                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.secondary)
                                    }
                                }
                                let subText = isMulti
                                    ? "\(group.totalOrders) đơn • \(group.batches.count) đợt • \(group.latestTime.shortTimeVN)"
                                    : "\(group.totalOrders) đơn • \(group.latestTime.shortTimeVN)"
                                Text(subText)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                guard isMulti else { return }
                                if isExpanded {
                                    expandedCashierGroupIds.remove(group.id)
                                } else {
                                    expandedCashierGroupIds.insert(group.id)
                                }
                            }

                            Spacer()

                            Text(group.totalAmount.vndFormatted)
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .foregroundColor(.green)

                            CircleIconButton(systemName: "photo.stack", tint: .accentColor, size: 30, accessibilityLabel: "Xem ảnh ghép") {
                                if !isMulti,
                                   let single = group.batches.first,
                                   let local = ImageStorageService.shared.loadImage(relativePath: single.collageLocalPath) {
                                    previewBatchCollage = (local, "\(group.cashierName) • \(single.handoverTime.shortTimeVN)")
                                } else {
                                    cashierCollageTarget = CashierBreakdownItem(
                                        cashierId: group.cashierId,
                                        cashierName: group.cashierName,
                                        orderCount: group.totalOrders,
                                        totalAmount: group.totalAmount
                                    )
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)

                        if isMulti && isExpanded {
                            ForEach(group.batches) { batch in
                                Divider().padding(.leading, 36)
                                HStack(spacing: 8) {
                                    Text(batch.handoverTime.shortTimeVN)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundColor(.secondary)
                                    Text("• \(batch.orderCount) đơn")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    if !batch.note.isEmpty {
                                        Text("(\(batch.note))")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(batch.totalAmount.vndFormatted)
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundColor(.primary)
                                }
                                .padding(.leading, 36)
                                .padding(.trailing, 14)
                                .padding(.vertical, 6)
                                .background(Color(.tertiarySystemGroupedBackground).opacity(0.6))
                            }
                        }
                    }

                    if group.id != groups.last?.id {
                        Divider().padding(.leading, 12)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(12)
        }
    }

    private var cashierSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundColor(.green)
                Text("Đã nộp")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(cashierBreakdown) { item in
                    HStack {
                        Text(item.cashierName)
                            .font(.subheadline.weight(.semibold))
                        Text("(\(item.orderCount))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(item.totalAmount.vndFormatted)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.green)
                        CircleIconButton(systemName: "photo.stack", tint: .accentColor, size: 30, accessibilityLabel: "Ghép ảnh") {
                            cashierCollageTarget = item
                        }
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

    private var dayOrdersSection: some View {
        let pending = dayOrders.filter { $0.needsCashHandover }
        let completedOrOther = dayOrders.filter { !$0.needsCashHandover }
        let shouldSplit = !pending.isEmpty && !completedOrOther.isEmpty

        return VStack(alignment: .leading, spacing: 8) {
            if dayOrders.isEmpty {
                Text("Đơn (0)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.title3)
                        .foregroundColor(.secondary)
                    Text("Chưa có đơn")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            } else if shouldSplit {
                // Ghim nhóm Chờ nộp lên đầu để dễ kiểm soát & nộp tiền ngay
                HStack(spacing: 5) {
                    Circle().fill(Color.orange).frame(width: 7, height: 7)
                    Text("Chờ nộp (\(pending.count))")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.orange)
                }
                LazyVStack(spacing: 8) {
                    ForEach(pending) { order in
                        NavigationLink {
                            OrderDetailView(orderId: order.id)
                        } label: {
                            OrderRowCard(order: order, linkedCustomer: store.customer(forOrder: order))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("Đã xong / Khác (\(completedOrOther.count))")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
                    .padding(.top, 4)

                LazyVStack(spacing: 8) {
                    ForEach(completedOrOther) { order in
                        NavigationLink {
                            OrderDetailView(orderId: order.id)
                        } label: {
                            OrderRowCard(order: order, linkedCustomer: store.customer(forOrder: order))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text("Đơn (\(dayOrders.count))")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)

                LazyVStack(spacing: 8) {
                    ForEach(dayOrders) { order in
                        NavigationLink {
                            OrderDetailView(orderId: order.id)
                        } label: {
                            OrderRowCard(order: order, linkedCustomer: store.customer(forOrder: order))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Danh sách toàn bộ đơn khách chưa trả (hôm trước + hôm nay) với nút 1 chạm Đã thu / Gọi / Zalo

struct UnpaidCustomerOrdersSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var zaloContext: ZaloTemplateContext? = nil

    var body: some View {
        NavigationStack {
            Group {
                let unpaid = store.unpaidCustomerOrders
                if unpaid.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 42))
                            .foregroundColor(.green)
                        Text("Đã thu đủ tiền khách!")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        Section {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(unpaid.count) đơn chưa thu")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Text(store.totalCustomerOwedAmount.vndFormatted)
                                        .font(.title2.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundColor(.red)
                                }
                                Spacer()
                                if store.settings.debtReminderEnabled {
                                    let hhmm = String(format: "%02d:%02d", store.settings.debtReminderHour, store.settings.debtReminderMinute)
                                    Label(hhmm, systemImage: "bell.fill")
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Color.red.opacity(0.12))
                                        .foregroundColor(.red)
                                        .clipShape(Capsule())
                                }
                            }
                        }

                        Section("Danh sách (cũ → mới)") {
                            ForEach(unpaid) { order in
                                unpaidRow(order)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Khách chưa trả")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .sheet(item: $zaloContext) { ctx in
                ZaloQuickTemplateSheet(context: ctx)
            }
        }
    }

    private func unpaidRow(_ order: Order) -> some View {
        let cust = store.customer(forOrder: order)
        let title: String = {
            if let n = cust?.name, !n.isEmpty { return n }
            if !order.customerNameHint.isEmpty { return order.customerNameHint }
            return order.invoiceCode.isEmpty ? "Đơn" : order.invoiceCode
        }()
        let phone = cust?.normalizedPhone.isEmpty == false ? cust!.normalizedPhone : order.customerPhoneHint
        let dayTag: String = {
            if Calendar.current.isDateInToday(order.deliveryTime) { return "Hôm nay" }
            if Calendar.current.isDateInYesterday(order.deliveryTime) { return "Hôm qua" }
            return order.deliveryTime.shortDateVN
        }()
        let isOlder = !Calendar.current.isDateInToday(order.deliveryTime)

        return HStack(spacing: 10) {
            NavigationLink {
                OrderDetailView(orderId: order.id)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        Text(dayTag)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(isOlder ? Color.red.opacity(0.14) : Color(.tertiarySystemFill))
                            .foregroundColor(isOlder ? .red : .secondary)
                            .clipShape(Capsule())
                    }
                    Text(order.customerOwedAmount.vndFormatted)
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(.red)
                    if !phone.isEmpty {
                        Text(phone)
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if !phone.isEmpty {
                    CircleIconButton(systemName: "phone.fill", tint: .green, size: 30, accessibilityLabel: "Gọi") {
                        ExternalAppsHelper.callPhone(phone)
                    }
                    if cust?.hasNoZalo != true {
                        CircleIconButton(systemName: "message.fill", tint: .blue, size: 30, accessibilityLabel: "Zalo mẫu nhắc nợ") {
                            zaloContext = ZaloTemplateContext(
                                phone: phone,
                                customZaloLink: cust?.effectiveZaloURL,
                                customerName: title,
                                amountText: order.customerOwedAmount.vndFormatted,
                                totalAmountText: (order.totalAmount > 0 ? order.totalAmount : order.customerOwedAmount).vndFormatted,
                                dateText: order.deliveryTime.shortDateVN,
                                slotText: order.deliverySlot,
                                itemName: order.summary,
                                address: !order.deliveryAddress.isEmpty ? order.deliveryAddress : (cust?.address ?? ""),
                                invoiceCode: order.invoiceCode,
                                deliveryCode: order.deliveryCode,
                                preferredCategory: .debtReminder
                            )
                        }
                    }
                }
                CircleIconButton(systemName: "checkmark.circle.fill", tint: .green, size: 32, accessibilityLabel: "Đã thu") {
                    store.toggleOrderCustomerPaid(order)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
