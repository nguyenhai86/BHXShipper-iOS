import Foundation
import SwiftUI

// MARK: - String Vietnamese & Phone Normalization Helpers

extension String {
    /// Chuẩn hóa chuỗi tiếng Việt không dấu, viết thường để tìm kiếm nhanh
    var vietnameseNormalized: String {
        self.replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Chuẩn hóa số điện thoại Việt Nam về dạng 0xxxxxxxxx (chỉ giữ chữ số)
    var normalizedVNPhone: String {
        let digits = self.filter { $0.isNumber }
        if digits.hasPrefix("84") && digits.count >= 11 {
            return "0" + String(digits.dropFirst(2))
        }
        return digits
    }

    /// Lấy 4 số cuối của số điện thoại
    var phoneLast4: String {
        let digits = self.filter { $0.isNumber }
        guard digits.count >= 4 else { return digits }
        return String(digits.suffix(4))
    }

    /// Chuẩn hóa Số CT Bách Hóa Xanh luôn bắt đầu bằng "OV" (sửa lỗi OCR nhầm 0V -> OV)
    var normalizedOVCode: String {
        var cleaned = self.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
        if cleaned.hasPrefix("0V") {
            cleaned = "OV" + String(cleaned.dropFirst(2))
        }
        return cleaned
    }

    /// Kiểm tra Số CT (Mã hóa đơn BHX) hợp lệ: bắt đầu bằng "OV" và đủ 15–17 chữ số theo sau (chuẩn BHX 17 ký tự, VD: OV214355611103957)
    var isValidBHXInvoiceCode: Bool {
        let code = self.normalizedOVCode
        guard code.hasPrefix("OV") else { return false }
        let suffix = code.dropFirst(2)
        guard suffix.count >= 15 && suffix.count <= 17 else { return false }
        return suffix.allSatisfy { $0.isNumber }
    }

    /// Chuẩn hóa tên khách BHX: gộp khoảng trắng thừa + xóa lặp danh xưng ("Anh Anh Cường" -> "Anh Cường", "Chị Chị Xuân" -> "Chị Xuân")
    var cleanedBHXCustomerName: String {
        let collapsed = self
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty else { return "" }

        var words = collapsed.components(separatedBy: " ")
        let honorifics: Set<String> = ["anh", "chi", "co", "chu", "bac", "em", "ong", "ba"]
        while words.count >= 2 {
            let w0 = words[0].vietnameseNormalized
            let w1 = words[1].vietnameseNormalized
            if honorifics.contains(w0) && w0 == w1 {
                words.removeFirst()
            } else {
                break
            }
        }
        return words.joined(separator: " ")
    }

    /// Chuẩn hóa địa chỉ BHX: sửa "Tính " -> "Tỉnh ", xóa lặp đôi cụm cuối ("Phường Quy Nhơn Tây, Tỉnh Gia Lai, Phường Quy Nhơn Tây, Tỉnh Gia Lai")
    var cleanedBHXAddress: String {
        var text = self
            .replacingOccurrences(of: "Tính Gia Lai", with: "Tỉnh Gia Lai")
            .replacingOccurrences(of: "Tính Bình Định", with: "Tỉnh Bình Định")
            .replacingOccurrences(of: #"\bTính\s+"#, with: "Tỉnh ", options: .regularExpression)
            .replacingOccurrences(of: #",\s*,+"#, with: ", ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
        guard !text.isEmpty else { return "" }

        var parts = text
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 1. Xóa cụm lặp đôi liên tiếp ở cuối (VD: [..., "Phường Quy Nhơn Tây", "Tỉnh Gia Lai", "Phường Quy Nhơn Tây", "Tỉnh Gia Lai"])
        var changed = true
        while changed && parts.count >= 2 {
            changed = false
            let maxBlock = min(3, parts.count / 2)
            for blockLen in stride(from: maxBlock, through: 1, by: -1) {
                let tailA = parts[(parts.count - 2 * blockLen)..<(parts.count - blockLen)].map { $0.vietnameseNormalized }
                let tailB = parts[(parts.count - blockLen)..<parts.count].map { $0.vietnameseNormalized }
                if tailA == tailB {
                    parts.removeLast(blockLen)
                    changed = true
                    break
                }
            }
        }

        // 2. Xóa từng mảnh trùng hệt nhau liền kề
        var deduped: [String] = []
        for p in parts {
            if let last = deduped.last, last.vietnameseNormalized == p.vietnameseNormalized {
                continue
            }
            deduped.append(p)
        }
        text = deduped.joined(separator: ", ")
        return text
    }

    /// Lọc sạch chữ nút giao diện App BHX bị OCR dính vào ghi chú ("Chọn Bắt đầu giao • Chat với khách")
    var cleanedBHXNote: String {
        let lines = self.components(separatedBy: .newlines).compactMap { rawLine -> String? in
            let s = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { return nil }
            let n = s.vietnameseNormalized
            if n.contains("bat dau giao") || n.contains("chat voi khach") || n == "chon" || n.hasPrefix("chon ") {
                let stripped = s
                    .replacingOccurrences(of: #"(?i)chọn\s*"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"(?i)b[ắă]t\s*đầu\s*giao\s*"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"(?i)chat\s*với\s*khách\s*"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "•.()*-")))
                return stripped.isEmpty ? nil : stripped
            }
            return s
        }
        return lines.joined(separator: "\n")
    }
}

private enum BHXCachedFormatters {
    static let lock = NSLock()
    static let viLocale = Locale(identifier: "vi_VN")

    static let vnd: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "."
        return f
    }()

    static let shortDateTimeVN: DateFormatter = {
        let f = DateFormatter()
        f.locale = viLocale
        f.dateFormat = "dd/MM/yyyy HH:mm"
        return f
    }()

    static let shortTimeVN: DateFormatter = {
        let f = DateFormatter()
        f.locale = viLocale
        f.dateFormat = "HH:mm"
        return f
    }()

    static let shortDateVN: DateFormatter = {
        let f = DateFormatter()
        f.locale = viLocale
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

    static let iso8601 = ISO8601DateFormatter()

    static let bhxParsers: [DateFormatter] = {
        let formats = [
            "dd/MM/yyyy HH:mm",
            "dd/MM/yyyy H:mm",
            "dd-MM-yyyy HH:mm",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "dd/MM/yyyy"
        ]
        return formats.map { fmt in
            let f = DateFormatter()
            f.locale = viLocale
            f.dateFormat = fmt
            return f
        }
    }()
}

extension Int {
    /// Format tiền VNĐ: 101.000đ (dùng formatter đệm tĩnh nhanh hơn 100x khi cuộn danh sách)
    var vndFormatted: String {
        BHXCachedFormatters.lock.lock()
        let num = BHXCachedFormatters.vnd.string(from: NSNumber(value: self)) ?? "\(self)"
        BHXCachedFormatters.lock.unlock()
        return "\(num)đ"
    }
}

extension Date {
    var shortDateTimeVN: String {
        BHXCachedFormatters.lock.lock()
        let s = BHXCachedFormatters.shortDateTimeVN.string(from: self)
        BHXCachedFormatters.lock.unlock()
        return s
    }

    var shortTimeVN: String {
        BHXCachedFormatters.lock.lock()
        let s = BHXCachedFormatters.shortTimeVN.string(from: self)
        BHXCachedFormatters.lock.unlock()
        return s
    }

    var shortDateVN: String {
        BHXCachedFormatters.lock.lock()
        let s = BHXCachedFormatters.shortDateVN.string(from: self)
        BHXCachedFormatters.lock.unlock()
        return s
    }

    var iso8601String: String {
        BHXCachedFormatters.lock.lock()
        let s = BHXCachedFormatters.iso8601.string(from: self)
        BHXCachedFormatters.lock.unlock()
        return s
    }

    static func fromBHXString(_ text: String?) -> Date? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        BHXCachedFormatters.lock.lock()
        var parsed: Date? = nil
        for f in BHXCachedFormatters.bhxParsers {
            if let d = f.date(from: raw) {
                parsed = d
                break
            }
        }
        BHXCachedFormatters.lock.unlock()
        return parsed.map { sanitizeOCRReceiptDate($0) }
    }

    /// Tự động sửa lỗi OCR đọc nhầm năm trên hóa đơn nhiệt (VD: `09/12/2028` thay vì `09/12/2026` do số 6 bị mờ thành 8)
    private static func sanitizeOCRReceiptDate(_ parsed: Date, now: Date = Date()) -> Date {
        let cal = Calendar.current
        let twoDaysAhead = cal.date(byAdding: .day, value: 2, to: now) ?? now
        let oneYearAgo = cal.date(byAdding: .year, value: -1, to: now) ?? now
        guard parsed > twoDaysAhead || parsed < oneYearAgo else {
            return parsed
        }
        var comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: parsed)
        let currentYear = cal.component(.year, from: now)
        comps.year = currentYear
        if let fixed = cal.date(from: comps) {
            if fixed > twoDaysAhead {
                comps.year = currentYear - 1
                if let prevYearFixed = cal.date(from: comps) {
                    return prevYearFixed
                }
            }
            return fixed
        }
        return now
    }
}
