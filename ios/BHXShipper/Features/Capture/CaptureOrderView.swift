import SwiftUI
import UIKit
import Photos

/// Màn hình Chụp / Nhập đơn siêu gọn:
/// - Chụp 1 ảnh nhiều hóa đơn (tự cắt & xoay thẳng) HOẶC chọn 1–10 ảnh từ Thư viện (tự ghép chéo bill + màn hình App BHX)
/// - Mỗi đơn chỉ hiện sẵn 5 thông tin cốt lõi để liếc kiểm tra 2 giây -> bấm Lưu ngay; trường phụ thu gọn trong "Chi tiết thêm"
struct CaptureOrderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showCamera = false
    @State private var showPhotoLibrary = false
    @State private var isLoadingRecentScreenshots = false

    @State private var capturedImage: UIImage? = nil
    @State private var pickedImages: [UIImage] = []
    @State private var pickedPayloads: [CameraCapturedPayload] = []
    @State private var batchTotalImages: Int = 1
    @State private var batchCurrentIndex: Int = 1
    @State private var analysisStatusText: String = "Apple Vision đang tách & xoay hóa đơn..."
    @State private var isAnalyzing = false
    @State private var showQuickRetryWhileAnalyzing = false
    @State private var analysisTask: Task<Void, Never>? = nil
    @State private var pendingBackupTask: Task<Void, Never>? = nil
    @State private var analysisError: String? = nil
    @State private var partialAIErrorMessage: String? = nil
    @State private var detectedSourceType: GeminiImageSourceType = .receiptPhoto
    @State private var drafts: [DraftScannedOrder] = []
    @State private var pendingSavedCount: Int = 0
    @State private var pendingSavedAt: Date? = nil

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
            .bhxAuroraScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
                if capturedImage != nil && !isAnalyzing {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { resetCapture() } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                let existingOVs = Set(
                    store.orders
                        .filter { $0.localImagePath != nil || !($0.cloudImageUrl ?? "").isEmpty }
                        .map { $0.invoiceCode.normalizedOVCode }
                        .filter { $0.isValidBHXInvoiceCode }
                )
                MultiCaptureCameraView(
                    maxPhotos: 10,
                    existingOVCodes: existingOVs,
                    enableReceiptPreScan: true
                ) { payloads in
                    handlePickedCameraPayloads(payloads)
                }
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
            .onAppear {
                refreshPendingCaptureSummary()
            }
            .onDisappear {
                analysisTask?.cancel()
                analysisTask = nil
            }
            .onReceive(NotificationCenter.default.publisher(for: BackgroundSyncManager.networkPathChangedNotification)) { _ in
                handleNetworkChangedForAutoRetry()
            }
        }
    }

    // MARK: - 1. Clean Landing

    private var emptyCaptureLanding: some View {
        VStack(spacing: 22) {
            Spacer()

            Image(systemName: "doc.viewfinder.fill")
                .font(.system(size: 54))
                .foregroundColor(.accentColor)

            Text("Chụp hóa đơn")
                .font(.title3.weight(.bold))

            if pendingSavedCount > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Còn \(pendingSavedCount) ảnh vừa chụp chưa quét xong")
                                .font(.caption.weight(.bold))
                                .foregroundColor(.orange)
                            if let dt = pendingSavedAt {
                                Text("Lưu tạm lúc \(dt.shortTimeVN) — không cần chụp lại")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                    }

                    HStack(spacing: 8) {
                        Button {
                            resumePendingCaptureBatch()
                        } label: {
                            Label("Quét AI ngay", systemImage: "sparkles")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.orange)
                                .foregroundColor(.white)
                                .cornerRadius(9)
                        }
                        .buttonStyle(.plain)

                        Button {
                            ImageStorageService.shared.clearPendingCaptureBatch()
                            refreshPendingCaptureSummary()
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.red.opacity(0.12))
                                .foregroundColor(.red)
                                .cornerRadius(9)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Xóa ảnh tạm")
                    }
                }
                .padding(12)
                .background(Color.orange.opacity(0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.orange.opacity(0.32), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            VStack(spacing: 12) {
                Button {
                    showCamera = true
                } label: {
                    Label("Chụp liên tiếp (1–10 ảnh)", systemImage: "camera.fill")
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
                    Label("Thư viện (1–10 ảnh)", systemImage: "photo.on.rectangle.angled")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Color(.secondarySystemBackground))
                        .foregroundColor(.primary)
                        .cornerRadius(14)
                }

                Button {
                    importRecentScreenshots()
                } label: {
                    HStack(spacing: 8) {
                        if isLoadingRecentScreenshots {
                            ProgressView()
                        } else {
                            Image(systemName: "iphone")
                        }
                        Text("Ảnh chụp màn hình gần nhất")
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.blue.opacity(0.12))
                    .foregroundColor(.blue)
                    .cornerRadius(14)
                }
                .disabled(isLoadingRecentScreenshots)
            }

            if !store.pendingAppInfos.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "tray.full.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.blue)
                        Text("Kho đệm App BHX: đang chờ ghép \(store.pendingAppInfos.count) đơn")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.blue)
                        Spacer()
                        Button {
                            store.clearAllPendingAppInfos()
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Xóa kho đệm App BHX")
                    }
                    let previewList = store.pendingAppInfos.prefix(3).map { info -> String in
                        let name = info.customerName.isEmpty ? "Khách" : info.customerName
                        let tail = info.customerPhoneLast4.isEmpty ? "" : " •••\(info.customerPhoneLast4)"
                        return "\(name)\(tail)"
                    }.joined(separator: ", ")
                    let moreSuffix = store.pendingAppInfos.count > 3 ? " +\(store.pendingAppInfos.count - 3)" : ""
                    Text(previewList + moreSuffix)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.blue.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if !store.settings.isGeminiConfigured {
                Label("Chưa có Gemini API Key — cần thêm trong Cài đặt để đọc bill giấy bằng AI", systemImage: "key.fill")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .multilineTextAlignment(.center)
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

            Text(analysisStatusText)
                .font(.headline)
                .multilineTextAlignment(.center)

            if store.settings.forceCellularOnly {
                Label("Đang kết nối 100% qua 4G/5G", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.green)
            }

            if batchTotalImages > 1 {
                ProgressView(value: Double(min(batchCurrentIndex, batchTotalImages)), total: Double(batchTotalImages))
                    .padding(.horizontal, 36)
            }

            HStack(spacing: 10) {
                if showQuickRetryWhileAnalyzing {
                    Button {
                        let targets = pickedImages.isEmpty ? [image] : pickedImages
                        runBatchGeminiAnalysis(on: targets)
                    } label: {
                        Label("Thử lại AI ngay", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }

                Button("Nhập tay ngay") {
                    analysisTask?.cancel()
                    analysisTask = nil
                    isAnalyzing = false
                    createManualFallbackDraft(image: image)
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
            }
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
                    Button {
                        let retryTargets = pickedImages.isEmpty ? [image] : pickedImages
                        runBatchGeminiAnalysis(on: retryTargets)
                    } label: {
                        Label("Quét AI lại", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.settings.isGeminiConfigured)

                    Button("Nhập tay") {
                        createManualFallbackDraft(image: image)
                    }
                    .buttonStyle(.bordered)
                }

                Button("Lưu nhanh ảnh (quét AI sau)") {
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
                                : "Thông tin giao hàng App BHX (\(drafts.count)) — Không tạo đơn",
                            systemImage: detectedSourceType == .receiptPhoto ? "doc.text.fill" : "info.circle.fill"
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

                    if let partialErr = partialAIErrorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                                .font(.caption)
                                .padding(.top, 2)
                            Text(partialErr)
                                .font(.caption)
                                .foregroundColor(.red)
                            Spacer(minLength: 4)
                            Button("Thử lại AI") {
                                let retryTargets = pickedImages.isEmpty ? [originalImage] : pickedImages
                                runBatchGeminiAnalysis(on: retryTargets)
                            }
                            .font(.caption2.weight(.bold))
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.mini)
                        }
                        .padding(10)
                        .background(Color.red.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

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
            .scrollContentBackground(.hidden)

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
                let mergeCount = validSelected.filter { $0.mergeWithExisting && $0.matchedExistingOrderId != nil }.count
                let receiptNewCount = validSelected.filter {
                    $0.sourceType == .receiptPhoto && !($0.mergeWithExisting && $0.matchedExistingOrderId != nil)
                }.count
                let infoOnlyCount = validSelected.filter {
                    $0.sourceType == .appScreenshot && !($0.mergeWithExisting && $0.matchedExistingOrderId != nil)
                }.count

                Button {
                    let result = store.commitReviewDrafts(drafts, originalImage: originalImage)
                    pendingBackupTask?.cancel()
                    pendingBackupTask = nil
                    ImageStorageService.shared.clearPendingCaptureBatch()
                    refreshPendingCaptureSummary()
                    var parts: [String] = []
                    if result.savedNew > 0 { parts.append("lưu \(result.savedNew) đơn mới") }
                    if result.merged > 0 { parts.append("cập nhật \(result.merged) đơn có sẵn") }
                    if result.savedCustomersOnly > 0 { parts.append("lưu thông tin \(result.savedCustomersOnly) khách (không tạo đơn)") }
                    if parts.isEmpty {
                        store.showToast("Chưa có đơn khớp hoặc SĐT để cập nhật (ảnh App BHX không tạo đơn mới)")
                    } else {
                        store.showToast("Đã " + parts.joined(separator: " & ") + "!")
                    }
                    dismiss()
                } label: {
                    let labelText: String = {
                        if receiptNewCount > 0 && mergeCount > 0 {
                            return "Lưu \(receiptNewCount) đơn & Cập nhật \(mergeCount) đơn"
                        } else if receiptNewCount > 0 {
                            return "Lưu tất cả (\(receiptNewCount) đơn)"
                        } else if mergeCount > 0 && infoOnlyCount > 0 {
                            return "Cập nhật \(mergeCount) đơn & Lưu \(infoOnlyCount) thông tin khách"
                        } else if mergeCount > 0 {
                            return "Cập nhật thông tin vào \(mergeCount) đơn"
                        } else if infoOnlyCount > 0 {
                            return "Chỉ lưu thông tin giao hàng (\(infoOnlyCount)) — Không tạo đơn"
                        } else {
                            return "Không có mục hợp lệ để lưu"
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
        analysisTask?.cancel()
        analysisTask = nil
        pendingBackupTask?.cancel()
        pendingBackupTask = nil
        capturedImage = nil
        pickedImages = []
        pickedPayloads = []
        drafts = []
        analysisError = nil
        partialAIErrorMessage = nil
        isAnalyzing = false
        showQuickRetryWhileAnalyzing = false
        batchTotalImages = 1
        batchCurrentIndex = 1
        refreshPendingCaptureSummary()
    }

    private func refreshPendingCaptureSummary() {
        let info = ImageStorageService.shared.pendingCaptureSummary()
        pendingSavedCount = info.count
        pendingSavedAt = info.savedAt
    }

    private func resumePendingCaptureBatch() {
        let saved = ImageStorageService.shared.loadPendingCaptureBatch()
        guard !saved.isEmpty else {
            ImageStorageService.shared.clearPendingCaptureBatch()
            refreshPendingCaptureSummary()
            return
        }
        let payloads = saved.map {
            CameraCapturedPayload(id: UUID(), image: $0, liveDetectedOV: nil, preSplitOutput: nil)
        }
        capturedImage = saved[0]
        pickedImages = saved
        pickedPayloads = payloads
        batchTotalImages = saved.count
        batchCurrentIndex = 1
        analysisError = nil
        partialAIErrorMessage = nil
        drafts = []
        runBatchGeminiAnalysis(payloads: payloads)
    }

    private func handleNetworkChangedForAutoRetry() {
        guard !pickedImages.isEmpty, store.settings.isGeminiConfigured else { return }
        let shouldAutoRetryError = (!isAnalyzing && drafts.isEmpty && analysisError != nil)
        // Chỉ tự chạy lại khi đang kẹt ở 0/N quá lâu (sau khi Stage 2 thực sự bắt đầu), tuyệt đối không hủy đợt đang chạy có tiến độ!
        let shouldAutoRetryHanging = (isAnalyzing && showQuickRetryWhileAnalyzing && batchCurrentIndex == 0)
        guard shouldAutoRetryError || shouldAutoRetryHanging else { return }

        let targets = pickedImages
        analysisTask?.cancel()
        analysisTask = nil
        store.showToast("Sóng mạng vừa đổi — đang tự quét AI lại...")
        Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !targets.isEmpty, self.capturedImage != nil, self.drafts.isEmpty else { return }
            self.runBatchGeminiAnalysis(on: targets)
        }
    }

    private func handlePickedMultipleImages(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        let payloads = images.map {
            CameraCapturedPayload(id: UUID(), image: $0, liveDetectedOV: nil, preSplitOutput: nil)
        }
        handlePickedCameraPayloads(payloads)
    }

    /// Nhận trọn gói ảnh từ Camera Zero-Wait (giữ nguyên mã OV Live từ Camera ISP + kết quả Vision Lượt 1 & JPEG đã nén sẵn!)
    private func handlePickedCameraPayloads(_ payloads: [CameraCapturedPayload]) {
        guard !payloads.isEmpty else { return }
        let images = payloads.map { $0.image }

        // Dời lưu đệm đĩa trễ 1.2s (sau khi loạt request Gemini đầu tiên đã bay ra mạng 4G) để 0% tranh giành Metal GPU ở giây đầu tiên!
        pendingBackupTask?.cancel()
        pendingBackupTask = Task.detached(priority: .background) {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            ImageStorageService.shared.savePendingCaptureBatch(images)
            await MainActor.run {
                self.refreshPendingCaptureSummary()
            }
        }

        capturedImage = images[0]
        pickedImages = images
        pickedPayloads = payloads
        batchTotalImages = images.count
        batchCurrentIndex = 0
        analysisError = nil
        partialAIErrorMessage = nil
        drafts = []

        // Bắt buộc dùng AI cho hóa đơn giấy in nhiệt (tuyệt đối không chạy Offline OCR cho bill giấy!)
        runBatchGeminiAnalysis(payloads: payloads)
    }

    private func runBatchGeminiAnalysis(on images: [UIImage]) {
        // Nếu bấm "Thử lại AI" trên cùng bộ ảnh hiện tại -> tái sử dụng luôn kết quả Vision Lượt 1 & mã OV Live đã lưu trong pickedPayloads!
        if !pickedPayloads.isEmpty && pickedPayloads.count == images.count {
            runBatchGeminiAnalysis(payloads: pickedPayloads)
            return
        }
        let payloads = images.map {
            CameraCapturedPayload(id: UUID(), image: $0, liveDetectedOV: nil, preSplitOutput: nil)
        }
        pickedPayloads = payloads
        runBatchGeminiAnalysis(payloads: payloads)
    }

    private func runBatchGeminiAnalysis(payloads: [CameraCapturedPayload]) {
        analysisTask?.cancel()
        isAnalyzing = true
        showQuickRetryWhileAnalyzing = false
        analysisError = nil
        batchTotalImages = payloads.count
        batchCurrentIndex = 0

        let preReadyCount = payloads.filter { $0.preSplitOutput != nil }.count
        if preReadyCount > 0 {
            analysisStatusText = "Zero-Wait: \(preReadyCount)/\(payloads.count) ảnh đã tách sẵn • Đang bắn Vision Lượt 2 + Gemini..."
        } else {
            analysisStatusText = payloads.count > 1
                ? "Đang tách & đọc song song 2 động cơ (0/\(payloads.count))..."
                : "Đang tách khung & đọc song song Vision + Gemini..."
        }

        let settings = store.settings

        analysisTask = Task {
            enum ParallelAIJob {
                case preCropped(PreSplitCandidate)
                case wholeImage(UIImage, liveHintOV: String?)
            }

            struct JobOutcome {
                let sortKey: Int
                let sourceType: GeminiImageSourceType
                let result: GeminiImageAnalysisResult?
                let originalImage: UIImage
                let preCroppedImage: UIImage?
                let visionRawText: String
                let qrVerifiedOV: Bool
                let dualEngineVerified: Bool
                let verificationAlert: String?
                let errorMessage: String?
            }

            enum PipelineEvent {
                case splitFinished(imageIdx: Int, output: VisionFastSplitOutput)
                case aiFinished(JobOutcome)
            }

            func shortAIReason(_ error: Error) -> String {
                let msg = error.localizedDescription
                if msg.contains("429") { return "AI hết lượt (429)" }
                if msg.contains("404") { return "Model 404 — đổi Model trong Cài đặt" }
                if msg.contains("403") || msg.contains("400") || msg.contains("API_KEY") { return "Lỗi API Key" }
                if msg.contains("503") || msg.contains("500") { return "Server AI bận" }
                return "Mạng yếu / AI timeout"
            }

            var outcomes: [JobOutcome] = []
            var appScreenshotDrafts: [DraftScannedOrder] = []
            var preBlockedDuplicateDrafts: [DraftScannedOrder] = []
            var missingKeyErrors: [String] = []
            var visionAppCount = 0
            var skippedDuplicateAPICount = 0

            let totalImages = payloads.count
            let maxVisionSplitConcurrency = min(3, max(1, totalImages))
            let keyCount = max(1, settings.activeGeminiKeyEntries.count)
            let maxAIConcurrency: Int = settings.forceCellularOnly
                ? min(3, max(2, keyCount))
                : min(totalImages > 4 ? 4 : 5, max(2, keyCount * 2))

            var stallWatchTask: Task<Void, Never>? = nil
            @MainActor
            func resetStallWatch() {
                stallWatchTask?.cancel()
                showQuickRetryWhileAnalyzing = false
                stallWatchTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 12_000_000_000)
                    if !Task.isCancelled && self.isAnalyzing {
                        self.showQuickRetryWhileAnalyzing = true
                    }
                }
            }
            defer { stallWatchTask?.cancel() }

            var remainingSplitIndices: [Int] = []
            var activeSplits = 0
            var completedSplits = 0

            var pendingAIJobs: [(sortKey: Int, displayIndex: Int, job: ParallelAIJob)] = []
            var activeAI = 0
            var totalAIEnqueued = 0
            var completedAI = 0
            var missingKeyReported = false

            await withTaskGroup(of: PipelineEvent.self) { group in
                @MainActor
                func updateProgressStatus() {
                    if totalAIEnqueued > 0 {
                        batchTotalImages = max(totalAIEnqueued, totalImages)
                        batchCurrentIndex = completedAI
                        if completedSplits < totalImages {
                            analysisStatusText = "Đang gối đầu: tách \(completedSplits)/\(totalImages) • AI+Vision \(completedAI)/\(totalAIEnqueued)..."
                        } else if totalAIEnqueued > 1 {
                            analysisStatusText = "Vision Lượt 2 + Gemini song song (\(completedAI)/\(totalAIEnqueued) hóa đơn)..."
                        } else {
                            analysisStatusText = "Vision Lượt 2 + Gemini đang đối soát..."
                        }
                    } else {
                        batchTotalImages = totalImages
                        batchCurrentIndex = completedSplits
                        analysisStatusText = totalImages > 1
                            ? "Apple Vision Lượt 1 đang tách khung (\(completedSplits)/\(totalImages))..."
                            : "Apple Vision Lượt 1 đang tách & xoay thẳng..."
                    }
                }

                @MainActor
                func consumeSplitOutput(imageIdx: Int, split: VisionFastSplitOutput, liveHintOV: String?) {
                    switch split {
                    case .croppedCandidates(let candidates):
                        for (subIdx, cand) in candidates.enumerated() {
                            // Chặn đơn trùng ngay từ Lượt 1 (ưu tiên mã QR 100% chuẩn hoặc mã Live Camera OV) -> 0 tốn API Gemini!
                            let preCheckOV = cand.pass1QROVCode ?? cand.pass1DraftItem.invoiceCode
                            if let ov = preCheckOV,
                               store.hasExistingOrderWithReceiptImage(invoiceCode: ov) {
                                let res = GeminiImageAnalysisResult(sourceType: .receiptPhoto, items: [cand.pass1DraftItem])
                                var blocked = store.buildReviewDrafts(
                                    from: res,
                                    originalImage: cand.originalImage,
                                    preCroppedImage: cand.croppedImage
                                )
                                for idx in blocked.indices {
                                    if blocked[idx].invoiceCode.isEmpty, let qrOV = cand.pass1QROVCode {
                                        blocked[idx].invoiceCode = qrOV
                                    }
                                    blocked[idx].qrVerifiedOV = (cand.pass1QROVCode != nil)
                                }
                                preBlockedDuplicateDrafts.append(contentsOf: blocked)
                                skippedDuplicateAPICount += 1
                            } else if settings.isGeminiConfigured {
                                pendingAIJobs.append((
                                    sortKey: imageIdx * 100 + subIdx,
                                    displayIndex: totalAIEnqueued,
                                    job: .preCropped(cand)
                                ))
                                totalAIEnqueued += 1
                            } else if !missingKeyReported {
                                missingKeyReported = true
                                missingKeyErrors.append("Chưa có Gemini API Key. Hóa đơn giấy in nhiệt bắt buộc đọc bằng AI — hãy thêm Key trong Cài đặt.")
                            }
                        }

                    case .parsedAppScreenshot(let appResult, let origImg):
                        // Ảnh App BHX đọc 100% bằng Apple Vision (.accurate) trên iPhone (0 token Gemini!)
                        let generated = store.buildReviewDrafts(from: appResult, originalImage: origImg)
                        appScreenshotDrafts.append(contentsOf: generated)
                        visionAppCount += generated.count

                    case .passOriginalReceiptToAI(let img):
                        if settings.isGeminiConfigured {
                            pendingAIJobs.append((
                                sortKey: imageIdx * 100,
                                displayIndex: totalAIEnqueued,
                                job: .wholeImage(img, liveHintOV: liveHintOV)
                            ))
                            totalAIEnqueued += 1
                        } else if !missingKeyReported {
                            missingKeyReported = true
                            missingKeyErrors.append("Chưa có Gemini API Key. Hóa đơn giấy in nhiệt bắt buộc đọc bằng AI — hãy thêm Key trong Cài đặt.")
                        }
                    }
                }

                @MainActor
                func fillVisionSplits() {
                    while !Task.isCancelled && activeSplits < maxVisionSplitConcurrency && !remainingSplitIndices.isEmpty {
                        let idx = remainingSplitIndices.removeFirst()
                        let payload = payloads[idx]
                        activeSplits += 1
                        group.addTask(priority: .userInitiated) {
                            let out = await LocalBHXOCRService.shared.preSplitStage1Fast(
                                payload.image,
                                liveHintOV: payload.liveDetectedOV
                            )
                            return .splitFinished(imageIdx: idx, output: out)
                        }
                    }
                }

                @MainActor
                func fillAIWorkers() {
                    var burstOffset = 0
                    while !Task.isCancelled && activeAI < maxAIConcurrency && !pendingAIJobs.isEmpty {
                        let nextItem = pendingAIJobs.removeFirst()
                        activeAI += 1
                        let staggerNs = UInt64(burstOffset) * 180_000_000
                        burstOffset += 1
                        if activeAI == 1 && completedAI == 0 {
                            resetStallWatch()
                        }

                        group.addTask(priority: .userInitiated) {
                            if staggerNs > 0 {
                                try? await Task.sleep(nanoseconds: staggerNs)
                                if Task.isCancelled {
                                    return .aiFinished(JobOutcome(
                                        sortKey: nextItem.sortKey,
                                        sourceType: .receiptPhoto,
                                        result: nil,
                                        originalImage: payloads[min(nextItem.sortKey / 100, max(0, payloads.count - 1))].image,
                                        preCroppedImage: nil,
                                        visionRawText: "",
                                        qrVerifiedOV: false,
                                        dualEngineVerified: false,
                                        verificationAlert: nil,
                                        errorMessage: nil
                                    ))
                                }
                            }

                            switch nextItem.job {
                            case .preCropped(let candidate):
                                var reason = "AI không trả về dữ liệu"
                                do {
                                    // SONG SONG 2 ĐỘNG CƠ trên đúng 1 tờ bill đã cắt (giữ 100% đủ 2 lượt Vision cho MỌI đơn!):
                                    // - Luồng A (Neural Engine): Apple Vision Lượt 2 (.accurate + CoreImage khử bóng + QR 3 tầng nếu Lượt 1 chưa khóa QR)
                                    // - Luồng B (Mạng 4G/Wi-Fi): Gemini AI đọc độc lập từ ảnh thật sắc nét + mã QR 100% chuẩn từ Lượt 1 / Live Camera
                                    async let visionPass2Task = LocalBHXOCRService.shared.parseSingleUprightReceiptWithText(
                                        candidate.croppedImage,
                                        knownQROVCode: candidate.pass1QROVCode
                                    )
                                    async let geminiTask = GeminiService.shared.analyzePreCroppedReceipt(
                                        candidate.croppedImage,
                                        visionHintText: nil,
                                        qrVerifiedOVCode: candidate.pass1QROVCode,
                                        preEncodedJPEG: candidate.preEncodedGeminiJPEG,
                                        settings: settings
                                    )

                                    let (v2Item, v2RawText, v2QROV) = await visionPass2Task
                                    let aiItemOpt = try await geminiTask
                                    let effectiveQROV = v2QROV ?? candidate.pass1QROVCode
                                    let vItem = v2Item ?? candidate.pass1DraftItem

                                    if let aiItem = aiItemOpt {
                                        // Cấp độ 3: Đối soát độc lập Apple Vision Lượt 2 (.accurate) <-> Gemini AI -> phóng đại ROI nếu lệch tiền / 4 số cuối SĐT!
                                        let vCollect = vItem.collectAmount ?? 0
                                        let aCollect = aiItem.collectAmount ?? 0
                                        let moneyConflict = vCollect > 0 && abs(vCollect - aCollect) > 1000
                                        let vLast4 = (vItem.customerPhoneLast4 ?? "").filter { $0.isNumber }
                                        let aLast4 = (aiItem.customerPhoneLast4 ?? "").filter { $0.isNumber }
                                        let last4Conflict = vLast4.count == 4 && aLast4.count == 4 && vLast4 != aLast4

                                        var roiCheck: GeminiService.ROIVerificationResult? = nil
                                        if (moneyConflict || last4Conflict) && !Task.isCancelled {
                                            roiCheck = await GeminiService.shared.verifyReceiptMoneyAndFooterROI(
                                                candidate.croppedImage,
                                                visionItem: vItem,
                                                aiItem: aiItem,
                                                settings: settings
                                            )
                                        }

                                        // Cấp độ 3 & 4: Khóa mã OV từ QR (100% chuẩn) + Kiểm toán tổng dọc / làm tròn 500đ / đồng thuận 2 lớp
                                        let reconciled = GeminiService.shared.reconcileReceiptWithMathGuard(
                                            aiItem: aiItem,
                                            visionItem: vItem,
                                            qrVerifiedOV: effectiveQROV,
                                            roiCheck: roiCheck
                                        )

                                        if reconciled.item.invoiceCode?.isValidBHXInvoiceCode == true {
                                            return .aiFinished(JobOutcome(
                                                sortKey: nextItem.sortKey,
                                                sourceType: .receiptPhoto,
                                                result: GeminiImageAnalysisResult(sourceType: .receiptPhoto, items: [reconciled.item]),
                                                originalImage: candidate.originalImage,
                                                preCroppedImage: candidate.croppedImage,
                                                visionRawText: v2RawText,
                                                qrVerifiedOV: reconciled.qrLocked,
                                                dualEngineVerified: reconciled.dualEngineConsensus,
                                                verificationAlert: reconciled.verificationAlert,
                                                errorMessage: nil
                                            ))
                                        }
                                        reason = "AI không đọc được mã OV hợp lệ"
                                    }
                                } catch is CancellationError {
                                    return .aiFinished(JobOutcome(
                                        sortKey: nextItem.sortKey,
                                        sourceType: .receiptPhoto,
                                        result: nil,
                                        originalImage: candidate.originalImage,
                                        preCroppedImage: candidate.croppedImage,
                                        visionRawText: "",
                                        qrVerifiedOV: false,
                                        dualEngineVerified: false,
                                        verificationAlert: nil,
                                        errorMessage: nil
                                    ))
                                } catch {
                                    reason = shortAIReason(error)
                                }
                                // Tuyệt đối KHÔNG fallback sang Offline OCR cho hóa đơn giấy!
                                return .aiFinished(JobOutcome(
                                    sortKey: nextItem.sortKey,
                                    sourceType: .receiptPhoto,
                                    result: nil,
                                    originalImage: candidate.originalImage,
                                    preCroppedImage: candidate.croppedImage,
                                    visionRawText: "",
                                    qrVerifiedOV: false,
                                    dualEngineVerified: false,
                                    verificationAlert: nil,
                                    errorMessage: "Hóa đơn \(nextItem.displayIndex + 1): \(reason) — Không dùng Offline cho hóa đơn giấy."
                                ))

                            case .wholeImage(let img, let liveHintOV):
                                do {
                                    // Chạy song song Gemini AI + quét QR 3 tầng cục bộ cùng lúc (kế thừa thêm mã Live Camera OV nếu ảnh tĩnh chói)!
                                    async let aiResTask = GeminiService.shared.analyzeImage(img, settings: settings)
                                    async let qrOVTask = LocalBHXOCRService.shared.detectOVCodeFromBarcodesMultiPass(image: img)
                                    let res = try await aiResTask
                                    let qrOV = await qrOVTask
                                    let effectiveQR = qrOV ?? (liveHintOV?.isValidBHXInvoiceCode == true ? liveHintOV : nil)
                                    var finalItems = res.items
                                    var qrLocked = false
                                    if res.sourceType == .receiptPhoto && finalItems.count == 1 {
                                        let rec = GeminiService.shared.reconcileReceiptWithMathGuard(
                                            aiItem: finalItems[0],
                                            visionItem: nil,
                                            qrVerifiedOV: effectiveQR
                                        )
                                        finalItems = [rec.item]
                                        qrLocked = rec.qrLocked
                                    }
                                    return .aiFinished(JobOutcome(
                                        sortKey: nextItem.sortKey,
                                        sourceType: res.sourceType,
                                        result: GeminiImageAnalysisResult(sourceType: res.sourceType, items: finalItems),
                                        originalImage: img,
                                        preCroppedImage: nil,
                                        visionRawText: "",
                                        qrVerifiedOV: qrLocked,
                                        dualEngineVerified: false,
                                        verificationAlert: nil,
                                        errorMessage: nil
                                    ))
                                } catch is CancellationError {
                                    return .aiFinished(JobOutcome(
                                        sortKey: nextItem.sortKey,
                                        sourceType: .receiptPhoto,
                                        result: nil,
                                        originalImage: img,
                                        preCroppedImage: nil,
                                        visionRawText: "",
                                        qrVerifiedOV: false,
                                        dualEngineVerified: false,
                                        verificationAlert: nil,
                                        errorMessage: nil
                                    ))
                                } catch {
                                    let reason = shortAIReason(error)
                                    return .aiFinished(JobOutcome(
                                        sortKey: nextItem.sortKey,
                                        sourceType: .receiptPhoto,
                                        result: nil,
                                        originalImage: img,
                                        preCroppedImage: nil,
                                        visionRawText: "",
                                        qrVerifiedOV: false,
                                        dualEngineVerified: false,
                                        verificationAlert: nil,
                                        errorMessage: "Hóa đơn \(nextItem.displayIndex + 1): \(reason) — Không dùng Offline cho hóa đơn giấy."
                                    ))
                                }
                            }
                        }
                    }
                }

                // ZERO-WAIT: Ảnh nào đã quét ngầm xong Lượt 1 ngay lúc đang chụp trong Camera -> đẩy THẲNG vào hàng đợi (Vision Lượt 2 || Gemini) ở mili-giây 0!
                for (idx, payload) in payloads.enumerated() {
                    if let preSplit = payload.preSplitOutput {
                        completedSplits += 1
                        consumeSplitOutput(imageIdx: idx, split: preSplit, liveHintOV: payload.liveDetectedOV)
                    } else {
                        remainingSplitIndices.append(idx)
                    }
                }

                // Khởi chạy ngay lập tức cả 2 đường: ảnh còn lại chạy Lượt 1, ảnh đã tách sẵn lập tức bắn song song (Vision Lượt 2 || Gemini)!
                fillVisionSplits()
                fillAIWorkers()
                updateProgressStatus()

                for await event in group {
                    if Task.isCancelled { break }
                    switch event {
                    case .splitFinished(let imageIdx, let split):
                        activeSplits -= 1
                        completedSplits += 1
                        // Lưu cache lại kết quả Lượt 1 vào pickedPayloads để nếu bấm "Thử lại AI" khi mạng yếu sẽ bỏ qua hoàn toàn Lượt 1!
                        if pickedPayloads.indices.contains(imageIdx) && pickedPayloads[imageIdx].id == payloads[imageIdx].id {
                            let existing = pickedPayloads[imageIdx]
                            pickedPayloads[imageIdx] = CameraCapturedPayload(
                                id: existing.id,
                                image: existing.image,
                                liveDetectedOV: existing.liveDetectedOV,
                                preSplitOutput: split
                            )
                        }
                        consumeSplitOutput(imageIdx: imageIdx, split: split, liveHintOV: payloads[imageIdx].liveDetectedOV)
                        fillVisionSplits()
                        fillAIWorkers()
                        updateProgressStatus()

                    case .aiFinished(let outcome):
                        activeAI -= 1
                        completedAI += 1
                        outcomes.append(outcome)
                        resetStallWatch()
                        fillAIWorkers()
                        updateProgressStatus()
                    }
                }
            }

            if Task.isCancelled { return }

            let ordered = outcomes.sorted { $0.sortKey < $1.sortKey }
            var collectedDrafts: [DraftScannedOrder] = []
            var errors: [String] = missingKeyErrors
            var lastSource: GeminiImageSourceType = appScreenshotDrafts.isEmpty ? .receiptPhoto : .appScreenshot

            for out in ordered {
                if let res = out.result {
                    lastSource = out.sourceType
                    var generated = store.buildReviewDrafts(
                        from: res,
                        originalImage: out.originalImage,
                        preCroppedImage: out.preCroppedImage
                    )
                    for idx in generated.indices where generated[idx].sourceType == .receiptPhoto {
                        generated[idx].ocrEngineLabel = "AI"
                        generated[idx].aiFallbackReason = nil
                        generated[idx].visionRawText = out.visionRawText
                        generated[idx].qrVerifiedOV = out.qrVerifiedOV
                        generated[idx].dualEngineVerified = out.dualEngineVerified
                        generated[idx].verificationAlert = out.verificationAlert
                    }
                    collectedDrafts.append(contentsOf: generated)
                } else if let err = out.errorMessage {
                    errors.append(err)
                }
            }
            // Ghép thêm thông tin giao hàng từ ảnh App BHX & các đơn trùng đã chặn trước khi gọi Gemini!
            collectedDrafts.append(contentsOf: preBlockedDuplicateDrafts)
            collectedDrafts.append(contentsOf: appScreenshotDrafts)

            if Task.isCancelled { return }
            isAnalyzing = false
            showQuickRetryWhileAnalyzing = false
            let merged = store.mergeDraftsWithinBatch(collectedDrafts)
            detectedSourceType = merged.contains(where: { $0.sourceType == .receiptPhoto }) ? .receiptPhoto : lastSource

            if merged.isEmpty {
                partialAIErrorMessage = nil
                analysisError = errors.isEmpty
                    ? "AI không phát hiện hóa đơn hợp lệ (OV đủ 17 ký tự) hoặc ảnh App BHX."
                    : errors.joined(separator: "\n")
            } else {
                drafts = merged
                partialAIErrorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
                if skippedDuplicateAPICount > 0 && totalAIEnqueued == 0 {
                    store.showToast("Bỏ qua \(skippedDuplicateAPICount) hóa đơn trùng (0 tốn API)!")
                } else if skippedDuplicateAPICount > 0 {
                    store.showToast("Đã bỏ qua \(skippedDuplicateAPICount) đơn trùng không gọi AI!")
                } else if visionAppCount > 0 && totalAIEnqueued == 0 {
                    store.showToast("Đã đọc thông tin App BHX (0 token AI)!")
                } else if !errors.isEmpty {
                    store.showToast("AI đọc xong \(merged.count) mục (\(errors.count) hóa đơn lỗi AI)")
                }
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

    private func importRecentScreenshots() {
        isLoadingRecentScreenshots = true
        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            guard status == .authorized || status == .limited else {
                isLoadingRecentScreenshots = false
                store.showToast("Hãy cấp quyền Thư viện ảnh trong Cài đặt")
                return
            }

            let loadedImages: [UIImage] = await Task.detached(priority: .userInitiated) { () -> [UIImage] in
                let opts = PHFetchOptions()
                opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                opts.predicate = NSPredicate(format: "(mediaSubtype & %lu) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
                opts.fetchLimit = 10

                let fetched = PHAsset.fetchAssets(with: .image, options: opts)
                guard fetched.count > 0 else { return [] }

                // Lấy tất cả ảnh chụp màn hình trong 10 phút gần nhất (tối đa 5 ảnh); nếu không có thì lấy 1 ảnh chụp màn hình mới nhất!
                let cutoff = Date().addingTimeInterval(-10 * 60)
                var chosenAssets: [PHAsset] = []
                fetched.enumerateObjects { asset, _, stop in
                    if let created = asset.creationDate, created >= cutoff {
                        chosenAssets.append(asset)
                        if chosenAssets.count >= 5 { stop.pointee = true }
                    } else if chosenAssets.isEmpty {
                        chosenAssets.append(asset)
                        stop.pointee = true
                    } else {
                        stop.pointee = true
                    }
                }

                let manager = PHImageManager.default()
                let reqOpts = PHImageRequestOptions()
                reqOpts.isSynchronous = true
                reqOpts.deliveryMode = .highQualityFormat
                reqOpts.isNetworkAccessAllowed = true

                var out: [UIImage] = []
                for asset in chosenAssets.reversed() {
                    manager.requestImageDataAndOrientation(for: asset, options: reqOpts) { data, _, _, _ in
                        guard let data = data else { return }
                        if let hwReady = ImageStorageService.shared.prepareForOCR(fromImageData: data, maxDimension: 3072) {
                            out.append(hwReady)
                        } else if let img = UIImage(data: data) {
                            out.append(ImageStorageService.shared.prepareForOCR(img, maxDimension: 3072))
                        }
                    }
                }
                return out
            }.value

            isLoadingRecentScreenshots = false
            if loadedImages.isEmpty {
                store.showToast("Không tìm thấy ảnh chụp màn hình")
            } else {
                store.showToast("Đã lấy \(loadedImages.count) ảnh chụp màn hình mới nhất")
                handlePickedMultipleImages(loadedImages)
            }
        }
    }

    private func savePendingOfflineOrder(image: UIImage) {
        let targets = pickedImages.isEmpty ? [image] : pickedImages
        for img in targets {
            let trimmed = ImageStorageService.shared.trimBackgroundAroundReceipt(img)
            let savedPath = ImageStorageService.shared.saveImage(trimmed, folder: .receipts)
            let order = Order(
                orderType: .delivery,
                paymentMethod: .cash,
                status: .pendingHandover,
                summary: "Ảnh lưu chờ quét AI",
                deliveryTime: Date(),
                localImagePath: savedPath,
                ocrStatus: .pending,
                syncStatus: .pending
            )
            store.saveOrder(order)
        }
        pendingBackupTask?.cancel()
        pendingBackupTask = nil
        ImageStorageService.shared.clearPendingCaptureBatch()
        refreshPendingCaptureSummary()
        store.showToast(targets.count > 1 ? "Đã lưu \(targets.count) ảnh (chờ quét AI sau)" : "Đã lưu ảnh hóa đơn (chờ quét AI sau)")
        dismiss()
    }
}

// MARK: - Compact Draft Card (5 core items visible, secondary fields collapsed cleanly)

private struct CompactDraftOrderCard: View {
    @EnvironmentObject private var store: AppStore

    @Binding var draft: DraftScannedOrder
    let originalImage: UIImage
    let linkedCustomer: Customer?
    let onPreviewImage: (UIImage, String) -> Void

    @State private var showExtraFields: Bool = false
    @State private var isRescanningAI: Bool = false
    @State private var showCustomerPicker: Bool = false

    /// Tính số tiền thu khách lý thuyết từ hóa đơn giấy để kiểm tra chéo toán học:
    /// Hỗ trợ cả 2 cách in của bill BHX (Tổng tiền CHƯA trừ điểm vs Tổng tiền ĐÃ trừ điểm/Quà Tặng VIP sẵn)
    private var expectedCollectAmount: Int {
        let netWithPoints = max(0, draft.totalAmount - draft.pointsUsed - draft.transferAmount)
        if draft.pointsUsed > 0 {
            let netAlreadyDeducted = max(0, draft.totalAmount - draft.transferAmount)
            if abs(netAlreadyDeducted - draft.collectAmount) <= 1000 {
                return netAlreadyDeducted
            }
            // Trường hợp AI trả số điểm thô (<1000) quy đổi 1 điểm = 1.000đ
            if draft.pointsUsed < 1000 {
                let netScaledPoints = max(0, draft.totalAmount - (draft.pointsUsed * 1000) - draft.transferAmount)
                if abs(netScaledPoints - draft.collectAmount) <= 1000 {
                    return netScaledPoints
                }
            }
        }
        return netWithPoints
    }

    private var hasMoneyMismatch: Bool {
        guard draft.sourceType == .receiptPhoto, draft.totalAmount > 0 else { return false }
        // Nếu chênh lệch <= 1.000đ (làm tròn tiền mặt) -> hợp lệ
        if abs(expectedCollectAmount - draft.collectAmount) <= 1000 {
            return false
        }
        // Trường hợp bill có trừ điểm / Quà Tặng VIP (collectAmount > 0 và nhỏ hơn totalAmount một khoản chẵn 1.000đ hợp lý)
        // nhưng AI chưa tách hết vào `pointsUsed` — tránh báo đỏ nhầm nếu có dấu hiệu trừ điểm trong text Vision!
        let diff = (draft.totalAmount - draft.transferAmount) - draft.collectAmount
        if draft.pointsUsed == 0 && diff > 0 && diff < draft.totalAmount && (diff % 500 == 0) {
            let normVision = draft.visionRawText.vietnameseNormalized
            let hasPointDeductionKeyword = normVision.contains("diem su dung") ||
                normVision.contains("su dung diem") ||
                normVision.contains("tru diem") ||
                normVision.contains("tieu diem") ||
                normVision.contains("doi diem") ||
                normVision.contains("quet diem") ||
                normVision.contains("qua tang vip") ||
                normVision.contains("phieu mua") ||
                normVision.contains("voucher") ||
                normVision.contains("giam gia") ||
                normVision.contains("chiet khau")
            if hasPointDeductionKeyword {
                return false
            }
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. Header: Checkbox + Thumbnail riêng biệt + Thông tin khách / Mã OV + Badge gọn thoáng
            HStack(alignment: .top, spacing: 10) {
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
                .padding(.top, 2)

                if draft.sourceType == .receiptPhoto, let cropped = draft.croppedImage {
                    let shown = draft.useCroppedImage ? cropped : originalImage
                    VStack(spacing: 5) {
                        Button {
                            onPreviewImage(shown, draft.invoiceCode.isEmpty ? "Hóa đơn" : draft.invoiceCode)
                        } label: {
                            Image(uiImage: shown)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 52, height: 68)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        // Nút 1 chạm xoay 90° nằm gọn bên dưới ảnh, không chạm sang cụm badge
                        Button {
                            draft.croppedImage = ImageStorageService.shared.rotateImage(cropped, clockwiseDegrees: 90)
                            draft.useCroppedImage = true
                        } label: {
                            Label("Xoay", systemImage: "rotate.right")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.12))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(width: 56)
                }

                VStack(alignment: .leading, spacing: 5) {
                    // Dòng 1: Tên khách nổi bật + nút 1 chạm Gán/Đổi khách ngay trước khi Lưu
                    HStack(spacing: 6) {
                        let custName = linkedCustomer?.name.isEmpty == false ? linkedCustomer!.name : draft.customerNameHint
                        let phoneText = !draft.customerPhoneHint.isEmpty
                            ? draft.customerPhoneHint
                            : (draft.customerPhoneLast4.isEmpty ? "" : "•••\(draft.customerPhoneLast4)")
                        let custHeader = [custName, phoneText].filter { !$0.isEmpty }.joined(separator: " • ")

                        if !custHeader.isEmpty {
                            Text(custHeader)
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .lineLimit(1)
                        } else {
                            Text("Chưa gắn khách")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.secondary)
                        }

                        Spacer(minLength: 4)

                        Button {
                            showCustomerPicker = true
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: linkedCustomer == nil ? "person.badge.plus" : "person.crop.circle.badge.checkmark")
                                Text(linkedCustomer == nil ? "Gán khách" : "Đổi")
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(linkedCustomer == nil ? Color.blue.opacity(0.12) : Color.accentColor.opacity(0.12))
                            .foregroundColor(linkedCustomer == nil ? .blue : .accentColor)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    // Dòng 2: Mã OV chuẩn monospaced
                    TextField("Mã OV", text: $draft.invoiceCode)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundColor(.secondary)
                        .textInputAutocapitalization(.characters)

                    // Dòng 3: Trạng thái + Nguồn OCR + QR✓ + 2 lớp ✓ + Trả tiền gọn gàng
                    HStack(spacing: 5) {
                        OrderStatusBadge(status: draft.status)
                        if draft.sourceType == .receiptPhoto && !draft.ocrEngineLabel.isEmpty {
                            let isAI = draft.ocrEngineLabel == "AI"
                            HStack(spacing: 2.5) {
                                Image(systemName: isAI ? "sparkles" : "iphone")
                                Text(draft.ocrEngineLabel)
                            }
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(isAI ? Color.accentColor.opacity(0.14) : Color.orange.opacity(0.16))
                            .foregroundColor(isAI ? .accentColor : .orange)
                            .clipShape(Capsule())
                        }
                        if draft.qrVerifiedOV {
                            HStack(spacing: 2) {
                                Image(systemName: "qrcode")
                                Text("QR✓")
                            }
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.green.opacity(0.16))
                            .foregroundColor(.green)
                            .clipShape(Capsule())
                        }
                        if draft.dualEngineVerified {
                            HStack(spacing: 2) {
                                Image(systemName: "checkmark.shield.fill")
                                Text("2 lớp")
                            }
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.teal.opacity(0.16))
                            .foregroundColor(.teal)
                            .clipShape(Capsule())
                        }
                        if draft.sourceType == .receiptPhoto {
                            Button {
                                draft.customerPaid.toggle()
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: draft.customerPaid ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                    Text(draft.customerPaid ? "Đã trả" : "Khách nợ")
                                }
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(draft.customerPaid ? Color.green.opacity(0.14) : Color.red.opacity(0.16))
                                .foregroundColor(draft.customerPaid ? .green : .red)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if draft.totalAmount > 0 && draft.totalAmount != draft.collectAmount {
                        Text("Tổng bill \(draft.totalAmount.vndFormatted)\(draft.pointsUsed > 0 ? " • Điểm -\(draft.pointsUsed.vndFormatted)" : "")\(draft.transferAmount > 0 ? " • CK -\(draft.transferAmount.vndFormatted)" : "")")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            // Cấp độ 3 & 4: Cảnh báo đối chiếu chéo (sọc đầu in nhiệt / lệch tổng dọc từng món)
            if let alertText = draft.verificationAlert, !alertText.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "eye.trianglebadge.exclamationmark")
                        .font(.caption)
                        .foregroundColor(.orange)
                    Text(alertText)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Kiểm tra chéo toán học: Tổng - Điểm - CK != Tiền thu khách (> 1.000đ) -> báo đỏ + nút 1 chạm Khớp lại!
            if hasMoneyMismatch {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundColor(.red)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Lệch phép tính hóa đơn")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.red)
                        Text("Dự kiến thu \(expectedCollectAmount.vndFormatted) ≠ đang ghi \(draft.collectAmount.vndFormatted)")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundColor(.red.opacity(0.9))
                    }
                    Spacer()
                    Button("Khớp lại") {
                        draft.collectAmount = expectedCollectAmount
                        draft.status = Order.defaultStatus(
                            orderType: draft.orderType,
                            paymentMethod: draft.paymentMethod,
                            collectAmount: expectedCollectAmount
                        )
                    }
                    .font(.caption2.weight(.bold))
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.mini)
                }
                .padding(8)
                .background(Color.red.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Gợi ý nhanh khi đơn Tại ST nhưng có thu tiền (phân biệt Lưu vết vs Giao hàng)
            if draft.sourceType == .receiptPhoto && draft.orderType == .storePickup && draft.collectAmount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "storefront")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Đơn Tại ST có thu tiền (Lưu vết)")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Chuyển Giao hàng") {
                        draft.orderType = .delivery
                        draft.status = Order.defaultStatus(
                            orderType: .delivery,
                            paymentMethod: draft.paymentMethod,
                            collectAmount: draft.collectAmount
                        )
                    }
                    .font(.caption2.weight(.bold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Cảnh báo lệch ngày: ngày đọc trên hóa đơn khác hôm nay -> dễ khiến đơn không hiện ở Tổng quan hôm nay!
            if draft.sourceType == .receiptPhoto && !Calendar.current.isDateInToday(draft.deliveryTime) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.caption)
                        .foregroundColor(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Ngày bill khác hôm nay")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.orange)
                        Text("\(draft.deliveryTime.shortDateTimeVN) — sẽ không hiện ở Tổng quan hôm nay")
                            .font(.caption2)
                            .foregroundColor(.orange.opacity(0.9))
                    }
                    Spacer()
                    Button("Đặt hôm nay") {
                        draft.deliveryTime = setDateToTodayPreservingTime(draft.deliveryTime)
                    }
                    .font(.caption2.weight(.bold))
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.mini)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Alerts ngắn gọn
            if draft.sourceType == .receiptPhoto && !draft.invoiceCode.isValidBHXInvoiceCode {
                Label("Mã OV cần đủ 17 ký tự", systemImage: "exclamationmark.octagon.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.red)
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(8)
            }

            if let dup = draft.duplicateWarning {
                Label(dup, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.red)
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(8)
            }

            if let exc = draft.exceptionWarning {
                Label(exc, systemImage: "exclamationmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.orange)
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12))
                    .cornerRadius(8)
            }

            if let reason = draft.matchReason {
                let isMergingExistingOrder = draft.matchedExistingOrderId != nil
                HStack(spacing: 8) {
                    Image(systemName: isMergingExistingOrder ? "link.circle.fill" : "checkmark.seal.fill")
                        .foregroundColor(isMergingExistingOrder ? .blue : .accentColor)
                    Text(reason)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(isMergingExistingOrder ? .blue : .accentColor)
                        .lineLimit(1)
                    Spacer()
                    // CHỈ hiển thị công tắc gộp khi thực sự khớp với 1 đơn đã tồn tại trong DB (tránh công tắc OFF gây hiểu nhầm khi chỉ khớp danh bạ!)
                    if isMergingExistingOrder {
                        Toggle("", isOn: $draft.mergeWithExisting)
                            .labelsHidden()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background((isMergingExistingOrder ? Color.blue : Color.accentColor).opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Banner gọn cho Ảnh App BHX (chỉ lấy thông tin, không tạo đơn)
            if draft.sourceType == .appScreenshot {
                Label(
                    draft.matchedExistingOrderId != nil
                        ? "App BHX → Cập nhật đơn có sẵn"
                        : "App BHX → Chỉ lưu thông tin khách",
                    systemImage: "info.circle.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundColor(.blue)
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.blue.opacity(0.1))
                .cornerRadius(8)

                // Hiển thị ngay thông tin giao hàng tách được từ App BHX
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        miniField("Mã ĐGH", text: $draft.deliveryCode)
                        miniField("Mốc giao", text: $draft.deliverySlot)
                    }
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
                    miniField("Địa chỉ giao", text: $draft.deliveryAddress, multiline: true)
                    miniField("Ghi chú", text: $draft.note, multiline: true)
                }
            }

            if let cust = linkedCustomer {
                if cust.hasWarning {
                    CustomerWarningBanner(customer: cust)
                }

                // Cảnh báo tức thì nếu khách đang nợ tiền đơn cũ (nhớ thu kèm khi giao đơn này!)
                let oldDebts = store.unpaidOrders(for: cust)
                if !oldDebts.isEmpty {
                    let owedTotal = oldDebts.reduce(0) { $0 + $1.customerOwedAmount }
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.red)
                        Text("Khách đang nợ cũ \(owedTotal.vndFormatted) (\(oldDebts.count) đơn) — nhớ thu kèm!")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundColor(.red)
                        Spacer()
                    }
                    .padding(8)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                // Cảnh báo tức thì nếu đang nợ hàng / khách hẹn có hàng (nhớ mang kèm đơn này!)
                let openCustPromises = store.openPromises(for: cust)
                if !openCustPromises.isEmpty {
                    let itemsText = openCustPromises.prefix(2).map { p in
                        let tag = p.kind == .owedItem ? "Nợ" : "Hẹn"
                        return "\(tag): \(p.itemName)"
                    }.joined(separator: " • ")
                    HStack(spacing: 8) {
                        Image(systemName: "shippingbox.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.purple)
                        Text(itemsText + (openCustPromises.count > 2 ? " (+\(openCustPromises.count - 2))" : ""))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.purple)
                            .lineLimit(2)
                        Spacer()
                    }
                    .padding(8)
                    .background(Color.purple.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            // 2. Quick 2-Row Controls: CHỈ hiện cho Hóa đơn giấy (vì ảnh App BHX không tạo đơn mới)
            if draft.sourceType == .receiptPhoto {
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
                            draft.collectAmount = max(0, draft.totalAmount - draft.pointsUsed - draft.transferAmount)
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
                            .monospacedDigit()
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
                        if draft.croppedImage != nil {
                            Toggle("Dùng ảnh hóa đơn đã cắt tự động", isOn: $draft.useCroppedImage)
                                .font(.caption)
                        }
                        HStack(spacing: 8) {
                            miniField("Mã ĐGH", text: $draft.deliveryCode)
                            miniNumberField("Tổng đơn", value: $draft.totalAmount)
                        }
                        HStack(spacing: 8) {
                            miniNumberField("Điểm sử dụng", value: $draft.pointsUsed)
                            miniNumberField("Đã CK", value: $draft.transferAmount)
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
                        miniField("Địa chỉ giao", text: $draft.deliveryAddress, multiline: true)
                        miniField("Khung / Mốc giao", text: $draft.deliverySlot)
                        DatePicker("Thời gian", selection: $draft.deliveryTime)
                            .font(.caption)
                            .environment(\.locale, Locale(identifier: "vi_VN"))
                        miniField("Ghi chú", text: $draft.note, multiline: true)
                        if store.settings.isGeminiConfigured {
                            Button {
                                rescanCardWithAI()
                            } label: {
                                HStack(spacing: 5) {
                                    if isRescanningAI { ProgressView().scaleEffect(0.75) }
                                    Image(systemName: "sparkles")
                                    Text("Quét lại đơn này bằng AI")
                                }
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(isRescanningAI)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .opacity(draft.isSelected ? 1.0 : 0.52)
        .sheet(isPresented: $showCustomerPicker) {
            let syntheticOrder = Order(
                customerNameHint: draft.customerNameHint,
                customerPhoneHint: draft.customerPhoneHint,
                customerPhoneLast4: draft.customerPhoneLast4,
                deliveryAddress: draft.deliveryAddress
            )
            OrderCustomerPickerSheet(
                order: syntheticOrder,
                selectedCustomerId: draft.matchedCustomerId,
                onSelect: { cust in
                    draft.matchedCustomerId = cust.id
                    if !cust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        draft.customerNameHint = cust.name
                    }
                    let cleanPhone = cust.normalizedPhone
                    if !cleanPhone.isEmpty {
                        draft.customerPhoneHint = cleanPhone
                        if cleanPhone.phoneLast4.count == 4 {
                            draft.customerPhoneLast4 = cleanPhone.phoneLast4
                        }
                    }
                    if draft.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !cust.address.isEmpty {
                        draft.deliveryAddress = cust.address
                    }
                    if draft.matchedExistingOrderId == nil {
                        draft.matchReason = "Đã gán: \(cust.name.isEmpty ? cleanPhone : cust.name)"
                    }
                },
                onUnassign: {
                    draft.matchedCustomerId = nil
                    if draft.matchedExistingOrderId == nil {
                        draft.matchReason = nil
                    }
                }
            )
        }
    }

    private func setDateToTodayPreservingTime(_ oldDate: Date) -> Date {
        let cal = Calendar.current
        let now = Date()
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        let timeComps = cal.dateComponents([.hour, .minute, .second], from: oldDate)
        comps.hour = timeComps.hour
        comps.minute = timeComps.minute
        comps.second = timeComps.second
        if let merged = cal.date(from: comps) {
            return merged > now ? now : merged
        }
        return now
    }

    private func rescanCardWithAI() {
        let targetImage = draft.croppedImage ?? originalImage
        isRescanningAI = true
        Task {
            defer { isRescanningAI = false }
            do {
                let qrOV = await LocalBHXOCRService.shared.detectOVCodeFromBarcodesMultiPass(image: targetImage)
                if let aiItem = try await GeminiService.shared.analyzePreCroppedReceipt(
                    targetImage,
                    visionHintText: draft.visionRawText.isEmpty ? nil : draft.visionRawText,
                    qrVerifiedOVCode: qrOV,
                    settings: store.settings
                ) {
                    let rec = GeminiService.shared.reconcileReceiptWithMathGuard(
                        aiItem: aiItem,
                        visionItem: nil,
                        qrVerifiedOV: qrOV
                    )
                    let finalItem = rec.item
                    if let ov = finalItem.invoiceCode?.normalizedOVCode, ov.isValidBHXInvoiceCode {
                        draft.invoiceCode = ov
                    }
                    if let dt = Date.fromBHXString(finalItem.deliveryTimeText) {
                        draft.deliveryTime = dt
                    }
                    if let sum = finalItem.summary, !sum.isEmpty {
                        draft.summary = sum
                    }
                    if let staff = finalItem.staffCode, !staff.isEmpty {
                        draft.staffCode = staff
                    }
                    let hasAppDelivery = !draft.deliveryCode.isEmpty || !draft.deliveryAddress.isEmpty || !draft.deliverySlot.isEmpty
                    if !hasAppDelivery, let pickup = finalItem.isStorePickup {
                        draft.orderType = pickup ? .storePickup : .delivery
                    }
                    let transfer = finalItem.transferAmount ?? 0
                    let total = finalItem.totalAmount ?? (transfer > 0 ? transfer : (finalItem.collectAmount ?? draft.totalAmount))
                    let collect = finalItem.collectAmount ?? (finalItem.hasBankTransferLine == true ? 0 : total)
                    draft.totalAmount = total
                    draft.collectAmount = collect
                    draft.transferAmount = transfer
                    draft.pointsUsed = finalItem.pointsUsed ?? 0
                    let isCK = (finalItem.hasBankTransferLine == true || (transfer > 0 && collect == 0))
                    draft.paymentMethod = isCK ? .bankTransferStore : .cash
                    draft.status = Order.defaultStatus(
                        orderType: draft.orderType,
                        paymentMethod: draft.paymentMethod,
                        collectAmount: draft.collectAmount
                    )
                    if draft.customerNameHint.isEmpty, let name = finalItem.customerName, !name.isEmpty {
                        draft.customerNameHint = name
                    }
                    if draft.customerPhoneLast4.isEmpty, let last4 = finalItem.customerPhoneLast4, last4.count == 4 {
                        draft.customerPhoneLast4 = last4
                    }
                    draft.ocrEngineLabel = "AI"
                    draft.aiFallbackReason = nil
                    draft.qrVerifiedOV = rec.qrLocked
                    draft.verificationAlert = rec.verificationAlert
                    store.showToast(rec.qrLocked ? "Đã quét lại AI (chốt QR✓)!" : "Đã quét lại bằng AI!")
                }
            } catch {
                draft.aiFallbackReason = "Lỗi AI: \(error.localizedDescription.prefix(50))"
                store.showToast("Quét lại AI thất bại")
            }
        }
    }

    private func miniField(_ label: String, text: Binding<String>, keyboard: UIKeyboardType = .default, multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundColor(.secondary)
            if multiline {
                TextField(label, text: text, axis: .vertical)
                    .lineLimit(1...4)
                    .keyboardType(keyboard)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .cornerRadius(7)
            } else {
                TextField(label, text: text)
                    .keyboardType(keyboard)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .cornerRadius(7)
            }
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
