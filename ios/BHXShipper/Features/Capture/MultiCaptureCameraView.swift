import SwiftUI
import UIKit
import AVFoundation
import CoreMotion

enum ReceiptPreScanState: Equatable {
    case idle
    case scanning
    case ready(receiptCount: Int)
    case fallbackToAI
}

/// Dữ liệu 1 ảnh chụp từ Camera truyền sang CaptureOrderView (giữ nguyên mã OV Live từ Camera ISP + kết quả Vision Lượt 1 đã quét ngầm sẵn!)
struct CameraCapturedPayload {
    let id: UUID
    let image: UIImage
    let liveDetectedOV: String?
    let preSplitOutput: VisionFastSplitOutput?
}

struct CapturedPhotoItem: Identifiable {
    let id = UUID()
    let image: UIImage
    let isBlurry: Bool
    let detectedOV: String?
    var preScanState: ReceiptPreScanState = .idle
    var preSplitOutput: VisionFastSplitOutput? = nil
}

enum CameraLightMode {
    case auto
    case softTorch // Đèn LED soi liên tục 25% công suất — chống rung mờ & giúp Live QR đọc nhanh mà KHÔNG làm chói lóa giấy in nhiệt!
    case flashOn
    case off

    var iconName: String {
        switch self {
        case .auto: return "bolt.badge.a"
        case .softTorch: return "flashlight.on.fill"
        case .flashOn: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        }
    }

    var badgeText: String? {
        switch self {
        case .softTorch: return "Dịu 25%"
        case .flashOn: return "100%"
        default: return nil
        }
    }
}

/// Bộ điều khiển Camera AVFoundation tối ưu phần cứng iPhone (1–10 ảnh/đợt):
/// - Cụm đa ống kính tự động Macro (`.builtInTripleCamera` / `.builtInDualWideCamera`) ở tiêu cự 1× chuẩn — dí sát hóa đơn/QR nhỏ vẫn nét căng!
/// - Zero Shutter Lag + Responsive Capture (`.balanced`, iOS 17+): chụp liên tiếp siêu mượt mà vẫn giữ nguyên khử nhiễu cho chữ in nhiệt!
/// - Hardware ImageIO giải mã + xoay + hạ cỡ trong 1 lượt duy nhất (~25ms, giảm ~70% RAM đỉnh).
/// - Quét ngầm Zero-Wait (chỉ Vision Lượt 1 + cắt nền trên Neural Engine, 1 luồng tuần tự chống nóng/OOM, 0 gọi Gemini trước khi bấm Xong).
/// - Tự động chụp thông minh bằng cảm biến con quay hồi chuyển CoreMotion (tùy chọn bật/tắt, mặc định Tắt).
final class MultiCameraController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureMetadataOutputObjectsDelegate {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.bhxshipper.camera.session")
    private let metadataQueue = DispatchQueue(label: "com.bhxshipper.camera.metadata")
    private let photoOutput = AVCapturePhotoOutput()
    private let metadataOutput = AVCaptureMetadataOutput()
    private var videoDevice: AVCaptureDevice?
    private var isConfigured = false

    let maxPhotos: Int
    let enableReceiptPreScan: Bool
    private let existingOVCodes: Set<String>
    private var lastHapticOV: String = ""
    private var qrClearWorkItem: DispatchWorkItem?
    private let liveOVLock = NSLock()
    private var pendingLiveOVByUniqueID: [Int64: String] = [:]

    // Zero-Wait Background Pre-Scan (chỉ chạy trên Neural Engine, 1 ảnh/lượt, tự hủy nếu xóa ảnh hoặc đóng camera)
    private var preScanPendingIDs: [UUID] = []
    private var activePreScanItemID: UUID? = nil
    private var activePreScanTask: Task<Void, Never>? = nil

    // CoreMotion Gyroscope Auto-Capture (tùy chọn bật/tắt)
    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.bhxshipper.camera.motion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()
    private var steadySince: Date? = nil
    private var lastAutoCaptureDate: Date = .distantPast
    private var lastAutoCapturedOV: String = ""

    @Published var capturedItems: [CapturedPhotoItem] = []
    @Published var lightMode: CameraLightMode = .auto
    @Published var hasFlash: Bool = false
    @Published var isAutoMacroAvailable: Bool = false
    @Published var isCapturing: Bool = false
    @Published var permissionDenied: Bool = false
    @Published var shutterFlashOpacity: Double = 0.0

