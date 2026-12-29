import Foundation
import UIKit

enum AppLogLevel: String, Codable, CaseIterable {
    case error = "ERROR"
    case warn = "WARN"
    case info = "INFO"

    var badgeLabel: String {
        switch self {
        case .error: return "LỖI"
        case .warn: return "CẢNH BÁO"
        case .info: return "THÔNG TIN"
        }
    }
}

enum AppLogCategory: String, Codable, CaseIterable, Identifiable {
    case ai = "AI"
    case ocr = "OCR"
    case camera = "CAMERA"
    case network = "NETWORK"
    case sync = "SYNC"
    case database = "DATABASE"
    case storage = "STORAGE"
    case backup = "BACKUP"
    case integration = "INTEGRATION"
    case system = "SYSTEM"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ai: return "AI (Gemini / ChatGPT)"
        case .ocr: return "Apple Vision OCR"
        case .camera: return "Camera"
        case .network: return "Mạng 4G/5G"
        case .sync: return "Đồng bộ Cloud"
        case .database: return "CSDL SQLite"
        case .storage: return "Lưu ảnh / Ổ đĩa"
        case .backup: return "Sao lưu / Nhập xuất"
        case .integration: return "GPS / Danh bạ / TB"
        case .system: return "Hệ thống / Crash"
        }
    }
}

struct AppLogEntry: Identifiable, Codable, Equatable {
    let id: String
    let timestamp: Date
    let level: AppLogLevel
    let category: AppLogCategory
    let source: String
    let message: String
    let detail: String?
    let httpStatus: Int?
    let durationMs: Int?
    let metadata: [String: String]

    init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        level: AppLogLevel,
        category: AppLogCategory,
        source: String,
        message: String,
        detail: String? = nil,
        httpStatus: Int? = nil,
        durationMs: Int? = nil,
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.category = category
        self.source = source
        self.message = message
        self.detail = detail
        self.httpStatus = httpStatus
        self.durationMs = durationMs
        self.metadata = metadata
    }
}

/// Bộ ghi Nhật ký lỗi toàn hệ thống (App-wide Diagnostic Logger)
/// - Tự động ghi lại MỌI lỗi trong toàn bộ app: AI, OCR, Camera, Mạng 4G/5G, Supabase Cloud, SQLite, Ổ đĩa, GPS, Crash...
/// - Lưu bền trên ổ đĩa (tối đa 300 bản ghi gần nhất), TỰ ĐỘNG CHE SẠCH mọi API Key / Token trước khi lưu và xuất!
/// - Hỗ trợ xuất file `.txt` / `.json` hoặc Copy 1 chạm trong Cài đặt để gửi kiểm tra tức thì.
final class AppErrorLogger {
    static let shared = AppErrorLogger()
    static let didUpdateNotification = Notification.Name("bhx_app_error_logger_did_update")

    private let maxEntries = 300
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.bhxshipper.errorlogger.io", qos: .utility)
    private var entries: [AppLogEntry] = []
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var crashHandlerInstalled = false

