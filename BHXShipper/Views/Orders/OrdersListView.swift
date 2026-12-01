import SwiftUI
import UIKit

enum QuickDatePreset: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case today = "Hôm nay"
    case yesterday = "Hôm qua"
    case last7Days = "7 ngày"
    case custom = "Chọn ngày"

    var id: String { rawValue }
}

enum QuickShiftPreset: String, CaseIterable, Identifiable {
    case allDay = "Cả ngày"
    case morning = "Sáng (6-12h)"
    case afternoon = "Chiều (12-18h)"
    case evening = "Tối (18-23h)"
    case custom = "Tùy giờ"

    var id: String { rawValue }
}

struct OrdersListView: View {
    @EnvironmentObject private var store: AppStore

    @State private var searchText: String = ""
    @State private var filterStatus: OrderStatus? = nil
    @State private var filterOrderType: OrderType? = nil
    @State private var filterPayment: PaymentMethod? = nil

    // 1-tap Date & Shift filter
    @State private var datePreset: QuickDatePreset = .all
    @State private var startDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var endDate: Date = Date()
    @State private var shiftPreset: QuickShiftPreset = .allDay
    @State private var startHour: Int = 6
    @State private var endHour: Int = 22
    @State private var showFilterSheet: Bool = false

    // Chế độ nộp gộp nhiều đơn
    @State private var isBatchMode: Bool = false
    @State private var selectedIdsForHandover: Set<String> = []
    @State private var showBatchHandoverSheet: Bool = false
    @State private var showBatchCollageSheet: Bool = false
    @State private var quickHandoverOrder: Order? = nil

    private let quickStatuses: [OrderStatus] = [
        .pendingHandover, .handedOver, .paidOnline, .recordedOnly
    ]

