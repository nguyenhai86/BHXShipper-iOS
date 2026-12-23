import Foundation
import SwiftUI

/// Bảng Khách tiềm năng / Chào hàng (`customer_interests`) — Bảng thứ 7 chuẩn hóa với 2 Khóa ngoại:
/// - FK11: `customerId` -> `customers(id)` ON DELETE CASCADE
/// - FK12: `customerPhone` -> `customers(phone)` ON UPDATE CASCADE ON DELETE SET NULL
struct CustomerInterest: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var customerId: String? = nil
    var customerPhone: String? = nil
    var customerNameSnapshot: String = ""

    /// Tên món hàng hiển thị (VD: "Sữa chua", "Mì Hảo Hảo")
    var productName: String = ""
    /// Khóa chuẩn hóa không dấu để gom nhóm và chống trùng 1 khách - 1 món (VD: "sua chua")
    var productKey: String = ""
    /// Ghi chú sở thích ngắn (VD: "Ít đường, hay lấy 2 lốc")
    var note: String = ""
    /// Đánh dấu khách rất hay mua / ưu tiên gọi trước
    var isHighPriority: Bool = false
    /// Thời điểm gọi / nhắn Zalo mời gần nhất (tự chống gọi trùng trong ngày)
    var lastContactedAt: Date? = nil

    var syncStatus: SyncStatus = .pending
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    /// Chuẩn hóa tên món để gom nhóm (không dấu, viết thường, gom khoảng trắng)
    static func makeProductKey(from name: String) -> String {
        name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .vietnameseNormalized
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    var effectiveProductKey: String {
        let k = productKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return k.isEmpty ? Self.makeProductKey(from: productName) : k
    }

    var wasContactedToday: Bool {
        guard let dt = lastContactedAt else { return false }
        return Calendar.current.isDateInToday(dt)
    }

    /// Nhãn ngắn gọn hiển thị lần mời gần nhất
    var lastContactedLabel: String {
        guard let dt = lastContactedAt else { return "Chưa mời" }
        let cal = Calendar.current
        if cal.isDateInToday(dt) {
            return "Đã mời \(dt.shortTimeVN)"
        }
        if cal.isDateInYesterday(dt) {
            return "Mời hôm qua"
        }
        let startToday = cal.startOfDay(for: Date())
        let startThen = cal.startOfDay(for: dt)
        let days = cal.dateComponents([.day], from: startThen, to: startToday).day ?? 0
        if days > 0 {
            return "Mời \(days) ngày trước"
        }
        return dt.shortDateVN
    }
}

/// Nhóm món hàng dùng cho hàng chip lọc nhanh ở Tab Chào hàng
struct SalesProductGroup: Identifiable, Equatable {
    var id: String { productKey }
    let productKey: String
    let displayName: String
    let interestCount: Int
    let restockPromiseCount: Int

    var totalCount: Int { interestCount + restockPromiseCount }
}
