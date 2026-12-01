import SwiftUI
import UIKit

/// Màn hình Chụp / Nhập đơn siêu gọn:
/// - Chụp 1 ảnh nhiều hóa đơn (tự cắt & xoay thẳng) HOẶC chọn 1–10 ảnh từ Thư viện (tự ghép chéo bill + màn hình App BHX)
/// - Mỗi đơn chỉ hiện sẵn 5 thông tin cốt lõi để liếc kiểm tra 2 giây -> bấm Lưu ngay; trường phụ thu gọn trong "Chi tiết thêm"
struct CaptureOrderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showCamera = false
    @State private var showPhotoLibrary = false

    @State private var capturedImage: UIImage? = nil
    @State private var batchTotalImages: Int = 1
    @State private var batchCurrentIndex: Int = 1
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
                        Button("Chụp lại") { resetCapture() }
                    }
                }
            }
            .sheet(isPresented: $showCamera) {
                ImagePicker(sourceType: .camera) { image in
                    handlePickedMultipleImages([image])
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showPhotoLibrary) {
                MultiImagePicker(selectionLimit: 10) { images in
                    handlePickedMultipleImages(images)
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

    // MARK: - 1. Clean Landing

    private var emptyCaptureLanding: some View {
        VStack(spacing: 18) {
            Spacer()

            Image(systemName: "doc.viewfinder.fill")
                .font(.system(size: 56))
                .foregroundColor(.accentColor)

            VStack(spacing: 6) {
                Text("Chụp Hóa đơn hoặc Ảnh App BHX")
                    .font(.title3.weight(.bold))
                Text("Tự tách & cắt nhiều hóa đơn trong 1 ảnh, tự xoay thẳng và tự ghép thông tin từ ảnh chụp màn hình App giao hàng.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }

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
                    Label("Chọn 1–10 ảnh từ Thư viện", systemImage: "photo.on.rectangle.angled")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Color(.secondarySystemBackground))
                        .foregroundColor(.primary)
                        .cornerRadius(14)
                }
            }

            if !store.settings.isGeminiConfigured {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill").foregroundColor(.orange)
                    Text("Chưa nhập Gemini API Key trong tab Cài đặt — AI sẽ chưa tự động đọc hóa đơn.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(12)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(12)
            }

            Spacer()
        }
        .padding(20)
    }

    // MARK: - 2. Analyzing Progress

    private func analyzingView(image: UIImage) -> some View {
        VStack(spacing: 18) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxHeight: 260)
                .cornerRadius(14)

            ProgressView()
                .scaleEffect(1.25)

            Text(batchTotalImages > 1
                 ? "Đang quét ảnh \(batchCurrentIndex) / \(batchTotalImages)..."
                 : "AI đang tách & cắt hóa đơn...")
                .font(.headline)

            if batchTotalImages > 1 {
                ProgressView(value: Double(batchCurrentIndex), total: Double(batchTotalImages))
                    .padding(.horizontal, 36)
            }

            Button("Không chờ AI — Nhập tay ngay") {
                isAnalyzing = false
                createManualFallbackDraft(image: image)
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
        }
        .padding(20)
    }

    // MARK: - 3. Error / Offline Fallback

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

                HStack(spacing: 10) {
                    Button("Đọc Offline (0 token)") {
                        runOfflineVisionFallback(on: [image])
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Quét AI lại") {
                        runBatchGeminiAnalysis(on: [image])
                    }
                    .buttonStyle(.bordered)

                    Button("Nhập tay") {
                        createManualFallbackDraft(image: image)
                    }
                    .buttonStyle(.bordered)
                }

                Button("Lưu nhanh ảnh Offline (quét AI sau)") {
                    savePendingOfflineOrder(image: image)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.orange)
            }
            .padding(20)
        }
    }

    // MARK: - 4. Compact Review List (3 bills visible at once!)

    private func reviewDraftsView(originalImage: UIImage) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    HStack {
                        Label(
                            detectedSourceType == .receiptPhoto
                                ? "Tách được \(drafts.count) hóa đơn"
                                : "Đọc được \(drafts.count) đơn từ App BHX",
                            systemImage: detectedSourceType == .receiptPhoto ? "doc.text.fill" : "iphone.gen3"
                        )
                        .font(.subheadline.weight(.bold))
                        Spacer()
                        Button("Ảnh gốc") {
                            zoomPreviewTitle = "Ảnh chụp gốc"
                            zoomPreviewImage = originalImage
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 4)

                    ForEach($drafts) { $draft in
                        CompactDraftOrderCard(
                            draft: $draft,
                            originalImage: draft.sourceOriginalImage ?? originalImage,
                            linkedCustomer: store.customer(forId: draft.matchedCustomerId),
                            onPreviewImage: { img, title in
                                zoomPreviewTitle = title
                                zoomPreviewImage = img
                            }
                        )
                    }
                }
                .padding(14)
            }
            .background(Color(.systemGroupedBackground))

            // Sticky Commit Footer
            VStack(spacing: 4) {
                let validSelected = drafts.filter { d in
                    guard d.isSelected && !d.isDuplicateBlocked else { return false }
                    if d.sourceType == .receiptPhoto && !d.invoiceCode.isValidBHXInvoiceCode {
                        return false
                    }
                    return true
                }
                let selectedCount = validSelected.count
                let mergeCount = validSelected.filter { $0.mergeWithExisting }.count
                let newCount = selectedCount - mergeCount

                Button {
                    let result = store.commitReviewDrafts(drafts, originalImage: originalImage)
                    if result.merged > 0 && result.savedNew > 0 {
                        store.showToast("Đã lưu \(result.savedNew) mới & ghép \(result.merged) đơn!")
                    } else if result.merged > 0 {
                        store.showToast("Đã tự ghép vào \(result.merged) đơn có sẵn!")
                    } else {
                        store.showToast("Đã lưu \(result.savedNew) đơn mới!")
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
            .padding(.vertical, 10)
            .background(Color(.systemBackground).shadow(color: .black.opacity(0.08), radius: 5, y: -2))
        }
    }

    // MARK: - Logic

    private func resetCapture() {
        capturedImage = nil
        drafts = []
        analysisError = nil
        isAnalyzing = false
        batchTotalImages = 1
        batchCurrentIndex = 1
    }

    private func handlePickedMultipleImages(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        let normalizedList = images.map { ImageStorageService.shared.normalizeOrientation($0) }
        capturedImage = normalizedList[0]
        batchTotalImages = normalizedList.count
        batchCurrentIndex = 1
        analysisError = nil
        drafts = []

        if store.settings.preferOfflineOCR || !store.settings.isGeminiConfigured {
            runOfflineVisionFallback(on: normalizedList)
        } else {
            runBatchGeminiAnalysis(on: normalizedList)
        }
    }

    private func runBatchGeminiAnalysis(on images: [UIImage]) {
        isAnalyzing = true
        analysisError = nil
        batchTotalImages = images.count
        batchCurrentIndex = 1

        Task {
            var collectedDrafts: [DraftScannedOrder] = []
            var errors: [String] = []
            var usedOfflineCount = 0
            var lastSource: GeminiImageSourceType = .receiptPhoto

            for (idx, img) in images.enumerated() {
                batchCurrentIndex = idx + 1
                capturedImage = img
                do {
                    let result = try await GeminiService.shared.analyzeImage(img, settings: store.settings)
                    lastSource = result.sourceType
                    let generated = store.buildReviewDrafts(from: result, originalImage: img)
                    collectedDrafts.append(contentsOf: generated)
                } catch {
                    // TỰ ĐỘNG DỰ PHÒNG bằng Apple Vision trên iPhone khi Gemini dính 429 hết quota hoặc lỗi mạng!
                    if let localResult = await LocalBHXOCRService.shared.analyzeImage(img) {
                        lastSource = localResult.sourceType
                        let generated = store.buildReviewDrafts(from: localResult, originalImage: img)
                        if !generated.isEmpty {
                            collectedDrafts.append(contentsOf: generated)
                            usedOfflineCount += 1
                            continue
                        }
                    }
                    errors.append("Ảnh \(idx + 1): \(error.localizedDescription)")
                }
            }

            isAnalyzing = false
            detectedSourceType = lastSource
            let merged = store.mergeDraftsWithinBatch(collectedDrafts)

            if merged.isEmpty {
                analysisError = errors.isEmpty
                    ? "Không phát hiện hóa đơn Bách Hóa Xanh hợp lệ (mã hóa đơn phải bắt đầu bằng OV và đủ 17 ký tự)."
                    : errors.joined(separator: "\n")
            } else {
                drafts = merged
                if usedOfflineCount > 0 {
                    store.showToast("Gemini hết lượt — Đã tự đọc \(usedOfflineCount) ảnh bằng Apple Vision (0 token)!")
                } else if !errors.isEmpty {
                    store.showToast("Đọc được \(merged.count) đơn (\(errors.count) ảnh lỗi)")
                }
            }
        }
    }

    /// Đọc trực tiếp trên iPhone bằng Apple Vision (hoàn toàn miễn phí, không giới hạn lượt/ngày)
    private func runOfflineVisionFallback(on images: [UIImage]) {
        isAnalyzing = true
        analysisError = nil
        batchTotalImages = images.count
        batchCurrentIndex = 1

        Task {
            var collectedDrafts: [DraftScannedOrder] = []
            var lastSource: GeminiImageSourceType = .receiptPhoto

            for (idx, img) in images.enumerated() {
                batchCurrentIndex = idx + 1
                capturedImage = img
                if let localResult = await LocalBHXOCRService.shared.analyzeImage(img) {
                    lastSource = localResult.sourceType
                    let generated = store.buildReviewDrafts(from: localResult, originalImage: img)
                    collectedDrafts.append(contentsOf: generated)
                }
            }

            isAnalyzing = false
            detectedSourceType = lastSource
            let merged = store.mergeDraftsWithinBatch(collectedDrafts)

            if merged.isEmpty {
                analysisError = "Apple Vision chưa nhận ra hóa đơn BHX hợp lệ (OV đủ 17 ký tự). Với ảnh chụp nhiều bill cạnh nhau, hãy bật Gemini AI hoặc chụp rõ từng tờ."
            } else {
                drafts = merged
                store.showToast("Đã đọc \(merged.count) đơn bằng Apple Vision (0 token)!")
            }
        }
    }

    private func createManualFallbackDraft(image: UIImage) {
        let trimmed = ImageStorageService.shared.trimBackgroundAroundReceipt(image)
        detectedSourceType = .receiptPhoto
        drafts = [
            DraftScannedOrder(
                isSelected: true,
                sourceType: .receiptPhoto,
                croppedImage: trimmed,
                sourceOriginalImage: image,
                useCroppedImage: true
            )
        ]
    }

    private func savePendingOfflineOrder(image: UIImage) {
        let trimmed = ImageStorageService.shared.trimBackgroundAroundReceipt(image)
        let savedPath = ImageStorageService.shared.saveImage(trimmed, folder: .receipts)
        let order = Order(
            orderType: .delivery,
            paymentMethod: .cash,
            status: .pendingHandover,
            summary: "Ảnh lưu Offline — Quét AI sau",
            deliveryTime: Date(),
            localImagePath: savedPath,
            ocrStatus: .pending,
            syncStatus: .pending
        )
        store.saveOrder(order)
        store.showToast("Đã lưu ảnh hóa đơn (chờ quét AI sau)")
        dismiss()
    }
}

