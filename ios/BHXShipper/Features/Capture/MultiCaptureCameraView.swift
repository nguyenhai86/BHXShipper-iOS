import SwiftUI
import UIKit
import AVFoundation
import CoreMotion

enum ReceiptPreScanState: Equatable {
    case idle
    case scanningVision
    case scanningAI
    case aiDone(receiptCount: Int)
    case pass1Ready(receiptCount: Int)
    case failed
}

/// Kết quả từng tờ hóa đơn đã chạy xong song song Vision Lượt 2 + Gemini AI ngay lúc đang mở Camera
struct PreScannedReceiptEntry {
    let candidate: PreSplitCandidate?
    let outcome: GeminiService.DualEngineReceiptOutcome?
    let isPreBlockedDuplicate: Bool
}

enum CameraPreScanResult {
    /// Đã hoàn tất 100% cả Vision 2 lượt + Gemini AI + ROI + Math Guard ngay trong lúc đang chụp!
    case aiCompleted(entries: [PreScannedReceiptEntry], pass1Split: VisionFastSplitOutput)
    /// Mới xong Apple Vision Lượt 1 (VD ảnh App BHX 0 token AI, chưa nhập Key, hoặc máy quá nóng)
    case pass1Only(VisionFastSplitOutput)
}

/// Dữ liệu 1 ảnh chụp từ Camera truyền sang CaptureOrderView:
/// - Giữ nguyên mã OV Live từ Camera ISP (0ms)
/// - Giữ nguyên kết quả AI đã đọc xong sẵn (`preScanResult`)
/// - Bàn giao nguyên Task đang chạy dở trên mạng 4G/5G (`inFlightPreScanTask`) để KHÔNG hủy/gọi lại khi bấm Xong!
struct CameraCapturedPayload {
    let id: UUID
    let image: UIImage
    let liveDetectedOV: String?
    let preScanResult: CameraPreScanResult?
    let inFlightPreScanTask: Task<CameraPreScanResult?, Never>?

    init(
        id: UUID = UUID(),
        image: UIImage,
        liveDetectedOV: String? = nil,
        preScanResult: CameraPreScanResult? = nil,
        inFlightPreScanTask: Task<CameraPreScanResult?, Never>? = nil
    ) {
        self.id = id
        self.image = image
        self.liveDetectedOV = liveDetectedOV
        self.preScanResult = preScanResult
        self.inFlightPreScanTask = inFlightPreScanTask
    }
}

struct CapturedPhotoItem: Identifiable {
    let id = UUID()
    let image: UIImage
    let isBlurry: Bool
    let detectedOV: String?
    var preScanState: ReceiptPreScanState = .idle
    var preScanResult: CameraPreScanResult? = nil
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

/// Cổng giới hạn số luồng đồng thời an toàn cho Swift Concurrency (chống ngốn RAM & nóng máy khi vừa mở Camera vừa chạy AI!)
private actor CameraConcurrencyGate {
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.available = max(1, limit)
    }

    func acquire() async {
        if available > 0 {
            available -= 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            available += 1
        }
    }
}

/// Chống gửi trùng Gemini nếu người dùng lỡ chụp 2 lần cùng 1 hóa đơn trong 1 đợt mở Camera
private actor CameraBatchOVClaimer {
    private var claimedByItem: [UUID: Set<String>] = [:]

    func claimIfNew(ov: String, for itemID: UUID) -> Bool {
        let normalized = ov.normalizedOVCode
        guard normalized.isValidBHXInvoiceCode else { return true }
        for (otherID, ovs) in claimedByItem where otherID != itemID {
            if ovs.contains(normalized) {
                return false
            }
        }
        claimedByItem[itemID, default: []].insert(normalized)
        return true
    }

    func release(itemID: UUID) {
        claimedByItem.removeValue(forKey: itemID)
    }

    func releaseAll() {
        claimedByItem.removeAll()
    }
}

