import Foundation

enum AIKeyProvider: String, Codable, Equatable {
    case gemini = "gemini"
    case openRouter = "openrouter"
    case groq = "groq"
    case openAI = "openai"

    var label: String {
        switch self {
        case .gemini: return "Gemini"
        case .openRouter: return "OpenRouter"
        case .groq: return "Groq"
        case .openAI: return "ChatGPT"
        }
    }

    var isOpenAICompatible: Bool {
        self != .gemini
    }
}

enum GeminiModelOption: String, CaseIterable, Identifiable {
    case flashLite35 = "gemini-3.5-flash-lite"
    case flash38 = "gemini-3.8-flash"
    case flash36 = "gemini-3.6-flash"
    case flash25 = "gemini-2.5-flash"
    case flashLite25 = "gemini-2.5-flash-lite"
    case gemini4Carbon = "gemini-4-carbon"
    case openRouterFreeAuto = "openrouter/free"
    case openRouterGemma4_31B = "google/gemma-4-31b-it:free"
    case openRouterGemma4_26B = "google/gemma-4-26b-a4b-it:free"
    case openRouterNemotronVL = "nvidia/nemotron-3.5-super-vl:free"
    case groqQwen38 = "qwen/qwen3.8-27b"
    case gpt4oMini = "gpt-4o-mini"
    case gpt41Mini = "gpt-4.1-mini"
    case gpt4o = "gpt-4o"
    case gpt41 = "gpt-4.1"
    case custom = "custom"

    var id: String { rawValue }

    var isOpenAI: Bool {
        let lower = rawValue.lowercased()
        return lower.hasPrefix("gpt-") || lower.hasPrefix("o4-") || lower.hasPrefix("o3-") || lower.hasPrefix("chatgpt-")
    }

    var displayName: String {
        switch self {
        case .flashLite35: return "Gemini 3.5 Flash-Lite (Khuyên dùng - 15 RPM)"
        case .flash38: return "Gemini 3.8 Flash (5 RPM / 20 ngày)"
        case .flash36: return "Gemini 3.6 Flash (5 RPM / 20 ngày)"
        case .flash25: return "Gemini 2.5 Flash"
        case .flashLite25: return "Gemini 2.5 Flash-Lite (Key cũ)"
        case .gemini4Carbon: return "Gemini 4 Carbon (Trả phí)"
        case .openRouterFreeAuto: return "OpenRouter Free Auto (Tự chọn Vision miễn phí)"
        case .openRouterGemma4_31B: return "OpenRouter Gemma 4 31B (Vision miễn phí)"
        case .openRouterGemma4_26B: return "OpenRouter Gemma 4 26B (Vision miễn phí)"
        case .openRouterNemotronVL: return "OpenRouter Nemotron 3.5 VL (Vision miễn phí)"
        case .groqQwen38: return "Groq Qwen 3.8 27B (Vision miễn phí - Siêu nhanh)"
        case .gpt4oMini: return "ChatGPT 4o-mini (OpenAI - Trả phí)"
        case .gpt41Mini: return "ChatGPT 4.1-mini (OpenAI - Trả phí)"
        case .gpt4o: return "ChatGPT 4o (OpenAI - Trả phí)"
        case .gpt41: return "ChatGPT 4.1 (OpenAI - Trả phí)"
        case .custom: return "Tự nhập tên model..."
        }
    }

    var shortLabel: String {
        switch self {
        case .flashLite35: return "3.5 Flash-Lite"
        case .flash38: return "3.8 Flash"
        case .flash36: return "3.6 Flash"
        case .flash25: return "2.5 Flash"
        case .flashLite25: return "2.5 Flash-Lite"
        case .gemini4Carbon: return "4 Carbon"
        case .openRouterFreeAuto: return "OR Free Auto"
        case .openRouterGemma4_31B: return "OR Gemma4 31B"
        case .openRouterGemma4_26B: return "OR Gemma4 26B"
        case .openRouterNemotronVL: return "OR Nemotron VL"
        case .groqQwen38: return "Groq Qwen3.8"
        case .gpt4oMini: return "GPT-4o mini"
        case .gpt41Mini: return "GPT-4.1 mini"
        case .gpt4o: return "GPT-4o"
        case .gpt41: return "GPT-4.1"
        case .custom: return "Tự nhập"
        }
    }
}

