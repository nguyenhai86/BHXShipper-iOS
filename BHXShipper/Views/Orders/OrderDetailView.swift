import SwiftUI
import UIKit

struct OrderDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let orderId: String

    @State private var showZoomImage: UIImage? = nil
    @State private var zoomTitle: String = "Ảnh hóa đơn"
    @State private var showHandoverSheet = false
    @State private var showEditSheet = false
    @State private var showCreateCustomerSheet = false
    @State private var showCancelAlert = false
    @State private var cancelReason = ""
    @State private var showDeleteConfirm = false
    @State private var isReScanning = false
    @State private var cloudReceiptImage: UIImage? = nil
    @State private var isDownloadingCloud = false
    @State private var photoSaver = PhotoAlbumSaver()

    private var order: Order? {
        store.orders.first { $0.id == orderId }
    }

    var body: some View {
        Group {
            if let order = order {
                orderContent(order)
            } else {
                Text("Đơn hàng không tồn tại.")
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Chi tiết đơn")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func orderContent(_ order: Order) -> some View {
        let linkedCustomer = store.customer(forId: order.customerId)
        let localReceipt = ImageStorageService.shared.loadImage(relativePath: order.localImagePath)
        let receiptImage = localReceipt ?? cloudReceiptImage
        let batchImage = ImageStorageService.shared.loadImage(relativePath: order.originalBatchImagePath)

        return ScrollView {
            VStack(spacing: 14) {
                // 1. Customer AI Warning Banner
                if let cust = linkedCustomer, cust.hasWarning {
                    CustomerWarningBanner(customer: cust)
                }

                // 2. Receipt Image + 1-Click Download
                if let img = receiptImage {
                    VStack(spacing: 8) {
                        Button {
                            zoomTitle = order.invoiceCode.isEmpty ? "Hóa đơn" : order.invoiceCode
                            showZoomImage = img
                        } label: {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 240)
                                .frame(maxWidth: .infinity)
                                .background(Color.black.opacity(0.04))
                                .cornerRadius(12)
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 8) {
                            Button {
                                saveImageToPhotos(img, label: "ảnh hóa đơn")
                            } label: {
                                Label("Tải ảnh", systemImage: "arrow.down.to.line")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                rotateSavedReceipt(order: order, image: img)
                            } label: {
                                Label("Xoay 90°", systemImage: "rotate.right")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            if let batchImg = batchImage {
                                Button {
                                    zoomTitle = "Ảnh chụp gốc"
                                    showZoomImage = batchImg
                                } label: {
                                    Label("Ảnh gốc", systemImage: "photo")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                } else if let cloudUrl = order.cloudImageUrl, !cloudUrl.isEmpty {
                    Group {
                        if isDownloadingCloud {
                            ProgressView("Đang tải ảnh từ Cloud...").padding()
                        } else {
                            Button {
                                loadCloudReceipt(from: cloudUrl)
                            } label: {
                                Label("Xem & Tải ảnh từ Cloud", systemImage: "icloud.and.arrow.down")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .onAppear { loadCloudReceipt(from: cloudUrl) }
                }

                // 3. Single Primary Action Button
                if order.needsCashHandover {
                    Button {
                        showHandoverSheet = true
                    } label: {
                        let ctaText = order.paymentMethod == .bankTransferShipper
                            ? "Đưa két \(order.collectAmount.vndFormatted)"
                            : "Nộp tiền \(order.collectAmount.vndFormatted)"
                        Label(ctaText, systemImage: "banknote.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(order.paymentMethod == .bankTransferShipper ? Color.purple : Color.orange)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                } else if order.orderType == .storePickup && order.status == .recordedOnly {
                    Button {
                        var updated = order
                        updated.paymentMethod = .bankTransferShipper
                        if updated.collectAmount == 0 && updated.totalAmount > 0 {
                            updated.collectAmount = updated.totalAmount
                        }
                        updated.status = .pendingHandover
                        store.saveOrder(updated)
                        store.showToast("Đã chuyển sang CK cá nhân")
                    } label: {
                        Label("CK cá nhân → Đưa két", systemImage: "arrow.left.arrow.right.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                    .tint(.purple)
                }

                // 4. Unified Info + Payment Card (Ưu tiên Tên khách hàng, không hiện badge Cloud)
                VStack(alignment: .leading, spacing: 9) {
                    let topCustomerName = linkedCustomer?.name.isEmpty == false ? linkedCustomer!.name : order.customerNameHint
                    if !topCustomerName.isEmpty {
                        Text(topCustomerName)
                            .font(.headline.weight(.bold))
                    }

                    HStack {
                        OrderStatusBadge(status: order.status)
                        if order.orderType == .delivery || order.paymentMethod == .bankTransferShipper {
                            PaymentBadge(method: order.paymentMethod)
                        }
                        Spacer()
                    }

                    Divider()

                    copyableInfoRow("Số CT (Mã OV)", value: order.invoiceCode)
                    if !order.deliveryCode.isEmpty {
                        copyableInfoRow("Mã đơn giao", value: order.deliveryCode)
                    }
                    if !order.invoiceCode.isEmpty && !order.deliveryCode.isEmpty {
                        HStack {
                            Text("Mã OV đầy đủ").font(.caption).foregroundColor(.secondary)
                            Spacer()
                            Button {
                                let combined = "\(order.invoiceCode)_SOOL_\(order.deliveryCode)"
                                UIPasteboard.general.string = combined
                                store.showToast("Đã copy \(combined)")
                            } label: {
                                Label("Copy OV_SOOL", systemImage: "doc.on.doc")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                    }

                    infoRow("Loại đơn", value: order.orderType.displayName)
                    infoRow("Thời gian", value: order.deliveryTime.shortDateTimeVN)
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
                        infoRow("Tổng giá trị đơn", value: order.totalAmount.vndFormatted)
                    }
                    if order.pointsUsed > 0 {
                        infoRow("Điểm sử dụng", value: "-\(order.pointsUsed.vndFormatted)")
                    }
                    if order.transferAmount > 0 {
                        infoRow("Đã chuyển khoản", value: order.transferAmount.vndFormatted)
                    }

                    HStack {
                        Text(order.paymentMethod == .bankTransferShipper ? "Cần đưa két / nộp" : "Tiền thu khách")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Text(order.status == .paidOnline ? "0đ (Đã CK ST)" : order.collectAmount.vndFormatted)
                            .font(.title3.weight(.bold))
                            .foregroundColor(order.status == .paidOnline ? .blue : (order.paymentMethod == .bankTransferShipper ? .purple : .orange))
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 5. Handover Info Card (if handed over)
                if order.status == .handedOver || !order.cashierName.isEmpty {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(order.cashierName, systemImage: "checkmark.seal.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.green)
                            if let ht = order.handoverTime {
                                Text("Lúc \(ht.shortDateTimeVN)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Button("Đổi tên") { showHandoverSheet = true }
                            .font(.caption.weight(.bold))
                    }
                    .padding(12)
                    .background(Color.green.opacity(0.09))
                    .cornerRadius(12)
                }

                // 6. Customer & Receiver Contact Card
                let displayName = linkedCustomer?.name.isEmpty == false ? linkedCustomer!.name : order.customerNameHint
                let displayPhone = linkedCustomer?.normalizedPhone.isEmpty == false ? linkedCustomer!.normalizedPhone : order.customerPhoneHint
                let displayAddress = !order.deliveryAddress.isEmpty ? order.deliveryAddress : (linkedCustomer?.address ?? "")

                if !displayName.isEmpty || !displayPhone.isEmpty || !order.customerPhoneLast4.isEmpty || !displayAddress.isEmpty || !order.receiverPhone.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Khách hàng")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            if let cust = linkedCustomer {
                                NavigationLink("Mở hồ sơ ›") {
                                    CustomerDetailView(customerId: cust.id)
                                }
                                .font(.caption.weight(.bold))
                            } else {
                                Button("Lưu danh bạ") { showCreateCustomerSheet = true }
                                    .font(.caption.weight(.bold))
                            }
                        }

                        if !displayName.isEmpty {
                            infoRow("Tên khách", value: displayName, bold: true)
                        }
                        if !displayPhone.isEmpty {
                            contactActionRow(label: "SĐT khách", phone: displayPhone, zaloLink: linkedCustomer?.effectiveZaloURL)
                        } else if !order.customerPhoneLast4.isEmpty {
                            infoRow("4 số cuối SĐT", value: "***\(order.customerPhoneLast4)")
                        }

                        if !order.receiverName.isEmpty || !order.receiverPhone.isEmpty {
                            Divider()
                            if !order.receiverName.isEmpty {
                                infoRow("Người nhận", value: order.receiverName, bold: true)
                            }
                            if !order.receiverPhone.isEmpty {
                                contactActionRow(label: "SĐT người nhận", phone: order.receiverPhone, zaloLink: nil)
                            }
                        }

                        if !displayAddress.isEmpty || linkedCustomer?.hasCoordinates == true {
                            Divider()
                            if !displayAddress.isEmpty {
                                Text(displayAddress).font(.caption)
                            }
                            Button {
                                ExternalAppsHelper.openGoogleMaps(
                                    latitude: linkedCustomer?.latitude,
                                    longitude: linkedCustomer?.longitude,
                                    address: displayAddress
                                )
                            } label: {
                                Label(
                                    linkedCustomer?.hasCoordinates == true ? "Chỉ đường Google Maps (GPS)" : "Mở Google Maps",
                                    systemImage: "map.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.blue)
                        }

                        if let cust = linkedCustomer, !cust.loyaltyBarcode.isEmpty,
                           let barcodeImg = BarcodeService.shared.generateBarcodeImage(code: cust.loyaltyBarcode, format: cust.loyaltyBarcodeFormat) {
                            Divider()
                            Button {
                                zoomTitle = "Mã tích điểm — \(cust.name)"
                                showZoomImage = barcodeImg
                            } label: {
                                Label("Hiện mã tích điểm Barcode (\(cust.loyaltyBarcode))", systemImage: "barcode.viewfinder")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.bordered)
                            .tint(.accentColor)
                        }
                    }
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(14)
                }
            }
            .padding(14)
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showEditSheet = true
                    } label: {
                        Label("Sửa thông tin đơn", systemImage: "pencil")
                    }

                    if let img = receiptImage, store.settings.isGeminiConfigured {
                        Button {
                            reScanWithGemini(order: order, image: img)
                        } label: {
                            Label(isReScanning ? "Đang quét AI..." : "Quét AI tự điền lại", systemImage: "sparkles")
                        }
                        .disabled(isReScanning)
                    }

                    if order.status != .cancelled {
                        Button(role: .destructive) {
                            showCancelAlert = true
                        } label: {
                            Label("Hủy / Bom hàng", systemImage: "xmark.octagon")
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Xóa đơn hàng", systemImage: "trash")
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
        .sheet(isPresented: $showCreateCustomerSheet) {
            let prefill = Customer(
                name: order.customerNameHint,
                phone: order.customerPhoneHint,
                address: order.deliveryAddress
            )
            CustomerFormView(existingCustomer: nil, prefillCustomer: prefill) { savedCustomer in
                var updated = order
                updated.customerId = savedCustomer.id
                if updated.customerPhoneHint.isEmpty { updated.customerPhoneHint = savedCustomer.phone }
                store.saveOrder(updated)
            }
        }
        .alert("Hủy / Hoàn đơn về siêu thị", isPresented: $showCancelAlert) {
            TextField("Lý do (VD: Khách bom hàng)", text: $cancelReason)
            Button("Xác nhận hủy", role: .destructive) {
                store.cancelOrder(order, reason: cancelReason)
                cancelReason = ""
            }
            Button("Đóng", role: .cancel) {}
        }
        .confirmationDialog("Xóa vĩnh viễn đơn hàng này?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Xóa đơn & ảnh hóa đơn", role: .destructive) {
                store.deleteOrder(order)
                dismiss()
            }
            Button("Hủy", role: .cancel) {}
        }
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
                Button {
                    UIPasteboard.general.string = value
                    store.showToast("Đã copy \(value)")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                        .padding(6)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundColor(.accentColor)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func contactActionRow(label: String, phone: String, zaloLink: String?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundColor(.secondary)
                Text(phone).font(.subheadline.weight(.bold)).textSelection(.enabled)
            }
            Spacer()
            Button {
                UIPasteboard.general.string = phone.normalizedVNPhone.isEmpty ? phone : phone.normalizedVNPhone
                store.showToast("Đã copy SĐT \(phone)")
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .padding(8)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundColor(.accentColor)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Button {
                ExternalAppsHelper.callPhone(phone)
            } label: {
                Image(systemName: "phone.fill")
                    .padding(8)
                    .background(Color.green.opacity(0.16))
                    .foregroundColor(.green)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Button {
                ExternalAppsHelper.openZalo(phone: phone, customLink: zaloLink)
                store.showToast("Đã copy \(phone) & mở Zalo")
            } label: {
                Text("Zalo")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func saveImageToPhotos(_ image: UIImage, label: String) {
        photoSaver.save(image) { error in
            DispatchQueue.main.async {
                if let err = error {
                    store.showToast("Lỗi lưu \(label): \(err.localizedDescription)")
                } else {
                    store.showToast("Đã tải \(label) về Ảnh iPhone!")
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
            maxDimension: 1800,
            quality: 0.82
        ) {
            if let oldPath = order.localImagePath, oldPath != newPath {
                ImageStorageService.shared.deleteImage(relativePath: oldPath)
            }
            var updated = order
            updated.localImagePath = newPath
            updated.cloudImageUrl = nil // Đẩy bản đã xoay đúng chiều lên Cloud
            cloudReceiptImage = rotated
            store.saveOrder(updated)
            store.showToast("Đã xoay ảnh hóa đơn 90°!")
        }
    }

    private func loadCloudReceipt(from urlString: String) {
        guard !isDownloadingCloud, cloudReceiptImage == nil, let url = URL(string: urlString) else { return }
        isDownloadingCloud = true
        Task {
            defer { isDownloadingCloud = false }
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = UIImage(data: data) {
                cloudReceiptImage = img
            }
        }
    }

    private func reScanWithGemini(order: Order, image: UIImage) {
        isReScanning = true
        Task {
            defer { isReScanning = false }
            var result: GeminiImageAnalysisResult?
            var usedOffline = false

            if store.settings.preferOfflineOCR || !store.settings.isGeminiConfigured {
                result = await LocalBHXOCRService.shared.analyzeImage(image)
                usedOffline = true
            } else {
                do {
                    result = try await GeminiService.shared.analyzeImage(image, settings: store.settings)
                } catch {
                    // Tự động chuyển sang Apple Vision OCR trên iPhone nếu Gemini hết quota 429 hoặc mất mạng
                    if let fallback = await LocalBHXOCRService.shared.analyzeImage(image) {
                        result = fallback
                        usedOffline = true
                    } else {
                        store.showToast("Lỗi quét AI: \(error.localizedDescription)")
                        return
                    }
                }
            }

            if let res = result,
               let first = store.buildReviewDrafts(from: res, originalImage: image).first {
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
                store.showToast(usedOffline ? "Đã đọc Offline trên iPhone cập nhật xong!" : "Đã quét AI cập nhật xong!")
            } else {
                store.showToast("Không nhận diện được hóa đơn trong ảnh này")
            }
        }
    }
}

// MARK: - Clean Edit Order Modal

private struct OrderEditSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State var order: Order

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
                Section("Thông tin chính") {
                    TextField("Số CT (OV + 15 số)", text: $order.invoiceCode)
                        .textInputAutocapitalization(.characters)

                    if let dup = duplicateInvoiceOrder {
                        Label("Mã hóa đơn \(dup.invoiceCode) đã tồn tại (không được trùng)!", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red)
                    } else if hasInvalidInvoiceFormat {
                        Label("Mã hóa đơn BHX phải bắt đầu bằng OV và đủ 17 ký tự!", systemImage: "exclamationmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.orange)
                    }

                    TextField("Mã đơn giao hàng", text: $order.deliveryCode)
                    Picker("Loại đơn", selection: $order.orderType) {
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
                    DatePicker("Thời gian", selection: $order.deliveryTime)
                        .environment(\.locale, Locale(identifier: "vi_VN"))
                }

                Section("Số tiền (VNĐ)") {
                    HStack {
                        Text(order.paymentMethod == .bankTransferShipper ? "Cần đưa két" : "Tiền thu khách")
                        Spacer()
                        TextField("0", value: $order.collectAmount, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Tổng tiền đơn")
                        Spacer()
                        TextField("0", value: $order.totalAmount, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                }

                Section("Khách hàng & Ghi chú") {
                    TextField("Tên khách hàng", text: $order.customerNameHint)
                    TextField("SĐT khách", text: $order.customerPhoneHint)
                        .keyboardType(.phonePad)
                    TextField("Địa chỉ giao", text: $order.deliveryAddress, axis: .vertical)
                    TextField("Nội dung đơn", text: $order.summary, axis: .vertical)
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
        }
    }
}
