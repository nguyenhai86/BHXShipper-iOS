import Foundation

enum GeminiModelOption: String, CaseIterable, Identifiable {
    case flash38 = "gemini-3.8-flash"
    case flashLite25 = "gemini-2.5-flash-lite"
    case flash36 = "gemini-3.6-flash"
    case gemini4Carbon = "gemini-4-carbon"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .flash38: return "Gemini 3.8 Flash (Khuyên dùng - Miễn phí)"
        case .flashLite25: return "Gemini 2.5 Flash-Lite (Nhiều lượt miễn phí)"
        case .flash36: return "Gemini 3.6 Flash"
        case .gemini4Carbon: return "Gemini 4 Carbon (Trả phí)"
        case .custom: return "Tự nhập tên model..."
        }
    }
}

struct AppSettings: Codable, Equatable {
    // Gemini API (Hỗ trợ dán 1 hoặc NHIỀU API Key mỗi dòng 1 key để tự xoay vòng khi dính 429!)
    var geminiApiKey: String = ""
    var geminiModel: String = GeminiModelOption.flash38.rawValue
    var customGeminiModel: String = ""
    /// Bật để ưu tiên đọc trực tiếp bằng Apple Vision trên iPhone (0 tốn token, không giới hạn lượt/ngày)
    var preferOfflineOCR: Bool = false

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

    init() {}

    /// Decoder tương thích ngược để nâng cấp bản mới KHÔNG BAO GIỜ làm mất API Key & cấu hình Supabase cũ!
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        geminiApiKey = (try? c.decodeIfPresent(String.self, forKey: .geminiApiKey)) ?? ""
        geminiModel = (try? c.decodeIfPresent(String.self, forKey: .geminiModel)) ?? GeminiModelOption.flash38.rawValue
        customGeminiModel = (try? c.decodeIfPresent(String.self, forKey: .customGeminiModel)) ?? ""
        preferOfflineOCR = (try? c.decodeIfPresent(Bool.self, forKey: .preferOfflineOCR)) ?? false
        cloudSyncEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .cloudSyncEnabled)) ?? false
        supabaseUrl = (try? c.decodeIfPresent(String.self, forKey: .supabaseUrl)) ?? ""
        supabaseAnonKey = (try? c.decodeIfPresent(String.self, forKey: .supabaseAnonKey)) ?? ""
        syncWifiOnly = (try? c.decodeIfPresent(Bool.self, forKey: .syncWifiOnly)) ?? true
        nightSyncEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .nightSyncEnabled)) ?? true
        nightSyncHour = (try? c.decodeIfPresent(Int.self, forKey: .nightSyncHour)) ?? 23
        nightSyncMinute = (try? c.decodeIfPresent(Int.self, forKey: .nightSyncMinute)) ?? 0
        lastSyncDate = try? c.decodeIfPresent(Date.self, forKey: .lastSyncDate)
        savedCashierNames = (try? c.decodeIfPresent([String].self, forKey: .savedCashierNames)) ?? []
        customCustomerTags = (try? c.decodeIfPresent([String].self, forKey: .customCustomerTags)) ?? []
    }

    /// Tách danh sách nhiều Gemini API Key (mỗi dòng 1 key hoặc cách nhau bằng dấu phẩy)
    var geminiApiKeys: [String] {
        geminiApiKey
            .components(separatedBy: CharacterSet(charactersIn: "\n,; "))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var activeGeminiModel: String {
        if geminiModel == GeminiModelOption.custom.rawValue {
            let trimmed = customGeminiModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? GeminiModelOption.flash38.rawValue : trimmed
        }
        return geminiModel
    }

    /// Chuỗi model dự phòng tự động thử tiếp khi dính 429 (hết quota 20 lượt/ngày) hoặc 404
    var fallbackModelChain: [String] {
        var list = [activeGeminiModel]
        let backups = [
            "gemini-3.8-flash",
            "gemini-2.5-flash-lite",
            "gemini-3.6-flash",
            "gemini-2.5-flash"
        ]
        for m in backups where !list.contains(m) {
            list.append(m)
        }
        return list
    }

    var isGeminiConfigured: Bool {
        !geminiApiKeys.isEmpty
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