    /// Cấp độ 1: Mã OV quét trực tiếp từ QR trên camera live & cảnh báo trùng / ảnh mờ
    @Published var liveDetectedOV: String? = nil
    @Published var liveDuplicateLabel: String? = nil
    @Published var blurWarningText: String? = nil

    /// Cảm biến chống rung Tự động chụp (tùy chọn cho hóa đơn đơn lẻ)
    @Published var isAutoCaptureEnabled: Bool = false
    @Published var isHandSteady: Bool = false
    @Published var autoCaptureProgress: Double = 0.0

    var capturedImages: [UIImage] {
        capturedItems.map { $0.image }
    }

    var capturedPayloads: [CameraCapturedPayload] {
        capturedItems.map { item in
            CameraCapturedPayload(
                id: item.id,
                image: item.image,
                liveDetectedOV: item.detectedOV,
                preSplitOutput: item.preSplitOutput
            )
        }
    }

    var preScannedReadyCount: Int {
        capturedItems.filter {
            if case .ready = $0.preScanState { return true }
            return false
        }.count
    }

    init(
        maxPhotos: Int = 10,
        existingOVCodes: Set<String> = [],
        enableReceiptPreScan: Bool = false
    ) {
        self.maxPhotos = maxPhotos
        self.existingOVCodes = existingOVCodes
        self.enableReceiptPreScan = enableReceiptPreScan
        super.init()
    }

    deinit {
        activePreScanTask?.cancel()
        motionManager.stopDeviceMotionUpdates()
    }

