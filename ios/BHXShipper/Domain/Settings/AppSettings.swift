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

    /// Tạo mã cấu hình 1 chạm `BHXCFG1:...` chứa Supabase + toàn bộ Gemini API Key + Mẫu Zalo công thức để dán sang Web Laptop
    func makeWebTransferCode() -> String? {
        struct WebGeminiKeyPayload: Codable {
            let id: String
            let name: String
            let apiKey: String
            let model: String
            let isEnabled: Bool
        }
        struct WebTransferPayload: Codable {
            let v: Int
            let supabaseUrl: String
            let supabaseAnonKey: String
            let cloudSyncEnabled: Bool
            let geminiKeyEntries: [WebGeminiKeyPayload]
            let zaloTemplates: [ZaloQuickTemplate]
            let dailyOrderGoal: Int
            let estimatedBonusPerOrder: Int
            let openingChangeFund: Int
        }

        let cleanKeys = activeGeminiKeyEntries.map { entry in
            WebGeminiKeyPayload(
                id: entry.id,
                name: entry.displayName,
                apiKey: entry.cleanedKey,
                model: entry.effectiveModel,
                isEnabled: entry.isEnabled
            )
        }
        let cleanUrl = supabaseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAnon = supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = WebTransferPayload(
            v: 1,
            supabaseUrl: cleanUrl,
            supabaseAnonKey: cleanAnon,
            cloudSyncEnabled: !cleanUrl.isEmpty && !cleanAnon.isEmpty,
            geminiKeyEntries: cleanKeys,
            zaloTemplates: zaloTemplates,
            dailyOrderGoal: dailyOrderGoal,
            estimatedBonusPerOrder: estimatedBonusPerOrder,
            openingChangeFund: openingChangeFund
        )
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
}
