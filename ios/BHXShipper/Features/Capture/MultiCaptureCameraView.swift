import SwiftUI
import UIKit
import AVFoundation

/// Bộ điều khiển Camera AVFoundation chụp nhiều ảnh liên tiếp (1–10 ảnh/đợt, không popup hỏi lại từng tấm)
final class MultiCameraController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.bhxshipper.camera.session")
    private let photoOutput = AVCapturePhotoOutput()
    private var videoDevice: AVCaptureDevice?
    private var isConfigured = false

    let maxPhotos: Int

    @Published var capturedImages: [UIImage] = []
    @Published var flashMode: AVCaptureDevice.FlashMode = .auto
    @Published var hasFlash: Bool = false
    @Published var isCapturing: Bool = false
    @Published var permissionDenied: Bool = false
    @Published var shutterFlashOpacity: Double = 0.0

    init(maxPhotos: Int = 10) {
        self.maxPhotos = maxPhotos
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
            guard let self = self, self.session.isRunning else { return }
            self.session.stopRunning()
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
                    let flashAvailable = device.hasFlash
                    DispatchQueue.main.async {
                        self.hasFlash = flashAvailable
                    }
                }

                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                }

                self.session.commitConfiguration()
                self.isConfigured = true
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func cycleFlashMode() {
        switch flashMode {
        case .auto: flashMode = .on
        case .on: flashMode = .off
        case .off: flashMode = .auto
        @unknown default: flashMode = .auto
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
        guard !isCapturing, capturedImages.count < maxPhotos else { return }
        isCapturing = true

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

        let currentFlash = flashMode
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.supportedFlashModes.contains(currentFlash) {
                settings.flashMode = currentFlash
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
        guard capturedImages.indices.contains(index) else { return }
        capturedImages.remove(at: index)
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

        // Tầng 1: Hạ nhẹ từ 12MP xuống 2400px chuẩn hướng dọc (nhẹ RAM nhưng giữ độ nét tối đa khi cắt từng hóa đơn gửi AI!)
        DispatchQueue.global(qos: .userInitiated).async {
            let ocrReady = ImageStorageService.shared.prepareForOCR(rawImage, maxDimension: 2400)
            DispatchQueue.main.async {
                if self.capturedImages.count < self.maxPhotos {
                    self.capturedImages.append(ocrReady)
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

/// Camera chụp nhiều ảnh liên tiếp (1–10 ảnh/đợt): bấm chụp liên tục, chạm lấy nét, xóa nhanh ảnh mờ, bấm Xong để quét 1 lượt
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
        hintText: String = "Chạm lấy nét • Bấm chụp liên tiếp nhiều bill",
        onDone: @escaping ([UIImage]) -> Void
    ) {
        self.maxPhotos = maxPhotos
        self.hintText = hintText
        self.onDone = onDone
        _controller = StateObject(wrappedValue: MultiCameraController(maxPhotos: maxPhotos))
    }

    private var flashIconName: String {
        switch controller.flashMode {
        case .auto: return "bolt.badge.a"
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        @unknown default: return "bolt.badge.a"
        }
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

                Text("\(controller.capturedImages.count)/\(maxPhotos) ảnh")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.16))
                    .clipShape(Capsule())

                Spacer()

                if controller.hasFlash {
                    Button {
                        controller.cycleFlashMode()
                    } label: {
                        Image(systemName: flashIconName)
                            .font(.headline.weight(.semibold))
                            .foregroundColor(controller.flashMode == .on ? .yellow : .white)
                            .frame(width: 40, height: 40)
                            .background(Color.white.opacity(0.16))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Đèn Flash")
                } else {
                    Color.clear.frame(width: 40, height: 40)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)

            // Live viewfinder + tap-to-focus ring + shutter blink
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
            if !controller.capturedImages.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(controller.capturedImages.enumerated()), id: \.offset) { idx, img in
                                ZStack(alignment: .topTrailing) {
                                    Button {
                                        previewImage = img
                                    } label: {
                                        ZStack(alignment: .bottomLeading) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 58, height: 74)
                                                .clipped()
                                                .cornerRadius(9)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 9)
                                                        .stroke(Color.white.opacity(0.45), lineWidth: 1)
                                                )

                                            Text("\(idx + 1)")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Color.black.opacity(0.65))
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
                    .onChange(of: controller.capturedImages.count) { newCount in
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
                    .foregroundColor(.white.opacity(0.7))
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
                            .fill(controller.capturedImages.count >= maxPhotos ? Color.gray : Color.white)
                            .frame(width: 62, height: 62)
                            .scaleEffect(controller.isCapturing ? 0.90 : 1.0)
                    }
                }
                .buttonStyle(.plain)
                .disabled(controller.isCapturing || controller.capturedImages.count >= maxPhotos)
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
                        if !controller.capturedImages.isEmpty {
                            Text("(\(controller.capturedImages.count))")
                        }
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                    .frame(minWidth: 92)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 12)
                    .background(controller.capturedImages.isEmpty ? Color.white.opacity(0.18) : Color.green)
                    .clipShape(Capsule())
                }
                .disabled(controller.capturedImages.isEmpty)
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