    func start() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            configureAndStartSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureAndStartSession()
                    } else {
                        self?.permissionDenied = true
                    }
                }
            }
        default:
            DispatchQueue.main.async {
                self.permissionDenied = true
            }
        }
    }

    func stop() {
        stopMotionMonitoring()
        cancelAllPreScans()
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.applyTorch(enabled: false)
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func selectBestBackCamera() -> AVCaptureDevice? {
        let preferredTypes: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera
        ]
        for type in preferredTypes {
            if let dev = AVCaptureDevice.default(type, for: .video, position: .back) {
                return dev
            }
        }
        return AVCaptureDevice.default(for: .video)
    }

    private func configureAndStartSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.isConfigured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                if let device = self.selectBestBackCamera(),
                   let input = try? AVCaptureDeviceInput(device: device),
                   self.session.canAddInput(input) {
                    self.session.addInput(input)
                    self.videoDevice = device
                    self.configureCloseUpFocusAndLens(device)
                    let flashAvailable = device.hasFlash || device.hasTorch
                    let macroCapable = device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera
                    DispatchQueue.main.async {
                        self.hasFlash = flashAvailable
                        self.isAutoMacroAvailable = macroCapable
                    }
                }

                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                    // Điểm cân bằng tối ưu cho chữ in nhiệt BHX: nhanh gấp ~2× bằng Zero Shutter Lag nhưng giữ nguyên khử nhiễu!
                    self.photoOutput.maxPhotoQualityPrioritization = .balanced
                    if #available(iOS 17.0, *) {
                        if self.photoOutput.isZeroShutterLagSupported {
                            self.photoOutput.isZeroShutterLagEnabled = true
                        }
                        if self.photoOutput.isResponsiveCaptureSupported {
                            self.photoOutput.isResponsiveCaptureEnabled = true
                        }
                        if self.photoOutput.isFastCapturePrioritizationSupported && self.photoOutput.isResponsiveCaptureEnabled {
                            self.photoOutput.isFastCapturePrioritizationEnabled = true
                        }
                    }
                }

                // Chỉ gắn bộ đọc mã QR Live khi chụp hóa đơn BHX (bỏ qua khi chụp ảnh nhà khách cho nhẹ camera!)
                if self.enableReceiptPreScan && self.session.canAddOutput(self.metadataOutput) {
                    self.session.addOutput(self.metadataOutput)
                    self.metadataOutput.setMetadataObjectsDelegate(self, queue: self.metadataQueue)
                    if self.metadataOutput.availableMetadataObjectTypes.contains(.qr) {
                        self.metadataOutput.metadataObjectTypes = [.qr]
                    }
                }

                self.session.commitConfiguration()
                self.isConfigured = true
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }
            if self.lightMode == .softTorch {
                self.applyTorch(enabled: true)
            }
        }
    }

    private func configureCloseUpFocusAndLens(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            // Cụm Triple/DualWide mặc định zoom 1.0 là ống siêu rộng 0.5× -> đặt về đúng mốc 1× Wide (thường 2.0) để chụp bill tự nhiên & tự chuyển Macro khi dí sát!
            if device.isVirtualDevice,
               device.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
               let wideSwitch = device.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue {
                let clamped = max(device.minAvailableVideoZoomFactor, min(device.maxAvailableVideoZoomFactor, CGFloat(wideSwitch)))
                device.videoZoomFactor = clamped
            }
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isAutoFocusRangeRestrictionSupported {
                device.autoFocusRangeRestriction = .near
            }
            if device.isSmoothAutoFocusSupported {
                device.isSmoothAutoFocusEnabled = true
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            device.unlockForConfiguration()
        } catch {
            // Bỏ qua nếu thiết bị bận
        }
    }

    private func applyTorch(enabled: Bool) {
        guard let device = videoDevice, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            if enabled && device.isTorchModeSupported(.on) {
                try device.setTorchModeOn(level: 0.25)
            } else if device.isTorchModeSupported(.off) {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
        } catch {
            // Bỏ qua nếu thiết bị bận
        }
    }

    func cycleLightMode() {
        switch lightMode {
        case .auto: lightMode = .softTorch
        case .softTorch: lightMode = .flashOn
        case .flashOn: lightMode = .off
        case .off: lightMode = .auto
        }
        let useSoftTorch = (lightMode == .softTorch)
        sessionQueue.async { [weak self] in
            self?.applyTorch(enabled: useSoftTorch)
        }
    }

    func toggleAutoCapture() {
        guard enableReceiptPreScan else { return }
        isAutoCaptureEnabled.toggle()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if isAutoCaptureEnabled {
            startMotionMonitoring()
        } else {
            stopMotionMonitoring()
        }
    }

    private func startMotionMonitoring() {
        guard motionManager.isDeviceMotionAvailable else { return }
        steadySince = nil
        autoCaptureProgress = 0.0
        motionManager.deviceMotionUpdateInterval = 1.0 / 25.0
        motionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
            guard let self = self, let motion = motion else { return }
            let r = motion.rotationRate
            let a = motion.userAcceleration
            let rotMag = sqrt(r.x * r.x + r.y * r.y + r.z * r.z)
            let accMag = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
            let steadyNow = (rotMag < 0.28 && accMag < 0.08)

            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.isAutoCaptureEnabled else { return }
                if self.isHandSteady != steadyNow {
                    self.isHandSteady = steadyNow
                }
                self.evaluateAutoCaptureTrigger(isSteady: steadyNow)
            }
        }
    }

    private func stopMotionMonitoring() {
        motionManager.stopDeviceMotionUpdates()
        DispatchQueue.main.async { [weak self] in
            self?.steadySince = nil
            self?.isHandSteady = false
            self?.autoCaptureProgress = 0.0
        }
    }

    private func evaluateAutoCaptureTrigger(isSteady: Bool) {
        let now = Date()
        guard isAutoCaptureEnabled,
              !isCapturing,
              capturedItems.count < maxPhotos,
              now.timeIntervalSince(lastAutoCaptureDate) >= 1.35,
              let ov = liveDetectedOV,
              liveDuplicateLabel == nil,
              ov != lastAutoCapturedOV,
              !capturedItems.contains(where: { $0.detectedOV == ov }) else {
            steadySince = nil
            if autoCaptureProgress != 0.0 {
                autoCaptureProgress = 0.0
            }
            return
        }

        guard isSteady else {
            steadySince = nil
            if autoCaptureProgress != 0.0 {
                autoCaptureProgress = 0.0
            }
            return
        }

        if steadySince == nil {
            steadySince = now
        }
        let elapsed = now.timeIntervalSince(steadySince ?? now)
        let holdDuration = 0.35
        let progress = min(1.0, elapsed / holdDuration)
        autoCaptureProgress = progress

        if elapsed >= holdDuration {
            lastAutoCapturedOV = ov
            lastAutoCaptureDate = now
            steadySince = nil
            autoCaptureProgress = 0.0
            capturePhoto()
        }
    }

    func focus(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let device = self?.videoDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = devicePoint
                    if device.isFocusModeSupported(.autoFocus) {
                        device.focusMode = .autoFocus
                    }
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = devicePoint
                    if device.isExposureModeSupported(.autoExpose) {
                        device.exposureMode = .autoExpose
                    }
                }
                device.unlockForConfiguration()
            } catch {
                // Bỏ qua nếu thiết bị bận
            }
        }
    }

    func capturePhoto() {
        guard !isCapturing, capturedItems.count < maxPhotos else { return }
        isCapturing = true
        blurWarningText = nil

        let haptic = UIImpactFeedbackGenerator(style: .medium)
        haptic.impactOccurred()

        withAnimation(.easeOut(duration: 0.08)) {
            shutterFlashOpacity = 0.65
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            withAnimation(.easeOut(duration: 0.16)) {
                self?.shutterFlashOpacity = 0.0
            }
        }

        let currentMode = lightMode
        let ovAtShutter = liveDetectedOV
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let settings = AVCapturePhotoSettings()
            if let ov = ovAtShutter {
                self.liveOVLock.lock()
                self.pendingLiveOVByUniqueID[settings.uniqueID] = ov
                self.liveOVLock.unlock()
            }
            settings.photoQualityPrioritization = .balanced
            let targetFlash: AVCaptureDevice.FlashMode
            switch currentMode {
            case .auto: targetFlash = .auto
            case .softTorch: targetFlash = .off // Đang bật đèn soi dịu 25% rồi -> tắt chớp Flash 100% để không chói lóa giấy nhiệt!
            case .flashOn: targetFlash = .on
            case .off: targetFlash = .off
            }
            if self.photoOutput.supportedFlashModes.contains(targetFlash) {
                settings.flashMode = targetFlash
            }
            if let connection = self.photoOutput.connection(with: .video) {
                if #available(iOS 17.0, *) {
                    if connection.isVideoRotationAngleSupported(90) {
                        connection.videoRotationAngle = 90
                    }
                } else if connection.isVideoOrientationSupported {
                    connection.videoOrientation = .portrait
                }
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func removePhoto(at index: Int) {
        guard capturedItems.indices.contains(index) else { return }
        let removed = capturedItems.remove(at: index)
        if let ov = removed.detectedOV, ov == lastAutoCapturedOV {
            lastAutoCapturedOV = ""
        }
        preScanPendingIDs.removeAll { $0 == removed.id }
        if activePreScanItemID == removed.id {
            activePreScanTask?.cancel()
            activePreScanTask = nil
            activePreScanItemID = nil
            kickPreScanWorkerIfNeeded()
        }
        if !capturedItems.contains(where: { $0.isBlurry }) {
            blurWarningText = nil
        }
    }

    // MARK: - Zero-Wait Background Pre-Scan (Vision Lượt 1 + cắt nền trên Neural Engine trong lúc chụp ảnh tiếp theo)

    private func enqueuePreScan(for itemID: UUID) {
        guard enableReceiptPreScan else { return }
        guard !preScanPendingIDs.contains(itemID), activePreScanItemID != itemID else { return }
        preScanPendingIDs.append(itemID)
        kickPreScanWorkerIfNeeded()
    }

    private func kickPreScanWorkerIfNeeded() {
        guard enableReceiptPreScan, activePreScanTask == nil else { return }
        // Bảo vệ nhiệt độ máy: nếu iPhone đang quá nóng (.critical), tạm dừng quét ngầm trong Camera!
        guard ProcessInfo.processInfo.thermalState != .critical else { return }

        while !preScanPendingIDs.isEmpty {
            let nextID = preScanPendingIDs.removeFirst()
            guard let idx = capturedItems.firstIndex(where: { $0.id == nextID }) else {
                continue
            }
            // Bỏ qua nếu đã có kết quả hoặc ảnh đang gắn cờ mờ (để người dùng chọn xóa không tốn CPU)
            if capturedItems[idx].preSplitOutput != nil || capturedItems[idx].isBlurry {
                continue
            }

            let targetImage = capturedItems[idx].image
            let targetLiveOV = capturedItems[idx].detectedOV
            capturedItems[idx].preScanState = .scanning
            activePreScanItemID = nextID

            activePreScanTask = Task(priority: .utility) { [weak self] in
                let output = await LocalBHXOCRService.shared.preSplitStage1Fast(
                    targetImage,
                    liveHintOV: targetLiveOV,
                    preEncodeGeminiJPEG: true
                )
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self = self else { return }
                    if let curIdx = self.capturedItems.firstIndex(where: { $0.id == nextID }) {
                        self.capturedItems[curIdx].preSplitOutput = output
                        switch output {
                        case .croppedCandidates(let cands):
                            self.capturedItems[curIdx].preScanState = .ready(receiptCount: cands.count)
                        case .parsedAppScreenshot(let res, _):
                            self.capturedItems[curIdx].preScanState = .ready(receiptCount: res.items.count)
                        case .passOriginalReceiptToAI:
                            self.capturedItems[curIdx].preScanState = .fallbackToAI
                        }
                    }
                    self.activePreScanTask = nil
                    self.activePreScanItemID = nil
                    self.kickPreScanWorkerIfNeeded()
                }
            }
            return
        }
    }

    private func cancelAllPreScans() {
        DispatchQueue.main.async { [weak self] in
            self?.activePreScanTask?.cancel()
            self?.activePreScanTask = nil
            self?.activePreScanItemID = nil
            self?.preScanPendingIDs.removeAll()
        }
    }

    // MARK: - AVCaptureMetadataOutputObjectsDelegate (Live QR OV Detection)

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        var foundOV: String? = nil
        for obj in metadataObjects {
            guard let readable = obj as? AVMetadataMachineReadableCodeObject,
                  let raw = readable.stringValue else { continue }
            let candidate = raw.normalizedOVCode
            if candidate.isValidBHXInvoiceCode {
                foundOV = candidate
                break
            }
            // Trích OV17 nếu QR chứa thêm ký tự bao quanh
            if let range = raw.uppercased().range(of: #"OV\d{15}"#, options: .regularExpression) {
                let ov = String(raw[range]).normalizedOVCode
                if ov.isValidBHXInvoiceCode {
                    foundOV = ov
                    break
                }
            }
        }

        guard let ov = foundOV else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let inDatabase = self.existingOVCodes.contains(ov)
            let inCurrentBatch = self.capturedItems.contains(where: { $0.detectedOV == ov })
            let dupLabel: String? = inDatabase
                ? "ĐÃ LƯU TRONG APP — KHÔNG CẦN CHỤP LẠI"
                : (inCurrentBatch ? "VỪA CHỤP TRONG ĐỢT NÀY" : nil)

            self.liveDetectedOV = ov
            self.liveDuplicateLabel = dupLabel

            if self.lastHapticOV != ov {
                self.lastHapticOV = ov
                if dupLabel != nil {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                } else {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }

            self.qrClearWorkItem?.cancel()
            let clearWork = DispatchWorkItem { [weak self] in
                self?.liveDetectedOV = nil
                self?.liveDuplicateLabel = nil
            }
            self.qrClearWorkItem = clearWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: clearWork)
        }
    }

    // MARK: - AVCapturePhotoCaptureDelegate

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        liveOVLock.lock()
        let liveOVSnapshot = pendingLiveOVByUniqueID.removeValue(forKey: photo.resolvedSettings.uniqueID)
        liveOVLock.unlock()

        guard error == nil, let data = photo.fileDataRepresentation() else {
            DispatchQueue.main.async {
                self.isCapturing = false
            }
            return
        }

        // Giải mã + xoay hướng + hạ cỡ về 3072px bằng phần cứng ImageIO trong 1 lượt (~25ms, giảm ~70% RAM đỉnh) + đo độ nét Metal GPU!
        DispatchQueue.global(qos: .userInitiated).async {
            let ocrReady: UIImage? = autoreleasepool {
                if let hwImage = ImageStorageService.shared.prepareForOCR(fromImageData: data, maxDimension: 3072) {
                    return hwImage
                }
                guard let raw = UIImage(data: data) else { return nil }
                return ImageStorageService.shared.prepareForOCR(raw, maxDimension: 3072)
            }

            guard let readyImage = ocrReady else {
                DispatchQueue.main.async {
                    self.isCapturing = false
                }
                return
            }

            let sharpness = ImageStorageService.shared.measureImageSharpness(readyImage)
            let isBlurry = sharpness < 10.0

            DispatchQueue.main.async {
                if self.capturedItems.count < self.maxPhotos {
                    let item = CapturedPhotoItem(
                        image: readyImage,
                        isBlurry: isBlurry,
                        detectedOV: liveOVSnapshot
                    )
                    self.capturedItems.append(item)
                    if isBlurry {
                        let idx = self.capturedItems.count
                        self.blurWarningText = "Ảnh #\(idx) hơi mờ/rung tay — chạm X đỏ chụp lại để AI đọc chính xác hơn"
                        UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    } else if self.enableReceiptPreScan {
                        // Bắt đầu quét ngầm Vision Lượt 1 + cắt nền ngay lập tức trong lúc bạn kê chụp tờ tiếp theo!
                        self.enqueuePreScan(for: item.id)
                    }
                }
                self.isCapturing = false
            }
        }
    }
}

