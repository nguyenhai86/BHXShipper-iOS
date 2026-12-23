import Foundation
import SwiftUI
import UIKit
import CoreLocation

/// Dữ liệu nháp cho từng đơn được AI/OCR bóc tách (hỗ trợ nhiều đơn trong 1 ảnh, kèm gợi ý tự ghép)
struct DraftScannedOrder: Identifiable {
    let id = UUID()
    var isSelected: Bool = true
    var sourceType: GeminiImageSourceType

    var invoiceCode: String = ""
    var deliveryCode: String = ""
    var deliverySlot: String = ""
    var summary: String = ""
    var deliveryTime: Date = Date()

    var orderType: OrderType = .delivery
    var paymentMethod: PaymentMethod = .cash
    var status: OrderStatus = .pendingHandover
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
    var note: String = ""
    var staffCode: String = ""
    /// Khách hàng đã trả tiền cho shipper chưa (mặc định true = đã trả)
    var customerPaid: Bool = true

    /// Ảnh đã cắt + xoay thẳng đứng (cho hóa đơn giấy)
    var croppedImage: UIImage? = nil
    /// Ảnh gốc của chính tấm chụp chứa đơn này
    var sourceOriginalImage: UIImage? = nil
    var useCroppedImage: Bool = true

    /// Tự động ghép với đơn có sẵn (giữa hóa đơn giấy <-> ảnh chụp màn hình app BHX)
    var matchedExistingOrderId: String? = nil
    var matchReason: String? = nil
    var mergeWithExisting: Bool = false

    /// Cảnh báo trùng hóa đơn giấy (khóa không cho lưu trùng mã OV)
    var duplicateWarning: String? = nil
    var isDuplicateBlocked: Bool = false

    /// Thông báo trường hợp ngoại lệ (5 loại ngoại lệ chuẩn V4.0)
    var exceptionWarning: String? = nil

    /// Khách hàng khớp trong danh bạ
    var matchedCustomerId: String? = nil

    /// ID bộ đệm thông tin App BHX gửi trước đó
    var matchedPendingAppInfoId: String? = nil

    /// Nguồn bóc tách ("AI" hoặc "Offline") + lý do nếu bị rơi về Offline + text Vision thô để quét lại AI 1 chạm
    var ocrEngineLabel: String = ""
    var aiFallbackReason: String? = nil
    var visionRawText: String = ""

    /// Cấp độ 3 & 4: Xác thực mã OV chuẩn 100% từ QR + Đối chiếu chéo 2 động cơ (Vision ↔ Gemini) + Cảnh báo sai lệch
    var qrVerifiedOV: Bool = false
    var dualEngineVerified: Bool = false
    var verificationAlert: String? = nil
}

enum CustomerLinkOutcome {
    case created
    case updated
    case linkedUnchanged
}

/// Bộ đệm tạm 48h cho thông tin giao hàng từ Ảnh App BHX khi gửi TRƯỚC hóa đơn giấy (KHÔNG tạo đơn!)
struct PendingAppDeliveryInfo: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var invoiceCode: String = ""
    var deliveryCode: String = ""
    var deliverySlot: String = ""
    var customerName: String = ""
    var customerPhone: String = ""
    var customerPhoneLast4: String = ""
    var receiverName: String = ""
    var receiverPhone: String = ""
    var deliveryAddress: String = ""
    var note: String = ""
    var createdAt: Date = Date()
}

struct CashierBreakdownItem: Identifiable {
    var id: String { cashierId ?? cashierName }
    let cashierId: String?
    let cashierName: String
    let orderCount: Int
    let totalAmount: Int
}

/// Đối soát túi tiền thực tế so với số tiền phải nộp shop (khớp tuyệt đối từng đồng!)
struct ShiftCashReconciliation {
    /// Tổng tiền phải nộp shop (mọi đơn đang Chờ nộp)
    let totalPendingToShop: Int
    let pendingOrderCount: Int
    /// Tiền mặt đang cầm trong túi (đơn chờ nộp Tiền mặt & khách ĐÃ trả)
    let cashInPocketExpected: Int
    let cashInPocketOrderCount: Int
    /// Tiền đang nằm trong TK cá nhân shipper (đơn chờ nộp CK cá nhân & khách ĐÃ trả)
    let personalBankExpected: Int
    let personalBankOrderCount: Int
    /// Khách chưa trả thuộc nhóm đang Chờ nộp (nằm trong Tổng phải nộp shop)
    let unpaidInsidePending: Int
    let unpaidInsidePendingCount: Int
    /// Tiền shipper đã tự ứng nộp trước cho shop, giờ đang chờ khách trả lại
    let advancedForHandedOverDebts: Int
    let advancedDebtsCount: Int

    var totalCustomerDebtAll: Int { unpaidInsidePending + advancedForHandedOverDebts }
    var isBalanced: Bool {
        (cashInPocketExpected + personalBankExpected + unpaidInsidePending) == totalPendingToShop
    }
}

enum AnalyticsPeriod: String, CaseIterable, Identifiable {
    case thisWeek = "Tuần này"
    case thisMonth = "Tháng này"
    case lastMonth = "Tháng trước"
    var id: String { rawValue }
}

struct PeriodAnalyticsSummary {
    let period: AnalyticsPeriod
    let dateRangeText: String
    let totalOrders: Int
    let deliveryCount: Int
    let storePickupCount: Int
    let bankTransferStoreCount: Int
    let cancelledCount: Int
    let activeDaysCount: Int
    let totalOrderValue: Int
    let totalHandedOverAmount: Int
    let totalPendingAmount: Int
    let totalOwedAmount: Int
    let cashierBreakdowns: [CashierBreakdownItem]
    let dailyPoints: [DailyChartPoint]
    let shiftBuckets: [ShiftHourBucket]
}

/// Checklist Chốt ca cuối ngày (chỉ hiện các mục còn tồn đọng)
struct ShiftClosingChecklist {
    let priorDaysPendingOrders: [Order]
    let todayUnlinkedOrders: [Order]
    let openPromisesCount: Int
    let openOwedItemsCount: Int
    let unpaidDebtCount: Int
    let totalOwedAmount: Int

    var priorDaysPendingAmount: Int {
        priorDaysPendingOrders.reduce(0) { $0 + $1.collectAmount }
    }

    var isAllClear: Bool {
        priorDaysPendingOrders.isEmpty && todayUnlinkedOrders.isEmpty && openPromisesCount == 0 && unpaidDebtCount == 0
    }
}
