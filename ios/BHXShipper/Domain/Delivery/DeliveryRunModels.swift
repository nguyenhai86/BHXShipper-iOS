import Foundation
import SwiftUI

// MARK: - 1. Mẫu tin nhắn Zalo 1 chạm

enum ZaloTemplateCategory: String, Codable, CaseIterable, Identifiable {
    case arriving = "arriving"
    case paidOnline = "paid_online"
    case noAnswer = "no_answer"
    case debtReminder = "debt_reminder"
    case salesOffer = "sales_offer"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .arriving: return "Báo sắp giao"
        case .paidOnline: return "Đơn đã CK (0đ)"
        case .noAnswer: return "Không nghe máy"
        case .debtReminder: return "Nhắc tiền thiếu"
        case .salesOffer: return "Chào / Báo hàng"
        case .custom: return "Tự tạo"
        }
    }

    var iconName: String {
        switch self {
        case .arriving: return "bicycle"
        case .paidOnline: return "creditcard.fill"
        case .noAnswer: return "phone.down.fill"
        case .debtReminder: return "banknote.fill"
        case .salesOffer: return "megaphone.fill"
        case .custom: return "text.bubble.fill"
        }
    }

    var tintColor: Color {
        switch self {
        case .arriving: return Color(red: 0.0, green: 0.56, blue: 0.31)
        case .paidOnline: return .blue
        case .noAnswer: return .orange
        case .debtReminder: return .red
        case .salesOffer: return .teal
        case .custom: return .indigo
        }
    }
}

struct ZaloFormulaToken: Identifiable {
    let token: String
    let label: String
    let sampleValue: String

    var id: String { token }

    static let all: [ZaloFormulaToken] = [
        ZaloFormulaToken(token: "{ten}", label: "Tên khách", sampleValue: "Chị Lan"),
        ZaloFormulaToken(token: "{tien}", label: "Tiền thu", sampleValue: "235.000đ"),
        ZaloFormulaToken(token: "{tong_tien}", label: "Tổng bill", sampleValue: "250.000đ"),
        ZaloFormulaToken(token: "{ngay}", label: "Ngày đơn", sampleValue: "22/12"),
        ZaloFormulaToken(token: "{gio}", label: "Khung giờ", sampleValue: "14:00 - 16:00"),
        ZaloFormulaToken(token: "{mon}", label: "Món hàng", sampleValue: "Sữa chua, mì gói"),
        ZaloFormulaToken(token: "{dia_chi}", label: "Địa chỉ", sampleValue: "123 Lê Lợi"),
        ZaloFormulaToken(token: "{ma_ov}", label: "Mã OV", sampleValue: "OV214355611103957"),
        ZaloFormulaToken(token: "{ma_dgh}", label: "Mã ĐGH", sampleValue: "127154490310"),
        ZaloFormulaToken(token: "{sdt}", label: "SĐT khách", sampleValue: "0909123456")
    ]
}