/// Bộ điều khiển Camera AVFoundation tối ưu phần cứng iPhone (1–10 ảnh/đợt):
/// - Cụm đa ống kính tự động Macro (`.builtInTripleCamera` / `.builtInDualWideCamera`) ở tiêu cự 1× chuẩn — dí sát hóa đơn/QR nhỏ vẫn nét căng!
/// - Zero Shutter Lag + Responsive Capture (`.balanced`, iOS 17+): chụp liên tiếp siêu mượt mà vẫn giữ nguyên khử nhiễu cho chữ in nhiệt!
/// - Hardware ImageIO giải mã + xoay + hạ cỡ trong 1 lượt duy nhất (~25ms, giảm ~70% RAM đỉnh).
/// - TRUE ZERO-WAIT LIVE AI: Vừa chụp xong tờ #1 là chạy ngầm NGAY Apple Vision Lượt 1 → Lượt 2 `.accurate` || Gemini AI + ROI + Math Guard!
///   Bấm Xong sẽ bàn giao nguyên kết quả đã xong + cả request đang bay trên mạng 4G/5G sang CaptureOrderView (0 giây chờ lại)!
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
    private let appSettings: AppSettings
    private var lastHapticOV: String = ""
    private var qrClearWorkItem: DispatchWorkItem?
    private let liveOVLock = NSLock()
    private var pendingLiveOVByUniqueID: [Int64: String] = [:]

    // True Zero-Wait Live AI Engine (Vision Pass 1 tuần tự 1 luồng chống OOM; Vision Pass 2 || Gemini tối đa 2 luồng song song ngay trong Camera!)
    private let visionPass1Gate = CameraConcurrencyGate(limit: 1)
    private let liveAIGate = CameraConcurrencyGate(limit: 2)
    private let batchOVClaimer = CameraBatchOVClaimer()
    private var inFlightPreScanTasks: [UUID: Task<CameraPreScanResult?, Never>] = [:]
    private var handedOffToCaller = false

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

    /// Đóng gói ảnh + kết quả AI đã xong + cả Task đang chạy dở để bàn giao thẳng sang CaptureOrderView KHÔNG hủy mất request đang bay!
    func snapshotPayloadsForHandoff() -> [CameraCapturedPayload] {
        handedOffToCaller = true
        return capturedItems.map { item in
            let finished = item.preScanResult
            let activeTask = (finished == nil) ? inFlightPreScanTasks[item.id] : nil
            return CameraCapturedPayload(
                id: item.id,
                image: item.image,
                liveDetectedOV: item.detectedOV,
                preScanResult: finished,
                inFlightPreScanTask: activeTask
            )
        }
    }

    var aiCompletedCount: Int {
        capturedItems.filter {
            switch $0.preScanState {
            case .aiDone, .pass1Ready: return true
            default: return false
            }
        }.count
    }

    var aiScanningCount: Int {
        capturedItems.filter {
            $0.preScanState == .scanningVision || $0.preScanState == .scanningAI
        }.count
    }

    init(
        maxPhotos: Int = 10,
        existingOVCodes: Set<String> = [],
        enableReceiptPreScan: Bool = false,
        settings: AppSettings = AppSettings.load()
    ) {
        self.maxPhotos = maxPhotos
        self.existingOVCodes = existingOVCodes
        self.enableReceiptPreScan = enableReceiptPreScan
        self.appSettings = settings
        super.init()
    }

    deinit {
        motionManager.stopDeviceMotionUpdates()
        if !handedOffToCaller {
            for task in inFlightPreScanTasks.values {
                task.cancel()
            }
        }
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

    func stop(cancelPreScans: Bool = true) {
        stopMotionMonitoring()
        if cancelPreScans && !handedOffToCaller {
            cancelAllPreScans()
        }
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
        inFlightPreScanTasks.removeValue(forKey: removed.id)?.cancel()
        let claimer = batchOVClaimer
        Task {
            await claimer.release(itemID: removed.id)
        }
        if !capturedItems.contains(where: { $0.isBlurry }) {
            blurWarningText = nil
        }
    }

    // MARK: - True Zero-Wait Live AI Engine (Vision Lượt 1 -> Song song Vision Lượt 2 || Gemini AI NGAY TRONG CAMERA!)

    private func startLiveAIPreScan(for item: CapturedPhotoItem) {
        guard enableReceiptPreScan else { return }
        guard ProcessInfo.processInfo.thermalState != .critical else { return }

        let itemID = item.id
        let targetImage = item.image
        let targetLiveOV = item.detectedOV
        let settings = self.appSettings
        let existingOVs = self.existingOVCodes
        let pass1Gate = self.visionPass1Gate
        let aiGate = self.liveAIGate
        let ovClaimer = self.batchOVClaimer

        if let idx = capturedItems.firstIndex(where: { $0.id == itemID }) {
            capturedItems[idx].preScanState = .scanningVision
        }

        let task = Task<CameraPreScanResult?, Never>(priority: .userInitiated) { [weak self] in
            // 1. Vision Lượt 1 + cắt nền + nén sẵn JPEG (~150KB), chạy tuần tự qua pass1Gate(1) để nhẹ RAM khi Camera đang chạy!
            await pass1Gate.acquire()
            if Task.isCancelled {
                await pass1Gate.release()
                return nil
            }
            let splitOutput = await LocalBHXOCRService.shared.preSplitStage1Fast(
                targetImage,
                liveHintOV: targetLiveOV,
                preEncodeGeminiJPEG: true
            )
            await pass1Gate.release()
            if Task.isCancelled { return nil }

            // Ảnh App BHX đã đọc xong 100% ở Pass 1 (0 token Gemini!) hoặc chưa cấu hình Gemini Key hoặc máy quá nóng
            switch splitOutput {
            case .parsedAppScreenshot(let appRes, _):
                let result = CameraPreScanResult.pass1Only(splitOutput)
                await MainActor.run { [weak self] in
                    self?.finishItemPreScan(itemID: itemID, result: result, state: .pass1Ready(receiptCount: appRes.items.count))
                }
                return result

            case .croppedCandidates(let candidates):
                guard settings.isGeminiConfigured,
                      ProcessInfo.processInfo.thermalState != .critical else {
                    let result = CameraPreScanResult.pass1Only(splitOutput)
                    await MainActor.run { [weak self] in
                        self?.finishItemPreScan(itemID: itemID, result: result, state: .pass1Ready(receiptCount: candidates.count))
                    }
                    return result
                }

                await MainActor.run { [weak self] in
                    if let idx = self?.capturedItems.firstIndex(where: { $0.id == itemID }) {
                        self?.capturedItems[idx].preScanState = .scanningAI
                    }
                }

                // 2. Bắn NGAY song song (Vision Lượt 2 `.accurate` || Gemini AI + ROI + Math Guard) ngay trong lúc bạn đang chụp tờ tiếp theo!
                var entries: [PreScannedReceiptEntry] = []
                entries.reserveCapacity(candidates.count)

                for cand in candidates {
                    if Task.isCancelled { return nil }

                    let preCheckOV = (cand.pass1QROVCode ?? cand.pass1DraftItem.invoiceCode)?.normalizedOVCode
                    if let ov = preCheckOV, ov.isValidBHXInvoiceCode {
                        // Chặn đơn trùng (đã có trong App) -> 0 tốn API Gemini!
                        if existingOVs.contains(ov) {
                            entries.append(PreScannedReceiptEntry(
                                candidate: cand,
                                outcome: nil,
                                isPreBlockedDuplicate: true
                            ))
                            continue
                        }
                        // Chặn chụp nhầm 2 lần cùng 1 hóa đơn trong cùng 1 đợt mở Camera!
                        let claimed = await ovClaimer.claimIfNew(ov: ov, for: itemID)
                        if !claimed {
                            entries.append(PreScannedReceiptEntry(
                                candidate: cand,
                                outcome: nil,
                                isPreBlockedDuplicate: true
                            ))
                            continue
                        }
                    }

                    await aiGate.acquire()
                    if Task.isCancelled {
                        await aiGate.release()
                        return nil
                    }
                    let outcome = await GeminiService.shared.runDualEngineOnCandidate(cand, settings: settings)
                    await aiGate.release()
                    if Task.isCancelled || outcome.wasCancelled { return nil }

                    entries.append(PreScannedReceiptEntry(
                        candidate: cand,
                        outcome: outcome,
                        isPreBlockedDuplicate: false
                    ))
                }

                if Task.isCancelled { return nil }
                let result = CameraPreScanResult.aiCompleted(entries: entries, pass1Split: splitOutput)
                let anyFailed = entries.contains { !$0.isPreBlockedDuplicate && $0.outcome?.result == nil }
                let doneCount = entries.filter { $0.isPreBlockedDuplicate || $0.outcome?.result != nil }.count
                let finalState: ReceiptPreScanState = anyFailed && doneCount == 0
                    ? .failed
                    : .aiDone(receiptCount: max(1, doneCount))

                await MainActor.run { [weak self] in
                    self?.finishItemPreScan(itemID: itemID, result: result, state: finalState)
                }
                return result

            case .passOriginalReceiptToAI(let wholeImg):
                guard settings.isGeminiConfigured,
                      ProcessInfo.processInfo.thermalState != .critical else {
                    let result = CameraPreScanResult.pass1Only(splitOutput)
                    await MainActor.run { [weak self] in
                        self?.finishItemPreScan(itemID: itemID, result: result, state: .pass1Ready(receiptCount: 1))
                    }
                    return result
                }

                await MainActor.run { [weak self] in
                    if let idx = self?.capturedItems.firstIndex(where: { $0.id == itemID }) {
                        self?.capturedItems[idx].preScanState = .scanningAI
                    }
                }

                await aiGate.acquire()
                if Task.isCancelled {
                    await aiGate.release()
                    return nil
                }
                let outcome = await GeminiService.shared.runWholeImageReceiptAI(
                    wholeImg,
                    liveHintOV: targetLiveOV,
                    settings: settings
                )
                await aiGate.release()
                if Task.isCancelled || outcome.wasCancelled { return nil }

                let entry = PreScannedReceiptEntry(candidate: nil, outcome: outcome, isPreBlockedDuplicate: false)
                let result = CameraPreScanResult.aiCompleted(entries: [entry], pass1Split: splitOutput)
                let finalState: ReceiptPreScanState = (outcome.result != nil)
                    ? .aiDone(receiptCount: max(1, outcome.result?.items.count ?? 1))
                    : .failed

                await MainActor.run { [weak self] in
                    self?.finishItemPreScan(itemID: itemID, result: result, state: finalState)
                }
                return result
            }
        }

        inFlightPreScanTasks[itemID] = task
    }

    @MainActor
    private func finishItemPreScan(itemID: UUID, result: CameraPreScanResult, state: ReceiptPreScanState) {
        if let idx = capturedItems.firstIndex(where: { $0.id == itemID }) {
            capturedItems[idx].preScanResult = result
            capturedItems[idx].preScanState = state
        }
        inFlightPreScanTasks.removeValue(forKey: itemID)
    }

    private func cancelAllPreScans() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            for task in self.inFlightPreScanTasks.values {
                task.cancel()
            }
            self.inFlightPreScanTasks.removeAll()
            let claimer = self.batchOVClaimer
            Task {
                await claimer.releaseAll()
            }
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
            AppErrorLogger.shared.log(
                level: .error,
                category: .camera,
                source: "MultiCaptureCameraView.didFinishProcessingPhoto",
                message: "Chụp ảnh hóa đơn từ Camera bị lỗi",
                detail: error?.localizedDescription ?? "fileDataRepresentation() == nil"
            )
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
                        // TRUE ZERO-WAIT: Chụp xong là chạy NGAY cả Vision 2 lượt + Gemini AI trong nền!
                        self.startLiveAIPreScan(for: item)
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

/// Camera chụp nhiều ảnh liên tiếp (1–10 ảnh/đợt): Macro đa ống kính, Zero Shutter Lag, Live QR OV, True Zero-Wait Live AI & Tự chụp CoreMotion
struct MultiCaptureCameraView: View {
    let maxPhotos: Int
    let hintText: String
    private let onDoneImages: (([UIImage]) -> Void)?
    private let onDonePayloads: (([CameraCapturedPayload]) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller: MultiCameraController

    @State private var focusRingPoint: CGPoint? = nil
    @State private var previewImage: UIImage? = nil
    @State private var didCompleteWithDone: Bool = false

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

    /// Khởi tạo True Zero-Wait cho quét hóa đơn BHX: vừa chụp xong là gọi luôn Vision 2 lượt + Gemini AI ngay trong Camera!
    init(
        maxPhotos: Int = 10,
        existingOVCodes: Set<String> = [],
        hintText: String = "Chạm lấy nét • Vừa chụp là AI đọc ngầm ngay",
        enableReceiptPreScan: Bool,
        settings: AppSettings = AppSettings.load(),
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
                enableReceiptPreScan: enableReceiptPreScan,
                settings: settings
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
            controller.stop(cancelPreScans: !didCompleteWithDone)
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
                    didCompleteWithDone = false
                    controller.stop(cancelPreScans: true)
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

                    if controller.enableReceiptPreScan && controller.aiCompletedCount > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("AI \(controller.aiCompletedCount)")
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green)
                        .clipShape(Capsule())
                    } else if controller.enableReceiptPreScan && controller.aiScanningCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("AI...")
                                .font(.system(size: 10.5, weight: .bold))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.cyan)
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
                                                            thumbnailBorderColor(for: item),
                                                            lineWidth: thumbnailBorderWidth(for: item)
                                                        )
                                                )

                                            HStack(spacing: 2) {
                                                Text("\(idx + 1)")
                                                if item.isBlurry {
                                                    Text("Mờ")
                                                } else if case .aiDone = item.preScanState {
                                                    Text("AI✓")
                                                } else if item.preScanState == .scanningAI {
                                                    Text("AI")
                                                } else if case .pass1Ready = item.preScanState {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 8, weight: .black))
                                                } else if item.preScanState == .scanningVision {
                                                    Image(systemName: "sparkle")
                                                        .font(.system(size: 8, weight: .bold))
                                                }
                                            }
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(thumbnailBadgeColor(for: item))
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

                // Done button — đóng Camera NGAY nhưng giữ nguyên các request Gemini đang bay trên mạng để bàn giao sang CaptureOrderView!
                Button {
                    didCompleteWithDone = true
                    let payloads = controller.snapshotPayloadsForHandoff()
                    let images = controller.capturedImages
                    controller.stop(cancelPreScans: false)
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

    private func thumbnailBorderColor(for item: CapturedPhotoItem) -> Color {
        if item.isBlurry { return .orange }
        switch item.preScanState {
        case .aiDone: return .green
        case .scanningAI: return .cyan
        case .pass1Ready: return .mint
        case .failed: return .orange.opacity(0.8)
        default: return .white.opacity(0.45)
        }
    }

    private func thumbnailBorderWidth(for item: CapturedPhotoItem) -> CGFloat {
        if item.isBlurry { return 2 }
        switch item.preScanState {
        case .aiDone, .scanningAI, .pass1Ready: return 2
        default: return 1
        }
    }

    private func thumbnailBadgeColor(for item: CapturedPhotoItem) -> Color {
        if item.isBlurry { return .orange.opacity(0.92) }
        switch item.preScanState {
        case .aiDone: return .green.opacity(0.92)
        case .scanningAI: return .cyan.opacity(0.88)
        case .pass1Ready: return .teal.opacity(0.88)
        default: return .black.opacity(0.65)
        }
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
