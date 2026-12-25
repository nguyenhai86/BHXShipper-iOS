import SwiftUI
import UIKit
import CoreLocation

struct OrderDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let orderId: String

    @State private var showZoomImage: UIImage? = nil
    @State private var zoomTitle: String = "Hóa đơn"
    @State private var showHandoverSheet = false
    @State private var showEditSheet = false
    @State private var showCustomerPickerSheet = false
    @State private var showAddPromiseSheet = false
    @State private var editingPromise: CustomerPromise? = nil
    @State private var showCancelAlert = false
    @State private var cancelReason = ""
    @State private var showDeleteConfirm = false
    @State private var isReScanning = false
    @State private var cloudReceiptImage: UIImage? = nil
    @State private var isDownloadingCloud = false
    @State private var photoSaver = PhotoAlbumSaver()

    // Chụp ảnh nhà liên tiếp & Lấy GPS 1 chạm ngay trong Chi tiết đơn
    private enum PendingCustomerQuickAction {
        case gps
        case housePhotos
    }
    @State private var isCapturingGPS = false
    @State private var gpsOverwriteConfirmCustomer: Customer? = nil
    @State private var houseCameraCustomer: Customer? = nil
    @State private var pendingQuickAction: PendingCustomerQuickAction? = nil
    @State private var showChangeCalculator: Bool = false
    @State private var zaloContext: ZaloTemplateContext? = nil

    // Phản ánh lệch km cuối tháng (nhập nhanh + đo tự động bằng Apple MapKit)
    @State private var complaintSystemKmText: String = ""
    @State private var complaintActualKmText: String = ""
    @State private var complaintNoteText: String = ""
    @State private var complaintHydratedKey: String = ""
    @State private var isMeasuringDistance: Bool = false
    @State private var lastMeasuredDistance: DistanceMeasurementResult? = nil

    private var order: Order? {
        store.ordersById[orderId]
    }

    var body: some View {
        Group {
            if let order = order {
                orderContent(order)
            } else {
                Text("Đơn hàng không tồn tại")
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Đơn hàng")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func orderContent(_ order: Order) -> some View {
        let linkedCustomer = store.customer(forOrder: order)
        let linkedBatch = store.batch(forId: order.handoverBatchId)
        let orderPromises = store.promises(for: order)
        let localReceipt = ImageStorageService.shared.loadImage(relativePath: order.localImagePath)
        let receiptImage = localReceipt ?? cloudReceiptImage
        let batchImage = ImageStorageService.shared.loadImage(relativePath: order.originalBatchImagePath)

        return ScrollView {
            VStack(spacing: 12) {
                // 1. Cảnh báo khách hàng
                if let cust = linkedCustomer, cust.hasWarning {
                    CustomerWarningBanner(customer: cust)
                }

                // 2. Ảnh hóa đơn + Thanh 3 icon gọn (Tải, Xoay 90°, Ảnh gốc)
                if let img = receiptImage {
                    VStack(spacing: 8) {
                        Button {
                            zoomTitle = order.invoiceCode.isEmpty ? "Hóa đơn" : order.invoiceCode
                            showZoomImage = img
                        } label: {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 230)
                                .frame(maxWidth: .infinity)
                                .background(Color.black.opacity(0.04))
                                .cornerRadius(12)
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            iconBarButton(icon: "arrow.down.to.line", label: "Lưu ảnh") {
                                saveImageToPhotos(img, label: "hóa đơn")
                            }
                            iconBarButton(icon: "rotate.right", label: "Xoay 90°") {
                                rotateSavedReceipt(order: order, image: img)
                            }
                            if let batchImg = batchImage {
                                iconBarButton(icon: "photo", label: "Ảnh gốc") {
                                    zoomTitle = "Ảnh chụp gốc"
                                    showZoomImage = batchImg
                                }
                            }
                        }
                    }
                } else if let cloudUrl = order.cloudImageUrl, !cloudUrl.isEmpty {
                    let isTodayOrder = Calendar.current.isDateInToday(order.deliveryTime)
                    Group {
                        if isDownloadingCloud {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Đang tải ảnh hóa đơn...")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        } else {
                            Button {
                                loadCloudReceipt(from: cloudUrl)
                            } label: {
                                Label(
                                    isTodayOrder ? "Tải ảnh hóa đơn hôm nay" : "Xem ảnh hóa đơn (ngày cũ — tải khi cần)",
                                    systemImage: "arrow.down.circle"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .onAppear {
                        // Chỉ tự tải ảnh hóa đơn trong ngày hôm nay; đơn ngày cũ bấm mới tải để tiết kiệm 4G & siêu mượt!
                        if isTodayOrder {
                            loadCloudReceipt(from: cloudUrl)
                        }
                    }
                }

                // 3. Nút hành động chính duy nhất
                if order.needsCashHandover {
                    Button {
                        showHandoverSheet = true
                    } label: {
                        let ctaText = order.paymentMethod == .bankTransferShipper
                            ? "Đưa két \(order.collectAmount.vndFormatted)"
                            : "Nộp tiền \(order.collectAmount.vndFormatted)"
                        Label(ctaText, systemImage: "banknote.fill")
                            .font(.headline)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(order.paymentMethod == .bankTransferShipper ? Color.purple : Color.orange)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                } else if order.status == .cancelled {
                    Button {
                        store.restoreCancelledOrder(order)
                    } label: {
                        Label("Khôi phục đơn đã hủy", systemImage: "arrow.uturn.backward.circle.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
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
                        Label("CK cá nhân → Đưa két", systemImage: "arrow.left.arrow.right.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                    .tint(.purple)
                }

                // 3.5. Kiểm soát khách hàng đã trả tiền cho shipper hay chưa (độc lập với việc đã ứng nộp shop)
                if order.status != .cancelled && (order.collectAmount > 0 || order.totalAmount > 0) {
                    Button {
                        store.toggleOrderCustomerPaid(order)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: order.customerPaid ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.subheadline.weight(.bold))
                            Text(order.customerPaid ? "Khách đã trả tiền" : "Khách chưa trả tiền")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(order.customerPaid ? "Đánh dấu nợ" : "Đã thu")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(order.customerPaid ? Color(.tertiarySystemFill) : Color.green)
                                .foregroundColor(order.customerPaid ? .secondary : .white)
                                .clipShape(Capsule())
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(order.customerPaid ? Color(.secondarySystemGroupedBackground) : Color.red.opacity(0.1))
                        .foregroundColor(order.customerPaid ? .green : .red)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(order.customerPaid ? Color.clear : Color.red.opacity(0.35), lineWidth: 1)
                        )
                        .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                }

                // 3.55. Phản ánh lệch km cuối tháng (VD: giao 7km nhưng hệ thống chỉ tính 4km)
                distanceComplaintCard(order)

                // 3.6. Nợ hàng / Hẹn hàng gắn trực tiếp với đơn này (FK10 `order_id`)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "shippingbox.fill")
                            .font(.subheadline)
                            .foregroundColor(.purple)
                        Text(orderPromises.isEmpty ? "Nợ / Hẹn hàng" : "Nợ / Hẹn hàng (\(orderPromises.filter { $0.isOpen }.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(orderPromises.isEmpty ? .secondary : .primary)
                        Spacer()
                        Button {
                            showAddPromiseSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .bold))
                                .frame(width: 28, height: 28)
                                .background(Color.purple.opacity(0.14))
                                .foregroundColor(.purple)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Thêm nợ / hẹn hàng")
                    }

                    if !orderPromises.isEmpty {
                        ForEach(orderPromises) { p in
                            HStack(spacing: 8) {
                                Image(systemName: p.isCompleted ? "checkmark.circle.fill" : p.kind.iconName)
                                    .font(.caption)
                                    .foregroundColor(p.isCompleted ? .green : p.kind.color)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.itemName)
                                        .font(.caption.weight(.bold))
                                        .strikethrough(p.isCompleted, color: .secondary)
                                        .foregroundColor(p.isCompleted ? .secondary : .primary)
                                    if !p.note.isEmpty {
                                        Text(p.note)
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    editingPromise = p
                                }
                                Spacer()
                                CircleIconButton(
                                    systemName: p.isCompleted ? "arrow.uturn.backward" : "checkmark",
                                    tint: p.isCompleted ? .orange : .green,
                                    size: 26,
                                    accessibilityLabel: p.isCompleted ? "Mở lại" : "Đã xong"
                                ) {
                                    store.togglePromiseCompleted(p)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(orderPromises.contains(where: { $0.isOpen }) ? Color.purple.opacity(0.08) : Color(.secondarySystemGroupedBackground))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(orderPromises.contains(where: { $0.isOpen }) ? Color.purple.opacity(0.3) : Color.clear, lineWidth: 1)
                )
                .cornerRadius(12)

                // 4. Thẻ thông tin chính (Tên khách hàng trên cùng, KHÔNG hiện Cloud)
                VStack(alignment: .leading, spacing: 9) {
                    let topName = linkedCustomer?.name.isEmpty == false ? linkedCustomer!.name : order.customerNameHint
                    HStack(alignment: .center) {
                        if !topName.isEmpty {
                            Text(topName)
                                .font(.headline.weight(.bold))
                        }
                        Spacer()
                        OrderStatusBadge(status: order.status)
                    }

                    HStack(spacing: 6) {
                        if order.orderType == .delivery || order.paymentMethod == .bankTransferShipper {
                            PaymentBadge(method: order.paymentMethod)
                        }
                        HStack(spacing: 3) {
                            Image(systemName: order.orderType.iconName)
                            Text(order.orderType.shortLabel)
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(.tertiarySystemFill))
                        .foregroundColor(.secondary)
                        .clipShape(Capsule())
                        Spacer()
                        Text(order.deliveryTime.shortDateTimeVN)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }

                    Divider()

                    copyableInfoRow("Số CT", value: order.invoiceCode)
                    if !order.deliveryCode.isEmpty {
                        copyableInfoRow("Mã ĐGH", value: order.deliveryCode)
                    }
                    if !order.deliverySlot.isEmpty {
                        infoRow("Mốc giao", value: order.deliverySlot)
                    }
                    if !order.summary.isEmpty {
                        infoRow("Nội dung", value: order.summary)
                    }
                    if !order.note.isEmpty {
                        infoRow("Ghi chú", value: order.note)
                    }

                    Divider()

                    if order.totalAmount > 0 && order.totalAmount != order.collectAmount {
                        infoRow("Tổng đơn", value: order.totalAmount.vndFormatted)
                    }
                    if order.pointsUsed > 0 {
                        infoRow("Điểm", value: "-\(order.pointsUsed.vndFormatted)")
                    }
                    if order.transferAmount > 0 {
                        infoRow("Đã CK", value: order.transferAmount.vndFormatted)
                    }

                    HStack {
                        Text(order.paymentMethod == .bankTransferShipper ? "Đưa két" : "Thu khách")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        if order.status != .paidOnline && order.collectAmount > 0 {
                            Button {
                                BHXHaptic.light()
                                showChangeCalculator = true
                            } label: {
                                Label("Thối", systemImage: "plus.forwardslash.minus")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.orange.opacity(0.14))
                                    .foregroundColor(.orange)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        Text(order.status == .paidOnline ? "0đ (CK ST)" : order.collectAmount.vndFormatted)
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(order.status == .paidOnline ? .blue : (order.paymentMethod == .bankTransferShipper ? .purple : .orange))
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 5. Đợt nộp tiền / Thu ngân (FK6 & FK7)
                if order.status == .handedOver || !order.cashierName.isEmpty {
                    let resolvedCashierName = store.cashier(forId: order.cashierId)?.name ?? order.cashierName
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundColor(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(resolvedCashierName)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.green)
                            if let ht = order.handoverTime {
                                Text(ht.shortDateTimeVN)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        if let batch = linkedBatch,
                           let collage = ImageStorageService.shared.loadImage(relativePath: batch.collageLocalPath) {
                            CircleIconButton(systemName: "photo.stack", tint: .green, size: 32, accessibilityLabel: "Ảnh đợt nộp") {
                                zoomTitle = "Đợt nộp \(resolvedCashierName)"
                                showZoomImage = collage
                            }
                        }
                        CircleIconButton(systemName: "pencil", tint: .secondary, size: 32, accessibilityLabel: "Đổi thu ngân") {
                            showHandoverSheet = true
                        }
                    }
                    .padding(12)
                    .background(Color.green.opacity(0.09))
                    .cornerRadius(12)
                }

                // 6. Thẻ Khách hàng & Liên hệ (Icon-First — luôn có nút Gán / Đổi khách từ danh bạ)
                let displayName = linkedCustomer?.name.isEmpty == false ? linkedCustomer!.name : order.customerNameHint
                let displayPhone = linkedCustomer?.normalizedPhone.isEmpty == false ? linkedCustomer!.normalizedPhone : order.customerPhoneHint
                let displayAddress = !order.deliveryAddress.isEmpty ? order.deliveryAddress : (linkedCustomer?.address ?? "")

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Image(systemName: "person.fill")
                                .font(.caption)
                                .foregroundColor(.accentColor)
                            Text(displayName.isEmpty ? "Chưa gắn khách" : displayName)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(displayName.isEmpty ? .secondary : .primary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if let cust = linkedCustomer {
                            CircleIconButton(systemName: "arrow.triangle.2.circlepath", tint: .secondary, size: 28, accessibilityLabel: "Đổi khách hàng") {
                                showCustomerPickerSheet = true
                            }
                            NavigationLink {
                                CustomerDetailView(customerId: cust.id)
                            } label: {
                                HStack(spacing: 3) {
                                    Text("Hồ sơ")
                                    Image(systemName: "chevron.right")
                                }
                                .font(.caption.weight(.bold))
                            }
                        } else {
                            Button {
                                showCustomerPickerSheet = true
                            } label: {
                                Label("Gán khách", systemImage: "person.text.rectangle")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.accentColor.opacity(0.14))
                                    .foregroundColor(.accentColor)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !displayPhone.isEmpty {
                        contactActionRow(
                            label: "SĐT",
                            phone: displayPhone,
                            zaloLink: linkedCustomer?.effectiveZaloURL,
                            hasNoZalo: linkedCustomer?.hasNoZalo ?? false,
                            order: order,
                            customerName: displayName,
                            address: displayAddress
                        )
                    } else if !order.customerPhoneLast4.isEmpty {
                        infoRow("SĐT", value: "•••\(order.customerPhoneLast4)")
                    }

                    if !order.receiverName.isEmpty || !order.receiverPhone.isEmpty {
                        Divider()
                        if !order.receiverName.isEmpty {
                            infoRow("Người nhận", value: order.receiverName, bold: true)
                        }
                        if !order.receiverPhone.isEmpty {
                            contactActionRow(
                                label: "SĐT nhận",
                                phone: order.receiverPhone,
                                zaloLink: nil,
                                hasNoZalo: false,
                                order: order,
                                customerName: order.receiverName.isEmpty ? displayName : order.receiverName,
                                address: displayAddress
                            )
                        }
                    }

                    if !displayAddress.isEmpty || linkedCustomer?.hasCoordinates == true {
                        Divider()
                        HStack(alignment: .center, spacing: 8) {
                            Text(displayAddress.isEmpty ? (linkedCustomer?.coordinateDisplay ?? "GPS") : displayAddress)
                                .font(.caption)
                                .foregroundColor(.primary)
                            Spacer()
                            CircleIconButton(systemName: "map.fill", tint: .blue, size: 36, accessibilityLabel: "Google Maps") {
                                ExternalAppsHelper.openGoogleMaps(
                                    latitude: linkedCustomer?.latitude,
                                    longitude: linkedCustomer?.longitude,
                                    address: displayAddress
                                )
                            }
                        }
                    }

                    // Thanh 1 chạm Lấy GPS & Chụp ảnh nhà liên tiếp ngay trong Chi tiết đơn!
                    let housePhotoCount = linkedCustomer.map { store.photos(for: $0).count } ?? 0
                    let hasGPS = linkedCustomer?.hasCoordinates ?? false
                    Divider()
                    HStack(spacing: 8) {
                        Button {
                            triggerQuickGPS(for: order, linkedCustomer: linkedCustomer)
                        } label: {
                            HStack(spacing: 5) {
                                if isCapturingGPS {
                                    ProgressView().scaleEffect(0.75)
                                } else {
                                    Image(systemName: hasGPS ? "location.fill" : "location.circle.fill")
                                }
                                Text(hasGPS ? "Cập nhật GPS" : "Lấy GPS")
                                    .font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(hasGPS ? Color.green.opacity(0.12) : Color.blue.opacity(0.14))
                            .foregroundColor(hasGPS ? .green : .blue)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isCapturingGPS)

                        Button {
                            triggerQuickHouseCamera(for: order, linkedCustomer: linkedCustomer)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "camera.fill")
                                Text(housePhotoCount > 0 ? "Ảnh nhà (\(housePhotoCount))" : "Chụp nhà")
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(housePhotoCount > 0 ? Color.teal.opacity(0.12) : Color.accentColor.opacity(0.14))
                            .foregroundColor(housePhotoCount > 0 ? .teal : .accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if let cust = linkedCustomer, !cust.loyaltyBarcode.isEmpty,
                       let barcodeImg = BarcodeService.shared.generateBarcodeImage(code: cust.loyaltyBarcode, format: cust.loyaltyBarcodeFormat) {
                        Divider()
                        Button {
                            zoomTitle = "Mã tích điểm — \(cust.name)"
                            showZoomImage = barcodeImg
                        } label: {
                            Label(cust.loyaltyBarcode, systemImage: "barcode.viewfinder")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 98)
        }
        .bhxAuroraScreen()
        .onAppear {
            hydrateComplaintFieldsIfNeeded(order)
        }
        .sheet(isPresented: $showChangeCalculator) {
            QuickChangeCalculatorSheet(
                collectAmount: order.collectAmount,
                customerName: linkedCustomer?.name.isEmpty == false ? linkedCustomer!.name : order.customerNameHint
            )
        }
        .sheet(item: $zaloContext) { ctx in
            ZaloQuickTemplateSheet(context: ctx)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showEditSheet = true
                    } label: {
                        Label("Sửa đơn", systemImage: "pencil")
                    }

                    Button {
                        showAddPromiseSheet = true
                    } label: {
                        Label("Ghi nợ / hẹn hàng", systemImage: "shippingbox.fill")
                    }

                    if let img = receiptImage {
                        Button {
                            reScanWithGemini(order: order, image: img)
                        } label: {
                            Label(isReScanning ? "Đang quét..." : "Quét lại OCR", systemImage: "sparkles")
                        }
                        .disabled(isReScanning)
                    }

                    if order.status != .cancelled {
                        Button(role: .destructive) {
                            showCancelAlert = true
                        } label: {
                            Label("Hủy đơn", systemImage: "xmark.octagon")
                        }
                    } else {
                        Button {
                            store.restoreCancelledOrder(order)
                        } label: {
                            Label("Khôi phục đơn", systemImage: "arrow.uturn.backward.circle")
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Xóa", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { showZoomImage != nil },
            set: { if !$0 { showZoomImage = nil } }
        )) {
            if let img = showZoomImage {
                ZoomableImageView(image: img, title: zoomTitle)
            }
        }
        .sheet(isPresented: $showHandoverSheet) {
            CashierHandoverSheet(ordersToHandover: [order])
        }
        .sheet(isPresented: $showEditSheet) {
            OrderEditSheet(order: order)
        }
        .sheet(isPresented: $showAddPromiseSheet) {
            PromiseFormSheet(prefillCustomer: linkedCustomer, prefillOrder: order)
        }
        .sheet(item: $editingPromise) { promise in
            PromiseFormSheet(existingPromise: promise)
        }
        .sheet(isPresented: $showCustomerPickerSheet) {
            OrderCustomerPickerSheet(
                order: order,
                selectedCustomerId: linkedCustomer?.id,
                onSelect: { selectedCust in
                    store.assignCustomer(selectedCust, to: order)
                    if let action = pendingQuickAction {
                        pendingQuickAction = nil
                        switch action {
                        case .gps:
                            requestOrConfirmGPS(for: selectedCust)
                        case .housePhotos:
                            houseCameraCustomer = selectedCust
                        }
                    }
                },
                onUnassign: linkedCustomer != nil ? {
                    store.assignCustomer(nil, to: order)
                } : nil
            )
        }
        .fullScreenCover(item: $houseCameraCustomer) { targetCust in
            MultiCaptureCameraView(
                maxPhotos: 10,
                hintText: "Chạm lấy nét • Chụp liên tiếp đầu hẻm, cổng, mặt tiền nhà"
            ) { images in
                _ = store.addCustomerPhotos(images, for: targetCust)
            }
        }
        .alert(
            "Khách đã có GPS",
            isPresented: Binding(
                get: { gpsOverwriteConfirmCustomer != nil },
                set: { if !$0 { gpsOverwriteConfirmCustomer = nil } }
            )
        ) {
            Button("Cập nhật vị trí mới") {
                if let target = gpsOverwriteConfirmCustomer {
                    gpsOverwriteConfirmCustomer = nil
                    performGPSCapture(for: target)
                }
            }
            Button("Giữ GPS cũ", role: .cancel) {
                gpsOverwriteConfirmCustomer = nil
            }
        } message: {
            Text("Cập nhật lại tọa độ nhà khách bằng vị trí hiện tại của bạn?")
        }
        .alert("Hủy đơn", isPresented: $showCancelAlert) {
            TextField("Lý do", text: $cancelReason)
            Button("Xác nhận", role: .destructive) {
                store.cancelOrder(order, reason: cancelReason)
                cancelReason = ""
            }
            Button("Đóng", role: .cancel) {}
        }
        .confirmationDialog("Xóa đơn hàng?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Xóa", role: .destructive) {
                store.deleteOrder(order)
                dismiss()
            }
            Button("Hủy", role: .cancel) {}
        }
    }

    // MARK: - Thẻ Tích Phản Ánh Lệch KM Cuối Tháng

    private func distanceComplaintCard(_ order: Order) -> some View {
        let isFlagged = order.needsDistanceComplaint
        let isResolved = order.distanceComplaintResolved
        let accent: Color = isFlagged ? (isResolved ? BHXTheme.neonEmerald : BHXTheme.neonAmber) : .secondary
        let sysVal = parseKmInput(complaintSystemKmText)
        let actVal = parseKmInput(complaintActualKmText)
        let liveGap: Double? = (sysVal != nil && actVal != nil) ? (actVal! - sysVal!) : nil

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                BHXHaptic.light()
                hydrateComplaintFieldsIfNeeded(order)
                store.toggleOrderDistanceComplaint(order)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isFlagged ? "checkmark.square.fill" : "square")
                        .font(.title3.weight(.bold))
                        .foregroundColor(isFlagged ? accent : .secondary)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Phản ánh lệch km cuối tháng")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.primary)
                        Text(
                            isFlagged
                                ? (isResolved ? "Đã gửi phản ánh cấp trên" : "Đang lưu trong tab Phản ánh cuối tháng")
                                : "Tích nếu app tính thiếu km (VD: giao 7km chỉ tính 4km)"
                        )
                        .font(.caption2)
                        .foregroundColor(isFlagged ? accent : .secondary)
                    }

                    Spacer()

                    if isFlagged {
                        Text(isResolved ? "Đã gửi" : "Phản ánh")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.18))
                            .foregroundColor(accent)
                            .clipShape(Capsule())
                    }
                }
            }
            .buttonStyle(.plain)

            if isFlagged {
                Divider().opacity(0.45)

                // Nút đo quãng đường thực tế 1 chạm từ Siêu thị BHX -> Nhà khách (Apple MapKit miễn phí)
                HStack(spacing: 8) {
                    Button {
                        measureDistanceForOrder(order, forceCurrentGPS: false)
                    } label: {
                        HStack(spacing: 5) {
                            if isMeasuringDistance {
                                ProgressView().scaleEffect(0.7)
                            } else {
                                Image(systemName: "road.lanes")
                            }
                            Text("Đo km tự động")
                                .font(.caption.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(BHXTheme.neonCyan.opacity(0.16))
                        .foregroundColor(BHXTheme.neonCyan)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isMeasuringDistance)

                    Button {
                        measureDistanceForOrder(order, forceCurrentGPS: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "location.fill")
                            Text("Đo tại đây")
                                .font(.caption.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(BHXTheme.neonEmerald.opacity(0.16))
                        .foregroundColor(BHXTheme.neonEmerald)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isMeasuringDistance)
                }

                if let measured = lastMeasuredDistance {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.seal.fill")
                        Text("Đường chạy \(measured.formattedRoadKm) km • Thẳng \(measured.formattedStraightKm) km (\(measured.sourceLabel))")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(BHXTheme.neonEmerald)
                }

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("App tính (km)")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                        TextField("VD: 4", text: $complaintSystemKmText)
                            .keyboardType(.decimalPad)
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Thực tế giao (km)")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                        TextField("VD: 7", text: $complaintActualKmText)
                            .keyboardType(.decimalPad)
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }

                if let gap = liveGap, gap > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(String(format: "Lệch thiếu +%.1f km so với hệ thống", gap))
                    }
                    .font(.caption.weight(.bold))
                    .foregroundColor(BHXTheme.neonAmber)
                }

                TextField("Ghi chú lý do (VD: hẻm vòng xa, định vị sai...)", text: $complaintNoteText)
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                HStack(spacing: 8) {
                    Button {
                        BHXHaptic.light()
                        store.updateOrderDistanceComplaint(
                            order,
                            needsComplaint: true,
                            systemKm: parseKmInput(complaintSystemKmText),
                            actualKm: parseKmInput(complaintActualKmText),
                            note: complaintNoteText,
                            resolved: !isResolved
                        )
                    } label: {
                        Label(
                            isResolved ? "Mở lại chờ gửi" : "Đánh dấu đã gửi",
                            systemImage: isResolved ? "arrow.uturn.backward" : "checkmark.circle.fill"
                        )
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(isResolved ? Color.orange.opacity(0.16) : BHXTheme.neonEmerald.opacity(0.18))
                        .foregroundColor(isResolved ? .orange : BHXTheme.neonEmerald)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        BHXHaptic.success()
                        store.updateOrderDistanceComplaint(
                            order,
                            needsComplaint: true,
                            systemKm: parseKmInput(complaintSystemKmText),
                            actualKm: parseKmInput(complaintActualKmText),
                            note: complaintNoteText,
                            resolved: isResolved
                        )
                    } label: {
                        Label("Lưu km", systemImage: "square.and.arrow.down.fill")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(BHXTheme.captureOrbGradient(for: store.settings.visualVibe))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .bhxModernCard(cornerRadius: 14, accentStrip: isFlagged ? accent : nil)
    }

    private func measureDistanceForOrder(_ order: Order, forceCurrentGPS: Bool) {
        guard let sLat = store.settings.storeLatitude,
              let sLng = store.settings.storeLongitude,
              store.settings.hasStoreLocation else {
            store.showToast("Vào Cài đặt → Vị trí Siêu thị BHX để lưu tọa độ siêu thị trước nhé!")
            return
        }
        let storeCoord = CLLocationCoordinate2D(latitude: sLat, longitude: sLng)
        let linkedCustomer = store.customer(forOrder: order)
        isMeasuringDistance = true

        Task {
            defer { isMeasuringDistance = false }

            var destCoord: CLLocationCoordinate2D? = nil
            var sourceLabel = "GPS hiện tại"

            if forceCurrentGPS {
                do {
                    destCoord = try await LocationService.shared.requestCurrentLocation()
                    sourceLabel = "GPS tại cửa khách"
                } catch {
                    store.showToast(error.localizedDescription)
                    return
                }
            } else if let cust = linkedCustomer,
                      cust.hasCoordinates,
                      let cLat = cust.latitude,
                      let cLng = cust.longitude {
                destCoord = CLLocationCoordinate2D(latitude: cLat, longitude: cLng)
                sourceLabel = "GPS nhà khách"
            } else {
                let addr = !order.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? order.deliveryAddress
                    : (linkedCustomer?.address ?? "")
                if !addr.isEmpty {
                    destCoord = await LocationService.shared.geocodeAddress(addr, near: storeCoord)
                    sourceLabel = "Địa chỉ hóa đơn"
                }
                if destCoord == nil {
                    do {
                        destCoord = try await LocationService.shared.requestCurrentLocation()
                        sourceLabel = "GPS hiện tại"
                    } catch {
                        store.showToast("Không định vị được địa chỉ & chưa bật GPS")
                        return
                    }
                }
            }

            guard let target = destCoord else {
                store.showToast("Không xác định được vị trí nhà khách")
                return
            }

            let result = await LocationService.shared.measureRouteDistance(
                from: storeCoord,
                to: target,
                sourceLabel: sourceLabel
            )
            lastMeasuredDistance = result
            complaintActualKmText = result.formattedRoadKm
            if complaintNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                complaintNoteText = result.suggestedComplaintNote
            }
            store.updateOrderDistanceComplaint(
                order,
                needsComplaint: true,
                systemKm: parseKmInput(complaintSystemKmText),
                actualKm: result.roadDistanceKm,
                note: complaintNoteText,
                resolved: order.distanceComplaintResolved
            )
            BHXHaptic.success()
            store.showToast("Đo xong: \(result.formattedRoadKm) km (\(sourceLabel))")
        }
    }

    private func hydrateComplaintFieldsIfNeeded(_ order: Order) {
        let key = "\(order.id)_\(order.updatedAt.timeIntervalSince1970)"
        guard complaintHydratedKey != key else { return }
        complaintHydratedKey = key
        complaintSystemKmText = order.systemDistanceKm.map { formatKmPlain($0) } ?? ""
        complaintActualKmText = order.actualDistanceKm.map { formatKmPlain($0) } ?? ""
        complaintNoteText = order.distanceComplaintNote
    }

    private func formatKmPlain(_ val: Double) -> String {
        if val.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(val))
        }
        return String(format: "%.1f", val)
    }

    private func parseKmInput(_ text: String) -> Double? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let v = Double(cleaned), v >= 0 else { return nil }
        return v
    }

    private func triggerQuickGPS(for order: Order, linkedCustomer: Customer?) {
        if let target = linkedCustomer ?? store.resolveOrCreateCustomer(for: order) {
            requestOrConfirmGPS(for: target)
        } else {
            pendingQuickAction = .gps
            showCustomerPickerSheet = true
        }
    }

    private func triggerQuickHouseCamera(for order: Order, linkedCustomer: Customer?) {
        if let target = linkedCustomer ?? store.resolveOrCreateCustomer(for: order) {
            houseCameraCustomer = target
        } else {
            pendingQuickAction = .housePhotos
            showCustomerPickerSheet = true
        }
    }

    private func requestOrConfirmGPS(for customer: Customer) {
        if customer.hasCoordinates {
            gpsOverwriteConfirmCustomer = customer
        } else {
            performGPSCapture(for: customer)
        }
    }

    private func performGPSCapture(for customer: Customer) {
        isCapturingGPS = true
        Task {
            defer { isCapturingGPS = false }
            do {
                let coord = try await LocationService.shared.requestCurrentLocation()
                store.updateCustomerGPS(customer, latitude: coord.latitude, longitude: coord.longitude)
            } catch {
                store.showToast(error.localizedDescription)
            }
        }
    }

    private func iconBarButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(label)
            }
            .font(.caption.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemGroupedBackground))
            .foregroundColor(.accentColor)
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private func infoRow(_ label: String, value: String, bold: Bool = false) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(bold ? .subheadline.weight(.bold) : .subheadline)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func copyableInfoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer()
            Text(value.isEmpty ? "—" : value)
                .font(.subheadline.weight(.bold))
                .textSelection(.enabled)
                .lineLimit(1)
            if !value.isEmpty {
                CircleIconButton(systemName: "doc.on.doc", tint: .accentColor, size: 26, accessibilityLabel: "Copy") {
                    UIPasteboard.general.string = value
                    store.showToast("Đã copy \(value)")
                }
            }
        }
    }

    private func contactActionRow(
        label: String,
        phone: String,
        zaloLink: String?,
        hasNoZalo: Bool,
        order: Order,
        customerName: String,
        address: String
    ) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption2).foregroundColor(.secondary)
                Text(phone).font(.subheadline.weight(.bold)).textSelection(.enabled)
            }
            Spacer()
            CircleIconButton(systemName: "doc.on.doc", tint: .secondary, size: 34, accessibilityLabel: "Copy SĐT") {
                UIPasteboard.general.string = phone.normalizedVNPhone.isEmpty ? phone : phone.normalizedVNPhone
                store.showToast("Đã copy \(phone)")
            }
            CircleIconButton(systemName: "phone.fill", tint: .green, size: 34, accessibilityLabel: "Gọi") {
                ExternalAppsHelper.callPhone(phone)
            }
            if hasNoZalo {
                CircleIconButton(systemName: "nosign", tint: .orange, size: 34, accessibilityLabel: "Không Zalo") {
                    store.showToast("Khách không dùng Zalo")
                }
            } else {
                CircleIconButton(systemName: "message.fill", tint: .blue, size: 34, accessibilityLabel: "Zalo mẫu") {
                    let isZeroCK = order.status == .paidOnline || (order.paymentMethod == .bankTransferStore && order.collectAmount == 0)
                    zaloContext = ZaloTemplateContext(
                        phone: phone,
                        customZaloLink: zaloLink,
                        customerName: customerName,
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
        }
    }

    private func saveImageToPhotos(_ image: UIImage, label: String) {
        photoSaver.save(image) { error in
            DispatchQueue.main.async {
                if let err = error {
                    store.showToast("Lỗi lưu: \(err.localizedDescription)")
                } else {
                    store.showToast("Đã lưu \(label)")
                }
            }
        }
    }

    private func rotateSavedReceipt(order: Order, image: UIImage) {
        let rotated = ImageStorageService.shared.rotateImage(image, clockwiseDegrees: 90)
        if let newPath = ImageStorageService.shared.saveImage(
            rotated,
            folder: .receipts,
            fileName: "receipt_\(UUID().uuidString)",
            maxDimension: 1280,
            quality: 0.68
        ) {
            if let oldPath = order.localImagePath, oldPath != newPath {
                ImageStorageService.shared.deleteImage(relativePath: oldPath)
            }
            var updated = order
            updated.localImagePath = newPath
            updated.cloudImageUrl = nil
            cloudReceiptImage = rotated
            store.saveOrder(updated)
            store.showToast("Đã xoay 90°")
        }
    }

    private func loadCloudReceipt(from urlString: String) {
        guard !isDownloadingCloud, cloudReceiptImage == nil, let url = URL(string: urlString) else { return }
        isDownloadingCloud = true
        Task {
            defer { isDownloadingCloud = false }
            if let (data, _) = try? await CellularHTTPClient.shared.data(from: url),
               let img = UIImage(data: data) {
                cloudReceiptImage = img
            }
        }
    }

    private func reScanWithGemini(order: Order, image: UIImage) {
        guard store.settings.isGeminiConfigured else {
            store.showToast("Chưa có Gemini API Key — hãy thêm Key trong Cài đặt")
            return
        }
        isReScanning = true
        Task {
            defer { isReScanning = false }
            let result: GeminiImageAnalysisResult
            do {
                result = try await GeminiService.shared.analyzeImage(image, settings: store.settings)
            } catch {
                store.showToast("Lỗi đọc AI: \(error.localizedDescription)")
                return
            }

            if let first = store.buildReviewDrafts(from: result, originalImage: image).first {
                var updated = order
                updated.invoiceCode = first.invoiceCode
                updated.deliveryCode = first.deliveryCode
                updated.deliverySlot = first.deliverySlot
                updated.summary = first.summary
                updated.deliveryTime = first.deliveryTime
                updated.orderType = first.orderType
                updated.paymentMethod = first.paymentMethod
                updated.totalAmount = first.totalAmount
                updated.collectAmount = first.collectAmount
                updated.transferAmount = first.transferAmount
                updated.pointsUsed = first.pointsUsed
                updated.customerNameHint = first.customerNameHint
                updated.customerPhoneHint = first.customerPhoneHint
                updated.customerPhoneLast4 = first.customerPhoneLast4
                updated.ocrStatus = .done
                updated.status = first.status
                store.saveOrder(updated)
                store.showToast("Đã quét lại bằng AI!")
            } else {
                store.showToast("AI không nhận diện được hóa đơn")
            }
        }
    }
}

// MARK: - Edit Order Modal (Khóa ngoại SĐT tự cập nhật khách hàng)

private struct OrderEditSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State var order: Order
    @State private var showCustomerPicker = false

    private var duplicateInvoiceOrder: Order? {
        store.findDuplicateInvoiceOrder(invoiceCode: order.invoiceCode, excludingId: order.id)
    }

    private var hasInvalidInvoiceFormat: Bool {
        let trimmed = order.invoiceCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.isValidBHXInvoiceCode
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Đơn hàng") {
                    TextField("Số CT (OV + 15 số)", text: $order.invoiceCode)
                        .textInputAutocapitalization(.characters)

                    if let dup = duplicateInvoiceOrder {
                        Label("Trùng \(dup.invoiceCode)", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red)
                    } else if hasInvalidInvoiceFormat {
                        Label("Phải bắt đầu OV + 15 số", systemImage: "exclamationmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.orange)
                    }

                    TextField("Mã ĐGH", text: $order.deliveryCode)
                    Picker("Loại", selection: $order.orderType) {
                        ForEach(OrderType.allCases) { t in Text(t.displayName).tag(t) }
                    }
                    .onChange(of: order.orderType) { newType in
                        order.status = Order.defaultStatus(
                            orderType: newType,
                            paymentMethod: order.paymentMethod,
                            collectAmount: order.collectAmount,
                            cashierName: order.cashierName
                        )
                    }
                    Picker("Thanh toán", selection: $order.paymentMethod) {
                        ForEach(PaymentMethod.allCases) { p in Text(p.displayName).tag(p) }
                    }
                    .onChange(of: order.paymentMethod) { newPM in
                        if newPM == .bankTransferStore {
                            order.collectAmount = 0
                            order.status = order.orderType == .storePickup ? .recordedOnly : .paidOnline
                        } else if newPM == .bankTransferShipper {
                            if order.collectAmount == 0 && order.totalAmount > 0 {
                                order.collectAmount = order.totalAmount
                            }
                            if order.status != .handedOver && order.status != .cancelled {
                                order.status = .pendingHandover
                            }
                        } else {
                            if order.collectAmount == 0 && order.totalAmount > 0 {
                                order.collectAmount = order.totalAmount
                            }
                            order.status = Order.defaultStatus(
                                orderType: order.orderType,
                                paymentMethod: newPM,
                                collectAmount: order.collectAmount,
                                cashierName: order.cashierName
                            )
                        }
                    }
                    Picker("Trạng thái", selection: $order.status) {
                        ForEach(OrderStatus.allCases) { s in Text(s.displayName).tag(s) }
                    }
                    Toggle("Khách đã trả tiền", isOn: $order.customerPaid)
                    DatePicker("Thời gian", selection: $order.deliveryTime)
                        .environment(\.locale, Locale(identifier: "vi_VN"))
                    if !Calendar.current.isDateInToday(order.deliveryTime) {
                        Button {
                            let cal = Calendar.current
                            let now = Date()
                            var comps = cal.dateComponents([.year, .month, .day], from: now)
                            let timeComps = cal.dateComponents([.hour, .minute, .second], from: order.deliveryTime)
                            comps.hour = timeComps.hour
                            comps.minute = timeComps.minute
                            comps.second = timeComps.second
                            if let merged = cal.date(from: comps) {
                                order.deliveryTime = merged > now ? now : merged
                            } else {
                                order.deliveryTime = now
                            }
                        } label: {
                            Label("Đặt ngày đơn về Hôm nay", systemImage: "calendar.badge.clock")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.orange)
                        }
                    }
                }

                Section("Tiền (VNĐ)") {
                    HStack {
                        Text(order.paymentMethod == .bankTransferShipper ? "Đưa két" : "Thu khách")
                        Spacer()
                        TextField("0", value: $order.collectAmount, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Tổng đơn")
                        Spacer()
                        TextField("0", value: $order.totalAmount, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                }

                Section("Khách hàng (Khóa ngoại SĐT)") {
                    Button {
                        showCustomerPicker = true
                    } label: {
                        HStack {
                            Label(
                                store.customer(forOrder: order)?.name.isEmpty == false
                                    ? "Đổi khách hàng"
                                    : "Tìm & gán khách hàng",
                                systemImage: "person.text.rectangle"
                            )
                            .font(.subheadline.weight(.semibold))
                            Spacer()
                            if let linked = store.customer(forOrder: order) {
                                Text(linked.normalizedPhone.isEmpty ? linked.name : "\(linked.name) • \(linked.normalizedPhone)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.secondary)
                        }
                    }

                    TextField("SĐT khách", text: $order.customerPhoneHint)
                        .keyboardType(.phonePad)
                        .onChange(of: order.customerPhoneHint) { newVal in
                            let clean = newVal.normalizedVNPhone
                            if clean.count >= 9,
                               let existing = store.findDuplicatePhoneCustomer(phone: clean) {
                                order.customerId = existing.id
                                order.customerPhone = existing.normalizedPhone
                                if !existing.name.isEmpty {
                                    order.customerNameHint = existing.name
                                }
                                if order.deliveryAddress.isEmpty && !existing.address.isEmpty {
                                    order.deliveryAddress = existing.address
                                }
                            }
                        }

                    let cleanEditPhone = order.customerPhoneHint.normalizedVNPhone
                    if cleanEditPhone.count >= 9 {
                        if let matched = store.findDuplicatePhoneCustomer(phone: cleanEditPhone) {
                            Label(matched.name, systemImage: "link.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.green)
                        } else {
                            Label("Tạo khách mới (\(cleanEditPhone))", systemImage: "person.badge.plus")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.blue)
                        }
                    }

                    TextField("Tên khách", text: $order.customerNameHint)
                    TextField("Địa chỉ", text: $order.deliveryAddress, axis: .vertical)
                    TextField("Nội dung", text: $order.summary, axis: .vertical)
                    TextField("Ghi chú", text: $order.note, axis: .vertical)
                }
            }
            .navigationTitle("Sửa đơn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        store.saveOrder(order)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(duplicateInvoiceOrder != nil || hasInvalidInvoiceFormat)
                }
            }
            .sheet(isPresented: $showCustomerPicker) {
                OrderCustomerPickerSheet(
                    order: order,
                    selectedCustomerId: store.customer(forOrder: order)?.id,
                    onSelect: { selectedCust in
                        let cleanPhone = selectedCust.normalizedPhone
                        order.customerId = selectedCust.id
                        order.customerPhone = cleanPhone.isEmpty ? nil : cleanPhone
                        if !selectedCust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            order.customerNameHint = selectedCust.name
                        }
                        if !cleanPhone.isEmpty {
                            order.customerPhoneHint = cleanPhone
                            if cleanPhone.phoneLast4.count == 4 {
                                order.customerPhoneLast4 = cleanPhone.phoneLast4
                            }
                        }
                        if order.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                            !selectedCust.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            order.deliveryAddress = selectedCust.address
                        }
                    },
                    onUnassign: order.customerId != nil || order.customerPhone != nil ? {
                        order.customerId = nil
                        order.customerPhone = nil
                        order.customerPhoneHint = ""
                    } : nil
                )
            }
        }
    }
}