/// Cấu hình riêng cho TỪNG AI API Key (Hỗ trợ Gemini `AIza...`, OpenRouter `sk-or-v1-...`, Groq `gsk_...`, ChatGPT `sk-...`)
struct GeminiAPIKeyEntry: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var name: String = ""
    var apiKey: String = ""
    var model: String = GeminiModelOption.flashLite35.rawValue
    var customModel: String = ""
    var isEnabled: Bool = true

    var cleanedKey: String {
        apiKey.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    /// Tự nhận diện hãng AI theo tiền tố API Key (QUAN TRỌNG: kiểm tra `sk-or-` trước `sk-`!)
    var provider: AIKeyProvider {
        let keyLower = cleanedKey.lowercased()
        if keyLower.hasPrefix("sk-or-") { return .openRouter }
        if keyLower.hasPrefix("gsk_") { return .groq }
        if keyLower.hasPrefix("sk-") { return .openAI }
        if keyLower.hasPrefix("aiza") { return .gemini }

        let modLower = rawSelectedModel.lowercased()
        if modLower == "openrouter/free" || modLower.hasSuffix(":free") || modLower.contains("/") && !modLower.hasPrefix("qwen/") {
            return .openRouter
        }
        if modLower.hasPrefix("qwen/") || modLower.hasPrefix("llama-") {
            return .groq
        }
        if modLower.hasPrefix("gpt-") || modLower.hasPrefix("o4-") || modLower.hasPrefix("o3-") || modLower.hasPrefix("chatgpt-") {
            return .openAI
        }
        return .gemini
    }

    var isOpenAI: Bool { provider == .openAI }
    var isOpenRouter: Bool { provider == .openRouter }
    var isGroq: Bool { provider == .groq }
    var isOpenAICompatible: Bool { provider.isOpenAICompatible }

    var providerLabel: String {
        provider.label
    }

    private var rawSelectedModel: String {
        if model == GeminiModelOption.custom.rawValue {
            return customModel.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var effectiveModel: String {
        let chosen = rawSelectedModel
        let lower = chosen.lowercased()
        switch provider {
        case .openRouter:
            if lower.isEmpty || (!lower.contains("/") && !lower.hasSuffix(":free")) {
                return GeminiModelOption.openRouterFreeAuto.rawValue
            }
            return chosen
        case .groq:
            if lower.isEmpty || lower.contains("gemini") || lower.hasPrefix("gpt-") || lower.hasSuffix(":free") || lower == "openrouter/free" {
                return GeminiModelOption.groqQwen38.rawValue
            }
            return chosen
        case .openAI:
            if lower.isEmpty || lower.contains("gemini") || lower.contains("/") {
                return GeminiModelOption.gpt4oMini.rawValue
            }
            return chosen
        case .gemini:
            if lower.isEmpty || lower.contains("/") || lower.hasPrefix("gpt-") || lower.hasPrefix("o4-") || lower.hasPrefix("o3-") {
                return GeminiModelOption.flashLite35.rawValue
            }
            return chosen
        }
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let suffix = cleanedKey.count >= 4 ? String(cleanedKey.suffix(4)) : cleanedKey
        return suffix.isEmpty ? "Key chưa đặt tên" : "\(providerLabel) •••\(suffix)"
    }

    var maskedKeyPreview: String {
        let k = cleanedKey
        guard k.count > 10 else { return k.isEmpty ? "Chưa nhập key" : k }
        return "\(k.prefix(7))••••\(k.suffix(4))"
    }

    var isValid: Bool {
        isEnabled && !cleanedKey.isEmpty
    }
}

/// 3 phong cách giao diện Hyper-Aurora V8 đồng bộ thẩm mỹ với bản Web Laptop
enum VisualVibeOption: String, CaseIterable, Identifiable, Codable {
    case cyber = "cyber"
    case hyper = "hyper"
    case aurora = "aurora"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cyber: return "Cyber Ảo Ma"
        case .hyper: return "Hyper Neon"
        case .aurora: return "Pha Lê Sáng"
        }
    }

    var shortLabel: String {
        switch self {
        case .cyber: return "Cyber"
        case .hyper: return "Hyper"
        case .aurora: return "Pha Lê"
        }
    }

    var subtitle: String {
        switch self {
        case .cyber: return "Vũ trụ cực quang Cyan · Emerald · Violet"
        case .hyper: return "Đêm Neon Hồng Tím · Viền Hologram rực rỡ"
        case .aurora: return "Kính Pha Lê sáng rõ nét ngoài trời nắng"
        }
    }

    var iconName: String {
        switch self {
        case .cyber: return "sparkles"
        case .hyper: return "flame.fill"
        case .aurora: return "sun.max.fill"
        }
    }

    var isDark: Bool {
        self != .aurora
    }

    var next: VisualVibeOption {
        switch self {
        case .cyber: return .hyper
        case .hyper: return .aurora
        case .aurora: return .cyber
        }
    }
}

struct AppSettings: Codable, Equatable {
    // Danh sách nhiều Gemini API Key (mỗi Key có Tên + API Key + Loại Model riêng!)
    var geminiKeyEntries: [GeminiAPIKeyEntry] = []

    // Giữ lại trường cũ để tương thích ngược tuyệt đối với dữ liệu đang lưu trên iPhone
    var geminiApiKey: String = ""
    var geminiModel: String = GeminiModelOption.flash38.rawValue
    var customGeminiModel: String = ""

    /// Bật để ưu tiên đọc trực tiếp bằng Apple Vision trên iPhone (0 tốn token, không giới hạn lượt/ngày)
    var preferOfflineOCR: Bool = false

    /// Ép 100% toàn bộ kết nối mạng của app đi qua 4G/5G (chặn Wi-Fi yếu ở siêu thị)
    var forceCellularOnly: Bool = true

