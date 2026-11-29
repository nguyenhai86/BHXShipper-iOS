import Foundation

enum GeminiModelOption: String, CaseIterable, Identifiable {
    case flash25 = "gemini-2.5-flash"
    case pro25 = "gemini-2.5-pro"
    case flash20 = "gemini-2.0-flash"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .flash25: return "Gemini 2.5 Flash (Khuyên dùng - Miễn phí & Nhanh)"
        case .pro25: return "Gemini 2.5 Pro (Chính xác cao - Trả phí)"
        case .flash20: return "Gemini 2.0 Flash"
        case .custom: return "Tự nhập tên model..."
        }
    }
}

struct AppSettings: Codable, Equatable {
    // Gemini API
    var geminiApiKey: String = ""
    var geminiModel: String = GeminiModelOption.flash25.rawValue
    var customGeminiModel: String = ""

    // Supabase Cloud (mặc định tắt, bật sau trong Cài đặt)
    var cloudSyncEnabled: Bool = false
    var supabaseUrl: String = ""
    var supabaseAnonKey: String = ""
    var syncWifiOnly: Bool = true
    var nightSyncEnabled: Bool = true
    var nightSyncHour: Int = 23
    var nightSyncMinute: Int = 0
    var lastSyncDate: Date? = nil

    // Danh sách tên thu ngân hay giao (để bấm chọn 1 chạm)
    var savedCashierNames: [String] = []
    // Danh sách nhãn khách hàng tự thêm
    var customCustomerTags: [String] = []

    var activeGeminiModel: String {
        if geminiModel == GeminiModelOption.custom.rawValue {
            let trimmed = customGeminiModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? GeminiModelOption.flash25.rawValue : trimmed
        }
        return geminiModel
    }

    var isGeminiConfigured: Bool {
        !geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isSupabaseConfigured: Bool {
        cloudSyncEnabled
            && !supabaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static let storageKey = "bhx_shipper_app_settings_v1"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