    private var filteredOrders: [Order] {
        let normQuery = searchText.vietnameseNormalized
        let digitsOnly = searchText.filter { $0.isNumber }
        let cal = Calendar.current

        return store.orders.filter { order in
            if let st = filterStatus, order.status != st { return false }
            if let ot = filterOrderType, order.orderType != ot { return false }
            if let pm = filterPayment, order.paymentMethod != pm { return false }

            // Date filter
            switch datePreset {
            case .all:
                break
            case .today:
                if !cal.isDateInToday(order.deliveryTime) { return false }
            case .yesterday:
                if !cal.isDateInYesterday(order.deliveryTime) { return false }
            case .last7Days:
                let s = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date())) ?? Date()
                if order.deliveryTime < s { return false }
            case .custom:
                let sDay = cal.startOfDay(for: startDate)
                let eDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: endDate)) ?? endDate
                if order.deliveryTime < sDay || order.deliveryTime >= eDay { return false }
            }

            // Shift / Time filter
            let hour = cal.component(.hour, from: order.deliveryTime)
            switch shiftPreset {
            case .allDay: break
            case .morning: if hour < 6 || hour >= 12 { return false }
            case .afternoon: if hour < 12 || hour >= 18 { return false }
            case .evening: if hour < 18 || hour > 23 { return false }
            case .custom: if hour < startHour || hour > endHour { return false }
            }

            if !normQuery.isEmpty {
                if !digitsOnly.isEmpty {
                    if order.customerPhoneHint.contains(digitsOnly)
                        || order.customerPhoneLast4.contains(digitsOnly)
                        || order.receiverPhone.contains(digitsOnly)
                        || String(order.collectAmount).contains(digitsOnly)
                        || String(order.totalAmount).contains(digitsOnly) {
                        return true
                    }
                }
                let customer = store.customer(forId: order.customerId)
                let haystack = [
                    order.invoiceCode,
                    order.deliveryCode,
                    order.summary,
                    order.cashierName,
                    order.customerNameHint,
                    order.customerPhoneHint,
                    order.customerPhoneLast4,
                    order.receiverName,
                    order.receiverPhone,
                    order.deliveryAddress,
                    order.note,
                    customer?.name ?? "",
                    customer?.phone ?? ""
                ].joined(separator: " ").vietnameseNormalized
                if !haystack.contains(normQuery) { return false }
            }

            return true
        }
    }

    private var batchEligibleOrders: [Order] {
        filteredOrders.filter { $0.needsCashHandover }
    }

    private var hasExtraFilters: Bool {
        filterOrderType != nil || filterPayment != nil || datePreset != .all || shiftPreset != .allDay || filterStatus == .cancelled
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Clean 5-chip status bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        statusChip("Tất cả (\(store.orders.count))", active: filterStatus == nil) {
                            filterStatus = nil
                        }
                        ForEach(quickStatuses) { st in
                            statusChip(st.displayName, active: filterStatus == st) {
                                filterStatus = (filterStatus == st) ? nil : st
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                if hasExtraFilters {
                    HStack {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill")
                            .foregroundColor(.accentColor)
                        Text(filterSummaryText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Button("Xóa lọc") { resetFilters() }
                            .font(.caption.weight(.bold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }

                let shownList = isBatchMode ? batchEligibleOrders : filteredOrders
                if shownList.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary)
                        Text(isBatchMode ? "Không có đơn chờ nộp / đưa két" : "Không tìm thấy đơn hàng")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(shownList) { order in
                            if isBatchMode {
                                Button {
                                    toggleSelection(order.id)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: selectedIdsForHandover.contains(order.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.title2)
                                            .foregroundColor(selectedIdsForHandover.contains(order.id) ? .orange : .gray)
                                        OrderRowCard(order: order, linkedCustomer: store.customer(forId: order.customerId))
                                    }
                                }
                                .buttonStyle(.plain)
                                .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                                .listRowBackground(Color.clear)
                            } else {
                                NavigationLink {
                                    OrderDetailView(orderId: order.id)
                                } label: {
                                    OrderRowCard(order: order, linkedCustomer: store.customer(forId: order.customerId))
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    if order.needsCashHandover {
                                        Button {
                                            quickHandoverOrder = order
                                        } label: {
                                            Label(
                                                order.paymentMethod == .bankTransferShipper ? "Đưa két" : "Nộp tiền",
                                                systemImage: "banknote.fill"
                                            )
                                        }
                                        .tint(order.paymentMethod == .bankTransferShipper ? .purple : .orange)
                                    } else if order.orderType == .storePickup && order.status == .recordedOnly {
                                        Button {
                                            var updated = order
                                            updated.paymentMethod = .bankTransferShipper
                                            if updated.collectAmount == 0 && updated.totalAmount > 0 {
                                                updated.collectAmount = updated.totalAmount
                                            }
                                            updated.status = .pendingHandover
                                            store.saveOrder(updated)
                                            store.showToast("Chuyển CK cá nhân → Cần đưa két")
                                        } label: {
                                            Label("CK cá nhân", systemImage: "arrow.left.arrow.right")
                                        }
                                        .tint(.purple)
                                    }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    let linkedCust = store.customer(forId: order.customerId)
                                    let quickPhone = linkedCust?.normalizedPhone.isEmpty == false
                                        ? linkedCust!.normalizedPhone
                                        : (!order.customerPhoneHint.isEmpty ? order.customerPhoneHint : order.receiverPhone)

                                    if !quickPhone.isEmpty {
                                        Button {
                                            ExternalAppsHelper.callPhone(quickPhone)
                                        } label: {
                                            Label("Gọi", systemImage: "phone.fill")
                                        }
                                        .tint(.green)

                                        Button {
                                            UIPasteboard.general.string = quickPhone
                                            store.showToast("Đã copy SĐT \(quickPhone)")
                                        } label: {
                                            Label("Copy SĐT", systemImage: "doc.on.doc")
                                        }
                                        .tint(.blue)
                                    } else if !order.invoiceCode.isEmpty {
                                        Button {
                                            UIPasteboard.general.string = order.invoiceCode
                                            store.showToast("Đã copy \(order.invoiceCode)")
                                        } label: {
                                            Label("Copy OV", systemImage: "doc.on.doc")
                                        }
                                        .tint(.indigo)
                                    }
                                }
                                .contextMenu {
                                    if !order.invoiceCode.isEmpty {
                                        Button {
                                            UIPasteboard.general.string = order.invoiceCode
                                            store.showToast("Đã copy Số CT: \(order.invoiceCode)")
                                        } label: {
                                            Label("Copy Số CT (\(order.invoiceCode))", systemImage: "doc.on.doc")
                                        }
                                    }
                                    if !order.deliveryCode.isEmpty {
                                        Button {
                                            UIPasteboard.general.string = order.deliveryCode
                                            store.showToast("Đã copy Mã đơn: \(order.deliveryCode)")
                                        } label: {
                                            Label("Copy Mã đơn (\(order.deliveryCode))", systemImage: "doc.on.doc")
                                        }
                                    }
                                }
                                .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                                .listRowBackground(Color.clear)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .background(Color(.systemGroupedBackground))
                }

                // Batch Handover & Collage Sticky Bar
                if isBatchMode {
                    let chosenOrders = batchEligibleOrders.filter { selectedIdsForHandover.contains($0.id) }
                    let totalCash = chosenOrders.reduce(0) { $0 + $1.collectAmount }

                    HStack(spacing: 10) {
                        Button(selectedIdsForHandover.count == batchEligibleOrders.count ? "Bỏ chọn" : "Chọn hết") {
                            if selectedIdsForHandover.count == batchEligibleOrders.count {
                                selectedIdsForHandover.removeAll()
                            } else {
                                selectedIdsForHandover = Set(batchEligibleOrders.map { $0.id })
                            }
                        }
                        .font(.caption.weight(.semibold))

                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(chosenOrders.count) đơn")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Text(totalCash.vndFormatted)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.orange)
                        }

                        Spacer()

                        Button {
                            showBatchCollageSheet = true
                        } label: {
                            Image(systemName: "photo.stack")
                        }
                        .buttonStyle(.bordered)
                        .disabled(chosenOrders.isEmpty)

                        Button("Giao / Đưa két") {
                            showBatchHandoverSheet = true
                        }
                        .font(.subheadline.weight(.bold))
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(chosenOrders.isEmpty)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.systemBackground).shadow(color: .black.opacity(0.08), radius: 5, y: -2))
                }
            }
            .navigationTitle("Đơn hàng")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Tìm khách, SĐT, mã OV...")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(isBatchMode ? "Xong" : "Nộp gộp") {
                        withAnimation {
                            isBatchMode.toggle()
                            selectedIdsForHandover.removeAll()
                        }
                    }
                    .fontWeight(.semibold)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showFilterSheet = true
                    } label: {
                        Image(systemName: hasExtraFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .sheet(isPresented: $showFilterSheet) {
                OrderFilterSheet(
                    filterStatus: $filterStatus,
                    filterOrderType: $filterOrderType,
                    filterPayment: $filterPayment,
                    datePreset: $datePreset,
                    startDate: $startDate,
                    endDate: $endDate,
                    shiftPreset: $shiftPreset,
                    startHour: $startHour,
                    endHour: $endHour
                )
            }
            .sheet(isPresented: $showBatchHandoverSheet) {
                let chosen = batchEligibleOrders.filter { selectedIdsForHandover.contains($0.id) }
                CashierHandoverSheet(ordersToHandover: chosen) {
                    isBatchMode = false
                    selectedIdsForHandover.removeAll()
                }
            }
            .sheet(isPresented: $showBatchCollageSheet) {
                let chosen = batchEligibleOrders.filter { selectedIdsForHandover.contains($0.id) }
                ReceiptCollageSheet(
                    orders: chosen,
                    title: "NỘP GỘP \(Date().shortDateVN)",
                    allowScopeFilter: false
                )
            }
            .sheet(item: $quickHandoverOrder) { ord in
                CashierHandoverSheet(ordersToHandover: [ord])
            }
        }
    }

    private func toggleSelection(_ id: String) {
        if selectedIdsForHandover.contains(id) {
            selectedIdsForHandover.remove(id)
        } else {
            selectedIdsForHandover.insert(id)
        }
    }

    private func statusChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? Color.accentColor : Color(.secondarySystemBackground))
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var filterSummaryText: String {
        var parts: [String] = []
        if datePreset != .all {
            parts.append(datePreset == .custom ? "\(startDate.shortDateVN)–\(endDate.shortDateVN)" : datePreset.rawValue)
        }
        if shiftPreset != .allDay {
            parts.append(shiftPreset == .custom ? "\(startHour)h–\(endHour)h" : shiftPreset.rawValue)
        }
        if let ot = filterOrderType { parts.append(ot.shortLabel) }
        if let pm = filterPayment { parts.append(pm.shortLabel) }
        if filterStatus == .cancelled { parts.append("Đã hủy") }
        return parts.joined(separator: " • ")
    }

    private func resetFilters() {
        filterStatus = nil
        filterOrderType = nil
        filterPayment = nil
        datePreset = .all
        shiftPreset = .allDay
    }
}

