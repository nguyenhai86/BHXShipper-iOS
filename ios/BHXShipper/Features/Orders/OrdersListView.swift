import SwiftUI
import UIKit

enum QuickDatePreset: String, CaseIterable, Identifiable {
    case today = "Hôm nay"
    case yesterday = "Hôm qua"
    case last7Days = "7 ngày"
    case all = "Tất cả"
    case custom = "Chọn ngày"

    var id: String { rawValue }
}

enum QuickShiftPreset: String, CaseIterable, Identifiable {
    case allDay = "Cả ngày"
    case morning = "Sáng"
    case afternoon = "Chiều"
    case evening = "Tối"
    case custom = "Tùy giờ"

    var id: String { rawValue }
}

enum OrdersSectionMode: String, CaseIterable, Identifiable {
    case orders = "Đơn hàng"
    case complaints = "Phản ánh"
    var id: String { rawValue }
}

struct OrdersListView: View {
    @EnvironmentObject private var store: AppStore

    @State private var sectionMode: OrdersSectionMode = .orders
    @State private var searchText: String = ""
    @State private var filterStatus: OrderStatus? = nil
    @State private var filterOnlyUnpaidByCustomer: Bool = false
    @State private var filterOnlyDistanceComplaints: Bool = false
    @State private var filterOrderType: OrderType? = nil
    @State private var filterPayment: PaymentMethod? = nil

    @State private var datePreset: QuickDatePreset = .today
    @State private var startDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var endDate: Date = Date()
    @State private var shiftPreset: QuickShiftPreset = .allDay
    @State private var startHour: Int = 6
    @State private var endHour: Int = 22
    @State private var showFilterSheet: Bool = false

    @State private var isBatchMode: Bool = false
    @State private var selectedIdsForHandover: Set<String> = []
    @State private var showBatchHandoverSheet: Bool = false
    @State private var showBatchCollageSheet: Bool = false
    @State private var quickHandoverOrder: Order? = nil
    @State private var quickHouseCameraCustomer: Customer? = nil
    @State private var quickGPSConfirmCustomer: Customer? = nil
    @State private var quickPickerTargetOrder: Order? = nil
    @State private var quickPendingGPSAction: Bool = false
    @State private var showCockpitForSelected: Bool = false
    @State private var cockpitSelectedOrderIds: [String]? = nil

    private let quickDateTabs: [QuickDatePreset] = [
        .today, .yesterday, .last7Days, .all
    ]

    private let quickStatuses: [OrderStatus] = [
        .pendingHandover, .handedOver, .paidOnline, .recordedOnly
    ]

