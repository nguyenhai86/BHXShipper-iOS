import Foundation
import UIKit
import Vision
import CoreImage

/// Một tờ hóa đơn đã được Apple Vision trên iPhone tách sẵn, cắt sạch nền và xoay đúng chiều thẳng đứng
struct PreCroppedReceiptUnit {
    let croppedImage: UIImage
    let originalImage: UIImage
    let offlineFallbackItem: GeminiExtractedItem
    let visionRawText: String
}

enum VisionPreSplitOutput {
    /// Apple Vision đã tách sạch được >= 1 hóa đơn giấy riêng biệt (đã cắt nền + xoay đứng) -> gửi song song lên Gemini AI!
    case preCroppedReceipts([PreCroppedReceiptUnit])
    /// Ảnh chụp màn hình App BHX đã được Apple Vision đọc trọn vẹn 100% (kể cả Tên/Địa chỉ xuống nhiều dòng!) -> 0 token Gemini!
    case parsedAppScreenshot(GeminiImageAnalysisResult, originalImage: UIImage)
    /// Ảnh hóa đơn giấy quá mờ/nghiêng chưa tách được mã OV -> gửi nguyên ảnh cho Gemini AI phân tích
    case passOriginalReceiptToAI(UIImage)
}

/// Bộ đọc & tách hóa đơn BHX V4.0 chạy 100% OFFLINE trên Neural Engine iPhone 13 (Apple Vision + CoreImage)
/// - State-Machine Multiline Parser cho ảnh App BHX: đọc TRỌN VẸN 100% Tên khách hàng, Tên người nhận, Địa chỉ (2-5 dòng), Ghi chú bị xuống dòng!
/// - Tách từng thẻ App BHX chuẩn theo thanh Header xanh (`12\d{10}` ngoài `_SOOL_`) hoặc `NV giao hàng:`.
/// - CoreImage tăng nét giấy nhiệt + Từ điển BHX (`customWords`) + Ghép dòng 2D + Tự kiểm toán số học cho hóa đơn giấy.
final class LocalBHXOCRService {
    static let shared = LocalBHXOCRService()

    private let ciContext = CIContext()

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

    // MARK: - 1. Stage 1 On-Device Pre-Splitter (Multi-Threaded)

