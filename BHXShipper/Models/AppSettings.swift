import Foundation

enum GeminiModelOption: String, CaseIterable, Identifiable {
    case flash38 = "gemini-3.8-flash"
    case flash36 = "gemini-3.6-flash"
    case gemini4Carbon = "gemini-4-carbon"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .flash38: return "Gemini 3.8 Flash (Khuyên dùng - Miễn phí & Nhanh)"
        case .flash36: return "Gemini 3.6 Flash"
        case .gemini4Carbon: return "Gemini 4 Carbon (Trả phí)"
        case .custom: return "Tự nhập tên model..."
        }
    }
}

struct AppSettings: Codable, Equatable {
    // Gemini API
    var geminiApiKey: String = ""
    var geminiModel: String = GeminiModelOption.flash38.rawValue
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
            return trimmed.isEmpty ? GeminiModelOption.flash38.rawValue : trimmed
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
              var decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        // Tự động nâng cấp các model cũ đã ngừng hỗ trợ (2.5 / 2.0) lên gemini-3.8-flash
        let deprecatedModels: Set<String> = ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
        if deprecatedModels.contains(decoded.geminiModel) {
            decoded.geminiModel = GeminiModelOption.flash38.rawValue
            decoded.save()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