    private let logFileURL: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("bhx_diagnostic_logs_v1.json")
    }()

    private init() {
        loadFromDisk()
    }

    func installGlobalExceptionHandler() {
        lock.lock()
        guard !crashHandlerInstalled else {
            lock.unlock()
            return
        }
        crashHandlerInstalled = true
        lock.unlock()

        NSSetUncaughtExceptionHandler { exception in
            let stack = exception.callStackSymbols.prefix(12).joined(separator: "\n")
            AppErrorLogger.shared.logSync(
                level: .error,
                category: .system,
                source: "UncaughtException",
                message: "\(exception.name.rawValue): \(exception.reason ?? "Unknown crash")",
                detail: stack
            )
        }
    }

    func log(
        level: AppLogLevel = .error,
        category: AppLogCategory,
        source: String,
        message: String,
        detail: String? = nil,
        httpStatus: Int? = nil,
        durationMs: Int? = nil,
        metadata: [String: String] = [:]
    ) {
        let safeMsg = Self.redactSecrets(String(message.prefix(600)))
        let safeDetail = detail.map { Self.redactSecrets(String($0.prefix(1500))) }
        var safeMeta: [String: String] = [:]
        for (k, v) in metadata {
            safeMeta[k] = Self.redactSecrets(String(v.prefix(240)))
        }

        let entry = AppLogEntry(
            level: level,
            category: category,
            source: source,
            message: safeMsg,
            detail: safeDetail,
            httpStatus: httpStatus,
            durationMs: durationMs,
            metadata: safeMeta
        )

        lock.lock()
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
        let snapshot = entries
        lock.unlock()

        scheduleDiskSave(snapshot: snapshot)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didUpdateNotification, object: nil)
        }
    }

    /// Ghi đồng bộ ngay lập tức xuống đĩa (dùng cho UncaughtException trước khi crash)
    func logSync(
        level: AppLogLevel = .error,
        category: AppLogCategory,
        source: String,
        message: String,
        detail: String? = nil
    ) {
        let entry = AppLogEntry(
            level: level,
            category: category,
            source: source,
            message: Self.redactSecrets(String(message.prefix(600))),
            detail: detail.map { Self.redactSecrets(String($0.prefix(1500))) }
        )
        lock.lock()
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
        let snapshot = entries
        lock.unlock()
        writeToDiskNow(snapshot)
    }

    func allEntries() -> [AppLogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    func errorCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.filter { $0.level == .error }.count
    }

    func clearAll() {
        lock.lock()
        entries.removeAll()
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        lock.unlock()

        ioQueue.async { [logFileURL] in
            try? FileManager.default.removeItem(at: logFileURL)
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didUpdateNotification, object: nil)
        }
    }

    /// Tự động che sạch mọi chuỗi bí mật (Gemini AIza..., OpenAI sk-..., JWT eyJ..., Supabase/Cloudflare token...) trước khi lưu/xuất log
    static func redactSecrets(_ input: String) -> String {
        var text = input
        let patterns: [(String, String)] = [
            (#"sk-[A-Za-z0-9_\-]{12,}"#, "sk-***REDACTED***"),
            (#"gsk_[A-Za-z0-9_\-]{12,}"#, "gsk_***REDACTED***"),
            (#"AIza[0-9A-Za-z_\-]{12,}"#, "AIza***REDACTED***"),
            (#"sbp_[0-9A-Za-z_\-]{10,}"#, "sbp_***REDACTED***"),
            (#"cfut_[0-9A-Za-z_\-]{10,}"#, "cfut_***REDACTED***"),
            (#"eyJ[A-Za-z0-9_\-]{12,}\.[A-Za-z0-9_\-]{12,}\.[A-Za-z0-9_\-]{8,}"#, "jwt***REDACTED***"),
            (#"(?i)(Bearer\s+)[A-Za-z0-9_\-\.]{10,}"#, "$1***REDACTED***"),
            (#"(?i)(key=|apikey=|api_key=)[^&\s\"']+"#, "$1***REDACTED***")
        ]
        for (pattern, replacement) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: replacement)
            }
        }
        return text
    }

    /// Tạo báo cáo chẩn đoán đầy đủ dạng text (kèm cấu hình máy + danh sách Key đã che + toàn bộ log lỗi) để dán gửi kiểm tra
    func buildDiagnosticTextReport(
        settings: AppSettings,
        ordersCount: Int,
        customersCount: Int,
        limit: Int = 150
    ) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = "dd/MM/yyyy HH:mm:ss.SSS"

        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let buildNum = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        let thermalStr: String = {
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: return "Bình thường"
            case .fair: return "Hơi ấm"
            case .serious: return "Nóng"
            case .critical: return "Quá nóng (Critical)"
            @unknown default: return "Không rõ"
            }
        }()

        let activeKeys = settings.activeGeminiKeyEntries
        let keysSummary = activeKeys.enumerated().map { idx, k in
            "  \(idx + 1). [\(k.providerLabel)] \(k.displayName) • model=\(k.effectiveModel) • key=•••\(k.cleanedKey.suffix(4))"
        }.joined(separator: "\n")

        let currentEntries = Array(allEntries().prefix(limit))
        let errCount = currentEntries.filter { $0.level == .error }.count
        let warnCount = currentEntries.filter { $0.level == .warn }.count

        var lines: [String] = []
        lines.append("=== BHX SHIPPER iOS — BÁO CÁO LOG LỖI CHẨN ĐOÁN ===")
        lines.append("Thời điểm xuất: \(df.string(from: Date()))")
        lines.append("Phiên bản App: v\(appVersion) (\(buildNum)) • iOS \(UIDevice.current.systemVersion) • \(UIDevice.current.model)")
        lines.append("Nhiệt độ máy: \(thermalStr) • Chế độ Siêu nhẹ: \(settings.liteModeEnabled ? "BẬT" : "Tắt")")
        lines.append("Mạng: forceCellularOnly=\(settings.forceCellularOnly ? "BẬT (ép 4G/5G)" : "Tắt") • Supabase Cloud: \(settings.isSupabaseConfigured ? "Đã cấu hình" : "Chưa bật")")
        lines.append("Dữ liệu máy: \(ordersCount) đơn hàng • \(customersCount) khách hàng")
        lines.append("AI API Keys đang bật (\(activeKeys.count)/\(settings.geminiKeyEntries.count)):")
        lines.append(keysSummary.isEmpty ? "  (Chưa có Key nào)" : keysSummary)
        lines.append("Tổng số log xuất: \(currentEntries.count) (\(errCount) LỖI, \(warnCount) CẢNH BÁO)")
        lines.append("==================================================")
        lines.append("")

        if currentEntries.isEmpty {
            lines.append("(Chưa ghi nhận lỗi nào)")
        } else {
            for (idx, e) in currentEntries.enumerated() {
                var header = "#\(idx + 1) [\(df.string(from: e.timestamp))] [\(e.level.rawValue)] [\(e.category.rawValue)] \(e.source)"
                if let code = e.httpStatus {
                    header += " (HTTP \(code))"
                }
                if let ms = e.durationMs {
                    header += " (\(ms)ms)"
                }
                lines.append(header)
                lines.append("  -> \(e.message)")
                if !e.metadata.isEmpty {
                    let metaLine = e.metadata.keys.sorted().map { "\($0)=\(e.metadata[$0] ?? "")" }.joined(separator: " | ")
                    lines.append("  meta: \(metaLine)")
                }
                if let det = e.detail, !det.isEmpty {
                    lines.append("  detail: \(det)")
                }
                lines.append("")
            }
        }

        return lines.joined(separator: "\n")
    }

    func exportDiagnosticTextFile(settings: AppSettings, ordersCount: Int, customersCount: Int) -> URL? {
        let report = buildDiagnosticTextReport(
            settings: settings,
            ordersCount: ordersCount,
            customersCount: customersCount,
            limit: maxEntries
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("bhx_shipper_error_log_\(Int(Date().timeIntervalSince1970)).txt")
        do {
            try report.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Persistence

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: logFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([AppLogEntry].self, from: data) {
            lock.lock()
            self.entries = Array(decoded.prefix(maxEntries))
            lock.unlock()
        }
    }

    private func scheduleDiskSave(snapshot: [AppLogEntry]) {
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            self.pendingSaveWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.writeToDiskNow(snapshot)
            }
            self.pendingSaveWorkItem = item
            self.ioQueue.asyncAfter(deadline: .now() + 0.6, execute: item)
        }
    }

    private func writeToDiskNow(_ snapshot: [AppLogEntry]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: logFileURL, options: .atomic)
        }
    }
}
