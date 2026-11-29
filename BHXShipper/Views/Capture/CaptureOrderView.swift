import SwiftUI
import UIKit

/// Màn hình Chụp Hóa đơn giấy (1 hoặc nhiều hóa đơn trong 1 ảnh -> tự tách & cắt + xoay thẳng)
/// HOẶC nhập Ảnh chụp màn hình App giao hàng BHX (tự so sánh & ghép thông tin với hóa đơn đã có)
struct CaptureOrderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showCamera = false
    @State private var showPhotoLibrary = false

    @State private var capturedImage: UIImage? = nil
    @State private var isAnalyzing = false
    @State private var analysisError: String? = nil
    @State private var detectedSourceType: GeminiImageSourceType = .receiptPhoto
    @State private var drafts: [DraftScannedOrder] = []

    @State private var zoomPreviewImage: UIImage? = nil
    @State private var zoomPreviewTitle: String = "Xem hóa đơn"

    var body: some View {
        NavigationStack {
            Group {
                if let image = capturedImage {
                    if isAnalyzing {
                        analyzingView(image: image)
                    } else if !drafts.isEmpty {
                        reviewDraftsView(originalImage: image)
                    } else {
                        fallbackOrErrorView(image: image)
                    }
                } else {
                    emptyCaptureLanding
                }
            }
            .navigationTitle(drafts.isEmpty ? "Chụp / Nhập đơn" : "Xác nhận (\(drafts.filter { $0.isSelected }.count) đơn)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                if capturedImage != nil && !isAnalyzing {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Chụp lại") {
                            resetCapture()
                        }
                    }
                }
            }
            .sheet(isPresented: $showCamera) {
                ImagePicker(sourceType: .camera) { image in
                    handlePickedImage(image)
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showPhotoLibrary) {
                ImagePicker(sourceType: .photoLibrary) { image in
                    handlePickedImage(image)
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: Binding(
                get: { zoomPreviewImage != nil },
                set: { if !$0 { zoomPreviewImage = nil } }
            )) {
                if let img = zoomPreviewImage {
                    ZoomableImageView(image: img, title: zoomPreviewTitle)
                }
            }
        }
    }

    // MARK: - 1. Landing View

    private var emptyCaptureLanding: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    Image(systemName: "doc.viewfinder.fill")
                        .font(.system(size: 56))
                        .foregroundColor(.accentColor)
                    Text("Chụp Hóa Đơn hoặc Ảnh App Giao Hàng")
                        .font(.title3.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("AI tự nhận diện 1 hoặc nhiều hóa đơn giấy trong cùng 1 ảnh (tự cắt & xoay thẳng), hoặc đọc ảnh chụp màn hình App BHX để tự ghép SĐT, địa chỉ và Mã đơn giao hàng.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 20)

                VStack(spacing: 12) {
                    Button {
                        showCamera = true
                    } label: {
                        Label("Mở Camera chụp hóa đơn", systemImage: "camera.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }

                    Button {
                        showPhotoLibrary = true
                    } label: {
                        Label("Chọn ảnh từ Thư viện (Bill / Ảnh màn hình App)", systemImage: "photo.on.rectangle.angled")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Color(.secondarySystemBackground))
                            .foregroundColor(.primary)
                            .cornerRadius(14)
                    }
                }

                if !store.settings.isGeminiConfigured {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "key.fill")
                            .foregroundColor(.orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Chưa nhập Gemini API Key")
                                .font(.subheadline.weight(.bold))
                            Text("Bạn vẫn có thể chụp lưu ảnh ngay và nhập tay, hoặc vào tab Cài đặt dán Gemini API Key (miễn phí từ Google AI Studio) để AI tự bóc tách.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.12))
                    .cornerRadius(12)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Mẹo chụp nhiều hóa đơn siêu chuẩn:")
                        .font(.subheadline.weight(.semibold))
                    Label("Đặt 2–4 hóa đơn phẳng cạnh nhau, không chồng đè chữ.", systemImage: "rectangle.split.3x1")
                    Label("Bill xoay ngang vẫn tự xoay thẳng đứng sau khi cắt.", systemImage: "rotate.right")
                    Label("Ảnh chụp màn hình App BHX sẽ tự ghép vào bill theo Số CT (OV...) hoặc 4 số cuối SĐT.", systemImage: "link")
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(12)
            }
            .padding(20)
        }
    }

    // MARK: - 2. Analyzing Progress View

    private func analyzingView(image: UIImage) -> some View {
        VStack(spacing: 20) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxHeight: 280)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.accentColor.opacity(0.4), lineWidth: 2)
                )

            ProgressView()
                .scaleEffect(1.3)
            Text("Gemini AI đang phân tích & tách hóa đơn...")
                .font(.headline)
            Text("Ảnh gốc đã giữ sẵn trên máy. Quá trình đọc & cắt ảnh thường mất 1–3 giây.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button("Không chờ AI — Nhập tay ngay") {
                isAnalyzing = false
                createManualFallbackDraft(image: image)
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
        }
        .padding(20)
    }

    // MARK: - 3. Error / Offline Fallback View

    private func fallbackOrErrorView(image: UIImage) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 220)
                    .cornerRadius(12)

                if let err = analysisError {
                    Text(err)
                        .font(.subheadline)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(12)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(10)
                }

                HStack(spacing: 12) {
                    Button("Thử quét AI lại") {
                        runGeminiAnalysis(on: image)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Lưu ảnh & Nhập tay") {
                        createManualFallbackDraft(image: image)
                    }
                    .buttonStyle(.bordered)
                }

                Button("Lưu nhanh chờ quét AI sau (Offline)") {
                    savePendingOfflineOrder(image: image)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.orange)
            }
            .padding(20)
        }
    }

    // MARK: - 4. Review & Edit Extracted Drafts (Single or Multi-Receipt)

    private func reviewDraftsView(originalImage: UIImage) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    // Header info banner
                    HStack(spacing: 10) {
                        Image(systemName: detectedSourceType == .receiptPhoto ? "doc.text.fill" : "iphone.gen3")
                            .font(.title3)
                            .foregroundColor(.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(detectedSourceType == .receiptPhoto
                                 ? "Hóa đơn giấy — Tách được \(drafts.count) đơn"
                                 : "Ảnh màn hình App BHX — Đọc được \(drafts.count) đơn")
                                .font(.subheadline.weight(.bold))
                            Text("Kiểm tra nhanh Số CT, tiền thu khách và trạng thái ghép trước khi lưu.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Ảnh gốc") {
                            zoomPreviewTitle = "Ảnh chụp gốc"
                            zoomPreviewImage = originalImage
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(12)

                    ForEach($drafts) { $draft in
                        DraftOrderCard(
                            draft: $draft,
                            originalImage: originalImage,
                            linkedCustomer: store.customer(forId: draft.matchedCustomerId),
                            onPreviewImage: { img, title in
                                zoomPreviewTitle = title
                                zoomPreviewImage = img
                            }
                        )
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))

            // Sticky Commit Footer
            VStack(spacing: 6) {
                let selectedCount = drafts.filter { $0.isSelected }.count
                let mergeCount = drafts.filter { $0.isSelected && $0.mergeWithExisting }.count
                let newCount = selectedCount - mergeCount

                Button {
                    let result = store.commitReviewDrafts(drafts, originalImage: originalImage)
                    if result.merged > 0 && result.savedNew > 0 {
                        store.showToast("Đã lưu \(result.savedNew) đơn mới & ghép \(result.merged) đơn!")
                    } else if result.merged > 0 {
                        store.showToast("Đã tự ghép thông tin vào \(result.merged) đơn có sẵn!")
                    } else {
                        store.showToast("Đã lưu \(result.savedNew) đơn mới vào máy!")
                    }
                    dismiss()
                } label: {
                    let labelText: String = {
                        if mergeCount > 0 && newCount > 0 {
                            return "Lưu \(newCount) mới & Ghép \(mergeCount) đơn"
                        } else if mergeCount > 0 {
                            return "Xác nhận Ghép \(mergeCount) đơn"
                        } else {
                            return "Lưu tất cả (\(selectedCount) đơn)"
                        }
                    }()
                    Text(labelText)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(selectedCount > 0 ? Color.accentColor : Color.gray)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                }
                .disabled(selectedCount == 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.systemBackground).shadow(color: .black.opacity(0.08), radius: 6, y: -2))
        }
    }

    // MARK: - Logic

    private func resetCapture() {
        capturedImage = nil
        drafts = []
        analysisError = nil
        isAnalyzing = false
    }

    private func handlePickedImage(_ image: UIImage) {
        let normalized = ImageStorageService.shared.normalizeOrientation(image)
        capturedImage = normalized
        analysisError = nil
        drafts = []

        if store.settings.isGeminiConfigured {
            runGeminiAnalysis(on: normalized)
        } else {
            analysisError = "Chưa nhập Gemini API Key trong tab Cài đặt nên AI chưa tự động điền hóa đơn. Hãy vào Cài đặt dán API Key miễn phí từ Google AI Studio, hoặc bấm 'Lưu ảnh & Nhập tay' bên dưới."
        }
    }

    private func runGeminiAnalysis(on image: UIImage) {
        isAnalyzing = true
        analysisError = nil
        Task {
            do {
                let result = try await GeminiService.shared.analyzeImage(image, settings: store.settings)
                detectedSourceType = result.sourceType
                let generated = store.buildReviewDrafts(from: result, originalImage: image)
                isAnalyzing = false
                if generated.isEmpty {
                    analysisError = "AI không tìm thấy hóa đơn rõ ràng trong ảnh này. Bạn có thể chụp lại hoặc nhập tay."
                } else {
                    drafts = generated
                }
            } catch {
                isAnalyzing = false
                analysisError = error.localizedDescription
            }
        }
    }

    private func createManualFallbackDraft(image: UIImage) {
        detectedSourceType = .receiptPhoto
        drafts = [
            DraftScannedOrder(
                isSelected: true,
                sourceType: .receiptPhoto,
                croppedImage: image,
                useCroppedImage: false
            )
        ]
    }

    private func savePendingOfflineOrder(image: UIImage) {
        let savedPath = ImageStorageService.shared.saveImage(image, folder: .receipts)
        let order = Order(
            orderType: .delivery,
            paymentMethod: .cash,
            status: .pendingHandover,
            summary: "Ảnh lưu nhanh offline — Bấm Quét AI lại khi có mạng",
            deliveryTime: Date(),
            localImagePath: savedPath,
            ocrStatus: .pending,
            syncStatus: .pending
        )
        store.saveOrder(order)
        store.showToast("Đã lưu ảnh hóa đơn trên máy (chờ quét AI sau)")
        dismiss()
    }
}

