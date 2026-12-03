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

    /// Cập nhật lịch nhắc hằng ngày (VD: 21:00 mỗi ngày) & Badge icon app dựa trên TOÀN BỘ đơn khách chưa trả (hôm nay + hôm trước)
    func rescheduleDailyReminder(orders: [Order], customers: [Customer], settings: AppSettings) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [dailyReminderId])

        let unpaid = orders
            .filter { $0.isCustomerOwing }
            .sorted { $0.deliveryTime < $1.deliveryTime }

        updateAppBadge(count: unpaid.count)

        guard settings.debtReminderEnabled, !unpaid.isEmpty else {
            return
        }

        Task {
            let granted = await requestAuthorization()
            guard granted else { return }

            let totalOwed = unpaid.reduce(0) { $0 + $1.customerOwedAmount }
            let cal = Calendar.current
            let olderCount = unpaid.filter { !cal.isDateInToday($0.deliveryTime) }.count

            // Lấy tối đa 3 tên khách nợ để ship liếc thấy ngay trên màn hình khóa iPhone
            let customerByPhone = Dictionary(uniqueKeysWithValues: customers.compactMap { c -> (String, Customer)? in
                let p = c.normalizedPhone
                return p.isEmpty ? nil : (p, c)
            })
            let customerById = Dictionary(uniqueKeysWithValues: customers.map { ($0.id, $0) })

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
            content.badge = NSNumber(value: unpaid.count)

            var dateComponents = DateComponents()
            dateComponents.hour = settings.debtReminderHour
            dateComponents.minute = settings.debtReminderMinute

            let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
            let request = UNNotificationRequest(identifier: dailyReminderId, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    /// Gửi 1 thông báo thử sau 3 giây để kiểm tra trực tiếp trên iPhone
    func sendTestNotification(orders: [Order], settings: AppSettings) async -> Bool {
        let granted = await requestAuthorization()
        guard granted else { return false }

        let unpaid = orders.filter { $0.isCustomerOwing }
        let totalOwed = unpaid.reduce(0) { $0 + $1.customerOwedAmount }
        let olderCount = unpaid.filter { !Calendar.current.isDateInToday($0.deliveryTime) }.count

        let content = UNMutableNotificationContent()
        if unpaid.isEmpty {
            content.title = "Nhắc thu tiền (\(String(format: "%02d:%02d", settings.debtReminderHour, settings.debtReminderMinute)))"
            content.body = "Thông báo hoạt động tốt! Hiện không có khách nào nợ tiền."
        } else {
            content.title = "Khách chưa trả tiền (\(unpaid.count) đơn)"
            let olderText = olderCount > 0 ? " (gồm \(olderCount) đơn hôm trước)" : ""
            content.body = "Tổng nợ: \(totalOwed.vndFormatted)\(olderText). Bấm mở app để kiểm tra."
            content.badge = NSNumber(value: unpaid.count)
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
