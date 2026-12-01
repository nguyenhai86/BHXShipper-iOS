import Foundation
import SwiftUI

enum LoyaltyBarcodeFormat: String, Codable, CaseIterable, Identifiable {
    case code128 = "CODE128"
    case qr = "QR"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .code128: return "Mã vạch (1D)"
        case .qr: return "QR Code (2D)"
        }
    }
}

enum CustomerSeverity: String, Codable, CaseIterable, Identifiable {
    case red = "red"
    case amber = "amber"
    case green = "green"
    case neutral = "neutral"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .red: return "Rủi ro"
        case .amber: return "Chú ý"
        case .green: return "Thân thiện"
        case .neutral: return "Thường"
        }
    }

    var shortName: String {
        switch self {
        case .red: return "Đỏ"
        case .amber: return "Chú ý"
        case .green: return "Tốt"
        case .neutral: return "Thường"
        }
    }

    var color: Color {
        switch self {
        case .red: return Color(red: 0.88, green: 0.17, blue: 0.17)
        case .amber: return Color(red: 0.90, green: 0.56, blue: 0.0)
        case .green: return Color(red: 0.12, green: 0.65, blue: 0.34)
        case .neutral: return .secondary
        }
    }

    var iconName: String {
        switch self {
        case .red: return "exclamationmark.triangle.fill"
        case .amber: return "exclamationmark.circle.fill"
        case .green: return "checkmark.seal.fill"
        case .neutral: return "person.fill"
        }
    }
}

/// Bảng Khách hàng (`customers`) — Khóa duy nhất theo `phone` (1 SĐT = 1 Khách hàng duy nhất)
struct Customer: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var name: String = ""
    var phone: String = ""
    var zaloName: String = ""
    var zaloLink: String = ""
    /// Cột chuẩn đánh dấu khách không dùng Zalo (bấm 1 chạm, đồng bộ SQLite & Supabase)
    var hasNoZalo: Bool = false
    var address: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var mapUrl: String = ""

    var note: String = ""
    var severity: CustomerSeverity = .neutral
    var aiWarningSummary: String = ""
    var tags: [String] = []

    /// Mã tích điểm (quét từ ảnh màn hình & tái tạo lại barcode sắc nét)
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
        if !trimmed.isEmpty { return trimmed }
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

    var hasWarning: Bool {
        severity == .red || severity == .amber || !tags.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static let defaultTags: [String] = [
        "Hay bùng hàng",
        "Khó tính",
        "Yêu cầu bỏ bọc",
        "Gọi trước",
        "Kiểm hàng kỹ",
        "Giao giờ HC",
        "Nhà chó dữ",
        "Khách quen",
        "Dễ tính",
        "Hay CK"
    ]
}
