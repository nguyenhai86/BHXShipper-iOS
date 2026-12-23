import Foundation

/// Bảng Thu ngân / Két tiền (`cashiers`) — chuẩn hóa khóa ngoại cho `handover_batches` và `orders`
struct Cashier: Identifiable, Codable, Equatable {
    static let safeDepositId = "cashier_safe_deposit"
    static let safeDepositName = "Đưa két"

    var id: String = UUID().uuidString
    var name: String
    var isSafeDeposit: Bool = false
    var syncStatus: SyncStatus = .pending
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    static func defaultSafeDeposit() -> Cashier {
        Cashier(
            id: safeDepositId,
            name: safeDepositName,
            isSafeDeposit: true,
            syncStatus: .pending,
            createdAt: Date(timeIntervalSince1970: 1700000000),
            updatedAt: Date()
        )
    }
}
