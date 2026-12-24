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

    /// Phản ánh cuối tháng: đơn giao xa thực tế hơn km hệ thống tính (VD thực tế 7km nhưng app tính 4km)
    var needsDistanceComplaint: Bool = false
    var systemDistanceKm: Double? = nil
    var actualDistanceKm: Double? = nil
    var distanceComplaintNote: String = ""
    var distanceComplaintResolved: Bool = false

    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    enum CodingKeys: String, CodingKey {
        case id, customerId, customerPhone, handoverBatchId, cashierId, batchCaptureId
        case orderType, paymentMethod, status
        case invoiceCode, deliveryCode, deliverySlot, summary, deliveryTime
        case totalAmount, collectAmount, transferAmount, pointsUsed
        case customerNameHint, customerPhoneHint, customerPhoneLast4
        case receiverName, receiverPhone, deliveryAddress
        case cashierName, handoverTime
        case localImagePath, cloudImageUrl, originalBatchImagePath
        case ocrStatus, syncStatus, note, staffCode, customerPaid
        case needsDistanceComplaint, systemDistanceKm, actualDistanceKm, distanceComplaintNote, distanceComplaintResolved
        case createdAt, updatedAt
    }

    init(
        id: String = UUID().uuidString,
        customerId: String? = nil,
        customerPhone: String? = nil,
        handoverBatchId: String? = nil,
        cashierId: String? = nil,
        batchCaptureId: String? = nil,
        orderType: OrderType = .delivery,
        paymentMethod: PaymentMethod = .cash,
        status: OrderStatus = .pendingHandover,
        invoiceCode: String = "",
        deliveryCode: String = "",
        deliverySlot: String = "",
        summary: String = "",
        deliveryTime: Date = Date(),
        totalAmount: Int = 0,
        collectAmount: Int = 0,
        transferAmount: Int = 0,
        pointsUsed: Int = 0,
        customerNameHint: String = "",
        customerPhoneHint: String = "",
        customerPhoneLast4: String = "",
        receiverName: String = "",
        receiverPhone: String = "",
        deliveryAddress: String = "",
        cashierName: String = "",
        handoverTime: Date? = nil,
        localImagePath: String? = nil,
        cloudImageUrl: String? = nil,
        originalBatchImagePath: String? = nil,
        ocrStatus: OcrStatus = .done,
        syncStatus: SyncStatus = .pending,
        note: String = "",
        staffCode: String = "",
        customerPaid: Bool = true,
        needsDistanceComplaint: Bool = false,
        systemDistanceKm: Double? = nil,
        actualDistanceKm: Double? = nil,
        distanceComplaintNote: String = "",
        distanceComplaintResolved: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.customerId = customerId
        self.customerPhone = customerPhone
        self.handoverBatchId = handoverBatchId
        self.cashierId = cashierId
        self.batchCaptureId = batchCaptureId
        self.orderType = orderType
        self.paymentMethod = paymentMethod
        self.status = status
        self.invoiceCode = invoiceCode
        self.deliveryCode = deliveryCode
        self.deliverySlot = deliverySlot
        self.summary = summary
        self.deliveryTime = deliveryTime
        self.totalAmount = totalAmount
        self.collectAmount = collectAmount
        self.transferAmount = transferAmount
        self.pointsUsed = pointsUsed
        self.customerNameHint = customerNameHint
        self.customerPhoneHint = customerPhoneHint
        self.customerPhoneLast4 = customerPhoneLast4
        self.receiverName = receiverName
        self.receiverPhone = receiverPhone
        self.deliveryAddress = deliveryAddress
        self.cashierName = cashierName
        self.handoverTime = handoverTime
        self.localImagePath = localImagePath
        self.cloudImageUrl = cloudImageUrl
        self.originalBatchImagePath = originalBatchImagePath
        self.ocrStatus = ocrStatus
        self.syncStatus = syncStatus
        self.note = note
        self.staffCode = staffCode
        self.customerPaid = customerPaid
        self.needsDistanceComplaint = needsDistanceComplaint
        self.systemDistanceKm = systemDistanceKm
        self.actualDistanceKm = actualDistanceKm
        self.distanceComplaintNote = distanceComplaintNote
        self.distanceComplaintResolved = distanceComplaintResolved
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        customerId = try? c.decodeIfPresent(String.self, forKey: .customerId)
        customerPhone = try? c.decodeIfPresent(String.self, forKey: .customerPhone)
        handoverBatchId = try? c.decodeIfPresent(String.self, forKey: .handoverBatchId)
        cashierId = try? c.decodeIfPresent(String.self, forKey: .cashierId)
        batchCaptureId = try? c.decodeIfPresent(String.self, forKey: .batchCaptureId)
        orderType = (try? c.decodeIfPresent(OrderType.self, forKey: .orderType)) ?? .delivery
        paymentMethod = (try? c.decodeIfPresent(PaymentMethod.self, forKey: .paymentMethod)) ?? .cash
        status = (try? c.decodeIfPresent(OrderStatus.self, forKey: .status)) ?? .pendingHandover
        invoiceCode = (try? c.decodeIfPresent(String.self, forKey: .invoiceCode)) ?? ""
        deliveryCode = (try? c.decodeIfPresent(String.self, forKey: .deliveryCode)) ?? ""
        deliverySlot = (try? c.decodeIfPresent(String.self, forKey: .deliverySlot)) ?? ""
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
        deliveryTime = (try? c.decodeIfPresent(Date.self, forKey: .deliveryTime)) ?? Date()
        totalAmount = (try? c.decodeIfPresent(Int.self, forKey: .totalAmount)) ?? 0
        collectAmount = (try? c.decodeIfPresent(Int.self, forKey: .collectAmount)) ?? 0
        transferAmount = (try? c.decodeIfPresent(Int.self, forKey: .transferAmount)) ?? 0
        pointsUsed = (try? c.decodeIfPresent(Int.self, forKey: .pointsUsed)) ?? 0
        customerNameHint = (try? c.decodeIfPresent(String.self, forKey: .customerNameHint)) ?? ""
        customerPhoneHint = (try? c.decodeIfPresent(String.self, forKey: .customerPhoneHint)) ?? ""
        customerPhoneLast4 = (try? c.decodeIfPresent(String.self, forKey: .customerPhoneLast4)) ?? ""
        receiverName = (try? c.decodeIfPresent(String.self, forKey: .receiverName)) ?? ""
        receiverPhone = (try? c.decodeIfPresent(String.self, forKey: .receiverPhone)) ?? ""
        deliveryAddress = (try? c.decodeIfPresent(String.self, forKey: .deliveryAddress)) ?? ""
        cashierName = (try? c.decodeIfPresent(String.self, forKey: .cashierName)) ?? ""
        handoverTime = try? c.decodeIfPresent(Date.self, forKey: .handoverTime)
        localImagePath = try? c.decodeIfPresent(String.self, forKey: .localImagePath)
        cloudImageUrl = try? c.decodeIfPresent(String.self, forKey: .cloudImageUrl)
        originalBatchImagePath = try? c.decodeIfPresent(String.self, forKey: .originalBatchImagePath)
        ocrStatus = (try? c.decodeIfPresent(OcrStatus.self, forKey: .ocrStatus)) ?? .done
        syncStatus = (try? c.decodeIfPresent(SyncStatus.self, forKey: .syncStatus)) ?? .pending
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        staffCode = (try? c.decodeIfPresent(String.self, forKey: .staffCode)) ?? ""
        customerPaid = (try? c.decodeIfPresent(Bool.self, forKey: .customerPaid)) ?? true
        needsDistanceComplaint = (try? c.decodeIfPresent(Bool.self, forKey: .needsDistanceComplaint)) ?? false
        systemDistanceKm = try? c.decodeIfPresent(Double.self, forKey: .systemDistanceKm)
        actualDistanceKm = try? c.decodeIfPresent(Double.self, forKey: .actualDistanceKm)
        distanceComplaintNote = (try? c.decodeIfPresent(String.self, forKey: .distanceComplaintNote)) ?? ""
        distanceComplaintResolved = (try? c.decodeIfPresent(Bool.self, forKey: .distanceComplaintResolved)) ?? false
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? Date()
    }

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

    /// Số km bị tính thiếu (VD thực tế 7km - app tính 4km = +3km)
    var distanceGapKm: Double? {
        guard let sys = systemDistanceKm, let act = actualDistanceKm, act > sys else { return nil }
        return act - sys
    }

    /// Chuỗi hiển thị ngắn gọn độ lệch km (VD "4→7km")
    var distanceComplaintShortLabel: String {
        if let sys = systemDistanceKm, let act = actualDistanceKm, sys > 0 || act > 0 {
            let sStr = sys.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(sys))" : String(format: "%.1f", sys)
            let aStr = act.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(act))" : String(format: "%.1f", act)
            return "\(sStr)→\(aStr)km"
        }
        return "Lệch km"
    }
}
