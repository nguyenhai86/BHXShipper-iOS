import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var store: AppStore

    @State private var selectedDate: Date = Date()
    @State private var showHandoverSheet = false
    @State private var handoverAllPending = false
    @State private var showDailyCollageSheet = false
    @State private var showQuickSearch = false
    @State private var quickSearchMode: QuickSearchMode = .all
    @State private var cashierCollageTarget: CashierBreakdownItem? = nil
    @State private var previewBatchCollage: (image: UIImage, title: String)? = nil

    private var dayOrders: [Order] {
        store.orders(on: selectedDate)
    }

    private var dayBatches: [HandoverBatch] {
        store.batches(on: selectedDate)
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
                VStack(spacing: 12) {
                    quickSearchRow
                    dateRow
                    heroCashCard
                    compactStatsStrip

                    if !dayBatches.isEmpty {
                        handoverBatchesSection
                    } else if !cashierBreakdown.isEmpty {
                        cashierSection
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
            .sheet(isPresented: Binding(
                get: { previewBatchCollage != nil },
                set: { if !$0 { previewBatchCollage = nil } }
            )) {
                if let item = previewBatchCollage {
                    ZoomableImageView(image: item.image, title: item.title)
                }
            }
        }
    }

    // MARK: - Subviews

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
                    Text("Tìm tên, SĐT, OV...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(11)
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
                    .cornerRadius(11)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tìm khách hàng")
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
                HStack(spacing: 5) {
                    Image(systemName: cashHoldingToday > 0 ? "banknote.fill" : "checkmark.seal.fill")
                    Text(cashHoldingToday > 0 ? "Cần nộp" : "Đã nộp đủ")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white.opacity(0.9))

                Spacer()

                Text("\(pendingDayOrders.count) đơn")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.22))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }

            Text(cashHoldingToday.vndFormatted)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundColor(.white)

            let personalCKPending = pendingDayOrders.filter { $0.paymentMethod == .bankTransferShipper }
            if !personalCKPending.isEmpty {
                let ckTotal = personalCKPending.reduce(0) { $0 + $1.collectAmount }
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                    Text("CK cá nhân (\(personalCKPending.count)): \(ckTotal.vndFormatted)")
                }
                .font(.caption2.weight(.semibold))
                .foregroundColor(Color(red: 1.0, green: 0.94, blue: 0.72))
            }

            if cashHoldingAll > cashHoldingToday {
                HStack {
                    Text("Tổng chờ nộp: \(cashHoldingAll.vndFormatted) (\(allPendingOrders.count))")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.92))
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
                    Label("Nộp tiền", systemImage: "banknote")
                        .font(.subheadline.weight(.bold))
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
                    Label("\(dayOrders.count)", systemImage: "photo.stack")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 84)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.22))
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .disabled(dayOrders.isEmpty)
                .accessibilityLabel("Ghép ảnh tổng hợp")
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: cashHoldingToday > 0
                    ? [Color.orange, Color(red: 0.86, green: 0.36, blue: 0.12)]
                    : [Color(red: 0.0, green: 0.56, blue: 0.31), Color(red: 0.0, green: 0.42, blue: 0.24)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(16)
    }

    private var compactStatsStrip: some View {
        HStack(spacing: 0) {
            metricCell(icon: "doc.text.fill", label: "Đơn", value: "\(dayOrders.count)", color: .primary)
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

    /// Đợt nộp tiền trong ngày (`handover_batches` — FK1 `cashier_id` & ảnh ghép đợt nộp)
    private var handoverBatchesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundColor(.green)
                Text("Đợt nộp (\(dayBatches.count))")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(dayBatches) { batch in
                    let resolvedCashier = store.cashier(forId: batch.cashierId)
                    let displayName = resolvedCashier?.name ?? batch.cashierName
                    let isSafe = resolvedCashier?.isSafeDeposit ?? (batch.cashierId == Cashier.safeDepositId)

                    HStack(spacing: 8) {
                        Image(systemName: isSafe ? "lock.shield.fill" : "person.crop.circle.fill")
                            .foregroundColor(isSafe ? .orange : .green)
                            .font(.subheadline)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(displayName)
                                .font(.subheadline.weight(.semibold))
                            Text("\(batch.orderCount) đơn • \(batch.handoverTime.shortTimeVN)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        Text(batch.totalAmount.vndFormatted)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.green)

                        CircleIconButton(systemName: "photo.stack", tint: .accentColor, size: 30, accessibilityLabel: "Xem ảnh ghép") {
                            if let local = ImageStorageService.shared.loadImage(relativePath: batch.collageLocalPath) {
                                previewBatchCollage = (local, "\(displayName) • \(batch.handoverTime.shortTimeVN)")
                            } else {
                                cashierCollageTarget = CashierBreakdownItem(
                                    cashierId: batch.cashierId,
                                    cashierName: displayName,
                                    orderCount: batch.orderCount,
                                    totalAmount: batch.totalAmount
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)

                    if batch.id != dayBatches.last?.id {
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
        VStack(alignment: .leading, spacing: 6) {
            Text("Đơn (\(dayOrders.count))")
                .font(.caption.weight(.bold))
                .foregroundColor(.secondary)

            if dayOrders.isEmpty {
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
                .cornerRadius(12)
            } else {
                VStack(spacing: 8) {
                    ForEach(dayOrders.prefix(15)) { order in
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
