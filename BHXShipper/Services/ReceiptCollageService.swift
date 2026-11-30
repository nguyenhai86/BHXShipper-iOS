import Foundation
import UIKit

final class ReceiptCollageService {
    static let shared = ReceiptCollageService()

    private init() {}

    /// Ghép gọn gàng các ảnh hóa đơn thành 1 ảnh duy nhất, KHÔNG header thống kê, KHÔNG chữ mã hóa đơn bên dưới,
    /// chỉ đánh số thứ tự rõ nét (1, 2, 3...) trực tiếp ở góc trên mỗi hóa đơn.
    func generateCollage(
        orders: [Order],
        title: String = "",
        subtitle: String? = nil,
        cashierName: String? = nil,
        prefetchedCloudImages: [String: UIImage] = [:]
    ) -> UIImage? {
        guard !orders.isEmpty else { return nil }

        // Sắp xếp theo thời gian giao tăng dần để đánh số 1, 2, 3... theo thứ tự
        let sorted = orders.sorted { $0.deliveryTime < $1.deliveryTime }
        let count = sorted.count

        let columns: Int
        if count == 1 {
            columns = 1
        } else if count <= 4 {
            columns = 2
        } else if count <= 9 {
            columns = 3
        } else {
            columns = 4
        }

        let rows = Int(ceil(Double(count) / Double(columns)))
        let padding: CGFloat = 16
        let spacing: CGFloat = 14
        let cellWidth: CGFloat = columns <= 2 ? 560 : (columns == 3 ? 440 : 360)
        let cellHeight: CGFloat = columns <= 2 ? 760 : (columns == 3 ? 600 : 490)

        let canvasWidth = padding * 2 + CGFloat(columns) * cellWidth + CGFloat(columns - 1) * spacing
        let canvasHeight = padding * 2 + CGFloat(rows) * cellHeight + CGFloat(max(0, rows - 1)) * spacing

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: canvasWidth, height: canvasHeight), format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext

            // Nền trắng sạch
            UIColor.white.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))

            for (idx, order) in sorted.enumerated() {
                let row = idx / columns
                let col = idx % columns
                let x = padding + CGFloat(col) * (cellWidth + spacing)
                let y = padding + CGFloat(row) * (cellHeight + spacing)
                let cellRect = CGRect(x: x, y: y, width: cellWidth, height: cellHeight)

                // Khung ảnh hóa đơn
                let clipPath = UIBezierPath(roundedRect: cellRect, cornerRadius: 12)
                cg.saveGState()
                clipPath.addClip()
                UIColor(red: 0.95, green: 0.95, blue: 0.96, alpha: 1.0).setFill()
                cg.fill(cellRect)

                if let receiptImg = ImageStorageService.shared.loadImage(relativePath: order.localImagePath)
                    ?? prefetchedCloudImages[order.id] {
                    let fitted = aspectFitRect(imageSize: receiptImg.size, in: cellRect)
                    receiptImg.draw(in: fitted)
                } else {
                    let placeholder = "Chưa có ảnh"
                    let phAttr: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                        .foregroundColor: UIColor.darkGray
                    ]
                    let size = (placeholder as NSString).size(withAttributes: phAttr)
                    (placeholder as NSString).draw(
                        at: CGPoint(x: cellRect.midX - size.width / 2, y: cellRect.midY - size.height / 2),
                        withAttributes: phAttr
                    )
                }
                cg.restoreGState()

                // Viền mảnh phân tách giữa các hóa đơn
                UIColor.black.withAlphaComponent(0.12).setStroke()
                clipPath.lineWidth = 2
                clipPath.stroke()

                // Đánh số tròn rõ nét ngay trên hình: 1, 2, 3...
                let numberText = "\(idx + 1)"
                let badgeDiameter: CGFloat = columns <= 2 ? 68 : 58
                let badgeWidth: CGFloat = idx >= 9 ? badgeDiameter + 16 : badgeDiameter
                let badgeRect = CGRect(x: x + 14, y: y + 14, width: badgeWidth, height: badgeDiameter)
                let badgePath = UIBezierPath(roundedRect: badgeRect, cornerRadius: badgeDiameter / 2)

                UIColor(red: 0.90, green: 0.16, blue: 0.16, alpha: 0.95).setFill()
                badgePath.fill()
                UIColor.white.setStroke()
                badgePath.lineWidth = 4
                badgePath.stroke()

                let fontSize: CGFloat = columns <= 2 ? 34 : 28
                let numAttr: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
                    .foregroundColor: UIColor.white
                ]
                let nSize = (numberText as NSString).size(withAttributes: numAttr)
                (numberText as NSString).draw(
                    at: CGPoint(x: badgeRect.midX - nSize.width / 2, y: badgeRect.midY - nSize.height / 2),
                    withAttributes: numAttr
                )
            }
        }
    }

    private func aspectFitRect(imageSize: CGSize, in container: CGRect) -> CGRect {
        guard imageSize.width > 0 && imageSize.height > 0 else { return container }
        let widthRatio = container.width / imageSize.width
        let heightRatio = container.height / imageSize.height
        let scale = min(widthRatio, heightRatio)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: container.midX - w / 2,
            y: container.midY - h / 2,
            width: w,
            height: h
        )
    }
}

/// Helper lưu ảnh xuống Thư viện ảnh iPhone với callback hoàn tất
final class PhotoAlbumSaver: NSObject {
    private var completion: ((Error?) -> Void)?

    func save(_ image: UIImage, completion: @escaping (Error?) -> Void) {
        self.completion = completion
        UIImageWriteToSavedPhotosAlbum(image, self, #selector(saveCompleted(_:didFinishSavingWithError:contextInfo:)), nil)
    }

    @objc private func saveCompleted(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
        completion?(error)
        completion = nil
    }
}
