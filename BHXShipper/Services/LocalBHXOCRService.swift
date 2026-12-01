import Foundation
import UIKit
import Vision

/// Bộ đọc hóa đơn BHX & Ảnh chụp màn hình App BHX chạy 100% OFFLINE trên Neural Engine iPhone (Apple Vision)
/// - Hoàn toàn miễn phí, KHÔNG GIỚI HẠN lượt/ngày, dùng làm dự phòng tự động khi Gemini dính lỗi 429 hết quota hoặc khi mất mạng!
final class LocalBHXOCRService {
    static let shared = LocalBHXOCRService()

    private init() {}

    private struct RecognizedLine {
        let text: String
        let box: CGRect // Hệ tọa độ Vision (0...1, gốc dưới-trái)
    }

    func analyzeImage(_ image: UIImage) async -> GeminiImageAnalysisResult? {
        let normalized = ImageStorageService.shared.normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return nil }

        let obsLines = await recognizeLinesWithBoxes(cgImage: cgImage)
        guard !obsLines.isEmpty else { return nil }

        let lines = obsLines.map { $0.text }
        let fullText = lines.joined(separator: "\n")
        let normFull = fullText.vietnameseNormalized

        // Phân biệt Ảnh chụp màn hình App BHX vs Hóa đơn giấy BHX
        let isAppScreenshot =
            normFull.contains("bat dau giao") ||
            normFull.contains("quan ly don hang") ||
            normFull.contains("ma ov:") ||
            normFull.contains("_sool_") ||
            normFull.contains("chat voi khach")