    // Supabase Cloud (mặc định tắt, bật sau trong Cài đặt)
    var cloudSyncEnabled: Bool = false
    var supabaseUrl: String = ""
    var supabaseAnonKey: String = ""
    var syncWifiOnly: Bool = false
    var nightSyncEnabled: Bool = true
    var nightSyncHour: Int = 23
    var nightSyncMinute: Int = 0
    var lastSyncDate: Date? = nil

    // Nhắc thu tiền khách chưa trả (Local Push Notification hằng ngày trên iPhone)
    var debtReminderEnabled: Bool = true
    var debtReminderHour: Int = 21
    var debtReminderMinute: Int = 0

    // Đồng bộ danh bạ khách hàng BHX sang Danh bạ iPhone (Thêm / Sửa / Xóa tự động)
    var phoneContactsSyncEnabled: Bool = true

    // Danh sách tên thu ngân hay giao (để bấm chọn 1 chạm)
    var savedCashierNames: [String] = []
    // Danh sách nhãn khách hàng tự thêm
    var customCustomerTags: [String] = []

    // V6.0: Buồng lái & Công cụ ca làm việc (Lưu cục bộ, tương thích ngược 100%)
    var dailyOrderGoal: Int = 20
    var estimatedBonusPerOrder: Int = 0
    var openingChangeFund: Int = 0
    var zaloTemplates: [ZaloQuickTemplate] = ZaloQuickTemplate.defaults

    // V8.0: Giao diện Hyper-Aurora (Cyber Ảo Ma / Hyper Neon / Pha Lê Sáng) & Chế độ Siêu Nhẹ tiết kiệm pin
    var visualVibe: VisualVibeOption = .cyber
    var liteModeEnabled: Bool = false

    // V8.1: Tọa độ siêu thị BHX để tự động đo quãng đường thực tế bằng Apple MapKit (phản ánh lệch km)
    var storeName: String = ""
    var storeLatitude: Double? = nil
    var storeLongitude: Double? = nil

    // V8.2: Mã PIN riêng mở khóa kho cấu hình Cloudflare KV (chỉ lưu cục bộ trên máy, KHÔNG xuất ra code/log)
    var cloudSyncPin: String = ""

    var hasStoreLocation: Bool {
        guard let lat = storeLatitude, let lng = storeLongitude else { return false }
        return lat != 0 || lng != 0
    }

    var storeCoordinateDisplay: String {
        guard let lat = storeLatitude, let lng = storeLongitude else { return "Chưa lưu" }
        return String(format: "%.5f, %.5f", lat, lng)
    }

    init() {}

