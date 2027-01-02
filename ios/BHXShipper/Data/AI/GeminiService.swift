import Foundation
import UIKit

enum GeminiImageSourceType: String, Codable {
    case receiptPhoto = "receipt_photo"
    case appScreenshot = "app_screenshot"
}

struct GeminiExtractedItem: Codable, Identifiable {
    var id: String { UUID().uuidString }

    let invoiceCode: String?
    let deliveryCode: String?
    let deliverySlot: String?
    let deliveryTimeText: String?
    let summary: String?
    let hasShippingFeeLine: Bool?
    let hasBankTransferLine: Bool?
    let isStorePickup: Bool?
    let totalAmount: Int?
    let collectAmount: Int?
    let transferAmount: Int?
    let pointsUsed: Int?
    let paymentMethod: String?
    let customerName: String?
    let customerPhone: String?
    let customerPhoneLast4: String?
    let receiverName: String?
    let receiverPhone: String?
    let deliveryAddress: String?
    let note: String?
    let staffCode: String?
    /// [ymin, xmin, ymax, xmax] thang 0...1000
    let boundingBox: [Double]?
    /// Góc cần xoay thêm theo chiều kim đồng hồ (0, 90, 180, 270) để hóa đơn thẳng đứng
    let rotationDegrees: Int?
    /// Cấp độ 4: Tổng cộng cột Thành tiền từng mặt hàng trên bill (để kiểm tra tổng dọc chống lỗi sọc đầu in nhiệt)
    let lineItemsSum: Int?

    enum CodingKeys: String, CodingKey {
        case invoiceCode = "invoice_code"
        case deliveryCode = "delivery_code"
        case deliverySlot = "delivery_slot"
        case deliveryTimeText = "delivery_time_text"
        case summary
        case hasShippingFeeLine = "has_shipping_fee_line"
        case hasBankTransferLine = "has_bank_transfer_line"
        case isStorePickup = "is_store_pickup"
        case totalAmount = "total_amount"
        case collectAmount = "collect_amount"
        case transferAmount = "transfer_amount"
        case pointsUsed = "points_used"
        case paymentMethod = "payment_method"
        case customerName = "customer_name"
        case customerPhone = "customer_phone"
        case customerPhoneLast4 = "customer_phone_last4"
        case receiverName = "receiver_name"
        case receiverPhone = "receiver_phone"
        case deliveryAddress = "delivery_address"
        case note
        case staffCode = "staff_code"
        case boundingBox = "bounding_box"
        case rotationDegrees = "rotation_degrees"
        case lineItemsSum = "line_items_sum"
    }

    init(
        invoiceCode: String?,
        deliveryCode: String?,
        deliverySlot: String?,
        deliveryTimeText: String?,
        summary: String?,
        hasShippingFeeLine: Bool?,
        hasBankTransferLine: Bool?,
        isStorePickup: Bool?,
        totalAmount: Int?,
        collectAmount: Int?,
        transferAmount: Int?,
        pointsUsed: Int?,
        paymentMethod: String?,
        customerName: String?,
        customerPhone: String?,
        customerPhoneLast4: String?,
        receiverName: String?,
        receiverPhone: String?,
        deliveryAddress: String?,
        note: String?,
        staffCode: String?,
        boundingBox: [Double]?,
        rotationDegrees: Int?,
        lineItemsSum: Int? = nil
    ) {
        self.invoiceCode = invoiceCode
        self.deliveryCode = deliveryCode
        self.deliverySlot = deliverySlot
        self.deliveryTimeText = deliveryTimeText
        self.summary = summary
        self.hasShippingFeeLine = hasShippingFeeLine
        self.hasBankTransferLine = hasBankTransferLine
        self.isStorePickup = isStorePickup
        self.totalAmount = totalAmount
        self.collectAmount = collectAmount
        self.transferAmount = transferAmount
        self.pointsUsed = pointsUsed
        self.paymentMethod = paymentMethod
        self.customerName = customerName
        self.customerPhone = customerPhone
        self.customerPhoneLast4 = customerPhoneLast4
        self.receiverName = receiverName
        self.receiverPhone = receiverPhone
        self.deliveryAddress = deliveryAddress
        self.note = note
        self.staffCode = staffCode
        self.boundingBox = boundingBox
        self.rotationDegrees = rotationDegrees
        self.lineItemsSum = lineItemsSum
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        invoiceCode = try? c.decodeIfPresent(String.self, forKey: .invoiceCode)
        deliveryCode = try? c.decodeIfPresent(String.self, forKey: .deliveryCode)
        deliverySlot = try? c.decodeIfPresent(String.self, forKey: .deliverySlot)
        deliveryTimeText = try? c.decodeIfPresent(String.self, forKey: .deliveryTimeText)
        summary = try? c.decodeIfPresent(String.self, forKey: .summary)
        hasShippingFeeLine = try? c.decodeIfPresent(Bool.self, forKey: .hasShippingFeeLine)
        hasBankTransferLine = try? c.decodeIfPresent(Bool.self, forKey: .hasBankTransferLine)
        isStorePickup = try? c.decodeIfPresent(Bool.self, forKey: .isStorePickup)
        totalAmount = Self.decodeFlexibleInt(c, forKey: .totalAmount)
        collectAmount = Self.decodeFlexibleInt(c, forKey: .collectAmount)
        transferAmount = Self.decodeFlexibleInt(c, forKey: .transferAmount)
        pointsUsed = Self.decodeFlexibleInt(c, forKey: .pointsUsed)
        paymentMethod = try? c.decodeIfPresent(String.self, forKey: .paymentMethod)
        customerName = try? c.decodeIfPresent(String.self, forKey: .customerName)
        customerPhone = try? c.decodeIfPresent(String.self, forKey: .customerPhone)
        customerPhoneLast4 = try? c.decodeIfPresent(String.self, forKey: .customerPhoneLast4)
        receiverName = try? c.decodeIfPresent(String.self, forKey: .receiverName)
        receiverPhone = try? c.decodeIfPresent(String.self, forKey: .receiverPhone)
        deliveryAddress = try? c.decodeIfPresent(String.self, forKey: .deliveryAddress)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
        staffCode = try? c.decodeIfPresent(String.self, forKey: .staffCode)
        boundingBox = try? c.decodeIfPresent([Double].self, forKey: .boundingBox)
        rotationDegrees = Self.decodeFlexibleInt(c, forKey: .rotationDegrees)
        lineItemsSum = Self.decodeFlexibleInt(c, forKey: .lineItemsSum)
    }

    private static func decodeFlexibleInt(_ container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) -> Int? {
        if let intVal = try? container.decodeIfPresent(Int.self, forKey: key) {
            return intVal
        }
        if let doubleVal = try? container.decodeIfPresent(Double.self, forKey: key) {
            return Int(doubleVal.rounded())
        }
        if let strVal = try? container.decodeIfPresent(String.self, forKey: key) {
            let digits = strVal.filter { $0.isNumber }
            return Int(digits)
        }
        return nil
    }
}

struct GeminiImageAnalysisResult: Codable {
    let sourceType: GeminiImageSourceType
    let items: [GeminiExtractedItem]

    enum CodingKeys: String, CodingKey {
        case sourceType = "source_type"
        case items
    }

    init(sourceType: GeminiImageSourceType, items: [GeminiExtractedItem]) {
        self.sourceType = sourceType
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawType = (try? c.decodeIfPresent(String.self, forKey: .sourceType))?.lowercased() ?? "receipt_photo"
        if rawType.contains("screenshot") || rawType.contains("app") {
            sourceType = .appScreenshot
        } else {
            sourceType = .receiptPhoto
        }
        items = (try? c.decode([GeminiExtractedItem].self, forKey: .items)) ?? []
    }
}

struct NoteClassificationResult: Codable {
    let severity: CustomerSeverity
    let suggestedTags: [String]
    let shortWarning: String

    enum CodingKeys: String, CodingKey {
        case severity
        case suggestedTags = "suggested_tags"
        case shortWarning = "short_warning"
    }
}

enum GeminiError: LocalizedError {
    case missingApiKey
    case invalidImage
    case invalidURL
    case httpError(Int, String)
    case emptyResponse
    case decodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingApiKey:
            return "Chưa nhập AI API Key (Gemini hoặc ChatGPT) trong Cài đặt."
        case .invalidImage:
            return "Không thể xử lý dữ liệu ảnh để gửi AI."
        case .invalidURL:
            return "Đường dẫn AI API không hợp lệ."
        case .httpError(let code, let msg):
            return "Lỗi AI API (\(code)): \(msg)"
        case .emptyResponse:
            return "AI không trả về kết quả."
        case .decodingFailed(let detail):
            return "Không đọc được JSON từ AI: \(detail)"
        }
    }
}

final class GeminiService {
    static let shared = GeminiService()

    private init() {}

    // MARK: - 1. Analyze Receipt Photo(s) OR BHX App Screenshot(s)

