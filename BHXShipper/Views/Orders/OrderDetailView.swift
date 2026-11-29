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
        let receiptImage = ImageStorageService.shared.loadImage(relativePath: order.localImagePath)
        let batchImage = ImageStorageService.shared.loadImage(relativePath: order.originalBatchImagePath)

        return ScrollView {
            VStack(spacing: 16) {
                // 1. Customer AI Warning Banner
                if let cust = linkedCustomer, cust.hasWarning {
                    CustomerWarningBanner(customer: cust)
                }

                // 2. Receipt Image Preview (Tap to Pinch-Zoom & Share)
                if let img = receiptImage {
                    VStack(spacing: 8) {
                        Button {
                            zoomTitle = order.invoiceCode.isEmpty ? "Hóa đơn" : order.invoiceCode
                            showZoomImage = img
                        } label: {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 260)
                                .frame(maxWidth: .infinity)
                                .background(Color.black.opacity(0.05))
                                .cornerRadius(12)
                                .overlay(
                                    Label("Bấm phóng to / Chia sẻ", systemImage: "magnifyingglass")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(.ultraThinMaterial)
                                        .clipShape(Capsule())
                                        .padding(10),
                                    alignment: .bottomTrailing
                                )
                        }
                        .buttonStyle(.plain)

                        if let batchImg = batchImage {
                            Button {
                                zoomTitle = "Ảnh chụp gốc (nhiều hóa đơn)"
                                showZoomImage = batchImg
                            } label: {
                                Label("Xem ảnh gốc chưa cắt", systemImage: "photo")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                    }
                }

                // 3. Primary Handover Action Button
                if order.needsCashHandover {
                    Button {
                        showHandoverSheet = true
                    } label: {
                        Label("Giao \(order.collectAmount.vndFormatted) cho thu ngân", systemImage: "banknote.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.orange)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }
                }

                // Re-scan AI button whenever a receipt photo exists & Gemini API Key is configured
                if let img = receiptImage, store.settings.isGeminiConfigured,
                   (order.ocrStatus == .pending || order.invoiceCode.isEmpty || order.totalAmount == 0) {
                    Button {
                        reScanWithGemini(order: order, image: img)
                    } label: {
                        if isReScanning {
                            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 10)
                        } else {
                            Label("Quét AI tự điền lại thông tin hóa đơn", systemImage: "sparkles")
                                .font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }

                // 4. Order Info Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        OrderStatusBadge(status: order.status)
                        if order.orderType == .delivery {
                            PaymentBadge(method: order.paymentMethod)
                        }
                        Spacer()
                        SyncStatusBadge(status: order.syncStatus)
                    }

                    Divider()

                    infoRow("Số CT (Mã hóa đơn)", value: order.invoiceCode.isEmpty ? "—" : order.invoiceCode, bold: true)
                    if !order.deliveryCode.isEmpty {
                        infoRow("Mã đơn giao hàng", value: order.deliveryCode, bold: true)
                    }
                    infoRow("Loại đơn", value: order.orderType.displayName)
                    infoRow("Thời gian giao", value: order.deliveryTime.shortDateTimeVN)
                    if !order.deliverySlot.isEmpty {
                        infoRow("Khung / Mốc giao", value: order.deliverySlot)
                    }
                    if !order.summary.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Nội dung chính")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(order.summary)
                                .font(.subheadline)
                        }
                    }
                    if !order.note.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Ghi chú")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(order.note)
                                .font(.subheadline)
                                .foregroundColor(.orange)
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 5. Financial Breakdown Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("Chi tiết thanh toán")
                        .font(.headline)
                    infoRow("Tổng giá trị đơn", value: order.totalAmount.vndFormatted)
                    if order.shippingFee > 0 {
                        infoRow("Phí giao hàng", value: order.shippingFee.vndFormatted)
                    }
                    if order.pointsUsed > 0 {
                        infoRow("Điểm sử dụng", value: "-\(order.pointsUsed.vndFormatted)")
                    }
                    if order.transferAmount > 0 {
                        infoRow("Đã chuyển khoản", value: order.transferAmount.vndFormatted)
                    }
                    Divider()
                    HStack {
                        Text("Tiền thu khách hàng")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Text(order.collectAmount.vndFormatted)
                            .font(.title3.weight(.bold))
                            .foregroundColor(order.collectAmount > 0 ? .orange : .blue)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 6. Cashier Handover Info Card
                if order.status == .handedOver || !order.cashierName.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("Đã bàn giao thu ngân", systemImage: "checkmark.seal.fill")
                                .font(.headline)
                                .foregroundColor(.green)
                            Spacer()
                            Button("Sửa tên") {
                                showHandoverSheet = true
                            }
                            .font(.caption.weight(.bold))
                        }
                        infoRow("Thu ngân nhận tiền", value: order.cashierName, bold: true)
                        if let ht = order.handoverTime {
                            infoRow("Thời gian giao tiền", value: ht.shortDateTimeVN, bold: true)
                        }
                    }
                    .padding(14)
                    .background(Color.green.opacity(0.08))
                    .cornerRadius(14)
                }

                // 7. Customer & Receiver Contact Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Khách hàng & Giao nhận")
                            .font(.headline)
                        Spacer()
                        if let cust = linkedCustomer {
                            NavigationLink("Hồ sơ khách") {
                                CustomerDetailView(customerId: cust.id)
                            }
                            .font(.caption.weight(.bold))
                        } else {
                            Button("Lưu vào Danh bạ") {
                                showCreateCustomerSheet = true
                            }
                            .font(.caption.weight(.bold))
                        }
                    }

                    let displayName = linkedCustomer?.name.isEmpty == false ? linkedCustomer!.name : order.customerNameHint
                    let displayPhone = linkedCustomer?.normalizedPhone.isEmpty == false ? linkedCustomer!.normalizedPhone : order.customerPhoneHint
                    let displayAddress = !order.deliveryAddress.isEmpty ? order.deliveryAddress : (linkedCustomer?.address ?? "")

                    if !displayName.isEmpty {
                        infoRow("Khách đặt", value: displayName, bold: true)
                    }
                    if !displayPhone.isEmpty {
                        contactActionRow(label: "SĐT khách", phone: displayPhone, zaloLink: linkedCustomer?.effectiveZaloURL)
                    } else if !order.customerPhoneLast4.isEmpty {
                        infoRow("4 số cuối SĐT (bill)", value: "***\(order.customerPhoneLast4)")
                    }

                    if !order.receiverName.isEmpty || !order.receiverPhone.isEmpty {
                        Divider()
                        if !order.receiverName.isEmpty {
                            infoRow("Người nhận hộ", value: order.receiverName, bold: true)
                        }
                        if !order.receiverPhone.isEmpty {
                            contactActionRow(label: "SĐT người nhận", phone: order.receiverPhone, zaloLink: nil)
                        }
                    }

                    if !displayAddress.isEmpty || linkedCustomer?.hasCoordinates == true {
                        Divider()
                        if !displayAddress.isEmpty {
                            Text(displayAddress)
                                .font(.subheadline)
                        }
                        Button {
                            ExternalAppsHelper.openGoogleMaps(
                                latitude: linkedCustomer?.latitude,
                                longitude: linkedCustomer?.longitude,
                                address: displayAddress
                            )
                        } label: {
                            Label(
                                linkedCustomer?.hasCoordinates == true ? "Chỉ đường Google Maps (Tọa độ GPS)" : "Mở địa chỉ trên Google Maps",
                                systemImage: "map.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 8. Secondary Danger Actions
                HStack(spacing: 12) {
                    if order.status != .cancelled {
                        Button(role: .destructive) {
                            showCancelAlert = true
                        } label: {
                            Label("Hủy / Bom hàng", systemImage: "xmark.octagon")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                    }

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Xóa đơn", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Sửa") { showEditSheet = true }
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
            TextField("Lý do (VD: Khách không nghe máy / Bom hàng)", text: $cancelReason)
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
        }
    }

    private func contactActionRow(label: String, phone: String, zaloLink: String?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(phone)
                    .font(.subheadline.weight(.bold))
            }
            Spacer()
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

    private func reScanWithGemini(order: Order, image: UIImage) {
        isReScanning = true
        Task {
            defer { isReScanning = false }
            do {
                let result = try await GeminiService.shared.analyzeImage(image, settings: store.settings)
                if let first = store.buildReviewDrafts(from: result, originalImage: image).first {
                    var updated = order
                    updated.invoiceCode = first.invoiceCode
                    updated.deliveryCode = first.deliveryCode
                    updated.deliverySlot = first.deliverySlot
                    updated.summary = first.summary
                    updated.deliveryTime = first.deliveryTime
                    updated.orderType = first.orderType
                    updated.paymentMethod = first.paymentMethod
                    updated.shippingFee = first.shippingFee
                    updated.totalAmount = first.totalAmount
                    updated.collectAmount = first.collectAmount
                    updated.transferAmount = first.transferAmount
                    updated.pointsUsed = first.pointsUsed
                    updated.customerNameHint = first.customerNameHint
                    updated.customerPhoneHint = first.customerPhoneHint
                    updated.customerPhoneLast4 = first.customerPhoneLast4
                    updated.ocrStatus = .done
                    updated.status = Order.defaultStatus(
                        orderType: updated.orderType,
                        paymentMethod: updated.paymentMethod,
                        collectAmount: updated.collectAmount,
                        cashierName: updated.cashierName
                    )
                    store.saveOrder(updated)
                    store.showToast("Đã quét AI cập nhật xong!")
                }
            } catch {
                store.showToast("Lỗi quét AI: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - Edit Order Modal

private struct OrderEditSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State var order: Order

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin đơn") {
                    TextField("Số CT (OV...)", text: $order.invoiceCode)
                    TextField("Mã đơn giao hàng", text: $order.deliveryCode)
                    TextField("Khung / Mốc giao", text: $order.deliverySlot)
                    DatePicker("Thời gian giao", selection: $order.deliveryTime)
                        .environment(\.locale, Locale(identifier: "vi_VN"))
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
                            if order.orderType == .delivery {
                                order.status = .paidOnline
                            }
                        } else if order.orderType == .delivery && order.status == .paidOnline {
                            if order.collectAmount == 0 && order.totalAmount > 0 {
                                order.collectAmount = order.totalAmount
                            }
                            order.status = .pendingHandover
                        }
                    }
                    Picker("Trạng thái", selection: $order.status) {
                        ForEach(OrderStatus.allCases) { s in Text(s.displayName).tag(s) }
                    }
                }

                Section("Số tiền (VNĐ)") {
                    HStack {
                        Text("Tiền thu khách hàng")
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
                    HStack {
                        Text("Phí giao hàng")
                        Spacer()
                        TextField("0", value: $order.shippingFee, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                }

                Section("Nội dung & Khách hàng") {
                    TextField("Nội dung chính", text: $order.summary, axis: .vertical)
                    TextField("Tên khách hàng", text: $order.customerNameHint)
                    TextField("SĐT khách", text: $order.customerPhoneHint)
                        .keyboardType(.phonePad)
                    TextField("Người nhận", text: $order.receiverName)
                    TextField("SĐT người nhận", text: $order.receiverPhone)
                        .keyboardType(.phonePad)
                    TextField("Địa chỉ giao", text: $order.deliveryAddress, axis: .vertical)
                    TextField("Ghi chú", text: $order.note, axis: .vertical)
                }
            }
            .navigationTitle("Sửa đơn hàng")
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
                }
            }
        }
    }
}
