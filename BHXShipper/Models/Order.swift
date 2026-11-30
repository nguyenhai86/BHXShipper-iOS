import Foundation
import SwiftUI

enum OrderType: String, Codable, CaseIterable, Identifiable {
    case delivery = "GIAO_HANG"
    case storePickup = "NHAN_TAI_SIEU_THI"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .delivery: return "Giao hàng"
        case .storePickup: return "Nhận tại siêu thị"
        }
    }

    var shortLabel: String {
        switch self {
        case .delivery: return "Giao hàng"
        case .storePickup: return "Tại siêu thị"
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
        case .cash: return "Tiền mặt (COD)"
        case .bankTransferStore: return "Chuyển khoản siêu thị"
        case .bankTransferShipper: return "CK cá nhân (Cần đưa két / nộp)"
        }
    }

    var shortLabel: String {
        switch self {
        case .cash: return "Tiền mặt"
        case .bankTransferStore: return "CK siêu thị"
        case .bankTransferShipper: return "CK cá nhân"
        }
    }
}

enum OrderStatus: String, Codable, CaseIterable, Identifiable {
    case pendingHandover = "CHO_NOP_TIEN"
    case handedOver = "DA_NOP_TIEN"
    case paidOnline = "DA_THANH_TOAN_CK"
    case recordedOnly = "LUU_VET"
    case cancelled = "DA_HUY"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pendingHandover: return "Chờ nộp thu ngân"
        case .handedOver: return "Đã giao thu ngân"
        case .paidOnline: return "Đã thanh toán CK"
        case .recordedOnly: return "Lưu vết (Tại ST)"
        case .cancelled: return "Hủy / Hoàn đơn"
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
        case .pendingHandover: return "banknote"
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
        case .pending: return "Chờ cập nhật"
        case .syncing: return "Đang cập nhật..."
        case .synced: return "Đã lên Cloud"
        case .failed: return "Lỗi cập nhật"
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

struct Order: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var customerId: String? = nil
    var batchCaptureId: String? = nil

    var orderType: OrderType = .delivery
    var paymentMethod: PaymentMethod = .cash
    var status: OrderStatus = .pendingHandover

    /// Số CT trên phiếu BHX, luôn bắt đầu bằng OV (VD: OV214355611103957)
    var invoiceCode: String = ""
    /// Mã đơn giao hàng (VD: 127154490310, tách từ Mã OV dạng OV..._SOOL_127154490310)
    var deliveryCode: String = ""
    /// Khung giao hàng / Mốc giao (VD: Hôm nay 12:00 - 16:00, siêu tốc, khung dài 4h)
    var deliverySlot: String = ""
    /// Tóm tắt nội dung chính (mặt hàng chính)
    var summary: String = ""
    /// Thời gian giao / thời gian trên hóa đơn
    var deliveryTime: Date = Date()

    /// Phí giao hàng (VNĐ)
    var shippingFee: Int = 0
    /// Tổng giá trị đơn hàng (dòng "Tổng tiền")
    var totalAmount: Int = 0
    /// Tiền thực thu khách hàng (dòng "Tổng tiền thu khách hàng") — con số dùng tính tiền giao thu ngân!
    var collectAmount: Int = 0
    /// Tiền đã chuyển khoản / trừ trước
    var transferAmount: Int = 0
    /// Điểm tích lũy đã sử dụng
    var pointsUsed: Int = 0

    /// Thông tin khách / người nhận đính kèm trực tiếp trên đơn (để hiển thị & tự ghép)
    var customerNameHint: String = ""
    var customerPhoneHint: String = ""
    var customerPhoneLast4: String = ""
    var receiverName: String = ""
    var receiverPhone: String = ""
    var deliveryAddress: String = ""

    /// Thông tin bàn giao tiền cho thu ngân
    var cashierName: String = ""
    var handoverTime: Date? = nil

    /// Lưu ảnh cục bộ & Cloud
    var localImagePath: String? = nil
    var cloudImageUrl: String? = nil
    var originalBatchImagePath: String? = nil

    var ocrStatus: OcrStatus = .done
    var syncStatus: SyncStatus = .pending
    var note: String = ""
    var staffCode: String = ""

    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    /// Xác định trạng thái tự động dựa trên loại đơn, hình thức thanh toán và tiền thu khách
    static func defaultStatus(
        orderType: OrderType,
        paymentMethod: PaymentMethod,
        collectAmount: Int,
        cashierName: String = ""
    ) -> OrderStatus {
        if !cashierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .handedOver
        }
        // Dù là đơn Giao hàng hay Nhận tại siêu thị: nếu khách CK vào TK cá nhân -> PHẢI đưa két / nộp thu ngân!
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

    /// Số tiền mặt cần giao cho thu ngân (chỉ tính với đơn đang chờ nộp hoặc đã nộp)
    var cashObligationAmount: Int {
        switch status {
        case .pendingHandover, .handedOver:
            return collectAmount
        case .paidOnline, .recordedOnly, .cancelled:
            return 0
        }
    }

    /// Có cần nộp tiền thu ngân không
    var needsCashHandover: Bool {
        status == .pendingHandover && collectAmount > 0
    }
}
