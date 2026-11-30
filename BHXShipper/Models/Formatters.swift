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
}

extension Int {
    /// Format tiền VNĐ: 101.000đ
    var vndFormatted: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        let num = formatter.string(from: NSNumber(value: self)) ?? "\(self)"
        return "\(num)đ"
    }
}

extension Date {
    var shortDateTimeVN: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yyyy HH:mm"
        return f.string(from: self)
    }

    var shortTimeVN: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "HH:mm"
        return f.string(from: self)
    }

    var shortDateVN: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yyyy"
        return f.string(from: self)
    }

    var iso8601String: String {
        ISO8601DateFormatter().string(from: self)
    }

    static func fromBHXString(_ text: String?) -> Date? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let formats = [
            "dd/MM/yyyy HH:mm",
            "dd/MM/yyyy H:mm",
            "dd-MM-yyyy HH:mm",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "dd/MM/yyyy"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        for fmt in formats {
            formatter.dateFormat = fmt
            if let date = formatter.date(from: raw) {
                return date
            }
        }
        return nil
    }
}