    private func matchesDatePreset(_ order: Order) -> Bool {
        let cal = Calendar.current
        switch datePreset {
        case .all:
            return true
        case .today:
            return cal.isDateInToday(order.deliveryTime)
        case .yesterday:
            return cal.isDateInYesterday(order.deliveryTime)
        case .last7Days:
            let s = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date())) ?? Date()
            return order.deliveryTime >= s
        case .custom:
            let sDay = cal.startOfDay(for: startDate)
            let eDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: endDate)) ?? endDate
            return order.deliveryTime >= sDay && order.deliveryTime < eDay
        }
    }

    private var dateScopedOrders: [Order] {
        store.orders.filter { matchesDatePreset($0) }
    }

    private var filteredOrders: [Order] {
        let normQuery = searchText.vietnameseNormalized
        let digitsOnly = searchText.filter { $0.isNumber }
        let cal = Calendar.current

        return dateScopedOrders.filter { order in
            if filterOnlyUnpaidByCustomer && !order.isCustomerOwing { return false }
            if filterOnlyDistanceComplaints && !order.needsDistanceComplaint { return false }
            if let st = filterStatus, order.status != st { return false }
            if let ot = filterOrderType, order.orderType != ot { return false }
            if let pm = filterPayment, order.paymentMethod != pm { return false }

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
                let haystack = store.orderSearchIndex[order.id] ?? order.invoiceCode.vietnameseNormalized
                if !haystack.contains(normQuery) { return false }
            }

            return true
        }
    }

    private var preferredQuickCashier: Cashier? {
        store.activeCashiers.first { $0.name.vietnameseNormalized.contains("qr") }
            ?? store.activeCashiers.first { !$0.isSafeDeposit }
    }

    private var batchEligibleOrders: [Order] {
        filteredOrders
    }

    private var hasExtraFilters: Bool {
        filterOrderType != nil || filterPayment != nil || datePreset == .custom || shiftPreset != .allDay || filterStatus == .cancelled
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Thanh chuyển 1 chạm: Danh sách đơn hàng | Phản ánh lệch km cuối tháng
                HStack(spacing: 6) {
                    modeSegmentButton(
                        mode: .orders,
                        title: "Đơn hàng",
                        icon: "doc.text.fill",
                        badge: 0
                    )
                    modeSegmentButton(
                        mode: .complaints,
                        title: "Phản ánh cuối tháng",
                        icon: "flag.fill",
                        badge: store.unresolvedDistanceComplaintCount
                    )
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 4)

                if sectionMode == .complaints {
                    DistanceComplaintsView(isSheet: false)
                } else {
                // Quick Date Tabs (Mặc định: Hôm nay)
                HStack(spacing: 4) {
                    ForEach(quickDateTabs) { tab in
                        let isActive = datePreset == tab
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                datePreset = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.caption.weight(isActive ? .bold : .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isActive ? BHXTheme.accentColor(for: store.settings.visualVibe) : Color.clear)
                                )
                                .foregroundColor(isActive ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .bhxModernCard(cornerRadius: 11)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 2)

                // Status chips (Icon-first)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        statusChip("Tất cả (\(dateScopedOrders.count))", icon: nil, active: filterStatus == nil && !filterOnlyUnpaidByCustomer && !filterOnlyDistanceComplaints) {
                            filterStatus = nil
                            filterOnlyUnpaidByCustomer = false
                            filterOnlyDistanceComplaints = false
                        }
                        let unpaidCount = dateScopedOrders.filter { $0.isCustomerOwing }.count
                        Button {
                            filterOnlyUnpaidByCustomer.toggle()
                            if filterOnlyUnpaidByCustomer {
                                filterStatus = nil
                                filterOnlyDistanceComplaints = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .font(.caption2)
                                Text(unpaidCount > 0 ? "Khách nợ (\(unpaidCount))" : "Khách nợ")
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(filterOnlyUnpaidByCustomer ? Color.red : (unpaidCount > 0 ? Color.red.opacity(0.14) : Color.primary.opacity(0.08)))
                            .foregroundColor(filterOnlyUnpaidByCustomer ? .white : (unpaidCount > 0 ? .red : .primary))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        let complaintCount = dateScopedOrders.filter { $0.needsDistanceComplaint }.count
                        Button {
                            filterOnlyDistanceComplaints.toggle()
                            if filterOnlyDistanceComplaints {
                                filterStatus = nil
                                filterOnlyUnpaidByCustomer = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "flag.fill")
                                    .font(.caption2)
                                Text(complaintCount > 0 ? "Phản ánh km (\(complaintCount))" : "Phản ánh km")
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(filterOnlyDistanceComplaints ? BHXTheme.neonAmber : (complaintCount > 0 ? BHXTheme.neonAmber.opacity(0.16) : Color.primary.opacity(0.08)))
                            .foregroundColor(filterOnlyDistanceComplaints ? .white : (complaintCount > 0 ? BHXTheme.neonAmber : .primary))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        ForEach(quickStatuses) { st in
                            statusChip(st.displayName, icon: st.iconName, active: filterStatus == st && !filterOnlyUnpaidByCustomer && !filterOnlyDistanceComplaints) {
                                filterOnlyUnpaidByCustomer = false
                                filterOnlyDistanceComplaints = false
                                filterStatus = (filterStatus == st) ? nil : st
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                if hasExtraFilters {
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill")
                            .foregroundColor(.accentColor)
                        Text(filterSummaryText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            resetFilters()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }

                let shownList = isBatchMode ? batchEligibleOrders : filteredOrders
                if shownList.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 38))
                            .foregroundColor(.secondary)
                        Text(
                            isBatchMode
                                ? "Không có đơn chờ nộp"
                                : (datePreset == .today ? "Hôm nay chưa có đơn hàng" : "Chưa có đơn hàng")
                        )
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.secondary)
                        if !isBatchMode && datePreset != .all && !store.orders.isEmpty {
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    datePreset = .all
                                }
                            } label: {
                                Label("Xem tất cả (\(store.orders.count) đơn)", systemImage: "tray.full")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(.accentColor)
                        }
                        if !isBatchMode && store.settings.isSupabaseConfigured && (datePreset == .all || datePreset == .custom || datePreset == .last7Days) && store.hasMoreOlderOrdersOnCloud {
                            Button {
                                Task { await store.loadOlderOrdersFromCloud() }
                            } label: {
                                HStack(spacing: 6) {
                                    if store.isLoadingOlderOrders {
                                        ProgressView().scaleEffect(0.75)
                                    } else {
                                        Image(systemName: "icloud.and.arrow.down")
                                    }
                                    Text(store.isLoadingOlderOrders ? "Đang tải đơn cũ..." : "Tải thêm đơn cũ hơn từ Cloud")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.isLoadingOlderOrders)
                        }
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
                                        OrderRowCard(order: order, linkedCustomer: store.customer(forOrder: order))
                                    }
                                }
                                .buttonStyle(.plain)
                                .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                                .listRowBackground(Color.clear)
                            } else {
                                NavigationLink {
                                    OrderDetailView(orderId: order.id)
                                } label: {
                                    OrderRowCard(order: order, linkedCustomer: store.customer(forOrder: order))
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                    if order.needsCashHandover {
                                        if let quickCashier = preferredQuickCashier {
                                            Button {
                                                store.handoverOrders(
                                                    orderIds: [order.id],
                                                    cashier: quickCashier,
                                                    collageImage: nil
                                                )
                                            } label: {
                                                Label(quickCashier.name, systemImage: "checkmark.seal.fill")
                                            }
                                            .tint(.green)
                                        }

                                        Button {
                                            quickHandoverOrder = order
                                        } label: {
                                            Label(
                                                order.paymentMethod == .bankTransferShipper ? "Đưa két" : "Chọn thu ngân",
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
                                            store.showToast("Chuyển CK cá nhân → Đưa két")
                                        } label: {
                                            Label("CK cá nhân", systemImage: "arrow.left.arrow.right")
                                        }
                                        .tint(.purple)
                                    }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    let linkedCust = store.customer(forOrder: order)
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
                                            store.showToast("Đã copy \(quickPhone)")
                                        } label: {
                                            Label("Copy", systemImage: "doc.on.doc")
                                        }
                                        .tint(.blue)
                                    } else if !order.invoiceCode.isEmpty {
                                        Button {
                                            UIPasteboard.general.string = order.invoiceCode
                                            store.showToast("Đã copy \(order.invoiceCode)")
                                        } label: {
                                            Label("OV", systemImage: "doc.on.doc")
                                        }
                                        .tint(.indigo)
                                    }
                                }
                                .contextMenu {
                                    if order.status == .cancelled {
                                        Button {
                                            store.restoreCancelledOrder(order)
                                        } label: {
                                            Label("Khôi phục đơn", systemImage: "arrow.uturn.backward.circle")
                                        }
                                    }
                                    Button {
                                        handleQuickGPSFromList(for: order)
                                    } label: {
                                        Label("Lưu GPS tại đây cho khách", systemImage: "location.fill")
                                    }
                                    Button {
                                        handleQuickHousePhotoFromList(for: order)
                                    } label: {
                                        Label("Chụp ảnh nhà khách", systemImage: "camera.fill")
                                    }
                                    if order.status != .cancelled && (order.collectAmount > 0 || order.totalAmount > 0) {
                                        Button {
                                            store.toggleOrderCustomerPaid(order)
                                        } label: {
                                            Label(
                                                order.customerPaid ? "Đánh dấu khách chưa trả" : "Khách đã trả tiền",
                                                systemImage: order.customerPaid ? "exclamationmark.circle" : "checkmark.circle.fill"
                                            )
                                        }
                                    }
                                    Button {
                                        BHXHaptic.light()
                                        store.toggleOrderDistanceComplaint(order)
                                    } label: {
                                        Label(
                                            order.needsDistanceComplaint ? "Bỏ phản ánh lệch km" : "Tích phản ánh lệch km",
                                            systemImage: order.needsDistanceComplaint ? "flag.slash" : "flag.fill"
                                        )
                                    }
                                    if !order.invoiceCode.isEmpty {
                                        Button {
                                            UIPasteboard.general.string = order.invoiceCode
                                            store.showToast("Đã copy \(order.invoiceCode)")
                                        } label: {
                                            Label("Copy OV", systemImage: "doc.on.doc")
                                        }
                                    }
                                    if !order.deliveryCode.isEmpty {
                                        Button {
                                            UIPasteboard.general.string = order.deliveryCode
                                            store.showToast("Đã copy \(order.deliveryCode)")
                                        } label: {
                                            Label("Copy ĐGH", systemImage: "doc.on.doc")
                                        }
                                    }
                                }
                                .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                                .listRowBackground(Color.clear)
                            }
                        }

                        if !isBatchMode && store.settings.isSupabaseConfigured && (datePreset == .all || datePreset == .custom || datePreset == .last7Days) {
                            VStack(spacing: 6) {
                                Text("Mặc định đồng bộ 7 ngày gần đây để chạy siêu nhanh")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                if store.hasMoreOlderOrdersOnCloud {
                                    Button {
                                        Task { await store.loadOlderOrdersFromCloud() }
                                    } label: {
                                        HStack(spacing: 6) {
                                            if store.isLoadingOlderOrders {
                                                ProgressView().scaleEffect(0.75)
                                            } else {
                                                Image(systemName: "icloud.and.arrow.down")
                                            }
                                            Text(store.isLoadingOlderOrders ? "Đang tải thêm đơn cũ..." : "Tải thêm đơn cũ hơn từ Cloud (+80 đơn)")
                                                .font(.caption.weight(.bold))
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(BHXTheme.neonCyan)
                                    .disabled(store.isLoadingOlderOrders)
                                } else {
                                    Text("Đã tải hết lịch sử đơn trên Cloud")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.vertical, 6)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }

                        Color.clear
                            .frame(height: isBatchMode ? 16 : 92)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        if store.settings.isSupabaseConfigured {
                            await store.pullFromCloud()
                        }
                    }
                }

                if isBatchMode {
                    let chosenOrders = batchEligibleOrders.filter { selectedIdsForHandover.contains($0.id) }
                    let chosenCashOrders = chosenOrders.filter { $0.needsCashHandover }
                    let totalCash = chosenCashOrders.reduce(0) { $0 + $1.collectAmount }

                    HStack(spacing: 8) {
                        Button(selectedIdsForHandover.count == batchEligibleOrders.count ? "Bỏ hết" : "Chọn hết") {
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
                                .monospacedDigit()
                                .foregroundColor(.orange)
                        }

                        Spacer()

                        Button {
                            BHXHaptic.medium()
                            cockpitSelectedOrderIds = chosenOrders.map { $0.id }
                            showCockpitForSelected = true
                        } label: {
                            Image(systemName: "bicycle")
                        }
                        .buttonStyle(.bordered)
                        .tint(BHXTheme.emerald)
                        .disabled(chosenOrders.isEmpty)
                        .accessibilityLabel("Đi giao các đơn đã chọn")

                        Button {
                            openMultiStopRoute(for: chosenOrders)
                        } label: {
                            Image(systemName: "map.fill")
                        }
                        .buttonStyle(.bordered)
                        .tint(.blue)
                        .disabled(chosenOrders.isEmpty)
                        .accessibilityLabel("Lộ trình Google Maps")

                        Button {
                            showBatchCollageSheet = true
                        } label: {
                            Image(systemName: "photo.stack")
                        }
                        .buttonStyle(.bordered)
                        .disabled(chosenOrders.filter { $0.status != .cancelled }.isEmpty)

                        Button {
                            showBatchHandoverSheet = true
                        } label: {
                            Label("Nộp", systemImage: "banknote.fill")
                                .font(.subheadline.weight(.bold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(chosenCashOrders.isEmpty)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .padding(.bottom, 74)
                    .background(Color(.systemBackground).shadow(color: .black.opacity(0.08), radius: 5, y: -2))
                }
                }
            }
            .bhxAuroraScreen()
            .navigationTitle(sectionMode == .complaints ? "Phản ánh cuối tháng" : "Đơn hàng")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Tên, SĐT, mã OV...")
            .toolbar {
                if sectionMode == .orders {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            withAnimation {
                                isBatchMode.toggle()
                                selectedIdsForHandover.removeAll()
                            }
                        } label: {
                            if isBatchMode {
                                Text("Xong").fontWeight(.bold)
                            } else {
                                Label("Chọn", systemImage: "checklist")
                            }
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            showFilterSheet = true
                        } label: {
                            Image(systemName: hasExtraFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: $showCockpitForSelected) {
                DeliveryCockpitView(initialTab: .cockpit, initialOrderIds: cockpitSelectedOrderIds)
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
                let chosen = batchEligibleOrders.filter { selectedIdsForHandover.contains($0.id) && $0.needsCashHandover }
                CashierHandoverSheet(ordersToHandover: chosen) {
                    isBatchMode = false
                    selectedIdsForHandover.removeAll()
                }
            }
            .sheet(isPresented: $showBatchCollageSheet) {
                let chosen = batchEligibleOrders.filter { selectedIdsForHandover.contains($0.id) && $0.status != .cancelled }
                ReceiptCollageSheet(
                    orders: chosen,
                    title: "NỘP GỘP \(Date().shortDateVN)",
                    allowScopeFilter: false
                )
            }
            .sheet(item: $quickHandoverOrder) { ord in
                CashierHandoverSheet(ordersToHandover: [ord])
            }
            .sheet(item: $quickPickerTargetOrder) { ord in
                OrderCustomerPickerSheet(
                    order: ord,
                    selectedCustomerId: ord.customerId,
                    onSelect: { cust in
                        store.assignCustomer(cust, to: ord)
                        if quickPendingGPSAction {
                            requestOrConfirmListGPS(for: cust)
                        } else {
                            quickHouseCameraCustomer = cust
                        }
                    }
                )
            }
            .fullScreenCover(item: $quickHouseCameraCustomer) { cust in
                MultiCaptureCameraView(
                    maxPhotos: 10,
                    hintText: "Chạm lấy nét • Chụp liên tiếp đầu hẻm, cổng, mặt tiền nhà"
                ) { images in
                    _ = store.addCustomerPhotos(images, for: cust)
                }
            }
            .alert(
                "Khách đã có GPS",
                isPresented: Binding(
                    get: { quickGPSConfirmCustomer != nil },
                    set: { if !$0 { quickGPSConfirmCustomer = nil } }
                )
            ) {
                Button("Cập nhật vị trí mới") {
                    if let target = quickGPSConfirmCustomer {
                        quickGPSConfirmCustomer = nil
                        captureListGPS(for: target)
                    }
                }
                Button("Giữ GPS cũ", role: .cancel) {
                    quickGPSConfirmCustomer = nil
                }
            } message: {
                Text("Cập nhật lại tọa độ nhà khách bằng vị trí hiện tại của bạn?")
            }
        }
    }

    private func handleQuickGPSFromList(for order: Order) {
        if let cust = store.resolveOrCreateCustomer(for: order) {
            requestOrConfirmListGPS(for: cust)
        } else {
            quickPendingGPSAction = true
            quickPickerTargetOrder = order
        }
    }

    private func handleQuickHousePhotoFromList(for order: Order) {
        if let cust = store.resolveOrCreateCustomer(for: order) {
            quickHouseCameraCustomer = cust
        } else {
            quickPendingGPSAction = false
            quickPickerTargetOrder = order
        }
    }

    private func requestOrConfirmListGPS(for customer: Customer) {
        if customer.hasCoordinates {
            quickGPSConfirmCustomer = customer
        } else {
            captureListGPS(for: customer)
        }
    }

    private func captureListGPS(for customer: Customer) {
        Task {
            do {
                let coord = try await LocationService.shared.requestCurrentLocation()
                store.updateCustomerGPS(customer, latitude: coord.latitude, longitude: coord.longitude)
            } catch {
                store.showToast(error.localizedDescription)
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

    private func openMultiStopRoute(for selectedOrders: [Order]) {
        let stops: [(latitude: Double?, longitude: Double?, address: String)] = selectedOrders.map { order in
            let cust = store.customer(forOrder: order)
            let addr = !order.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? order.deliveryAddress
                : (cust?.address ?? "")
            return (cust?.latitude, cust?.longitude, addr)
        }
        let count = ExternalAppsHelper.openGoogleMapsMultiStopRoute(stops: stops)
        if count == 0 {
            store.showToast("Các đơn đã chọn chưa có địa chỉ / GPS")
        } else {
            store.showToast("Mở lộ trình \(count) điểm trên Google Maps")
        }
    }

    private func modeSegmentButton(mode: OrdersSectionMode, title: String, icon: String, badge: Int) -> some View {
        let isActive = sectionMode == mode
        let tint: Color = (mode == .complaints) ? BHXTheme.neonAmber : BHXTheme.accentColor(for: store.settings.visualVibe)
        return Button {
            BHXHaptic.light()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                sectionMode = mode
                if mode == .complaints {
                    isBatchMode = false
                    selectedIdsForHandover.removeAll()
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption.weight(.bold))
                Text(title)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 10, weight: .heavy))
                        .monospacedDigit()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(isActive ? Color.white.opacity(0.28) : BHXTheme.neonAmber)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isActive ? tint : Color.clear)
            )
            .foregroundColor(isActive ? .white : .primary)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isActive ? Color.white.opacity(0.32) : Color.primary.opacity(0.12), lineWidth: 0.9)
            )
        }
        .buttonStyle(.plain)
    }

    private func statusChip(_ title: String, icon: String?, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.caption2)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? BHXTheme.accentColor(for: store.settings.visualVibe) : Color.primary.opacity(0.08))
            .foregroundColor(active ? .white : .primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var filterSummaryText: String {
        var parts: [String] = []
        if datePreset == .custom {
            parts.append("\(startDate.shortDateVN)–\(endDate.shortDateVN)")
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
        datePreset = .today
        shiftPreset = .allDay
    }
}

// MARK: - Icon-First Order Row Card (Ưu tiên Tên khách hàng, KHÔNG hiện icon Cloud)

struct OrderRowCard: View {
    let order: Order
    let linkedCustomer: Customer?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Group {
                if Calendar.current.isDateInToday(order.deliveryTime),
                   let img = ImageStorageService.shared.loadThumbnail(relativePath: order.localImagePath, maxPixelSize: 180) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color(.tertiarySystemFill)
                        Image(systemName: order.orderType.iconName)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .frame(width: 44, height: 58)
            .clipped()
            .cornerRadius(8)

            VStack(alignment: .leading, spacing: 4) {
                // Dòng 1: Tên khách hàng (in đậm ưu tiên) + Số tiền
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

                let isZeroCKStore = order.status == .paidOnline || (order.paymentMethod == .bankTransferStore && order.collectAmount == 0)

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
                    Text(isZeroCKStore ? "CK 0đ" : order.collectAmount.vndFormatted)
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(order.needsCashHandover ? (order.paymentMethod == .bankTransferShipper ? .purple : .orange) : (isZeroCKStore ? .blue : .primary))
                }

                // Dòng 2: Rút gọn Mã OV (•••6 số cuối) thoáng mắt + Giờ giao monospaced
                let compactOV: String = {
                    if !order.invoiceCode.isEmpty {
                        if order.invoiceCode.count >= 10 {
                            return "•••\(order.invoiceCode.suffix(6))"
                        }
                        return order.invoiceCode
                    }
                    if !order.deliveryCode.isEmpty {
                        return "ĐGH •••\(order.deliveryCode.suffix(6))"
                    }
                    return order.summary
                }()
                HStack(spacing: 5) {
                    if !compactOV.isEmpty && compactOV != customerTitle {
                        Text(compactOV)
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(order.deliveryTime.shortTimeVN)
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.secondary)
                }

                // Dòng 3: Icon trạng thái + thu ngân (gọn tối đa)
                HStack(spacing: 6) {
                    HStack(spacing: 3) {
                        Image(systemName: order.status.iconName)
                        Text(order.status.displayName)
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(order.status.color)

                    if order.paymentMethod == .bankTransferShipper {
                        Image(systemName: "arrow.left.arrow.right.circle.fill")
                            .font(.caption2)
                            .foregroundColor(.purple)
                    }
                    if !order.cashierName.isEmpty {
                        Text("• \(order.cashierName)")
                            .font(.caption2.weight(.medium))
                            .foregroundColor(.green)
                            .lineLimit(1)
                    }
                    if order.isCustomerOwing {
                        HStack(spacing: 2) {
                            Image(systemName: "exclamationmark.circle.fill")
                            Text("Khách nợ")
                        }
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.red.opacity(0.14))
                        .foregroundColor(.red)
                        .clipShape(Capsule())
                    }
                    if order.needsDistanceComplaint {
                        let tint: Color = order.distanceComplaintResolved ? BHXTheme.neonEmerald : BHXTheme.neonAmber
                        let label: String = {
                            if let s = order.systemDistanceKm, let a = order.actualDistanceKm {
                                let sTxt = s.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(s))" : String(format: "%.1f", s)
                                let aTxt = a.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(a))" : String(format: "%.1f", a)
                                return "\(sTxt)→\(aTxt)km"
                            }
                            return order.distanceComplaintResolved ? "Đã PA km" : "Lệch km"
                        }()
                        HStack(spacing: 2) {
                            Image(systemName: "flag.fill")
                            Text(label)
                        }
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(tint.opacity(0.16))
                        .foregroundColor(tint)
                        .clipShape(Capsule())
                    }
                    Spacer()
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 11)
        .padding(.vertical, 9)
        .bhxModernCard(
            cornerRadius: 15,
            accentStrip: order.isCustomerOwing
                ? .red
                : (order.needsCashHandover ? (order.paymentMethod == .bankTransferShipper ? .purple : .orange) : order.status.color)
        )
    }
}

// MARK: - 1-Tap Filter Sheet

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
                Section("Ngày") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(QuickDatePreset.allCases) { p in
                                chip(p.rawValue, active: datePreset == p) { datePreset = p }
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    if datePreset == .custom {
                        DatePicker("Từ", selection: $startDate, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "vi_VN"))
                        DatePicker("Đến", selection: $endDate, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "vi_VN"))
                    }
                }

                Section("Ca") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(QuickShiftPreset.allCases) { s in
                                chip(s.rawValue, active: shiftPreset == s) { shiftPreset = s }
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    if shiftPreset == .custom {
                        Stepper("Từ: \(String(format: "%02d:00", startHour))", value: $startHour, in: 0...23)
                        Stepper("Đến: \(String(format: "%02d:59", endHour))", value: $endHour, in: startHour...23)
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
            .navigationTitle("Lọc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xóa") {
                        filterStatus = nil
                        filterOrderType = nil
                        filterPayment = nil
                        datePreset = .today
                        shiftPreset = .allDay
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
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
