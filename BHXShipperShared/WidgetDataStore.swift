import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Các đường dẫn mở thẳng từ Widget vào đúng màn hình trong App chính (`bhxshipper://...`)
enum WidgetDeepLink: String {
    case dashboard
    case capture
    case debts
    case promises

    var url: URL {
        URL(string: "bhxshipper://\(rawValue)")!
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == "bhxshipper" else { return nil }
        let host = (url.host ?? "").lowercased()
        if let parsed = WidgetDeepLink(rawValue: host) {
            self = parsed
        } else {
            self = .dashboard
        }
    }
}

struct WidgetDebtItem: Codable, Identifiable, Equatable {
    var id: String
    var customerName: String
    var amount: Int
    var isOlder: Bool
    var dateLabel: String
}

struct WidgetPromiseItem: Codable, Identifiable, Equatable {
    var id: String
    var customerName: String
    var itemName: String
    var isOwedItem: Bool
    var dueDateLabel: String?
}

/// Bản chụp dữ liệu siêu nhẹ (JSON) chia sẻ giữa App chính và Widget Extension qua App Group
struct BHXWidgetSnapshot: Codable, Equatable {
    var updatedAt: Date
    var cashHoldingToday: Int
    var pendingDayOrderCount: Int
    var totalDayOrderCount: Int
    var handedOverToday: Int
    var cashHoldingAll: Int
    var allPendingOrderCount: Int

    var unpaidDebtCount: Int
    var olderDebtCount: Int
    var totalOwedAmount: Int
    var topDebts: [WidgetDebtItem]

    var openPromiseCount: Int
    var owedItemCount: Int
    var restockAlertCount: Int
    var topPromises: [WidgetPromiseItem]

    var totalAlertCount: Int {
        unpaidDebtCount + openPromiseCount
    }

    static var empty: BHXWidgetSnapshot {
        BHXWidgetSnapshot(
            updatedAt: Date(),
            cashHoldingToday: 0,
            pendingDayOrderCount: 0,
            totalDayOrderCount: 0,
            handedOverToday: 0,
            cashHoldingAll: 0,
            allPendingOrderCount: 0,
            unpaidDebtCount: 0,
            olderDebtCount: 0,
            totalOwedAmount: 0,
            topDebts: [],
            openPromiseCount: 0,
            owedItemCount: 0,
            restockAlertCount: 0,
            topPromises: []
        )
    }

    static var preview: BHXWidgetSnapshot {
        BHXWidgetSnapshot(
            updatedAt: Date(),
            cashHoldingToday: 1_450_000,
            pendingDayOrderCount: 4,
            totalDayOrderCount: 12,
            handedOverToday: 2_890_000,
            cashHoldingAll: 1_450_000,
            allPendingOrderCount: 4,
            unpaidDebtCount: 2,
            olderDebtCount: 1,
            totalOwedAmount: 411_000,
            topDebts: [
                WidgetDebtItem(id: "d1", customerName: "Chị Diễm", amount: 265_000, isOlder: true, dateLabel: "02/12"),
                WidgetDebtItem(id: "d2", customerName: "Anh Hùng", amount: 146_000, isOlder: false, dateLabel: "Hôm nay")
            ],
            openPromiseCount: 3,
            owedItemCount: 1,
            restockAlertCount: 2,
            topPromises: [
                WidgetPromiseItem(id: "p1", customerName: "Cô Thành", itemName: "1 lốc sữa chua", isOwedItem: true, dueDateLabel: nil),
                WidgetPromiseItem(id: "p2", customerName: "Chị Yến", itemName: "Sữa tươi ít đường", isOwedItem: false, dueDateLabel: "05/12")
            ]
        )
    }
}

/// Quản lý lưu/đọc snapshot cho Widget — tự tương thích 100% với cả Xcode chuẩn và SideStore (`ALTAppGroups`)
enum BHXWidgetDataStore {
    static let defaultAppGroupId = "group.com.bhxshipper.shared"
    private static let fileName = "bhx_widget_snapshot.json"
    private static let defaultsKey = "bhx_widget_snapshot_v1"

    /// Tự động dò App Group ID thực tế (ưu tiên `ALTAppGroups` do SideStore/AltStore tự ánh xạ khi ký lại)
    static func resolvedAppGroupIds() -> [String] {
        var ids: [String] = []
        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            for g in altGroups where !g.isEmpty && !ids.contains(g) {
                ids.append(g)
            }
        }
        if !ids.contains(defaultAppGroupId) {
            ids.append(defaultAppGroupId)
        }
        return ids
    }

    static func save(_ snapshot: BHXWidgetSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }

        for groupId in resolvedAppGroupIds() {
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId) {
                let fileURL = dir.appendingPathComponent(fileName)
                try? data.write(to: fileURL, options: .atomic)
            }
            if let ud = UserDefaults(suiteName: groupId) {
                ud.set(data, forKey: defaultsKey)
            }
        }

        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    static func load() -> BHXWidgetSnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        for groupId in resolvedAppGroupIds() {
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId) {
                let fileURL = dir.appendingPathComponent(fileName)
                if let data = try? Data(contentsOf: fileURL),
                   let decoded = try? decoder.decode(BHXWidgetSnapshot.self, from: data) {
                    return decoded
                }
            }
            if let ud = UserDefaults(suiteName: groupId),
               let data = ud.data(forKey: defaultsKey),
               let decoded = try? decoder.decode(BHXWidgetSnapshot.self, from: data) {
                return decoded
            }
        }
        return .empty
    }

    static func formatVND(_ amount: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "."
        let str = f.string(from: NSNumber(value: amount)) ?? "\(amount)"
        return "\(str)đ"
    }

    static func formatCompactVND(_ amount: Int) -> String {
        if amount >= 1_000_000 {
            let val = Double(amount) / 1_000_000.0
            let formatted = String(format: "%.2f", val)
                .replacingOccurrences(of: ".", with: ",")
                .replacingOccurrences(of: ",00", with: "")
            return "\(formatted)tr"
        } else if amount >= 1_000 {
            return "\(amount / 1_000)k"
        }
        return "\(amount)đ"
    }
}
