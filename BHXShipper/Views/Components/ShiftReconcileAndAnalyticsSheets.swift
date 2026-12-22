import SwiftUI
import Charts

enum CashReconcileMode: String, CaseIterable, Identifiable {
    case overview = "Tổng quan đối soát"
    case cashCounter = "Đếm tờ tiền"

    var id: String { rawValue }
}

/// Sheet Đối soát túi tiền cuối ca: kiểm tra chéo Tiền mặt trong túi + TK cá nhân + Khách nợ == Tổng phải nộp shop + Máy đếm tờ tiền
struct CashReconciliationSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var initialMode: CashReconcileMode = .overview
    var onOpenDebts: () -> Void
    var onOpenPromises: () -> Void = {}
    var onHandoverAll: () -> Void

    @State private var selectedMode: CashReconcileMode = .overview
    @State private var showUnlinkedOrders: Bool = false
    @State private var pickerTargetOrder: Order? = nil

    private var rec: ShiftCashReconciliation {
        store.shiftCashReconciliation
    }

    private var checklist: ShiftClosingChecklist {
        store.shiftClosingChecklist
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("Chế độ đối soát", selection: $selectedMode) {
                        ForEach(CashReconcileMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if selectedMode == .cashCounter {
                        CashDenominationCounterView(expectedCashInPocket: rec.cashInPocketExpected)
                    } else {
                        overviewContent
                    }

                    // 5. Nút nộp hết 1 chạm
                    if rec.pendingOrderCount > 0 {
                        Button {
                            BHXHaptic.medium()
                            dismiss()
                            onHandoverAll()
                        } label: {
                            Label("Nộp ngay (\(rec.pendingOrderCount) đơn • \(rec.totalPendingToShop.vndFormatted))", systemImage: "checkmark.circle.fill")
                                .font(.headline)
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(BHXTheme.emeraldGradient)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Đối soát & Đếm tiền")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
            .onAppear {
                selectedMode = initialMode
            }
            .sheet(item: $pickerTargetOrder) { ord in
                OrderCustomerPickerSheet(
                    order: ord,
                    selectedCustomerId: ord.customerId,
                    onSelect: { cust in
                        store.assignCustomer(cust, to: ord)
                    }
                )
            }
        }
    }

    @ViewBuilder
    private var overviewContent: some View {
        // 1. Tổng phải nộp shop (Hero tối giản)
        VStack(spacing: 8) {
            HStack {
                Text("Tổng phải nộp shop")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.secondary)
                Spacer()
                if rec.isBalanced {
                    Label("Khớp 100%", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(BHXTheme.emerald)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(BHXTheme.emerald.opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(rec.totalPendingToShop.vndFormatted)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(rec.totalPendingToShop > 0 ? .primary : .secondary)
                Spacer()
                Text("\(rec.pendingOrderCount) đơn chờ nộp")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .bhxModernCard(cornerRadius: 16)

                    // 2. Chi tiết 3 nguồn tiền cấu thành Tổng phải nộp
                    VStack(spacing: 0) {
                        reconcileRow(
                            icon: "banknote.fill",
                            color: Color(red: 0.0, green: 0.56, blue: 0.31),
                            title: "Tiền mặt trong túi",
                            subtitle: "\(rec.cashInPocketOrderCount) đơn TM khách đã trả",
                            amount: rec.cashInPocketExpected
                        )

                        Divider().padding(.leading, 52)

                        reconcileRow(
                            icon: "building.columns.fill",
                            color: .blue,
                            title: "Tiền TK cá nhân",
                            subtitle: "\(rec.personalBankOrderCount) đơn CK cá nhân đã nhận",
                            amount: rec.personalBankExpected
                        )

                        Divider().padding(.leading, 52)

                        reconcileRow(
                            icon: "exclamationmark.circle.fill",
                            color: rec.unpaidInsidePending > 0 ? .red : .secondary,
                            title: "Khách nợ (chờ nộp)",
                            subtitle: "\(rec.unpaidInsidePendingCount) đơn chưa thu tiền khách",
                            amount: rec.unpaidInsidePending
                        )
                    }
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // 3. Tiền túi đã tự ứng trước cho shop (đơn Đã nộp nhưng khách vẫn chưa trả)
                    if rec.advancedForHandedOverDebts > 0 || rec.totalCustomerDebtAll > 0 {
                        Button {
                            dismiss()
                            onOpenDebts()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "person.badge.clock.fill")
                                    .font(.title3)
                                    .foregroundColor(.red)
                                    .frame(width: 34, height: 34)
                                    .background(Color.red.opacity(0.12))
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Đã ứng trước cho shop")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Text(
                                        rec.advancedDebtsCount > 0
                                            ? "\(rec.advancedDebtsCount) đơn đã nộp • Tổng khách nợ \(rec.totalCustomerDebtAll.vndFormatted)"
                                            : "Xem danh sách khách chưa trả"
                                    )
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundColor(.secondary)
                                }

                                Spacer()

                                Text(rec.advancedForHandedOverDebts.vndFormatted)
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundColor(.red)

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                            }
                            .padding(14)
                            .background(Color(.systemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    // 4. Checklist Chốt ca cuối ngày (chỉ hiện mục còn tồn đọng)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Chốt ca cuối ngày")
                                .font(.caption.weight(.bold))
                                .foregroundColor(.secondary)
                            Spacer()
                            if checklist.isAllClear && rec.pendingOrderCount == 0 {
                                Label("Sạch ca", systemImage: "checkmark.circle.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.green)
                            }
                        }

                        if checklist.isAllClear && rec.pendingOrderCount == 0 {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundColor(.green)
                                Text("Đã chốt đủ tiền, gắn đủ khách và không còn hẹn/nợ tồn.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.systemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            VStack(spacing: 0) {
                                if !checklist.priorDaysPendingOrders.isEmpty {
                                    Button {
                                        dismiss()
                                        onHandoverAll()
                                    } label: {
                                        checklistRow(
                                            icon: "clock.badge.exclamationmark",
                                            color: .orange,
                                            title: "Đơn tồn từ ngày trước",
                                            detail: "\(checklist.priorDaysPendingOrders.count) đơn • \(checklist.priorDaysPendingAmount.vndFormatted)"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }

                                if !checklist.todayUnlinkedOrders.isEmpty {
                                    if !checklist.priorDaysPendingOrders.isEmpty {
                                        Divider().padding(.leading, 46)
                                    }
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            showUnlinkedOrders.toggle()
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "person.fill.questionmark")
                                                .font(.subheadline)
                                                .foregroundColor(.blue)
                                                .frame(width: 28, height: 28)
                                                .background(Color.blue.opacity(0.12))
                                                .clipShape(Circle())
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text("Đơn hôm nay chưa gắn khách")
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundColor(.primary)
                                                Text("\(checklist.todayUnlinkedOrders.count) đơn — chạm để gán ngay")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: showUnlinkedOrders ? "chevron.up" : "chevron.down")
                                                .font(.caption.weight(.semibold))
                                                .foregroundColor(.secondary)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                    }
                                    .buttonStyle(.plain)

                                    if showUnlinkedOrders {
                                        ForEach(checklist.todayUnlinkedOrders) { ord in
                                            Divider().padding(.leading, 46)
                                            HStack(spacing: 8) {
                                                VStack(alignment: .leading, spacing: 1) {
                                                    let title = ord.customerNameHint.isEmpty ? "Đơn •••\(ord.invoiceCode.suffix(6))" : ord.customerNameHint
                                                    Text(title)
                                                        .font(.caption.weight(.bold))
                                                        .lineLimit(1)
                                                    Text("•••\(ord.invoiceCode.suffix(6)) • \(ord.collectAmount.vndFormatted)")
                                                        .font(.caption2.monospacedDigit())
                                                        .foregroundColor(.secondary)
                                                }
                                                Spacer()
                                                Button("Gán khách") {
                                                    pickerTargetOrder = ord
                                                }
                                                .font(.caption2.weight(.bold))
                                                .buttonStyle(.bordered)
                                                .controlSize(.mini)
                                            }
                                            .padding(.leading, 46)
                                            .padding(.trailing, 12)
                                            .padding(.vertical, 7)
                                            .background(Color(.tertiarySystemGroupedBackground).opacity(0.5))
                                        }
                                    }
                                }

                                if checklist.openPromisesCount > 0 {
                                    if !checklist.priorDaysPendingOrders.isEmpty || !checklist.todayUnlinkedOrders.isEmpty {
                                        Divider().padding(.leading, 46)
                                    }
                                    Button {
                                        dismiss()
                                        onOpenPromises()
                                    } label: {
                                        checklistRow(
                                            icon: "shippingbox.fill",
                                            color: .purple,
                                            title: "Hẹn / Nợ hàng đang mở",
                                            detail: "\(checklist.openPromisesCount) mục (\(checklist.openOwedItemsCount) nợ hàng)"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .background(Color(.systemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
    }

    private func checklistRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundColor(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.12))
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                Text(detail)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func reconcileRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String,
        amount: Int
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundColor(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.12))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            Text(amount.vndFormatted)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundColor(amount > 0 ? color : .secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

/// Sheet Thống kê Tuần / Tháng tối giản: tổng đơn, ngày làm, tổng tiền đã nộp & tỉ trọng theo từng thu ngân
struct PeriodAnalyticsSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedPeriod: AnalyticsPeriod = .thisWeek

    private var stats: PeriodAnalyticsSummary {
        store.periodAnalytics(for: selectedPeriod)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("Kỳ thống kê", selection: $selectedPeriod) {
                        ForEach(AnalyticsPeriod.allCases) { period in
                            Text(period.rawValue).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Label(stats.dateRangeText, systemImage: "calendar")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(stats.activeDaysCount) ngày có đơn")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 4)

                    // 2x2 KPI Grid
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        kpiTile(
                            title: "Tổng đơn",
                            value: "\(stats.totalOrders)",
                            sub: stats.activeDaysCount > 0 ? "TB \(String(format: "%.1f", Double(stats.totalOrders) / Double(stats.activeDaysCount))) đơn/ngày" : "Chưa có đơn",
                            icon: "shippingbox.fill",
                            color: .accentColor
                        )
                        kpiTile(
                            title: "Đã nộp shop",
                            value: stats.totalHandedOverAmount.vndFormatted,
                            sub: "Tiền đã bàn giao",
                            icon: "checkmark.seal.fill",
                            color: Color(red: 0.0, green: 0.56, blue: 0.31)
                        )
                        kpiTile(
                            title: "Giá trị đơn",
                            value: stats.totalOrderValue.vndFormatted,
                            sub: "Gồm cả CK ST & điểm",
                            icon: "banknote.fill",
                            color: .blue
                        )
                        kpiTile(
                            title: stats.totalOwedAmount > 0 ? "Khách nợ" : "Chờ nộp",
                            value: (stats.totalOwedAmount > 0 ? stats.totalOwedAmount : stats.totalPendingAmount).vndFormatted,
                            sub: stats.totalPendingAmount > 0 && stats.totalOwedAmount > 0
                                ? "Chờ nộp \(stats.totalPendingAmount.vndFormatted)"
                                : (stats.totalOwedAmount > 0 ? "Chưa thu khách" : "Đang giữ trong ca"),
                            icon: stats.totalOwedAmount > 0 ? "exclamationmark.circle.fill" : "clock.fill",
                            color: stats.totalOwedAmount > 0 ? .red : .orange
                        )
                    }

                    // Phân bổ loại đơn
                    HStack(spacing: 8) {
                        miniStatChip(icon: "bicycle", label: "Giao", count: stats.deliveryCount, color: BHXTheme.emerald)
                        miniStatChip(icon: "storefront", label: "Tại ST", count: stats.storePickupCount, color: .secondary)
                        miniStatChip(icon: "creditcard", label: "CK 0đ", count: stats.bankTransferStoreCount, color: .blue)
                        if stats.cancelledCount > 0 {
                            miniStatChip(icon: "xmark.circle", label: "Hủy", count: stats.cancelledCount, color: .red)
                        }
                    }

                    // Ước tính thưởng theo đơn (nếu bật trong Cài đặt)
                    if store.settings.estimatedBonusPerOrder > 0 {
                        let estimatedBonus = stats.deliveryCount * store.settings.estimatedBonusPerOrder
                        HStack(spacing: 12) {
                            ZStack {
                                BHXTheme.emerald.opacity(0.14)
                                Image(systemName: "sparkles")
                                    .font(.title3)
                                    .foregroundColor(BHXTheme.emerald)
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ước tính thưởng đơn giao (\(selectedPeriod.rawValue))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                                Text("\(stats.deliveryCount) đơn × \(store.settings.estimatedBonusPerOrder.vndFormatted)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(estimatedBonus.vndFormatted)
                                .font(.headline.weight(.bold))
                                .monospacedDigit()
                                .foregroundColor(BHXTheme.emerald)
                        }
                        .padding(14)
                        .bhxModernCard(cornerRadius: 16, accentStrip: BHXTheme.emerald)
                    }

                    // Biểu đồ Swift Charts 1: Số đơn từng ngày (kèm đường mục tiêu ngày)
                    if !stats.dailyPoints.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Số đơn theo ngày", systemImage: "chart.bar.fill")
                                    .font(.subheadline.weight(.bold))
                                Spacer()
                                if store.settings.dailyOrderGoal > 0 {
                                    Text("Mục tiêu: \(store.settings.dailyOrderGoal)/ngày")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(.orange)
                                }
                            }

                            Chart {
                                ForEach(stats.dailyPoints) { pt in
                                    BarMark(
                                        x: .value("Ngày", pt.label),
                                        y: .value("Đơn", pt.orderCount)
                                    )
                                    .foregroundStyle(
                                        store.settings.dailyOrderGoal > 0 && pt.orderCount >= store.settings.dailyOrderGoal
                                            ? BHXTheme.emerald
                                            : BHXTheme.emerald.opacity(0.65)
                                    )
                                    .cornerRadius(4)
                                }

                                if store.settings.dailyOrderGoal > 0 {
                                    RuleMark(y: .value("Mục tiêu", store.settings.dailyOrderGoal))
                                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                        .foregroundStyle(Color.orange.opacity(0.85))
                                }
                            }
                            .frame(height: 168)
                            .chartXAxis {
                                AxisMarks(values: .automatic(desiredCount: selectedPeriod == .thisWeek ? 7 : 8)) { _ in
                                    AxisValueLabel()
                                        .font(.system(size: 10, weight: .medium))
                                }
                            }
                        }
                        .padding(14)
                        .bhxModernCard(cornerRadius: 16)
                    }

                    // Biểu đồ Swift Charts 2: Phân bổ theo khung ca (Sáng / Chiều / Tối)
                    if stats.totalOrders > 0 {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Khung giờ cao điểm", systemImage: "clock.fill")
                                .font(.subheadline.weight(.bold))

                            Chart(stats.shiftBuckets) { bucket in
                                BarMark(
                                    x: .value("Số đơn", bucket.orderCount),
                                    y: .value("Ca", bucket.label)
                                )
                                .foregroundStyle(bucket.color)
                                .cornerRadius(6)
                                .annotation(position: .trailing) {
                                    Text("\(bucket.orderCount)")
                                        .font(.caption2.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundColor(.secondary)
                                }
                            }
                            .frame(height: 118)
                            .chartXAxis(.hidden)
                        }
                        .padding(14)
                        .bhxModernCard(cornerRadius: 16)
                    }

                    // Nộp theo từng thu ngân
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Theo thu ngân")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            if !stats.cashierBreakdowns.isEmpty {
                                Text(stats.totalHandedOverAmount.vndFormatted)
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundColor(.accentColor)
                            }
                        }

                        if stats.cashierBreakdowns.isEmpty {
                            Text("Chưa có đợt nộp tiền trong kỳ này")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 14)
                        } else {
                            let maxAmt = max(1, stats.cashierBreakdowns.map { $0.totalAmount }.max() ?? 1)
                            VStack(spacing: 10) {
                                ForEach(stats.cashierBreakdowns) { item in
                                    VStack(spacing: 5) {
                                        HStack {
                                            Text(item.cashierName)
                                                .font(.subheadline.weight(.semibold))
                                            Text("• \(item.orderCount) đơn")
                                                .font(.caption)
                                                .monospacedDigit()
                                                .foregroundColor(.secondary)
                                            Spacer()
                                            Text(item.totalAmount.vndFormatted)
                                                .font(.subheadline.weight(.bold))
                                                .monospacedDigit()
                                        }
                                        GeometryReader { geo in
                                            let ratio = CGFloat(item.totalAmount) / CGFloat(maxAmt)
                                            ZStack(alignment: .leading) {
                                                Capsule()
                                                    .fill(Color(.systemGray5))
                                                    .frame(height: 6)
                                                Capsule()
                                                    .fill(Color.accentColor)
                                                    .frame(width: max(8, geo.size.width * ratio), height: 6)
                                            }
                                        }
                                        .frame(height: 6)
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Thống kê")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
        }
    }

    private func kpiTile(title: String, value: String, sub: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(sub)
                .font(.caption2)
                .monospacedDigit()
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func miniStatChip(icon: String, label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .foregroundColor(color)
            Text("\(label)")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text("\(count)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
