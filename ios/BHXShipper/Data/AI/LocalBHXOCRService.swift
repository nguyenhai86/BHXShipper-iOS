import Foundation
import UIKit
import Vision
import CoreImage

/// Một tờ hóa đơn đã được Apple Vision Lượt 1 tách khung, cắt sạch nền & xoay đứng (sẵn sàng chạy song song Vision Lượt 2 || Gemini AI!)
struct PreSplitCandidate {
    let croppedImage: UIImage
    let originalImage: UIImage
    let pass1DraftItem: GeminiExtractedItem
    let pass1QROVCode: String?
    let preEncodedGeminiJPEG: Data?

    init(
        croppedImage: UIImage,
        originalImage: UIImage,
        pass1DraftItem: GeminiExtractedItem,
        pass1QROVCode: String?,
        preEncodedGeminiJPEG: Data? = nil
    ) {
        self.croppedImage = croppedImage
        self.originalImage = originalImage
        self.pass1DraftItem = pass1DraftItem
        self.pass1QROVCode = pass1QROVCode
        self.preEncodedGeminiJPEG = preEncodedGeminiJPEG
    }
}

enum VisionFastSplitOutput {
    /// Apple Vision Lượt 1 đã tách sạch >= 1 tờ hóa đơn -> bắn thẳng sang chạy song song (Vision Lượt 2 .accurate || Gemini AI)!
    case croppedCandidates([PreSplitCandidate])
    /// Ảnh chụp màn hình App BHX đã được Apple Vision (.accurate) đọc trọn vẹn 100% -> 0 token Gemini!
    case parsedAppScreenshot(GeminiImageAnalysisResult, originalImage: UIImage)
    /// Ảnh hóa đơn giấy quá mờ/nghiêng chưa tách được khung -> gửi nguyên ảnh cho Gemini AI phân tích
    case passOriginalReceiptToAI(UIImage)
}

/// Một tờ hóa đơn đã được Apple Vision trên iPhone tách sẵn, cắt sạch nền và xoay đúng chiều thẳng đứng
struct PreCroppedReceiptUnit {
    let croppedImage: UIImage
    let originalImage: UIImage
    let offlineFallbackItem: GeminiExtractedItem
    let visionRawText: String
    let qrVerifiedOVCode: String?
}

enum VisionPreSplitOutput {
    /// Apple Vision đã tách sạch được >= 1 hóa đơn giấy riêng biệt (đã cắt nền + xoay đứng) -> gửi song song lên Gemini AI!
    case preCroppedReceipts([PreCroppedReceiptUnit])
    /// Ảnh chụp màn hình App BHX đã được Apple Vision đọc trọn vẹn 100% (kể cả Tên/Địa chỉ xuống nhiều dòng!) -> 0 token Gemini!
    case parsedAppScreenshot(GeminiImageAnalysisResult, originalImage: UIImage)
    /// Ảnh hóa đơn giấy quá mờ/nghiêng chưa tách được mã OV -> gửi nguyên ảnh cho Gemini AI phân tích
    case passOriginalReceiptToAI(UIImage)
}

/// Bộ đọc & tách hóa đơn BHX V4.0 chạy 100% OFFLINE trên Neural Engine iPhone (Apple Vision + CoreImage)
/// - Kiến trúc 2 động cơ song song: Lượt 1 (.fast + QR full-res, tự nâng .accurate khi cần) tách khung & xoay đứng siêu tốc,
///   sau đó Lượt 2 (.accurate + CoreImage khử bóng) chạy SONG SONG 100% cùng Gemini AI để đối soát & phóng đại ROI!
/// - State-Machine Multiline Parser cho ảnh App BHX: đọc TRỌN VẸN 100% Tên khách hàng, Tên người nhận, Địa chỉ, Ghi chú.
final class LocalBHXOCRService {
    static let shared = LocalBHXOCRService()

    private var ciContext: CIContext { ImageStorageService.shared.ciContext }
    private let visionQueue = DispatchQueue(label: "com.bhxshipper.vision.ocr", qos: .userInitiated, attributes: .concurrent)
    private let regexLock = NSLock()
    private var regexCache: [String: NSRegularExpression] = [:]

    private let bhxCustomWords: [String] = [
        "PHIẾU THANH TOÁN", "BÁCH HÓA XANH", "Số CT", "OV", "NV",
        "Tổng tiền", "Tổng tiền thu khách hàng", "Tiền mặt làm tròn",
        "Chuyển khoản", "Điểm sử dụng", "Phí giao hàng", "Quà tặng",
        "Khung dài 4h", "Khung ngắn 30 phút", "Tiết kiệm 24h", "Siêu tốc",
        "Hóa đơn tích điểm", "SOOL", "Mã OV", "Nhận tại siêu thị",
        "Tên khách hàng", "Số điện thoại", "Tên người nhận", "Số điện thoại người nhận",
        "Tổng tiền phải thu", "Mốc giao", "Bắt đầu giao", "Quản lý đơn hàng",
        "NV giao hàng", "Chat với khách", "Khoảng cách", "Dự kiến thưởng"
    ]

    private init() {}

    private struct RecognizedLine {
        let text: String
        let box: CGRect // Vision coordinates (0...1, bottom-left origin)
    }

    private struct DetectedQRCode {
        let payload: String
        let box: CGRect // Vision coordinates (0...1, bottom-left origin)
    }

    private func buildLayoutObservations(obsLines: [RecognizedLine], qrCodes: [DetectedQRCode]) -> [ReceiptLayoutObservation] {
        var out: [ReceiptLayoutObservation] = []
        out.reserveCapacity(obsLines.count + qrCodes.count)
        for line in obsLines {
            out.append(ReceiptLayoutObservation(box: line.box, text: line.text, isQR: false))
        }
        for qr in qrCodes {
            out.append(ReceiptLayoutObservation(box: qr.box, text: qr.payload, isQR: true))
        }
        return out
    }

    // MARK: - 1A. Fast Pass 1 Pre-Splitter (Streaming Pipeline: .fast -> auto-escalate .accurate, Pass 2 chạy song song Gemini!)