// MARK: - Minimalist Order Row Card

struct OrderRowCard: View {
    let order: Order
    let linkedCustomer: Customer?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Group {
                if let img = ImageStorageService.shared.loadImage(relativePath: order.localImagePath) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color(.tertiarySystemFill)
                        Image(systemName: order.orderType == .storePickup ? "building.2" : "doc.text")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .frame(width: 46, height: 62)
            .clipped()
            .cornerRadius(8)

            VStack(alignment: .leading, spacing: 4) {
                // Dòng 1 (Ưu tiên): Tên khách hàng + Số tiền
                let customerTitle: String = {
                    if let name = linkedCustomer?.name.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                        return name
                    }
                    let hint = order.customerNameHint.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !hint.isEmpty { return hint }
                    if !order.customerPhoneHint.isEmpty { return order.customerPhoneHint }
                    if !order.customerPhoneLast4.isEmpty { return "Khách •••\(order.customerPhoneLast4)" }
                    return !order.invoiceCode.isEmpty ? order.invoiceCode : "Đơn mới"
                }()

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let cust = linkedCustomer, cust.severity == .red || cust.severity == .amber {
                        Circle()
                            .fill(cust.severity.color)
                            .frame(width: 7, height: 7)
                    }
                    Text(customerTitle)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Spacer()
                    Text(order.status == .paidOnline ? "CK 0đ" : order.collectAmount.vndFormatted)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(order.needsCashHandover ? (order.paymentMethod == .bankTransferShipper ? .purple : .orange) : (order.status == .paidOnline ? .blue : .primary))
                }

