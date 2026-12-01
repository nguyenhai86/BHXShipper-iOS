import Foundation
import UIKit
import Vision
import CoreImage

/// Một tờ hóa đơn đã được Apple Vision trên iPhone tách sẵn, cắt sạch nền và xoay đúng chiều thẳng đứng
/// sẵn sàng gửi song song lên Gemini AI (hoặc dùng ngay kết quả đọc Offline nếu AI hết lượt 429).
struct PreCroppedReceiptUnit {
    let croppedImage: UIImage
    let originalImage: UIImage
    let offlineFallbackItem: GeminiExtractedItem
}

enum VisionPreSplitOutput {
    /// Apple Vision đã tách sạch được >= 1 hóa đơn giấy riêng biệt (đã cắt nền + xoay đứng) -> gửi song song lên Gemini AI!
    case preCroppedReceipts([PreCroppedReceiptUnit])
    /// Ảnh chụp màn hình App BHX đã được Apple Vision đọc trọn vẹn 100% trên iPhone (0 token Gemini!)
    case parsedAppScreenshot(GeminiImageAnalysisResult, originalImage: UIImage)
    /// Ảnh hóa đơn giấy quá mờ/nghiêng chưa tách được mã OV -> gửi nguyên ảnh cho Gemini AI phân tích
    case passOriginalReceiptToAI(UIImage)
}