    func analyzeImage(_ image: UIImage, settings: AppSettings) async throws -> GeminiImageAnalysisResult {
        let keys = settings.geminiApiKeys
        guard !keys.isEmpty else { throw GeminiError.missingApiKey }
        guard let jpegData = ImageStorageService.shared.prepareJPEGForGemini(image) else {
            throw GeminiError.invalidImage
        }

        let base64Image = jpegData.base64EncodedString()

        let prompt = """
        Bạn là hệ thống OCR chuyên trích xuất dữ liệu cho nhân viên giao hàng Bách Hóa Xanh (BHX) tại Việt Nam.
        Hãy phân tích ảnh này. Ảnh thuộc 1 trong 2 loại:
        1) "receipt_photo": Ảnh chụp 1 HOẶC NHIỀU tờ hóa đơn giấy "PHIẾU THANH TOÁN BÁCH HÓA XANH" đặt cạnh nhau (có thể bị xoay ngang 90 độ).
           - ĐẶC ĐIỂM BẮT BUỘC CỦA HÓA ĐƠN GIẤY BHX: MỖI tờ hóa đơn giấy thật LUÔN có 1 mã QR vuông ở góc trên bên phải cạnh dòng "PHIẾU THANH TOÁN BÁCH HÓA XANH" và "Số CT: OV...". Dùng mã QR để xác nhận hóa đơn giấy thật và đếm đúng từng tờ khi chụp nhiều bill cạnh nhau.
           - Bỏ qua các mảnh giấy hóa đơn thừa bị che khuất/cắt mất ở nền không thấy mã QR và không đọc được mã chứng từ OV.
           - Với MỖI hóa đơn đọc được, trích xuất:
             * invoice_code: Số CT BẮT BUỘC bắt đầu bằng "OV" và đủ 17 ký tự (OV + 15 chữ số, VD: "OV214355611103957"). Nếu OCR đọc nhầm "0V" thì sửa thành "OV". Nếu tờ giấy KHÔNG có mã OV đủ ký tự -> KHÔNG phải hóa đơn, bỏ qua!
             * delivery_code: "" (trừ khi in rõ mã đơn giao hàng riêng).
             * delivery_time_text: Ngày giờ ngay dưới Số CT theo định dạng "dd/MM/yyyy HH:mm" (VD: "27/11/2026 16:23").
             * staff_code: Mã NV sau "NV:" (VD: "274931").
             * summary: Tóm tắt ngắn gọn 3-5 mặt hàng chính (VD: "Chuối già, bưởi da xanh, sữa chua, mì chay...").
             * has_shipping_fee_line: CHỈ dùng để phân loại đơn — true nếu có BẤT KỲ dòng nào chứa "phí giao hàng" (kể cả "quà tặng: phí giao hàng... = 0"); false nếu KHÔNG có dòng phí giao hàng nào.
             * is_store_pickup: true nếu has_shipping_fee_line == false; ngược lại false.
             * delivery_slot: Tên khung giao nếu có (VD: "Siêu tốc", "Khung dài 4h", "Khung ngắn 30 phút", "Tiết kiệm 24h").
             * total_amount: Số tiền ở dòng "Tổng tiền:" (số nguyên VNĐ, VD 469500).
             * points_used: Số tiền khấu trừ điểm / Quà Tặng VIP / Phiếu mua hàng (số nguyên dương VNĐ, mặc định 0) từ các dòng như "Điểm sử dụng", "Trừ điểm", "Tiêu điểm", "Đổi điểm", "Quà tặng VIP", "Phiếu mua hàng / PMH / Voucher". Nếu in dấu âm (VD "-15.000") thì trả số dương 15000; nếu in theo số điểm kèm quy đổi tiền thì lấy số tiền VNĐ (1 điểm = 1.000đ). Nếu KHÔNG có dòng trừ điểm/voucher nào -> trả 0.
             * has_bank_transfer_line: true nếu trên hóa đơn có chữ "Chuyển khoản" (VD: "Chuyển khoản (Tiết kiệm: ...) 446.000" hoặc "Chuyển khoản 183.000"); ngược lại false.
             * transfer_amount: Số tiền ở dòng "Chuyển khoản" (số nguyên VNĐ, mặc định 0).
             * collect_amount: Số tiền ở dòng "Tổng tiền thu khách hàng:" (số nguyên VNĐ, VD 10000 hoặc 0 hoặc 101000). ĐẶC BIỆT: nếu dòng "Tổng tiền thu khách hàng:" ghi 0 -> BẮT BUỘC trả về 0! Nếu hóa đơn không có dòng "Tổng tiền thu khách hàng:" (đơn mua trực tiếp tại siêu thị), lấy theo dòng "Tiền mặt làm tròn" (hoặc total_amount).
             * payment_method: BẮT BUỘC trả về "CHUYEN_KHOAN_ST" nếu có dòng "Chuyển khoản" (has_bank_transfer_line == true) HOẶC (transfer_amount > 0 và collect_amount == 0); ngược lại trả về "TIEN_MAT".
             * customer_name: Tên khách từ dòng cuối "Hóa đơn tích điểm cho A/C <Tên> ***<4 số>" (VD: "A/C Hồng").
             * customer_phone: "" (vì bill giấy che 6 số đầu).
             * customer_phone_last4: 4 chữ số cuối sau dấu *** (VD: "0004", "6677").
             * bounding_box: Khung bao ĐẦY ĐỦ 100% tờ giấy trắng của TỜ HÓA ĐƠN NÀY dạng [ymin, xmin, ymax, xmax] chuẩn hóa 0..1000, từ mép trên cùng ("PHIẾU THANH TOÁN") đến hết dòng cuối cùng ("Hóa đơn tích điểm..."). Chừa biên trắng rất mỏng quanh 4 mép giấy — TUYỆT ĐỐI KHÔNG cắt lẹm vào chữ, mã OV, hay cột số tiền bên phải! Khi ảnh có nhiều tờ hóa đơn đặt cạnh nhau, khung của mỗi tờ phải PHÂN TÁCH RÕ RÀNG, KHÔNG chồng lấn sang tờ bên cạnh. (Không trả về [0,0,1000,1000] nếu quanh hóa đơn có nhiều nền bàn thừa).
             * rotation_degrees: Số độ cần xoay thêm theo chiều kim đồng hồ (0, 90, 180, hoặc 270) để tờ hóa đơn dựng thẳng đứng đọc xuôi bình thường (VD nếu đầu hóa đơn đang quay sang phải thì cần xoay 270 độ; đầu quay sang trái cần xoay 90 độ; thẳng đứng rồi thì 0).

        2) "app_screenshot": Ảnh chụp màn hình App giao hàng nội bộ Bách Hóa Xanh ("Giao hàng" hoặc "Quản lý đơn hàng", thường có dòng "User: ... | ST: ...", thanh "Tìm kiếm theo mã đơn hàng", nút "Bắt đầu giao" / "Chat với khách") — KHÔNG có mã QR vuông góc phải như hóa đơn giấy, thường chứa 1, 2 HOẶC 3 thẻ đơn hàng xếp dọc trên cùng một màn hình (có thể KHÔNG có dòng Mã OV, hoặc thẻ trên bị cuộn mất tiêu đề xanh).
           - BẮT BUỘC đặt "source_type": "app_screenshot" và trích xuất ĐẦY ĐỦ TẤT CẢ các thẻ đơn hàng nhìn thấy trong ảnh thành từng phần tử riêng trong mảng "items" (KHÔNG gộp 2 khách thành 1 đơn!).
           - Với MỖI thẻ đơn hàng nhìn thấy trong ảnh:
             * Nếu có dòng "Mã OV:" dạng "OV214355611103957_SOOL_127154490310": tách phần trước "_SOOL_" làm invoice_code ("OV214355611103957") và phần sau "_SOOL_" làm delivery_code ("127154490310").
             * Nếu KHÔNG có Mã OV (như màn Giao hàng v1.0.4 hoặc Quản lý đơn hàng): lấy dãy số xanh lớn ở góc phải thanh tiêu đề thẻ (thường 12–16 chữ số, VD: "1345137659898740" hoặc "126966057211") làm delivery_code, để invoice_code = "".
             * delivery_slot: Dòng mốc giao (VD: "Hôm nay 08:00 - 12:00", "Hôm nay 12:00 - 16:00", "Trước 14:44 24/11/2026").
             * is_store_pickup: true nếu có chữ "nhận tại siêu thị" hoặc icon ngôi nhà siêu thị; ngược lại false.
             * has_shipping_fee_line: !is_store_pickup.
             * customer_name: Giá trị sau "Tên khách hàng:" (ghép đầy đủ nếu tên xuống 2 dòng). NẾU bị che bởi biểu tượng con mắt gạch chéo -> trả về "". TUYỆT ĐỐI KHÔNG BỊA DỮ LIỆU.
             * customer_phone: Giá trị sau "Số điện thoại:" (chỉ chữ số, VD "0904945702"). Nếu bị che mắt -> "".
             * customer_phone_last4: 4 số cuối của customer_phone nếu có, ngược lại "".
             * receiver_name: Giá trị sau "Tên người nhận:" (nếu có và không bị che mắt).
             * receiver_phone: Giá trị sau "Số điện thoại người nhận:" (nếu có và không bị che mắt).
             * delivery_address: Giá trị sau "Địa chỉ:" (ghép đầy đủ các dòng địa chỉ, bỏ cụm lặp thừa nếu có).
             * collect_amount: Số tiền ở "Tổng tiền phải thu:" nếu có (VD 601500), nếu không hiển thị trên thẻ thì trả về 0.
             * total_amount: giống collect_amount nếu có, không thì trả về 0.
             * note: Giá trị sau "Ghi chú:" nếu có (bỏ chữ nút "Chọn", "Bắt đầu giao", "Chat với khách").
             * bounding_box: null, rotation_degrees: 0.

        Trả về DUY NHẤT 1 JSON hợp lệ đúng cấu trúc sau (không thêm markdown ```json):
        {
          "source_type": "receipt_photo" | "app_screenshot",
          "items": [
            {
              "invoice_code": "OV...",
              "delivery_code": "",
              "delivery_slot": "",
              "delivery_time_text": "",
              "summary": "",
              "has_shipping_fee_line": true,
              "has_bank_transfer_line": false,
              "is_store_pickup": false,
              "total_amount": 0,
              "collect_amount": 0,
              "transfer_amount": 0,
              "points_used": 0,
              "payment_method": "TIEN_MAT",
              "customer_name": "",
              "customer_phone": "",
              "customer_phone_last4": "",
              "receiver_name": "",
              "receiver_phone": "",
              "delivery_address": "",
              "note": "",
              "staff_code": "",
              "bounding_box": [0, 0, 1000, 1000],
              "rotation_degrees": 0
            }
          ]
        }
        """

        let itemSchema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "invoice_code": ["type": "STRING"],
                "delivery_code": ["type": "STRING"],
                "delivery_slot": ["type": "STRING"],
                "delivery_time_text": ["type": "STRING"],
                "summary": ["type": "STRING"],
                "has_shipping_fee_line": ["type": "BOOLEAN"],
                "has_bank_transfer_line": ["type": "BOOLEAN"],
                "is_store_pickup": ["type": "BOOLEAN"],
                "total_amount": ["type": "INTEGER"],
                "collect_amount": ["type": "INTEGER"],
                "transfer_amount": ["type": "INTEGER"],
                "points_used": ["type": "INTEGER"],
                "payment_method": ["type": "STRING", "enum": ["TIEN_MAT", "CHUYEN_KHOAN_ST"]],
                "customer_name": ["type": "STRING"],
                "customer_phone": ["type": "STRING"],
                "customer_phone_last4": ["type": "STRING"],
                "receiver_name": ["type": "STRING"],
                "receiver_phone": ["type": "STRING"],
                "delivery_address": ["type": "STRING"],
                "note": ["type": "STRING"],
                "staff_code": ["type": "STRING"],
                "bounding_box": [
                    "type": "ARRAY",
                    "items": ["type": "NUMBER"],
                    "nullable": true
                ],
                "rotation_degrees": ["type": "INTEGER"]
            ],
            "required": [
                "invoice_code",
                "summary",
                "has_shipping_fee_line",
                "has_bank_transfer_line",
                "is_store_pickup",
                "total_amount",
                "collect_amount",
                "transfer_amount",
                "payment_method",
                "customer_name"
            ]
        ]

        let responseSchema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "source_type": ["type": "STRING", "enum": ["receipt_photo", "app_screenshot"]],
                "items": [
                    "type": "ARRAY",
                    "items": itemSchema
                ]
            ],
            "required": ["source_type", "items"]
        ]

        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt],
                        [
                            "inline_data": [
                                "mime_type": "image/jpeg",
                                "data": base64Image
                            ]
                        ]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": 0.1,
                "mediaResolution": "MEDIA_RESOLUTION_HIGH",
                "responseMimeType": "application/json",
                "responseSchema": responseSchema
            ]
        ]

        // Ưu tiên Key chạy model Flash bản đầy đủ trước bản -lite để đọc hóa đơn/nhiều thẻ chính xác nhất!
        let text = try await sendGeminiRequestWithFallback(settings: settings, body: body, preferHighAccuracy: true)
        let cleaned = extractJSONObject(from: text)
        guard let data = cleaned.data(using: .utf8) else {
            throw GeminiError.decodingFailed("UTF-8 conversion error")
        }
        do {
            let decoded = try JSONDecoder().decode(GeminiImageAnalysisResult.self, from: data)
            let sanitized = decoded.items.map { sanitizeExtractedItem($0) }
            return GeminiImageAnalysisResult(sourceType: decoded.sourceType, items: sanitized)
        } catch {
            throw GeminiError.decodingFailed("\(error.localizedDescription)\nRaw: \(cleaned.prefix(300))")
        }
    }

    /// Dự phòng dùng Gemini AI đọc dãy số dưới mã vạch tích điểm nếu ảnh màn hình mờ làm Vision không quét được
    func extractLoyaltyBarcodeFallback(_ image: UIImage, settings: AppSettings) async -> String? {
        guard settings.isGeminiConfigured, let jpegData = ImageStorageService.shared.prepareJPEGForGemini(image) else {
            return nil
        }
        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": "Đọc duy nhất dãy mã số / mã ký tự tích điểm nằm trên hoặc dưới mã vạch (barcode) trong ảnh chụp màn hình này. Chỉ trả về đúng mã (không giải thích, không dấu cách thừa). Nếu không thấy mã vạch thì trả về chuỗi rỗng."],
                        ["inline_data": ["mime_type": "image/jpeg", "data": jpegData.base64EncodedString()]]
                    ]
                ]
            ],
            "generationConfig": ["temperature": 0.0, "maxOutputTokens": 128]
        ]
        if let reply = try? await sendGeminiRequestWithFallback(settings: settings, body: body) {
            let clean = reply.components(separatedBy: .whitespacesAndNewlines).joined()
            return clean.isEmpty ? nil : clean
        }
        return nil
    }

    /// Phân tích 1 tờ hóa đơn ĐÃ được Apple Vision trên iPhone cắt riêng & xoay thẳng đứng:
    /// - Cấp độ 2: Gửi ảnh ĐÃ CẮT NỀN SẮC NÉT giữ bề ngang ~1200px (bill dài tới 3400px, JPEG 0.90) + khử bóng đổ GPU CoreImage
    /// - Cấp độ 3: Đính kèm mã OV chuẩn 100% từ mã QR (nếu có) + text Apple Vision thô đối chiếu 2 nguồn
    /// - Cấp độ 4 & 5: Bật `MEDIA_RESOLUTION_HIGH` + trả thêm `line_items_sum` (tổng dọc từng món) để iPhone tự kiểm toán học!
    func analyzePreCroppedReceipt(
        _ croppedImage: UIImage,
        visionHintText: String? = nil,
        qrVerifiedOVCode: String? = nil,
        preEncodedJPEG: Data? = nil,
        settings: AppSettings
    ) async throws -> GeminiExtractedItem? {
        let keys = settings.geminiApiKeys
        guard !keys.isEmpty else { throw GeminiError.missingApiKey }
        let jpegData: Data
        if let ready = preEncodedJPEG, !ready.isEmpty {
            jpegData = ready
        } else if let encoded = ImageStorageService.shared.prepareCompactJPEGForSingleReceipt(croppedImage) {
            jpegData = encoded
        } else {
            throw GeminiError.invalidImage
        }

        let base64Image = jpegData.base64EncodedString()
        let currentYear = Calendar.current.component(.year, from: Date())
        let qrHintLine: String
        if let qrOV = qrVerifiedOVCode, qrOV.isValidBHXInvoiceCode {
            qrHintLine = "\n- MÃ QR CHUẨN TUYỆT ĐỐI 100% (đã giải mã toán học từ QR góc trên-phải): \"\(qrOV)\" → BẮT BUỘC dùng đúng chuỗi này cho `invoice_code`!"
        } else {
            qrHintLine = ""
        }

        let hintSection: String
        if let rawHint = visionHintText?.trimmingCharacters(in: .whitespacesAndNewlines), !rawHint.isEmpty {
            hintSection = """

            Dưới đây là text OCR thô từ Apple Vision trên iPhone (CHỈ dùng tham khảo đối chiếu, luôn lấy ẢNH THẬT làm chuẩn tuyệt đối nếu khác nhau):
            ---
            \(String(rawHint.prefix(2400)))
            ---
            """
        } else {
            hintSection = ""
        }

        let prompt = """
        Ảnh này là 1 TỜ HÓA ĐƠN GIẤY BÁCH HÓA XANH ĐÃ CẮT SẠCH NỀN VÀ XOAY THẲNG ĐỨNG (có mã QR vuông ở góc trên bên phải cạnh Số CT: OV...).
        Lưu ý: giấy in nhiệt BHX đôi khi có 1 vệt sọc trắng dọc từ đầu in làm đứt nét 1 chữ số (VD số 0 trông như dấu ngoặc hoặc số 5 bị khuyết giữa) — hãy đối chiếu kỹ nét chữ và phép cộng dọc!
        Hãy đọc CHÍNH XÁC TUYỆT ĐỐI từng chữ số trên ảnh hóa đơn này:\(qrHintLine)
        - invoice_code: Số CT bắt đầu bằng "OV" và đủ 17 ký tự (OV + 15 chữ số). Sửa "0V" -> "OV". Kiểm tra kỹ từng số (chú ý 1/4, 6/8/0). Nếu không đủ 17 ký tự -> trả "".
        - delivery_time_text: Ngày giờ "dd/MM/yyyy HH:mm" ngay dưới Số CT. Lưu ý năm hiện tại là \(currentYear) (cẩn thận không đọc nhầm số 6 thành 8 như 2028!).
        - staff_code: Mã NV gồm 6 chữ số sau "NV:" (VD "277830", KHÔNG gộp dấu ":" thành số 1).
        - summary: Tóm tắt ngắn gọn, sạch tiếng Việt 3-5 mặt hàng chính (KHÔNG chép mã OV, đường kẻ, lời cảm ơn hay dòng tích điểm).
        - has_shipping_fee_line: true nếu có BẤT KỲ dòng nào chứa "phí giao hàng" (kể cả quà tặng 0đ); ngược lại false.
        - is_store_pickup: !has_shipping_fee_line.
        - delivery_slot: Khung giao nếu có ("Siêu tốc", "Khung dài 4h", "Khung ngắn 30 phút", "Tiết kiệm 24h").
        - line_items_sum: Cộng tổng cột "Thành tiền" bên phải của TẤT CẢ các dòng mặt hàng nhìn thấy trên bill (số nguyên VNĐ; nếu không rõ/quá mờ để 0). Dùng để kiểm toán học đối chiếu với Tổng tiền!
        - total_amount: Số nguyên VNĐ ở dòng "Tổng tiền:".
        - points_used: Lấy tổng số tiền khấu trừ (số nguyên dương VNĐ) ở các dòng trừ điểm / Quà Tặng VIP / Phiếu mua hàng nằm trong khối thanh toán (VD: "Điểm sử dụng", "Trừ điểm", "Tiêu điểm", "Đổi điểm", "Quà tặng VIP", "Phiếu mua hàng / PMH / Voucher"). Nếu in dấu âm "-15.000" thì trả 15000; nếu ghi số điểm (VD "15 điểm" giảm 15.000đ) thì trả 15000 VNĐ. Nếu KHÔNG có dòng trừ điểm/voucher nào -> trả 0 (tuyệt đối KHÔNG lấy nhầm Tổng tiền hay Tiền thu khách).
        - has_bank_transfer_line: true nếu có chữ "Chuyển khoản"; ngược lại false.
        - transfer_amount: Số nguyên VNĐ ở dòng "Chuyển khoản" (mặc định 0).
        - collect_amount: Số nguyên VNĐ ở dòng "Tổng tiền thu khách hàng:" (nếu ghi 0 -> BẮT BUỘC trả 0! Nếu không có dòng này thì lấy "Tiền mặt làm tròn" hoặc total_amount).
        - KIỂM TRA TOÁN HỌC BẮT BUỘC: Đọc ĐÚNG số in trên dòng "Tổng tiền thu khách hàng:" làm chuẩn tuyệt đối. Thông thường (total_amount - points_used - transfer_amount) ≈ collect_amount, HOẶC nếu "Tổng tiền:" trên phiếu đã trừ sẵn điểm rồi thì (total_amount - transfer_amount) ≈ collect_amount (làm tròn đến 500đ/1.000đ).
        - payment_method: "CHUYEN_KHOAN_ST" nếu has_bank_transfer_line == true hoặc (transfer_amount > 0 && collect_amount == 0); ngược lại "TIEN_MAT".
        - customer_name: Tên khách từ dòng cuối "Hóa đơn tích điểm cho A/C <Tên> ***<4 số>".
        - customer_phone_last4: Đúng 4 chữ số cuối sau dấu ***.
        \(hintSection)
        Trả về DUY NHẤT 1 JSON object hợp lệ.
        """

        let itemSchema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "invoice_code": ["type": "STRING"],
                "delivery_slot": ["type": "STRING"],
                "delivery_time_text": ["type": "STRING"],
                "summary": ["type": "STRING"],
                "has_shipping_fee_line": ["type": "BOOLEAN"],
                "has_bank_transfer_line": ["type": "BOOLEAN"],
                "is_store_pickup": ["type": "BOOLEAN"],
                "line_items_sum": ["type": "INTEGER"],
                "total_amount": ["type": "INTEGER"],
                "collect_amount": ["type": "INTEGER"],
                "transfer_amount": ["type": "INTEGER"],
                "points_used": ["type": "INTEGER"],
                "payment_method": ["type": "STRING", "enum": ["TIEN_MAT", "CHUYEN_KHOAN_ST"]],
                "customer_name": ["type": "STRING"],
                "customer_phone_last4": ["type": "STRING"],
                "staff_code": ["type": "STRING"]
            ],
            "required": [
                "invoice_code",
                "summary",
                "has_shipping_fee_line",
                "has_bank_transfer_line",
                "is_store_pickup",
                "total_amount",
                "collect_amount",
                "transfer_amount",
                "points_used",
                "payment_method"
            ]
        ]

        let requestBody: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt],
                        [
                            "inline_data": [
                                "mime_type": "image/jpeg",
                                "data": base64Image
                            ]
                        ]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": 0.05,
                "mediaResolution": "MEDIA_RESOLUTION_HIGH",
                "responseMimeType": "application/json",
                "responseSchema": itemSchema
            ]
        ]

        let rawText = try await sendGeminiRequestWithFallback(settings: settings, body: requestBody, preferHighAccuracy: true)
        let cleanedJSON = extractJSONObject(from: rawText)
        guard let jsonData = cleanedJSON.data(using: .utf8) else {
            throw GeminiError.decodingFailed("Không tạo được UTF-8 data")
        }
        let decoded = try JSONDecoder().decode(GeminiExtractedItem.self, from: jsonData)
        return sanitizeExtractedItem(decoded)
    }

    /// Cấp độ 3 & 5: Kiểm chứng phóng đại riêng vùng KHỐI TIỀN & CHÂN BILL (bottom 58%, JPEG 0.92, MEDIA_RESOLUTION_HIGH)
    /// CHỈ tự động kích hoạt khi Apple Vision (offline) và Gemini (lượt 1) đọc LỆCH NHAU về tiền thu hoặc 4 số cuối SĐT!
    struct ROIVerificationResult: Codable {
        let totalAmount: Int?
        let collectAmount: Int?
        let pointsUsed: Int?
        let transferAmount: Int?
        let customerPhoneLast4: String?

        enum CodingKeys: String, CodingKey {
            case totalAmount = "total_amount"
            case collectAmount = "collect_amount"
            case pointsUsed = "points_used"
            case transferAmount = "transfer_amount"
            case customerPhoneLast4 = "customer_phone_last4"
        }
    }

    func verifyReceiptMoneyAndFooterROI(
        _ croppedImage: UIImage,
        visionItem: GeminiExtractedItem,
        aiItem: GeminiExtractedItem,
        settings: AppSettings
    ) async -> ROIVerificationResult? {
        guard settings.isGeminiConfigured,
              let roiData = ImageStorageService.shared.cropReceiptMoneyAndFooterROI(croppedImage) else {
            return nil
        }

        let prompt = """
        Ảnh phóng to phần dưới hóa đơn Bách Hóa Xanh (khối tiền thanh toán & dòng tích điểm cuối cùng).
        Hai bộ đọc trước đang có điểm lệch (có thể do vệt sọc trắng dọc của đầu in nhiệt):
        - Bộ đọc 1 (Vision): tổng=\(visionItem.totalAmount ?? 0), thu=\(visionItem.collectAmount ?? 0), điểm=\(visionItem.pointsUsed ?? 0), ck=\(visionItem.transferAmount ?? 0), last4="\(visionItem.customerPhoneLast4 ?? "")"
        - Bộ đọc 2 (AI): tổng=\(aiItem.totalAmount ?? 0), thu=\(aiItem.collectAmount ?? 0), điểm=\(aiItem.pointsUsed ?? 0), ck=\(aiItem.transferAmount ?? 0), last4="\(aiItem.customerPhoneLast4 ?? "")"
        Hãy soi thật kỹ từng chữ số in trên ảnh phóng to này và trả về DUY NHẤT JSON chính xác nhất:
        {"total_amount": int, "collect_amount": int, "points_used": int, "transfer_amount": int, "customer_phone_last4": "4 chữ số cuối sau dấu ***"}
        """

        let schema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "total_amount": ["type": "INTEGER"],
                "collect_amount": ["type": "INTEGER"],
                "points_used": ["type": "INTEGER"],
                "transfer_amount": ["type": "INTEGER"],
                "customer_phone_last4": ["type": "STRING"]
            ],
            "required": ["total_amount", "collect_amount", "points_used", "transfer_amount", "customer_phone_last4"]
        ]

        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["text": prompt],
                    ["inline_data": ["mime_type": "image/jpeg", "data": roiData.base64EncodedString()]]
                ]
            ]],
            "generationConfig": [
                "temperature": 0.0,
                "mediaResolution": "MEDIA_RESOLUTION_HIGH",
                "responseMimeType": "application/json",
                "responseSchema": schema
            ]
        ]

        guard let reply = try? await sendGeminiRequestWithFallback(settings: settings, body: body, preferHighAccuracy: true),
              let data = extractJSONObject(from: reply).data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ROIVerificationResult.self, from: data) else {
            return nil
        }
        return decoded
    }

    /// Cấp độ 3 & 4: Động cơ Đối chiếu chéo QR + Tổng dọc + Làm tròn 500đ/1.000đ + Kiểm tra năm + Đồng thuận 2 lớp (Vision ↔ Gemini)
    func reconcileReceiptWithMathGuard(
        aiItem: GeminiExtractedItem,
        visionItem: GeminiExtractedItem?,
        qrVerifiedOV: String?,
        roiCheck: ROIVerificationResult? = nil
    ) -> (item: GeminiExtractedItem, qrLocked: Bool, dualEngineConsensus: Bool, verificationAlert: String?) {
        var alerts: [String] = []

        // 1. Khóa mã OV chuẩn 100% từ mã QR (Reed-Solomon ground truth > AI > Vision)
        let qrLocked: Bool
        let resolvedOV: String?
        if let qr = qrVerifiedOV, qr.isValidBHXInvoiceCode {
            qrLocked = true
            resolvedOV = qr
        } else if let aiOV = aiItem.invoiceCode, aiOV.isValidBHXInvoiceCode {
            qrLocked = false
            resolvedOV = aiOV
        } else {
            qrLocked = false
            resolvedOV = visionItem?.invoiceCode
        }

        // 2. Hợp nhất kết quả kiểm chứng phóng đại ROI (nếu có chạy lượt 2 khi lệch Vision <-> AI)
        var total = roiCheck?.totalAmount ?? aiItem.totalAmount ?? 0
        var collect = roiCheck?.collectAmount ?? aiItem.collectAmount ?? 0
        let points = roiCheck?.pointsUsed ?? aiItem.pointsUsed ?? 0
        let transfer = roiCheck?.transferAmount ?? aiItem.transferAmount ?? 0
        let lineSum = aiItem.lineItemsSum ?? 0
        let roiDigits = (roiCheck?.customerPhoneLast4 ?? "").filter { $0.isNumber }
        let aiDigits = (aiItem.customerPhoneLast4 ?? "").filter { $0.isNumber }
        let last4: String?
        if roiDigits.count == 4 {
            last4 = roiDigits
        } else if aiDigits.count == 4 {
            last4 = aiDigits
        } else {
            last4 = visionItem?.customerPhoneLast4
        }

        // 3. Kiểm tra toán học Cấp độ 4: Bắt lỗi sọc trắng đầu in nhiệt làm tiền thu bị lẻ không phải bội số 500đ (VD 192.100 hoặc 192.008)
        let expectedCollect = max(0, total - points - transfer)
        if collect > 0 && collect % 500 != 0 {
            let visionCollect = visionItem?.collectAmount ?? 0
            if expectedCollect > 0 && expectedCollect % 500 == 0 && abs(expectedCollect - collect) <= 1000 {
                collect = expectedCollect
            } else if visionCollect > 0 && visionCollect % 500 == 0 && abs(visionCollect - collect) <= 1000 {
                collect = visionCollect
            } else if lineSum > 0 {
                let sumExpected = max(0, lineSum - points - transfer)
                if sumExpected > 0 && sumExpected % 500 == 0 && abs(sumExpected - collect) <= 1000 {
                    collect = sumExpected
                }
            }
        }

        // 4. Đối chiếu Tổng dọc từng mặt hàng (line_items_sum) vs Tổng tiền
        if lineSum > 0 && total > 0 {
            let gap = abs(lineSum - total)
            if gap > 2000 && abs(gap - points) > 2000 {
                // Nếu Vision đọc Tổng tiền khớp đúng Tổng dọc mà AI bị sọc -> ưu tiên giá trị khớp toán học!
                if let vTotal = visionItem?.totalAmount, abs(vTotal - lineSum) <= 1000 {
                    total = vTotal
                    if points == 0 && transfer == 0 && abs(collect - total) > 1000 {
                        collect = total
                    }
                } else {
                    alerts.append("Tổng từng món (\(lineSum.vndFormatted)) lệch Tổng bill (\(total.vndFormatted)) — kiểm tra lại số tiền")
                }
            }
        }

        // 5. Kiểm tra đồng thuận 2 động cơ (Apple Vision vs Gemini)
        var dualConsensus = false
        if let v = visionItem {
            let vCollect = v.collectAmount ?? 0
            let moneyAgreed = (vCollect == 0 && collect == 0) || (vCollect > 0 && abs(vCollect - collect) <= 1000)
            let vLast4 = (v.customerPhoneLast4 ?? "").filter { $0.isNumber }
            let resolvedLast4Clean = (last4 ?? "").filter { $0.isNumber }
            let last4Agreed = vLast4.count != 4 || resolvedLast4Clean.count != 4 || vLast4 == resolvedLast4Clean
            let ovAgreed = qrLocked || (v.invoiceCode == resolvedOV)

            if moneyAgreed && last4Agreed && ovAgreed {
                dualConsensus = true
            } else if roiCheck == nil {
                if !moneyAgreed && vCollect > 0 {
                    alerts.append("Vision đọc thu \(vCollect.vndFormatted) ≠ AI \(collect.vndFormatted) — liếc kiểm tra lại")
                }
                if !last4Agreed {
                    alerts.append("4 số cuối SĐT có nét sọc mờ (Vision •••\(vLast4) ≠ AI •••\(resolvedLast4Clean))")
                }
            } else {
                // Đã qua lượt kiểm chứng phóng đại ROI -> đánh dấu tin cậy nếu đã xác nhận!
                dualConsensus = true
            }
        }

        // 6. Kiểm tra năm hợp lệ (chống lỗi OCR đọc năm 2026 thành 2028)
        let currentYear = Calendar.current.component(.year, from: Date())
        var safeTimeText = aiItem.deliveryTimeText
        if let rawTime = safeTimeText,
           let match = rawTime.range(of: #"/(\d{4})\b"#, options: .regularExpression) {
            let yrStr = String(rawTime[match].dropFirst())
            if let yr = Int(yrStr), yr > currentYear {
                safeTimeText = rawTime.replacingOccurrences(of: "/\(yr)", with: "/\(currentYear)")
            }
        }

        let sanitized = sanitizeExtractedItem(
            GeminiExtractedItem(
                invoiceCode: resolvedOV,
                deliveryCode: aiItem.deliveryCode,
                deliverySlot: aiItem.deliverySlot,
                deliveryTimeText: safeTimeText,
                summary: aiItem.summary,
                hasShippingFeeLine: aiItem.hasShippingFeeLine,
                hasBankTransferLine: aiItem.hasBankTransferLine,
                isStorePickup: aiItem.isStorePickup,
                totalAmount: total,
                collectAmount: collect,
                transferAmount: transfer,
                pointsUsed: points,
                paymentMethod: aiItem.paymentMethod,
                customerName: aiItem.customerName,
                customerPhone: aiItem.customerPhone,
                customerPhoneLast4: last4,
                receiverName: aiItem.receiverName,
                receiverPhone: aiItem.receiverPhone,
                deliveryAddress: aiItem.deliveryAddress,
                note: aiItem.note,
                staffCode: aiItem.staffCode,
                boundingBox: aiItem.boundingBox,
                rotationDegrees: aiItem.rotationDegrees,
                lineItemsSum: aiItem.lineItemsSum
            )
        )

        let combinedAlert = alerts.isEmpty ? nil : alerts.joined(separator: " • ")
        return (sanitized, qrLocked, dualConsensus, combinedAlert)
    }

    /// Kết quả đọc song song 2 động cơ (Apple Vision Lượt 2 `.accurate` || Gemini AI + ROI + Math Guard) cho 1 hóa đơn
    struct DualEngineReceiptOutcome {
        let sourceType: GeminiImageSourceType
        let result: GeminiImageAnalysisResult?
        let originalImage: UIImage
        let preCroppedImage: UIImage?
        let visionRawText: String
        let qrVerifiedOV: Bool
        let dualEngineVerified: Bool
        let verificationAlert: String?
        let errorReason: String?
        let wasCancelled: Bool
    }

    func shortErrorReason(_ error: Error) -> String {
        let msg = error.localizedDescription
        let lower = msg.lowercased()
        if lower.contains("insufficient_quota") || lower.contains("billing") {
            return "API hết hạn mức / chưa nạp credit"
        }
        if msg.contains("429") { return "AI hết lượt (429)" }
        if msg.contains("404") { return "Model 404 — đổi Model trong Cài đặt" }
        if msg.contains("401") { return "Lỗi API Key (401)" }
        if msg.contains("403") || msg.contains("400") || msg.contains("API_KEY") { return "Lỗi API Key" }
        if msg.contains("503") || msg.contains("500") || msg.contains("502") || msg.contains("504") { return "Server AI bận" }
        return "Mạng yếu / AI timeout"
    }

    /// Động cơ chuẩn 5 cấp (dùng chung cho cả quét ngầm ngay trong Camera lẫn CaptureOrderView):
    /// Chạy SONG SONG 100%: (Apple Vision Lượt 2 `.accurate` + khử bóng) || (Gemini/ChatGPT AI trên ảnh đã cắt nét) -> Đối soát ROI -> Math Guard!
    func runDualEngineOnCandidate(
        _ candidate: PreSplitCandidate,
        settings: AppSettings
    ) async -> DualEngineReceiptOutcome {
        var reason = "AI không trả về dữ liệu"
        do {
            async let visionPass2Task = LocalBHXOCRService.shared.parseSingleUprightReceiptWithText(
                candidate.croppedImage,
                knownQROVCode: candidate.pass1QROVCode
            )
            async let geminiTask = self.analyzePreCroppedReceipt(
                candidate.croppedImage,
                visionHintText: nil,
                qrVerifiedOVCode: candidate.pass1QROVCode,
                preEncodedJPEG: candidate.preEncodedGeminiJPEG,
                settings: settings
            )

            let (v2Item, v2RawText, v2QROV) = await visionPass2Task
            let aiItemOpt = try await geminiTask
            let effectiveQROV = v2QROV ?? candidate.pass1QROVCode
            let vItem = v2Item ?? candidate.pass1DraftItem

            if let aiItem = aiItemOpt {
                let vCollect = vItem.collectAmount ?? 0
                let aCollect = aiItem.collectAmount ?? 0
                let moneyConflict = vCollect > 0 && abs(vCollect - aCollect) > 1000
                let vLast4 = (vItem.customerPhoneLast4 ?? "").filter { $0.isNumber }
                let aLast4 = (aiItem.customerPhoneLast4 ?? "").filter { $0.isNumber }
                let last4Conflict = vLast4.count == 4 && aLast4.count == 4 && vLast4 != aLast4

                var roiCheck: ROIVerificationResult? = nil
                if (moneyConflict || last4Conflict) && !Task.isCancelled {
                    roiCheck = await self.verifyReceiptMoneyAndFooterROI(
                        candidate.croppedImage,
                        visionItem: vItem,
                        aiItem: aiItem,
                        settings: settings
                    )
                }

                let reconciled = self.reconcileReceiptWithMathGuard(
                    aiItem: aiItem,
                    visionItem: vItem,
                    qrVerifiedOV: effectiveQROV,
                    roiCheck: roiCheck
                )

                if reconciled.item.invoiceCode?.isValidBHXInvoiceCode == true {
                    return DualEngineReceiptOutcome(
                        sourceType: .receiptPhoto,
                        result: GeminiImageAnalysisResult(sourceType: .receiptPhoto, items: [reconciled.item]),
                        originalImage: candidate.originalImage,
                        preCroppedImage: candidate.croppedImage,
                        visionRawText: v2RawText,
                        qrVerifiedOV: reconciled.qrLocked,
                        dualEngineVerified: reconciled.dualEngineConsensus,
                        verificationAlert: reconciled.verificationAlert,
                        errorReason: nil,
                        wasCancelled: false
                    )
                }
                reason = "AI không đọc được mã OV hợp lệ"
                AppErrorLogger.shared.log(
                    level: .warn,
                    category: .ai,
                    source: "GeminiService.runDualEngineOnCandidate",
                    message: reason,
                    detail: "aiOV=\(aiItem.invoiceCode ?? "nil"), qrOV=\(effectiveQROV ?? "nil"), visionOV=\(vItem.invoiceCode ?? "nil")"
                )
            }
        } catch is CancellationError {
            return DualEngineReceiptOutcome(
                sourceType: .receiptPhoto,
                result: nil,
                originalImage: candidate.originalImage,
                preCroppedImage: candidate.croppedImage,
                visionRawText: "",
                qrVerifiedOV: false,
                dualEngineVerified: false,
                verificationAlert: nil,
                errorReason: nil,
                wasCancelled: true
            )
        } catch {
            reason = shortErrorReason(error)
            AppErrorLogger.shared.log(
                level: .error,
                category: .ai,
                source: "GeminiService.runDualEngineOnCandidate",
                message: "Quét hóa đơn thất bại sau mọi lượt failover: \(reason)",
                detail: error.localizedDescription,
                httpStatus: extractHTTPStatus(from: error),
                metadata: [
                    "qrOV": candidate.pass1QROVCode ?? "none",
                    "activeKeys": "\(settings.activeGeminiKeyEntries.count)"
                ]
            )
        }

        return DualEngineReceiptOutcome(
            sourceType: .receiptPhoto,
            result: nil,
            originalImage: candidate.originalImage,
            preCroppedImage: candidate.croppedImage,
            visionRawText: "",
            qrVerifiedOV: false,
            dualEngineVerified: false,
            verificationAlert: nil,
            errorReason: reason,
            wasCancelled: false
        )
    }

    /// Đọc ảnh nguyên tấm (khi Pass 1 không cắt được khung riêng) song song AI + quét QR 3 tầng + kế thừa mã Live Camera OV
    func runWholeImageReceiptAI(
        _ image: UIImage,
        liveHintOV: String?,
        settings: AppSettings
    ) async -> DualEngineReceiptOutcome {
        do {
            async let aiResTask = self.analyzeImage(image, settings: settings)
            async let qrOVTask = LocalBHXOCRService.shared.detectOVCodeFromBarcodesMultiPass(image: image)
            let res = try await aiResTask
            let qrOV = await qrOVTask
            let effectiveQR = qrOV ?? (liveHintOV?.isValidBHXInvoiceCode == true ? liveHintOV : nil)
            var finalItems = res.items
            var qrLocked = false
            if res.sourceType == .receiptPhoto && finalItems.count == 1 {
                let rec = self.reconcileReceiptWithMathGuard(
                    aiItem: finalItems[0],
                    visionItem: nil,
                    qrVerifiedOV: effectiveQR
                )
                finalItems = [rec.item]
                qrLocked = rec.qrLocked
            }
            return DualEngineReceiptOutcome(
                sourceType: res.sourceType,
                result: GeminiImageAnalysisResult(sourceType: res.sourceType, items: finalItems),
                originalImage: image,
                preCroppedImage: nil,
                visionRawText: "",
                qrVerifiedOV: qrLocked,
                dualEngineVerified: false,
                verificationAlert: nil,
                errorReason: nil,
                wasCancelled: false
            )
        } catch is CancellationError {
            return DualEngineReceiptOutcome(
                sourceType: .receiptPhoto,
                result: nil,
                originalImage: image,
                preCroppedImage: nil,
                visionRawText: "",
                qrVerifiedOV: false,
                dualEngineVerified: false,
                verificationAlert: nil,
                errorReason: nil,
                wasCancelled: true
            )
        } catch {
            let reason = shortErrorReason(error)
            AppErrorLogger.shared.log(
                level: .error,
                category: .ai,
                source: "GeminiService.runWholeImageReceiptAI",
                message: "Quét ảnh nguyên tấm thất bại sau mọi lượt failover: \(reason)",
                detail: error.localizedDescription,
                httpStatus: extractHTTPStatus(from: error),
                metadata: [
                    "liveHintOV": liveHintOV ?? "none",
                    "activeKeys": "\(settings.activeGeminiKeyEntries.count)"
                ]
            )
            return DualEngineReceiptOutcome(
                sourceType: .receiptPhoto,
                result: nil,
                originalImage: image,
                preCroppedImage: nil,
                visionRawText: "",
                qrVerifiedOV: false,
                dualEngineVerified: false,
                verificationAlert: nil,
                errorReason: reason,
                wasCancelled: false
            )
        }
    }

    /// Bộ tự kiểm toán học & chuẩn hóa sau khi AI/OCR trả về:
    /// - Quy đổi `points_used` nếu AI đọc theo đơn vị điểm (VD 15 -> 15.000đ)
    /// - Chặn `points_used` vô lý (VD bằng đúng Tổng tiền / Tiền thu khách khi khách vẫn trả tiền)
    /// - Tự bù `total_amount` nếu bị 0 nhưng `collect_amount` > 0
    /// - Chuẩn hóa mã NV 6 số (bỏ số 1 thừa do đọc nhầm dấu ':')
    private func sanitizeExtractedItem(_ item: GeminiExtractedItem) -> GeminiExtractedItem {
        let collect = max(0, item.collectAmount ?? 0)
        let transfer = max(0, item.transferAmount ?? 0)
        var total = max(0, item.totalAmount ?? 0)
        var points = max(0, item.pointsUsed ?? 0)

        if total == 0 && (collect > 0 || transfer > 0) {
            total = collect + transfer
        }
        // Nếu AI đọc nhầm số điểm (VD 15 điểm) thay vì tiền VNĐ (15.000đ) mà nhân 1.000 khớp đúng tiền thu -> tự quy đổi!
        if total > 0 && points > 0 && points < 1000 {
            let scaled = points * 1000
            if abs((total - scaled - transfer) - collect) <= 1000 {
                points = scaled
            }
        }
        if total > 0 && points > 0 {
            if (collect > 0 && points >= total) ||
                (collect > 0 && points == collect && abs(total - collect) < points / 2) {
                points = 0
            }
        }

        var staff = (item.staffCode ?? "").filter { $0.isNumber }
        if staff.count == 7 && staff.hasPrefix("1") {
            staff = String(staff.dropFirst())
        }

        return GeminiExtractedItem(
            invoiceCode: item.invoiceCode,
            deliveryCode: item.deliveryCode,
            deliverySlot: item.deliverySlot,
            deliveryTimeText: item.deliveryTimeText,
            summary: item.summary,
            hasShippingFeeLine: item.hasShippingFeeLine,
            hasBankTransferLine: item.hasBankTransferLine,
            isStorePickup: item.isStorePickup,
            totalAmount: total,
            collectAmount: item.collectAmount ?? collect,
            transferAmount: transfer,
            pointsUsed: points,
            paymentMethod: item.paymentMethod,
            customerName: item.customerName,
            customerPhone: item.customerPhone,
            customerPhoneLast4: item.customerPhoneLast4,
            receiverName: item.receiverName,
            receiverPhone: item.receiverPhone,
            deliveryAddress: item.deliveryAddress,
            note: item.note,
            staffCode: staff.isEmpty ? item.staffCode : staff,
            boundingBox: item.boundingBox,
            rotationDegrees: item.rotationDegrees,
            lineItemsSum: item.lineItemsSum
        )
    }

    // MARK: - 2. Auto Classify Customer Note (Local iPhone AI + Optional Gemini Semantic)

    /// Phân tích tức thì 100% LOCAL trên iPhone 13 (Apple NaturalLanguage + phủ định & mệnh đề đối lập)
    func classifyCustomerNoteOffline(_ note: String) -> NoteClassificationResult {
        let local = LocalCustomerNoteAI.shared.analyze(note)
        return NoteClassificationResult(
            severity: local.severity,
            suggestedTags: local.suggestedTags,
            shortWarning: local.shortWarning
        )
    }

    /// Phân tích ngữ nghĩa bằng Gemini AI (hiểu đúng ngữ cảnh, phủ định tiếng Việt, tránh phân loại loạn; tự fallback offline nếu mất mạng)
    func classifyCustomerNoteAI(_ note: String, settings: AppSettings) async -> NoteClassificationResult {
        let offline = classifyCustomerNoteOffline(note)
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, settings.isGeminiConfigured else {
            return offline
        }

        let prompt = """
        Bạn là trợ lý phân loại ghi chú khách hàng cho nhân viên giao hàng Bách Hóa Xanh (BHX) tại Việt Nam.
        Hãy đọc thật kỹ ngữ nghĩa thực tế (chú ý câu phủ định như "không hay bùng", "chó đã nhốt", "nhìn khó tính nhưng rất dễ") của ghi chú sau:
        Ghi chú: "\(trimmed)"

        Quy tắc chọn "severity" (CHỈ chọn 1 trong 4 mức):
        - "red": Rủi ro cao thực sự (hay bùng/bom hàng, đặt không nhận, cố tình tắt máy, hủy ngang, chửi bới/gây sự, nhà chó dữ thả rông nguy hiểm).
        - "amber": Cần lưu ý đặc biệt khi giao (khách khó tính/kỹ tính, yêu cầu bỏ bọc/túi riêng, kiểm hàng kỹ, chỉ nhận giờ hành chính, bắt gọi trước, hẻm sâu khó tìm, không gọi buổi trưa).
        - "green": Khách tốt / thân thiện (khách quen, dễ tính, vui vẻ, hay bo thêm, chuyển khoản nhanh, cho để hàng trước cửa).
        - "neutral": Chỉ là thông tin mô tả trung tính (VD: "nhà cổng màu xanh", "nhà bán tạp hóa") không mang ý cảnh báo hay khen.

        Quy tắc chọn "suggested_tags" (tối đa 3 nhãn ngắn, ưu tiên dùng đúng các nhãn chuẩn sau nếu khớp):
        ["Hay bùng hàng", "Nhà chó dữ", "Khó tính", "Yêu cầu bỏ bọc", "Kiểm hàng kỹ", "Gọi trước", "Giao giờ hành chính", "Khách quen", "Dễ tính", "Hay chuyển khoản"]

        Trả về DUY NHẤT JSON đúng schema:
        {
          "severity": "red" | "amber" | "green" | "neutral",
          "suggested_tags": ["..."],
          "short_warning": "Tóm tắt thật ngắn gọn trong tối đa 8 từ tiếng Việt"
        }
        """

        let noteSchema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "severity": ["type": "STRING", "enum": ["red", "amber", "green", "neutral"]],
                "suggested_tags": [
                    "type": "ARRAY",
                    "items": ["type": "STRING"]
                ],
                "short_warning": ["type": "STRING"]
            ],
            "required": ["severity", "suggested_tags", "short_warning"]
        ]

        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": [
                "temperature": 0.05,
                "responseMimeType": "application/json",
                "responseSchema": noteSchema
            ]
        ]

        do {
            let text = try await sendGeminiRequestWithFallback(settings: settings, body: body)
            let cleaned = extractJSONObject(from: text)
            if let data = cleaned.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(NoteClassificationResult.self, from: data) {
                return parsed
            }
        } catch {
            AppErrorLogger.shared.log(
                level: .warn,
                category: .ai,
                source: "GeminiService.classifyCustomerNoteAI",
                message: "Phân loại ghi chú AI lỗi -> tự dùng offline",
                detail: error.localizedDescription,
                httpStatus: extractHTTPStatus(from: error)
            )
            print("[GeminiService] Note classify fallback to offline: \(error.localizedDescription)")
        }
        return offline
    }

    // MARK: - 3. Test API Key & Fetch Live Available Models

    func fetchAvailableModels(apiKey: String) async throws -> [String] {
        let firstKey = apiKey
            .components(separatedBy: CharacterSet(charactersIn: "\n\r,;"))
            .map { $0.components(separatedBy: .whitespacesAndNewlines).joined() }
            .first(where: { !$0.isEmpty }) ?? ""
        guard !firstKey.isEmpty else { throw GeminiError.missingApiKey }

        if firstKey.lowercased().hasPrefix("sk-") {
            guard let url = URL(string: "https://api.openai.com/v1/models") else {
                throw GeminiError.invalidURL
            }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("Bearer \(firstKey)", forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 20
            let (data, response) = try await CellularHTTPClient.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let msg = String(data: data, encoding: .utf8) ?? ""
                AppErrorLogger.shared.log(
                    level: .error,
                    category: .ai,
                    source: "GeminiService.fetchAvailableModels(OpenAI)",
                    message: "Lỗi tải danh sách model OpenAI (HTTP \(status))",
                    detail: String(msg.prefix(500)),
                    httpStatus: status
                )
                throw GeminiError.httpError(status, String(msg.prefix(500)))
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let models = json["data"] as? [[String: Any]] else {
                return ["gpt-4o-mini", "gpt-4.1-mini", "gpt-4o", "gpt-4.1"]
            }
            let visionModels = models.compactMap { $0["id"] as? String }.filter { id in
                let lower = id.lowercased()
                return (lower.hasPrefix("gpt-4o") || lower.hasPrefix("gpt-4.1") || lower.hasPrefix("gpt-5"))
                    && !lower.contains("audio") && !lower.contains("realtime") && !lower.contains("transcribe") && !lower.contains("tts")
            }.sorted()
            return visionModels.isEmpty ? ["gpt-4o-mini", "gpt-4.1-mini", "gpt-4o", "gpt-4.1"] : visionModels
        }

        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models") else {
            throw GeminiError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(firstKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 20
        let (data, response) = try await CellularHTTPClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let msg = String(data: data, encoding: .utf8) ?? ""
            AppErrorLogger.shared.log(
                level: .error,
                category: .ai,
                source: "GeminiService.fetchAvailableModels(Gemini)",
                message: "Lỗi tải danh sách model Gemini (HTTP \(status))",
                detail: String(msg.prefix(500)),
                httpStatus: status
            )
            throw GeminiError.httpError(status, String(msg.prefix(500)))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            return []
        }
        return models.compactMap { m in
            guard let methods = m["supportedGenerationMethods"] as? [String],
                  methods.contains("generateContent"),
                  let name = m["name"] as? String else { return nil }
            let short = name.replacingOccurrences(of: "models/", with: "")
            return short.contains("gemini") ? short : nil
        }
    }

    func testConnection(settings: AppSettings) async -> Result<String, Error> {
        let entries = settings.activeGeminiKeyEntries
        guard !entries.isEmpty else { return .failure(GeminiError.missingApiKey) }

        let body: [String: Any] = [
            "contents": [["parts": [["text": "Trả lời ngắn gọn 2 từ: OK BHX"]]]],
            "generationConfig": ["maxOutputTokens": 512]
        ]
        do {
            let (reply, usedModel, keyLabel) = try await sendGeminiRequestWithFallbackInfo(settings: settings, body: body)
            return .success("Kết nối thành công [\(keyLabel) • \(usedModel)]: \(reply.trimmingCharacters(in: .whitespacesAndNewlines))")
        } catch {
            AppErrorLogger.shared.log(
                level: .error,
                category: .ai,
                source: "GeminiService.testConnection",
                message: "Kiểm tra kết nối AI thất bại",
                detail: error.localizedDescription,
                httpStatus: extractHTTPStatus(from: error)
            )
            return .failure(error)
        }
    }

    /// Kiểm tra riêng 1 API Key (Gemini / OpenRouter / Groq / ChatGPT) & đúng Model đã chọn cho Key đó
    func testKeyEntry(_ entry: GeminiAPIKeyEntry) async -> Result<String, Error> {
        let cleanKey = entry.cleanedKey
        guard !cleanKey.isEmpty else { return .failure(GeminiError.missingApiKey) }

        let body: [String: Any] = [
            "contents": [["parts": [["text": "Trả lời ngắn gọn 2 từ: OK BHX"]]]],
            "generationConfig": ["maxOutputTokens": 512]
        ]
        let startedAt = Date()
        do {
            let reply = try await sendProviderRequest(
                entry: entry,
                model: entry.effectiveModel,
                apiKey: cleanKey,
                body: body,
                timeoutInterval: 25
            )
            return .success("OK [\(entry.providerLabel) • \(entry.effectiveModel)]: \(reply.trimmingCharacters(in: .whitespacesAndNewlines))")
        } catch {
            let ms = Int(Date().timeIntervalSince(startedAt) * 1000)
            AppErrorLogger.shared.log(
                level: .error,
                category: .ai,
                source: "GeminiService.testKeyEntry",
                message: "Kiểm tra Key \(entry.displayName) thất bại",
                detail: error.localizedDescription,
                httpStatus: extractHTTPStatus(from: error),
                durationMs: ms,
                metadata: [
                    "provider": entry.providerLabel,
                    "model": entry.effectiveModel,
                    "keyTail": "•••\(cleanKey.suffix(4))"
                ]
            )
            return .failure(error)
        }
    }

    // MARK: - Multi-Key Round-Robin Load Balancer & Full Failover Cooldown Pool

    /// Bộ điều phối đa luồng an toàn: chia tải đều qua TẤT CẢ API Key (Gemini, OpenRouter, Groq, ChatGPT)
    /// và ghi nhớ tạm (cooldown) các cặp (key, model) vừa dính lỗi để tự động chuyển sang Key khỏe ngay lập tức!
    private actor KeyModelPool {
        private var primaryCursor: Int = 0
        private var fallbackCursor: Int = 0
        private var cooldownUntil: [String: Date] = [:]

        func nextStartIndex(keyCount: Int, isFallbackTier: Bool = false) -> Int {
            guard keyCount > 0 else { return 0 }
            if isFallbackTier {
                let idx = fallbackCursor % keyCount
                fallbackCursor = (fallbackCursor + 1) % max(1, keyCount * 1000)
                return idx
            }
            let idx = primaryCursor % keyCount
            primaryCursor = (primaryCursor + 1) % max(1, keyCount * 1000)
            return idx
        }

        func isCoolingDown(model: String, key: String) -> Bool {
            let slot = "\(model)|\(key.suffix(8))"
            if let until = cooldownUntil[slot] {
                if until > Date() { return true }
                cooldownUntil.removeValue(forKey: slot)
            }
            return false
        }

        func markCooldown(model: String, key: String, statusCode: Int?) {
            let slot = "\(model)|\(key.suffix(8))"
            let duration: TimeInterval
            switch statusCode {
            case 404:
                duration = 6 * 3600 // Model không tồn tại -> né 6 giờ
            case 401, 403:
                duration = 300 // Key sai/hết hạn/chưa bật quyền -> né 5 phút
            case 429:
                duration = 65 // Vượt RPM/phút -> né 65s hồi lượt
            case 500, 502, 503, 504:
                duration = 20 // Server AI quá tải tạm thời -> né 20s
            default:
                duration = 10 // Timeout mạng / 400 / JSON rỗng -> né nhẹ 10s để Key khác cứu ngay
            }
            cooldownUntil[slot] = Date().addingTimeInterval(duration)
        }
    }

    private let keyModelPool = KeyModelPool()

    private func extractHTTPStatus(from error: Error) -> Int? {
        if case let GeminiError.httpError(code, _) = error {
            return code
        }
        return nil
    }

    private func isJSONResponseExpected(in body: [String: Any]) -> Bool {
        guard let genCfg = body["generationConfig"] as? [String: Any],
              let mime = genCfg["responseMimeType"] as? String else {
            return false
        }
        return mime.lowercased().contains("json")
    }

    private func validateReplyIfNeeded(_ reply: String, body: [String: Any]) throws {
        guard isJSONResponseExpected(in: body) else { return }
        let cleaned = extractJSONObject(from: reply)
        guard let data = cleaned.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data)) != nil else {
            throw GeminiError.decodingFailed("JSON trả về không hợp lệ (\(cleaned.prefix(120)))")
        }
    }

    private func sendProviderRequest(
        entry: GeminiAPIKeyEntry,
        model: String,
        apiKey: String,
        body: [String: Any],
        timeoutInterval: TimeInterval = 25
    ) async throws -> String {
        switch entry.provider {
        case .openRouter, .groq, .openAI:
            return try await sendOpenAICompatibleRequest(
                provider: entry.provider,
                model: model,
                apiKey: apiKey,
                geminiBody: body,
                timeoutInterval: timeoutInterval
            )
        case .gemini:
            return try await sendGeminiRequest(
                model: model,
                apiKey: apiKey,
                body: body,
                timeoutInterval: timeoutInterval
            )
        }
    }

    private func sendGeminiRequestWithFallback(
        settings: AppSettings,
        body: [String: Any],
        preferHighAccuracy: Bool = false
    ) async throws -> String {
        let (text, _, _) = try await sendGeminiRequestWithFallbackInfo(
            settings: settings,
            body: body,
            preferHighAccuracy: preferHighAccuracy
        )
        return text
    }

    /// Phân loại các Key OpenRouter Free làm lớp dự phòng (chỉ chạy khi toàn bộ Key Gemini/chính lỗi hoặc hết hạn mức)
    private func isFallbackOnlyKeyEntry(_ entry: GeminiKeyEntry) -> Bool {
        guard entry.provider == .openRouter else { return false }
        let m = entry.effectiveModel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return m.isEmpty || m == "openrouter/free" || m.hasSuffix(":free")
    }

    /// Động cơ Failover 100% + Xoay vòng phân tầng ưu tiên:
    /// - MỌI lỗi trên 1 Key (400, 401, 403, 404, 429, 500/502/503/504, timeout mạng, JSON hỏng/rỗng) đều ghi log + cooldown + tự nhảy Key khác.
    /// - Tầng 1 (Chính — Gemini...): Xoay vòng đều 100% qua các Key chính (Lượt 1 model chính → Lượt 2 model dự phòng Gemini).
    /// - Tầng 2 (Dự phòng — OpenRouter Free): Chỉ kích hoạt khi toàn bộ Tầng 1 lỗi/hết lượt (hoặc người dùng không bật Key chính nào).
    private func sendGeminiRequestWithFallbackInfo(
        settings: AppSettings,
        body: [String: Any],
        preferHighAccuracy: Bool = false
    ) async throws -> (text: String, model: String, keyLabel: String) {
        try Task.checkCancellation()
        let entries = settings.activeGeminiKeyEntries
        guard !entries.isEmpty else { throw GeminiError.missingApiKey }

        // Tổng thời gian tối đa cho 1 hóa đơn qua tất cả các lượt xoay vòng Key/Model (tránh treo vô hạn)
        let jobDeadline = Date().addingTimeInterval(50)

        // Tách 2 tầng ưu tiên và xoay vòng độc lập từng tầng
        let primaryRaw = entries.filter { !isFallbackOnlyKeyEntry($0) }
        let fallbackRaw = entries.filter { isFallbackOnlyKeyEntry($0) }

        var tiers: [(name: String, entries: [GeminiKeyEntry])] = []
        if !primaryRaw.isEmpty {
            let startIdx = await keyModelPool.nextStartIndex(keyCount: primaryRaw.count, isFallbackTier: false)
            let rotated = (0..<primaryRaw.count).map { primaryRaw[(startIdx + $0) % primaryRaw.count] }
            tiers.append((name: "primary", entries: rotated))
        }
        if !fallbackRaw.isEmpty {
            let startIdx = await keyModelPool.nextStartIndex(keyCount: fallbackRaw.count, isFallbackTier: true)
            let rotated = (0..<fallbackRaw.count).map { fallbackRaw[(startIdx + $0) % fallbackRaw.count] }
            tiers.append((name: "fallback", entries: rotated))
        }

        var lastError: Error = GeminiError.httpError(429, "Tất cả API Key & Model đang tạm hết hạn mức.")
        var triedSlots = Set<String>()
        var attemptsCount = 0

        let maxBackupDepth = max(
            settings.fallbackModelChain.count,
            max(settings.openRouterFallbackModelChain.count, max(settings.groqFallbackModelChain.count, settings.openAIFallbackModelChain.count))
        )

        outerTier: for tier in tiers {
            // Lượt 1 trong tầng: Chạy đúng Model người dùng cấu hình trên từng Key
            for entry in tier.entries {
                try Task.checkCancellation()
                let remaining = jobDeadline.timeIntervalSinceNow
                if remaining < 5 { break outerTier }

                let model = entry.effectiveModel
                let key = entry.cleanedKey
                let slot = "\(model)|\(key.suffix(8))"
                triedSlots.insert(slot)

                if await keyModelPool.isCoolingDown(model: model, key: key) {
                    continue
                }

                attemptsCount += 1
                let startedAt = Date()
                do {
                    let reply = try await sendProviderRequest(
                        entry: entry,
                        model: model,
                        apiKey: key,
                        body: body,
                        timeoutInterval: min(22, remaining)
                    )
                    try validateReplyIfNeeded(reply, body: body)
                    return (reply, model, entry.displayName)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    lastError = error
                    let statusCode = extractHTTPStatus(from: error)
                    let ms = Int(Date().timeIntervalSince(startedAt) * 1000)
                    await keyModelPool.markCooldown(model: model, key: key, statusCode: statusCode)
                    AppErrorLogger.shared.log(
                        level: .warn,
                        category: .ai,
                        source: "AI.Failover(\(entry.providerLabel))",
                        message: "Key \(entry.displayName) [\(model)] lỗi -> tự chuyển Key khác",
                        detail: error.localizedDescription,
                        httpStatus: statusCode,
                        durationMs: ms,
                        metadata: [
                            "provider": entry.providerLabel,
                            "tier": tier.name,
                            "keyName": entry.displayName,
                            "keyTail": "•••\(key.suffix(4))",
                            "model": model,
                            "pass": "1",
                            "attempt": "\(attemptsCount)"
                        ]
                    )
                    continue
                }
            }

            // Lượt 2 trong tầng: Nếu toàn bộ Model chính trong tầng này lỗi/hết lượt -> xoay vòng Model dự phòng tương ứng từng hãng!
            for depth in 0..<maxBackupDepth {
                for entry in tier.entries {
                    try Task.checkCancellation()
                    let remaining = jobDeadline.timeIntervalSinceNow
                    if remaining < 5 { break outerTier }

                    let providerBackups = settings.fallbackModels(for: entry.provider)
                    guard depth < providerBackups.count else { continue }
                    let model = providerBackups[depth]
                    let key = entry.cleanedKey
                    let slot = "\(model)|\(key.suffix(8))"
                    if triedSlots.contains(slot) { continue }
                    triedSlots.insert(slot)

                    if await keyModelPool.isCoolingDown(model: model, key: key) {
                        continue
                    }

                    attemptsCount += 1
                    let startedAt = Date()
                    do {
                        let reply = try await sendProviderRequest(
                            entry: entry,
                            model: model,
                            apiKey: key,
                            body: body,
                            timeoutInterval: min(22, remaining)
                        )
                        try validateReplyIfNeeded(reply, body: body)
                        return (reply, model, entry.displayName)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        lastError = error
                        let statusCode = extractHTTPStatus(from: error)
                        let ms = Int(Date().timeIntervalSince(startedAt) * 1000)
                        await keyModelPool.markCooldown(model: model, key: key, statusCode: statusCode)
                        AppErrorLogger.shared.log(
                            level: .warn,
                            category: .ai,
                            source: "AI.Backup(\(entry.providerLabel))",
                            message: "Dự phòng \(entry.displayName) [\(model)] lỗi -> thử tiếp",
                            detail: error.localizedDescription,
                            httpStatus: statusCode,
                            durationMs: ms,
                            metadata: [
                                "provider": entry.providerLabel,
                                "tier": tier.name,
                                "keyName": entry.displayName,
                                "keyTail": "•••\(key.suffix(4))",
                                "model": model,
                                "pass": "2",
                                "attempt": "\(attemptsCount)"
                            ]
                        )
                        continue
                    }
                }
            }
        }

        AppErrorLogger.shared.log(
            level: .error,
            category: .ai,
            source: "GeminiService.sendGeminiRequestWithFallbackInfo",
            message: "Toàn bộ \(entries.count) API Key đều thất bại (đã thử \(attemptsCount) lượt)",
            detail: lastError.localizedDescription,
            httpStatus: extractHTTPStatus(from: lastError),
            metadata: [
                "activeKeys": "\(entries.count)",
                "attempts": "\(attemptsCount)"
            ]
        )
        throw lastError
    }

    // MARK: - OpenAI / OpenRouter / Groq Compatible Vision Transport

    private func openAICompatibleEndpoint(for provider: AIKeyProvider) -> String {
        switch provider {
        case .openRouter: return "https://openrouter.ai/api/v1/chat/completions"
        case .groq: return "https://api.groq.com/openai/v1/chat/completions"
        case .openAI, .gemini: return "https://api.openai.com/v1/chat/completions"
        }
    }

    private func sendOpenAICompatibleRequest(
        provider: AIKeyProvider,
        model: String,
        apiKey: String,
        geminiBody: [String: Any],
        timeoutInterval: TimeInterval = 25,
        allowResponseFormat: Bool = true
    ) async throws -> String {
        try Task.checkCancellation()
        let cleanModel = model.components(separatedBy: .whitespacesAndNewlines).joined()
        let fallbackDefault: String = {
            switch provider {
            case .openRouter: return "openrouter/free"
            case .groq: return "qwen/qwen3.8-27b"
            default: return "gpt-4o-mini"
            }
        }()
        let effectiveModel = cleanModel.isEmpty ? fallbackDefault : cleanModel
        let cleanKey = apiKey.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !cleanKey.isEmpty else { throw GeminiError.missingApiKey }

        guard let url = URL(string: openAICompatibleEndpoint(for: provider)) else {
            throw GeminiError.invalidURL
        }

        // Chuyển đổi tự động payload Gemini (text + inline_data JPEG) sang chuẩn OpenAI Chat Completions Vision
        var promptTexts: [String] = []
        var imageDataURIs: [String] = []
        if let contents = geminiBody["contents"] as? [[String: Any]] {
            for content in contents {
                if let parts = content["parts"] as? [[String: Any]] {
                    for part in parts {
                        if let t = part["text"] as? String, !t.isEmpty {
                            promptTexts.append(t)
                        }
                        if let inline = part["inline_data"] as? [String: Any],
                           let b64 = inline["data"] as? String, !b64.isEmpty {
                            let mime = (inline["mime_type"] as? String) ?? "image/jpeg"
                            imageDataURIs.append("data:\(mime);base64,\(b64)")
                        }
                    }
                }
            }
        }

        let expectJSON = isJSONResponseExpected(in: geminiBody)
        var combinedPrompt = promptTexts.joined(separator: "\n")
        if expectJSON && !combinedPrompt.localizedCaseInsensitiveContains("json") {
            combinedPrompt += "\nTrả về JSON hợp lệ."
        }

        var messageContent: Any
        if imageDataURIs.isEmpty {
            messageContent = combinedPrompt
        } else {
            var blocks: [[String: Any]] = [
                ["type": "text", "text": combinedPrompt]
            ]
            for uri in imageDataURIs {
                var imgObj: [String: Any] = ["url": uri]
                if provider == .openAI {
                    imgObj["detail"] = "high"
                }
                blocks.append([
                    "type": "image_url",
                    "image_url": imgObj
                ])
            }
            messageContent = blocks
        }

        var payload: [String: Any] = [
            "model": effectiveModel,
            "messages": [
                [
                    "role": "user",
                    "content": messageContent
                ]
            ]
        ]

        let isReasoningModel = effectiveModel.lowercased().hasPrefix("o3-") || effectiveModel.lowercased().hasPrefix("o4-")
        if let genCfg = geminiBody["generationConfig"] as? [String: Any] {
            if !isReasoningModel, let temp = genCfg["temperature"] as? Double {
                payload["temperature"] = temp
            }
            if let maxTok = genCfg["maxOutputTokens"] as? Int, maxTok > 0 {
                // OpenRouter/Groq thường định tuyến qua model có reasoning -> đảm bảo tối thiểu 512 token để không cụt content!
                let safeMax = (provider == .openRouter || provider == .groq) ? max(512, maxTok) : maxTok
                if isReasoningModel {
                    payload["max_completion_tokens"] = safeMax
                } else {
                    payload["max_tokens"] = safeMax
                }
            }
        }
        if expectJSON && allowResponseFormat && provider != .openRouter {
            payload["response_format"] = ["type": "json_object"]
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        if provider == .openRouter {
            request.setValue("https://bhx-hai86-ship.pages.dev", forHTTPHeaderField: "HTTP-Referer")
            request.setValue("BHX Shipper", forHTTPHeaderField: "X-Title")
        }
        request.timeoutInterval = max(8, timeoutInterval)
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await CellularHTTPClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiError.emptyResponse
        }

        if !(200...299).contains(http.statusCode) {
            let msg = String(data: data, encoding: .utf8) ?? "Unknown \(provider.label) error"
            if allowResponseFormat && http.statusCode == 400 &&
                (msg.localizedCaseInsensitiveContains("response_format") || msg.localizedCaseInsensitiveContains("json_object")) {
                return try await sendOpenAICompatibleRequest(
                    provider: provider,
                    model: model,
                    apiKey: apiKey,
                    geminiBody: geminiBody,
                    timeoutInterval: timeoutInterval,
                    allowResponseFormat: false
                )
            }
            throw GeminiError.httpError(http.statusCode, String(msg.prefix(600)))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw GeminiError.emptyResponse
        }

        if let text = message["content"] as? String, let nonEmpty = text.nilIfEmpty {
            return nonEmpty
        }
        if let contentBlocks = message["content"] as? [[String: Any]] {
            let joined = contentBlocks.compactMap { $0["text"] as? String }.joined()
            if let nonEmpty = joined.nilIfEmpty {
                return nonEmpty
            }
        }
        throw GeminiError.emptyResponse
    }

    // MARK: - Google Gemini Transport

    private func supportsFastThinkingConfig(model: String) -> Bool {
        let lower = model.lowercased()
        // Gemini 2.5 dùng thinkingBudget=0; Gemini 3 / 3.5 dùng thinkingLevel="MINIMAL" để xuất JSON OCR nhanh gấp 2-4 lần!
        guard lower.contains("flash") else { return false }
        return lower.contains("2.5") || lower.contains("gemini-3") || lower.contains("latest")
    }

    private func bodyWithFastThinking(_ body: [String: Any], model: String) -> [String: Any] {
        var copy = body
        var genCfg = (copy["generationConfig"] as? [String: Any]) ?? [:]
        if genCfg["thinkingConfig"] == nil {
            let lower = model.lowercased()
            if lower.contains("gemini-3") {
                genCfg["thinkingConfig"] = ["thinkingLevel": "MINIMAL"]
            } else {
                genCfg["thinkingConfig"] = ["thinkingBudget": 0]
            }
        }
        copy["generationConfig"] = genCfg
        return copy
    }

    private func sendGeminiRequest(
        model: String,
        apiKey: String,
        body: [String: Any],
        timeoutInterval: TimeInterval = 25,
        allowThinkingOptimization: Bool = true
    ) async throws -> String {
        try Task.checkCancellation()
        let cleanModel = model
            .components(separatedBy: .whitespacesAndNewlines).joined()
            .replacingOccurrences(of: "models/", with: "")
        let cleanKey = apiKey.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !cleanKey.isEmpty else { throw GeminiError.missingApiKey }

        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(cleanModel):generateContent"
        guard let url = URL(string: endpoint) else { throw GeminiError.invalidURL }

        let appliedThinkingOpt = allowThinkingOptimization && supportsFastThinkingConfig(model: cleanModel)
        let effectiveBody = appliedThinkingOpt ? bodyWithFastThinking(body, model: cleanModel) : body

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(cleanKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = max(8, timeoutInterval)
        request.httpBody = try JSONSerialization.data(withJSONObject: effectiveBody)

        let (data, response) = try await CellularHTTPClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiError.emptyResponse
        }

        if !(200...299).contains(http.statusCode) {
            let msg = String(data: data, encoding: .utf8) ?? "Unknown error"
            // Fallback tức thì khi BẤT KỲ model nào trả 400 (kể cả lỗi chung INVALID_ARGUMENT không ghi rõ chữ "thinking")
            if appliedThinkingOpt && http.statusCode == 400 {
                return try await sendGeminiRequest(
                    model: model,
                    apiKey: apiKey,
                    body: body,
                    timeoutInterval: timeoutInterval,
                    allowThinkingOptimization: false
                )
            }
            throw GeminiError.httpError(http.statusCode, String(msg.prefix(600)))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw GeminiError.emptyResponse
        }

        // Lọc bỏ các phần "thought: true" của Gemini 2.5 Flash/Pro để không làm hỏng JSON kết quả
        let nonThoughtParts = parts.filter { ($0["thought"] as? Bool) != true }
        let candidateParts = nonThoughtParts.isEmpty ? parts : nonThoughtParts
        guard let text = candidateParts.compactMap({ $0["text"] as? String }).joined().nilIfEmpty else {
            throw GeminiError.emptyResponse
        }
        return text
    }

    private func extractJSONObject(from input: String) -> String {
        let stripped = stripMarkdownCodeFences(input)
        if let start = stripped.firstIndex(of: "{"), let end = stripped.lastIndex(of: "}"), start <= end {
            return String(stripped[start...end])
        }
        return stripped
    }

    private func stripMarkdownCodeFences(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```json") {
            s = String(s.dropFirst(7))
        } else if s.hasPrefix("```") {
            s = String(s.dropFirst(3))
        }
        if s.hasSuffix("```") {
            s = String(s.dropLast(3))
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension String {
    var nilIfEmpty: String? {
        self.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
