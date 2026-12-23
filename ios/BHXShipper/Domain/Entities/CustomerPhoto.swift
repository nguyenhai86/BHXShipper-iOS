import Foundation

/// Bảng Ảnh nhà khách hàng (`customer_photos`) — tách khỏi mảng JSON, liên kết FK2 (`customer_id`) & FK3 (`customer_phone`)
struct CustomerPhoto: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    /// Khóa ngoại FK2 -> customers(id) ON DELETE CASCADE
    var customerId: String
    /// Khóa ngoại FK3 -> customers(phone) ON UPDATE CASCADE ON DELETE SET NULL
    var customerPhone: String? = nil
    var localPath: String? = nil
    var cloudUrl: String? = nil
    var sortOrder: Int = 0
    var syncStatus: SyncStatus = .pending
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
}