    /// Decoder tương thích ngược: tự động chuyển đổi API Key cũ sang danh sách `geminiKeyEntries` mà KHÔNG mất key đã lưu!
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        geminiKeyEntries = (try? c.decodeIfPresent([GeminiAPIKeyEntry].self, forKey: .geminiKeyEntries)) ?? []
        geminiApiKey = (try? c.decodeIfPresent(String.self, forKey: .geminiApiKey)) ?? ""
        geminiModel = (try? c.decodeIfPresent(String.self, forKey: .geminiModel)) ?? GeminiModelOption.flash38.rawValue
        customGeminiModel = (try? c.decodeIfPresent(String.self, forKey: .customGeminiModel)) ?? ""
        preferOfflineOCR = (try? c.decodeIfPresent(Bool.self, forKey: .preferOfflineOCR)) ?? false
        forceCellularOnly = (try? c.decodeIfPresent(Bool.self, forKey: .forceCellularOnly)) ?? true
        cloudSyncEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .cloudSyncEnabled)) ?? false
        supabaseUrl = (try? c.decodeIfPresent(String.self, forKey: .supabaseUrl)) ?? ""
        supabaseAnonKey = (try? c.decodeIfPresent(String.self, forKey: .supabaseAnonKey)) ?? ""
        syncWifiOnly = (try? c.decodeIfPresent(Bool.self, forKey: .syncWifiOnly)) ?? false
        nightSyncEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .nightSyncEnabled)) ?? true
        nightSyncHour = (try? c.decodeIfPresent(Int.self, forKey: .nightSyncHour)) ?? 23
        nightSyncMinute = (try? c.decodeIfPresent(Int.self, forKey: .nightSyncMinute)) ?? 0
        lastSyncDate = try? c.decodeIfPresent(Date.self, forKey: .lastSyncDate)
        debtReminderEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .debtReminderEnabled)) ?? true
        debtReminderHour = (try? c.decodeIfPresent(Int.self, forKey: .debtReminderHour)) ?? 21
        debtReminderMinute = (try? c.decodeIfPresent(Int.self, forKey: .debtReminderMinute)) ?? 0
        phoneContactsSyncEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .phoneContactsSyncEnabled)) ?? true
        savedCashierNames = (try? c.decodeIfPresent([String].self, forKey: .savedCashierNames)) ?? []
        customCustomerTags = (try? c.decodeIfPresent([String].self, forKey: .customCustomerTags)) ?? []
        dailyOrderGoal = (try? c.decodeIfPresent(Int.self, forKey: .dailyOrderGoal)) ?? 20
        estimatedBonusPerOrder = (try? c.decodeIfPresent(Int.self, forKey: .estimatedBonusPerOrder)) ?? 0
        openingChangeFund = (try? c.decodeIfPresent(Int.self, forKey: .openingChangeFund)) ?? 0
        if let decodedTemplates = try? c.decodeIfPresent([ZaloQuickTemplate].self, forKey: .zaloTemplates) {
            zaloTemplates = decodedTemplates
        } else {
            zaloTemplates = ZaloQuickTemplate.defaults
        }
        visualVibe = (try? c.decodeIfPresent(VisualVibeOption.self, forKey: .visualVibe)) ?? .cyber
        liteModeEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .liteModeEnabled)) ?? false
        storeName = (try? c.decodeIfPresent(String.self, forKey: .storeName)) ?? ""
        storeLatitude = try? c.decodeIfPresent(Double.self, forKey: .storeLatitude)
        storeLongitude = try? c.decodeIfPresent(Double.self, forKey: .storeLongitude)
        cloudSyncPin = (try? c.decodeIfPresent(String.self, forKey: .cloudSyncPin)) ?? ""

        // Tự động di chuyển các Key cũ (nếu chưa có trong danh sách mới)
        if geminiKeyEntries.isEmpty && !geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let legacyList = geminiApiKey
                .components(separatedBy: CharacterSet(charactersIn: "\n,; "))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let migratedModel = (geminiModel == "gemini-2.5-pro" || geminiModel == "gemini-2.0-flash")
                ? GeminiModelOption.flash38.rawValue
                : geminiModel
            geminiKeyEntries = legacyList.enumerated().map { idx, key in
                GeminiAPIKeyEntry(
                    name: legacyList.count == 1 ? "Key chính" : "Key #\(idx + 1)",
                    apiKey: key,
                    model: migratedModel,
                    customModel: customGeminiModel,
                    isEnabled: true
                )
            }
        }
    }

    /// Danh sách các Key đang bật & hợp lệ (dùng cho xoay vòng đa luồng)
    var activeGeminiKeyEntries: [GeminiAPIKeyEntry] {
        let valid = geminiKeyEntries.filter { $0.isValid }
        if !valid.isEmpty { return valid }

        // Fallback nếu dữ liệu cũ chưa kịp migrate
        let legacyKeys = geminiApiKey
            .components(separatedBy: CharacterSet(charactersIn: "\n,; "))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return legacyKeys.enumerated().map { idx, key in
            GeminiAPIKeyEntry(
                name: "Key #\(idx + 1)",
                apiKey: key,
                model: geminiModel,
                customModel: customGeminiModel,
                isEnabled: true
            )
        }
    }

    /// Danh sách chuỗi API Key đang hoạt động
    var geminiApiKeys: [String] {
        activeGeminiKeyEntries.map { $0.cleanedKey }
    }

    var activeGeminiModel: String {
        if let first = activeGeminiKeyEntries.first {
            return first.effectiveModel
        }
        if geminiModel == GeminiModelOption.custom.rawValue {
            let trimmed = customGeminiModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? GeminiModelOption.flash38.rawValue : trimmed
        }
        return geminiModel
    }

    /// Chuỗi model Gemini dự phòng (ưu tiên dòng Flash-Lite 15 RPM / 500 ngày lên trước để không bị nghẽn 5 RPM)
    var fallbackModelChain: [String] {
        var list: [String] = []
        let highQuotaFirst = [
            "gemini-3.5-flash-lite",
            "gemini-2.5-flash-lite"
        ]
        for m in highQuotaFirst where !list.contains(m) {
            list.append(m)
        }
        for entry in activeGeminiKeyEntries where entry.provider == .gemini {
            let m = entry.effectiveModel
            if !list.contains(m) { list.append(m) }
        }
        let backups = [
            "gemini-3-flash-preview",
            "gemini-3.8-flash",
            "gemini-3.6-flash",
            "gemini-2.5-flash"
        ]
        for m in backups where !list.contains(m) {
            list.append(m)
        }
        return list
    }

    /// Chuỗi model OpenRouter Vision miễn phí dự phòng cho các key `sk-or-v1-...`
    var openRouterFallbackModelChain: [String] {
        var list: [String] = []
        for entry in activeGeminiKeyEntries where entry.provider == .openRouter {
            let m = entry.effectiveModel
            if !list.contains(m) { list.append(m) }
        }
        let backups = [
            "openrouter/free",
            "google/gemma-4-31b-it:free",
            "google/gemma-4-26b-a4b-it:free",
            "nvidia/nemotron-3.5-super-vl:free",
            "particle-ai/particle-1:free"
        ]
        for m in backups where !list.contains(m) {
            list.append(m)
        }
        return list
    }

    /// Chuỗi model Groq Vision miễn phí dự phòng cho các key `gsk_...`
    var groqFallbackModelChain: [String] {
        var list: [String] = []
        for entry in activeGeminiKeyEntries where entry.provider == .groq {
            let m = entry.effectiveModel
            if !list.contains(m) { list.append(m) }
        }
        let backups = ["qwen/qwen3.8-27b"]
        for m in backups where !list.contains(m) {
            list.append(m)
        }
        return list
    }

    /// Chuỗi model OpenAI/ChatGPT dự phòng cho các key `sk-...`
    var openAIFallbackModelChain: [String] {
        var list: [String] = []
        for entry in activeGeminiKeyEntries where entry.provider == .openAI {
            let m = entry.effectiveModel
            if !list.contains(m) { list.append(m) }
        }
        let backups = ["gpt-4o-mini", "gpt-4.1-mini", "gpt-4o"]
        for m in backups where !list.contains(m) {
            list.append(m)
        }
        return list
    }

    func fallbackModels(for provider: AIKeyProvider) -> [String] {
        switch provider {
        case .gemini: return fallbackModelChain
        case .openRouter: return openRouterFallbackModelChain
        case .groq: return groqFallbackModelChain
        case .openAI: return openAIFallbackModelChain
        }
    }

    var isGeminiConfigured: Bool {
        !activeGeminiKeyEntries.isEmpty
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
        let deprecatedModels: Set<String> = ["gemini-2.5-pro", "gemini-2.0-flash"]
        var migrated = false
        if deprecatedModels.contains(decoded.geminiModel) {
            decoded.geminiModel = GeminiModelOption.flash38.rawValue
            migrated = true
        }
        if migrated {
            decoded.save()
        }
        return decoded
    }

    func save() {
        var copy = self
        // Đồng bộ lại trường legacy để đảm bảo tương thích ngược
        copy.geminiApiKey = copy.activeGeminiKeyEntries.map { $0.cleanedKey }.joined(separator: "\n")
        if let first = copy.activeGeminiKeyEntries.first {
            copy.geminiModel = first.model
            copy.customGeminiModel = first.customModel
        }
        if let data = try? JSONEncoder().encode(copy) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
        CellularHTTPClient.shared.forceCellularOnly = copy.forceCellularOnly
    }

    // MARK: - Đồng bộ Cài đặt 2 chiều Web Laptop ↔ iPhone (Cloudflare KV & Mã BHXCFG1/2)

    static let cloudflareConfigEndpoint = "https://bhx-hai86-ship.pages.dev/api/cloud-config"
    private static let cloudflareBrowserUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 BHXShipper/5.0"

    struct WebConfigKeyItem: Codable {
        let id: String?
        let name: String?
        let apiKey: String?
        let model: String?
        let isEnabled: Bool?
    }

    struct WebConfigTemplateItem: Codable {
        let id: String?
        let title: String?
        let category: String?
        let body: String?
    }

    struct WebConfigTransferPayload: Codable {
        let v: Int?
        let supabaseUrl: String?
        let supabaseAnonKey: String?
        let cloudSyncEnabled: Bool?
        let geminiKeyEntries: [WebConfigKeyItem]?
        let zaloTemplates: [WebConfigTemplateItem]?
        let dailyOrderGoal: Int?
        let estimatedBonusPerOrder: Int?
        let openingChangeFund: Int?
        let theme: String?
        let updatedAt: String?
    }

    struct WebConfigImportSummary {
        let supabaseConfigured: Bool
        let totalKeys: Int
        let enabledKeys: Int
        let templateCount: Int
        let updatedAt: String?
    }

    enum WebConfigTransferError: LocalizedError {
        case emptyInput
        case invalidFormat
        case decompressFailed
        case decodeFailed
        case cloudflareUnavailable
        case cloudflareEmpty
        case pinRequired(String)
        case httpError(Int, String)

        var errorDescription: String? {
            switch self {
            case .emptyInput:
                return "Mã cấu hình đang trống."
            case .invalidFormat:
                return "Mã không hợp lệ. Mã đúng bắt đầu bằng BHXCFG1:, BHXCFG2: hoặc là Link #setup=..."
            case .decompressFailed:
                return "Không giải nén được mã BHXCFG2 (có thể bị thiếu ký tự khi copy)."
            case .decodeFailed:
                return "Không đọc được dữ liệu JSON cấu hình từ Web."
            case .cloudflareUnavailable:
                return "Kho cấu hình Cloudflare KV hiện chưa sẵn sàng."
            case .cloudflareEmpty:
                return "Chưa có bản lưu nào trên Cloudflare KV. Hãy vào Web → Cài đặt → bấm 'Lưu toàn bộ Key & Mẫu Zalo lên Cloudflare' trước."
            case .pinRequired(let msg):
                return msg.isEmpty ? "Cần nhập đúng mã PIN đồng bộ Cloudflare trước khi tải/đẩy cài đặt." : msg
            case .httpError(let code, let msg):
                return msg.isEmpty ? "Lỗi máy chủ Cloudflare (HTTP \(code))." : "HTTP \(code): \(msg)"
            }
        }
    }

    private func buildWebConfigPayload() -> WebConfigTransferPayload {
        let sourceEntries: [GeminiAPIKeyEntry]
        let nonEmptyStored = geminiKeyEntries.filter { !$0.cleanedKey.isEmpty }
        if !nonEmptyStored.isEmpty {
            sourceEntries = nonEmptyStored
        } else {
            sourceEntries = activeGeminiKeyEntries
        }

        let cleanKeys = sourceEntries.map { entry in
            WebConfigKeyItem(
                id: entry.id,
                name: entry.displayName,
                apiKey: entry.cleanedKey,
                model: entry.effectiveModel,
                isEnabled: entry.isEnabled
            )
        }
        let cleanTemplates = zaloTemplates.map { tpl in
            WebConfigTemplateItem(
                id: tpl.id,
                title: tpl.title,
                category: tpl.category.rawValue,
                body: tpl.body
            )
        }
        let cleanUrl = supabaseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAnon = supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return WebConfigTransferPayload(
            v: 1,
            supabaseUrl: cleanUrl,
            supabaseAnonKey: cleanAnon,
            cloudSyncEnabled: !cleanUrl.isEmpty && !cleanAnon.isEmpty,
            geminiKeyEntries: cleanKeys,
            zaloTemplates: cleanTemplates,
            dailyOrderGoal: dailyOrderGoal,
            estimatedBonusPerOrder: estimatedBonusPerOrder,
            openingChangeFund: openingChangeFund,
            theme: visualVibe.isDark ? "dark" : "light",
            updatedAt: nil
        )
    }

    /// Tạo mã cấu hình 1 chạm `BHXCFG1:...` chứa Supabase + toàn bộ AI API Key + Mẫu Zalo công thức để dán sang Web Laptop
    func makeWebTransferCode() -> String? {
        let payload = buildWebConfigPayload()
        guard let data = try? JSONEncoder().encode(payload) else { return nil }
        let b64url = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "BHXCFG1:\(b64url)"
    }

    /// Tạo Link 1 chạm `#setup=BHXCFG1:...` mở thẳng Web Laptop và nạp toàn bộ Key tự động
    func makeWebMagicLink(baseURL: String = "https://bhx-hai86-ship.pages.dev") -> String? {
        guard let code = makeWebTransferCode() else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.~:"))
        let encoded = code.addingPercentEncoding(withAllowedCharacters: allowed) ?? code
        return "\(baseURL)/#setup=\(encoded)"
    }

    /// Áp dụng payload cấu hình từ Web Laptop / Cloudflare KV vào `AppSettings` iPhone
    @discardableResult
    mutating func applyWebConfigPayload(_ payload: WebConfigTransferPayload) -> WebConfigImportSummary {
        let stripSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`"))

        if let rawUrl = payload.supabaseUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !rawUrl.isEmpty {
            var normalized = rawUrl
            while normalized.hasSuffix("/") { normalized.removeLast() }
            if !normalized.lowercased().hasPrefix("http://") && !normalized.lowercased().hasPrefix("https://") {
                normalized = "https://\(normalized)"
            }
            self.supabaseUrl = normalized
        }

        if let rawAnon = payload.supabaseAnonKey {
            let cleanedAnon = rawAnon.components(separatedBy: stripSet).joined()
            if !cleanedAnon.isEmpty {
                self.supabaseAnonKey = cleanedAnon
            }
        }

        let hasSupa = !self.supabaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !self.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasSupa {
            self.cloudSyncEnabled = true
        }

        let knownModels = Set(GeminiModelOption.allCases.filter { $0 != .custom }.map(\.rawValue))
        var importedKeys: [GeminiAPIKeyEntry] = []
        if let rawKeys = payload.geminiKeyEntries {
            for (idx, item) in rawKeys.prefix(30).enumerated() {
                let cleanedKey = (item.apiKey ?? "").components(separatedBy: stripSet).joined()
                guard !cleanedKey.isEmpty else { continue }
                let id = (item.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let name = (item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let rawModel = (item.model ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

                let modelField: String
                let customModelField: String
                if !rawModel.isEmpty {
                    if knownModels.contains(rawModel) {
                        modelField = rawModel
                        customModelField = ""
                    } else {
                        modelField = GeminiModelOption.custom.rawValue
                        customModelField = rawModel
                    }
                } else {
                    let keyLower = cleanedKey.lowercased()
                    if keyLower.hasPrefix("sk-or-") {
                        modelField = GeminiModelOption.openRouterFreeAuto.rawValue
                    } else if keyLower.hasPrefix("gsk_") {
                        modelField = GeminiModelOption.groqQwen38.rawValue
                    } else if keyLower.hasPrefix("sk-") {
                        modelField = GeminiModelOption.gpt4oMini.rawValue
                    } else {
                        modelField = GeminiModelOption.flashLite35.rawValue
                    }
                    customModelField = ""
                }

                importedKeys.append(
                    GeminiAPIKeyEntry(
                        id: id.isEmpty ? UUID().uuidString : id,
                        name: name.isEmpty ? "Key #\(idx + 1)" : name,
                        apiKey: cleanedKey,
                        model: modelField,
                        customModel: customModelField,
                        isEnabled: item.isEnabled ?? true
                    )
                )
            }
        }

        if !importedKeys.isEmpty {
            self.geminiKeyEntries = importedKeys
            let active = self.activeGeminiKeyEntries
            self.geminiApiKey = active.map { $0.cleanedKey }.joined(separator: "\n")
            if let first = active.first {
                self.geminiModel = first.model
                self.customGeminiModel = first.customModel
            }
        }

        var importedTemplates: [ZaloQuickTemplate] = []
        if let rawTemplates = payload.zaloTemplates {
            for item in rawTemplates.prefix(40) {
                let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let body = (item.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty && !body.isEmpty else { continue }
                let id = (item.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let cat = ZaloTemplateCategory(rawValue: item.category ?? "") ?? .custom
                importedTemplates.append(
                    ZaloQuickTemplate(
                        id: id.isEmpty ? UUID().uuidString : id,
                        title: title,
                        category: cat,
                        body: body
                    )
                )
            }
        }
        if !importedTemplates.isEmpty {
            self.zaloTemplates = importedTemplates
        }

        if let goal = payload.dailyOrderGoal, goal >= 0, goal <= 500 {
            self.dailyOrderGoal = goal
        }
        if let bonus = payload.estimatedBonusPerOrder, bonus >= 0, bonus <= 1_000_000 {
            self.estimatedBonusPerOrder = bonus
        }
        if let fund = payload.openingChangeFund, fund >= 0, fund <= 50_000_000 {
            self.openingChangeFund = fund
        }

        let enabledCount = importedKeys.filter { $0.isValid }.count
        return WebConfigImportSummary(
            supabaseConfigured: hasSupa,
            totalKeys: importedKeys.count,
            enabledKeys: enabledCount,
            templateCount: importedTemplates.count,
            updatedAt: payload.updatedAt
        )
    }

    /// Giải mã chuỗi `BHXCFG2:...` (gzip), `BHXCFG1:...`, Link `#setup=...` hoặc JSON xuất từ Web Laptop và nạp vào iPhone
    @discardableResult
    mutating func applyWebTransferCode(_ rawInput: String) throws -> WebConfigImportSummary {
        var input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { throw WebConfigTransferError.emptyInput }

        if let setupRange = input.range(of: "#setup=") {
            var after = String(input[setupRange.upperBound...])
            if let amp = after.firstIndex(of: "&") {
                after = String(after[..<amp])
            }
            input = (after.removingPercentEncoding ?? after).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let r2 = input.range(of: "BHXCFG2:") {
            input = String(input[r2.lowerBound...])
        } else if let r1 = input.range(of: "BHXCFG1:") {
            input = String(input[r1.lowerBound...])
        }

        let jsonData: Data
        if input.hasPrefix("BHXCFG2:") {
            let encoded = String(input.dropFirst("BHXCFG2:".count))
                .components(separatedBy: .whitespacesAndNewlines)
                .joined()
            guard let rawCompressed = Self.decodeBase64URL(encoded) else {
                throw WebConfigTransferError.invalidFormat
            }
            guard let inflated = Self.decompressRFC1952Gzip(rawCompressed) else {
                throw WebConfigTransferError.decompressFailed
            }
            jsonData = inflated
        } else if input.hasPrefix("BHXCFG1:") {
            let encoded = String(input.dropFirst("BHXCFG1:".count))
                .components(separatedBy: .whitespacesAndNewlines)
                .joined()
            guard let decoded = Self.decodeBase64URL(encoded) else {
                throw WebConfigTransferError.invalidFormat
            }
            jsonData = decoded
        } else if input.hasPrefix("{") {
            guard let d = input.data(using: .utf8) else {
                throw WebConfigTransferError.decodeFailed
            }
            jsonData = d
        } else {
            throw WebConfigTransferError.invalidFormat
        }

        guard let payload = try? JSONDecoder().decode(WebConfigTransferPayload.self, from: jsonData) else {
            throw WebConfigTransferError.decodeFailed
        }
        return applyWebConfigPayload(payload)
    }

    /// Tải toàn bộ cài đặt Web (Supabase + AI Key + Mẫu Zalo) trực tiếp từ Cloudflare KV trong 1 chạm
    static func fetchFromCloudflareWeb(
        pin: String = "",
        endpoint: String = AppSettings.cloudflareConfigEndpoint
    ) async throws -> WebConfigTransferPayload {
        guard let url = URL(string: endpoint) else {
            throw WebConfigTransferError.cloudflareUnavailable
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(Self.cloudflareBrowserUserAgent, forHTTPHeaderField: "User-Agent")
        let cleanPin = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanPin.isEmpty {
            req.setValue(cleanPin, forHTTPHeaderField: "X-BHX-Pin")
        }

        let (data, response) = try await Self.sendCloudflareRequest(req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        struct KVGetEnvelope: Codable {
            let available: Bool?
            let locked: Bool?
            let exists: Bool?
            let config: WebConfigTransferPayload?
            let message: String?
            let error: String?
        }

        if status == 401 {
            let env = try? JSONDecoder().decode(KVGetEnvelope.self, from: data)
            throw WebConfigTransferError.pinRequired(
                env?.message ?? "Sai hoặc thiếu mã PIN đồng bộ Cloudflare — hãy nhập mã PIN rồi bấm lại."
            )
        }

        guard (200...299).contains(status) else {
            let msg = String((String(data: data, encoding: .utf8) ?? "").prefix(180))
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "AppSettings.fetchFromCloudflareWeb",
                message: "Tải cài đặt từ Cloudflare KV thất bại (HTTP \(status))",
                detail: msg,
                httpStatus: status
            )
            throw WebConfigTransferError.httpError(status, msg)
        }

        guard let envelope = try? JSONDecoder().decode(KVGetEnvelope.self, from: data) else {
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "AppSettings.fetchFromCloudflareWeb",
                message: "Phản hồi Cloudflare KV không đúng định dạng JSON",
                detail: String(data: data, encoding: .utf8) ?? ""
            )
            throw WebConfigTransferError.decodeFailed
        }
        if envelope.locked == true {
            throw WebConfigTransferError.pinRequired(
                envelope.message ?? "Cần nhập mã PIN đồng bộ để mở khóa cấu hình."
            )
        }
        if envelope.available == false {
            throw WebConfigTransferError.cloudflareUnavailable
        }
        guard envelope.exists == true, let cfg = envelope.config else {
            throw WebConfigTransferError.cloudflareEmpty
        }
        return cfg
    }

    /// Đẩy toàn bộ cài đặt iPhone (Supabase + AI Key + Mẫu Zalo) lên Cloudflare KV để Web Laptop tự cập nhật
    func pushToCloudflareWeb(
        pin: String? = nil,
        endpoint: String = AppSettings.cloudflareConfigEndpoint
    ) async throws -> String? {
        guard let url = URL(string: endpoint) else {
            throw WebConfigTransferError.cloudflareUnavailable
        }
        let payload = buildWebConfigPayload()
        let bodyData = try JSONEncoder().encode(payload)

        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.timeoutInterval = 18
        req.httpBody = bodyData
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(Self.cloudflareBrowserUserAgent, forHTTPHeaderField: "User-Agent")
        let cleanPin = (pin ?? cloudSyncPin).trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanPin.isEmpty {
            req.setValue(cleanPin, forHTTPHeaderField: "X-BHX-Pin")
        }

        let (data, response) = try await Self.sendCloudflareRequest(req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        struct KVPutEnvelope: Codable {
            let ok: Bool?
            let locked: Bool?
            let updatedAt: String?
            let message: String?
        }
        let envelope = try? JSONDecoder().decode(KVPutEnvelope.self, from: data)

        if status == 401 || envelope?.locked == true {
            throw WebConfigTransferError.pinRequired(
                envelope?.message ?? "Sai hoặc thiếu mã PIN đồng bộ Cloudflare — hãy nhập mã PIN rồi bấm lại."
            )
        }

        guard (200...299).contains(status), envelope?.ok == true else {
            let errMsg = envelope?.message ?? String((String(data: data, encoding: .utf8) ?? "").prefix(180))
            AppErrorLogger.shared.log(
                level: .error,
                category: .sync,
                source: "AppSettings.pushToCloudflareWeb",
                message: "Đẩy cài đặt lên Cloudflare KV thất bại (HTTP \(status))",
                detail: errMsg,
                httpStatus: status
            )
            throw WebConfigTransferError.httpError(status, errMsg)
        }
        return envelope?.updatedAt
    }

    /// Gửi request tới Cloudflare Pages: ưu tiên chế độ mạng hiện tại, tự dự phòng sang Wi-Fi/mọi mạng nếu đang cài mới ở nhà không có sóng 4G
    private static func sendCloudflareRequest(_ req: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await CellularHTTPClient.shared.data(for: req)
        } catch {
            if CellularHTTPClient.shared.forceCellularOnly {
                return try await CellularHTTPClient.shared.data(for: req, forceCellularOverride: false)
            }
            throw error
        }
    }

    private static func decodeBase64URL(_ b64url: String) -> Data? {
        var b64 = b64url
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder > 0 {
            b64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: b64, options: [.ignoreUnknownCharacters])
    }

    private static func decompressRFC1952Gzip(_ data: Data) -> Data? {
        guard data.count >= 18 else { return nil }
        return data.withUnsafeBytes { rawBuf -> Data? in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            guard bytes.count >= 18,
                  bytes[0] == 0x1F,
                  bytes[1] == 0x8B,
                  bytes[2] == 0x08 else {
                return nil
            }
            let flags = bytes[3]
            var offset = 10
            let limit = bytes.count - 8

            if (flags & 0x04) != 0 {
                guard offset + 2 <= limit else { return nil }
                let xlen = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
                offset += 2 + xlen
                guard offset <= limit else { return nil }
            }
            if (flags & 0x08) != 0 {
                while offset < limit && bytes[offset] != 0 { offset += 1 }
                offset += 1
                guard offset <= limit else { return nil }
            }
            if (flags & 0x10) != 0 {
                while offset < limit && bytes[offset] != 0 { offset += 1 }
                offset += 1
                guard offset <= limit else { return nil }
            }
            if (flags & 0x02) != 0 {
                offset += 2
                guard offset <= limit else { return nil }
            }

            let rawDeflate = Data(data[data.index(data.startIndex, offsetBy: offset)..<data.index(data.startIndex, offsetBy: limit)])
            return try? (rawDeflate as NSData).decompressed(using: .zlib) as Data
        }
    }
}