        if isAppScreenshot {
            let items = parseAppScreenshotLines(lines)
            guard !items.isEmpty else { return nil }
            return GeminiImageAnalysisResult(sourceType: .appScreenshot, items: items)
        } else {
            let items = parseMultiPaperReceipts(obsLines)
            guard !items.isEmpty else { return nil }
            return GeminiImageAnalysisResult(sourceType: .receiptPhoto, items: items)
        }
    }

    // MARK: - Native Apple Vision Text Recognition (vi-VN + en-US)

    private func recognizeLinesWithBoxes(cgImage: CGImage) async -> [RecognizedLine] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { req, _ in
                guard let observations = req.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: [])
                    return
                }
                // Sắp xếp từ trên xuống dưới, trái sang phải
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
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["vi-VN", "en-US"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: [])
            }
        }
    }

    // MARK: - Multi-Receipt Paper Parser & Spatial Clustering (PHIẾU THANH TOÁN BÁCH HÓA XANH)

    /// Phân tách thông minh khi ảnh có 1 hoặc NHIỀU tờ hóa đơn BHX đặt cạnh nhau (dựa trên vị trí từng mã Số CT OV...)
    private func parseMultiPaperReceipts(_ obsLines: [RecognizedLine]) -> [GeminiExtractedItem] {
        // Tìm tất cả các dòng có chứa mã Số CT hợp lệ (OV + 15-17 số) làm tâm neo (anchor) của từng tờ hóa đơn
        var anchors: [(code: String, box: CGRect)] = []
        var seenCodes = Set<String>()

        for line in obsLines {
            if let raw = firstMatch(pattern: #"[O0]V\s*\d{15,17}"#, in: line.text.uppercased()) {
                let code = raw.normalizedOVCode
                if code.isValidBHXInvoiceCode && !seenCodes.contains(code) {
                    seenCodes.insert(code)
                    anchors.append((code: code, box: line.box))
                }
            }
        }

        // Trường hợp chỉ có 1 tờ hóa đơn (hoặc không tách được nhiều anchor)
        if anchors.count <= 1 {
            let bbox = computeGeminiBoundingBox(for: obsLines)
            if let item = parsePaperReceiptLines(obsLines.map { $0.text }, boundingBox: bbox) {
                return [item]
            }
            return []
        }

        // Kiểm tra các hóa đơn xếp ngang (trái-phải) hay xếp dọc (trên-dưới)
        let xs = anchors.map { $0.box.midX }
        let ys = anchors.map { $0.box.midY }
        let xSpread = (xs.max() ?? 0) - (xs.min() ?? 0)
        let ySpread = (ys.max() ?? 0) - (ys.min() ?? 0)
        let horizontalLayout = xSpread >= ySpread

        let sortedAnchors = anchors.sorted { a, b in
            horizontalLayout ? (a.box.midX < b.box.midX) : (a.box.midY > b.box.midY)
        }

        // Gom từng dòng chữ vào đúng tờ hóa đơn gần nhất theo trục phân tách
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
            let sortedBucket = bucket.sorted { a, b in
                if abs(a.box.midY - b.box.midY) > 0.015 {
                    return a.box.midY > b.box.midY
                }
                return a.box.minX < b.box.minX
            }
            let bbox = computeGeminiBoundingBox(for: sortedBucket)
            if let item = parsePaperReceiptLines(sortedBucket.map { $0.text }, boundingBox: bbox) {
                items.append(item)
            }
        }
        return items
    }

    /// Đổi khung bao chữ của 1 tờ hóa đơn từ hệ tọa độ Vision (gốc dưới-trái 0..1) sang [ymin, xmin, ymax, xmax] (0..1000, gốc trên-trái)
    private func computeGeminiBoundingBox(for lines: [RecognizedLine]) -> [Double]? {
        guard !lines.isEmpty else { return nil }
        var unionRect = lines[0].box
        for l in lines.dropFirst() {
            unionRect = unionRect.union(l.box)
        }
        // Chừa biên nhẹ quanh chữ (ImageStorageService sẽ kẹp trung điểm với siblingBoxes để không lấn tờ bên cạnh)
        let padX = max(0.025, unionRect.width * 0.06)
        let padY = max(0.025, unionRect.height * 0.04)
        let minX = max(0.0, unionRect.minX - padX)
        let maxX = min(1.0, unionRect.maxX + padX)
        let minY = max(0.0, unionRect.minY - padY)
        let maxY = min(1.0, unionRect.maxY + padY)

        // Đổi sang top-left origin [ymin, xmin, ymax, xmax] * 1000
        let ymin = (1.0 - maxY) * 1000.0
        let xmin = minX * 1000.0
        let ymax = (1.0 - minY) * 1000.0
        let xmax = maxX * 1000.0
        return [ymin, xmin, ymax, xmax]
    }

    private func parsePaperReceiptLines(_ lines: [String], boundingBox: [Double]? = nil) -> GeminiExtractedItem? {
        let fullText = lines.joined(separator: "\n")
        let normFull = fullText.vietnameseNormalized

        // 1. Tìm Số CT bắt đầu bằng OV (hoặc 0V) + 15–17 chữ số
        guard let rawOV = firstMatch(pattern: #"[O0]V\s*\d{15,17}"#, in: fullText.uppercased()) else {
            return nil
        }
        let invoiceCode = rawOV.normalizedOVCode
        guard invoiceCode.isValidBHXInvoiceCode else { return nil }

        // 2. Ngày giờ dd/MM/yyyy HH:mm
        let timeText = firstMatch(pattern: #"\d{2}/\d{2}/\d{4}\s+\d{1,2}:\d{2}"#, in: fullText) ?? ""
        let staffCode = firstMatch(pattern: #"NV[:\s]*(\d{4,8})"#, in: fullText.uppercased(), group: 1) ?? ""

        // 3. Phân loại Giao hàng vs Nhận tại siêu thị (chỉ cần có dòng "phí giao hàng")
        let hasShippingFeeLine = normFull.contains("phi giao hang")
        let isStorePickup = !hasShippingFeeLine

        // Khung giao hàng
        var deliverySlot = ""
        if normFull.contains("sieu toc") { deliverySlot = "Siêu tốc" }
        else if normFull.contains("khung dai 4h") { deliverySlot = "Khung dài 4h" }
        else if normFull.contains("30 phut") { deliverySlot = "Khung ngắn 30 phút" }
        else if normFull.contains("24h") { deliverySlot = "Tiết kiệm 24h" }

        // 4. Đọc các dòng tiền
        var totalAmount: Int? = nil
        var pointsUsed: Int = 0
        var transferAmount: Int = 0
        var collectAmount: Int? = nil
        var roundedCashAmount: Int? = nil
        var hasBankTransferLine = false

        for (idx, line) in lines.enumerated() {
            let norm = line.vietnameseNormalized
            let nextLine = (idx + 1 < lines.count) ? lines[idx + 1] : ""

            if norm.contains("tong tien thu khach") {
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

        let resolvedTotal = totalAmount ?? (transferAmount > 0 ? transferAmount : (collectAmount ?? roundedCashAmount ?? 0))
        let resolvedCollect: Int
        if let explicitCollect = collectAmount {
            resolvedCollect = explicitCollect
        } else if hasBankTransferLine {
            resolvedCollect = 0
        } else {
            resolvedCollect = roundedCashAmount ?? resolvedTotal
        }

        let paymentMethod = (hasBankTransferLine && resolvedCollect == 0) ? "CHUYEN_KHOAN_ST" : "TIEN_MAT"

        // 5. Đọc Tên khách & 4 số cuối ở dòng tích điểm cuối bill: "A/C Hồng ***0004"
        var customerName = ""
        var phoneLast4 = ""
        if let m = firstMatchGroups(pattern: #"A/C\s+([^\*\n]+?)\s*\*{2,4}\s*(\d{4})"#, in: fullText) {
            customerName = "A/C " + m[0].trimmingCharacters(in: .whitespacesAndNewlines)
            phoneLast4 = m[1]
        } else if let last4 = firstMatch(pattern: #"\*{2,4}\s*(\d{4})"#, in: fullText, group: 1) {
            phoneLast4 = last4
        }

        // 6. Tóm tắt ngắn các mặt hàng chính
        let itemNames = lines.filter { line in
            let n = line.vietnameseNormalized
            guard line.count >= 6 else { return false }
            let skipWords = [
                "phieu thanh toan", "so ct", "gia ban", "thanh tien", "tong tien",
                "diem su dung", "chuyen khoan", "tien mat", "phai thanh toan",
                "quy khach", "cam on", "mua sam", "hoa don tich diem", "vat",
                "phi giao hang", "qua tang", "khi mua tai sieu thi"
            ]
            if skipWords.contains(where: { n.contains($0) }) { return false }
            if line.first?.isNumber == true { return false }
            return true
        }
        let summary = Array(itemNames.prefix(3)).joined(separator: ", ")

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

    // MARK: - BHX App Screenshot Parser

    private func parseAppScreenshotLines(_ lines: [String]) -> [GeminiExtractedItem] {
        let fullText = lines.joined(separator: "\n")

        // Tìm các chuỗi Mã OV dạng OV..._SOOL_127154490310
        let soolMatches = allMatches(pattern: #"([O0]V\d{15,17})_SOOL_(\d{8,16})"#, in: fullText.uppercased())

        var customerName = extractAfterLabel("Tên khách hàng:", in: lines)
        let customerPhone = extractAfterLabel("Số điện thoại:", in: lines).normalizedVNPhone
        let receiverName = extractAfterLabel("Tên người nhận:", in: lines)
        let receiverPhone = extractAfterLabel("Số điện thoại người nhận:", in: lines).normalizedVNPhone
        let address = extractAfterLabel("Địa chỉ:", in: lines)
        let note = extractAfterLabel("Ghi chú:", in: lines)
        let slot = extractAfterLabel("Mốc giao:", in: lines)
        let collectStr = extractAfterLabel("Tổng tiền phải thu:", in: lines)
        let collectAmt = parseDigitsInt(collectStr)
        let isStorePickup = fullText.vietnameseNormalized.contains("nhan tai sieu thi")

        if customerName.count <= 1 { customerName = "" }

        if !soolMatches.isEmpty {
            return soolMatches.enumerated().map { idx, pair in
                let isFirst = (idx == 0)
                return GeminiExtractedItem(
                    invoiceCode: pair[0].normalizedOVCode,
                    deliveryCode: pair[1],
                    deliverySlot: isFirst ? slot : "",
                    deliveryTimeText: "",
                    summary: "",
                    hasShippingFeeLine: !isStorePickup,
                    hasBankTransferLine: false,
                    isStorePickup: isStorePickup,
                    totalAmount: isFirst ? collectAmt : nil,
                    collectAmount: isFirst ? collectAmt : nil,
                    transferAmount: 0,
                    pointsUsed: 0,
                    paymentMethod: "TIEN_MAT",
                    customerName: isFirst ? customerName : "",
                    customerPhone: isFirst ? customerPhone : "",
                    customerPhoneLast4: isFirst ? customerPhone.phoneLast4 : "",
                    receiverName: isFirst ? receiverName : "",
                    receiverPhone: isFirst ? receiverPhone : "",
                    deliveryAddress: isFirst ? address : "",
                    note: isFirst ? note : "",
                    staffCode: "",
                    boundingBox: nil,
                    rotationDegrees: 0
                )
            }
        }

        // Fallback màn hình Quản lý đơn hàng chưa có Mã OV (có dãy 12 số mã đơn giao)
        if let delCode = firstMatch(pattern: #"\b12\d{10}\b"#, in: fullText) {
            return [
                GeminiExtractedItem(
                    invoiceCode: "",
                    deliveryCode: delCode,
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
            ]
        }

        return []
    }

    // MARK: - Regex & Number Helpers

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
        // Loại bỏ phần trong ngoặc "(Tiết kiệm: 80.000đ)" để không đọc nhầm tiền tiết kiệm
        let noParens = line.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        if let num = lastMoneyNumber(in: noParens) { return num }
        return lastMoneyNumber(in: fallbackNext)
    }

    private func lastMoneyNumber(in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"\b\d{1,3}(?:[.,]\d{3})+\b|\b0(?=\s|$|[đdĐ])"#) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let last = matches.last, let r = Range(last.range, in: text) else { return nil }
        let digits = text[r].filter { $0.isNumber }
        return Int(digits)
    }

    private func parseDigitsInt(_ text: String) -> Int? {
        let digits = text.filter { $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }

    private func firstMatch(pattern: String, in text: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > group,
              let range = Range(match.range(at: group), in: text) else {
            return nil
        }
        return String(text[range])
    }

    private func firstMatchGroups(pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 3 else {
            return nil
        }
        var out: [String] = []
        for i in 1..<match.numberOfRanges {
            if let r = Range(match.range(at: i), in: text) {
                out.append(String(text[r]))
            }
        }
        return out.count >= 2 ? out : nil
    }

    private func allMatches(pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap { m in
            guard m.numberOfRanges >= 3,
                  let r1 = Range(m.range(at: 1), in: text),
                  let r2 = Range(m.range(at: 2), in: text) else { return nil }
            return [String(text[r1]), String(text[r2])]
        }
    }
}
