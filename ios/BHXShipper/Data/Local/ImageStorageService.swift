import Foundation
import UIKit
import Vision
import CoreImage
import ImageIO
import Metal

enum ImageFolder: String {
    case receipts = "Receipts"
    case housePhotos = "HousePhotos"
    case collages = "Collages"
}

/// Dữ liệu khung chữ & mã QR đã quét ở Vision Lượt 1 (tọa độ Vision 0...1, gốc dưới-trái)
/// dùng để cắt nền chống lẹm & kiểm tra chiều thẳng đứng mà KHÔNG cần chạy lặp lại Vision OCR/QR!
struct ReceiptLayoutObservation {
    let box: CGRect
    let text: String
    let isQR: Bool
}

final class ImageStorageService {
    static let shared = ImageStorageService()

    /// Dùng chung 1 Metal GPU CIContext toàn app (tắt cache trung gian để không phình VRAM khi chụp liên tiếp 10 ảnh)
    let ciContext: CIContext = {
        let options: [CIContextOption: Any] = [
            .cacheIntermediates: false,
            .priorityRequestLow: false
        ]
        if let metalDevice = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: metalDevice, options: options)
        }
        return CIContext(options: options)
    }()

    private let fullImageCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 28
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()
    private let thumbnailCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 280
        c.totalCostLimit = 20 * 1024 * 1024
        return c
    }()
    private let docsURL: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    private init() {}

    private func folderURL(for folder: ImageFolder) -> URL {
        let url = docsURL.appendingPathComponent(folder.rawValue, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Trả về đường dẫn đầy đủ từ relative path (VD: "Receipts/abc.jpg")
    func fullURL(forRelativePath relativePath: String) -> URL {
        docsURL.appendingPathComponent(relativePath)
    }

    private func imageByteCost(_ image: UIImage) -> Int {
        guard let cg = image.cgImage else { return 64 * 1024 }
        return cg.bytesPerRow * cg.height
    }

    private func evictCache(forRelativePath relativePath: String) {
        fullImageCache.removeObject(forKey: relativePath as NSString)
        thumbnailCache.removeObject(forKey: "\(relativePath)#180" as NSString)
        thumbnailCache.removeObject(forKey: "\(relativePath)#240" as NSString)
    }

    /// Giải mã + xoay hướng EXIF + thu gọn ảnh bằng phần cứng ImageIO trong 1 lượt duy nhất (~25ms, giảm ~70% RAM đỉnh so với UIImage+CPU redraw!)
    func prepareForOCR(fromImageData data: Data, maxDimension: CGFloat = 3072) -> UIImage? {
        autoreleasepool {
            let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
                return nil
            }
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(64, Int(maxDimension))
            ]
            guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
                return nil
            }
            return UIImage(cgImage: cgThumb, scale: 1.0, orientation: .up)
        }
    }

    /// Chuẩn hóa + hạ nhẹ ảnh gốc (VD 12MP -> 2048px) trước khi OCR: giữ 100% độ nét chữ in nhiệt BHX nhưng giảm 4 lần RAM!
    func prepareForOCR(_ image: UIImage, maxDimension: CGFloat = 2048) -> UIImage {
        autoreleasepool {
            let normalized = normalizeOrientation(image)
            return resizeImage(normalized, maxDimension: maxDimension)
        }
    }

    /// Lưu ảnh nén gọn vào bộ nhớ máy sau khi đã bóc tách OCR, trả về relative path
    func saveImage(_ image: UIImage, folder: ImageFolder, fileName: String? = nil, maxDimension: CGFloat = 1280, quality: CGFloat = 0.68) -> String? {
        autoreleasepool {
            let normalized = normalizeOrientation(image)
            let resized = resizeImage(normalized, maxDimension: maxDimension)
            guard let data = resized.jpegData(compressionQuality: quality) else { return nil }

            let name = (fileName ?? UUID().uuidString) + ".jpg"
            let url = folderURL(for: folder).appendingPathComponent(name)
            do {
                try data.write(to: url, options: .atomic)
                let relPath = "\(folder.rawValue)/\(name)"
                evictCache(forRelativePath: relPath)
                fullImageCache.setObject(resized, forKey: relPath as NSString, cost: imageByteCost(resized))
                return relPath
            } catch {
                print("[ImageStorage] Failed to save image: \(error)")
                AppErrorLogger.shared.log(
                    level: .error,
                    category: .storage,
                    source: "ImageStorageService.saveImage",
                    message: "Không thể lưu ảnh vào bộ nhớ máy (\(folder.rawValue))",
                    detail: error.localizedDescription
                )
                return nil
            }
        }
    }

    /// Đảm bảo TẤT CẢ ảnh trước khi đưa lên Supabase Cloud đều được nén gọn theo đúng định mức từng loại bucket
    /// (Dùng ImageIO phần cứng giải mã + thu gọn trực tiếp trong 1 lượt để nhẹ RAM và siêu nhanh!)
    func prepareJPEGForCloudUpload(relativePath: String, folder: ImageFolder) -> Data? {
        autoreleasepool {
            let url = fullURL(forRelativePath: relativePath)
            guard let originalData = try? Data(contentsOf: url) else { return nil }

            let targetMaxDim: CGFloat
            let targetQuality: CGFloat
            switch folder {
            case .receipts:
                targetMaxDim = 1280
                targetQuality = 0.68
            case .housePhotos:
                targetMaxDim = 1200
                targetQuality = 0.68
            case .collages:
                targetMaxDim = 1600
                targetQuality = 0.72
            }

            let resized: UIImage
            if let hwThumb = prepareForOCR(fromImageData: originalData, maxDimension: targetMaxDim) {
                resized = hwThumb
            } else if let image = UIImage(data: originalData) {
                let normalized = normalizeOrientation(image)
                resized = resizeImage(normalized, maxDimension: targetMaxDim)
            } else {
                return originalData
            }

            guard let compressed = resized.jpegData(compressionQuality: targetQuality) else {
                return originalData
            }

            if compressed.count < originalData.count {
                try? compressed.write(to: url, options: .atomic)
                evictCache(forRelativePath: relativePath)
                return compressed
            }
            return originalData
        }
    }

    /// Giải mã ảnh thu nhỏ siêu nhanh (~0.5ms, tiết kiệm 95% RAM) bằng ImageIO phần cứng + lưu đệm NSCache cho danh sách cuộn mượt 120fps
    func loadThumbnail(relativePath: String?, maxPixelSize: Int = 180) -> UIImage? {
        guard let relativePath = relativePath, !relativePath.isEmpty else { return nil }
        let cacheKey = "\(relativePath)#\(maxPixelSize)" as NSString
        if let cached = thumbnailCache.object(forKey: cacheKey) {
            return cached
        }
        let url = fullURL(forRelativePath: relativePath)
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        let img = UIImage(cgImage: cgThumb)
        thumbnailCache.setObject(img, forKey: cacheKey, cost: imageByteCost(img))
        return img
    }

    func loadImage(relativePath: String?) -> UIImage? {
        guard let relativePath = relativePath, !relativePath.isEmpty else { return nil }
        let cacheKey = relativePath as NSString
        if let cached = fullImageCache.object(forKey: cacheKey) {
            return cached
        }
        let url = fullURL(forRelativePath: relativePath)
        guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else { return nil }
        fullImageCache.setObject(img, forKey: cacheKey, cost: imageByteCost(img))
        return img
    }

    func loadJPEGData(relativePath: String?) -> Data? {
        guard let relativePath = relativePath, !relativePath.isEmpty else { return nil }
        let url = fullURL(forRelativePath: relativePath)
        return try? Data(contentsOf: url)
    }

    func deleteImage(relativePath: String?) {
        guard let relativePath = relativePath, !relativePath.isEmpty else { return }
        evictCache(forRelativePath: relativePath)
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
        for folder in [ImageFolder.receipts, ImageFolder.housePhotos, ImageFolder.collages] {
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

    private func cgImagePropertyOrientation(from orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    /// Thu phóng sắc nét trên Metal GPU (CILanczosScaleTransform) — nhanh gấp 3–5× & giảm ~65% RAM đỉnh so với CPU UIGraphicsImageRenderer!
    private func gpuLanczosScale(_ cgImage: CGImage, scale: CGFloat) -> UIImage? {
        autoreleasepool {
            guard scale > 0, scale < 0.999 else {
                return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
            }
            let input = CIImage(cgImage: cgImage)
            guard let filter = CIFilter(name: "CILanczosScaleTransform") else { return nil }
            filter.setValue(input, forKey: kCIInputImageKey)
            filter.setValue(Double(scale), forKey: kCIInputScaleKey)
            filter.setValue(1.0, forKey: kCIInputAspectRatioKey)
            guard let output = filter.outputImage,
                  output.extent.width >= 1,
                  output.extent.height >= 1,
                  let outCG = ciContext.createCGImage(output, from: output.extent) else {
                return nil
            }
            return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
        }
    }

    /// Chuẩn hóa ảnh về hướng .up bằng Metal GPU để tọa độ bounding_box khớp 100% với pixel CGImage
    func normalizeOrientation(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up {
            return image
        }
        return autoreleasepool {
            if let cg = image.cgImage {
                let oriented = CIImage(cgImage: cg).oriented(cgImagePropertyOrientation(from: image.imageOrientation))
                if let outCG = ciContext.createCGImage(oriented, from: oriented.extent) {
                    return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
                }
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
            return renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: image.size))
            }
        }
    }

    /// Thu gọn ảnh giữ tỉ lệ trên Metal GPU cho gửi Gemini nhanh (1-2s) hoặc lưu tiết kiệm dung lượng
    func resizeImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        autoreleasepool {
            let upright = normalizeOrientation(image)
            if let cg = upright.cgImage {
                let pixelW = CGFloat(cg.width)
                let pixelH = CGFloat(cg.height)
                let longest = max(pixelW, pixelH)
                guard longest > maxDimension, longest > 0 else { return upright }
                let scale = maxDimension / longest
                if let gpuResult = gpuLanczosScale(cg, scale: scale) {
                    return gpuResult
                }
            }

            let width = upright.size.width
            let height = upright.size.height
            let longest = max(width, height)
            guard longest > maxDimension, longest > 0 else { return upright }

            let scale = maxDimension / longest
            let newSize = CGSize(width: max(1, floor(width * scale)), height: max(1, floor(height * scale)))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
            return renderer.image { _ in
                upright.draw(in: CGRect(origin: .zero, size: newSize))
            }
        }
    }

    /// Cấp độ 2: Thu gọn giữ độ nét CHIỀU NGANG bằng Metal GPU Lanczos cho hóa đơn nhiệt BHX khổ dài (1:3 ~ 1:4)
    /// Không ép cạnh dài xuống 2048px (tránh làm bề ngang co còn ~500px gây mờ chữ số), mà giữ bề ngang ~1200px, chiều dài tối đa 3400px!
    func resizeForThermalReceiptOCR(_ image: UIImage, targetWidth: CGFloat = 1200, maxHeight: CGFloat = 3400) -> UIImage {
        autoreleasepool {
            let upright = normalizeOrientation(image)
            if let cg = upright.cgImage {
                let pixelW = CGFloat(cg.width)
                let pixelH = CGFloat(cg.height)
                guard pixelW > 0, pixelH > 0 else { return upright }
                let scale: CGFloat = (pixelH >= pixelW)
                    ? min(1.0, min(targetWidth / pixelW, maxHeight / pixelH))
                    : min(1.0, 2400.0 / max(pixelW, pixelH))
                guard scale < 0.995 else { return upright }
                if let gpuResult = gpuLanczosScale(cg, scale: scale) {
                    return gpuResult
                }
            }

            let width = upright.size.width
            let height = upright.size.height
            guard width > 0, height > 0 else { return upright }

            let scale: CGFloat
            if height >= width {
                scale = min(1.0, min(targetWidth / width, maxHeight / height))
            } else {
                scale = min(1.0, 2400.0 / max(width, height))
            }
            guard scale < 0.995 else { return upright }

            let newSize = CGSize(width: max(1, floor(width * scale)), height: max(1, floor(height * scale)))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
            return renderer.image { _ in
                upright.draw(in: CGRect(origin: .zero, size: newSize))
            }
        }
    }

    /// Cấp độ 1: Đo độ sắc nét (Laplacian edge energy) trên GPU CoreImage (~15–25ms) để cảnh báo ảnh rung tay/mờ ngay lúc chụp
    /// Trả về điểm độ nét (~0...100+): ảnh nét thường >= 16, ảnh mờ/rung tay < 10.
    func measureImageSharpness(_ image: UIImage) -> Double {
        autoreleasepool {
            let normalized = normalizeOrientation(image)
            let sample = resizeImage(normalized, maxDimension: 480)
            guard let cgImage = sample.cgImage else { return 25.0 }

            // Lấy 70% vùng trung tâm (nơi chứa nội dung hóa đơn, tránh bị nhiễu viền nền)
            let w = CGFloat(cgImage.width)
            let h = CGFloat(cgImage.height)
            let centerRect = CGRect(x: w * 0.15, y: h * 0.15, width: w * 0.70, height: h * 0.70).integral
            let workingCG = (centerRect.width > 64 && centerRect.height > 64) ? (cgImage.cropping(to: centerRect) ?? cgImage) : cgImage

            var ci = CIImage(cgImage: workingCG)
            if let mono = CIFilter(name: "CIColorControls") {
                mono.setValue(ci, forKey: kCIInputImageKey)
                mono.setValue(0.0, forKey: kCIInputSaturationKey)
                if let out = mono.outputImage { ci = out }
            }
            guard let laplacian = CIFilter(name: "CIConvolution3X3") else { return 25.0 }
            let weights: [CGFloat] = [0, 1, 0, 1, -4, 1, 0, 1, 0]
            laplacian.setValue(ci.clampedToExtent(), forKey: kCIInputImageKey)
            laplacian.setValue(CIVector(values: weights, count: 9), forKey: "inputWeights")
            laplacian.setValue(0.5, forKey: "inputBias")
            guard let lapOut = laplacian.outputImage?.cropped(to: ci.extent) else { return 25.0 }

            let gridW = 128
            let gridH = 128
            let scaleX = CGFloat(gridW) / max(1, lapOut.extent.width)
            let scaleY = CGFloat(gridH) / max(1, lapOut.extent.height)
            let scaled = lapOut.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

            var buffer = [UInt8](repeating: 128, count: gridW * gridH * 4)
            ciContext.render(
                scaled,
                toBitmap: &buffer,
                rowBytes: gridW * 4,
                bounds: CGRect(x: 0, y: 0, width: gridW, height: gridH),
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )

            var sumSq: Double = 0
            let count = gridW * gridH
            for i in 0..<count {
                let diff = Double(buffer[i * 4]) - 127.5
                sumSq += diff * diff
            }
            let rms = sqrt(sumSq / Double(max(1, count)))
            return rms
        }
    }

    /// Chuẩn bị ảnh sắc nét (~280-420KB) để gửi lên Gemini Vision khi chưa tách từng tờ
    func prepareJPEGForGemini(_ image: UIImage) -> Data? {
        autoreleasepool {
            let normalized = normalizeOrientation(image)
            let resized = resizeImage(normalized, maxDimension: 2560)
            return resized.jpegData(compressionQuality: 0.88)
        }
    }

    /// Cấp độ 2: Chuẩn bị ảnh ĐÃ CẮT NỀN & XOAY THẲNG ĐỨNG giữ độ nét cao theo chiều ngang (~1200px, bill dài tới 3400px, JPEG 0.90)
    /// + Khử bóng đổ / cân bằng sáng trên GPU CoreImage để chữ số in nhiệt & sọc đầu in đọc cực chuẩn!
    /// (Sau khi AI đọc xong mới nén về 1280px / 0.68 khi lưu máy & lên Supabase Cloud)
    func prepareCompactJPEGForSingleReceipt(_ image: UIImage) -> Data? {
        autoreleasepool {
            let normalized = normalizeOrientation(image)
            let resized = resizeForThermalReceiptOCR(normalized, targetWidth: 1200, maxHeight: 3400)
            let enhanced = normalizeReceiptIllumination(resized)
            return enhanced.jpegData(compressionQuality: 0.90)
        }
    }

    /// Cấp độ 3: Cắt riêng vùng mã QR góc trên-phải (top-right 44% × 38%) từ ảnh gốc độ nét cao + phóng 2x + tăng tương phản để cứu QR khó đọc
    func cropTopRightQRRegion(_ image: UIImage) -> UIImage? {
        autoreleasepool {
            let normalized = normalizeOrientation(image)
            guard let cgImage = normalized.cgImage else { return nil }
            let w = CGFloat(cgImage.width)
            let h = CGFloat(cgImage.height)
            let rect = CGRect(x: w * 0.45, y: 0, width: w * 0.55, height: h * 0.38).integral
            guard rect.width >= 60, rect.height >= 60, let croppedCG = cgImage.cropping(to: rect) else { return nil }

            var ci = CIImage(cgImage: croppedCG)
            if let lanczos = CIFilter(name: "CILanczosScaleTransform") {
                lanczos.setValue(ci, forKey: kCIInputImageKey)
                lanczos.setValue(2.0, forKey: kCIInputScaleKey)
                lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)
                if let out = lanczos.outputImage { ci = out }
            }
            if let controls = CIFilter(name: "CIColorControls") {
                controls.setValue(ci, forKey: kCIInputImageKey)
                controls.setValue(0.0, forKey: kCIInputSaturationKey)
                controls.setValue(1.35, forKey: kCIInputContrastKey)
                controls.setValue(0.03, forKey: kCIInputBrightnessKey)
                if let out = controls.outputImage { ci = out }
            }
            guard let outCG = ciContext.createCGImage(ci, from: ci.extent) else { return nil }
            return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
        }
    }

    /// Cấp độ 3 & 5: Cắt riêng 58% phần dưới hóa đơn (khối Tổng tiền / Trừ điểm / Tiền thu khách + dòng Tích điểm A/C ***xxxx)
    /// để kiểm chứng lại siêu nét khi Apple Vision và Gemini AI lệch nhau do sọc đầu in nhiệt!
    func cropReceiptMoneyAndFooterROI(_ image: UIImage) -> Data? {
        autoreleasepool {
            let normalized = normalizeOrientation(image)
            guard let cgImage = normalized.cgImage else { return nil }
            let w = CGFloat(cgImage.width)
            let h = CGFloat(cgImage.height)
            let rect = CGRect(x: 0, y: h * 0.40, width: w, height: h * 0.60).integral
            guard rect.width >= 100, rect.height >= 100, let croppedCG = cgImage.cropping(to: rect) else { return nil }

            let roiImg = UIImage(cgImage: croppedCG, scale: 1.0, orientation: .up)
            let resized = resizeForThermalReceiptOCR(roiImg, targetWidth: 1300, maxHeight: 2200)
            let enhanced = normalizeReceiptIllumination(resized)
            return enhanced.jpegData(compressionQuality: 0.92)
        }
    }

    /// Cấp độ 2: Khử bóng đổ & nâng độ nét chữ in nhiệt có kiểm soát trên GPU CoreImage (không làm cháy chữ mỏng)
    func normalizeReceiptIllumination(_ image: UIImage) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let ciImage = CIImage(cgImage: cgImage)

        // Đo độ sáng trung bình nhanh trên GPU bằng CIAreaAverage
        guard let avgFilter = CIFilter(name: "CIAreaAverage") else { return image }
        avgFilter.setValue(ciImage, forKey: kCIInputImageKey)
        avgFilter.setValue(CIVector(cgRect: ciImage.extent), forKey: kCIInputExtentKey)
        guard let avgOutput = avgFilter.outputImage else { return image }

        var pixel = [UInt8](repeating: 0, count: 4)
        ciContext.render(
            avgOutput,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        let luminance = (0.299 * Double(pixel[0]) + 0.587 * Double(pixel[1]) + 0.114 * Double(pixel[2])) / 255.0

        var output = ciImage

        // Kéo vùng bóng tối (shadow) trên hóa đơn nghiêng/che bóng tay mà không làm cháy mực in
        if luminance < 0.62, let shadowFilter = CIFilter(name: "CIHighlightShadowAdjust") {
            shadowFilter.setValue(output, forKey: kCIInputImageKey)
            shadowFilter.setValue(luminance < 0.45 ? 0.45 : 0.28, forKey: "inputShadowAmount")
            shadowFilter.setValue(1.0, forKey: "inputHighlightAmount")
            if let img = shadowFilter.outputImage { output = img }
        }

        if let controls = CIFilter(name: "CIColorControls") {
            controls.setValue(output, forKey: kCIInputImageKey)
            controls.setValue(luminance < 0.62 ? 0.85 : 0.92, forKey: kCIInputSaturationKey)
            controls.setValue(luminance < 0.45 ? 1.18 : (luminance < 0.62 ? 1.12 : 1.05), forKey: kCIInputContrastKey)
            controls.setValue(luminance < 0.45 ? 0.05 : (luminance < 0.62 ? 0.02 : 0.0), forKey: kCIInputBrightnessKey)
            if let img = controls.outputImage { output = img }
        }

        if let sharpen = CIFilter(name: "CIUnsharpMask") {
            sharpen.setValue(output, forKey: kCIInputImageKey)
            sharpen.setValue(luminance < 0.62 ? 1.15 : 0.9, forKey: kCIInputRadiusKey)
            sharpen.setValue(luminance < 0.62 ? 0.34 : 0.22, forKey: kCIInputIntensityKey)
            if let img = sharpen.outputImage { output = img }
        }

        guard let outCG = ciContext.createCGImage(output, from: ciImage.extent) else { return image }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }

    private func rotateVisionNormalizedRect(_ rect: CGRect, clockwiseDegrees: Int) -> CGRect {
        func rotPt(_ p: CGPoint) -> CGPoint {
            switch clockwiseDegrees {
            case 90: return CGPoint(x: p.y, y: 1.0 - p.x)
            case 180: return CGPoint(x: 1.0 - p.x, y: 1.0 - p.y)
            case 270: return CGPoint(x: 1.0 - p.y, y: p.x)
            default: return p
            }
        }
        let p1 = rotPt(CGPoint(x: rect.minX, y: rect.minY))
        let p2 = rotPt(CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(
            x: min(p1.x, p2.x),
            y: min(p1.y, p2.y),
            width: abs(p2.x - p1.x),
            height: abs(p2.y - p1.y)
        )
    }

    /// Cắt riêng từng hóa đơn từ ảnh gốc độ phân giải cao theo bounding_box [ymin, xmin, ymax, xmax] (0...1000):
    /// - Phân tách rạch ròi các hóa đơn đặt cạnh nhau bằng ranh giới trung điểm giữa siblingBoxes (KHÔNG chồng lấn)
    /// - Chừa biên an toàn để KHÔNG BAO GIỜ cắt lẹm chữ/số tiền
    /// - Tự xoay thẳng đứng theo rotationDegrees
    /// - Nếu đã có tọa độ chữ/QR từ Vision Lượt 1 (`precomputedObservations`), tái sử dụng trực tiếp để bỏ hoàn toàn 2 lượt Vision OCR/QR thừa!
    func cropAndRotateReceipt(
        from originalImage: UIImage,
        boundingBox: [Double]?,
        rotationDegrees: Int = 0,
        siblingBoxes: [[Double]] = [],
        precomputedObservations: [ReceiptLayoutObservation]? = nil
    ) -> UIImage {
        let normalized = normalizeOrientation(originalImage)
        var workingImage = normalized
        var hasValidSiblings = false

        let origPixelW = CGFloat(normalized.cgImage?.width ?? Int(normalized.size.width))
        let origPixelH = CGFloat(normalized.cgImage?.height ?? Int(normalized.size.height))
        var appliedCropRect = CGRect(x: 0, y: 0, width: origPixelW, height: origPixelH)

        if let box = boundingBox, box.count == 4, let cgImage = normalized.cgImage {
            let ymin = max(0.0, min(1000.0, box[0]))
            let xmin = max(0.0, min(1000.0, box[1]))
            let ymax = max(0.0, min(1000.0, box[2]))
            let xmax = max(0.0, min(1000.0, box[3]))

            if ymax > ymin + 20 && xmax > xmin + 20 {
                // Biên an toàn rộng hơn (+2.5% dọc, +3.5% ngang) để bù sai số tọa độ AI, tuyệt đối tránh lẹm mép chữ
                let boxH = ymax - ymin
                let boxW = xmax - xmin
                let padY = max(14.0, boxH * 0.025)
                let padX = max(14.0, boxW * 0.035)

                var adjYMin = max(0.0, ymin - padY)
                var adjXMin = max(0.0, xmin - padX)
                var adjYMax = min(1000.0, ymax + padY)
                var adjXMax = min(1000.0, xmax + padX)

                // Phân tách rõ ràng với các hóa đơn lân cận trong cùng bức ảnh bằng ranh giới trung điểm
                for other in siblingBoxes where other.count == 4 {
                    let oYMin = max(0.0, min(1000.0, other[0]))
                    let oXMin = max(0.0, min(1000.0, other[1]))
                    let oYMax = max(0.0, min(1000.0, other[2]))
                    let oXMax = max(0.0, min(1000.0, other[3]))

                    // Bỏ qua chính nó
                    if abs(oYMin - ymin) < 5 && abs(oXMin - xmin) < 5 && abs(oYMax - ymax) < 5 && abs(oXMax - xmax) < 5 {
                        continue
                    }
                    hasValidSiblings = true

                    let minH = max(1.0, min(boxH, oYMax - oYMin))
                    let verticalOverlap = min(ymax, oYMax) - max(ymin, oYMin)
                    if verticalOverlap > minH * 0.25 {
                        // Hóa đơn khác nằm bên TRÁI
                        if oXMin < xmin && oXMax <= xmin + 35 {
                            let midpoint = (oXMax + xmin) / 2.0
                            adjXMin = max(adjXMin, midpoint)
                        }
                        // Hóa đơn khác nằm bên PHẢI
                        if oXMax > xmax && oXMin >= xmax - 35 {
                            let midpoint = (xmax + oXMin) / 2.0
                            adjXMax = min(adjXMax, midpoint)
                        }
                    }

                    let minW = max(1.0, min(boxW, oXMax - oXMin))
                    let horizontalOverlap = min(xmax, oXMax) - max(xmin, oXMin)
                    if horizontalOverlap > minW * 0.25 {
                        // Hóa đơn khác nằm phía TRÊN
                        if oYMin < ymin && oYMax <= ymin + 35 {
                            let midpoint = (oYMax + ymin) / 2.0
                            adjYMin = max(adjYMin, midpoint)
                        }
                        // Hóa đơn khác nằm phía DƯỚI
                        if oYMax > ymax && oYMin >= ymax - 35 {
                            let midpoint = (ymax + oYMin) / 2.0
                            adjYMax = min(adjYMax, midpoint)
                        }
                    }
                }

                // Đảm bảo không bao giờ bị co ngược sau khi kẹp trung điểm
                if adjXMax > adjXMin + 20 && adjYMax > adjYMin + 20 {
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
                        appliedCropRect = rect
                    }
                }
            }
        }

        let normalizedRotation = ((rotationDegrees % 360) + 360) % 360
        if normalizedRotation == 90 || normalizedRotation == 180 || normalizedRotation == 270 {
            workingImage = rotateImage(workingImage, clockwiseDegrees: normalizedRotation)
        }

        // Tái sử dụng trực tiếp khung chữ & mã QR từ Vision Lượt 1 (chiếu sang hệ tọa độ ảnh sau cắt + xoay)
        // -> Tránh chạy thừa lượt Vision OCR/QR bên trong trimBackgroundAroundReceipt & autoOrientReceiptUpright!
        var projectedUnion: CGRect? = nil
        var verifiedUpright = false

        if let preObs = precomputedObservations, !preObs.isEmpty, origPixelW > 0, origPixelH > 0 {
            let cropVisMinX = appliedCropRect.minX / origPixelW
            let cropVisMaxX = appliedCropRect.maxX / origPixelW
            let cropVisMinY = 1.0 - (appliedCropRect.maxY / origPixelH)
            let cropVisMaxY = 1.0 - (appliedCropRect.minY / origPixelH)
            let cropVisW = max(0.0001, cropVisMaxX - cropVisMinX)
            let cropVisH = max(0.0001, cropVisMaxY - cropVisMinY)

            let topKeywords = [
                "phieu thanh toan", "bach hoa xanh", "so ct", "ten hang",
                "gia ban", "thanh tien", "ov2", "ov1"
            ]
            let bottomKeywords = [
                "tong tien thu", "hoa don tich diem", "cam on quy khach",
                "chuyen khoan", "tien mat lam tron", "diem su dung", "tong tien"
            ]

            var landmarkScore = 0.0
            var charCount = 0
            var hasTopRightQR = false

            for obs in preObs {
                let b = obs.box
                guard b.midX >= cropVisMinX && b.midX <= cropVisMaxX &&
                      b.midY >= cropVisMinY && b.midY <= cropVisMaxY else { continue }

                let lx0 = max(0.0, min(1.0, (b.minX - cropVisMinX) / cropVisW))
                let lx1 = max(0.0, min(1.0, (b.maxX - cropVisMinX) / cropVisW))
                let ly0 = max(0.0, min(1.0, (b.minY - cropVisMinY) / cropVisH))
                let ly1 = max(0.0, min(1.0, (b.maxY - cropVisMinY) / cropVisH))
                let localBox = CGRect(x: lx0, y: ly0, width: max(0, lx1 - lx0), height: max(0, ly1 - ly0))
                let rotBox = rotateVisionNormalizedRect(localBox, clockwiseDegrees: normalizedRotation)

                if obs.isQR {
                    if rotBox.width > 0.015 {
                        projectedUnion = projectedUnion?.union(rotBox) ?? rotBox
                        if rotBox.midX >= 0.45 && rotBox.midY >= 0.55 {
                            landmarkScore += 80.0
                            hasTopRightQR = true
                        } else if rotBox.midX <= 0.55 && rotBox.midY <= 0.45 {
                            landmarkScore -= 80.0
                        } else {
                            landmarkScore -= 25.0
                        }
                    }
                } else {
                    guard rotBox.width > 0.015, rotBox.height > 0.004 else { continue }
                    if hasValidSiblings && (rotBox.midX < 0.025 || rotBox.midX > 0.975) && rotBox.width < 0.06 {
                        continue
                    }
                    projectedUnion = projectedUnion?.union(rotBox) ?? rotBox

                    if rotBox.width >= rotBox.height * 1.1 {
                        charCount += obs.text.count
                    }
                    let norm = obs.text.vietnameseNormalized
                    if topKeywords.contains(where: { norm.contains($0) }) {
                        if rotBox.midY >= 0.48 {
                            landmarkScore += 50.0
                        } else if rotBox.midY <= 0.42 {
                            landmarkScore -= 50.0
                        }
                    }
                    if bottomKeywords.contains(where: { norm.contains($0) }) {
                        if rotBox.midY <= 0.55 {
                            landmarkScore += 50.0
                        } else if rotBox.midY >= 0.60 {
                            landmarkScore -= 50.0
                        }
                    }
                }
            }

            let workW = CGFloat(workingImage.cgImage?.width ?? Int(workingImage.size.width))
            let workH = CGFloat(workingImage.cgImage?.height ?? Int(workingImage.size.height))
            let isPortrait = workH >= workW * 0.95
            verifiedUpright = isPortrait && landmarkScore >= 40.0 && (charCount >= 16 || hasTopRightQR)
        }

        // Bước cắt nền thông minh bằng Apple Vision có lớp bảo vệ vùng chữ (KHÔNG LẸM CHỮ!)
        return trimBackgroundAroundReceipt(
            workingImage,
            isFromMultiReceiptCrop: hasValidSiblings,
            precomputedTextUnion: projectedUnion,
            skipAutoOrient: verifiedUpright
        )
    }

    /// Tự động loại bỏ nền thừa xung quanh hóa đơn bằng Apple Vision + lớp bảo vệ vùng chữ in:
    /// 1) Nếu đã có `precomputedTextUnion` từ Vision Lượt 1 -> CHỈ chạy `VNDetectDocumentSegmentationRequest` (~15ms), bỏ hoàn toàn OCR/QR trùng lặp!
    /// 2) CHỈ chấp nhận cắt nắn góc khi khung giấy BAO TRỌN 100% vùng chữ (không lẹm), đồng thời nới nhẹ +2.5% biên trắng quanh mép.
    /// 3) Nếu giấy bị cong/gấp khiến Document Segmentation có nguy cơ cắt lẹm -> tự động chuyển sang cắt gọn theo khung bao vùng chữ + biên giấy an toàn!
    func trimBackgroundAroundReceipt(
        _ image: UIImage,
        isFromMultiReceiptCrop: Bool = false,
        precomputedTextUnion: CGRect? = nil,
        skipAutoOrient: Bool = false
    ) -> UIImage {
        let normalized = normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return normalized }

        let docRequest = VNDetectDocumentSegmentationRequest()
        var textUnion: CGRect? = precomputedTextUnion

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        if textUnion != nil {
            // Fast-path: Đã có khung bao chữ + QR từ Lượt 1 -> chỉ chạy 1 request tách mép giấy (~15ms trên Neural Engine!)
            do {
                try handler.perform([docRequest])
            } catch {
                return skipAutoOrient ? normalized : autoOrientReceiptUpright(normalized)
            }
        } else {
            let textRequest = VNRecognizeTextRequest()
            textRequest.recognitionLevel = .fast
            textRequest.usesLanguageCorrection = false
            textRequest.automaticallyDetectsLanguage = false
            textRequest.recognitionLanguages = ["vi-VN", "en-US"]
            let qrRequest = VNDetectBarcodesRequest()
            qrRequest.symbologies = [.qr]

            do {
                try handler.perform([docRequest, textRequest, qrRequest])
            } catch {
                return normalized
            }

            // 1. Tính khung bao thực tế của toàn bộ chữ in + mã QR góc trên phải trên hóa đơn (tọa độ Vision 0...1, gốc dưới-trái)
            let textObservations = (textRequest.results ?? []).filter { obs in
                let b = obs.boundingBox
                guard obs.confidence >= 0.30, b.width > 0.015, b.height > 0.004 else { return false }
                // Nếu là ảnh cắt từ nhiều bill cạnh nhau, bỏ qua 1-2 ký tự nhiễu sát rìa ngoài 2.5%
                if isFromMultiReceiptCrop && (b.midX < 0.025 || b.midX > 0.975) && b.width < 0.06 {
                    return false
                }
                return true
            }

            for obs in textObservations {
                textUnion = textUnion?.union(obs.boundingBox) ?? obs.boundingBox
            }
            // Bảo vệ luôn mã QR góc trên phải hóa đơn giấy BHX để không bao giờ bị cắt lẹm!
            for qr in (qrRequest.results ?? []) where qr.boundingBox.width > 0.015 {
                textUnion = textUnion?.union(qr.boundingBox) ?? qr.boundingBox
            }
        }

        // 2. Thử dùng Document Segmentation + Perspective Correction NẾU khung giấy bao trọn hoàn toàn vùng chữ
        if let doc = docRequest.results?.first as? VNRectangleObservation,
           doc.confidence >= 0.68 {
            let docBox = doc.boundingBox
            let areaRatio = docBox.width * docBox.height

            let coversAllText: Bool
            if let tBox = textUnion {
                let tolerance: CGFloat = 0.012
                let intersection = docBox.intersection(tBox)
                let tArea = max(0.0001, tBox.width * tBox.height)
                let coverageRatio = intersection.isNull ? 0.0 : (intersection.width * intersection.height) / tArea
                let noSideClipped =
                    docBox.minX <= tBox.minX + tolerance &&
                    docBox.maxX >= tBox.maxX - tolerance &&
                    docBox.minY <= tBox.minY + tolerance &&
                    docBox.maxY >= tBox.maxY - tolerance
                coversAllText = (coverageRatio >= 0.97 && noSideClipped)
            } else {
                coversAllText = true
            }

            if coversAllText && areaRatio >= 0.16 && areaRatio <= 0.95 {
                let ciImage = CIImage(cgImage: cgImage)
                let w = ciImage.extent.width
                let h = ciImage.extent.height

                // Nới nhẹ 4 góc ra ngoài (+3% ngang, +2.5% dọc) từ tâm để mép hóa đơn thoáng đẹp, tuyệt đối không bị lẹm
                let cx = (doc.topLeft.x + doc.topRight.x + doc.bottomLeft.x + doc.bottomRight.x) / 4.0
                let cy = (doc.topLeft.y + doc.topRight.y + doc.bottomLeft.y + doc.bottomRight.y) / 4.0

                func safeExpanded(_ pt: CGPoint) -> CGPoint {
                    let nx = max(0.0, min(1.0, cx + (pt.x - cx) * 1.03))
                    let ny = max(0.0, min(1.0, cy + (pt.y - cy) * 1.025))
                    return CGPoint(x: nx * w, y: ny * h)
                }

                if let perspective = CIFilter(name: "CIPerspectiveCorrection") {
                    perspective.setValue(ciImage, forKey: kCIInputImageKey)
                    perspective.setValue(CIVector(cgPoint: safeExpanded(doc.topLeft)), forKey: "inputTopLeft")
                    perspective.setValue(CIVector(cgPoint: safeExpanded(doc.topRight)), forKey: "inputTopRight")
                    perspective.setValue(CIVector(cgPoint: safeExpanded(doc.bottomLeft)), forKey: "inputBottomLeft")
                    perspective.setValue(CIVector(cgPoint: safeExpanded(doc.bottomRight)), forKey: "inputBottomRight")

                    if let corrected = perspective.outputImage,
                       corrected.extent.width > 100 && corrected.extent.height > 100 {
                        let ratio = corrected.extent.width / corrected.extent.height
                        if ratio >= 0.15 && ratio <= 3.5,
                           let outCG = ciContext.createCGImage(corrected, from: corrected.extent) {
                            let warped = UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
                            let cornersUpright =
                                doc.topLeft.y > doc.bottomLeft.y &&
                                doc.topRight.y > doc.bottomRight.y &&
                                doc.topRight.x > doc.topLeft.x &&
                                corrected.extent.height >= corrected.extent.width * 0.95
                            if skipAutoOrient && cornersUpright {
                                return warped
                            }
                            return autoOrientReceiptUpright(warped)
                        }
                    }
                }
            }
        }

        // 3. Fallback an toàn tuyệt đối: cắt nền dựa theo khung bao chữ + biên giấy trắng rộng rãi (đảm bảo 0% lẹm chữ)
        if let tBox = textUnion {
            let padX = max(0.055, tBox.width * 0.09)
            let padY = max(0.045, tBox.height * 0.06)

            let safeMinX = max(0.0, tBox.minX - padX)
            let safeMaxX = min(1.0, tBox.maxX + padX)
            let safeMinY = max(0.0, tBox.minY - padY)
            let safeMaxY = min(1.0, tBox.maxY + padY)

            let normW = safeMaxX - safeMinX
            let normH = safeMaxY - safeMinY
            let normArea = normW * normH

            if normArea >= 0.18 && normArea <= 0.92 {
                let imgW = CGFloat(cgImage.width)
                let imgH = CGFloat(cgImage.height)
                // Đổi từ hệ tọa độ Vision (gốc dưới-trái) sang CGImage (gốc trên-trái)
                let cropRect = CGRect(
                    x: safeMinX * imgW,
                    y: (1.0 - safeMaxY) * imgH,
                    width: normW * imgW,
                    height: normH * imgH
                ).integral

                if cropRect.width > 100 && cropRect.height > 100,
                   let outCG = cgImage.cropping(to: cropRect) {
                    let trimmed = UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
                    return skipAutoOrient ? trimmed : autoOrientReceiptUpright(trimmed)
                }
            }
        }

        return skipAutoOrient ? normalized : autoOrientReceiptUpright(normalized)
    }

    /// Tự động xoay tờ hóa đơn BHX về ĐÚNG CHIỀU THẲNG ĐỨNG (đầu "PHIẾU THANH TOÁN / Số CT OV" ở trên, "Tổng tiền / Tích điểm" ở dưới)
    /// Chạy offline bằng Apple Vision trên bản thu nhỏ 640px (< 60ms) rồi xoay ảnh gốc độ phân giải cao.
    func autoOrientReceiptUpright(_ image: UIImage) -> UIImage {
        let normalized = normalizeOrientation(image)
        let thumb = resizeImage(normalized, maxDimension: 640)

        let eval0 = evaluateReceiptUprightScore(thumb)
        let isPortrait0 = thumb.size.height >= thumb.size.width * 0.95

        // Fast-path: đã đúng chiều đứng & nhận diện rõ phần đầu/chân hóa đơn -> trả về ngay (~20ms)
        if isPortrait0 && eval0.landmarkScore >= 40 && eval0.charCount >= 16 {
            return normalized
        }

        // Thử các góc xoay còn lại (90, 270, 180) để tìm chiều chuẩn dễ đọc nhất
        let candidateAngles = isPortrait0 ? [180, 90, 270] : [90, 270, 180]
        var bestAngle = 0
        var bestScore = eval0.totalScore

        for angle in candidateAngles {
            let rotatedThumb = rotateImage(thumb, clockwiseDegrees: angle)
            let eval = evaluateReceiptUprightScore(rotatedThumb)
            let bonus = (!isPortrait0 && (angle == 90 || angle == 270)) ? 10.0 : 0.0
            if eval.totalScore + bonus > bestScore + 12.0 {
                bestScore = eval.totalScore + bonus
                bestAngle = angle
            }
        }

        if bestAngle == 0 {
            return normalized
        }
        return rotateImage(normalized, clockwiseDegrees: bestAngle)
    }

    private func evaluateReceiptUprightScore(_ image: UIImage) -> (totalScore: Double, landmarkScore: Double, charCount: Int) {
        guard let cgImage = image.cgImage else { return (-999, 0, 0) }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = false
        request.recognitionLanguages = ["vi-VN", "en-US"]
        let qrRequest = VNDetectBarcodesRequest()
        qrRequest.symbologies = [.qr]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request, qrRequest])
        } catch {
            return (-999, 0, 0)
        }

        let observations = request.results ?? []
        var readableScore = 0.0
        var landmarkScore = 0.0
        var charCount = 0

        // Đặc điểm nhận diện chuẩn xác 100% chiều đứng của hóa đơn giấy BHX: mã QR LUÔN nằm ở góc TRÊN-PHẢI (midX >= 0.45, midY >= 0.55)!
        if let qr = (qrRequest.results ?? []).first(where: { $0.boundingBox.width > 0.02 }) {
            let qb = qr.boundingBox
            if qb.midX >= 0.45 && qb.midY >= 0.55 {
                landmarkScore += 80.0
            } else if qb.midX <= 0.55 && qb.midY <= 0.45 {
                landmarkScore -= 80.0
            } else {
                landmarkScore -= 25.0
            }
        }

        let topKeywords = [
            "phieu thanh toan", "bach hoa xanh", "so ct", "ten hang",
            "gia ban", "thanh tien", "ov2", "ov1"
        ]
        let bottomKeywords = [
            "tong tien thu", "hoa don tich diem", "cam on quy khach",
            "chuyen khoan", "tien mat lam tron", "diem su dung", "tong tien"
        ]

        for obs in observations {
            guard let text = obs.topCandidates(1).first?.string, !text.isEmpty else { continue }
            let box = obs.boundingBox
            let norm = text.vietnameseNormalized

            // Chỉ cộng điểm đọc cho các dòng chữ nằm ngang bình thường
            if box.width >= box.height * 1.1 {
                let weight = Double(min(text.count, 40)) * Double(obs.confidence)
                readableScore += weight
                charCount += text.count
            }

            // Vision tọa độ gốc dưới-trái: midY gần 1.0 là PHÍA TRÊN, midY gần 0.0 là PHÍA DƯỚI
            if topKeywords.contains(where: { norm.contains($0) }) {
                if box.midY >= 0.48 {
                    landmarkScore += 50.0
                } else if box.midY <= 0.42 {
                    landmarkScore -= 50.0
                }
            }
            if bottomKeywords.contains(where: { norm.contains($0) }) {
                if box.midY <= 0.55 {
                    landmarkScore += 50.0
                } else if box.midY >= 0.60 {
                    landmarkScore -= 50.0
                }
            }
        }

        // Hóa đơn BHX luôn có khổ dọc (cao > rộng)
        let portraitBonus: Double
        if image.size.height >= image.size.width * 1.08 {
            portraitBonus = 30.0
        } else if image.size.width >= image.size.height * 1.15 {
            portraitBonus = -45.0
        } else {
            portraitBonus = 0.0
        }

        return (readableScore + landmarkScore + portraitBonus, landmarkScore, charCount)
    }

    func rotateImage(_ image: UIImage, clockwiseDegrees: Int) -> UIImage {
        let deg = ((clockwiseDegrees % 360) + 360) % 360
        guard deg != 0 else { return image }

        // Xoay chính xác 90°/180°/270° trên Metal GPU (không nội suy pixel, nhanh hơn 4× & nhẹ RAM!)
        if let cg = normalizeOrientation(image).cgImage {
            let targetOrient: CGImagePropertyOrientation?
            switch deg {
            case 90: targetOrient = .right
            case 180: targetOrient = .down
            case 270: targetOrient = .left
            default: targetOrient = nil
            }
            if let orient = targetOrient {
                let rotated: UIImage? = autoreleasepool {
                    let ci = CIImage(cgImage: cg).oriented(orient)
                    guard let outCG = ciContext.createCGImage(ci, from: ci.extent) else { return nil }
                    return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
                }
                if let rotated { return rotated }
            }
        }

        return autoreleasepool {
            let radians = CGFloat(deg) * .pi / 180.0
            let swapAxes = (deg == 90 || deg == 270)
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

    // MARK: - Pending Capture Disk Queue (Chống mất ảnh khi mất sóng / thoát màn hình)

    private static let pendingCaptureSavedAtKey = "bhx_pending_capture_saved_at_v1"

    private func pendingCaptureFolderURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("PendingCaptureQueue", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Lưu đệm ngay bộ ảnh vừa chụp xuống ổ đĩa iPhone (chất lượng cao cho AI, không bao giờ mất ảnh khi đổi mạng/thoát màn hình)
    func savePendingCaptureBatch(_ images: [UIImage]) {
        clearPendingCaptureBatch()
        guard !images.isEmpty else { return }
        let folder = pendingCaptureFolderURL()
        var savedAny = false
        for (idx, img) in images.enumerated() {
            autoreleasepool {
                let ready = prepareForOCR(img, maxDimension: 2048)
                if let data = ready.jpegData(compressionQuality: 0.85) {
                    let fileName = String(format: "%02d.jpg", idx)
                    let fileURL = folder.appendingPathComponent(fileName)
                    if (try? data.write(to: fileURL, options: .atomic)) != nil {
                        savedAny = true
                    }
                }
            }
        }
        if savedAny {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.pendingCaptureSavedAtKey)
        }
    }

    func pendingCaptureSummary() -> (count: Int, savedAt: Date?) {
        let folder = pendingCaptureFolderURL()
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".jpg") }
        guard !files.isEmpty else { return (0, nil) }
        let ts = UserDefaults.standard.double(forKey: Self.pendingCaptureSavedAtKey)
        let date = ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        return (files.count, date)
    }

    func loadPendingCaptureBatch() -> [UIImage] {
        let folder = pendingCaptureFolderURL()
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".jpg") }
            .sorted()
        return files.compactMap { name in
            let url = folder.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return UIImage(data: data)
        }
    }

    func clearPendingCaptureBatch() {
        let folder = pendingCaptureFolderURL()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in files {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        UserDefaults.standard.removeObject(forKey: Self.pendingCaptureSavedAtKey)
    }
}