    func preSplitStage1Fast(
        _ image: UIImage,
        liveHintOV: String? = nil,
        preEncodeGeminiJPEG: Bool = false
    ) async -> VisionFastSplitOutput {
        await Task.detached(priority: .userInitiated) { () -> VisionFastSplitOutput in
            let normalized = ImageStorageService.shared.normalizeOrientation(image)
            guard let cgImage = normalized.cgImage else {
                return .passOriginalReceiptToAI(normalized)
            }

            let sanitizedLiveOV: String? = {
                guard let raw = liveHintOV else { return nil }
                let norm = raw.normalizedOVCode
                return norm.isValidBHXInvoiceCode ? norm : nil
            }()

            // Lượt 1 siêu tốc: .fast tìm khung/góc xoay + VNDetectBarcodesRequest full-res giải mã QR cùng lúc!
            async let fastObsTask = self.recognizeLinesWithBoxes(cgImage: cgImage, accurate: false)
            async let qrTask = self.detectAllQRCodes(cgImage: cgImage)
            var obsLines = await fastObsTask
            let qrCodes = await qrTask
            let hasPaperQR = !qrCodes.isEmpty

            let rawFull = obsLines.map { $0.text }.joined(separator: "\n")
            let normFull = rawFull.vietnameseNormalized
            let looksLikeThermalPaper = self.looksLikePaperReceipt(normFull: normFull)

            // Nếu có dấu hiệu App BHX hoặc không có QR/chữ bill giấy -> nâng cấp ngay sang `.accurate` trên ảnh gốc kỹ thuật số!
            if self.detectIsBHXAppScreenshot(normFull: normFull, hasPaperQR: hasPaperQR) || (!hasPaperQR && !looksLikeThermalPaper) {
                let crispObs = await self.recognizeLinesWithBoxes(cgImage: cgImage, accurate: true)
                let effectiveObs = crispObs.isEmpty ? obsLines : crispObs
                let mergedRows = self.mergeObservationsIntoLogicalRows(effectiveObs)
                let crispNorm = mergedRows.joined(separator: "\n").vietnameseNormalized

                if self.detectIsBHXAppScreenshot(normFull: normFull, hasPaperQR: hasPaperQR) ||
                    self.detectIsBHXAppScreenshot(normFull: crispNorm, hasPaperQR: hasPaperQR) {
                    let items = self.parseAppScreenshotLines(mergedRows)
                    if !items.isEmpty {
                        let res = GeminiImageAnalysisResult(sourceType: .appScreenshot, items: items)
                        return .parsedAppScreenshot(res, originalImage: normalized)
                    }
                    return .passOriginalReceiptToAI(normalized)
                }
                // Không phải ảnh App -> tái sử dụng kết quả `.accurate` vừa đọc luôn cho bước tách khung bill giấy!
                obsLines = effectiveObs
            }

            var parsedItems = self.parseMultiPaperReceipts(obsLines, qrCodes: qrCodes, allowQRAnchoredDrafts: true)
            var validItems = parsedItems.filter {
                $0.invoiceCode?.isValidBHXInvoiceCode == true || ((hasPaperQR || sanitizedLiveOV != nil) && $0.boundingBox != nil)
            }

            // Cơ chế an toàn: nếu Lượt 1 `.fast` chưa bắt được khung hợp lệ (bill mờ/tối/nhăn) -> tự nâng Lượt 1 lên CoreImage + `.accurate`!
            if validItems.isEmpty {
                let enhancedCG = self.enhanceThermalReceiptForOCR(cgImage) ?? cgImage
                let accurateObs = await self.recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
                if !accurateObs.isEmpty {
                    obsLines = accurateObs
                    parsedItems = self.parseMultiPaperReceipts(obsLines, qrCodes: qrCodes, allowQRAnchoredDrafts: true)
                    validItems = parsedItems.filter {
                        $0.invoiceCode?.isValidBHXInvoiceCode == true || ((hasPaperQR || sanitizedLiveOV != nil) && $0.boundingBox != nil)
                    }
                }
            }

            guard !validItems.isEmpty else {
                return .passOriginalReceiptToAI(normalized)
            }

            let allBoxes = validItems.compactMap { $0.boundingBox }.filter { $0.count == 4 }
            let sanitizedQRs: [(ov: String, box: CGRect)] = qrCodes.compactMap { qr in
                guard let ov = self.extractSanitizedOVCode(from: qr.payload), ov.isValidBHXInvoiceCode else { return nil }
                return (ov, qr.box)
            }
            let layoutObservations = self.buildLayoutObservations(obsLines: obsLines, qrCodes: qrCodes)

            var candidates: [PreSplitCandidate] = []
            candidates.reserveCapacity(validItems.count)

            for item in validItems {
                let cropped: UIImage = autoreleasepool {
                    ImageStorageService.shared.cropAndRotateReceipt(
                        from: normalized,
                        boundingBox: item.boundingBox,
                        rotationDegrees: item.rotationDegrees ?? 0,
                        siblingBoxes: allBoxes,
                        precomputedObservations: layoutObservations
                    )
                }

                // Khớp mã QR chuẩn 100% từ Lượt 1 (hoặc kế thừa ngay mã OV Live từ Camera ISP ở 0ms!) cho đúng tờ hóa đơn này
                let matchedQROV: String? = {
                    if let bbox = item.boundingBox, bbox.count == 4 {
                        let yMin = bbox[0], xMin = bbox[1], yMax = bbox[2], xMax = bbox[3]
                        if let inside = sanitizedQRs.first(where: { entry in
                            let cx = Double(entry.box.midX) * 1000.0
                            let cy = Double(1.0 - entry.box.midY) * 1000.0
                            return cx >= xMin - 28 && cx <= xMax + 28 && cy >= yMin - 28 && cy <= yMax + 28
                        }) {
                            return inside.ov
                        }
                    }
                    if let inv = item.invoiceCode, inv.isValidBHXInvoiceCode,
                       let exact = sanitizedQRs.first(where: { $0.ov == inv }) {
                        return exact.ov
                    }
                    if validItems.count == 1, sanitizedQRs.count == 1 {
                        return sanitizedQRs[0].ov
                    }
                    if validItems.count == 1, let liveOV = sanitizedLiveOV {
                        return liveOV
                    }
                    return nil
                }()

                // Zero-Wait: Nếu đang quét ngầm trong Camera, khử bóng + nén sẵn luôn bản JPEG (~150KB) để khi bấm Xong bắn thẳng lên Gemini ở 0ms!
                let preJPEG: Data? = (preEncodeGeminiJPEG && !Task.isCancelled)
                    ? ImageStorageService.shared.prepareCompactJPEGForSingleReceipt(cropped)
                    : nil

                candidates.append(PreSplitCandidate(
                    croppedImage: cropped,
                    originalImage: normalized,
                    pass1DraftItem: item,
                    pass1QROVCode: matchedQROV,
                    preEncodedGeminiJPEG: preJPEG
                ))
            }

            return .croppedCandidates(candidates)
        }.value
    }

    // MARK: - 1B. Legacy Stage 1 On-Device Pre-Splitter (Compatibility Wrapper)

    func preSplitImageForParallelAI(_ image: UIImage) async -> VisionPreSplitOutput {
        await Task.detached(priority: .userInitiated) { () -> VisionPreSplitOutput in
            let normalized = ImageStorageService.shared.normalizeOrientation(image)
            guard let cgImage = normalized.cgImage else {
                return VisionPreSplitOutput.passOriginalReceiptToAI(normalized)
            }

            let enhancedCG = self.enhanceThermalReceiptForOCR(cgImage) ?? cgImage
            // Quét song song: OCR chữ + Phát hiện mã QR (đặc điểm nhận diện bắt buộc của hóa đơn giấy BHX!)
            async let obsTask = self.recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
            async let qrTask = self.detectAllQRCodes(cgImage: cgImage)
            let obsLines = await obsTask
            let qrCodes = await qrTask
            let hasPaperQR = !qrCodes.isEmpty

            let rawFull = obsLines.map { $0.text }.joined(separator: "\n")
            let normFull = rawFull.vietnameseNormalized
            let looksLikeThermalPaper = self.looksLikePaperReceipt(normFull: normFull)

            // Ảnh App BHX KHÔNG có mã QR góc phải; nếu không thấy mã QR (hoặc đã có dấu hiệu App BHX) -> đọc lại trên ảnh gốc kỹ thuật số!
            if self.detectIsBHXAppScreenshot(normFull: normFull, hasPaperQR: hasPaperQR) || (!hasPaperQR && !looksLikeThermalPaper) {
                let crispObs = await self.recognizeLinesWithBoxes(cgImage: cgImage, accurate: true)
                let effectiveObs = crispObs.isEmpty ? obsLines : crispObs
                let mergedRows = self.mergeObservationsIntoLogicalRows(effectiveObs)
                let crispNorm = mergedRows.joined(separator: "\n").vietnameseNormalized

                if self.detectIsBHXAppScreenshot(normFull: normFull, hasPaperQR: hasPaperQR) ||
                    self.detectIsBHXAppScreenshot(normFull: crispNorm, hasPaperQR: hasPaperQR) {
                    let items = self.parseAppScreenshotLines(mergedRows)
                    if !items.isEmpty {
                        let res = GeminiImageAnalysisResult(sourceType: .appScreenshot, items: items)
                        return VisionPreSplitOutput.parsedAppScreenshot(res, originalImage: normalized)
                    }
                    // Ảnh App BHX bị cắt lạ khiến Vision offline chưa tách được thẻ -> đẩy ảnh gốc lên Gemini AI đọc thay vì trả 0 đơn!
                    return VisionPreSplitOutput.passOriginalReceiptToAI(normalized)
                }
            }

            guard !obsLines.isEmpty else {
                return VisionPreSplitOutput.passOriginalReceiptToAI(normalized)
            }

            let parsedItems = self.parseMultiPaperReceipts(obsLines, qrCodes: qrCodes, allowQRAnchoredDrafts: true)
            let validItems = parsedItems.filter {
                $0.invoiceCode?.isValidBHXInvoiceCode == true || (hasPaperQR && $0.boundingBox != nil)
            }
            guard !validItems.isEmpty else {
                return VisionPreSplitOutput.passOriginalReceiptToAI(normalized)
            }

            let allBoxes = validItems.compactMap { $0.boundingBox }.filter { $0.count == 4 }
            let layoutObservations = self.buildLayoutObservations(obsLines: obsLines, qrCodes: qrCodes)
            let maxCropConcurrency = 2

            let units: [PreCroppedReceiptUnit] = await withTaskGroup(of: (Int, PreCroppedReceiptUnit).self) { group in
                var nextIdx = 0
                func enqueueCrop(_ idx: Int) {
                    let item = validItems[idx]
                    group.addTask(priority: .userInitiated) {
                        let cropped: UIImage = autoreleasepool {
                            ImageStorageService.shared.cropAndRotateReceipt(
                                from: normalized,
                                boundingBox: item.boundingBox,
                                rotationDegrees: item.rotationDegrees ?? 0,
                                siblingBoxes: allBoxes,
                                precomputedObservations: layoutObservations
                            )
                        }
                        let (refinedOffline, rawVisionText, qrOV) = await self.parseSingleUprightReceiptWithText(cropped)
                        // Nếu ảnh cắt nhỏ chưa quét ra QR nhưng ảnh gốc trước khi cắt đã có QR khớp mã OV -> kế thừa luôn!
                        let fallbackQROV: String? = qrCodes
                            .compactMap { self.extractSanitizedOVCode(from: $0.payload) }
                            .first(where: { $0.isValidBHXInvoiceCode && $0 == (refinedOffline?.invoiceCode ?? item.invoiceCode) })
                        return (idx, PreCroppedReceiptUnit(
                            croppedImage: cropped,
                            originalImage: normalized,
                            offlineFallbackItem: refinedOffline ?? item,
                            visionRawText: rawVisionText,
                            qrVerifiedOVCode: qrOV ?? fallbackQROV
                        ))
                    }
                }

                let initial = min(maxCropConcurrency, validItems.count)
                while nextIdx < initial {
                    enqueueCrop(nextIdx)
                    nextIdx += 1
                }

                var indexed: [(Int, PreCroppedReceiptUnit)] = []
                for await pair in group {
                    indexed.append(pair)
                    if !Task.isCancelled && nextIdx < validItems.count {
                        enqueueCrop(nextIdx)
                        nextIdx += 1
                    }
                }
                return indexed.sorted { $0.0 < $1.0 }.map { $0.1 }
            }

            return VisionPreSplitOutput.preCroppedReceipts(units)
        }.value
    }