                // Dòng 2 (Phụ): Mã đơn + Giờ giao
                let codeDisplay = !order.invoiceCode.isEmpty
                    ? order.invoiceCode
                    : (!order.deliveryCode.isEmpty ? "ĐGH \(order.deliveryCode)" : order.summary)
                HStack(spacing: 5) {
                    if !codeDisplay.isEmpty && codeDisplay != customerTitle {
                        Text(codeDisplay)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(order.deliveryTime.shortTimeVN)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                // Dòng 3: Trạng thái gọn (không hiện icon Cloud)
                HStack(spacing: 6) {
                    Text(order.status.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(order.status.color)
                    if order.paymentMethod == .bankTransferShipper {
                        Text("• CK cá nhân")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.purple)
                    }
                    if order.status == .paidOnline && order.totalAmount > 0 {
                        Text("• \(order.totalAmount.vndFormatted)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    if !order.cashierName.isEmpty {
                        Text("• \(order.cashierName)")
                            .font(.caption2)
                            .foregroundColor(.green)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }
}

// MARK: - 1-Tap Date & Shift Filter Sheet (Zero toggles!)

private struct OrderFilterSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var filterStatus: OrderStatus?
    @Binding var filterOrderType: OrderType?
    @Binding var filterPayment: PaymentMethod?
    @Binding var datePreset: QuickDatePreset
    @Binding var startDate: Date
    @Binding var endDate: Date
    @Binding var shiftPreset: QuickShiftPreset
    @Binding var startHour: Int
    @Binding var endHour: Int

    var body: some View {
        NavigationStack {
            Form {
                Section("Ngày giao (1 chạm)") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(QuickDatePreset.allCases) { p in
                                chip(p.rawValue, active: datePreset == p) { datePreset = p }
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    if datePreset == .custom {
                        DatePicker("Từ ngày", selection: $startDate, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "vi_VN"))
                        DatePicker("Đến ngày", selection: $endDate, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "vi_VN"))
                    }
                }

                Section("Khung giờ / Ca giao (1 chạm)") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(QuickShiftPreset.allCases) { s in
                                chip(s.rawValue, active: shiftPreset == s) { shiftPreset = s }
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    if shiftPreset == .custom {
                        Stepper("Từ giờ: \(String(format: "%02d:00", startHour))", value: $startHour, in: 0...23)
                        Stepper("Đến giờ: \(String(format: "%02d:59", endHour))", value: $endHour, in: startHour...23)
                    }
                }

                Section("Phân loại") {
                    Picker("Loại đơn", selection: $filterOrderType) {
                        Text("Tất cả").tag(OrderType?.none)
                        ForEach(OrderType.allCases) { t in Text(t.displayName).tag(OrderType?.some(t)) }
                    }
                    Picker("Thanh toán", selection: $filterPayment) {
                        Text("Tất cả").tag(PaymentMethod?.none)
                        ForEach(PaymentMethod.allCases) { p in Text(p.displayName).tag(PaymentMethod?.some(p)) }
                    }
                    Picker("Trạng thái", selection: $filterStatus) {
                        Text("Tất cả").tag(OrderStatus?.none)
                        ForEach(OrderStatus.allCases) { s in Text(s.displayName).tag(OrderStatus?.some(s)) }
                    }
                }
            }
            .navigationTitle("Lọc Ngày & Giờ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xóa lọc") {
                        filterStatus = nil
                        filterOrderType = nil
                        filterPayment = nil
                        datePreset = .all
                        shiftPreset = .allDay
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Áp dụng") { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? Color.accentColor : Color(.secondarySystemBackground))
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
