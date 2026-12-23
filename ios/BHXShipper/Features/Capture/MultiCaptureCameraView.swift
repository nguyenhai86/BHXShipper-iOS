import SwiftUI
import UIKit
import AVFoundation

struct CapturedPhotoItem: Identifiable {
    let id = UUID()
    let image: UIImage
    let isBlurry: Bool
    let detectedOV: String?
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

/// Bộ điều khiển Camera AVFoundation chụp nhiều ảnh liên tiếp (1–10 ảnh/đợt)
/// Cấp độ 1:
/// - Quét mã QR góc trên-phải hóa đơn BHX trực tiếp trên khung hình (Live QR) → hiện mã OV & rung báo ĐƠN TRÙNG ngay trước khi bấm chụp!
/// - Đo độ nét (GPU Laplacian Sharpness) ngay lúc vừa bấm chụp (~20ms) → gắn nhãn "Mờ" & cảnh báo chụp lại ngay nếu rung tay!
/// - Tự động lấy nét gần liên tục (Continuous AutoFocus + Near Range) + Chế độ Đèn soi dịu 25% chống lóa giấy in nhiệt.
final class MultiCameraController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureMetadataOutputObjectsDelegate {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.bhxshipper.camera.session")
    private let metadataQueue = DispatchQueue(label: "com.bhxshipper.camera.metadata")
    private let photoOutput = AVCapturePhotoOutput()
    private let metadataOutput = AVCaptureMetadataOutput()
    private var videoDevice: AVCaptureDevice?
    private var isConfigured = false

    let maxPhotos: Int
    private let existingOVCodes: Set<String>
    private var lastHapticOV: String = ""
    private var qrClearWorkItem: DispatchWorkItem?

    @Published var capturedItems: [CapturedPhotoItem] = []
    @Published var lightMode: CameraLightMode = .auto
    @Published var hasFlash: Bool = false
    @Published var isCapturing: Bool = false
    @Published var permissionDenied: Bool = false
    @Published var shutterFlashOpacity: Double = 0.0

    /// Cấp độ 1: Mã OV quét trực tiếp từ QR trên camera live & cảnh báo trùng / ảnh mờ
    @Published var liveDetectedOV: String? = nil
    @Published var liveDuplicateLabel: String? = nil
    @Published var blurWarningText: String? = nil

    var capturedImages: [UIImage] {
        capturedItems.map { $0.image }
    }

    init(maxPhotos: Int = 10, existingOVCodes: Set<String> = []) {
        self.maxPhotos = maxPhotos
        self.existingOVCodes = existingOVCodes
        super.init()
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
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.applyTorch(enabled: false)
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func configureAndStartSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.isConfigured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device),
                   self.session.canAddInput(input) {
                    self.session.addInput(input)
                    self.videoDevice = device
                    self.configureCloseUpFocus(device)
                    let flashAvailable = device.hasFlash || device.hasTorch
                    DispatchQueue.main.async {
                        self.hasFlash = flashAvailable
                    }
                }

                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                }

                // Gắn bộ đọc mã QR Live để nhận mã OV & chặn trùng ngay trước khi bấm chụp
                if self.session.canAddOutput(self.metadataOutput) {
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

    private func configureCloseUpFocus(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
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
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let settings = AVCapturePhotoSettings()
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
        capturedItems.remove(at: index)
        if !capturedItems.contains(where: { $0.isBlurry }) {
            blurWarningText = nil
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
        guard error == nil, let data = photo.fileDataRepresentation(), let rawImage = UIImage(data: data) else {
            DispatchQueue.main.async {
                self.isCapturing = false
            }
            return
        }

        let liveOVSnapshot = liveDetectedOV
        // Giữ 3072px chuẩn hướng dọc (đủ nét cắt từng tờ & phóng đại QR góc phải) + kiểm tra độ nét GPU ngay lập tức!
        DispatchQueue.global(qos: .userInitiated).async {
            let ocrReady = ImageStorageService.shared.prepareForOCR(rawImage, maxDimension: 3072)
            let sharpness = ImageStorageService.shared.measureImageSharpness(ocrReady)
            let isBlurry = sharpness < 10.0

            DispatchQueue.main.async {
                if self.capturedItems.count < self.maxPhotos {
                    let item = CapturedPhotoItem(
                        image: ocrReady,
                        isBlurry: isBlurry,
                        detectedOV: liveOVSnapshot
                    )
                    self.capturedItems.append(item)
                    if isBlurry {
                        let idx = self.capturedItems.count
                        self.blurWarningText = "Ảnh #\(idx) hơi mờ/rung tay — chạm X đỏ chụp lại để AI đọc chính xác hơn"
                        UINotificationFeedbackGenerator().notificationOccurred(.warning)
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

/// Camera chụp nhiều ảnh liên tiếp (1–10 ảnh/đợt): có Live QR OV, cảnh báo đơn trùng, cảnh báo rung mờ, chạm lấy nét
struct MultiCaptureCameraView: View {
    let maxPhotos: Int
    let hintText: String
    let onDone: ([UIImage]) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller: MultiCameraController

    @State private var focusRingPoint: CGPoint? = nil
    @State private var previewImage: UIImage? = nil

    init(
        maxPhotos: Int = 10,
        existingOVCodes: Set<String> = [],
        hintText: String = "Chạm lấy nét • Giơ QR để bắt trùng • Bấm chụp liên tiếp",
        onDone: @escaping ([UIImage]) -> Void
    ) {
        self.maxPhotos = maxPhotos
        self.hintText = hintText
        self.onDone = onDone
        _controller = StateObject(
            wrappedValue: MultiCameraController(maxPhotos: maxPhotos, existingOVCodes: existingOVCodes)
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
            HStack {
                Button {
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

                Text("\(controller.capturedItems.count)/\(maxPhotos) ảnh")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.16))
                    .clipShape(Capsule())

                Spacer()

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
                } else {
                    Color.clear.frame(width: 40, height: 40)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)

            // Live viewfinder + tap-to-focus ring + Live QR / Blur status overlay + shutter blink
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

                // Live QR & Blur warning badges overlaid at top/bottom of viewfinder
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
                                                        .stroke(item.isBlurry ? Color.orange : Color.white.opacity(0.45), lineWidth: item.isBlurry ? 2 : 1)
                                                )

                                            HStack(spacing: 2) {
                                                Text("\(idx + 1)")
                                                if item.isBlurry {
                                                    Text("Mờ")
                                                }
                                            }
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(item.isBlurry ? Color.orange.opacity(0.9) : Color.black.opacity(0.65))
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

                // Shutter button
                Button {
                    controller.capturePhoto()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(Color.white, lineWidth: 4)
                            .frame(width: 74, height: 74)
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
                    let results = controller.capturedImages
                    controller.stop()
                    dismiss()
                    if !results.isEmpty {
                        onDone(results)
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
