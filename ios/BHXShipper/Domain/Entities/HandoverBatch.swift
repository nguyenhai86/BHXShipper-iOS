import Foundation

/// Bảng Đợt nộp tiền / Đưa két (`handover_batches`) — liên kết FK tới `cashiers(id)` và gom các đơn nộp chung 1 đợt
struct HandoverBatch: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    /// Khóa ngoại FK1 -> cashiers(id)
    var cashierId: String
    var cashierName: String
    var totalAmount: Int = 0
    var orderCount: Int = 0
    var collageLocalPath: String? = nil
    var collageCloudUrl: String? = nil
    var handoverTime: Date = Date()
    var note: String = ""
    var syncStatus: SyncStatus = .pending
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
}
