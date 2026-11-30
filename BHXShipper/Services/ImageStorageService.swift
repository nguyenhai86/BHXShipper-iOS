import Foundation
import UIKit

enum ImageFolder: String {
    case receipts = "Receipts"
    case housePhotos = "HousePhotos"
}

final class ImageStorageService {
    static let shared = ImageStorageService()

    private init() {}

    private func folderURL(for folder: ImageFolder) -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent(folder.rawValue, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Trả về đường dẫn đầy đủ từ relative path (VD: "Receipts/abc.jpg")
    func fullURL(forRelativePath relativePath: String) -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent(relativePath)
    }

    /// Lưu ảnh nén sắc nét ngay lập tức vào bộ nhớ máy, trả về relative path
    func saveImage(_ image: UIImage, folder: ImageFolder, fileName: String? = nil, maxDimension: CGFloat = 1800, quality: CGFloat = 0.80) -> String? {
        let normalized = normalizeOrientation(image)
        let resized = resizeImage(normalized, maxDimension: maxDimension)
        guard let data = resized.jpegData(compressionQuality: quality) else { return nil }

        let name = (fileName ?? UUID().uuidString) + ".jpg"
        let url = folderURL(for: folder).appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            return "\(folder.rawValue)/\(name)"
        } catch {
            print("[ImageStorage] Failed to save image: \(error)")
            return nil
        }
    }

    func loadImage(relativePath: String?) -> UIImage? {
        guard let relativePath = relativePath, !relativePath.isEmpty else { return nil }
        let url = fullURL(forRelativePath: relativePath)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func loadJPEGData(relativePath: String?) -> Data? {
        guard let relativePath = relativePath, !relativePath.isEmpty else { return nil }
        let url = fullURL(forRelativePath: relativePath)
        return try? Data(contentsOf: url)
    }

    func deleteImage(relativePath: String?) {
        guard let relativePath = relativePath, !relativePath.isEmpty else { return }
        let url = fullURL(forRelativePath: relativePath)
        try? FileManager.default.removeItem(at: url)
    }

    func fileSizeBytes(relativePath: String?) -> Int64 {
        guard let relativePath = relativePath, !relativePath.isEmpty else { return 0 }
        let url = fullURL(forRelativePath: relativePath)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return 0 }
        return size.int64Value
    }

    func totalLocalStorageStats() -> (fileCount: Int, totalBytes: Int64) {
        var count = 0
        var bytes: Int64 = 0
        for folder in [ImageFolder.receipts, ImageFolder.housePhotos] {
            let dir = folderURL(for: folder)
            if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
                for file in files {
                    if let vals = try? file.resourceValues(forKeys: [.fileSizeKey]),
                       let sz = vals.fileSize {
                        count += 1
                        bytes += Int64(sz)
                    }
                }
            }
        }
        return (count, bytes)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    /// Chuẩn hóa ảnh về hướng .up để tọa độ bounding_box từ Gemini khớp 100% với pixel CGImage
    func normalizeOrientation(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up {
            return image
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    /// Thu gọn ảnh giữ tỉ lệ cho gửi Gemini nhanh (1-2s) hoặc lưu tiết kiệm dung lượng
    func resizeImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let width = image.size.width
        let height = image.size.height
        let longest = max(width, height)
        guard longest > maxDimension, longest > 0 else { return image }

        let scale = maxDimension / longest
        let newSize = CGSize(width: floor(width * scale), height: floor(height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    /// Chuẩn bị ảnh nén gọn (~150-300KB, vẫn đọc rõ chữ trên 3-4 hóa đơn cùng lúc) để gửi lên Gemini Vision
    func prepareJPEGForGemini(_ image: UIImage) -> Data? {
        let normalized = normalizeOrientation(image)
        let resized = resizeImage(normalized, maxDimension: 1600)
        return resized.jpegData(compressionQuality: 0.78)
    }

    /// Cắt riêng từng hóa đơn từ ảnh gốc độ phân giải cao theo bounding_box [ymin, xmin, ymax, xmax] (0...1000)
    /// và tự xoay thẳng đứng theo rotationDegrees (0, 90, 180, 270 theo chiều kim đồng hồ)
    func cropAndRotateReceipt(
        from originalImage: UIImage,
        boundingBox: [Double]?,
        rotationDegrees: Int = 0
    ) -> UIImage {
        let normalized = normalizeOrientation(originalImage)
        var workingImage = normalized

        if let box = boundingBox, box.count == 4, let cgImage = normalized.cgImage {
            let ymin = max(0.0, min(1000.0, box[0]))
            let xmin = max(0.0, min(1000.0, box[1]))
            let ymax = max(0.0, min(1000.0, box[2]))
            let xmax = max(0.0, min(1000.0, box[3]))

            if ymax > ymin + 20 && xmax > xmin + 20 {
                // Cộng thêm lề an toàn 2% để không bị cắt mất chữ ở mép hóa đơn
                let padY = (ymax - ymin) * 0.025
                let padX = (xmax - xmin) * 0.025

                let adjYMin = max(0.0, ymin - padY)
                let adjXMin = max(0.0, xmin - padX)
                let adjYMax = min(1000.0, ymax + padY)
                let adjXMax = min(1000.0, xmax + padX)

                let imgW = Double(cgImage.width)
                let imgH = Double(cgImage.height)

                let rect = CGRect(
                    x: (adjXMin / 1000.0) * imgW,
                    y: (adjYMin / 1000.0) * imgH,
                    width: ((adjXMax - adjXMin) / 1000.0) * imgW,
                    height: ((adjYMax - adjYMin) / 1000.0) * imgH
                ).integral

                if rect.width > 40 && rect.height > 40,
                   let croppedCG = cgImage.cropping(to: rect) {
                    workingImage = UIImage(cgImage: croppedCG, scale: 1.0, orientation: .up)
                }
            }
        }

        let normalizedRotation = ((rotationDegrees % 360) + 360) % 360
        if normalizedRotation == 90 || normalizedRotation == 180 || normalizedRotation == 270 {
            workingImage = rotateImage(workingImage, clockwiseDegrees: normalizedRotation)
        }
        return workingImage
    }

    func rotateImage(_ image: UIImage, clockwiseDegrees: Int) -> UIImage {
        let radians = CGFloat(clockwiseDegrees) * .pi / 180.0
        let swapAxes = (clockwiseDegrees == 90 || clockwiseDegrees == 270)
        let newSize = swapAxes
            ? CGSize(width: image.size.height, height: image.size.width)
            : image.size

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { ctx in
            ctx.cgContext.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            ctx.cgContext.rotate(by: radians)
            image.draw(in: CGRect(
                x: -image.size.width / 2,
                y: -image.size.height / 2,
                width: image.size.width,
                height: image.size.height
            ))
        }
    }
}