struct ZaloQuickTemplate: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var category: ZaloTemplateCategory
    var body: String

    /// Điền sẵn toàn bộ công thức biến động vào văn bản trước khi copy & mở Zalo
    func rendered(
        customerName: String = "",
        phone: String = "",
        amountText: String = "",
        totalAmountText: String = "",
        dateText: String = "",
        slotText: String = "",
        itemName: String = "",
        address: String = "",
        invoiceCode: String = "",
        deliveryCode: String = ""
    ) -> String {
        let cleanName = customerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let greetingName = cleanName.isEmpty ? "Anh/Chị" : cleanName
        let resolvedMoney = amountText.isEmpty ? "0đ" : amountText
        let resolvedTotal = totalAmountText.isEmpty ? resolvedMoney : totalAmountText
        let resolvedDate = dateText.isEmpty ? "hôm nay" : dateText
        let resolvedSlot = slotText.isEmpty ? "hôm nay" : slotText
        let resolvedItem = itemName.isEmpty ? "hàng mới" : itemName

        return body
            .replacingOccurrences(of: "{ten}", with: greetingName)
            .replacingOccurrences(of: "{sdt}", with: phone)
            .replacingOccurrences(of: "{tien}", with: resolvedMoney)
            .replacingOccurrences(of: "{tong_tien}", with: resolvedTotal)
            .replacingOccurrences(of: "{ngay}", with: resolvedDate)
            .replacingOccurrences(of: "{gio}", with: resolvedSlot)
            .replacingOccurrences(of: "{mon}", with: resolvedItem)
            .replacingOccurrences(of: "{dia_chi}", with: address)
            .replacingOccurrences(of: "{ma_ov}", with: invoiceCode)
            .replacingOccurrences(of: "{ma_dgh}", with: deliveryCode)
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func samplePreview(for rawBody: String) -> String {
        var result = rawBody
        for item in ZaloFormulaToken.all {
            result = result.replacingOccurrences(of: item.token, with: item.sampleValue)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let defaults: [ZaloQuickTemplate] = [
        ZaloQuickTemplate(
            id: "tpl_arriving_cash",
            title: "Báo sắp giao (thu tiền)",
            category: .arriving,
            body: "Chào {ten}, em bên Bách Hóa Xanh đang giao đơn {tien} tới địa chỉ {dia_chi}, khoảng 5–10 phút nữa em tới ạ!"
        ),
        ZaloQuickTemplate(
            id: "tpl_arriving_ck",
            title: "Báo giao đơn đã CK (0đ)",
            category: .paidOnline,
            body: "Chào {ten}, em bên Bách Hóa Xanh chuẩn bị giao đơn đã thanh toán chuyển khoản (0đ) tới nhà mình ạ. Em để trước cổng hay giao tận tay ạ?"
        ),
        ZaloQuickTemplate(
            id: "tpl_no_answer",
            title: "Gọi không nghe máy",
            category: .noAnswer,
            body: "Chào {ten}, em bên Bách Hóa Xanh vừa gọi giao đơn nhưng chưa thấy mình bắt máy. Khi nào tiện nhận hàng {ten} nhắn lại giúp em nhé!"
        ),
        ZaloQuickTemplate(
            id: "tpl_debt",
            title: "Nhắc đơn chưa thanh toán",
            category: .debtReminder,
            body: "Chào {ten}, em bên Bách Hóa Xanh gửi lại thông tin đơn ngày {ngay} số tiền {tien} còn chưa thanh toán. Khi nào tiện {ten} gửi giúp em nha, em cảm ơn ạ!"
        ),
        ZaloQuickTemplate(
            id: "tpl_sales",
            title: "Báo có hàng / Chào hàng",
            category: .salesOffer,
            body: "Chào {ten}, hôm nay Bách Hóa Xanh mới về {mon} rất tươi ngon giá tốt, {ten} có lấy thêm không để em mang qua luôn ạ?"
        )
    ]
}

// MARK: - 2. Trạng thái Chuyến đi giao trong ngày (Local-only, không ảnh hưởng SQLite/Supabase)

struct DeliveryRunState: Codable, Equatable {
    /// Khóa ngày định dạng yyyy-MM-dd để tự làm mới khi sang ngày hôm sau
    var dateKey: String = DeliveryRunState.todayKey()
    /// Thứ tự các đơn đang chạy trong chuyến (đã tối ưu gần -> xa hoặc kéo tay)
    var orderedOrderIds: [String] = []
    /// Các đơn đã giao xong cho khách trong chuyến (độc lập với trạng thái Đã nộp thu ngân)
    var deliveredOrderIds: Set<String> = []
    /// Thời điểm bắt đầu chuyến
    var startedAt: Date? = nil
    /// Đánh dấu tuyến đã được tối ưu bằng GPS
    var isGPSOptimized: Bool = false

    static func todayKey(from date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }

    var isToday: Bool {
        dateKey == Self.todayKey()
    }

    private static let storageKey = "bhx_delivery_run_state_v6"

    static func loadForToday() -> DeliveryRunState {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(DeliveryRunState.self, from: data),
              decoded.isToday else {
            return DeliveryRunState()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - 3. Công cụ Tiền mặt Việt Nam (Tính tiền thối & Đếm tờ tiền nộp két)

struct VNDBanknote: Identifiable, Equatable {
    let value: Int
    let shortLabel: String
    let tint: Color

    var id: Int { value }

    static let allNotes: [VNDBanknote] = [
        VNDBanknote(value: 500_000, shortLabel: "500k", tint: Color(red: 0.08, green: 0.45, blue: 0.65)),
        VNDBanknote(value: 200_000, shortLabel: "200k", tint: Color(red: 0.78, green: 0.34, blue: 0.16)),
        VNDBanknote(value: 100_000, shortLabel: "100k", tint: Color(red: 0.14, green: 0.55, blue: 0.28)),
        VNDBanknote(value: 50_000, shortLabel: "50k", tint: Color(red: 0.78, green: 0.24, blue: 0.42)),
        VNDBanknote(value: 20_000, shortLabel: "20k", tint: Color(red: 0.15, green: 0.40, blue: 0.78)),
        VNDBanknote(value: 10_000, shortLabel: "10k", tint: Color(red: 0.76, green: 0.56, blue: 0.12)),
        VNDBanknote(value: 5_000, shortLabel: "5k", tint: Color(red: 0.22, green: 0.48, blue: 0.64)),
        VNDBanknote(value: 2_000, shortLabel: "2k", tint: Color(red: 0.48, green: 0.44, blue: 0.36)),
        VNDBanknote(value: 1_000, shortLabel: "1k", tint: Color(red: 0.52, green: 0.46, blue: 0.40))
    ]
}

struct CashDenominationCounter: Codable, Equatable {
    /// Key = mệnh giá (500000, 200000...), Value = số tờ
    var counts: [Int: Int] = [:]

    var totalCountedAmount: Int {
        counts.reduce(0) { $0 + ($1.key * max(0, $1.value)) }
    }

    var totalNoteCount: Int {
        counts.values.reduce(0) { $0 + max(0, $1) }
    }

    func count(for value: Int) -> Int {
        max(0, counts[value] ?? 0)
    }

    mutating func setCount(_ newCount: Int, for value: Int) {
        let clamped = max(0, min(newCount, 9999))
        if clamped == 0 {
            counts.removeValue(forKey: value)
        } else {
            counts[value] = clamped
        }
    }

    mutating func increment(_ value: Int, by delta: Int = 1) {
        setCount(count(for: value) + delta, for: value)
    }

    mutating func reset() {
        counts.removeAll()
    }

    private static let storageKey = "bhx_cash_counter_v6"

    static func load() -> CashDenominationCounter {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(CashDenominationCounter.self, from: data) else {
            return CashDenominationCounter()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    /// Gợi ý các mệnh giá phổ biến khách hay đưa cho số tiền `collectAmount` (VD: 237.000đ -> 240k, 250k, 300k, 500k)
    static func suggestedAmountsPaid(for collectAmount: Int) -> [Int] {
        guard collectAmount > 0 else { return [50_000, 100_000, 200_000, 500_000] }
        var candidates: [Int] = []

        func addUnique(_ val: Int) {
            if val >= collectAmount && !candidates.contains(val) {
                candidates.append(val)
            }
        }

        // Làm tròn lên bội 10k, 50k, 100k, 200k, 500k
        let round10k = ((collectAmount + 9_999) / 10_000) * 10_000
        let round50k = ((collectAmount + 49_999) / 50_000) * 50_000
        let round100k = ((collectAmount + 99_999) / 100_000) * 100_000
        let round200k = ((collectAmount + 199_999) / 200_000) * 200_000
        let round500k = ((collectAmount + 499_999) / 500_000) * 500_000

        addUnique(collectAmount)
        addUnique(round10k)
        addUnique(round50k)
        addUnique(round100k)
        if collectAmount < 200_000 { addUnique(200_000) }
        addUnique(round200k)
        if collectAmount < 500_000 { addUnique(500_000) }
        addUnique(round500k)
        if collectAmount >= 500_000 {
            let round1M = ((collectAmount + 999_999) / 1_000_000) * 1_000_000
            addUnique(round1M)
        }

        return Array(candidates.sorted().prefix(6))
    }

    /// Tách số tiền thối thành tổ hợp tờ tiền Việt Nam tối ưu (ít tờ nhất)
    static func changeBreakdown(for changeAmount: Int) -> [(note: VNDBanknote, count: Int)] {
        guard changeAmount > 0 else { return [] }
        var remaining = changeAmount
        var result: [(VNDBanknote, Int)] = []
        for note in VNDBanknote.allNotes {
            if remaining >= note.value {
                let qty = remaining / note.value
                remaining %= note.value
                result.append((note, qty))
            }
        }
        return result
    }
}

// MARK: - 4. Điểm dữ liệu Biểu đồ Swift Charts (iOS 16+)

struct DailyChartPoint: Identifiable, Equatable {
    let date: Date
    let label: String
    let orderCount: Int
    let totalAmount: Int

    var id: Date { date }
}

struct ShiftHourBucket: Identifiable, Equatable {
    let id: String
    let label: String
    let orderCount: Int
    let color: Color
}