private final class CameraPreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    var onTapFocus: ((CGPoint, CGPoint) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let viewPoint = gesture.location(in: self)
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: viewPoint)
        onTapFocus?(devicePoint, viewPoint)
    }
}

private struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession
    let onTapFocus: (CGPoint, CGPoint) -> Void

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.previewLayer.session = session
        view.onTapFocus = onTapFocus
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        uiView.onTapFocus = onTapFocus
    }
}

/// Camera chụp nhiều ảnh liên tiếp (1–10 ảnh/đợt): Macro đa ống kính, Zero Shutter Lag, Live QR OV, Zero-Wait Pre-Scan & Tự chụp CoreMotion
struct MultiCaptureCameraView: View {
    let maxPhotos: Int
    let hintText: String
    private let onDoneImages: (([UIImage]) -> Void)?
    private let onDonePayloads: (([CameraCapturedPayload]) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller: MultiCameraController

    @State private var focusRingPoint: CGPoint? = nil
    @State private var previewImage: UIImage? = nil

    /// Khởi tạo tương thích cũ (chụp ảnh nhà khách / chụp thường không cần pre-scan hóa đơn)
    init(
        maxPhotos: Int = 10,
        existingOVCodes: Set<String> = [],
        hintText: String = "Chạm lấy nét • Giơ QR để bắt trùng • Bấm chụp liên tiếp",
        onDone: @escaping ([UIImage]) -> Void
    ) {
        self.maxPhotos = maxPhotos
        self.hintText = hintText
        self.onDoneImages = onDone
        self.onDonePayloads = nil
        _controller = StateObject(
            wrappedValue: MultiCameraController(
                maxPhotos: maxPhotos,
                existingOVCodes: existingOVCodes,
                enableReceiptPreScan: false
            )
        )
    }

    /// Khởi tạo Zero-Wait cho quét hóa đơn BHX: quét ngầm Vision Lượt 1 ngay lúc đang chụp + giữ nguyên mã OV Live từ Camera ISP!
    init(
        maxPhotos: Int = 10,
        existingOVCodes: Set<String> = [],
        hintText: String = "Chạm lấy nét • Giơ QR để bắt trùng • Quét ngầm sẵn khi chụp",
        enableReceiptPreScan: Bool,
        onDonePayloads: @escaping ([CameraCapturedPayload]) -> Void
    ) {
        self.maxPhotos = maxPhotos
        self.hintText = hintText
        self.onDoneImages = nil
        self.onDonePayloads = onDonePayloads
        _controller = StateObject(
            wrappedValue: MultiCameraController(
                maxPhotos: maxPhotos,
                existingOVCodes: existingOVCodes,
                enableReceiptPreScan: enableReceiptPreScan
            )
        )
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if controller.permissionDenied {
                permissionDeniedView
            } else {
                cameraContent
            }
        }
        .onAppear {
            controller.start()
        }
        .onDisappear {
            controller.stop()
        }
        .sheet(isPresented: Binding(
            get: { previewImage != nil },
            set: { if !$0 { previewImage = nil } }
        )) {
            if let img = previewImage {
                ZoomableImageView(image: img, title: "Ảnh vừa chụp")
            }
        }
    }