// MARK: - Compact Draft Card (5 core items visible, secondary fields collapsed cleanly)

private struct CompactDraftOrderCard: View {
    @Binding var draft: DraftScannedOrder
    let originalImage: UIImage
    let linkedCustomer: Customer?
    let onPreviewImage: (UIImage, String) -> Void

    @State private var showExtraFields: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. Header: Checkbox + Cropped Thumb + Số CT + Auto Status Badge
            HStack(alignment: .center, spacing: 10) {
                Button {
                    if !draft.isDuplicateBlocked {
                        draft.isSelected.toggle()
                    }
                } label: {
                    Image(systemName: draft.isDuplicateBlocked ? "nosign" : (draft.isSelected ? "checkmark.circle.fill" : "circle"))
                        .font(.title2)
                        .foregroundColor(draft.isDuplicateBlocked ? .red : (draft.isSelected ? .accentColor : .gray))
                }
                .buttonStyle(.plain)
                .disabled(draft.isDuplicateBlocked)

                if draft.sourceType == .receiptPhoto, let cropped = draft.croppedImage {
                    let shown = draft.useCroppedImage ? cropped : originalImage
                    Button {
                        onPreviewImage(shown, draft.invoiceCode.isEmpty ? "Hóa đơn" : draft.invoiceCode)
                    } label: {
                        Image(uiImage: shown)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 48, height: 64)
                            .clipped()
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 4) {
                    TextField("Số CT (OV...)", text: $draft.invoiceCode)
                        .font(.subheadline.weight(.bold))
                        .textInputAutocapitalization(.characters)

                    HStack(spacing: 6) {
                        OrderStatusBadge(status: draft.status)
                        if draft.totalAmount > 0 && draft.totalAmount != draft.collectAmount {
                            Text("Tổng \(draft.totalAmount.vndFormatted)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }

                    // Customer inline line
                    let custText: String = {
                        let name = linkedCustomer?.name.isEmpty == false ? linkedCustomer!.name : draft.customerNameHint
                        let phone = !draft.customerPhoneHint.isEmpty
                            ? draft.customerPhoneHint
                            : (draft.customerPhoneLast4.isEmpty ? "" : "***\(draft.customerPhoneLast4)")
                        return [name, phone].filter { !$0.isEmpty }.joined(separator: " • ")
                    }()
                    if !custText.isEmpty {
                        Text(custText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            // Alerts: Invalid OV / Duplicate / Auto-Merge / Customer Warning
            if draft.sourceType == .receiptPhoto && !draft.invoiceCode.isValidBHXInvoiceCode {
                Label("Mã hóa đơn phải bắt đầu bằng OV và đủ 17 ký tự (OV + 15 số) mới được lưu!", systemImage: "exclamationmark.octagon.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(8)
            }

            if let dup = draft.duplicateWarning {
                Label(dup, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(8)
            }

            if let reason = draft.matchReason {
                HStack(spacing: 8) {
                    Image(systemName: "link.circle.fill").foregroundColor(.blue)
                    Text(reason)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.blue)
                        .lineLimit(2)
                    Spacer()
                    Toggle("", isOn: $draft.mergeWithExisting)
                        .labelsHidden()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.blue.opacity(0.09))
                .cornerRadius(8)
            }

            if let cust = linkedCustomer, cust.hasWarning {
                CustomerWarningBanner(customer: cust)
            }

            // 2. Quick 2-Row Controls: Loại đơn & Thanh toán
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

            Picker("Thanh toán", selection: $draft.paymentMethod) {
                ForEach(PaymentMethod.allCases) { pm in
                    Text(pm.shortLabel).tag(pm)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: draft.paymentMethod) { newPM in
                if newPM == .bankTransferStore {
                    draft.collectAmount = 0
                    draft.status = draft.orderType == .storePickup ? .recordedOnly : .paidOnline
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

            // 3. Prominent Collect / Safe-Deposit Amount Row + Expandable "Chi tiết thêm"
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.paymentMethod == .bankTransferShipper ? "Tiền cần đưa két (VNĐ)" : "Tiền thu khách (VNĐ)")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.secondary)
                    TextField("0", value: $draft.collectAmount, format: .number)
                        .keyboardType(.numberPad)
                        .font(.title3.weight(.bold))
                        .foregroundColor(draft.status == .paidOnline ? .blue : (draft.paymentMethod == .bankTransferShipper ? .purple : .orange))
                        .onChange(of: draft.collectAmount) { newAmt in
                            draft.status = Order.defaultStatus(
                                orderType: draft.orderType,
                                paymentMethod: draft.paymentMethod,
                                collectAmount: newAmt
                            )
                        }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(8)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showExtraFields.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(showExtraFields ? "Thu gọn" : "Chi tiết thêm")
                            .font(.caption.weight(.semibold))
                        Image(systemName: showExtraFields ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 12)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .foregroundColor(.secondary)
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }

            // 4. Secondary Fields (Collapsed by default)
            if showExtraFields {
                Divider()
                VStack(spacing: 8) {
                    if draft.sourceType == .receiptPhoto && draft.croppedImage != nil {
                        Toggle("Dùng ảnh hóa đơn đã cắt tự động", isOn: $draft.useCroppedImage)
                            .font(.caption)
                    }
                    HStack(spacing: 8) {
                        miniField("Mã ĐGH", text: $draft.deliveryCode)
                        miniNumberField("Tổng đơn", value: $draft.totalAmount)
                    }
                    miniField("Nội dung chính", text: $draft.summary)
                    HStack(spacing: 8) {
                        miniField("Tên khách", text: $draft.customerNameHint)
                        miniField("SĐT khách", text: $draft.customerPhoneHint, keyboard: .phonePad)
                    }
                    if !draft.receiverName.isEmpty || !draft.receiverPhone.isEmpty {
                        HStack(spacing: 8) {
                            miniField("Người nhận", text: $draft.receiverName)
                            miniField("SĐT người nhận", text: $draft.receiverPhone, keyboard: .phonePad)
                        }
                    }
                    miniField("Địa chỉ giao", text: $draft.deliveryAddress)
                    miniField("Khung / Mốc giao", text: $draft.deliverySlot)
                    DatePicker("Thời gian", selection: $draft.deliveryTime)
                        .font(.caption)
                        .environment(\.locale, Locale(identifier: "vi_VN"))
                    miniField("Ghi chú", text: $draft.note)
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
        .opacity(draft.isSelected ? 1.0 : 0.52)
    }

    private func miniField(_ label: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundColor(.secondary)
            TextField(label, text: text)
                .keyboardType(keyboard)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(7)
        }
    }

    private func miniNumberField(_ label: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundColor(.secondary)
            TextField("0", value: value, format: .number)
                .keyboardType(.numberPad)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(7)
        }
    }
}