    // MARK: - 2. Full Offline Analysis (0 token)

    func analyzeImage(_ image: UIImage) async -> GeminiImageAnalysisResult? {
        await Task.detached(priority: .userInitiated) { () -> GeminiImageAnalysisResult? in
            let normalized = ImageStorageService.shared.normalizeOrientation(image)
            guard let cgImage = normalized.cgImage else { return nil }

            let enhancedCG = self.enhanceThermalReceiptForOCR(cgImage) ?? cgImage
            async let obsTask = self.recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
            async let qrTask = self.detectAllQRCodes(cgImage: cgImage)
            let obsLines = await obsTask
            let qrCodes = await qrTask
            let hasPaperQR = !qrCodes.isEmpty

            let mergedRows = self.mergeObservationsIntoLogicalRows(obsLines)
            let normFull = mergedRows.joined(separator: "\n").vietnameseNormalized
            let looksLikeThermalPaper = self.looksLikePaperReceipt(normFull: normFull)

            if self.detectIsBHXAppScreenshot(normFull: normFull, hasPaperQR: hasPaperQR) || (!hasPaperQR && !looksLikeThermalPaper) {
                let crispObs = await self.recognizeLinesWithBoxes(cgImage: cgImage, accurate: true)
                let crispRows = self.mergeObservationsIntoLogicalRows(crispObs.isEmpty ? obsLines : crispObs)
                let crispNorm = crispRows.joined(separator: "\n").vietnameseNormalized
                if self.detectIsBHXAppScreenshot(normFull: normFull, hasPaperQR: hasPaperQR) ||
                    self.detectIsBHXAppScreenshot(normFull: crispNorm, hasPaperQR: hasPaperQR) {
                    let items = self.parseAppScreenshotLines(crispRows)
                    guard !items.isEmpty else { return nil }
                    return GeminiImageAnalysisResult(sourceType: .appScreenshot, items: items)
                }
            }

            guard !obsLines.isEmpty else { return nil }
            let items = self.parseMultiPaperReceipts(obsLines, qrCodes: qrCodes, allowQRAnchoredDrafts: false)
            guard !items.isEmpty else { return nil }
            return GeminiImageAnalysisResult(sourceType: .receiptPhoto, items: items)
        }.value
    }

    func parseSingleUprightReceipt(_ uprightCroppedImage: UIImage) async -> GeminiExtractedItem? {
        await parseSingleUprightReceiptWithText(uprightCroppedImage).0
    }

    /// Vision Lượt 2: LUÔN chạy 100% `.accurate` + khử bóng CoreImage trên tờ đã cắt thẳng để đối soát với Gemini!
    /// Nếu Lượt 1 đã khóa được mã QR OV 17 ký tự hợp lệ -> kế thừa luôn, bỏ qua quét QR 3 tầng trùng lặp (~200ms/đơn)!
    func parseSingleUprightReceiptWithText(
        _ uprightCroppedImage: UIImage,
        knownQROVCode: String? = nil
    ) async -> (GeminiExtractedItem?, String, String?) {
        guard let cgImage = uprightCroppedImage.cgImage else { return (nil, "", knownQROVCode) }
        let enhancedCG = enhanceThermalReceiptForOCR(cgImage) ?? cgImage
        let validKnownQR = (knownQROVCode?.isValidBHXInvoiceCode == true) ? knownQROVCode : nil

        let obsLines: [RecognizedLine]
        let qrOV: String?
        if let lockedQR = validKnownQR {
            obsLines = await recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
            qrOV = lockedQR
        } else {
            async let obsTask = recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
            async let qrTask = detectOVCodeFromBarcodesMultiPass(image: uprightCroppedImage)
            obsLines = await obsTask
            qrOV = await qrTask
        }

        guard !obsLines.isEmpty || qrOV != nil else { return (nil, "", nil) }
        let logicalRows = mergeObservationsIntoLogicalRows(obsLines)
        var rawText = logicalRows.joined(separator: "\n")
        if let verifiedQR = qrOV {
            rawText += "\n[QR_VERIFIED_OV: \(verifiedQR)]"
        }
        return (parsePaperReceiptLines(logicalRows, boundingBox: nil, qrOVCode: qrOV), rawText, qrOV)
    }