/// Bộ đọc & tách hóa đơn BHX chạy 100% OFFLINE trên Neural Engine iPhone 13 (Apple Vision + CoreImage)
/// Các kỹ thuật tăng độ chính xác tối đa khi không có AI:
/// 1. CoreImage tăng tương phản & làm sắc nét chữ giấy in nhiệt (grayscale + contrast + unsharp mask) chỉ cho bản đọc OCR.
/// 2. Từ điển chuyên ngành BHX (`customWords`) cho Neural Engine.
/// 3. Ghép dòng theo tọa độ không gian 2D (cột trái tên dòng <-> cột phải số tiền cùng hàng `midY`) tránh lệch cột khi bill nghiêng.
/// 4. Chuẩn hóa lỗi OCR chữ số (O->0, l/I->1, S->5, B->8) + tự đối chiếu kiểm toán (`Tổng tiền - Điểm - CK ≈ Thu khách`).
/// 5. Tự tách đa hóa đơn & xoay thẳng đứng ĐA LUỒNG bằng TaskGroup trước khi đẩy song song lên Gemini AI!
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
        "Tổng tiền phải thu", "Mốc giao", "Bắt đầu giao"
    ]

    private init() {}

    private struct RecognizedLine {
        let text: String
        let box: CGRect // Hệ tọa độ Vision (0...1, gốc dưới-trái)
    }

    // MARK: - 1. Giai đoạn Tiền xử lý trên iPhone (Tách đa hóa đơn + Xoay đứng ĐA LUỒNG trước khi gửi Gemini AI)

    func preSplitImageForParallelAI(_ image: UIImage) async -> VisionPreSplitOutput {
        await Task.detached(priority: .userInitiated) {
            let normalized = ImageStorageService.shared.normalizeOrientation(image)
            guard let cgImage = normalized.cgImage else {
                return .passOriginalReceiptToAI(normalized)
            }

            let enhancedCG = self.enhanceThermalReceiptForOCR(cgImage) ?? cgImage
            let obsLines = await self.recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
            guard !obsLines.isEmpty else {
                return .passOriginalReceiptToAI(normalized)
            }

            let rawFull = obsLines.map { $0.text }.joined(separator: "\n")
            let normFull = rawFull.vietnameseNormalized

            let isAppScreenshot = self.detectIsBHXAppScreenshot(normFull: normFull)

            if isAppScreenshot {
                // Đọc lại trên ảnh gốc kỹ thuật số (không qua bộ lọc giấy nhiệt) để giữ nguyên độ nét chữ xanh/xám của App BHX -> 0 token Gemini!
                let crispObs = await self.recognizeLinesWithBoxes(cgImage: cgImage, accurate: true)
                let mergedRows = self.mergeObservationsIntoLogicalRows(crispObs.isEmpty ? obsLines : crispObs)
                let items = self.parseAppScreenshotLines(mergedRows)
                let res = GeminiImageAnalysisResult(sourceType: .appScreenshot, items: items)
                return .parsedAppScreenshot(res, originalImage: normalized)
            }

            let parsedItems = self.parseMultiPaperReceipts(obsLines)
            let validItems = parsedItems.filter { $0.invoiceCode?.isValidBHXInvoiceCode == true }
            guard !validItems.isEmpty else {
                return .passOriginalReceiptToAI(normalized)
            }

            let allBoxes = validItems.compactMap { $0.boundingBox }.filter { $0.count == 4 }

            // Cắt + chống lẹm + tự xoay thẳng đứng SONG SONG tất cả các tờ hóa đơn trên đa nhân CPU/Neural Engine iPhone!
            let units: [PreCroppedReceiptUnit] = await withTaskGroup(of: (Int, PreCroppedReceiptUnit).self) { group in
                for (idx, item) in validItems.enumerated() {
                    group.addTask(priority: .userInitiated) {
                        let cropped = ImageStorageService.shared.cropAndRotateReceipt(
                            from: normalized,
                            boundingBox: item.boundingBox,
                            rotationDegrees: item.rotationDegrees ?? 0,
                            siblingBoxes: allBoxes
                        )
                        let refinedOffline = await self.parseSingleUprightReceipt(cropped) ?? item
                        return (idx, PreCroppedReceiptUnit(
                            croppedImage: cropped,
                            originalImage: normalized,
                            offlineFallbackItem: refinedOffline
                        ))
                    }
                }
                var indexed: [(Int, PreCroppedReceiptUnit)] = []
                for await pair in group {
                    indexed.append(pair)
                }
                return indexed.sorted { $0.0 < $1.0 }.map { $0.1 }
            }

            return .preCroppedReceipts(units)
        }.value
    }

    // MARK: - 2. Đọc Offline hoàn toàn trên iPhone (0 token)

    func analyzeImage(_ image: UIImage) async -> GeminiImageAnalysisResult? {
        await Task.detached(priority: .userInitiated) {
            let normalized = ImageStorageService.shared.normalizeOrientation(image)
            guard let cgImage = normalized.cgImage else { return nil }

            let enhancedCG = self.enhanceThermalReceiptForOCR(cgImage) ?? cgImage
            let obsLines = await self.recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
            guard !obsLines.isEmpty else { return nil }

            let mergedRows = self.mergeObservationsIntoLogicalRows(obsLines)
            let fullText = mergedRows.joined(separator: "\n")
            let normFull = fullText.vietnameseNormalized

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

    private func detectIsBHXAppScreenshot(normFull: String) -> Bool {
        normFull.contains("bat dau giao") ||
        normFull.contains("quan ly don hang") ||
        normFull.contains("ma ov:") ||
        normFull.contains("_sool_") ||
        normFull.contains("chat voi khach") ||
        normFull.contains("tong tien phai thu") ||
        normFull.contains("ten nguoi nhan") ||
        (normFull.contains("ten khach hang") && normFull.contains("so dien thoai"))
    }

    /// Đọc sâu 1 tờ hóa đơn ĐÃ cắt gọn và xoay đứng thẳng (độ chính xác Offline cao nhất)
    func parseSingleUprightReceipt(_ uprightCroppedImage: UIImage) async -> GeminiExtractedItem? {
        guard let cgImage = uprightCroppedImage.cgImage else { return nil }
        let enhancedCG = enhanceThermalReceiptForOCR(cgImage) ?? cgImage
        let obsLines = await recognizeLinesWithBoxes(cgImage: enhancedCG, accurate: true)
        guard !obsLines.isEmpty else { return nil }
        let logicalRows = mergeObservationsIntoLogicalRows(obsLines)
        return parsePaperReceiptLines(logicalRows, boundingBox: nil)
    }

    // MARK: - 3. CoreImage Thermal Receipt Pre-Enhancement (Tăng độ nét chữ in nhiệt mờ)

    private func enhanceThermalReceiptForOCR(_ cgImage: CGImage) -> CGImage? {
        let input = CIImage(cgImage: cgImage)
        var output = input

        if let colorControls = CIFilter(name: "CIColorControls") {
            colorControls.setValue(output, forKey: kCIInputImageKey)
            colorControls.setValue(0.0, forKey: kCIInputSaturationKey)
            colorControls.setValue(1.42, forKey: kCIInputContrastKey)
            colorControls.setValue(0.04, forKey: kCIInputBrightnessKey)
            if let img = colorControls.outputImage {
                output = img
            }
        }

        if let sharpen = CIFilter(name: "CIUnsharpMask") {
            sharpen.setValue(output, forKey: kCIInputImageKey)
            sharpen.setValue(1.8, forKey: kCIInputRadiusKey)
            sharpen.setValue(0.7, forKey: kCIInputIntensityKey)
            if let img = sharpen.outputImage {
                output = img
            }
        }

        return ciContext.createCGImage(output, from: output.extent)
    }

    // MARK: - 4. Native Apple Vision Text Recognition (vi-VN + Custom BHX Vocabulary)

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

    /// Ghép các ô chữ cùng hàng ngang (cột trái Nhãn + cột phải Số tiền) thành 1 dòng logic thống nhất theo tọa độ 2D!
    private func mergeObservationsIntoLogicalRows(_ obsLines: [RecognizedLine]) -> [String] {
        guard !obsLines.isEmpty else { return [] }
        let sortedTopToBottom = obsLines.sorted { $0.box.midY > $1.box.midY }

        var rows: [[RecognizedLine]] = []
        for item in sortedTopToBottom {
            let itemH = max(0.010, item.box.height)
            if var lastRow = rows.last, let anchor = lastRow.first {
                let rowTolerance = max(itemH, anchor.box.height) * 0.80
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

    // MARK: - 5. Multi-Receipt Paper Parser & Spatial Clustering (PHIẾU THANH TOÁN BÁCH HÓA XANH)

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
        let xSpread = (xs.max() ?? 0) - (xs.min() ?? 0)
        let ySpread = (ys.max() ?? 0) - (ys.min() ?? 0)
        let horizontalLayout = xSpread >= ySpread

        let sortedAnchors = anchors.sorted { a, b in
            horizontalLayout ? (a.box.midX < b.box.midX) : (a.box.midY > b.box.midY)
        }

        var buckets: [[RecognizedLine]] = Array(repeating: [], count: sortedAnchors.count)
        for line in obsLines {
            var bestIdx = 0
            var bestDist = CGFloat.greatestFiniteMagnitude
            for (idx, anchor) in sortedAnchors.enumerated() {
                let dist = horizontalLayout
                    ? abs(line.box.midX - anchor.box.midX)
                    : abs(line.box.midY - anchor.box.midY)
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
        for l in lines.dropFirst() {
            unionRect = unionRect.union(l.box)
        }
        let padX = max(0.025, unionRect.width * 0.06)
        let padY = max(0.025, unionRect.height * 0.04)
        let minX = max(0.0, unionRect.minX - padX)
        let maxX = min(1.0, unionRect.maxX + padX)
        let minY = max(0.0, unionRect.minY - padY)
        let maxY = min(1.0, unionRect.maxY + padY)

        let ymin = (1.0 - maxY) * 1000.0
        let xmin = minX * 1000.0
        let ymax = (1.0 - minY) * 1000.0
        let xmax = maxX * 1000.0
        return [ymin, xmin, ymax, xmax]
    }

    private func parsePaperReceiptLines(_ lines: [String], boundingBox: [Double]? = nil) -> GeminiExtractedItem? {
        let fullText = lines.joined(separator: "\n")
        let normFull = fullText.vietnameseNormalized

        guard let invoiceCode = extractSanitizedOVCode(from: fullText),
              invoiceCode.isValidBHXInvoiceCode else {
            return nil
        }

        let timeText = firstMatch(pattern: #"\d{2}/\d{2}/\d{4}\s+\d{1,2}:\d{2}"#, in: fullText) ?? ""
        let staffCode = firstMatch(pattern: #"NV[:\s]*(\d{4,8})"#, in: fullText.uppercased(), group: 1) ?? ""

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
                pointsUsed = extractAmountFromLine(line, fallbackNext: nextLine) ?? 0
            } else if norm.contains("chuyen khoan") {
                hasBankTransferLine = true
                transferAmount = extractAmountFromLine(line, fallbackNext: nextLine) ?? 0
            } else if norm.contains("tien mat lam tron") {
                roundedCashAmount = extractAmountFromLine(line, fallbackNext: nextLine)
            }
        }

        // Tự kiểm toán số học: Tổng tiền - Điểm sử dụng - Chuyển khoản ≈ Tổng tiền thu khách hàng!
        let resolvedTotal = totalAmount ?? (transferAmount > 0 ? transferAmount : (collectAmount ?? roundedCashAmount ?? 0))
        let computedExpectedCollect = max(0, resolvedTotal - pointsUsed - transferAmount)

        let resolvedCollect: Int
        if let explicitCollect = collectAmount {
            if resolvedTotal > 0 && explicitCollect > resolvedTotal + 1000 {
                resolvedCollect = computedExpectedCollect
            } else {
                resolvedCollect = explicitCollect
            }
        } else if hasBankTransferLine {
            resolvedCollect = computedExpectedCollect <= 500 ? 0 : computedExpectedCollect
        } else if let rounded = roundedCashAmount {
            resolvedCollect = rounded
        } else {
            resolvedCollect = computedExpectedCollect
        }

        let paymentMethod = (hasBankTransferLine && resolvedCollect == 0) ? "CHUYEN_KHOAN_ST" : "TIEN_MAT"

        var customerName = ""
        var phoneLast4 = ""
        if let m = firstMatchGroups(pattern: #"A/C\s+([^\*\n]+?)\s*\*{2,4}\s*(\d{4})"#, in: fullText) {
            customerName = "A/C " + m[0].trimmingCharacters(in: .whitespacesAndNewlines)
            phoneLast4 = m[1]
        } else if let last4 = firstMatch(pattern: #"\*{2,4}\s*(\d{4})"#, in: fullText, group: 1) {
            phoneLast4 = last4
        }

        let itemNames = lines.filter { line in
            let n = line.vietnameseNormalized
            guard line.count >= 6 else { return false }
            let skipWords = [
                "phieu thanh toan", "so ct", "gia ban", "thanh tien", "tong tien",
                "diem su dung", "chuyen khoan", "tien mat", "phai thanh toan",
                "quy khach", "cam on", "mua sam", "hoa don tich diem", "vat",
                "phi giao hang", "qua tang", "khi mua tai sieu thi", "bach hoa xanh"
            ]
            if skipWords.contains(where: { n.contains($0) }) { return false }
            if line.first?.isNumber == true { return false }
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

    // MARK: - 6. BHX App Screenshot Parser (100% Apple Vision — 0 token Gemini, hỗ trợ 1 hoặc nhiều thẻ đơn + địa chỉ nhiều dòng + ẩn mắt)

    private func parseAppScreenshotLines(_ lines: [String]) -> [GeminiExtractedItem] {
        // Chia danh sách dòng thành từng thẻ đơn hàng riêng nếu màn hình có >= 2 thẻ (VD: "Quản lý đơn hàng")
        let cardChunks = splitAppScreenshotIntoCards(lines)
        var parsed: [GeminiExtractedItem] = []

        for chunk in cardChunks {
            if let item = parseSingleAppScreenshotCard(chunk) {
                parsed.append(item)
            }
        }
        return parsed
    }

    private func splitAppScreenshotIntoCards(_ lines: [String]) -> [[String]] {
        var anchorIndices: [Int] = []
        for (idx, line) in lines.enumerated() {
            let upper = line.uppercased()
            let hasSool = firstMatch(pattern: #"[O0Q]V\d{15,17}_SOOL_\d{8,16}"#, in: upper) != nil
            let hasDelCode = firstMatch(pattern: #"\b12\d{10}\b"#, in: upper) != nil
            if hasSool || (hasDelCode && !upper.contains("_SOOL_")) {
                // Nếu 2 dòng neo quá sát nhau (cùng thuộc 1 thẻ có cả mã ĐGH ở trên và Mã OV ở dưới) thì gộp chung 1 thẻ
                if let last = anchorIndices.last, idx - last <= 3 {
                    continue
                }
                anchorIndices.append(idx)
            }
        }

        guard anchorIndices.count >= 2 else { return [lines] }

        var chunks: [[String]] = []
        for i in 0..<anchorIndices.count {
            let start = max(0, anchorIndices[i] - 1)
            let end = (i + 1 < anchorIndices.count) ? max(start + 1, anchorIndices[i + 1] - 1) : lines.count
            chunks.append(Array(lines[start..<end]))
        }
        return chunks
    }

    private func parseSingleAppScreenshotCard(_ lines: [String]) -> GeminiExtractedItem? {
        let fullText = lines.joined(separator: "\n")
        let upperFull = fullText.uppercased()

        var invoiceCode = ""
        var deliveryCode = ""

        if let soolPair = allMatches(pattern: #"([O0Q]V\d{15,17})_SOOL_(\d{8,16})"#, in: upperFull).first {
            invoiceCode = soolPair[0].normalizedOVCode
            deliveryCode = soolPair[1]
        } else {
            if let ov = extractSanitizedOVCode(from: fullText) {
                invoiceCode = ov
            }
            if let del = firstMatch(pattern: #"\b12\d{10}\b"#, in: fullText) {
                deliveryCode = del
            }
        }

        // Bắt buộc có ít nhất Mã OV, Mã ĐGH, hoặc SĐT khách
        let customerName = sanitizeAppField(extractAfterLabel("Tên khách hàng:", in: lines))
        let customerPhone = sanitizeAppPhone(extractAfterLabel("Số điện thoại:", in: lines))
        let receiverName = sanitizeAppField(extractAfterLabel("Tên người nhận:", in: lines))
        let receiverPhone = sanitizeAppPhone(extractAfterLabel("Số điện thoại người nhận:", in: lines))
        let address = sanitizeAppField(extractMultilineAfterLabel("Địa chỉ:", in: lines, maxExtraLines: 2))
        let note = sanitizeAppField(extractMultilineAfterLabel("Ghi chú:", in: lines, maxExtraLines: 1))
        let slot = sanitizeAppField(extractAfterLabel("Mốc giao:", in: lines))
        let collectStr = extractAfterLabel("Tổng tiền phải thu:", in: lines)
        let collectAmt = parseDigitsInt(collectStr)
        let isStorePickup = fullText.vietnameseNormalized.contains("nhan tai sieu thi")

        guard !invoiceCode.isEmpty || !deliveryCode.isEmpty || customerPhone.count >= 9 else {
            return nil
        }

        return GeminiExtractedItem(
            invoiceCode: invoiceCode,
            deliveryCode: deliveryCode,
            deliverySlot: slot,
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

    private let bhxAppFieldLabels: [String] = [
        "ten khach hang", "so dien thoai", "ten nguoi nhan", "so dien thoai nguoi nhan",
        "dia chi", "ghi chu", "moc giao", "tong tien phai thu", "ma ov",
        "bat dau giao", "chat voi khach", "quan ly don hang", "xem chi tiet", "giao hang"
    ]

    private func isAppFieldLabelLine(_ text: String) -> Bool {
        let n = text.vietnameseNormalized
        return bhxAppFieldLabels.contains(where: { n.hasPrefix($0) || n.contains("\($0):") })
    }

    private func sanitizeAppField(_ raw: String) -> String {
        let trimmed = raw
            .replacingOccurrences(of: "   ", with: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":")))
        guard trimmed.count >= 2 else { return "" }
        // Nếu bị che bằng dấu *** hoặc dính sang nhãn dòng kế tiếp -> coi như trống (không bịa dữ liệu)
        if trimmed.contains("***") || isAppFieldLabelLine(trimmed) {
            return ""
        }
        return trimmed
    }

    private func sanitizeAppPhone(_ raw: String) -> String {
        if raw.contains("*") { return "" }
        let digits = raw.normalizedVNPhone
        return (digits.count >= 9 && digits.count <= 11) ? digits : ""
    }

    private func extractMultilineAfterLabel(_ label: String, in lines: [String], maxExtraLines: Int) -> String {
        let normLabel = label.vietnameseNormalized
        for (idx, line) in lines.enumerated() {
            let norm = line.vietnameseNormalized
            if let range = norm.range(of: normLabel) {
                var parts: [String] = []
                let offset = norm.distance(from: norm.startIndex, to: range.upperBound)
                if offset < line.count {
                    let tail = String(line.dropFirst(offset)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !tail.isEmpty && !isAppFieldLabelLine(tail) {
                        parts.append(tail)
                    }
                }
                if maxExtraLines > 0 {
                    for step in 1...maxExtraLines where idx + step < lines.count {
                        let next = lines[idx + step].trimmingCharacters(in: .whitespacesAndNewlines)
                        if next.isEmpty || next.contains(":") || isAppFieldLabelLine(next) { break }
                        parts.append(next)
                    }
                }
                return parts.joined(separator: ", ")
            }
        }
        return ""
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

    private func extractAfterLabel(_ label: String, in lines: [String]) -> String {
        let normLabel = label.vietnameseNormalized
        for (idx, line) in lines.enumerated() {
            let norm = line.vietnameseNormalized
            if let range = norm.range(of: normLabel) {
                let offset = norm.distance(from: norm.startIndex, to: range.upperBound)
                if offset < line.count {
                    let tail = String(line.dropFirst(offset)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !tail.isEmpty { return tail }
                }
                if idx + 1 < lines.count {
                    let next = lines[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !next.contains(":") { return next }
                }
            }
        }
        return ""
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
