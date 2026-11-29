import SwiftUI

struct OrdersListView: View {
    @EnvironmentObject private var store: AppStore

    @State private var searchText: String = ""
    @State private var filterStatus: OrderStatus? = nil
    @State private var filterOrderType: OrderType? = nil
    @State private var filterPayment: PaymentMethod? = nil

    // Lọc theo ngày & khung giờ giao
    @State private var useDateRange: Bool = false
    @State private var startDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var endDate: Date = Date()
    @State private var useTimeRange: Bool = false
    @State private var startHour: Int = 6
    @State private var endHour: Int = 22
    @State private var showFilterSheet: Bool = false

    // Chế độ nộp gộp nhiều đơn
    @State private var isBatchMode: Bool = false
    @State private var selectedIdsForHandover: Set<String> = []
    @State private var showBatchHandoverSheet: Bool = false
    @State private var showBatchCollageSheet: Bool = false
    @State private var showQuickSearch: Bool = false

    private var filteredOrders: [Order] {
        let normQuery = searchText.vietnameseNormalized
        let cal = Calendar.current

        return store.orders.filter { order in
            if let st = filterStatus, order.status != st { return false }
            if let ot = filterOrderType, order.orderType != ot { return false }
            if let pm = filterPayment, order.paymentMethod != pm { return false }

            if useDateRange {
                let sDay = cal.startOfDay(for: startDate)
                let eDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: endDate)) ?? endDate
                if order.deliveryTime < sDay || order.deliveryTime >= eDay { return false }
            }

            if useTimeRange {
                let hour = cal.component(.hour, from: order.deliveryTime)
                if hour < startHour || hour > endHour { return false }
            }

