import Foundation
import UIKit
import Vision
import CoreImage

enum LoyaltyBarcodeFormat: String, Codable, CaseIterable, Identifiable {
    case code128 = "CODE128"
    case qr = "QR"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .code128: return "Mã vạch 1D (Barcode)"
        case .qr: return "Mã QR"
        }
    }
}

struct DetectedBarcodeResult {
    let code: String
    let format: LoyaltyBarcodeFormat
}

/// Đọc mã Barcode / QR tích điểm từ ảnh chụp màn hình (Vision native, 0ms offline)
/// và tạo lại ảnh Barcode sắc nét chuẩn máy quét siêu thị (CoreImage CICode128BarcodeGenerator / CIQRCodeGenerator)
final class BarcodeService {
    static let shared = BarcodeService()
    private let ciContext = CIContext()

    private init() {}

    /// Quét đọc mã barcode / QR từ ảnh chụp màn hình khách gửi
    func detectBarcode(in image: UIImage) async -> DetectedBarcodeResult? {
        let normalized = ImageStorageService.shared.normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return nil }

        return await withCheckedContinuation { continuation in
            let request = VNDetectBarcodesRequest { req, _ in
                guard let observations = req.results as? [VNBarcodeObservation], !observations.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                // Ưu tiên mã vạch 1D (Code128 / EAN / Code39 / UPC) trước nếu ảnh có cả barcode lẫn QR phụ
                let preferred = observations.first { obs in
                    obs.symbology != .qr && !(obs.payloadStringValue ?? "").isEmpty
                } ?? observations.first { obs in
                    !(obs.payloadStringValue ?? "").isEmpty
                }

                guard let match = preferred,
                      let payload = match.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !payload.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }

                let fmt: LoyaltyBarcodeFormat = (match.symbology == .qr) ? .qr : .code128
                continuation.resume(returning: DetectedBarcodeResult(code: payload, format: fmt))
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    /// Tạo lại ảnh Barcode hoặc QR sắc nét tuyệt đối (pixel-sharp, nền trắng tinh, có khoảng trắng lề an toàn cho máy quét siêu thị)
    func generateBarcodeImage(code: String, format: LoyaltyBarcodeFormat = .code128) -> UIImage? {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .ascii) ?? trimmed.data(using: .utf8) else {
            return nil
        }

        let filterName = (format == .qr) ? "CIQRCodeGenerator" : "CICode128BarcodeGenerator"
        guard let filter = CIFilter(name: filterName) else { return nil }
        filter.setValue(data, forKey: "inputMessage")

        if format == .qr {
            filter.setValue("M", forKey: "inputCorrectionLevel")
        } else {
            filter.setValue(10.0, forKey: "inputQuietSpace")
        }

        guard let outputImage = filter.outputImage else { return nil }

        // Scale sắc nét không làm mờ vạch (nearest-neighbor via CIImage transform)
        let scaleX: CGFloat = (format == .qr) ? 12.0 : 5.0
        let scaleY: CGFloat = (format == .qr) ? 12.0 : 7.0
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        guard let cgImg = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        let rawBarcode = UIImage(cgImage: cgImg)

        // Vẽ lên nền trắng sạch kèm chữ mã số rõ ràng bên dưới (tiện đối chiếu & tải xuống)
        let padX: CGFloat = 32
        let padTop: CGFloat = 28
        let textAreaHeight: CGFloat = 46
        let canvasW = max(rawBarcode.size.width + padX * 2, 520)
        let barDrawW = canvasW - padX * 2
        let barDrawH = (format == .qr) ? min(barDrawW, 380) : 160
        let canvasH = padTop + barDrawH + textAreaHeight + 18

        let rendererFormat = UIGraphicsImageRendererFormat()
        rendererFormat.scale = 1.0
        rendererFormat.opaque = true

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: canvasW, height: canvasH), format: rendererFormat)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

            // Tắt nội suy mờ để các vạch đen sắc như dao cạo
            ctx.cgContext.interpolationQuality = .none
            let drawRect: CGRect
            if format == .qr {
                let side = min(barDrawW, barDrawH)
                drawRect = CGRect(x: (canvasW - side) / 2, y: padTop, width: side, height: side)
            } else {
                drawRect = CGRect(x: padX, y: padTop, width: barDrawW, height: barDrawH)
            }
            rawBarcode.draw(in: drawRect)

            let attr: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 26, weight: .bold),
                .foregroundColor: UIColor.black
            ]
            let size = (trimmed as NSString).size(withAttributes: attr)
            (trimmed as NSString).draw(
                at: CGPoint(x: (canvasW - size.width) / 2, y: padTop + barDrawH + 14),
                withAttributes: attr
            )
        }
    }
}