    private var cameraContent: some View {
        VStack(spacing: 0) {
            // Top controls bar
            HStack(spacing: 8) {
                Button {
                    controller.stop()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline.weight(.bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.16))
                        .clipShape(Circle())
                }

                Spacer()

                HStack(spacing: 6) {
                    Text("\(controller.capturedItems.count)/\(maxPhotos) ảnh")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)

                    if controller.enableReceiptPreScan && controller.preScannedReadyCount > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("Sẵn \(controller.preScannedReadyCount)")
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green)
                        .clipShape(Capsule())
                    } else if controller.isAutoMacroAvailable {
                        Text("Macro")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.yellow)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.yellow.opacity(0.18))
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.16))
                .clipShape(Capsule())

                Spacer()

                HStack(spacing: 6) {
                    // Nút bật/tắt Tự chụp bằng cảm biến con quay CoreMotion (mặc định Tắt để chụp nhiều tờ cùng khung thoải mái)
                    if controller.enableReceiptPreScan {
                        Button {
                            controller.toggleAutoCapture()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: controller.isAutoCaptureEnabled ? "viewfinder.circle.fill" : "viewfinder.circle")
                                    .font(.subheadline.weight(.semibold))
                                Text("Tự chụp")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            .foregroundColor(controller.isAutoCaptureEnabled ? .black : .white)
                            .padding(.horizontal, 9)
                            .frame(minHeight: 40)
                            .background(controller.isAutoCaptureEnabled ? Color.cyan : Color.white.opacity(0.16))
                            .clipShape(Capsule())
                        }
                        .accessibilityLabel("Bật tắt tự động chụp khi đứng tay")
                    }

                    if controller.hasFlash {
                        Button {
                            controller.cycleLightMode()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: controller.lightMode.iconName)
                                    .font(.subheadline.weight(.semibold))
                                if let badge = controller.lightMode.badgeText {
                                    Text(badge)
                                        .font(.system(size: 10.5, weight: .bold))
                                }
                            }
                            .foregroundColor(
                                controller.lightMode == .softTorch ? .green :
                                    (controller.lightMode == .flashOn ? .yellow : .white)
                            )
                            .padding(.horizontal, controller.lightMode.badgeText == nil ? 0 : 10)
                            .frame(minWidth: 40, minHeight: 40)
                            .background(Color.white.opacity(0.16))
                            .clipShape(Capsule())
                        }
                        .accessibilityLabel("Chế độ đèn chụp hóa đơn")
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 10)

            // Live viewfinder + tap-to-focus ring + Live QR / Auto-Capture / Blur status overlay + shutter blink
            ZStack {
                CameraPreviewRepresentable(session: controller.session) { devicePt, viewPt in
                    controller.focus(at: devicePt)
                    focusRingPoint = viewPt
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        if focusRingPoint == viewPt {
                            focusRingPoint = nil
                        }
                    }
                }
                .cornerRadius(16)
                .clipped()

                // Live QR, Auto-Capture & Blur warning badges overlaid at top/bottom of viewfinder
                VStack(spacing: 8) {
                    if let ov = controller.liveDetectedOV {
                        let isDup = controller.liveDuplicateLabel != nil
                        VStack(spacing: 2) {
                            HStack(spacing: 6) {
                                Image(systemName: isDup ? "exclamationmark.triangle.fill" : "qrcode.viewfinder")
                                    .font(.caption.weight(.bold))
                                Text(isDup ? "TRÙNG \(ov)" : "QR: \(ov) ✓")
                                    .font(.caption.weight(.bold).monospacedDigit())
                            }
                            if let dupText = controller.liveDuplicateLabel {
                                Text(dupText)
                                    .font(.system(size: 10, weight: .bold))
                            }
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(isDup ? Color.red.opacity(0.9) : Color.green.opacity(0.86))
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }

                    if controller.isAutoCaptureEnabled {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(controller.isHandSteady ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            Text(
                                controller.autoCaptureProgress > 0
                                    ? "Đang giữ nét — tự bấm chụp..."
                                    : (controller.isHandSteady ? "Tay vững • Đưa mã QR vào khung" : "Giữ yên tay để tự chụp")
                            )
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.62))
                        .overlay(
                            Capsule()
                                .stroke(controller.isHandSteady ? Color.green.opacity(0.85) : Color.cyan.opacity(0.55), lineWidth: 1)
                        )
                        .clipShape(Capsule())
                    }

                    Spacer()

                    if let blurMsg = controller.blurWarningText {
                        HStack(spacing: 6) {
                            Image(systemName: "camera.metering.unknown")
                                .font(.caption.weight(.bold))
                            Text(blurMsg)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(2)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.orange.opacity(0.92))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, 12)
                    }
                }
                .padding(.vertical, 12)
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.18), value: controller.liveDetectedOV)

                if let pt = focusRingPoint {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.yellow, lineWidth: 2)
                        .frame(width: 66, height: 66)
                        .position(pt)
                        .allowsHitTesting(false)
                }

                Color.white
                    .opacity(controller.shutterFlashOpacity)
                    .cornerRadius(16)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, 6)

            // Thumbnail strip of captured photos
            if !controller.capturedItems.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(controller.capturedItems.enumerated()), id: \.element.id) { idx, item in
                                ZStack(alignment: .topTrailing) {
                                    Button {
                                        previewImage = item.image
                                    } label: {
                                        ZStack(alignment: .bottomLeading) {
                                            Image(uiImage: item.image)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 58, height: 74)
                                                .clipped()
                                                .cornerRadius(9)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 9)
                                                        .stroke(
                                                            item.isBlurry
                                                                ? Color.orange
                                                                : (isPreScanReady(item.preScanState) ? Color.green.opacity(0.9) : Color.white.opacity(0.45)),
                                                            lineWidth: (item.isBlurry || isPreScanReady(item.preScanState)) ? 2 : 1
                                                        )
                                                )

                                            HStack(spacing: 2) {
                                                Text("\(idx + 1)")
                                                if item.isBlurry {
                                                    Text("Mờ")
                                                } else if case .ready = item.preScanState {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 8, weight: .black))
                                                } else if item.preScanState == .scanning {
                                                    Image(systemName: "sparkle")
                                                        .font(.system(size: 8, weight: .bold))
                                                }
                                            }
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(
                                                item.isBlurry
                                                    ? Color.orange.opacity(0.9)
                                                    : (isPreScanReady(item.preScanState) ? Color.green.opacity(0.88) : Color.black.opacity(0.65))
                                            )
                                            .clipShape(Capsule())
                                            .padding(3)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        controller.removePhoto(at: idx)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 18))
                                            .foregroundColor(.red)
                                            .background(Color.white.clipShape(Circle()))
                                    }
                                    .offset(x: 5, y: -5)
                                }
                                .id(idx)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: controller.capturedItems.count) { newCount in
                        if newCount > 0 {
                            withAnimation {
                                proxy.scrollTo(newCount - 1, anchor: .trailing)
                            }
                        }
                    }
                }
                .frame(height: 92)
            } else {
                Text(hintText)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
                    .frame(height: 36)
            }

            // Bottom shutter + Done bar
            HStack {
                Color.clear
                    .frame(width: 92, height: 44)

                Spacer()

                // Shutter button (với vòng tiến độ Auto-Capture bao quanh khi chế độ Tự chụp đang hoạt động)
                Button {
                    controller.capturePhoto()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(Color.white, lineWidth: 4)
                            .frame(width: 74, height: 74)

                        if controller.isAutoCaptureEnabled && controller.autoCaptureProgress > 0 {
                            Circle()
                                .trim(from: 0, to: CGFloat(controller.autoCaptureProgress))
                                .stroke(Color.green, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                .frame(width: 82, height: 82)
                                .rotationEffect(.degrees(-90))
                        }

                        Circle()
                            .fill(controller.capturedItems.count >= maxPhotos ? Color.gray : Color.white)
                            .frame(width: 62, height: 62)
                            .scaleEffect(controller.isCapturing ? 0.90 : 1.0)
                    }
                }
                .buttonStyle(.plain)
                .disabled(controller.isCapturing || controller.capturedItems.count >= maxPhotos)
                .accessibilityLabel("Chụp ảnh")

                Spacer()

                // Done button
                Button {
                    let payloads = controller.capturedPayloads
                    let images = controller.capturedImages
                    controller.stop()
                    dismiss()
                    if !payloads.isEmpty {
                        if let onDonePayloads {
                            onDonePayloads(payloads)
                        } else {
                            onDoneImages?(images)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Xong")
                        if !controller.capturedItems.isEmpty {
                            Text("(\(controller.capturedItems.count))")
                        }
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                    .frame(minWidth: 92)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 12)
                    .background(controller.capturedItems.isEmpty ? Color.white.opacity(0.18) : Color.green)
                    .clipShape(Capsule())
                }
                .disabled(controller.capturedItems.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 22)
        }
    }

    private func isPreScanReady(_ state: ReceiptPreScanState) -> Bool {
        if case .ready = state { return true }
        return false
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 44))
                .foregroundColor(.orange)
            Text("Chưa cấp quyền Camera")
                .font(.headline)
                .foregroundColor(.white)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Mở Cài đặt iPhone", systemImage: "gearshape")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            Button("Đóng") { dismiss() }
                .foregroundColor(.white.opacity(0.8))
        }
        .padding(24)
    }
}