// MARK: - Individual Draft Review Card

private struct DraftOrderCard: View {
    @Binding var draft: DraftScannedOrder
    let originalImage: UIImage
    let linkedCustomer: Customer?
    let onPreviewImage: (UIImage, String) -> Void

    @State private var isExpanded: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top bar: Checkbox + Invoice/Delivery code + Expand toggle
            HStack(spacing: 10) {
                Button {
                    draft.isSelected.toggle()
                } label: {
                    Image(systemName: draft.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundColor(draft.isSelected ? .accentColor : .gray)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 4) {
                    Text(!draft.invoiceCode.isEmpty ? draft.invoiceCode : (!draft.deliveryCode.isEmpty ? "ĐGH: \(draft.deliveryCode)" : "Đơn mới"))
                        .font(.subheadline.weight(.bold))
                    HStack(spacing: 6) {
                        OrderStatusBadge(status: draft.status)
                        if draft.orderType == .delivery {
                            PaymentBadge(method: draft.paymentMethod)
                        }
                    }
                    if draft.status == .paidOnline {
                        Text("Tổng đơn: \(draft.totalAmount.vndFormatted) • Thu khách: 0đ (Đã CK siêu thị)")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.blue)
                    } else if draft.orderType == .storePickup {
                        Text("Nhận tại siêu thị • Tổng đơn: \(draft.totalAmount.vndFormatted) (Chỉ lưu vết)")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.teal)
                    } else {
                        Text("Tổng đơn: \(draft.totalAmount.vndFormatted) • Thu khách: \(draft.collectAmount.vndFormatted)")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.orange)
                    }
                }

                Spacer()

                Button {
                    withAnimation { isExpanded.toggle() }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .foregroundColor(.secondary)
                        .padding(6)
                }
                .buttonStyle(.plain)
            }

            // Duplicate Warning
            if let dup = draft.duplicateWarning {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(dup)
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(.red)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.1))
                .cornerRadius(8)
            }

            // Auto-Merge Banner (Bill giấy <-> Màn hình App BHX)
            if let reason = draft.matchReason {
                HStack {
                    Image(systemName: "link.circle.fill")
                        .foregroundColor(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tự ghép đơn có sẵn")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.blue)
                        Text(reason)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $draft.mergeWithExisting)
                        .labelsHidden()
                }
                .padding(10)
                .background(Color.blue.opacity(0.09))
                .cornerRadius(10)
            }

            // Customer Warning Banner (Red / Amber / Green)
            if let cust = linkedCustomer, cust.hasWarning {
                CustomerWarningBanner(customer: cust)
            }

            if isExpanded {
                // Cropped Receipt Thumbnail Preview
                if draft.sourceType == .receiptPhoto, let cropped = draft.croppedImage {
                    HStack(spacing: 12) {
                        let shownImg = draft.useCroppedImage ? cropped : originalImage
                        Button {
                            onPreviewImage(shownImg, draft.invoiceCode.isEmpty ? "Hóa đơn đã cắt" : draft.invoiceCode)
                        } label: {
                            Image(uiImage: shownImg)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 78, height: 104)
                                .clipped()
                                .cornerRadius(8)
                                .overlay(
                                    Image(systemName: "magnifyingglass.circle.fill")
                                        .foregroundColor(.white)
                                        .shadow(radius: 2)
                                        .padding(4),
                                    alignment: .bottomTrailing
                                )
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Ảnh hóa đơn đã cắt riêng")
                                .font(.caption.weight(.semibold))
                            Toggle("Dùng ảnh cắt tự động", isOn: $draft.useCroppedImage)
                                .font(.caption)
                            Text("Bấm vào ảnh để phóng to kiểm tra.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // Order Type, Payment & Auto Status Pickers
                Picker("Loại đơn", selection: $draft.orderType) {
                    ForEach(OrderType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: draft.orderType) { newType in
                    draft.status = Order.defaultStatus(
                        orderType: newType,
                        paymentMethod: draft.paymentMethod,
                        collectAmount: draft.collectAmount
                    )
                }

                if draft.orderType == .delivery {
                    Picker("Thanh toán", selection: $draft.paymentMethod) {
                        ForEach(PaymentMethod.allCases) { pm in
                            Text(pm.shortLabel).tag(pm)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.paymentMethod) { newPM in
                        if newPM == .bankTransferStore {
                            draft.collectAmount = 0
                            draft.status = .paidOnline
                        } else {
                            if draft.collectAmount == 0 && draft.totalAmount > 0 {
                                draft.collectAmount = draft.totalAmount
                            }
                            draft.status = Order.defaultStatus(
                                orderType: draft.orderType,
                                paymentMethod: newPM,
                                collectAmount: draft.collectAmount
                            )
                        }
                    }
                }

                HStack {
                    Text("Trạng thái tự điền")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.secondary)
                    Spacer()
                    Picker("Trạng thái", selection: $draft.status) {
                        ForEach(OrderStatus.allCases) { st in
                            Text(st.displayName).tag(st)
                        }
                    }
                    .pickerStyle(.menu)
                    .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(8)

                // Core Fields
                Group {
                    labeledField("Số CT (OV...)", text: $draft.invoiceCode)
                    labeledField("Mã đơn giao hàng", text: $draft.deliveryCode)
                    labeledField("Khung / Mốc giao", text: $draft.deliverySlot)

                    HStack(spacing: 10) {
                        numberField("Tiền thu khách (VNĐ)", value: $draft.collectAmount)
                        numberField("Tổng tiền đơn", value: $draft.totalAmount)
                    }

                    DatePicker("Thời gian giao", selection: $draft.deliveryTime)
                        .font(.caption)
                        .environment(\.locale, Locale(identifier: "vi_VN"))

                    labeledField("Nội dung chính", text: $draft.summary)
                    labeledField("Tên khách hàng", text: $draft.customerNameHint)
                    HStack(spacing: 10) {
                        labeledField("SĐT khách", text: $draft.customerPhoneHint, keyboard: .phonePad)
                        labeledField("4 số cuối", text: $draft.customerPhoneLast4, keyboard: .numberPad)
                            .frame(width: 95)
                    }
                    if !draft.receiverName.isEmpty || !draft.receiverPhone.isEmpty {
                        HStack(spacing: 10) {
                            labeledField("Người nhận", text: $draft.receiverName)
                            labeledField("SĐT người nhận", text: $draft.receiverPhone, keyboard: .phonePad)
                        }
                    }
                    labeledField("Địa chỉ giao", text: $draft.deliveryAddress)
                    labeledField("Ghi chú", text: $draft.note)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
        .opacity(draft.isSelected ? 1.0 : 0.55)
    }

    private func labeledField(_ label: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundColor(.secondary)
            TextField(label, text: text)
                .keyboardType(keyboard)
                .font(.subheadline)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(8)
        }
    }

    private func numberField(_ label: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundColor(.secondary)
            TextField("0", value: value, format: .number)
                .keyboardType(.numberPad)
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(8)
        }
    }
}
