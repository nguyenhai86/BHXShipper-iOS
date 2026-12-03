import Foundation
import SwiftUI

enum OrderType: String, Codable, CaseIterable, Identifiable {
    case delivery = "GIAO_HANG"
    case storePickup = "NHAN_TAI_SIEU_THI"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .delivery: return "Giao hàng"
        case .storePickup: return "Tại siêu thị"
        }
    }

    var shortLabel: String {
        switch self {
        case .delivery: return "Giao"
        case .storePickup: return "Tại ST"
        }
    }

    var iconName: String {
        switch self {
        case .delivery: return "shippingbox.fill"
        case .storePickup: return "building.2.fill"
        }
    }
}

enum PaymentMethod: String, Codable, CaseIterable, Identifiable {
    case cash = "TIEN_MAT"
    case bankTransferStore = "CHUYEN_KHOAN_ST"
    case bankTransferShipper = "CHUYEN_KHOAN_SHIPPER"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cash: return "Tiền mặt"
        case .bankTransferStore: return "CK Siêu thị"
        case .bankTransferShipper: return "CK Cá nhân (Đưa két)"
        }
    }

    var shortLabel: String {
        switch self {
        case .cash: return "Tiền mặt"
        case .bankTransferStore: return "CK ST"
        case .bankTransferShipper: return "CK Cá nhân"
        }
    }

    var iconName: String {
        switch self {
        case .cash: return "banknote"
        case .bankTransferStore: return "creditcard.fill"
        case .bankTransferShipper: return "arrow.left.arrow.right.circle.fill"
        }
    }
}

enum OrderStatus: String, Codable, CaseIterable, Identifiable {
    case pendingHandover = "CHO_NOP_TIEN"
    case handedOver = "DA_GIAO_THU_NGAN"
    case paidOnline = "DA_THANH_TOAN_CK"
    case recordedOnly = "LUU_VET_SIEU_THI"
    case cancelled = "HUY_HOAN"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pendingHandover: return "Chờ nộp"
        case .handedOver: return "Đã nộp"
        case .paidOnline: return "Đã CK"
        case .recordedOnly: return "Tại ST"
        case .cancelled: return "Đã hủy"
        }
    }

    var color: Color {
        switch self {
        case .pendingHandover: return .orange
        case .handedOver: return .green
        case .paidOnline: return .blue
        case .recordedOnly: return .teal
        case .cancelled: return .red
        }
    }

    var iconName: String {
        switch self {
        case .pendingHandover: return "clock.fill"
        case .handedOver: return "checkmark.seal.fill"
        case .paidOnline: return "creditcard.fill"
        case .recordedOnly: return "building.2.fill"
        case .cancelled: return "xmark.octagon.fill"
        }
    }
}

enum OcrStatus: String, Codable {
    case done = "DONE"
    case pending = "PENDING"
    case manual = "MANUAL"
}

enum SyncStatus: String, Codable, CaseIterable {
    case pending = "PENDING"
    case syncing = "SYNCING"
    case synced = "SYNCED"
    case failed = "FAILED"

    var displayName: String {
        switch self {
        case .pending: return "Chờ đồng bộ"
        case .syncing: return "Đang đồng bộ"
        case .synced: return "Đã đồng bộ"
        case .failed: return "Lỗi đồng bộ"
        }
    }

    var color: Color {
        switch self {
        case .pending: return .orange
        case .syncing: return .blue
        case .synced: return .green
        case .failed: return .red
        }
    }

    var iconName: String {
        switch self {
        case .pending: return "icloud.and.arrow.up"
        case .syncing: return "arrow.clockwise.icloud"
        case .synced: return "checkmark.icloud.fill"
        case .failed: return "exclamationmark.icloud.fill"
        }
    }
}

/// Bảng Đơn hàng (`orders`) — Hội tụ 4 Khóa ngoại chuẩn:
/// - FK4: `customerPhone` -> `customers(phone)` (Khóa ngoại CHÍNH)
/// - FK5: `customerId` -> `customers(id)`
/// - FK6: `handoverBatchId` -> `handover_batches(id)`
/// - FK7: `cashierId` -> `cashiers(id)`
struct Order: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var customerId: String? = nil
    var customerPhone: String? = nil
    var handoverBatchId: String? = nil
    var cashierId: String? = nil
    var batchCaptureId: String? = nil

    var orderType: OrderType = .delivery
    var paymentMethod: PaymentMethod = .cash
    var status: OrderStatus = .pendingHandover

    /// Số CT trên phiếu BHX, bắt buộc bắt đầu bằng OV + 15 chữ số (17 ký tự, UNIQUE)
    var invoiceCode: String = ""
    var deliveryCode: String = ""
    var deliverySlot: String = ""
    var summary: String = ""
    var deliveryTime: Date = Date()

    var totalAmount: Int = 0
    var collectAmount: Int = 0
    var transferAmount: Int = 0
    var pointsUsed: Int = 0

    var customerNameHint: String = ""
    var customerPhoneHint: String = ""
    var customerPhoneLast4: String = ""
    var receiverName: String = ""
    var receiverPhone: String = ""
    var deliveryAddress: String = ""

    /// Tên thu ngân cache hiển thị nhanh (đồng bộ theo FK `cashierId`)
    var cashierName: String = ""
    var handoverTime: Date? = nil

    var localImagePath: String? = nil
    var cloudImageUrl: String? = nil
    var originalBatchImagePath: String? = nil

    var ocrStatus: OcrStatus = .done
    var syncStatus: SyncStatus = .pending
    var note: String = ""
    var staffCode: String = ""
    /// Khách hàng đã trả tiền cho shipper chưa (mặc định true = đã trả; false = khách nợ / shipper ứng tiền trước cho shop)
    var customerPaid: Bool = true

    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    static func defaultStatus(
        orderType: OrderType,
        paymentMethod: PaymentMethod,
        collectAmount: Int,
        cashierName: String = ""
    ) -> OrderStatus {
        if !cashierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .handedOver
        }
        if paymentMethod == .bankTransferShipper && collectAmount > 0 {
            return .pendingHandover
        }
        if orderType == .storePickup {
            return .recordedOnly
        }
        if paymentMethod == .bankTransferStore && collectAmount == 0 {
            return .paidOnline
        }
        if collectAmount == 0 && paymentMethod == .cash {
            return .paidOnline
        }
        return .pendingHandover
    }

    var cashObligationAmount: Int {
        switch status {
        case .pendingHandover, .handedOver:
            return collectAmount
        case .paidOnline, .recordedOnly, .cancelled:
            return 0
        }
    }

    var needsCashHandover: Bool {
        status == .pendingHandover && collectAmount > 0
    }

    /// Khách chưa trả tiền cho shipper (kể cả khi shipper đã ứng tiền đưa trước cho shop)
    var isCustomerOwing: Bool {
        !customerPaid && status != .cancelled && (collectAmount > 0 || totalAmount > 0)
    }

    /// Số tiền khách đang nợ shipper
    var customerOwedAmount: Int {
        guard isCustomerOwing else { return 0 }
        return collectAmount > 0 ? collectAmount : totalAmount
    }
}