    /// Phát hiện toàn bộ mã QR trong ảnh (đặc điểm đặc trưng góc trên phải của MỌI hóa đơn giấy BHX)
    private func detectAllQRCodes(cgImage: CGImage) async -> [DetectedQRCode] {
        await withCheckedContinuation { continuation in
            visionQueue.async {
                let mapped: [DetectedQRCode] = autoreleasepool {
                    let request = VNDetectBarcodesRequest()
                    request.symbologies = [.qr]
                    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                    do {
                        try handler.perform([request])
                    } catch {
                        AppErrorLogger.shared.log(
                            level: .warn,
                            category: .ocr,
                            source: "LocalBHXOCRService.detectAllQRCodes",
                            message: "Apple Vision quét mã QR lỗi",
                            detail: error.localizedDescription
                        )
                        return []
                    }
                    guard let results = request.results else { return [] }
                    return results.compactMap { obs in
                        guard obs.confidence >= 0.5,
                              obs.boundingBox.width > 0.015,
                              obs.boundingBox.height > 0.015,
                              let payload = obs.payloadStringValue,
                              !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            return nil
                        }
                        return DetectedQRCode(
                            payload: payload,
                            box: obs.boundingBox
                        )
                    }
                }
                continuation.resume(returning: mapped)
            }
        }
    }

    /// Cấp độ 3: Giải mã QR đa tầng (3 lượt) để đạt tỷ lệ nhận diện ~99.9% mã OV chuẩn 100%:
    /// - Lượt 1: Apple Vision VNDetectBarcodesRequest trên toàn tờ hóa đơn đã cắt
    /// - Lượt 2: Cắt riêng góc trên-phải (top-right 55%×38%) + phóng 2x Lanczos + tăng tương phản -> quét Vision lại
    /// - Lượt 3: Fallback CIDetectorTypeQRCode (High Accuracy) trên vùng QR góc trên-phải đã phóng nét
    func detectOVCodeFromBarcodesMultiPass(image: UIImage) async -> String? {
        await withCheckedContinuation { continuation in
            visionQueue.async {
                let foundOV: String? = autoreleasepool {
                    func scanVision(_ cg: CGImage, symbologies: [VNBarcodeSymbology]) -> String? {
                        let request = VNDetectBarcodesRequest()
                        request.symbologies = symbologies
                        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                        try? handler.perform([request])
                        for obs in (request.results ?? []) {
                            if let payload = obs.payloadStringValue,
                               let ov = self.extractSanitizedOVCode(from: payload),
                               ov.isValidBHXInvoiceCode {
                                return ov
                            }
                        }
                        return nil
                    }

                    // Lượt 1: Toàn tờ hóa đơn
                    if let cg = image.cgImage, let ov1 = scanVision(cg, symbologies: [.qr, .code128]) {
                        return ov1
                    }

                    // Lượt 2 & 3: Phóng đại 2x vùng góc trên-phải (vị trí cố định của mã QR trên mọi hóa đơn BHX)
                    if let qrCrop = ImageStorageService.shared.cropTopRightQRRegion(image),
                       let cropCG = qrCrop.cgImage {
                        if let ov2 = scanVision(cropCG, symbologies: [.qr]) {
                            return ov2
                        }
                        if let detector = CIDetector(
                            ofType: CIDetectorTypeQRCode,
                            context: self.ciContext,
                            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
                        ) {
                            let ciImg = CIImage(cgImage: cropCG)
                            for feature in detector.features(in: ciImg) {
                                if let qrFeature = feature as? CIQRCodeFeature,
                                   let payload = qrFeature.messageString,
                                   let ov3 = self.extractSanitizedOVCode(from: payload),
                                   ov3.isValidBHXInvoiceCode {
                                    return ov3
                                }
                            }
                        }
                    }
                    return nil
                }
                continuation.resume(returning: foundOV)
            }
        }
    }

    private func looksLikePaperReceipt(normFull: String) -> Bool {
        normFull.contains("phieu thanh toan") ||
        normFull.contains("hoa don tich diem") ||
        normFull.contains("tien mat lam tron") ||
        normFull.contains("tong tien thu khach")
    }

    private func detectIsBHXAppScreenshot(normFull: String, hasPaperQR: Bool = false) -> Bool {
        // Nếu rõ ràng là phiếu thanh toán giấy in nhiệt -> không phải ảnh App BHX
        if normFull.contains("phieu thanh toan") || normFull.contains("hoa don tich diem") {
            return false
        }
        // Đặc điểm bắt buộc của đơn giấy BHX là có mã QR góc trên phải -> ảnh App BHX KHÔNG có mã QR!
        // Khi có mã QR thật, chỉ coi là App BHX nếu đồng thời chứa dấu hiệu độc quyền tuyệt đối của App BHX
        // Khi có mã QR thật (chỉ nhận QR giải mã được payload): vẫn ưu tiên App BHX nếu chứa rõ dấu hiệu giao diện App BHX!
        if hasPaperQR {
            let exclusiveApp =
                normFull.contains("_sool_") ||
                normFull.contains("bat dau giao") ||
                normFull.contains("chat voi khach") ||
                normFull.contains("quan ly don hang") ||
                normFull.contains("tim kiem theo ma don hang") ||
                (normFull.contains("ten khach hang") && normFull.contains("so dien thoai"))
            return exclusiveApp
        }

        if normFull.contains("bat dau giao") ||
            normFull.contains("quan ly don hang") ||
            normFull.contains("tim kiem theo ma don hang") ||
            normFull.contains("phien ban 1.") ||
            normFull.contains("ma ov") ||
            normFull.contains("_sool_") ||
            normFull.contains("sool_") ||
            normFull.contains("_sool") ||
            normFull.contains("chat voi khach") ||
            normFull.contains("xem chi duong") ||
            normFull.contains("tong tien phai thu") ||
            normFull.contains("ten nguoi nhan") ||
            normFull.contains("so dien thoai nguoi nhan") ||
            normFull.contains("nv giao hang") ||
            normFull.contains("du kien thuong") ||
            normFull.contains("nhan vien soan hang") ||
            normFull.contains("dung pmbh") {
            return true
        }
        if normFull.contains("ten khach hang") &&
            (normFull.contains("so dien thoai") ||
             normFull.contains("dia chi") ||
             normFull.contains("ghi chu") ||
             normFull.contains("moc giao") ||
             normFull.contains("trang thai") ||
             normFull.contains("khoang cach") ||
             normFull.contains("hom nay") ||
             normFull.contains("ngay mai") ||
             containsDeliveryCodeHeader(normFull)) {
            return true
        }
        if normFull.contains("dia chi") &&
            (normFull.contains("so dien thoai") ||
             normFull.contains("ghi chu") ||
             normFull.contains("nhan tai sieu thi") ||
             containsDeliveryCodeHeader(normFull)) {
            return true
        }
        // Không có QR giấy + có >= 2 mã ĐGH đầu thẻ (11-18 chữ số, VD 127491702738 hoặc 1345137659898740) + từ khóa App BHX!
        let delHeaders = allMatches(pattern: #"\b([1-9]\d{10,17})\b"#, in: normFull)
        if delHeaders.count >= 2 &&
            (normFull.contains("hom nay") ||
             normFull.contains("ngay mai") ||
             normFull.contains("truoc ") ||
             normFull.contains("ten khach") ||
             normFull.contains("dia chi") ||
             normFull.contains("so dien thoai") ||
             normFull.contains("giao")) {
            return true
        }
        // Không có QR giấy + không có từ khóa hóa đơn giấy + có thẻ tiêu đề giờ giao + tên/địa chỉ/ghi chú
        if (normFull.contains("hom nay ") || normFull.contains("ngay mai ")) &&
            (normFull.contains("ten khach") || normFull.contains("dia chi") || normFull.contains("ghi chu")) {
            return true
        }
        return false
    }

    private func containsDeliveryCodeHeader(_ text: String) -> Bool {
        let upper = text.uppercased()
        if upper.contains("SOOL") || text.vietnameseNormalized.contains("ma ov") {
            return false
        }
        // Hỗ trợ cả mã ĐGH 12 số cũ (127491702738) lẫn mã ĐGH 16 số mới trên App BHX v1.0.4 (1345137659898740), tránh nhầm SĐT 0xxxxxxxxx
        if firstMatch(pattern: #"\b[1-9]\d{10,17}\b"#, in: upper) != nil {
            return true
        }
        let compactDigits = upper.replacingOccurrences(of: " ", with: "")
        return firstMatch(pattern: #"(?<!\d)[1-9]\d{11,17}(?!\d)"#, in: compactDigits) != nil
    }

    // MARK: - 3. CoreImage Thermal Pre-Enhancement

    private func enhanceThermalReceiptForOCR(_ cgImage: CGImage) -> CGImage? {
        let input = CIImage(cgImage: cgImage)
        var output = input

        if let colorControls = CIFilter(name: "CIColorControls") {
            colorControls.setValue(output, forKey: kCIInputImageKey)
            colorControls.setValue(0.0, forKey: kCIInputSaturationKey)
            colorControls.setValue(1.42, forKey: kCIInputContrastKey)
            colorControls.setValue(0.04, forKey: kCIInputBrightnessKey)
            if let img = colorControls.outputImage { output = img }
        }
        if let sharpen = CIFilter(name: "CIUnsharpMask") {
            sharpen.setValue(output, forKey: kCIInputImageKey)
            sharpen.setValue(1.8, forKey: kCIInputRadiusKey)
            sharpen.setValue(0.7, forKey: kCIInputIntensityKey)
            if let img = sharpen.outputImage { output = img }
        }
        return ciContext.createCGImage(output, from: output.extent)
    }

    // MARK: - 4. Apple Vision Text Recognition & 2D Row Reconstruction

    private func recognizeLinesWithBoxes(cgImage: CGImage, accurate: Bool) async -> [RecognizedLine] {
        await withCheckedContinuation { continuation in
            visionQueue.async {
                let mapped: [RecognizedLine] = autoreleasepool {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = accurate ? .accurate : .fast
                    request.usesLanguageCorrection = true
                    request.automaticallyDetectsLanguage = false
                    request.recognitionLanguages = ["vi-VN", "en-US"]
                    request.customWords = self.bhxCustomWords

                    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                    do {
                        try handler.perform([request])
                    } catch {
                        AppErrorLogger.shared.log(
                            level: .warn,
                            category: .ocr,
                            source: "LocalBHXOCRService.recognizeTextLines",
                            message: "Apple Vision nhận dạng chữ lỗi",
                            detail: error.localizedDescription
                        )
                        return []
                    }
                    guard let observations = request.results else { return [] }
                    let sorted = observations.sorted { a, b in
                        if abs(a.boundingBox.midY - b.boundingBox.midY) > 0.015 {
                            return a.boundingBox.midY > b.boundingBox.midY
                        }
                        return a.boundingBox.minX < b.boundingBox.minX
                    }
                    return sorted.compactMap { obs in
                        guard let str = obs.topCandidates(1).first?.string else { return nil }
                        return RecognizedLine(text: str, box: obs.boundingBox)
                    }
                }
                continuation.resume(returning: mapped)
            }
        }
    }

    private func mergeObservationsIntoLogicalRows(_ obsLines: [RecognizedLine]) -> [String] {
        guard !obsLines.isEmpty else { return [] }
        let sortedTopToBottom = obsLines.sorted { $0.box.midY > $1.box.midY }

        var rows: [[RecognizedLine]] = []
        for item in sortedTopToBottom {
            let itemH = max(0.010, item.box.height)
            if var lastRow = rows.last, let anchor = lastRow.first {
                let rowTolerance = max(itemH, anchor.box.height) * 0.78
                if abs(item.box.midY - anchor.box.midY) <= rowTolerance {
                    lastRow.append(item)
                    rows[rows.count - 1] = lastRow
                    continue
                }
            }
            rows.append([item])
        }

        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }
                .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "   ")
        }
    }

    // MARK: - 5. Paper Receipt Multi-Receipt Clustering & Parser (Kết hợp Mã OV + Mã QR đặc trưng đơn giấy BHX)

    private func parseMultiPaperReceipts(
        _ obsLines: [RecognizedLine],
        qrCodes: [DetectedQRCode] = [],
        allowQRAnchoredDrafts: Bool = false
    ) -> [GeminiExtractedItem] {
        var ovAnchors: [(code: String, box: CGRect)] = []
        var seenCodes = Set<String>()

        for line in obsLines {
            if let code = extractSanitizedOVCode(from: line.text), !seenCodes.contains(code) {
                seenCodes.insert(code)
                ovAnchors.append((code: code, box: line.box))
            }
        }
        // Cứu thêm mã OV nằm trong nội dung QR (nếu có)
        for qr in qrCodes {
            if let code = extractSanitizedOVCode(from: qr.payload), !seenCodes.contains(code) {
                seenCodes.insert(code)
                ovAnchors.append((code: code, box: qr.box))
            }
        }

        // Nếu ảnh chụp 2+ tờ bill giấy có >= 2 mã QR nhưng chữ in OV bị mờ khiến Vision đọc sót 1 mã OV -> tách cụm theo tọa độ các mã QR!
        if qrCodes.count >= 2 && ovAnchors.count < qrCodes.count {
            let xs: [CGFloat] = qrCodes.map { $0.box.midX }
            let ys: [CGFloat] = qrCodes.map { $0.box.midY }
            let xSpan: CGFloat = (xs.max() ?? 0) - (xs.min() ?? 0)
            let ySpan: CGFloat = (ys.max() ?? 0) - (ys.min() ?? 0)
            let horizontalLayout = xSpan >= ySpan
            let sortedQRs = qrCodes.sorted { a, b in
                horizontalLayout ? (a.box.midX < b.box.midX) : (a.box.midY > b.box.midY)
            }

            var buckets: [[RecognizedLine]] = Array(repeating: [], count: sortedQRs.count)
            for line in obsLines {
                var bestIdx = 0
                var bestDist = CGFloat.greatestFiniteMagnitude
                for (idx, qr) in sortedQRs.enumerated() {
                    let dist = horizontalLayout ? abs(line.box.midX - qr.box.midX) : abs(line.box.midY - qr.box.midY)
                    if dist < bestDist {
                        bestDist = dist
                        bestIdx = idx
                    }
                }
                buckets[bestIdx].append(line)
            }

            var items: [GeminiExtractedItem] = []
            for (idx, bucket) in buckets.enumerated() where !bucket.isEmpty {
                let qr = sortedQRs[idx]
                let qrOV = extractSanitizedOVCode(from: qr.payload)
                let bbox = computeGeminiBoundingBox(for: bucket, extraBoxes: [qr.box])
                let logicalRows = mergeObservationsIntoLogicalRows(bucket)
                if let parsed = parsePaperReceiptLines(logicalRows, boundingBox: bbox, qrOVCode: qrOV) {
                    items.append(parsed)
                } else if allowQRAnchoredDrafts && logicalRows.count >= 4 {
                    // Cụm có QR thật + >= 4 dòng chữ nhưng OV bị nhòe -> vẫn cắt riêng tờ này gửi Gemini AI đọc ảnh 2048px sắc nét!
                    let normBucket = logicalRows.joined(separator: "\n").vietnameseNormalized
                    let looksReceiptBucket = looksLikePaperReceipt(normFull: normBucket) ||
                        normBucket.contains("bach hoa xanh") ||
                        normBucket.contains("tong tien") ||
                        normBucket.contains("vat")
                    if looksReceiptBucket {
                        items.append(GeminiExtractedItem(
                            invoiceCode: "",
                            deliveryCode: "",
                            deliverySlot: "",
                            deliveryTimeText: "",
                            summary: "",
                            hasShippingFeeLine: normBucket.contains("phi giao hang"),
                            hasBankTransferLine: normBucket.contains("chuyen khoan"),
                            isStorePickup: !normBucket.contains("phi giao hang"),
                            totalAmount: nil,
                            collectAmount: nil,
                            transferAmount: nil,
                            pointsUsed: nil,
                            paymentMethod: nil,
                            customerName: "",
                            customerPhone: "",
                            customerPhoneLast4: "",
                            receiverName: "",
                            receiverPhone: "",
                            deliveryAddress: "",
                            note: "",
                            staffCode: "",
                            boundingBox: bbox,
                            rotationDegrees: 0
                        ))
                    }
                }
            }
            if !items.isEmpty {
                return items
            }
        }

        if ovAnchors.count <= 1 {
            let extraQRBoxes = qrCodes.map { $0.box }
            let bbox = computeGeminiBoundingBox(for: obsLines, extraBoxes: extraQRBoxes)
            let rows = mergeObservationsIntoLogicalRows(obsLines)
            let firstQROV = qrCodes.compactMap { extractSanitizedOVCode(from: $0.payload) }.first
            if let item = parsePaperReceiptLines(rows, boundingBox: bbox, qrOVCode: firstQROV) {
                return [item]
            }
            return []
        }

        let xs = ovAnchors.map { $0.box.midX }
        let ys = ovAnchors.map { $0.box.midY }
        let xSpan: CGFloat = (xs.max() ?? 0) - (xs.min() ?? 0)
        let ySpan: CGFloat = (ys.max() ?? 0) - (ys.min() ?? 0)
        let horizontalLayout = xSpan >= ySpan

        let sortedAnchors = ovAnchors.sorted { a, b in
            horizontalLayout ? (a.box.midX < b.box.midX) : (a.box.midY > b.box.midY)
        }

        var buckets: [[RecognizedLine]] = Array(repeating: [], count: sortedAnchors.count)
        for line in obsLines {
            var bestIdx = 0
            var bestDist = CGFloat.greatestFiniteMagnitude
            for (idx, anchor) in sortedAnchors.enumerated() {
                let dist = horizontalLayout ? abs(line.box.midX - anchor.box.midX) : abs(line.box.midY - anchor.box.midY)
                if dist < bestDist {
                    bestDist = dist
                    bestIdx = idx
                }
            }
            buckets[bestIdx].append(line)
        }

        // Gắn từng mã QR vào đúng cụm hóa đơn gần nhất để đảm bảo khung cắt bao trọn cả mã QR góc trên phải!
        var bucketQRs: [[DetectedQRCode]] = Array(repeating: [], count: sortedAnchors.count)
        for qr in qrCodes {
            var bestIdx = 0
            var bestDist = CGFloat.greatestFiniteMagnitude
            for (idx, anchor) in sortedAnchors.enumerated() {
                let dist = horizontalLayout ? abs(qr.box.midX - anchor.box.midX) : abs(qr.box.midY - anchor.box.midY)
                if dist < bestDist {
                    bestDist = dist
                    bestIdx = idx
                }
            }
            bucketQRs[bestIdx].append(qr)
        }

        var items: [GeminiExtractedItem] = []
        for (idx, bucket) in buckets.enumerated() where !bucket.isEmpty {
            let qrBoxes = bucketQRs[idx].map { $0.box }
            let qrOV = bucketQRs[idx].compactMap { extractSanitizedOVCode(from: $0.payload) }.first
            let bbox = computeGeminiBoundingBox(for: bucket, extraBoxes: qrBoxes)
            let logicalRows = mergeObservationsIntoLogicalRows(bucket)
            if let item = parsePaperReceiptLines(logicalRows, boundingBox: bbox, qrOVCode: qrOV) {
                items.append(item)
            }
        }
        return items
    }

    private func computeGeminiBoundingBox(for lines: [RecognizedLine], extraBoxes: [CGRect] = []) -> [Double]? {
        var allBoxes = lines.map { $0.box }
        allBoxes.append(contentsOf: extraBoxes)
        guard let firstBox = allBoxes.first else { return nil }
        var unionRect = firstBox
        for b in allBoxes.dropFirst() { unionRect = unionRect.union(b) }
        let padX = max(0.025, unionRect.width * 0.06)
        let padY = max(0.025, unionRect.height * 0.04)
        let minX = max(0.0, unionRect.minX - padX)
        let maxX = min(1.0, unionRect.maxX + padX)
        let minY = max(0.0, unionRect.minY - padY)
        let maxY = min(1.0, unionRect.maxY + padY)
        return [(1.0 - maxY) * 1000.0, minX * 1000.0, (1.0 - minY) * 1000.0, maxX * 1000.0]
    }

    private func parsePaperReceiptLines(_ lines: [String], boundingBox: [Double]? = nil, qrOVCode: String? = nil) -> GeminiExtractedItem? {
        let fullText = lines.joined(separator: "\n")
        let normFull = fullText.vietnameseNormalized

        // Không bao giờ nhầm ảnh App BHX (chứa _SOOL_) thành hóa đơn giấy
        if normFull.contains("_sool_") && !looksLikePaperReceipt(normFull: normFull) {
            return nil
        }

        // Cấp độ 3: Mã QR có sửa lỗi toán học Reed-Solomon -> luôn là CHUẨN GỐC SỐ 1 ưu tiên trên OCR chữ in!
        let resolvedInvoiceCode: String
        if let qrOV = qrOVCode, qrOV.isValidBHXInvoiceCode {
            resolvedInvoiceCode = qrOV
        } else if let textOV = extractSanitizedOVCode(from: fullText), textOV.isValidBHXInvoiceCode {
            resolvedInvoiceCode = textOV
        } else {
            return nil
        }
        let invoiceCode = resolvedInvoiceCode

        let timeText = firstMatch(pattern: #"\d{2}/\d{2}/\d{4}\s+\d{1,2}:\d{2}"#, in: fullText) ?? ""
        var staffCode = firstMatch(pattern: #"NV\s*[:\-]?\s*(\d{5,7})"#, in: fullText.uppercased(), group: 1) ?? ""
        if staffCode.count == 7 && staffCode.hasPrefix("1") {
            // Sửa lỗi Vision đọc dấu ':' trong "NV:277830" thành số '1' -> "1277830"
            staffCode = String(staffCode.dropFirst())
        }

        let hasShippingFeeLine = normFull.contains("phi giao hang")
        let isStorePickup = !hasShippingFeeLine

        var deliverySlot = ""
        if normFull.contains("sieu toc") { deliverySlot = "Siêu tốc" }
        else if normFull.contains("khung dai 4h") { deliverySlot = "Khung dài 4h" }
        else if normFull.contains("30 phut") { deliverySlot = "Khung ngắn 30 phút" }
        else if normFull.contains("24h") { deliverySlot = "Tiết kiệm 24h" }

        var totalAmount: Int? = nil
        var pointsUsed: Int = 0
        var transferAmount: Int = 0
        var collectAmount: Int? = nil
        var roundedCashAmount: Int? = nil
        var hasBankTransferLine = false

        for (idx, line) in lines.enumerated() {
            let norm = line.vietnameseNormalized
            let nextLine = (idx + 1 < lines.count) ? lines[idx + 1] : ""

            if norm.contains("tong tien thu khach") || norm.contains("tien thu khach") {
                collectAmount = extractAmountFromLine(line, fallbackNext: nextLine)
            } else if norm.hasPrefix("tong tien") && !norm.contains("thu khach") {
                totalAmount = extractAmountFromLine(line, fallbackNext: nextLine)
            } else if norm.contains("diem su dung") ||
                        norm.contains("tru diem") ||
                        norm.contains("tieu diem") ||
                        norm.contains("doi diem") ||
                        norm.contains("qua tang vip") ||
                        norm.contains("phieu mua hang") {
                // CHỈ lấy số tiền trên CHÍNH DÒNG trừ điểm/VIP (không fallback sang dòng kế tiếp kẻo bốc nhầm Tổng tiền / Thu khách!)
                if let val = extractAmountFromLine(line, fallbackNext: "") {
                    pointsUsed += val
                }
            } else if norm.contains("chuyen khoan") {
                hasBankTransferLine = true
                transferAmount = extractAmountFromLine(line, fallbackNext: nextLine) ?? 0
            } else if norm.contains("tien mat lam tron") {
                roundedCashAmount = extractAmountFromLine(line, fallbackNext: nextLine)
            }
        }

        let resolvedTotal = totalAmount ?? (transferAmount > 0 ? transferAmount : (collectAmount ?? roundedCashAmount ?? 0))
        // Tự kiểm toán học cho Điểm sử dụng: không thể >= Tổng tiền khi vẫn còn tiền thu khách!
        if resolvedTotal > 0 && pointsUsed > 0 {
            let explicitCollectVal = collectAmount ?? roundedCashAmount ?? 0
            if (explicitCollectVal > 0 && pointsUsed >= resolvedTotal) ||
                (explicitCollectVal > 0 && pointsUsed == explicitCollectVal && abs(resolvedTotal - explicitCollectVal) < pointsUsed / 2) {
                pointsUsed = 0
            }
        }
        let computedExpectedCollect = max(0, resolvedTotal - pointsUsed - transferAmount)

        let resolvedCollect: Int
        if let explicitCollect = collectAmount {
            resolvedCollect = (resolvedTotal > 0 && explicitCollect > resolvedTotal + 1000) ? computedExpectedCollect : explicitCollect
        } else if hasBankTransferLine {
            resolvedCollect = computedExpectedCollect <= 500 ? 0 : computedExpectedCollect
        } else if let rounded = roundedCashAmount {
            resolvedCollect = rounded
        } else {
            resolvedCollect = computedExpectedCollect
        }

        let paymentMethod = (hasBankTransferLine && resolvedCollect == 0) ? "CHUYEN_KHOAN_ST" : "TIEN_MAT"

        // Nối phẳng đoạn cuối hóa đơn để đọc TRỌN VẸN tên khách dù bị xuống 2 dòng trên bill giấy!
        let footerJoined = lines.suffix(5).joined(separator: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        var customerName = ""
        var phoneLast4 = ""
        if let m = firstMatchGroups(pattern: #"A/C\s+([^\*]+?)\s*\*{2,4}\s*(\d{4})"#, in: footerJoined) {
            customerName = "A/C " + m[0].trimmingCharacters(in: .whitespacesAndNewlines)
            phoneLast4 = m[1]
        } else if let last4 = firstMatch(pattern: #"\*{2,4}\s*(\d{4})"#, in: footerJoined, group: 1) {
            phoneLast4 = last4
        }

        let itemNames = lines.filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let n = trimmed.vietnameseNormalized
            guard trimmed.count >= 6 else { return false }
            let skipWords = [
                "phieu thanh toan", "so ct", "gia ban", "thanh tien", "tong tien", "tong tian",
                "diem su dung", "chuyen khoan", "tien mat", "phai thanh toan", "thu khach",
                "quy khach", "cam on", "mua sam", "hoa don", "tich diem", "tich gien", "vat",
                "phi giao hang", "qua tang", "khi mua tai sieu thi", "bach hoa xanh",
                "www.", "bachhoaxanh", "chinh sach", "du lieu", "ma tra cuu", "gop y", "1900"
            ]
            if skipWords.contains(where: { n.contains($0) }) { return false }
            if trimmed.uppercased().contains("OV") && trimmed.filter({ $0.isNumber }).count >= 10 { return false }
            if trimmed.first?.isNumber == true { return false }
            // Lọc bỏ các dòng gạch ngang / nhiễu ký tự lạ (VD: "---.-.", "вé ст: OV...")
            let letterCount = trimmed.filter { $0.isLetter }.count
            if letterCount < 4 { return false }
            return true
        }
        let summary = Array(itemNames.prefix(3))
            .map { $0.components(separatedBy: "   ").first ?? $0 }
            .joined(separator: ", ")

        return GeminiExtractedItem(
            invoiceCode: invoiceCode,
            deliveryCode: "",
            deliverySlot: deliverySlot,
            deliveryTimeText: timeText,
            summary: summary,
            hasShippingFeeLine: hasShippingFeeLine,
            hasBankTransferLine: hasBankTransferLine,
            isStorePickup: isStorePickup,
            totalAmount: resolvedTotal,
            collectAmount: resolvedCollect,
            transferAmount: transferAmount,
            pointsUsed: pointsUsed,
            paymentMethod: paymentMethod,
            customerName: customerName,
            customerPhone: "",
            customerPhoneLast4: phoneLast4,
            receiverName: "",
            receiverPhone: "",
            deliveryAddress: "",
            note: "",
            staffCode: staffCode,
            boundingBox: boundingBox,
            rotationDegrees: 0
        )
    }

    // MARK: - 6. V4.0 State-Machine Multiline BHX App Screenshot Parser (100% Full Name & Full Address!)

    private enum AppCardField {
        case deliverySlot
        case customerName
        case customerPhone
        case address
        case receiverName
        case receiverPhone
        case maOV
        case collectAmount
        case note
    }

    /// Tách chính xác từng thẻ đơn hàng trên ảnh App BHX (màn "Giao hàng" & "Quản lý đơn hàng")
    /// KHÔNG BAO GIỜ cắt đứt 1 thẻ dài làm đôi!
    func parseAppScreenshotLines(_ lines: [String]) -> [GeminiExtractedItem] {
        let cardChunks = splitAppScreenshotIntoCards(lines)
        return cardChunks.compactMap { parseSingleAppScreenshotCard($0) }
    }

    /// Tách chính xác TỪNG thẻ đơn hàng trên ảnh App BHX (kể cả khi chụp 2-3 đơn cùng lúc, thẻ trên bị cuộn mất tiêu đề xanh, hoặc OCR bỏ sót mã 12 số ở thẻ dưới!)
    private func splitAppScreenshotIntoCards(_ lines: [String]) -> [[String]] {
        var chunks: [[String]] = []
        var current: [String] = []

        var hasDeliveryHeader = false
        var hasSlotHeader = false
        var hasCustomerName = false
        var hasPhone = false
        var hasAddress = false
        var hasMaOV = false
        var hasFooter = false

        func hasBodyData() -> Bool {
            hasCustomerName || hasPhone || hasAddress || hasMaOV
        }

        func hasAnyCardData() -> Bool {
            hasDeliveryHeader || hasSlotHeader || hasBodyData()
        }

        func flushCurrent() {
            if !current.isEmpty {
                chunks.append(current)
                current = []
            }
            hasDeliveryHeader = false
            hasSlotHeader = false
            hasCustomerName = false
            hasPhone = false
            hasAddress = false
            hasMaOV = false
            hasFooter = false
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let norm = trimmed.vietnameseNormalized
            let upper = trimmed.uppercased()

            let isNVHeader = norm.hasPrefix("nv giao hang")
            let isDeliveryCodeLine = containsDeliveryCodeHeader(trimmed)
            // Cho phép icon đồng hồ phía trước ("O Hôm nay 08:00 - 12:00", "L Hôm nay...") nên không ép neo ^ cứng
            let isSlotHeaderLine = !norm.hasPrefix("moc giao") &&
                (firstMatch(pattern: #"(?:^|\s)(?:hom nay|ngay mai|truoc)\s+\d{1,2}:\d{2}"#, in: norm) != nil)
            let isCustomerNameLine = norm.hasPrefix("ten khach hang") || norm.contains("ten khach hang:")
            let isPhoneLine = (norm.hasPrefix("so dien thoai") || norm.contains("so dien thoai:")) && !norm.contains("nguoi nhan")
            let isAddressLine = norm.hasPrefix("dia chi") || norm.contains("dia chi:")
            let isMaOVLine = norm.hasPrefix("ma ov") || norm.contains("ma ov:") || (upper.contains("SOOL") && extractSanitizedOVCode(from: upper) != nil)
            let isFooterLine = norm.contains("bat dau giao") ||
                norm.contains("chat voi khach") ||
                norm == "chon" ||
                norm.hasPrefix("chon ") ||
                norm.hasPrefix("trang thai") ||
                norm.hasPrefix("phien ban ")

            // 1) Gặp thanh tiêu đề thẻ mới (NV giao hàng / mã 12 số / khung giờ "Hôm nay HH:mm - HH:mm"):
            //    - Nếu thẻ hiện tại đã có nội dung thân thẻ (tên/SĐT/địa chỉ/Mã OV) hoặc đã qua nút "Bắt đầu giao" -> ĐÓNG thẻ cũ, mở thẻ mới!
            //    - Nếu thẻ hiện tại ĐÃ có mã ĐGH đầu thẻ rồi mà lại gặp mã ĐGH đầu thẻ khác -> cũng tách thẻ mới!
            if isNVHeader {
                if hasAnyCardData() || hasFooter {
                    flushCurrent()
                }
            } else if isDeliveryCodeLine {
                if hasBodyData() || hasFooter || hasDeliveryHeader {
                    flushCurrent()
                }
            } else if isSlotHeaderLine {
                if hasBodyData() || hasFooter || hasSlotHeader || hasDeliveryHeader {
                    flushCurrent()
                }
            }
            // 2) Trường hợp thẻ 2 bị mất tiêu đề xanh hoặc OCR bỏ sót số 12xxxxxxxxxx:
            //    Gặp nhãn cốt lõi bị LẶP LẠI (VD: dòng "Tên khách hàng:" thứ 2, "Mã OV:" thứ 2, "Số điện thoại:" thứ 2, "Địa chỉ:" thứ 2)
            //    HOẶC gặp bất kỳ nhãn đầu thẻ nào NGAY SAU khi thẻ trước đã kết thúc nút "Bắt đầu giao" / "Chat với khách"!
            else if isCustomerNameLine && (hasCustomerName || hasFooter) {
                flushCurrent()
            } else if isPhoneLine && (hasPhone || hasFooter) {
                flushCurrent()
            } else if isAddressLine && (hasAddress || hasFooter) {
                flushCurrent()
            } else if isMaOVLine && (hasMaOV || hasFooter) {
                // Tránh tách giữa dòng "Mã OV:" và dòng giá trị "OV..._SOOL_..." ngay sau nó
                let lastNorm = current.last?.vietnameseNormalized ?? ""
                let prevWasLabelOnly = lastNorm.hasPrefix("ma ov") && !lastNorm.contains("ov1") && !lastNorm.contains("ov2") && !lastNorm.contains("sool")
                if !prevWasLabelOnly {
                    flushCurrent()
                }
            } else if hasFooter && (norm.hasPrefix("moc giao") || norm.hasPrefix("ten nguoi nhan") || norm.hasPrefix("tong tien phai thu")) {
                flushCurrent()
            }

            current.append(trimmed)

            if isDeliveryCodeLine { hasDeliveryHeader = true }
            if isSlotHeaderLine { hasSlotHeader = true }
            if isCustomerNameLine { hasCustomerName = true }
            if isPhoneLine { hasPhone = true }
            if isAddressLine { hasAddress = true }
            if isMaOVLine { hasMaOV = true }
            if isFooterLine { hasFooter = true }
        }

        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks.isEmpty ? [lines] : chunks
    }

    /// Máy trạng thái (State Machine) gom TRỌN VẸN mọi trường bị xuống nhiều dòng (Tên khách, Địa chỉ 2-5 dòng, Người nhận, Ghi chú, Mã OV)
    private func parseSingleAppScreenshotCard(_ lines: [String]) -> GeminiExtractedItem? {
        let fullText = lines.joined(separator: "\n")
        let normFull = fullText.vietnameseNormalized

        // Danh sách nhãn chuẩn (sắp xếp từ dài nhất -> ngắn nhất để không khớp nhầm tiền tố!)
        let fieldMatchers: [(prefix: String, field: AppCardField)] = [
            ("so dien thoai nguoi nhan", .receiverPhone),
            ("tong tien phai thu", .collectAmount),
            ("ten khach hang", .customerName),
            ("ten nguoi nhan", .receiverName),
            ("so dien thoai", .customerPhone),
            ("moc giao", .deliverySlot),
            ("dia chi", .address),
            ("ghi chu", .note),
            ("ma ov", .maOV)
        ]

        // Các dòng kết thúc vùng đọc trường (ngăn rác nút bấm/footer/app chrome tràn vào Địa chỉ hoặc Ghi chú!)
        let stopPrefixes: [String] = [
            "trang thai", "khoang cach", "du kien thuong", "nhan vien soan hang",
            "don hang khach nhan", "dung pmbh", "bat dau giao", "chat voi khach",
            "nv giao hang", "tim kiem theo", "giao sieu toc", "da soan", "chua soan", "chua gan",
            "phien ban", "user:", "st:"
        ]

        var buffers: [AppCardField: [String]] = [:]
        var activeField: AppCardField? = nil
        var headerSlot = ""
        var headerDeliveryCode = ""

        for rawLine in lines {
            let cleanedRow = rawLine
                .replacingOccurrences(of: "   ", with: " ")
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanedRow.isEmpty else { continue }

            let normRow = cleanedRow.vietnameseNormalized

            // Bắt mã ĐGH (11-18 số, VD 127154490310 hoặc 1345137659898740) & mốc giao ngay trên thanh Header xanh của thẻ
            if !cleanedRow.uppercased().contains("SOOL") && !normRow.contains("ma ov") {
                if let del = firstMatch(pattern: #"\b[1-9]\d{10,17}\b"#, in: cleanedRow) {
                    if headerDeliveryCode.isEmpty { headerDeliveryCode = del }
                    if headerSlot.isEmpty {
                        if let slotMatch = firstMatch(pattern: #"(?:Hôm nay|Ngày mai|Trước)\s+[^|]+?(?=\s+\d+h\b|\s+[1-9]\d{10,17}\b|$)"#, in: cleanedRow) {
                            headerSlot = slotMatch.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                    activeField = nil
                    continue
                } else if headerSlot.isEmpty,
                          let slotOnly = firstMatch(pattern: #"(?:Hôm nay|Ngày mai|Trước)\s+\d{1,2}:\d{2}[^|]*?(?=\s+\d+h\b|$)"#, in: cleanedRow) {
                    headerSlot = slotOnly.trimmingCharacters(in: .whitespacesAndNewlines)
                    activeField = nil
                    continue
                }
            }

            // Kiểm tra nút / nhãn dừng (kể cả khi "Chọn" dính cùng dòng với "Bắt đầu giao" / "Chat với khách")
            if stopPrefixes.contains(where: { normRow.hasPrefix($0) }) ||
                normRow == "chon" ||
                normRow == "giao hang" ||
                normRow.hasPrefix("chon ") ||
                normRow.contains("bat dau giao") ||
                normRow.contains("chat voi khach") ||
                normRow.contains("phien ban 1.") {
                activeField = nil
                continue
            }

            // Kiểm tra xem dòng hiện tại có mở đầu (hoặc chứa nhãn) chuẩn của App BHX không
            var matchedNewField = false
            for matcher in fieldMatchers {
                if normRow.hasPrefix(matcher.prefix) || normRow.contains(matcher.prefix + ":") {
                    activeField = matcher.field
                    matchedNewField = true
                    let tail = extractValueAfterColonOrPrefix(cleanedRow, normRow: normRow, normPrefix: matcher.prefix)
                    if !tail.isEmpty {
                        buffers[matcher.field, default: []].append(tail)
                    }
                    break
                }
            }
            if matchedNewField { continue }

            // Nếu KHÔNG bắt đầu bằng nhãn mới -> đây là DÒNG TIẾP THEO (XUỐNG DÒNG) của trường đang mở!
            if let current = activeField {
                switch current {
                case .customerName, .receiverName, .address, .note, .deliverySlot:
                    buffers[current, default: []].append(cleanedRow)
                case .maOV:
                    if cleanedRow.uppercased().contains("OV") || cleanedRow.uppercased().contains("_SOOL_") {
                        buffers[current, default: []].append(cleanedRow)
                        activeField = nil
                    }
                case .customerPhone, .receiverPhone:
                    let digits = cleanedRow.normalizedVNPhone
                    if digits.count >= 9 && (buffers[current]?.isEmpty ?? true) {
                        buffers[current, default: []].append(cleanedRow)
                        activeField = nil
                    }
                case .collectAmount:
                    if lastMoneyNumber(in: cleanedRow) != nil && (buffers[current]?.isEmpty ?? true) {
                        buffers[current, default: []].append(cleanedRow)
                        activeField = nil
                    }
                }
            }
        }

        // Tách Mã OV & Mã ĐGH từ trường `Mã OV:` hoặc toàn thẻ
        var invoiceCode = ""
        var deliveryCode = headerDeliveryCode

        let maOVJoined = (buffers[.maOV] ?? []).joined(separator: "").uppercased()
        let searchSource = maOVJoined.isEmpty ? fullText.uppercased() : maOVJoined
        if let soolPair = allMatches(pattern: #"([O0Q]V[\s\-]*[0-9OILSB]{15,17})\s*_?SOOL_?\s*(\d{8,16})"#, in: searchSource).first {
            invoiceCode = extractSanitizedOVCode(from: soolPair[0]) ?? soolPair[0].normalizedOVCode
            deliveryCode = soolPair[1]
        } else {
            if let ov = extractSanitizedOVCode(from: searchSource) {
                invoiceCode = ov
            }
            if deliveryCode.isEmpty, let del = firstMatch(pattern: #"\b[1-9]\d{10,17}\b"#, in: fullText) {
                deliveryCode = del
            }
        }

        // Nối TRỌN VẸN các trường nhiều dòng bằng khoảng trắng chuẩn + làm sạch tên lặp/địa chỉ lặp/rác nút App BHX!
        let customerName = sanitizeMultilineText(buffers[.customerName] ?? []).cleanedBHXCustomerName
        let receiverName = sanitizeMultilineText(buffers[.receiverName] ?? []).cleanedBHXCustomerName
        let address = sanitizeMultilineText(buffers[.address] ?? []).cleanedBHXAddress
        let note = sanitizeMultilineText(buffers[.note] ?? []).cleanedBHXNote
        let slotRaw = sanitizeMultilineText(buffers[.deliverySlot] ?? [])
        let deliverySlot = slotRaw.isEmpty ? headerSlot : slotRaw

        let receiverPhone = sanitizeAppPhone((buffers[.receiverPhone] ?? []).joined(separator: " "))
        var customerPhone = sanitizeAppPhone((buffers[.customerPhone] ?? []).joined(separator: " "))
        // Dự phòng: nếu OCR bị nhòe nhãn "Số điện thoại:" nhưng trong thẻ vẫn có SĐT di động VN rõ ràng (03/05/07/08/09...) -> tự cứu SĐT!
        if customerPhone.isEmpty,
           let rescued = firstMatch(pattern: #"\b0[35789]\d{8}\b"#, in: fullText),
           rescued != receiverPhone {
            customerPhone = rescued
        }
        let collectAmt = parseDigitsInt((buffers[.collectAmount] ?? []).joined(separator: " "))
        let isStorePickup = normFull.contains("nhan tai sieu thi")

        // Chấp nhận cả thẻ bị che SĐT (icon mắt gạch) miễn có Tên khách + Địa chỉ/Mốc giao/Tiền để tầng 2 tự khớp danh bạ!
        let hasNameAndContext = customerName.count >= 2 && (!address.isEmpty || !deliverySlot.isEmpty || (collectAmt ?? 0) > 0)
        guard !invoiceCode.isEmpty || !deliveryCode.isEmpty || customerPhone.count >= 9 || hasNameAndContext else {
            return nil
        }

        return GeminiExtractedItem(
            invoiceCode: invoiceCode,
            deliveryCode: deliveryCode,
            deliverySlot: deliverySlot,
            deliveryTimeText: "",
            summary: "",
            hasShippingFeeLine: !isStorePickup,
            hasBankTransferLine: false,
            isStorePickup: isStorePickup,
            totalAmount: collectAmt,
            collectAmount: collectAmt,
            transferAmount: 0,
            pointsUsed: 0,
            paymentMethod: "TIEN_MAT",
            customerName: customerName,
            customerPhone: customerPhone,
            customerPhoneLast4: customerPhone.phoneLast4,
            receiverName: receiverName,
            receiverPhone: receiverPhone,
            deliveryAddress: address,
            note: note,
            staffCode: "",
            boundingBox: nil,
            rotationDegrees: 0
        )
    }

    private func extractValueAfterColonOrPrefix(_ original: String, normRow: String, normPrefix: String) -> String {
        // Tìm vị trí nhãn trước để tránh cắt nhầm dấu ':' của giờ (VD "09:30") nếu bị ghép đầu dòng
        if let range = normRow.range(of: normPrefix) {
            let dist = normRow.distance(from: normRow.startIndex, to: range.upperBound)
            if dist <= original.count {
                let tail = String(original.dropFirst(dist))
                let trimmedTail = tail.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":")))
                return trimmedTail
            }
        }
        if let colonIdx = original.firstIndex(of: ":") {
            let after = String(original[original.index(after: colonIdx)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return after
        }
        return ""
    }

    private func sanitizeMultilineText(_ lines: [String]) -> String {
        let joined = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .replacingOccurrences(of: #"[•·\-]?\s*Xem\s*chỉ\s*đường"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: " ,", with: ",")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":,•·-")))

        // Lọc trường bị che bằng icon con mắt gạch chéo (Vision đôi khi đọc nhầm thành 1-2 ký tự nhiễu như "ø", "Q", "@", "***")
        guard joined.count >= 2 else { return "" }
        if joined.contains("***") { return "" }
        let letters = joined.filter { $0.isLetter || $0.isNumber }
        guard letters.count >= 2 else { return "" }
        return joined
    }

    private func sanitizeAppPhone(_ raw: String) -> String {
        if raw.contains("*") { return "" }
        let digits = raw.normalizedVNPhone
        return (digits.count >= 9 && digits.count <= 11) ? digits : ""
    }

    // MARK: - 7. OCR Sanitizer, Regex & Money Helpers

    private func extractSanitizedOVCode(from text: String) -> String? {
        let upper = text.uppercased()
        guard let raw = firstMatch(pattern: #"[O0Q]V[\s\-]*[0-9OILSB]{15,17}"#, in: upper) else {
            return nil
        }
        let compact = raw.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        guard compact.count >= 17 else { return nil }
        let suffix = String(compact.dropFirst(2))
            .replacingOccurrences(of: "O", with: "0")
            .replacingOccurrences(of: "I", with: "1")
            .replacingOccurrences(of: "L", with: "1")
            .replacingOccurrences(of: "S", with: "5")
            .replacingOccurrences(of: "B", with: "8")
        let candidate = "OV" + suffix
        return candidate.isValidBHXInvoiceCode ? candidate : nil
    }

    private func extractAmountFromLine(_ line: String, fallbackNext: String) -> Int? {
        let noParens = line.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        if let num = lastMoneyNumber(in: noParens) { return num }
        return lastMoneyNumber(in: fallbackNext)
    }

    private func compiledRegex(_ pattern: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> NSRegularExpression? {
        let key = "\(options.rawValue)#\(pattern)"
        regexLock.lock()
        if let cached = regexCache[key] {
            regexLock.unlock()
            return cached
        }
        regexLock.unlock()

        guard let compiled = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        regexLock.lock()
        regexCache[key] = compiled
        regexLock.unlock()
        return compiled
    }

    private func lastMoneyNumber(in text: String) -> Int? {
        let sanitized = text.replacingOccurrences(of: #"(?<=\d)[Oo](?=[\d.,]|$)"#, with: "0", options: .regularExpression)
        guard let regex = compiledRegex(#"\b\d{1,3}(?:[.,]\d{3})+\b|\b0(?=\s|$|[đdĐ])"#, options: []) else { return nil }
        let matches = regex.matches(in: sanitized, range: NSRange(sanitized.startIndex..., in: sanitized))
        guard let last = matches.last, let r = Range(last.range, in: sanitized) else { return nil }
        let digits = sanitized[r].filter { $0.isNumber }
        return Int(digits)
    }

    private func parseDigitsInt(_ text: String) -> Int? {
        let digits = text.filter { $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }

    private func firstMatch(pattern: String, in text: String, group: Int = 0) -> String? {
        guard let regex = compiledRegex(pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              group < match.numberOfRanges,
              let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range])
    }

    private func firstMatchGroups(pattern: String, in text: String) -> [String]? {
        guard let regex = compiledRegex(pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        var out: [String] = []
        for idx in 1..<match.numberOfRanges {
            if let r = Range(match.range(at: idx), in: text) {
                out.append(String(text[r]))
            }
        }
        return out.isEmpty ? nil : out
    }

    private func allMatches(pattern: String, in text: String) -> [[String]] {
        guard let regex = compiledRegex(pattern, options: [.caseInsensitive]) else { return [] }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap { m in
            var groups: [String] = []
            for idx in 1..<m.numberOfRanges {
                if let r = Range(m.range(at: idx), in: text) {
                    groups.append(String(text[r]))
                }
            }
            return groups.isEmpty ? nil : groups
        }
    }
}