    func preSplitImageForParallelAI(_ image: UIImage) async -> VisionPreSplitOutput {
        await Task.detached(priority: .userInitiated) { () -> VisionPreSplitOutput in
            let normalized = ImageStorageService.shared.normalizeOrientation(image)
            guard let cgImage = normalized.cgImage else {
                return VisionPreSplitOutput.passOriginalReceiptToAI(normalized)
            }

            let enhancedCG = self.enhanceThermalReceiptForOCR(cgImage) ?? cgImage
            let obsLines = await self.recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
            guard !obsLines.isEmpty else {
                return VisionPreSplitOutput.passOriginalReceiptToAI(normalized)
            }

            let rawFull = obsLines.map { $0.text }.joined(separator: "\n")
            let normFull = rawFull.vietnameseNormalized

            if self.detectIsBHXAppScreenshot(normFull: normFull) {
                // Đọc trực tiếp trên ảnh gốc kỹ thuật số (giữ nguyên chữ xám/xanh mảnh của App BHX -> 0 token Gemini!)
                let crispObs = await self.recognizeLinesWithBoxes(cgImage: cgImage, accurate: true)
                let mergedRows = self.mergeObservationsIntoLogicalRows(crispObs.isEmpty ? obsLines : crispObs)
                let items = self.parseAppScreenshotLines(mergedRows)
                let res = GeminiImageAnalysisResult(sourceType: .appScreenshot, items: items)
                return VisionPreSplitOutput.parsedAppScreenshot(res, originalImage: normalized)
            }

            let parsedItems = self.parseMultiPaperReceipts(obsLines)
            let validItems = parsedItems.filter { $0.invoiceCode?.isValidBHXInvoiceCode == true }
            guard !validItems.isEmpty else {
                return VisionPreSplitOutput.passOriginalReceiptToAI(normalized)
            }

            let allBoxes = validItems.compactMap { $0.boundingBox }.filter { $0.count == 4 }

            let units: [PreCroppedReceiptUnit] = await withTaskGroup(of: (Int, PreCroppedReceiptUnit).self) { group in
                for (idx, item) in validItems.enumerated() {
                    group.addTask(priority: .userInitiated) {
                        let cropped = ImageStorageService.shared.cropAndRotateReceipt(
                            from: normalized,
                            boundingBox: item.boundingBox,
                            rotationDegrees: item.rotationDegrees ?? 0,
                            siblingBoxes: allBoxes
                        )
                        let (refinedOffline, rawVisionText) = await self.parseSingleUprightReceiptWithText(cropped)
                        return (idx, PreCroppedReceiptUnit(
                            croppedImage: cropped,
                            originalImage: normalized,
                            offlineFallbackItem: refinedOffline ?? item,
                            visionRawText: rawVisionText
                        ))
                    }
                }
                var indexed: [(Int, PreCroppedReceiptUnit)] = []
                for await pair in group { indexed.append(pair) }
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
            let obsLines = await self.recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
            guard !obsLines.isEmpty else { return nil }

            let mergedRows = self.mergeObservationsIntoLogicalRows(obsLines)
            let normFull = mergedRows.joined(separator: "\n").vietnameseNormalized

            if self.detectIsBHXAppScreenshot(normFull: normFull) {
                let crispObs = await self.recognizeLinesWithBoxes(cgImage: cgImage, accurate: true)
                let crispRows = self.mergeObservationsIntoLogicalRows(crispObs.isEmpty ? obsLines : crispObs)
                let items = self.parseAppScreenshotLines(crispRows)
                guard !items.isEmpty else { return nil }
                return GeminiImageAnalysisResult(sourceType: .appScreenshot, items: items)
            } else {
                let items = self.parseMultiPaperReceipts(obsLines)
                guard !items.isEmpty else { return nil }
                return GeminiImageAnalysisResult(sourceType: .receiptPhoto, items: items)
            }
        }.value
    }

    func parseSingleUprightReceipt(_ uprightCroppedImage: UIImage) async -> GeminiExtractedItem? {
        await parseSingleUprightReceiptWithText(uprightCroppedImage).0
    }

    func parseSingleUprightReceiptWithText(_ uprightCroppedImage: UIImage) async -> (GeminiExtractedItem?, String) {
        guard let cgImage = uprightCroppedImage.cgImage else { return (nil, "") }
        let enhancedCG = enhanceThermalReceiptForOCR(cgImage) ?? cgImage
        let obsLines = await recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
        guard !obsLines.isEmpty else { return (nil, "") }
        let logicalRows = mergeObservationsIntoLogicalRows(obsLines)
        let rawText = logicalRows.joined(separator: "\n")
        return (parsePaperReceiptLines(logicalRows, boundingBox: nil), rawText)
    }

    private func detectIsBHXAppScreenshot(normFull: String) -> Bool {
        normFull.contains("bat dau giao") ||
        normFull.contains("quan ly don hang") ||
        normFull.contains("ma ov:") ||
        normFull.contains("_sool_") ||
        normFull.contains("chat voi khach") ||
        normFull.contains("tong tien phai thu") ||
        normFull.contains("ten nguoi nhan") ||
        normFull.contains("nv giao hang") ||
        (normFull.contains("ten khach hang") && normFull.contains("so dien thoai"))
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
            let request = VNRecognizeTextRequest { req, _ in
                guard let observations = req.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: [])
                    return
                }
                let sorted = observations.sorted { a, b in
                    if abs(a.boundingBox.midY - b.boundingBox.midY) > 0.015 {
                        return a.boundingBox.midY > b.boundingBox.midY
                    }
                    return a.boundingBox.minX < b.boundingBox.minX
                }
                let mapped: [RecognizedLine] = sorted.compactMap { obs in
                    guard let str = obs.topCandidates(1).first?.string else { return nil }
                    return RecognizedLine(text: str, box: obs.boundingBox)
                }
                continuation.resume(returning: mapped)
            }
            request.recognitionLevel = accurate ? .accurate : .fast
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["vi-VN", "en-US"]
            request.customWords = bhxCustomWords

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: [])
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

    // MARK: - 5. Paper Receipt Multi-Receipt Clustering & Parser

    private func parseMultiPaperReceipts(_ obsLines: [RecognizedLine]) -> [GeminiExtractedItem] {
        var anchors: [(code: String, box: CGRect)] = []
        var seenCodes = Set<String>()

        for line in obsLines {
            if let code = extractSanitizedOVCode(from: line.text), !seenCodes.contains(code) {
                seenCodes.insert(code)
                anchors.append((code: code, box: line.box))
            }
        }

        if anchors.count <= 1 {
            let bbox = computeGeminiBoundingBox(for: obsLines)
            let rows = mergeObservationsIntoLogicalRows(obsLines)
            if let item = parsePaperReceiptLines(rows, boundingBox: bbox) {
                return [item]
            }
            return []
        }

        let xs = anchors.map { $0.box.midX }
        let ys = anchors.map { $0.box.midY }
        let xSpan: CGFloat = (xs.max() ?? 0) - (xs.min() ?? 0)
        let ySpan: CGFloat = (ys.max() ?? 0) - (ys.min() ?? 0)
        let horizontalLayout = xSpan >= ySpan

        let sortedAnchors = anchors.sorted { a, b in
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

        var items: [GeminiExtractedItem] = []
        for bucket in buckets where !bucket.isEmpty {
            let bbox = computeGeminiBoundingBox(for: bucket)
            let logicalRows = mergeObservationsIntoLogicalRows(bucket)
            if let item = parsePaperReceiptLines(logicalRows, boundingBox: bbox) {
                items.append(item)
            }
        }
        return items
    }

    private func computeGeminiBoundingBox(for lines: [RecognizedLine]) -> [Double]? {
        guard !lines.isEmpty else { return nil }
        var unionRect = lines[0].box
        for l in lines.dropFirst() { unionRect = unionRect.union(l.box) }
        let padX = max(0.025, unionRect.width * 0.06)
        let padY = max(0.025, unionRect.height * 0.04)
        let minX = max(0.0, unionRect.minX - padX)
        let maxX = min(1.0, unionRect.maxX + padX)
        let minY = max(0.0, unionRect.minY - padY)
        let maxY = min(1.0, unionRect.maxY + padY)
        return [(1.0 - maxY) * 1000.0, minX * 1000.0, (1.0 - minY) * 1000.0, maxX * 1000.0]
    }

    private func parsePaperReceiptLines(_ lines: [String], boundingBox: [Double]? = nil) -> GeminiExtractedItem? {
        let fullText = lines.joined(separator: "\n")
        let normFull = fullText.vietnameseNormalized

        guard let invoiceCode = extractSanitizedOVCode(from: fullText),
              invoiceCode.isValidBHXInvoiceCode else {
            return nil
        }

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
            } else if norm.contains("diem su dung") {
                // CHỈ lấy số tiền trên CHÍNH DÒNG "Điểm sử dụng" (không fallback sang dòng kế tiếp kẻo bốc nhầm Tổng tiền / Thu khách!)
                pointsUsed = extractAmountFromLine(line, fallbackNext: "") ?? 0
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

    private func splitAppScreenshotIntoCards(_ lines: [String]) -> [[String]] {
        var headerStarts: [Int] = []

        for (idx, line) in lines.enumerated() {
            let norm = line.vietnameseNormalized
            let upper = line.uppercased()
            // Đầu thẻ chuẩn của App BHX:
            // 1) "NV giao hàng:" (màn Quản lý đơn hàng)
            // 2) Thanh tiêu đề xanh chứa mã ĐGH 12 số (12xxxxxxxxxx) KHÔNG phải dòng "_SOOL_"
            let isNVHeader = norm.hasPrefix("nv giao hang")
            let isDeliveryCodeHeader = !upper.contains("_SOOL_") && !norm.contains("ma ov") &&
                (firstMatch(pattern: #"\b12\d{10}\b"#, in: upper) != nil)

            if isNVHeader || isDeliveryCodeHeader {
                // Nếu "NV giao hàng:" ngay phía trên mã 12 số (cách <= 2 dòng) -> cùng 1 đầu thẻ!
                if let last = headerStarts.last, idx - last <= 2 {
                    continue
                }
                headerStarts.append(idx)
            }
        }

        guard headerStarts.count >= 2 else { return [lines] }

        var chunks: [[String]] = []
        for i in 0..<headerStarts.count {
            let start = headerStarts[i]
            let end = (i + 1 < headerStarts.count) ? headerStarts[i + 1] : lines.count
            chunks.append(Array(lines[start..<end]))
        }
        return chunks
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

        // Các dòng kết thúc vùng đọc trường (ngăn rác nút bấm/footer tràn vào Địa chỉ hoặc Ghi chú!)
        let stopPrefixes: [String] = [
            "trang thai", "khoang cach", "du kien thuong", "nhan vien soan hang",
            "don hang khach nhan", "dung pmbh", "bat dau giao", "chat voi khach",
            "nv giao hang", "tim kiem theo", "giao sieu toc", "da soan", "chua soan", "chua gan"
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

            // Bắt mã ĐGH & mốc giao ngay trên thanh Header xanh của thẻ (VD: "Hôm nay 12:00 - 16:00 4h 127154490310")
            if !cleanedRow.uppercased().contains("_SOOL_") && !normRow.contains("ma ov"),
               let del = firstMatch(pattern: #"\b12\d{10}\b"#, in: cleanedRow) {
                if headerDeliveryCode.isEmpty { headerDeliveryCode = del }
                if headerSlot.isEmpty {
                    if let slotMatch = firstMatch(pattern: #"(?:Hôm nay|Ngày mai|Trước)\s+[^|]+?(?=\s+\d+h\b|\s+12\d{10}\b|$)"#, in: cleanedRow) {
                        headerSlot = slotMatch.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                activeField = nil
                continue
            }

            // Kiểm tra nút / nhãn dừng (kể cả khi "Chọn" dính cùng dòng với "Bắt đầu giao" / "Chat với khách")
            if stopPrefixes.contains(where: { normRow.hasPrefix($0) }) ||
                normRow == "chon" ||
                normRow == "giao hang" ||
                normRow.hasPrefix("chon ") ||
                normRow.contains("bat dau giao") ||
                normRow.contains("chat voi khach") {
                activeField = nil
                continue
            }

            // Kiểm tra xem dòng hiện tại có mở đầu bằng 1 nhãn chuẩn của App BHX không
            var matchedNewField = false
            for matcher in fieldMatchers {
                if normRow.hasPrefix(matcher.prefix) {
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
        if let soolPair = allMatches(pattern: #"([O0Q]V\d{15,17})_SOOL_(\d{8,16})"#, in: searchSource).first {
            invoiceCode = soolPair[0].normalizedOVCode
            deliveryCode = soolPair[1]
        } else {
            if let ov = extractSanitizedOVCode(from: searchSource) {
                invoiceCode = ov
            }
            if deliveryCode.isEmpty, let del = firstMatch(pattern: #"\b12\d{10}\b"#, in: fullText) {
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

        let customerPhone = sanitizeAppPhone((buffers[.customerPhone] ?? []).joined(separator: " "))
        let receiverPhone = sanitizeAppPhone((buffers[.receiverPhone] ?? []).joined(separator: " "))
        let collectAmt = parseDigitsInt((buffers[.collectAmount] ?? []).joined(separator: " "))
        let isStorePickup = normFull.contains("nhan tai sieu thi")

        guard !invoiceCode.isEmpty || !deliveryCode.isEmpty || customerPhone.count >= 9 else {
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
        if let colonIdx = original.firstIndex(of: ":") {
            let after = String(original[original.index(after: colonIdx)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return after
        }
        // Fallback nếu OCR bỏ sót dấu hai chấm
        if let range = normRow.range(of: normPrefix) {
            let dist = normRow.distance(from: normRow.startIndex, to: range.upperBound)
            if dist < original.count {
                return String(original.dropFirst(dist)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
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

    private func lastMoneyNumber(in text: String) -> Int? {
        let sanitized = text.replacingOccurrences(of: #"(?<=\d)[Oo](?=[\d.,]|$)"#, with: "0", options: .regularExpression)
        guard let regex = try? NSRegularExpression(pattern: #"\b\d{1,3}(?:[.,]\d{3})+\b|\b0(?=\s|$|[đdĐ])"#) else { return nil }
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
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              group < match.numberOfRanges,
              let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range])
    }

    private func firstMatchGroups(pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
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
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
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
