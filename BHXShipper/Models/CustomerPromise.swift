import Foundation
import SwiftUI

/// Phân loại ghi chú Hẹn hàng / Nợ hàng của khách
enum CustomerPromiseKind: String, Codable, CaseIterable, Identifiable {
    /// Khách hẹn khi nào siêu thị có hàng thì gọi báo (VD: cô Thành chờ có sữa chua)
    case restockAlert = "HEN_CO_HANG"
    /// Đơn giao thiếu / shipper đang nợ hàng khách cần giao bù (VD: nợ 1 lốc sữa chua)
    case owedItem = "NO_HANG"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .restockAlert: return "Hẹn có hàng"
        case .owedItem: return "Nợ hàng khách"
        }
    }

    var shortLabel: String {
        switch self {
        case .restockAlert: return "Hẹn hàng"
        case .owedItem: return "Nợ hàng"
        }
    }

    var iconName: String {
        switch self {
        case .restockAlert: return "megaphone.fill"
        case .owedItem: return "shippingbox.fill"
        }
    }

    var color: Color {
        switch self {
        case .restockAlert: return .indigo
        case .owedItem: return .purple
        }
    }
}

/// Bảng Hẹn hàng & Nợ hàng (`customer_promises`) — Bảng thứ 6 chuẩn hóa với 3 Khóa ngoại:
/// - FK8: `customerId` -> `customers(id)` ON DELETE CASCADE
/// - FK9: `customerPhone` -> `customers(phone)` ON UPDATE CASCADE ON DELETE SET NULL
/// - FK10: `orderId` -> `orders(id)` ON DELETE SET NULL (gắn đơn bị thiếu/nợ hàng nếu có)
struct CustomerPromise: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var customerId: String? = nil
    var customerPhone: String? = nil
    var orderId: String? = nil

    var kind: CustomerPromiseKind = .restockAlert
    /// Tên món hàng khách hẹn / đang nợ (VD: "1 lốc sữa chua Vinamilk") — hỗ trợ tìm nhanh theo tên hàng!
    var itemName: String = ""
    var customerNameSnapshot: String = ""
    var note: String = ""
    /// Ngày hẹn dự kiến (tùy chọn)
    var dueDate: Date? = nil
    var isCompleted: Bool = false
    var completedAt: Date? = nil

    var syncStatus: SyncStatus = .pending
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var isOpen: Bool { !isCompleted }
}
