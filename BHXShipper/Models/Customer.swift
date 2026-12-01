import Foundation
import SwiftUI

enum CustomerSeverity: String, Codable, CaseIterable, Identifiable {
    case red = "red"
    case amber = "amber"
    case green = "green"
    case neutral = "neutral"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .red: return "Cảnh báo cao (Đỏ)"
        case .amber: return "Cần chú ý (Cam)"
        case .green: return "Khách tốt (Xanh)"
        case .neutral: return "Bình thường"
        }
    }

    var shortName: String {
        switch self {
        case .red: return "Cảnh báo đỏ"
        case .amber: return "Cần chú ý"
        case .green: return "Khách tốt"
        case .neutral: return "Bình thường"
        }
    }

    var color: Color {
        switch self {
        case .red: return .red
        case .amber: return .orange
        case .green: return .green
        case .neutral: return .gray
        }
    }

    var iconName: String {
        switch self {
        case .red: return "exclamationmark.triangle.fill"
        case .amber: return "exclamationmark.circle.fill"
        case .green: return "hand.thumbsup.fill"
        case .neutral: return "person.fill"
        }
    }
}

struct Customer: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var name: String = ""
    var phone: String = ""
    var zaloName: String = ""
    var zaloLink: String = ""
    var address: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var mapUrl: String = ""

    /// Ghi chú tự do của shipper
    var note: String = ""
    /// Mức độ màu do AI tự phân tích từ note (có thể chỉnh tay)
    var severity: CustomerSeverity = .neutral
    /// Câu cảnh báo ngắn 1 dòng do AI tóm tắt
    var aiWarningSummary: String = ""
    /// Danh sách nhãn nhanh
    var tags: [String] = []

    /// Danh sách đường dẫn ảnh nhà khách lưu trên iPhone & Cloud
    var houseImageLocalPaths: [String] = []
    var houseImageCloudUrls: [String] = []

    /// Mã tích điểm khách hàng (đọc từ ảnh chụp màn hình chứa barcode & tái tạo lại barcode sắc nét)
    var loyaltyBarcode: String = ""
    var loyaltyBarcodeFormat: LoyaltyBarcodeFormat = .code128

    var syncStatus: SyncStatus = .pending
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var normalizedPhone: String {
        phone.normalizedVNPhone
    }

    var phoneLast4: String {
        phone.phoneLast4
    }

    var effectiveZaloURL: String {
        let trimmed = zaloLink.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        let cleanPhone = normalizedPhone
        return cleanPhone.isEmpty ? "" : "https://zalo.me/\(cleanPhone)"
    }

    var hasCoordinates: Bool {
        latitude != nil && longitude != nil
    }

    var coordinateDisplay: String? {
        guard let lat = latitude, let lng = longitude else { return nil }
        return String(format: "%.6f, %.6f", lat, lng)
    }

    static let noZaloTag = "Không có Zalo"

    var hasNoZalo: Bool {
        tags.contains(Self.noZaloTag)
    }

    var hasWarning: Bool {
        let nonZaloTags = tags.filter { $0 != Self.noZaloTag }
        return severity == .red || severity == .amber || !nonZaloTags.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static let defaultTags: [String] = [
        "Hay bùng hàng",
        "Khó tính",
        "Yêu cầu bỏ bọc",
        "Gọi trước khi giao",
        "Kiểm hàng kỹ",
        "Giao giờ hành chính",
        "Nhà chó dữ",
        "Khách quen",
        "Dễ tính",
        "Hay chuyển khoản"
    ]
}
