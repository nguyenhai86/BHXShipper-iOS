import SwiftUI
import MapKit
import CoreLocation
import UIKit

enum DeliveryCockpitTab: String, CaseIterable, Identifiable {
    case cockpit = "Buồng lái"
    case map = "Bản đồ"
    case route = "Lộ trình"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .cockpit: return "bicycle"
        case .map: return "map.fill"
        case .route: return "list.number"
        }
    }
}

private enum TerritoryMapScope: String, CaseIterable, Identifiable {
    case activeRun = "Tuyến hôm nay"
    case allCustomers = "Địa bàn khách"
    var id: String { rawValue }
}

private enum TerritoryCustomerFilter: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case warnings = "Đỏ / Cam"
    case owing = "Đang nợ"
    case promises = "Hẹn / Nợ hàng"
    var id: String { rawValue }
}

private struct DeliveryMapPin: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let badgeText: String
    let title: String
    let subtitle: String
    let color: Color
    let isDelivered: Bool
    let orderId: String?
    let customerId: String?
}

/// Buồng lái Đi giao & Bản đồ Địa bàn V6.0:
/// - Chế độ 1 tay ngoài trời nắng (ảnh nhà, cảnh báo chó dữ/nợ cũ/nợ hàng, tiền thu phóng to, nút Gọi/Zalo mẫu/Maps/Tiền thối)
/// - Bản đồ MapKit tích hợp ghim đánh số tuyến + chế độ xem toàn bộ địa bàn khách đã lưu GPS
/// - Tối ưu tuyến gần -> xa (Nearest-Neighbor) từ vị trí hiện tại & xuất thẳng sang Google Maps nhiều điểm dừng
struct DeliveryCockpitView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let initialTab: DeliveryCockpitTab
    let initialOrderIds: [String]?

    @State private var activeTab: DeliveryCockpitTab = .cockpit
    @State private var currentOrderId: String? = nil
    @State private var showAllDoneReview: Bool = false

    // Map state (iOS 16 compatible MKCoordinateRegion)
    @State private var mapScope: TerritoryMapScope = .activeRun
    @State private var customerMapFilter: TerritoryCustomerFilter = .all
    @State private var mapRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 10.7769, longitude: 106.7009),
        span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)
    )
    @State private var selectedPinId: String? = nil
    @State private var isOptimizingRoute: Bool = false
    @State private var isCapturingGPS: Bool = false

    // Sheets & overlays
    @State private var changeCalcOrder: Order? = nil
    @State private var zaloContext: ZaloTemplateContext? = nil
    @State private var showHandoverRunSheet: Bool = false
    @State private var showAddOrdersSheet: Bool = false
    @State private var zoomImagePreview: (image: UIImage, title: String)? = nil
    @State private var cameraTargetCustomer: Customer? = nil
    @State private var pickerTargetOrder: Order? = nil
    @State private var pickerPendingGPS: Bool = false
    @State private var gpsConfirmCustomer: Customer? = nil
    @State private var detailCustomerTarget: Customer? = nil
    @State private var complaintTargetOrder: Order? = nil

    init(initialTab: DeliveryCockpitTab = .cockpit, initialOrderIds: [String]? = nil) {
        self.initialTab = initialTab
        self.initialOrderIds = initialOrderIds
        _activeTab = State(initialValue: initialTab)
    }

    private var runOrders: [Order] {
        store.activeDeliveryRunOrders
    }

    private var deliveredCount: Int {
        runOrders.filter { store.isOrderDeliveredInRun($0.id) }.count
    }

    private var remainingOrders: [Order] {
        runOrders.filter { !store.isOrderDeliveredInRun($0.id) }
    }

    private var currentOrder: Order? {
        if let id = currentOrderId, let found = runOrders.first(where: { $0.id == id }) {
            return found
        }
        return remainingOrders.first ?? runOrders.first
    }

    private var currentOrderIndex: Int {
        guard let cur = currentOrder else { return 0 }
        return runOrders.firstIndex(where: { $0.id == cur.id }) ?? 0
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Thanh chuyển 3 chế độ (Buồng lái / Bản đồ / Lộ trình)
                Picker("Chế độ", selection: $activeTab) {
                    ForEach(DeliveryCockpitTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)

                switch activeTab {
                case .cockpit:
                    cockpitTabContent
                case .map:
                    mapTabContent
                case .route:
                    routeTabContent
                }
            }
            .bhxAuroraScreen()
            .navigationTitle("Chuyến đi giao")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            optimizeRouteFromCurrentGPS()
                        } label: {
                            Label("Tối ưu tuyến gần → xa (GPS)", systemImage: "location.north.line.fill")
                        }
                        .disabled(runOrders.isEmpty || isOptimizingRoute)

                        Button {
                            openOptimizedGoogleMapsRoute()
                        } label: {
                            Label("Mở toàn tuyến Google Maps", systemImage: "map.fill")
                        }
                        .disabled(remainingOrders.isEmpty && runOrders.isEmpty)

                        Button {
                            showAddOrdersSheet = true
                        } label: {
                            Label("Chọn đơn trong chuyến", systemImage: "checklist")
                        }

                        Divider()

                        Button(role: .destructive) {
                            store.resetDeliveryRun()
                            syncCurrentSelection()
                        } label: {
                            Label("Làm mới tiến độ chuyến", systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        if isOptimizingRoute {
                            ProgressView()
                        } else {
                            Image(systemName: "ellipsis.circle.fill")
                        }
                    }
                }
            }
            .onAppear {
                store.startOrSyncDeliveryRun(orderIds: initialOrderIds)
                syncCurrentSelection()
                fitMapRegionToCurrentPins()
            }
            .onChange(of: activeTab) { newTab in
                if newTab == .map {
                    fitMapRegionToCurrentPins()
                }
            }
            .onChange(of: mapScope) { _ in
                selectedPinId = nil
                fitMapRegionToCurrentPins()
            }
            .sheet(item: $changeCalcOrder) { ord in
                let cust = store.customer(forOrder: ord)
                let name = resolvedCustomerName(order: ord, customer: cust)
                QuickChangeCalculatorSheet(
                    collectAmount: ord.collectAmount,
                    customerName: name,
                    onConfirmCollected: {
                        completeStopAndAdvance(ord, customerPaid: true)
                    }
                )
            }
            .sheet(item: $complaintTargetOrder) { ord in
                QuickDistanceComplaintSheet(order: ord)
            }
            .sheet(item: $zaloContext) { ctx in
                ZaloQuickTemplateSheet(context: ctx)
            }
            .sheet(isPresented: $showHandoverRunSheet) {
                let cashOrders = runOrders.filter { $0.needsCashHandover }
                CashierHandoverSheet(ordersToHandover: cashOrders)
            }
            .sheet(isPresented: $showAddOrdersSheet) {
                DeliveryRunOrdersPickerSheet()
            }
            .sheet(isPresented: Binding(
                get: { zoomImagePreview != nil },
                set: { if !$0 { zoomImagePreview = nil } }
            )) {
                if let item = zoomImagePreview {
                    ZoomableImageView(image: item.image, title: item.title)
                }
            }
            .sheet(item: $pickerTargetOrder) { ord in
                OrderCustomerPickerSheet(
                    order: ord,
                    selectedCustomerId: ord.customerId,
                    onSelect: { cust in
                        store.assignCustomer(cust, to: ord)
                        if pickerPendingGPS {
                            requestOrConfirmGPS(for: cust)
                        } else {
                            cameraTargetCustomer = cust
                        }
                    }
                )
            }
            .sheet(item: $detailCustomerTarget) { cust in
                NavigationStack {
                    CustomerDetailView(customerId: cust.id)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Đóng") { detailCustomerTarget = nil }
                            }
                        }
                }
            }
            .fullScreenCover(item: $cameraTargetCustomer) { cust in
                MultiCaptureCameraView(
                    maxPhotos: 10,
                    hintText: "Chạm lấy nét • Chụp đầu hẻm, cổng, mặt tiền nhà khách"
                ) { images in
                    _ = store.addCustomerPhotos(images, for: cust)
                }
            }
            .alert(
                "Khách đã có GPS",
                isPresented: Binding(
                    get: { gpsConfirmCustomer != nil },
                    set: { if !$0 { gpsConfirmCustomer = nil } }
                )
            ) {
                Button("Cập nhật GPS mới") {
                    if let target = gpsConfirmCustomer {
                        gpsConfirmCustomer = nil
                        captureGPS(for: target)
                    }
                }
                Button("Giữ GPS cũ", role: .cancel) {
                    gpsConfirmCustomer = nil
                }
            } message: {
                Text("Cập nhật lại tọa độ nhà khách bằng vị trí hiện tại của bạn?")
            }
        }
    }

    // MARK: - 1. Tab Buồng Lái (One-Handed Outdoor Riding Mode)

    @ViewBuilder
    private var cockpitTabContent: some View {
        if runOrders.isEmpty {
            VStack(spacing: 14) {
                Spacer()
                Image(systemName: "bicycle.circle.fill")
                    .font(.system(size: 56))
                    .foregroundColor(BHXTheme.emerald.opacity(0.65))
                Text("Chưa có đơn giao hàng hôm nay")
                    .font(.headline)
                Text("Hãy quét hóa đơn mới hoặc chọn đơn sẵn có để bắt đầu chuyến đi giao.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
                Button {
                    showAddOrdersSheet = true
                } label: {
                    Label("Chọn đơn vào chuyến", systemImage: "checklist")
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(.borderedProminent)
                .tint(BHXTheme.emerald)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if remainingOrders.isEmpty && !showAllDoneReview {
            allDeliveredSummaryView
        } else if let ord = currentOrder {
            activeStopCockpitView(ord)
        }
    }

    private var allDeliveredSummaryView: some View {
        let pendingCashOrders = runOrders.filter { $0.needsCashHandover }
        let totalCashToHandover = pendingCashOrders.reduce(0) { $0 + $1.collectAmount }
        let unpaidInRun = runOrders.filter { $0.isCustomerOwing }
        let totalUnpaid = unpaidInRun.reduce(0) { $0 + $1.customerOwedAmount }

        return ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 56))
                        .foregroundColor(.white)
                    Text("Hoàn thành chuyến giao!")
                        .font(.title2.weight(.bold))
                        .foregroundColor(.white)
                    Text("Đã giao xong \(deliveredCount)/\(runOrders.count) điểm trong chuyến")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.white.opacity(0.9))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .background(BHXTheme.emeraldGradient)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: BHXTheme.emerald.opacity(0.32), radius: 12, y: 6)

                HStack(spacing: 10) {
                    summaryKPI(title: "Chờ nộp shop", value: totalCashToHandover.vndFormatted, subtitle: "\(pendingCashOrders.count) đơn", color: .orange)
                    summaryKPI(title: "Khách nợ", value: totalUnpaid.vndFormatted, subtitle: "\(unpaidInRun.count) đơn", color: unpaidInRun.isEmpty ? .green : .red)
                }

                if !pendingCashOrders.isEmpty {
                    Button {
                        BHXHaptic.medium()
                        showHandoverRunSheet = true
                    } label: {
                        Label("Nộp tiền cả chuyến (\(pendingCashOrders.count) đơn • \(totalCashToHandover.vndFormatted))", systemImage: "banknote.fill")
                            .font(.headline)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(BHXTheme.amberGradient)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .shadow(color: Color.orange.opacity(0.3), radius: 8, y: 4)
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 10) {
                    Button {
                        showAllDoneReview = true
                        currentOrderId = runOrders.first?.id
                    } label: {
                        Label("Xem lại các điểm", systemImage: "eye.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        store.resetDeliveryRun()
                        syncCurrentSelection()
                    } label: {
                        Label("Chuyến mới", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                    .tint(BHXTheme.emerald)
                }
            }
            .padding(16)
        }
    }

    private func summaryKPI(title: String, value: String, subtitle: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .bhxModernCard(cornerRadius: 16)
    }

    private func activeStopCockpitView(_ order: Order) -> some View {
        let cust = store.customer(forOrder: order)
        let photos = cust.map { store.photos(for: $0) } ?? []
        let displayName = resolvedCustomerName(order: order, customer: cust)
        let phone = resolvedPhone(order: order, customer: cust)
        let address = resolvedAddress(order: order, customer: cust)
        let isDelivered = store.isOrderDeliveredInRun(order.id)
        let isZeroCKStore = order.status == .paidOnline || (order.paymentMethod == .bankTransferStore && order.collectAmount == 0)
        let isUrgent = store.isUrgentDeliveryOrder(order)
        let hasGPS = cust?.hasCoordinates ?? false

        // Kiểm tra khách có đơn nợ cũ HOẶC nợ hàng / hẹn hàng đang mở không!
        let priorDebts: [Order] = {
            guard let c = cust else { return [] }
            return store.unpaidCustomerOrders.filter { $0.customerId == c.id && $0.id != order.id }
        }()
        let openPromisesForStop: [CustomerPromise] = {
            var list = store.promises(for: order).filter { $0.isOpen }
            if let c = cust {
                let custPromises = store.promises(for: c).filter { $0.isOpen }
                for p in custPromises where !list.contains(where: { $0.id == p.id }) {
                    list.append(p)
                }
            }
            return list
        }()

        return VStack(spacing: 0) {
            // Thanh tiến độ chuyến + điều hướng điểm Trước / Sau
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Button {
                        BHXHaptic.light()
                        moveStop(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.bold))
                            .frame(width: 34, height: 34)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentOrderIndex <= 0)
                    .opacity(currentOrderIndex <= 0 ? 0.35 : 1.0)

                    VStack(spacing: 2) {
                        HStack(spacing: 6) {
                            Text("ĐIỂM \(currentOrderIndex + 1)/\(runOrders.count)")
                                .font(.caption.weight(.heavy))
                                .monospacedDigit()
                                .foregroundColor(BHXTheme.emerald)
                            if isUrgent {
                                Text("SIÊU TỐC")
                                    .font(.system(size: 10, weight: .heavy))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.red)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                            }
                            if isDelivered {
                                Label("Đã giao", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.green)
                            }
                        }
                        Text("Đã giao \(deliveredCount)/\(runOrders.count) điểm • Còn \(remainingOrders.count)")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)

                    Button {
                        BHXHaptic.light()
                        moveStop(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.bold))
                            .frame(width: 34, height: 34)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentOrderIndex >= runOrders.count - 1)
                    .opacity(currentOrderIndex >= runOrders.count - 1 ? 0.35 : 1.0)
                }

                ProgressView(value: Double(deliveredCount), total: Double(max(1, runOrders.count)))
                    .tint(BHXTheme.emerald)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .background(.ultraThinMaterial)

            ScrollView {
                VStack(spacing: 12) {
                    // 1. Cảnh báo khách (chó dữ / khó tính / bỏ bọc), nợ cũ & nợ hàng cần mang theo!
                    if let c = cust, c.hasWarning {
                        CustomerWarningBanner(customer: c)
                    }

                    if !priorDebts.isEmpty {
                        let owedSum = priorDebts.reduce(0) { $0 + $1.customerOwedAmount }
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                            Text("Khách đang nợ cũ \(priorDebts.count) đơn (\(owedSum.vndFormatted)) — nhớ nhắc thu!")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundColor(.red)
                            Spacer()
                        }
                        .padding(11)
                        .background(Color.red.opacity(0.11))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.red.opacity(0.35), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !openPromisesForStop.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: "shippingbox.fill")
                                    .foregroundColor(.purple)
                                Text("Nhắc nợ hàng / hẹn mang theo (\(openPromisesForStop.count)):")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.purple)
                            }
                            ForEach(openPromisesForStop.prefix(3)) { p in
                                Text("• \(p.itemName)\(p.note.isEmpty ? "" : " (\(p.note))")")
                                    .font(.caption)
                                    .foregroundColor(.primary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(11)
                        .background(Color.purple.opacity(0.10))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.purple.opacity(0.35), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // 2. Bảng TIỀN CẦN THU cực to (tương phản cao ngoài trời nắng — chống thu nhầm đơn CK 0đ!)
                    VStack(spacing: 8) {
                        HStack {
                            Label(
                                isZeroCKStore
                                    ? "ĐÃ CHUYỂN KHOẢN SIÊU THỊ"
                                    : (order.paymentMethod == .bankTransferShipper ? "CK CÁ NHÂN (ĐƯA KÉT)" : "THU TIỀN MẶT KHÁCH"),
                                systemImage: isZeroCKStore ? "checkmark.shield.fill" : "banknote.fill"
                            )
                            .font(.caption.weight(.heavy))
                            .tracking(0.4)
                            .foregroundColor(.white.opacity(0.92))

                            Spacer()

                            if !isZeroCKStore && order.collectAmount > 0 {
                                Button {
                                    BHXHaptic.light()
                                    changeCalcOrder = order
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "plus.forwardslash.minus")
                                        Text("Tiền thối")
                                    }
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.white.opacity(0.24))
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(alignment: .firstTextBaseline) {
                            Text(isZeroCKStore ? "0đ (KHÔNG THU)" : order.collectAmount.vndFormatted)
                                .font(.system(size: isZeroCKStore ? 26 : 36, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.white)
                            Spacer()
                        }

                        if !order.deliverySlot.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "clock.fill")
                                Text(order.deliverySlot)
                                Spacer()
                                if !order.invoiceCode.isEmpty {
                                    Text("•••\(order.invoiceCode.suffix(6))")
                                        .monospacedDigit()
                                }
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.white.opacity(0.88))
                        }
                    }
                    .padding(16)
                    .background(
                        isZeroCKStore
                            ? LinearGradient(colors: [BHXTheme.royalBlue, BHXTheme.deepIndigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                            : (order.paymentMethod == .bankTransferShipper
                                ? LinearGradient(colors: [.purple, BHXTheme.deepIndigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                                : BHXTheme.amberGradient)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: (isZeroCKStore ? Color.blue : Color.orange).opacity(0.25), radius: 10, y: 4)

                    // 3. Ảnh mặt tiền nhà & đầu hẻm khách hàng (vuốt ngang để nhìn là nhận ra nhà ngay!)
                    if !photos.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label("Ảnh nhà khách (\(photos.count))", systemImage: "house.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button {
                                    triggerQuickHouseCamera(for: order, customer: cust)
                                } label: {
                                    Label("Chụp thêm", systemImage: "camera.fill")
                                        .font(.caption2.weight(.bold))
                                        .foregroundColor(BHXTheme.emerald)
                                }
                                .buttonStyle(.plain)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(photos) { photo in
                                        if let img = ImageStorageService.shared.loadImage(relativePath: photo.localPath) {
                                            Button {
                                                zoomImagePreview = (img, "Nhà \(displayName)")
                                            } label: {
                                                Image(uiImage: img)
                                                    .resizable()
                                                    .aspectRatio(contentMode: .fill)
                                                    .frame(width: photos.count == 1 ? 320 : 210, height: 150)
                                                    .clipped()
                                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 4. Thông tin khách hàng + địa chỉ + nội dung đơn
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(displayName)
                                    .font(.title3.weight(.bold))
                                if !phone.isEmpty {
                                    Text(phone)
                                        .font(.subheadline.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundColor(.blue)
                                }
                                if !order.receiverName.isEmpty {
                                    Text("Người nhận: \(order.receiverName)\(order.receiverPhone.isEmpty ? "" : " • \(order.receiverPhone)")")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            if let c = cust {
                                Button {
                                    detailCustomerTarget = c
                                } label: {
                                    Text("Hồ sơ")
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(BHXTheme.emerald.opacity(0.14))
                                        .foregroundColor(BHXTheme.emerald)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if !address.isEmpty {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.subheadline)
                                    .foregroundColor(.blue)
                                    .padding(.top, 1)
                                Text(address)
                                    .font(.subheadline.weight(.medium))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        if !order.summary.isEmpty {
                            Divider()
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "bag.fill")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.top, 2)
                                Text(order.summary)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        if !order.note.isEmpty {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "note.text")
                                    .font(.caption)
                                    .foregroundColor(.orange)
                                    .padding(.top, 2)
                                Text(order.note)
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.orange)
                            }
                        }

                        if let c = cust, !c.loyaltyBarcode.isEmpty,
                           let barcodeImg = BarcodeService.shared.generateBarcodeImage(code: c.loyaltyBarcode, format: c.loyaltyBarcodeFormat) {
                            Divider()
                            Button {
                                zoomImagePreview = (barcodeImg, "Mã tích điểm — \(c.name)")
                            } label: {
                                Label("Hiện mã tích điểm (\(c.loyaltyBarcode))", systemImage: "barcode.viewfinder")
                                    .font(.caption.weight(.bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.purple.opacity(0.12))
                                    .foregroundColor(.purple)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .bhxModernCard(cornerRadius: 18)

                    // 5. Bộ 4 nút to 1 chạm thao tác ngoài đường
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        cockpitActionTile(
                            title: "Chỉ đường",
                            icon: "map.fill",
                            color: .blue,
                            disabled: !hasGPS && address.isEmpty
                        ) {
                            ExternalAppsHelper.openGoogleMaps(latitude: cust?.latitude, longitude: cust?.longitude, address: address)
                        }

                        cockpitActionTile(
                            title: "Gọi khách",
                            icon: "phone.fill",
                            color: BHXTheme.emerald,
                            disabled: phone.isEmpty
                        ) {
                            ExternalAppsHelper.callPhone(phone)
                        }

                        cockpitActionTile(
                            title: "Zalo mẫu",
                            icon: "message.fill",
                            color: .indigo,
                            disabled: phone.isEmpty || (cust?.hasNoZalo ?? false)
                        ) {
                            zaloContext = makeZaloContext(for: order, customer: cust, phone: phone, displayName: displayName, address: address)
                        }

                        cockpitActionTile(
                            title: "Tính tiền thối",
                            icon: "banknote.fill",
                            color: .orange,
                            disabled: isZeroCKStore || order.collectAmount == 0
                        ) {
                            changeCalcOrder = order
                        }
                    }

                    // 6. Lưu GPS & Chụp ảnh nhà 1 chạm ngay khi đứng trước cổng khách
                    HStack(spacing: 10) {
                        Button {
                            triggerQuickGPS(for: order, customer: cust)
                        } label: {
                            HStack(spacing: 6) {
                                if isCapturingGPS {
                                    ProgressView().scaleEffect(0.75)
                                } else {
                                    Image(systemName: hasGPS ? "location.fill" : "location.circle.fill")
                                }
                                Text(hasGPS ? "Cập nhật GPS" : "Lưu GPS tại đây")
                                    .font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(hasGPS ? Color.green.opacity(0.12) : Color.blue.opacity(0.14))
                            .foregroundColor(hasGPS ? .green : .blue)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isCapturingGPS)

                        Button {
                            triggerQuickHouseCamera(for: order, customer: cust)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "camera.fill")
                                Text(photos.isEmpty ? "Chụp ảnh nhà" : "Thêm ảnh (\(photos.count))")
                                    .font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(photos.isEmpty ? BHXTheme.emerald.opacity(0.14) : Color.teal.opacity(0.12))
                            .foregroundColor(photos.isEmpty ? BHXTheme.emerald : .teal)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    // 6.5. Nút 1 chạm Đo km thực tế (GPS/MapKit) & Tích phản ánh lệch km ngay khi đứng trước nhà khách!
                    Button {
                        BHXHaptic.light()
                        complaintTargetOrder = order
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: order.needsDistanceComplaint ? "flag.fill" : "road.lanes")
                                .font(.subheadline.weight(.bold))
                            if order.needsDistanceComplaint {
                                let kmText: String = {
                                    if let s = order.systemDistanceKm, let a = order.actualDistanceKm {
                                        return String(format: "Đã tích lệch km (%.1f → %.1f km)", s, a)
                                    }
                                    return "Đã tích phản ánh lệch km (bấm sửa / đo km)"
                                }()
                                Text(kmText)
                                    .font(.caption.weight(.bold))
                            } else {
                                Text("Đo km thực tế & Phản ánh lệch km")
                                    .font(.caption.weight(.bold))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                        .foregroundColor(order.needsDistanceComplaint ? BHXTheme.neonAmber : BHXTheme.neonCyan)
                        .bhxModernCard(cornerRadius: 12, accentStrip: order.needsDistanceComplaint ? BHXTheme.neonAmber : BHXTheme.neonCyan)
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }

            // 7. Thanh xác nhận chốt điểm giao cố định dưới đáy (dễ bấm 1 ngón cái)
            HStack(spacing: 10) {
                if !isZeroCKStore && order.collectAmount > 0 {
                    Button {
                        BHXHaptic.warning()
                        completeStopAndAdvance(order, customerPaid: false)
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.subheadline)
                            Text("Khách nợ")
                                .font(.caption2.weight(.bold))
                        }
                        .frame(width: 82)
                        .padding(.vertical, 10)
                        .background(Color.red.opacity(0.16))
                        .foregroundColor(.red)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    if isDelivered {
                        BHXHaptic.light()
                        store.markOrderDeliveredInRun(order.id, delivered: false)
                    } else {
                        BHXHaptic.success()
                        completeStopAndAdvance(order, customerPaid: true)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isDelivered ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill")
                            .font(.title3)
                        Text(isDelivered ? "Đánh dấu chưa giao" : (isZeroCKStore ? "Đã giao xong (CK 0đ)" : "Đã giao & Thu đủ"))
                            .font(.headline.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(isDelivered ? BHXTheme.amberGradient : BHXTheme.captureOrbGradient(for: store.settings.visualVibe))
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: (isDelivered ? BHXTheme.neonAmber : BHXTheme.accentColor(for: store.settings.visualVibe)).opacity(0.38), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
    }

    private func cockpitActionTile(title: String, icon: String, color: Color, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            BHXHaptic.light()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.body.weight(.bold))
                Text(title)
                    .font(.subheadline.weight(.bold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(disabled ? Color(.tertiarySystemFill) : color.opacity(0.14))
            .foregroundColor(disabled ? .secondary.opacity(0.5) : color)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: - 2. Tab Bản Đồ Địa Bàn & Tuyến (MapKit iOS 16)

    private var currentMapPins: [DeliveryMapPin] {
        switch mapScope {
        case .activeRun:
            var pins: [DeliveryMapPin] = []
            for (idx, ord) in runOrders.enumerated() {
                guard let cust = store.customer(forOrder: ord),
                      let lat = cust.latitude,
                      let lng = cust.longitude else { continue }
                let delivered = store.isOrderDeliveredInRun(ord.id)
                let color: Color = delivered ? .green : (cust.severity == .red ? .red : .orange)
                let isZeroCK = ord.status == .paidOnline || (ord.paymentMethod == .bankTransferStore && ord.collectAmount == 0)
                pins.append(DeliveryMapPin(
                    id: "order_\(ord.id)",
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    badgeText: "\(idx + 1)",
                    title: resolvedCustomerName(order: ord, customer: cust),
                    subtitle: isZeroCK ? "CK 0đ" : ord.collectAmount.vndFormatted,
                    color: color,
                    isDelivered: delivered,
                    orderId: ord.id,
                    customerId: cust.id
                ))
            }
            return pins

        case .allCustomers:
            let owedCustIds = Set(store.unpaidCustomerOrders.compactMap { $0.customerId })
            let promiseCustIds = Set(store.openPromises.compactMap { $0.customerId })
            let list = store.customers.filter { c in
                guard c.hasCoordinates else { return false }
                switch customerMapFilter {
                case .all: return true
                case .warnings: return c.severity == .red || c.severity == .amber
                case .owing: return owedCustIds.contains(c.id)
                case .promises: return promiseCustIds.contains(c.id)
                }
            }
            return list.compactMap { c in
                guard let lat = c.latitude, let lng = c.longitude else { return nil }
                let color: Color = owedCustIds.contains(c.id) ? .red : (promiseCustIds.contains(c.id) ? .purple : (c.severity == .neutral ? BHXTheme.emerald : c.severity.color))
                let initials = String((c.name.isEmpty ? "K" : c.name).prefix(1)).uppercased()
                return DeliveryMapPin(
                    id: "cust_\(c.id)",
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    badgeText: initials,
                    title: c.name.isEmpty ? "Khách •••\(c.phoneLast4)" : c.name,
                    subtitle: !c.aiWarningSummary.isEmpty ? c.aiWarningSummary : c.address,
                    color: color,
                    isDelivered: false,
                    orderId: nil,
                    customerId: c.id
                )
            }
        }
    }

    private var mapTabContent: some View {
        let pins = currentMapPins
        let selectedPin = pins.first(where: { $0.id == selectedPinId })

        return ZStack(alignment: .top) {
            Map(coordinateRegion: $mapRegion, showsUserLocation: true, annotationItems: pins) { pin in
                MapAnnotation(coordinate: pin.coordinate) {
                    let isSelected = (selectedPinId == pin.id)
                    Button {
                        BHXHaptic.light()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                            selectedPinId = pin.id
                        }
                    } label: {
                        VStack(spacing: 2) {
                            ZStack {
                                Circle()
                                    .fill(pin.color)
                                    .frame(width: isSelected ? 38 : 30, height: isSelected ? 38 : 30)
                                    .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
                                    .shadow(color: pin.color.opacity(0.45), radius: 4, y: 2)

                                if pin.isDelivered {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.heavy))
                                        .foregroundColor(.white)
                                } else {
                                    Text(pin.badgeText)
                                        .font(.system(size: isSelected ? 14 : 12, weight: .heavy, design: .rounded))
                                        .foregroundColor(.white)
                                }
                            }
                            if isSelected {
                                Text(pin.title)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.ultraThinMaterial)
                                    .clipShape(Capsule())
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .ignoresSafeArea(edges: .bottom)

            // Lớp điều khiển nổi phía trên bản đồ
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(TerritoryMapScope.allCases) { scope in
                        let active = (mapScope == scope)
                        Button {
                            BHXHaptic.light()
                            mapScope = scope
                        } label: {
                            Text(scope.rawValue)
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(active ? BHXTheme.emerald : Color(.systemBackground).opacity(0.92))
                                .foregroundColor(active ? .white : .primary)
                                .clipShape(Capsule())
                                .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Button {
                        fitMapRegionToCurrentPins()
                    } label: {
                        Image(systemName: "scope")
                            .font(.subheadline.weight(.bold))
                            .frame(width: 34, height: 34)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                            .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                }

                if mapScope == .allCustomers {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(TerritoryCustomerFilter.allCases) { f in
                                let active = (customerMapFilter == f)
                                Button {
                                    customerMapFilter = f
                                    selectedPinId = nil
                                    fitMapRegionToCurrentPins()
                                } label: {
                                    Text(f.rawValue)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(active ? Color.orange : Color(.systemBackground).opacity(0.92))
                                        .foregroundColor(active ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else if pins.isEmpty {
                    Text("Chưa có đơn nào trong chuyến gắn tọa độ GPS — hãy lưu GPS khi giao để hiện ghim trên bản đồ.")
                        .font(.caption.weight(.semibold))
                        .padding(10)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            // Lớp nút tối ưu & thẻ xem trước ghim ở đáy bản đồ
            VStack {
                Spacer()
                if let pin = selectedPin {
                    selectedPinPreviewCard(pin)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                } else if mapScope == .activeRun && !runOrders.isEmpty {
                    HStack(spacing: 10) {
                        Button {
                            optimizeRouteFromCurrentGPS()
                        } label: {
                            HStack(spacing: 6) {
                                if isOptimizingRoute {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Image(systemName: "location.north.line.fill")
                                }
                                Text("Tối ưu gần → xa")
                                    .font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial)
                            .foregroundColor(BHXTheme.emerald)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: Color.black.opacity(0.14), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .disabled(isOptimizingRoute)

                        Button {
                            openOptimizedGoogleMapsRoute()
                        } label: {
                            Label("Mở Google Maps", systemImage: "map.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(BHXTheme.emerald)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .shadow(color: BHXTheme.emerald.opacity(0.35), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private func selectedPinPreviewCard(_ pin: DeliveryMapPin) -> some View {
        let cust = pin.customerId.flatMap { store.customer(forId: $0) }
        let thumbPath = cust.flatMap { store.photos(for: $0).first?.localPath }

        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                if let img = ImageStorageService.shared.loadThumbnail(relativePath: thumbPath, maxPixelSize: 180) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 52, height: 52)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    ZStack {
                        pin.color.opacity(0.16)
                        Text(pin.badgeText)
                            .font(.headline.weight(.heavy))
                            .foregroundColor(pin.color)
                    }
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(pin.title)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    if !pin.subtitle.isEmpty {
                        Text(pin.subtitle)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(pin.color)
                            .lineLimit(1)
                    }
                    if let c = cust, !c.address.isEmpty {
                        Text(c.address)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button {
                    selectedPinId = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                if let oid = pin.orderId {
                    Button {
                        currentOrderId = oid
                        showAllDoneReview = true
                        activeTab = .cockpit
                    } label: {
                        Label("Vào giao điểm này", systemImage: "bicycle")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(BHXTheme.emerald)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else if let c = cust {
                    Button {
                        detailCustomerTarget = c
                    } label: {
                        Label("Xem hồ sơ khách", systemImage: "person.fill")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(BHXTheme.emerald)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    ExternalAppsHelper.openGoogleMaps(
                        latitude: pin.coordinate.latitude,
                        longitude: pin.coordinate.longitude,
                        address: cust?.address ?? ""
                    )
                } label: {
                    Label("Maps", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.blue.opacity(0.14))
                        .foregroundColor(.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 12, y: 4)
    }

    // MARK: - 3. Tab Lộ Trình (Kéo thả sắp xếp + Tối ưu tuyến)

    private var routeTabContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    optimizeRouteFromCurrentGPS()
                } label: {
                    HStack(spacing: 5) {
                        if isOptimizingRoute { ProgressView().scaleEffect(0.75) }
                        else { Image(systemName: "location.north.line.fill") }
                        Text("Tối ưu gần → xa")
                            .font(.caption.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(BHXTheme.emerald.opacity(0.14))
                    .foregroundColor(BHXTheme.emerald)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(runOrders.isEmpty || isOptimizingRoute)

                Button {
                    openOptimizedGoogleMapsRoute()
                } label: {
                    Label("Google Maps", systemImage: "map.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue.opacity(0.14))
                        .foregroundColor(.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(runOrders.isEmpty)

                Button {
                    showAddOrdersSheet = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .frame(width: 38, height: 38)
                        .background(Color(.secondarySystemGroupedBackground))
                        .foregroundColor(BHXTheme.emerald)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chọn thêm đơn")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if runOrders.isEmpty {
                Spacer()
                Text("Chưa có đơn trong chuyến")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(Array(runOrders.enumerated()), id: \.element.id) { idx, ord in
                        let cust = store.customer(forOrder: ord)
                        let delivered = store.isOrderDeliveredInRun(ord.id)
                        let isZeroCK = ord.status == .paidOnline || (ord.paymentMethod == .bankTransferStore && ord.collectAmount == 0)
                        let hasGPS = cust?.hasCoordinates ?? false

                        HStack(spacing: 10) {
                            Button {
                                BHXHaptic.light()
                                store.toggleOrderDeliveredInRun(ord.id)
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(delivered ? Color.green : (store.isUrgentDeliveryOrder(ord) ? Color.red : Color.orange))
                                        .frame(width: 28, height: 28)
                                    if delivered {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundColor(.white)
                                    } else {
                                        Text("\(idx + 1)")
                                            .font(.caption.weight(.heavy))
                                            .monospacedDigit()
                                            .foregroundColor(.white)
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(resolvedCustomerName(order: ord, customer: cust))
                                        .font(.subheadline.weight(.bold))
                                        .strikethrough(delivered, color: .secondary)
                                        .foregroundColor(delivered ? .secondary : .primary)
                                        .lineLimit(1)
                                    if store.isUrgentDeliveryOrder(ord) {
                                        Text("Gấp")
                                            .font(.system(size: 9, weight: .heavy))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.red.opacity(0.14))
                                            .foregroundColor(.red)
                                            .clipShape(Capsule())
                                    }
                                }
                                HStack(spacing: 6) {
                                    Text(isZeroCK ? "CK 0đ" : ord.collectAmount.vndFormatted)
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundColor(isZeroCK ? .blue : .orange)
                                    Text("•")
                                        .foregroundColor(.secondary)
                                    Label(hasGPS ? "Có GPS" : "Chưa GPS", systemImage: hasGPS ? "mappin.circle.fill" : "location.slash")
                                        .font(.caption2)
                                        .foregroundColor(hasGPS ? .green : .secondary)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                currentOrderId = ord.id
                                showAllDoneReview = true
                                activeTab = .cockpit
                            }

                            Spacer()

                            Image(systemName: "line.3.horizontal")
                                .font(.caption)
                                .foregroundColor(.secondary.opacity(0.5))
                        }
                        .padding(.vertical, 4)
                    }
                    .onMove { source, destination in
                        store.moveDeliveryRunStops(from: source, to: destination)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    // MARK: - Helpers

    private func syncCurrentSelection() {
        if let firstRemaining = remainingOrders.first {
            currentOrderId = firstRemaining.id
            showAllDoneReview = false
        } else {
            currentOrderId = runOrders.first?.id
        }
    }

    private func moveStop(by delta: Int) {
        let nextIdx = currentOrderIndex + delta
        guard runOrders.indices.contains(nextIdx) else { return }
        currentOrderId = runOrders[nextIdx].id
    }

    private func completeStopAndAdvance(_ order: Order, customerPaid: Bool) {
        if order.customerPaid != customerPaid {
            store.toggleOrderCustomerPaid(order)
        }
        store.markOrderDeliveredInRun(order.id, delivered: true)
        if let nextRemaining = runOrders.first(where: { !store.isOrderDeliveredInRun($0.id) }) {
            currentOrderId = nextRemaining.id
        } else {
            showAllDoneReview = false
        }
    }

    private func optimizeRouteFromCurrentGPS() {
        isOptimizingRoute = true
        Task {
            do {
                let loc = try await LocationService.shared.requestCurrentLocation()
                store.reoptimizeDeliveryRun(from: loc)
                syncCurrentSelection()
                fitMapRegionToCurrentPins()
            } catch {
                store.showToast(error.localizedDescription)
            }
            isOptimizingRoute = false
        }
    }

    private func openOptimizedGoogleMapsRoute() {
        let targetOrders = remainingOrders.isEmpty ? runOrders : remainingOrders
        let stops: [(latitude: Double?, longitude: Double?, address: String)] = targetOrders.map { ord in
            let cust = store.customer(forOrder: ord)
            let addr = resolvedAddress(order: ord, customer: cust)
            return (cust?.latitude, cust?.longitude, addr)
        }
        let count = ExternalAppsHelper.openGoogleMapsMultiStopRoute(stops: stops)
        if count == 0 {
            store.showToast("Các đơn trong chuyến chưa có địa chỉ / GPS")
        } else {
            store.showToast("Mở tuyến \(count) điểm trên Google Maps")
        }
    }

    private func fitMapRegionToCurrentPins() {
        let coords = currentMapPins.map { $0.coordinate }
        guard !coords.isEmpty else { return }
        if coords.count == 1 {
            mapRegion = MKCoordinateRegion(
                center: coords[0],
                span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
            )
            return
        }
        let minLat = coords.map { $0.latitude }.min() ?? 10.7769
        let maxLat = coords.map { $0.latitude }.max() ?? 10.7769
        let minLng = coords.map { $0.longitude }.min() ?? 106.7009
        let maxLng = coords.map { $0.longitude }.max() ?? 106.7009

        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
        let latDelta = max(0.012, (maxLat - minLat) * 1.45)
        let lngDelta = max(0.012, (maxLng - minLng) * 1.45)
        mapRegion = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lngDelta))
    }

    private func triggerQuickGPS(for order: Order, customer: Customer?) {
        if let cust = customer ?? store.resolveOrCreateCustomer(for: order) {
            requestOrConfirmGPS(for: cust)
        } else {
            pickerPendingGPS = true
            pickerTargetOrder = order
        }
    }

    private func triggerQuickHouseCamera(for order: Order, customer: Customer?) {
        if let cust = customer ?? store.resolveOrCreateCustomer(for: order) {
            cameraTargetCustomer = cust
        } else {
            pickerPendingGPS = false
            pickerTargetOrder = order
        }
    }

    private func requestOrConfirmGPS(for customer: Customer) {
        if customer.hasCoordinates {
            gpsConfirmCustomer = customer
        } else {
            captureGPS(for: customer)
        }
    }

    private func captureGPS(for customer: Customer) {
        isCapturingGPS = true
        Task {
            do {
                let coord = try await LocationService.shared.requestCurrentLocation()
                store.updateCustomerGPS(customer, latitude: coord.latitude, longitude: coord.longitude)
            } catch {
                store.showToast(error.localizedDescription)
            }
            isCapturingGPS = false
        }
    }

    private func resolvedCustomerName(order: Order, customer: Customer?) -> String {
        if let n = customer?.name.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        let hint = order.customerNameHint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hint.isEmpty { return hint }
        if !order.customerPhoneLast4.isEmpty { return "Khách •••\(order.customerPhoneLast4)" }
        return order.invoiceCode.isEmpty ? "Khách hàng" : order.invoiceCode
    }

    private func resolvedPhone(order: Order, customer: Customer?) -> String {
        if let p = customer?.normalizedPhone, !p.isEmpty { return p }
        if !order.customerPhoneHint.isEmpty { return order.customerPhoneHint }
        return order.receiverPhone
    }

    private func resolvedAddress(order: Order, customer: Customer?) -> String {
        let ordAddr = order.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ordAddr.isEmpty { return ordAddr }
        return customer?.address.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func makeZaloContext(for order: Order, customer: Customer?, phone: String, displayName: String, address: String) -> ZaloTemplateContext {
        let isZeroCK = order.status == .paidOnline || (order.paymentMethod == .bankTransferStore && order.collectAmount == 0)
        return ZaloTemplateContext(
            phone: phone,
            customZaloLink: customer?.effectiveZaloURL,
            customerName: displayName,
            amountText: isZeroCK ? "0đ (đã chuyển khoản)" : order.collectAmount.vndFormatted,
            totalAmountText: (order.totalAmount > 0 ? order.totalAmount : order.collectAmount).vndFormatted,
            dateText: order.deliveryTime.shortDateVN,
            slotText: order.deliverySlot,
            itemName: order.summary,
            address: address,
            invoiceCode: order.invoiceCode,
            deliveryCode: order.deliveryCode,
            preferredCategory: order.isCustomerOwing ? .debtReminder : (isZeroCK ? .paidOnline : .arriving)
        )
    }
}

// MARK: - Sheet chọn / bổ sung đơn vào Chuyến đi giao

private struct DeliveryRunOrdersPickerSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private var candidateOrders: [Order] {
        let today = store.orders(on: Date()).filter { $0.status != .cancelled }
        let priorPending = store.orders.filter { $0.needsCashHandover && !Calendar.current.isDateInToday($0.deliveryTime) }
        var seen = Set<String>()
        var combined: [Order] = []
        for o in today + priorPending where !seen.contains(o.id) {
            seen.insert(o.id)
            combined.append(o)
        }
        return combined
    }

    var body: some View {
        NavigationStack {
            let activeIds = Set(store.activeDeliveryRunOrders.map { $0.id })
            List {
                Section("Đơn hôm nay & chờ nộp (\(candidateOrders.count))") {
                    ForEach(candidateOrders) { ord in
                        let inRun = activeIds.contains(ord.id)
                        let cust = store.customer(forOrder: ord)
                        Button {
                            BHXHaptic.light()
                            store.toggleOrderInDeliveryRun(ord.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: inRun ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundColor(inRun ? BHXTheme.emerald : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cust?.name.isEmpty == false ? cust!.name : (ord.customerNameHint.isEmpty ? ord.invoiceCode : ord.customerNameHint))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text("\(ord.collectAmount.vndFormatted) • \(ord.orderType.shortLabel) • \(ord.deliveryTime.shortTimeVN)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Chọn đơn trong chuyến")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
    }
}
