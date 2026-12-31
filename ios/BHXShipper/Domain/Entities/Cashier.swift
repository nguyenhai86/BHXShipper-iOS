import Foundation

/// Bảng Thu ngân / Két tiền (`cashiers`) — chuẩn hóa khóa ngoại cho `handover_batches` và `orders`
struct Cashier: Identifiable, Codable, Equatable {
    static let safeDepositId = "cashier_safe_deposit"
    static let safeDepositName = "Đưa két"

    var id: String = UUID().uuidString
    var name: String
    var isSafeDeposit: Bool = false
    /// `true` = đang làm việc (hiện trong bảng chọn Nộp tiền); `false` = đã nghỉ việc (ẩn khỏi bảng chọn nhưng giữ nguyên 100% lịch sử nộp tiền cũ)
    var isActive: Bool = true
    var syncStatus: SyncStatus = .pending
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(
        id: String = UUID().uuidString,
        name: String,
        isSafeDeposit: Bool = false,
        isActive: Bool = true,
        syncStatus: SyncStatus = .pending,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.isSafeDeposit = isSafeDeposit
        self.isActive = isSafeDeposit ? true : isActive
        self.syncStatus = syncStatus
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        isSafeDeposit = (try? c.decodeIfPresent(Bool.self, forKey: .isSafeDeposit)) ?? false
        let decodedActive = (try? c.decodeIfPresent(Bool.self, forKey: .isActive)) ?? true
        isActive = isSafeDeposit ? true : decodedActive
        syncStatus = (try? c.decodeIfPresent(SyncStatus.self, forKey: .syncStatus)) ?? .pending
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? Date()
    }

    static func defaultSafeDeposit() -> Cashier {
        Cashier(
            id: safeDepositId,
            name: safeDepositName,
            isSafeDeposit: true,
            isActive: true,
            syncStatus: .pending,
            createdAt: Date(timeIntervalSince1970: 1700000000),
            updatedAt: Date()
        )
    }
}
