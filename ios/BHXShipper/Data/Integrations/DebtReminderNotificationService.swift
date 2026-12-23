import Foundation
import UserNotifications
import UIKit

/// Dịch vụ Push Notification cục bộ trên iPhone (100% Apple UserNotifications — chạy ổn định cả khi cài qua SideStore):
/// - Nhắc hằng ngày vào khung giờ cố định (mặc định 21:00) nếu vẫn còn đơn KHÁCH CHƯA TRẢ TIỀN
/// - Bao gồm TẤT CẢ các đơn chưa trả (cả hôm nay lẫn những ngày hôm trước, không bỏ sót đơn cũ!)
/// - Tự đồng bộ số Badge đỏ trên icon App = số đơn khách đang nợ
final class DebtReminderNotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = DebtReminderNotificationService()

    private let dailyReminderId = "com.bhxshipper.daily_customer_debt_reminder"
    private let dailyPromiseReminderId = "com.bhxshipper.daily_customer_promise_reminder"
    private let testReminderId = "com.bhxshipper.test_customer_debt_reminder"

    private override init() {
        super.init()
    }

    /// Gắn delegate ngay khi mở app để banner thông báo vẫn hiện rõ ngay cả khi đang mở app
    func configureDelegate() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Xin quyền thông báo trên iPhone (trả về true nếu được cấp phép)
    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    /// Kiểm tra trạng thái quyền hiện tại của hệ thống
    func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Cập nhật lịch nhắc hằng ngày (VD: 21:00 mỗi ngày) & Badge icon app cho:
    /// 1) Toàn bộ đơn khách chưa trả tiền (hôm nay + hôm trước)
    /// 2) Toàn bộ Hẹn có hàng & Nợ hàng khách chưa xử lý
    func rescheduleDailyReminder(
        orders: [Order],
        customers: [Customer],
        promises: [CustomerPromise] = [],
        settings: AppSettings
    ) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [dailyReminderId, dailyPromiseReminderId])

        let unpaid = orders
            .filter { $0.isCustomerOwing }
            .sorted { $0.deliveryTime < $1.deliveryTime }

        let openPromises = promises
            .filter { $0.isOpen }
            .sorted { a, b in
                if a.kind != b.kind { return a.kind == .owedItem }
                return (a.dueDate ?? a.createdAt) < (b.dueDate ?? b.createdAt)
            }

        let badgeCount = unpaid.count + openPromises.count
        updateAppBadge(count: badgeCount)

        guard settings.debtReminderEnabled, (!unpaid.isEmpty || !openPromises.isEmpty) else {
            return
        }

        Task {
            let granted = await requestAuthorization()
            guard granted else { return }

            let customerByPhone = Dictionary(uniqueKeysWithValues: customers.compactMap { c -> (String, Customer)? in
                let p = c.normalizedPhone
                return p.isEmpty ? nil : (p, c)
            })
            let customerById = Dictionary(uniqueKeysWithValues: customers.map { ($0.id, $0) })

            var dateComponents = DateComponents()
            dateComponents.hour = settings.debtReminderHour
            dateComponents.minute = settings.debtReminderMinute

            // 1. Nhắc đơn khách chưa trả tiền
            if !unpaid.isEmpty {
                let totalOwed = unpaid.reduce(0) { $0 + $1.customerOwedAmount }
                let cal = Calendar.current
                let olderCount = unpaid.filter { !cal.isDateInToday($0.deliveryTime) }.count

                var names: [String] = []
                for order in unpaid {
                    let linked: Customer? = {
                        if let p = order.customerPhone?.normalizedVNPhone, let byP = customerByPhone[p] { return byP }
                        if let cid = order.customerId, let byId = customerById[cid] { return byId }
                        return nil
                    }()
                    let rawName = linked?.name.isEmpty == false ? linked!.name : order.customerNameHint
                    let label = rawName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? (order.invoiceCode.isEmpty ? "Khách" : String(order.invoiceCode.suffix(6)))
                        : rawName
                    if !names.contains(label) {
                        names.append(label)
                    }
                    if names.count >= 3 { break }
                }

                let content = UNMutableNotificationContent()
                content.title = "Khách chưa trả tiền (\(unpaid.count) đơn)"
                var detailParts: [String] = ["Tổng: \(totalOwed.vndFormatted)"]
                if olderCount > 0 {
                    detailParts.append("có \(olderCount) đơn từ hôm trước")
                }
                if !names.isEmpty {
                    let extra = unpaid.count > names.count ? "..." : ""
                    detailParts.append(names.joined(separator: ", ") + extra)
                }
                content.body = detailParts.joined(separator: " • ")
                content.sound = .default
                content.badge = NSNumber(value: badgeCount)

                let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
                let request = UNNotificationRequest(identifier: dailyReminderId, content: content, trigger: trigger)
                try? await center.add(request)
            }

            // 2. Nhắc Hẹn hàng & Nợ hàng khách chưa hoàn tất
            if !openPromises.isEmpty {
                let owedCount = openPromises.filter { $0.kind == .owedItem }.count
                let restockCount = openPromises.filter { $0.kind == .restockAlert }.count

                var counts: [String] = []
                if owedCount > 0 { counts.append("\(owedCount) nợ hàng") }
                if restockCount > 0 { counts.append("\(restockCount) hẹn hàng") }

                var previews: [String] = []
                for p in openPromises.prefix(2) {
                    let linked: Customer? = {
                        if let cid = p.customerId, let byId = customerById[cid] { return byId }
                        if let ph = p.customerPhone?.normalizedVNPhone, let byP = customerByPhone[ph] { return byP }
                        return nil
                    }()
                    let custName = (linked?.name.isEmpty == false ? linked!.name : p.customerNameSnapshot)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let label = custName.isEmpty ? p.itemName : "\(custName): \(p.itemName)"
                    previews.append(label)
                }

                let content = UNMutableNotificationContent()
                content.title = "Hẹn / Nợ hàng khách (\(openPromises.count))"
                var parts: [String] = []
                if !counts.isEmpty { parts.append(counts.joined(separator: " • ")) }
                if !previews.isEmpty {
                    let extra = openPromises.count > previews.count ? "..." : ""
                    parts.append(previews.joined(separator: "; ") + extra)
                }
                content.body = parts.joined(separator: " — ")
                content.sound = .default
                content.badge = NSNumber(value: badgeCount)

                let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
                let request = UNNotificationRequest(identifier: dailyPromiseReminderId, content: content, trigger: trigger)
                try? await center.add(request)
            }
        }
    }

    /// Gửi 1 thông báo thử sau 3 giây để kiểm tra trực tiếp trên iPhone
    func sendTestNotification(
        orders: [Order],
        promises: [CustomerPromise] = [],
        settings: AppSettings
    ) async -> Bool {
        let granted = await requestAuthorization()
        guard granted else { return false }

        let unpaid = orders.filter { $0.isCustomerOwing }
        let totalOwed = unpaid.reduce(0) { $0 + $1.customerOwedAmount }
        let olderCount = unpaid.filter { !Calendar.current.isDateInToday($0.deliveryTime) }.count
        let openPromises = promises.filter { $0.isOpen }

        let content = UNMutableNotificationContent()
        let hhmm = String(format: "%02d:%02d", settings.debtReminderHour, settings.debtReminderMinute)
        if unpaid.isEmpty && openPromises.isEmpty {
            content.title = "Nhắc hằng ngày (\(hhmm))"
            content.body = "Thông báo hoạt động tốt! Hiện không có khách nợ tiền hay hẹn/nợ hàng."
        } else {
            var titleParts: [String] = []
            if !unpaid.isEmpty { titleParts.append("\(unpaid.count) nợ tiền") }
            if !openPromises.isEmpty { titleParts.append("\(openPromises.count) hẹn/nợ hàng") }
            content.title = "Nhắc BHX: " + titleParts.joined(separator: " • ")

            var bodyParts: [String] = []
            if !unpaid.isEmpty {
                let olderText = olderCount > 0 ? " (gồm \(olderCount) hôm trước)" : ""
                bodyParts.append("Nợ tiền: \(totalOwed.vndFormatted)\(olderText)")
            }
            if !openPromises.isEmpty {
                let firstItem = openPromises.first?.itemName ?? ""
                bodyParts.append("Hẹn/Nợ hàng: \(openPromises.count) mục (\(firstItem))")
            }
            content.body = bodyParts.joined(separator: " • ")
            content.badge = NSNumber(value: unpaid.count + openPromises.count)
        }
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        let request = UNNotificationRequest(identifier: testReminderId, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            return false
        }
    }

    private func updateAppBadge(count: Int) {
        if #available(iOS 17.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
        } else {
            DispatchQueue.main.async {
                UIApplication.shared.applicationIconBadgeNumber = count
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }
}