            if !normQuery.isEmpty {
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

    private var activeFilterCount: Int {
        var count = 0
        if filterStatus != nil { count += 1 }
        if filterOrderType != nil { count += 1 }
        if filterPayment != nil { count += 1 }
        if useDateRange { count += 1 }
        if useTimeRange { count += 1 }
        return count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Quick Status Filter Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        statusChip(title: "Tất cả (\(store.orders.count))", isSelected: filterStatus == nil) {
                            filterStatus = nil
                        }
                        ForEach(OrderStatus.allCases) { st in
                            statusChip(title: st.displayName, isSelected: filterStatus == st) {
                                filterStatus = (filterStatus == st) ? nil : st
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                if activeFilterCount > 0 {
                    HStack {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill")
                            .foregroundColor(.accentColor)
                        Text(filterSummaryText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Button("Xóa lọc") {
                            resetFilters()
                        }
                        .font(.caption.weight(.bold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }

                if filteredOrders.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 44))
                            .foregroundColor(.secondary)
                        Text("Không tìm thấy đơn hàng phù hợp")
                            .font(.headline)
                        Text("Thử đổi từ khóa hoặc bộ lọc ngày/giờ.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(isBatchMode ? batchEligibleOrders : filteredOrders) { order in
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
                                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                                .listRowBackground(Color.clear)
                            } else {
                                NavigationLink {
                                    OrderDetailView(orderId: order.id)
                                } label: {
                                    OrderRowCard(order: order, linkedCustomer: store.customer(forId: order.customerId))
                                }
                                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                                .listRowBackground(Color.clear)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .background(Color(.systemGroupedBackground))
                }

                // Sticky Bottom Bar for Batch Handover
                if isBatchMode {
                    let chosenOrders = batchEligibleOrders.filter { selectedIdsForHandover.contains($0.id) }
                    let totalCash = chosenOrders.reduce(0) { $0 + $1.collectAmount }

                    HStack(spacing: 12) {
                        Button {
                            if selectedIdsForHandover.count == batchEligibleOrders.count {
                                selectedIdsForHandover.removeAll()
                            } else {
                                selectedIdsForHandover = Set(batchEligibleOrders.map { $0.id })
                            }
                        } label: {
                            Text(selectedIdsForHandover.count == batchEligibleOrders.count ? "Bỏ chọn" : "Chọn hết")
                                .font(.subheadline.weight(.semibold))
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(chosenOrders.count) đơn đã chọn")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(totalCash.vndFormatted)
                                .font(.headline.weight(.bold))
                                .foregroundColor(.orange)
                        }

                        Spacer()

                        Button {
                            showBatchCollageSheet = true
                        } label: {
                            Image(systemName: "photo.stack")
                                .font(.subheadline.weight(.bold))
                        }
                        .buttonStyle(.bordered)
                        .disabled(chosenOrders.isEmpty)

                        Button("Giao thu ngân") {
                            showBatchHandoverSheet = true
                        }
                        .font(.subheadline.weight(.bold))
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(chosenOrders.isEmpty)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.systemBackground).shadow(color: .black.opacity(0.08), radius: 5, y: -2))
                }
            }
            .navigationTitle("Đơn hàng")
            .searchable(text: $searchText, prompt: "Tìm Số CT (OV...), mã ĐGH, 4 số cuối, thu ngân...")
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
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        showQuickSearch = true
                    } label: {
                        Image(systemName: "magnifyingglass.circle.fill")
                    }
                    Button {
                        showFilterSheet = true
                    } label: {
                        Image(systemName: activeFilterCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .sheet(isPresented: $showFilterSheet) {
                OrderFilterSheet(
                    filterOrderType: $filterOrderType,
                    filterPayment: $filterPayment,
                    useDateRange: $useDateRange,
                    startDate: $startDate,
                    endDate: $endDate,
                    useTimeRange: $useTimeRange,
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
                    title: "HÓA ĐƠN NỘP GỘP — \(Date().shortDateVN)",
                    subtitle: "Đã chọn \(chosen.count) đơn chờ nộp thu ngân",
                    allowScopeFilter: false
                )
            }
            .sheet(isPresented: $showQuickSearch) {
                QuickSearchView(initialMode: .orders)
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

    private func statusChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor : Color(.secondarySystemBackground))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var filterSummaryText: String {
        var parts: [String] = []
        if useDateRange { parts.append("\(startDate.shortDateVN) – \(endDate.shortDateVN)") }
        if useTimeRange { parts.append(String(format: "%02d:00–%02d:59", startHour, endHour)) }
        if let ot = filterOrderType { parts.append(ot.shortLabel) }
        if let pm = filterPayment { parts.append(pm.shortLabel) }
        if let st = filterStatus { parts.append(st.displayName) }
        return parts.joined(separator: " • ")
    }

    private func resetFilters() {
        filterStatus = nil
        filterOrderType = nil
        filterPayment = nil
        useDateRange = false
        useTimeRange = false
    }
}

// MARK: - Reusable Order Row Card

struct OrderRowCard: View {
    let order: Order
    let linkedCustomer: Customer?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Receipt Thumbnail
            Group {
                if let img = ImageStorageService.shared.loadImage(relativePath: order.localImagePath) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color(.tertiarySystemFill)
                        Image(systemName: order.orderType == .storePickup ? "building.2" : "doc.text")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .frame(width: 56, height: 74)
            .clipped()
            .cornerRadius(8)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(!order.invoiceCode.isEmpty ? order.invoiceCode : (!order.deliveryCode.isEmpty ? "ĐGH: \(order.deliveryCode)" : "Đơn chưa có mã"))
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Spacer()
                    Text(order.status == .paidOnline ? "CK 0đ" : order.collectAmount.vndFormatted)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(order.needsCashHandover ? .orange : (order.status == .paidOnline ? .blue : .primary))
                }

                if order.status == .paidOnline && order.totalAmount > 0 {
                    Text("Tổng đơn: \(order.totalAmount.vndFormatted) (Khách đã CK siêu thị)")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.blue)
                        .lineLimit(1)
                }

                if !order.summary.isEmpty {
                    Text(order.summary)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    if let cust = linkedCustomer, cust.severity == .red || cust.severity == .amber {
                        Circle()
                            .fill(cust.severity.color)
                            .frame(width: 8, height: 8)
                    }
                    let customerDisplay = linkedCustomer?.name.isEmpty == false
                        ? linkedCustomer!.name
                        : order.customerNameHint
                    if !customerDisplay.isEmpty {
                        Text(customerDisplay)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                    }
                    if !order.deliverySlot.isEmpty {
                        Text("• \(order.deliverySlot)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(order.deliveryTime.shortDateTimeVN)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                HStack(spacing: 6) {
                    OrderStatusBadge(status: order.status)
                    if order.orderType == .delivery {
                        PaymentBadge(method: order.paymentMethod)
                    }
                    Spacer()
                    if !order.cashierName.isEmpty {
                        Text("TN: \(order.cashierName)")
                            .font(.caption2.weight(.medium))
                            .foregroundColor(.green)
                    }
                    Image(systemName: order.syncStatus.iconName)
                        .font(.caption2)
                        .foregroundColor(order.syncStatus.color)
                }
            }
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }
}

// MARK: - Date & Time Range Filter Sheet

private struct OrderFilterSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var filterOrderType: OrderType?
    @Binding var filterPayment: PaymentMethod?
    @Binding var useDateRange: Bool
    @Binding var startDate: Date
    @Binding var endDate: Date
    @Binding var useTimeRange: Bool
    @Binding var startHour: Int
    @Binding var endHour: Int

    var body: some View {
        NavigationStack {
            Form {
                Section("Lọc theo Ngày giao") {
                    Toggle("Bật lọc khoảng ngày", isOn: $useDateRange)
                    if useDateRange {
                        HStack(spacing: 8) {
                            quickPreset("Hôm nay") {
                                startDate = Date(); endDate = Date()
                            }
                            quickPreset("Hôm qua") {
                                let y = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
                                startDate = y; endDate = y
                            }
                            quickPreset("7 ngày") {
                                startDate = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
                                endDate = Date()
                            }
                        }
                        DatePicker("Từ ngày", selection: $startDate, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "vi_VN"))
                        DatePicker("Đến ngày", selection: $endDate, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "vi_VN"))
                    }
                }

                Section("Lọc theo Khung giờ giao") {
                    Toggle("Bật lọc theo giờ", isOn: $useTimeRange)
                    if useTimeRange {
                        HStack(spacing: 8) {
                            quickPreset("Ca sáng (6-12h)") { startHour = 6; endHour = 12 }
                            quickPreset("Ca chiều (12-18h)") { startHour = 12; endHour = 18 }
                            quickPreset("Ca tối (18-23h)") { startHour = 18; endHour = 23 }
                        }
                        Stepper("Từ giờ: \(String(format: "%02d:00", startHour))", value: $startHour, in: 0...23)
                        Stepper("Đến giờ: \(String(format: "%02d:59", endHour))", value: $endHour, in: startHour...23)
                    }
                }

                Section("Loại đơn & Thanh toán") {
                    Picker("Loại đơn", selection: $filterOrderType) {
                        Text("Tất cả").tag(OrderType?.none)
                        ForEach(OrderType.allCases) { type in
                            Text(type.displayName).tag(OrderType?.some(type))
                        }
                    }
                    Picker("Hình thức thanh toán", selection: $filterPayment) {
                        Text("Tất cả").tag(PaymentMethod?.none)
                        ForEach(PaymentMethod.allCases) { pm in
                            Text(pm.displayName).tag(PaymentMethod?.some(pm))
                        }
                    }
                }
            }
            .navigationTitle("Lọc theo Ngày & Giờ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đặt lại") {
                        filterOrderType = nil
                        filterPayment = nil
                        useDateRange = false
                        useTimeRange = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Áp dụng") { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
    }

    private func quickPreset(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
    }
}
