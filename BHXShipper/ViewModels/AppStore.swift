import Foundation
import SwiftUI
import UIKit

/// Dữ liệu nháp cho từng đơn được AI bóc tách (hỗ trợ 1 hoặc nhiều đơn trong 1 ảnh, kèm gợi ý tự ghép)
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

    /// Ảnh đã cắt + xoay thẳng đứng (cho hóa đơn giấy)
    var croppedImage: UIImage? = nil
    /// Ảnh gốc của chính tấm chụp chứa đơn này (hỗ trợ chọn nhiều ảnh cùng lúc)
    var sourceOriginalImage: UIImage? = nil
    /// Có dùng ảnh cắt hay giữ ảnh gốc
    var useCroppedImage: Bool = true

    /// Tự động ghép với đơn có sẵn (giữa hóa đơn giấy <-> ảnh chụp màn hình app BHX)
    var matchedExistingOrderId: String? = nil
    var matchReason: String? = nil
    var mergeWithExisting: Bool = false

    /// Cảnh báo trùng hóa đơn giấy (khóa không cho lưu trùng mã OV)
    var duplicateWarning: String? = nil
    var isDuplicateBlocked: Bool = false

    /// Khách hàng khớp trong danh bạ (để bật cảnh báo màu Đỏ / Cam / Xanh ngay khi quét)
    var matchedCustomerId: String? = nil
}

struct CashierBreakdownItem: Identifiable {
    var id: String { cashierName }
    let cashierName: String
    let orderCount: Int
    let totalAmount: Int
}

@MainActor
final class AppStore: ObservableObject {
    @Published var orders: [Order] = []
    @Published var customers: [Customer] = []
    @Published var pendingDeletionCount: Int = 0
    @Published var settings: AppSettings = AppSettings.load()

    @Published var isSyncing: Bool = false
    @Published var lastSyncMessage: String? = nil
    @Published var toastMessage: String? = nil

    init() {
        reloadAll()
    }

    func reloadAll() {
        orders = DatabaseManager.shared.fetchAllOrders()
        customers = DatabaseManager.shared.fetchAllCustomers()
        pendingDeletionCount = DatabaseManager.shared.fetchPendingDeletions().count
    }

    func updateSettings(_ newSettings: AppSettings) {
        let syncConfigChanged =
            settings.cloudSyncEnabled != newSettings.cloudSyncEnabled ||
            settings.nightSyncEnabled != newSettings.nightSyncEnabled ||
            settings.nightSyncHour != newSettings.nightSyncHour ||
            settings.nightSyncMinute != newSettings.nightSyncMinute ||
            settings.supabaseUrl != newSettings.supabaseUrl
        settings = newSettings
        settings.save()
        if syncConfigChanged {
            BackgroundSyncManager.shared.scheduleNightSync(settings: settings)
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - Pending Sync Count

    var pendingSyncCount: Int {
        let pendingOrders = orders.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pendingCustomers = customers.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        return pendingOrders + pendingCustomers + pendingDeletionCount
    }

    /// Đánh dấu toàn bộ dữ liệu trên máy cần cập nhật lại lên Supabase (Force Re-sync)
    func forceResyncAll() async {
        DatabaseManager.shared.markAllRecordsPendingSync()
        reloadAll()
        await syncNow(silentIfNotConfigured: false)
    }

    /// Tải / Khôi phục dữ liệu từ Supabase về iPhone (Đồng bộ 2 chiều)
    func pullFromCloud() async {
        guard settings.isSupabaseConfigured else {
            showToast("Chưa bật đồng bộ Supabase trong Cài đặt")
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let summary = await SupabaseSyncService.shared.pullFromSupabase(settings: settings)
        reloadAll()

        if let err = summary.errorMessage {
            lastSyncMessage = "Lỗi tải từ Supabase: \(err)"
            showToast("Tải dữ liệu từ Cloud bị lỗi")
        } else {
            var updated = settings
            updated.lastSyncDate = Date()
            updateSettings(updated)
            lastSyncMessage = "Đã tải về \(summary.restoredOrders) đơn & \(summary.restoredCustomers) khách từ Supabase."
            showToast(lastSyncMessage ?? "Khôi phục thành công!")
        }
    }

    /// Tính số ảnh cục bộ có thể dọn an toàn (CHỈ các ảnh đã lên Supabase Cloud thành công)
    func cleanableSyncedImageStats(olderThanDays: Int) -> (fileCount: Int, totalBytes: Int64) {
        let cutoff = olderThanDays > 0
            ? (Calendar.current.date(byAdding: .day, value: -olderThanDays, to: Date()) ?? Date())
            : Date.distantFuture
        var count = 0
        var bytes: Int64 = 0

        for order in orders where order.syncStatus == .synced && !(order.cloudImageUrl ?? "").isEmpty {
            if olderThanDays > 0 && order.deliveryTime > cutoff { continue }
            if let local = order.localImagePath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                if sz > 0 { count += 1; bytes += sz }
            }
            if let orig = order.originalBatchImagePath, !orig.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: orig)
                if sz > 0 { count += 1; bytes += sz }
            }
        }

        for customer in customers where customer.syncStatus == .synced {
            if olderThanDays > 0 && customer.updatedAt > cutoff { continue }
            for (idx, localPath) in customer.houseImageLocalPaths.enumerated() where !localPath.isEmpty {
                if idx < customer.houseImageCloudUrls.count && !customer.houseImageCloudUrls[idx].isEmpty {
                    let sz = ImageStorageService.shared.fileSizeBytes(relativePath: localPath)
                    if sz > 0 { count += 1; bytes += sz }
                }
            }
        }

        return (count, bytes)
    }

    /// Xóa file ảnh chiếm dung lượng trên iPhone cho các bản ghi ĐÃ LƯU AN TOÀN trên Supabase Cloud
    @discardableResult
    func cleanSyncedLocalImages(olderThanDays: Int) -> (deletedFiles: Int, freedBytes: Int64) {
        let cutoff = olderThanDays > 0
            ? (Calendar.current.date(byAdding: .day, value: -olderThanDays, to: Date()) ?? Date())
            : Date.distantFuture
        var deletedFiles = 0
        var freedBytes: Int64 = 0

        for var order in orders where order.syncStatus == .synced && !(order.cloudImageUrl ?? "").isEmpty {
            if olderThanDays > 0 && order.deliveryTime > cutoff { continue }
            var changed = false
            if let local = order.localImagePath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                ImageStorageService.shared.deleteImage(relativePath: local)
                order.localImagePath = nil
                if sz > 0 { deletedFiles += 1; freedBytes += sz }
                changed = true
            }
            if let orig = order.originalBatchImagePath, !orig.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: orig)
                ImageStorageService.shared.deleteImage(relativePath: orig)
                order.originalBatchImagePath = nil
                if sz > 0 { deletedFiles += 1; freedBytes += sz }
                changed = true
            }
            if changed {
                // Giữ nguyên syncStatus = .synced để không ảnh hưởng cloud_image_url trên Supabase
                DatabaseManager.shared.upsertOrder(order)
            }
        }

        for var customer in customers where customer.syncStatus == .synced {
            if olderThanDays > 0 && customer.updatedAt > cutoff { continue }
            var changed = false
            var newLocalPaths = customer.houseImageLocalPaths
            for idx in 0..<newLocalPaths.count {
                let path = newLocalPaths[idx]
                if !path.isEmpty && idx < customer.houseImageCloudUrls.count && !customer.houseImageCloudUrls[idx].isEmpty {
                    let sz = ImageStorageService.shared.fileSizeBytes(relativePath: path)
                    ImageStorageService.shared.deleteImage(relativePath: path)
                    newLocalPaths[idx] = ""
                    if sz > 0 { deletedFiles += 1; freedBytes += sz }
                    changed = true
                }
            }
            if changed {
                customer.houseImageLocalPaths = newLocalPaths.allSatisfy({ $0.isEmpty }) ? [] : newLocalPaths
                DatabaseManager.shared.upsertCustomer(customer)
            }
        }

        reloadAll()
        if deletedFiles > 0 {
            showToast("Đã giải phóng \(ImageStorageService.formatBytes(freedBytes)) (\(deletedFiles) ảnh) — ảnh gốc vẫn còn trên Cloud!")
        } else {
            showToast("Không có ảnh đã lên Cloud nào cần dọn.")
        }
        return (deletedFiles, freedBytes)
    }

    // MARK: - Customer Lookup & Matching

    func customer(forId id: String?) -> Customer? {
        guard let id = id, !id.isEmpty else { return nil }
        return customers.first { $0.id == id }
    }

    /// Tìm khách hàng theo SĐT đủ 10 số, hoặc theo 4 số cuối + tên gợi ý trên bill giấy (VD: A/C Tuyết ***6677)
    func findMatchingCustomer(phone: String, last4: String, nameHint: String) -> Customer? {
        let cleanPhone = phone.normalizedVNPhone
        if cleanPhone.count >= 9 {
            if let exact = customers.first(where: { $0.normalizedPhone == cleanPhone }) {
                return exact
            }
        }

        let targetLast4 = last4.count == 4 ? last4 : cleanPhone.phoneLast4
        guard targetLast4.count == 4 else { return nil }

        let candidates = customers.filter { $0.phoneLast4 == targetLast4 }
        if candidates.count == 1 {
            return candidates.first
        }
        if candidates.count > 1 && !nameHint.isEmpty {
            let normHint = nameHint.vietnameseNormalized
                .replacingOccurrences(of: "a/c ", with: "")
                .replacingOccurrences(of: "anh ", with: "")
                .replacingOccurrences(of: "chi ", with: "")
            if let nameMatch = candidates.first(where: {
                $0.name.vietnameseNormalized.contains(normHint) || normHint.contains($0.name.vietnameseNormalized)
            }) {
                return nameMatch
            }
        }
        return candidates.first
    }

    /// Tạo hoặc cập nhật hồ sơ khách hàng khi có SĐT đủ 10 số từ ảnh chụp màn hình hoặc nhập tay
    @discardableResult
    func upsertCustomerFromOrderInfo(
        name: String,
        phone: String,
        address: String
    ) -> Customer? {
        let cleanPhone = phone.normalizedVNPhone
        guard cleanPhone.count >= 9 else { return nil }

        if var existing = customers.first(where: { $0.normalizedPhone == cleanPhone }) {
            var changed = false
            if existing.name.isEmpty && !name.isEmpty {
                existing.name = name
                changed = true
            }
            if existing.address.isEmpty && !address.isEmpty {
                existing.address = address
                changed = true
            }
            if changed {
                existing.updatedAt = Date()
                existing.syncStatus = .pending
                saveCustomer(existing)
            }
            return existing
        } else {
            let newCustomer = Customer(
                name: name.isEmpty ? "Khách \(cleanPhone.phoneLast4)" : name,
                phone: cleanPhone,
                zaloLink: "https://zalo.me/\(cleanPhone)",
                address: address,
                syncStatus: .pending,
                createdAt: Date(),
                updatedAt: Date()
            )
            saveCustomer(newCustomer)
            return newCustomer
        }
    }

    /// Kiểm tra xem SĐT đã thuộc về khách hàng khác chưa (Mỗi SĐT chỉ được có 1 tên khách hàng duy nhất)
    func findDuplicatePhoneCustomer(phone: String, excludingId: String? = nil) -> Customer? {
        let cleanPhone = phone.normalizedVNPhone
        guard !cleanPhone.isEmpty else { return nil }
        return customers.first { c in
            c.normalizedPhone == cleanPhone && c.id != excludingId
        }
    }

    func saveCustomer(_ customer: Customer) {
        var updated = customer
        updated.phone = updated.phone.normalizedVNPhone
        if updated.zaloLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !updated.phone.isEmpty {
            updated.zaloLink = "https://zalo.me/\(updated.phone)"
        }

        // Ràng buộc nghiệp vụ: Mỗi SĐT chỉ có duy nhất 1 khách hàng (1 tên duy nhất)
        if !updated.phone.isEmpty,
           var existing = findDuplicatePhoneCustomer(phone: updated.phone, excludingId: updated.id) {
            // Gộp thông tin bổ sung vào khách hàng chuẩn của SĐT đó, KHÔNG tạo thêm bản ghi trùng SĐT
            if existing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !updated.name.isEmpty {
                existing.name = updated.name
            }
            if existing.address.isEmpty && !updated.address.isEmpty { existing.address = updated.address }
            if existing.zaloName.isEmpty && !updated.zaloName.isEmpty { existing.zaloName = updated.zaloName }
            if existing.latitude == nil, let lat = updated.latitude, let lng = updated.longitude {
                existing.latitude = lat
                existing.longitude = lng
            }
            if !updated.note.isEmpty && existing.note.isEmpty {
                existing.note = updated.note
                existing.severity = updated.severity
                existing.aiWarningSummary = updated.aiWarningSummary
            }
            for tag in updated.tags where !existing.tags.contains(tag) {
                existing.tags.append(tag)
            }
            for path in updated.houseImageLocalPaths where !existing.houseImageLocalPaths.contains(path) {
                existing.houseImageLocalPaths.append(path)
            }
            existing.updatedAt = Date()
            existing.syncStatus = .pending
            DatabaseManager.shared.upsertCustomer(existing)
            DatabaseManager.shared.relinkOrders(fromCustomerId: updated.id, toCustomerId: existing.id)
            reloadAll()
            linkUnlinkedOrders(for: existing)
            showToast("SĐT \(updated.phone) đã thuộc về \(existing.name) — đã tự gộp thông tin!")
            return
        }

        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomer(updated)
        reloadAll()

        // Tự động liên kết các đơn cũ có trùng SĐT hoặc 4 số cuối chưa có customerId
        linkUnlinkedOrders(for: updated)
    }

    private func linkUnlinkedOrders(for customer: Customer) {
        let phone = customer.normalizedPhone
        let last4 = customer.phoneLast4
        guard !phone.isEmpty else { return }

        var anyChanged = false
        for var order in orders where order.customerId == nil {
            let phoneMatch = (!order.customerPhoneHint.isEmpty && order.customerPhoneHint.normalizedVNPhone == phone)
            let last4Match = (order.customerPhoneLast4 == last4 && last4.count == 4)
            if phoneMatch || last4Match {
                order.customerId = customer.id
                if order.customerPhoneHint.isEmpty { order.customerPhoneHint = phone }
                if order.deliveryAddress.isEmpty && !customer.address.isEmpty {
                    order.deliveryAddress = customer.address
                }
                order.updatedAt = Date()
                order.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(order)
                anyChanged = true
            }
        }
        if anyChanged {
            reloadAll()
        }
    }

    func deleteCustomer(_ customer: Customer) {
        for path in customer.houseImageLocalPaths {
            ImageStorageService.shared.deleteImage(relativePath: path)
        }
        DatabaseManager.shared.deleteCustomer(id: customer.id)
        reloadAll()
    }

    func orders(for customer: Customer) -> [Order] {
        let cleanPhone = customer.normalizedPhone
        let last4 = customer.phoneLast4
        return orders.filter { order in
            if order.customerId == customer.id { return true }
            if !cleanPhone.isEmpty && order.customerPhoneHint.normalizedVNPhone == cleanPhone { return true }
            if last4.count == 4 && order.customerPhoneLast4 == last4 && !order.customerNameHint.isEmpty {
                let cName = customer.name.vietnameseNormalized
                let oName = order.customerNameHint.vietnameseNormalized
                    .replacingOccurrences(of: "a/c ", with: "")
                if !oName.isEmpty && (cName.contains(oName) || oName.contains(cName)) {
                    return true
                }
            }
            return false
        }
    }

    // MARK: - Order CRUD & Cashier Handover

    /// Kiểm tra trùng Mã hóa đơn (Số CT OV...) — Không cho phép 2 đơn có cùng mã hóa đơn
    func findDuplicateInvoiceOrder(invoiceCode: String, excludingId: String? = nil) -> Order? {
        let norm = invoiceCode.normalizedOVCode
        guard !norm.isEmpty else { return nil }
        return orders.first { $0.invoiceCode.normalizedOVCode == norm && $0.id != excludingId }
    }

    func saveOrder(_ order: Order) {
        var updated = order
        updated.invoiceCode = updated.invoiceCode.normalizedOVCode
        if !updated.invoiceCode.isEmpty,
           let dup = findDuplicateInvoiceOrder(invoiceCode: updated.invoiceCode, excludingId: updated.id) {
            showToast("Mã hóa đơn \(dup.invoiceCode) đã tồn tại — không thể lưu trùng!")
            return
        }
        updated.customerPhoneHint = updated.customerPhoneHint.normalizedVNPhone
        if updated.customerPhoneLast4.isEmpty && !updated.customerPhoneHint.isEmpty {
            updated.customerPhoneLast4 = updated.customerPhoneHint.phoneLast4
        }
        updated.receiverPhone = updated.receiverPhone.normalizedVNPhone
        updated.updatedAt = Date()
        updated.syncStatus = .pending

        // Liên kết khách hàng nếu có SĐT đầy đủ
        if updated.customerId == nil && updated.customerPhoneHint.count >= 9 {
            if let linked = upsertCustomerFromOrderInfo(
                name: updated.customerNameHint,
                phone: updated.customerPhoneHint,
                address: updated.deliveryAddress
            ) {
                updated.customerId = linked.id
            }
        } else if updated.customerId == nil {
            if let matched = findMatchingCustomer(
                phone: updated.customerPhoneHint,
                last4: updated.customerPhoneLast4,
                nameHint: updated.customerNameHint
            ) {
                updated.customerId = matched.id
            }
        }

        DatabaseManager.shared.upsertOrder(updated)
        reloadAll()
    }

    func deleteOrder(_ order: Order) {
        ImageStorageService.shared.deleteImage(relativePath: order.localImagePath)
        DatabaseManager.shared.deleteOrder(id: order.id)
        reloadAll()
    }

    /// Giao tiền cho thu ngân (hỗ trợ 1 đơn lẻ hoặc nhiều đơn nộp gộp cùng lúc)
    /// Tự động khóa thời gian giao tiền = đúng thời điểm cập nhật tên thu ngân!
    func handoverOrders(orderIds: [String], cashierName: String, customTimestamp: Date = Date()) {
        let trimmedCashier = cashierName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCashier.isEmpty else { return }

        // Lưu tên thu ngân vào danh sách gợi ý 1 chạm
        if !settings.savedCashierNames.contains(where: { $0.caseInsensitiveCompare(trimmedCashier) == .orderedSame }) {
            var newSettings = settings
            newSettings.savedCashierNames.insert(trimmedCashier, at: 0)
            updateSettings(newSettings)
        }

        let now = customTimestamp
        for id in orderIds {
            if var order = orders.first(where: { $0.id == id }) {
                order.cashierName = trimmedCashier
                order.handoverTime = now
                order.status = .handedOver
                order.updatedAt = now
                order.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(order)
            }
        }
        reloadAll()
        showToast("Đã ghi nhận giao tiền cho \(trimmedCashier) lúc \(now.shortTimeVN)")
    }

    /// Hủy / Hoàn đơn về siêu thị
    func cancelOrder(_ order: Order, reason: String = "") {
        var updated = order
        updated.status = .cancelled
        if !reason.isEmpty {
            updated.note = updated.note.isEmpty ? "Hủy: \(reason)" : "\(updated.note)\nHủy: \(reason)"
        }
        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertOrder(updated)
        reloadAll()
    }

    // MARK: - 2-Way Auto-Match & Merge Engine (Bill giấy <-> Ảnh chụp màn hình App BHX)

    func buildReviewDrafts(
        from analysis: GeminiImageAnalysisResult,
        originalImage: UIImage,
        preCroppedImage: UIImage? = nil
    ) -> [DraftScannedOrder] {
        var drafts: [DraftScannedOrder] = []

        for item in analysis.items {
            // Tách chuỗi Mã OV nếu có dạng OV214355611103957_SOOL_127154490310
            var invCode = (item.invoiceCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var delCode = (item.deliveryCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            if invCode.uppercased().contains("_SOOL_") {
                let parts = invCode.components(separatedBy: "_SOOL_")
                invCode = parts.first ?? invCode
                if delCode.isEmpty, parts.count > 1 {
                    delCode = parts[1]
                }
            }
            invCode = invCode.normalizedOVCode

            // QUY TẮC BẮT BUỘC: Hóa đơn giấy phải có Số CT bắt đầu bằng OV và đủ 17 ký tự (OV + 15 chữ số)
            // Nếu không đủ ký tự hoặc không bắt đầu bằng OV -> KHÔNG phải hóa đơn hợp lệ, tự động loại bỏ!
            if analysis.sourceType == .receiptPhoto && !invCode.isValidBHXInvoiceCode {
                continue
            }

            let isStorePickup: Bool
            if let pickup = item.isStorePickup {
                isStorePickup = pickup
            } else if let hasShipLine = item.hasShippingFeeLine {
                isStorePickup = !hasShipLine
            } else {
                isStorePickup = false
            }

            let orderType: OrderType = isStorePickup ? .storePickup : .delivery
            let transferAmt = item.transferAmount ?? 0
            let rawPM = (item.paymentMethod ?? "").vietnameseNormalized

            // Nhận diện 3 lớp cho đơn Chuyển khoản cho siêu thị (tránh nhầm sang Tiền mặt COD)
            let isBankTransferStore: Bool = {
                if rawPM.contains("chuyen") || rawPM.contains("transfer") || rawPM.contains("ck") {
                    return true
                }
                if item.hasBankTransferLine == true {
                    return true
                }
                if transferAmt > 0 && (item.collectAmount == nil || item.collectAmount == 0) {
                    return true
                }
                return false
            }()

            let totalAmt = item.totalAmount ?? (transferAmt > 0 ? transferAmt : (item.collectAmount ?? 0))
            let collectAmt: Int
            if let explicitCollect = item.collectAmount {
                collectAmt = explicitCollect
            } else if isBankTransferStore {
                collectAmt = 0
            } else {
                collectAmt = totalAmt
            }

            let paymentMethod: PaymentMethod
            if isBankTransferStore && collectAmt == 0 {
                paymentMethod = .bankTransferStore
            } else if isBankTransferStore && transferAmt > 0 && collectAmt == 0 {
                paymentMethod = .bankTransferStore
            } else {
                paymentMethod = .cash
            }

            let autoStatus = Order.defaultStatus(
                orderType: orderType,
                paymentMethod: paymentMethod,
                collectAmount: collectAmt
            )

            let parsedDate = Date.fromBHXString(item.deliveryTimeText) ?? Date()
            let cleanPhone = (item.customerPhone ?? "").normalizedVNPhone
            let last4 = (item.customerPhoneLast4?.filter({ $0.isNumber })).flatMap({ $0.count == 4 ? $0 : nil })
                ?? (cleanPhone.count >= 4 ? cleanPhone.phoneLast4 : "")

            let custName = (item.customerName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            // Cắt & xoay thẳng đứng nếu là hóa đơn giấy (tái sử dụng ngay ảnh đã tách ở luồng nền nếu có!)
            let cropped: UIImage?
            if analysis.sourceType == .receiptPhoto {
                if let alreadyCropped = preCroppedImage {
                    cropped = alreadyCropped
                } else {
                    let allBoxes = analysis.items.compactMap { $0.boundingBox }.filter { $0.count == 4 }
                    cropped = ImageStorageService.shared.cropAndRotateReceipt(
                        from: originalImage,
                        boundingBox: item.boundingBox,
                        rotationDegrees: item.rotationDegrees ?? 0,
                        siblingBoxes: allBoxes
                    )
                }
            } else {
                cropped = nil
            }

            // Tìm đơn có sẵn để tự động so sánh & ghép thông tin
            let (matchedOrder, reason) = findExistingOrderToMerge(
                sourceType: analysis.sourceType,
                invoiceCode: invCode,
                deliveryCode: delCode,
                phoneLast4: last4,
                customerName: custName,
                collectAmount: collectAmt,
                deliveryTime: parsedDate
            )

            // Kiểm tra chặn trùng mã hóa đơn: nếu Số CT OV đã tồn tại & đã có ảnh bill -> khóa cứng không cho lưu trùng!
            var dupWarning: String? = nil
            var isDupBlocked = false
            if let existing = matchedOrder,
               analysis.sourceType == .receiptPhoto,
               !invCode.isEmpty,
               existing.invoiceCode.normalizedOVCode == invCode,
               (existing.localImagePath != nil || !(existing.cloudImageUrl ?? "").isEmpty) {
                dupWarning = "Mã hóa đơn \(invCode) đã tồn tại — không được lưu trùng!"
                isDupBlocked = true
            }

            // Tìm khách hàng cũ trong danh bạ để bật cảnh báo màu
            let matchedCustomer = findMatchingCustomer(phone: cleanPhone, last4: last4, nameHint: custName)

            let draft = DraftScannedOrder(
                isSelected: !isDupBlocked,
                sourceType: analysis.sourceType,
                invoiceCode: invCode,
                deliveryCode: delCode,
                deliverySlot: item.deliverySlot ?? "",
                summary: item.summary ?? "",
                deliveryTime: parsedDate,
                orderType: orderType,
                paymentMethod: paymentMethod,
                status: autoStatus,
                totalAmount: totalAmt,
                collectAmount: collectAmt,
                transferAmount: transferAmt,
                pointsUsed: item.pointsUsed ?? 0,
                customerNameHint: custName,
                customerPhoneHint: cleanPhone,
                customerPhoneLast4: last4,
                receiverName: item.receiverName ?? "",
                receiverPhone: (item.receiverPhone ?? "").normalizedVNPhone,
                deliveryAddress: item.deliveryAddress ?? "",
                note: item.note ?? "",
                staffCode: item.staffCode ?? "",
                croppedImage: cropped,
                sourceOriginalImage: originalImage,
                useCroppedImage: true,
                matchedExistingOrderId: matchedOrder?.id,
                matchReason: isDupBlocked ? nil : reason,
                mergeWithExisting: matchedOrder != nil && !isDupBlocked,
                duplicateWarning: dupWarning,
                isDuplicateBlocked: isDupBlocked,
                matchedCustomerId: matchedCustomer?.id
            )
            drafts.append(draft)
        }

        return drafts
    }

    /// Tự động ghép chéo các đơn trong CÙNG MỘT LÔ chọn nhiều ảnh (VD ảnh 1 là bill giấy + ảnh 2 là màn hình App BHX)
    func mergeDraftsWithinBatch(_ incoming: [DraftScannedOrder]) -> [DraftScannedOrder] {
        var result: [DraftScannedOrder] = []

        for draft in incoming {
            if let matchIdx = result.firstIndex(where: { existing in
                guard existing.sourceType != draft.sourceType else { return false }
                if !existing.invoiceCode.isEmpty && !draft.invoiceCode.isEmpty &&
                    existing.invoiceCode.normalizedOVCode == draft.invoiceCode.normalizedOVCode {
                    return true
                }
                if !existing.deliveryCode.isEmpty && !draft.deliveryCode.isEmpty &&
                    existing.deliveryCode == draft.deliveryCode {
                    return true
                }
                if existing.customerPhoneLast4.count == 4 && draft.customerPhoneLast4.count == 4 &&
                    existing.customerPhoneLast4 == draft.customerPhoneLast4 {
                    return true
                }
                return false
            }) {
                var merged = result[matchIdx]
                // Đảm bảo giữ phần hóa đơn giấy làm gốc cho ảnh cắt & tiền thực thu, bổ sung thông tin app màn hình
                let receiptPart = (merged.sourceType == .receiptPhoto) ? merged : draft
                let appPart = (merged.sourceType == .appScreenshot) ? merged : draft

                merged.sourceType = .receiptPhoto
                merged.croppedImage = receiptPart.croppedImage
                merged.sourceOriginalImage = receiptPart.sourceOriginalImage
                merged.useCroppedImage = receiptPart.useCroppedImage

                merged.invoiceCode = !receiptPart.invoiceCode.isEmpty ? receiptPart.invoiceCode : appPart.invoiceCode
                merged.deliveryCode = !appPart.deliveryCode.isEmpty ? appPart.deliveryCode : receiptPart.deliveryCode
                merged.deliverySlot = !appPart.deliverySlot.isEmpty ? appPart.deliverySlot : receiptPart.deliverySlot
                merged.summary = !receiptPart.summary.isEmpty ? receiptPart.summary : appPart.summary
                merged.deliveryTime = receiptPart.deliveryTime
                merged.orderType = receiptPart.orderType
                merged.paymentMethod = receiptPart.paymentMethod
                merged.status = receiptPart.status
                merged.totalAmount = receiptPart.totalAmount
                merged.collectAmount = receiptPart.collectAmount
                merged.transferAmount = receiptPart.transferAmount
                merged.pointsUsed = receiptPart.pointsUsed
                merged.staffCode = receiptPart.staffCode

                merged.customerNameHint = !appPart.customerNameHint.isEmpty ? appPart.customerNameHint : receiptPart.customerNameHint
                merged.customerPhoneHint = !appPart.customerPhoneHint.isEmpty ? appPart.customerPhoneHint : receiptPart.customerPhoneHint
                merged.customerPhoneLast4 = !receiptPart.customerPhoneLast4.isEmpty ? receiptPart.customerPhoneLast4 : appPart.customerPhoneLast4
                merged.receiverName = !appPart.receiverName.isEmpty ? appPart.receiverName : receiptPart.receiverName
                merged.receiverPhone = !appPart.receiverPhone.isEmpty ? appPart.receiverPhone : receiptPart.receiverPhone
                merged.deliveryAddress = !appPart.deliveryAddress.isEmpty ? appPart.deliveryAddress : receiptPart.deliveryAddress
                if !appPart.note.isEmpty {
                    merged.note = receiptPart.note.isEmpty ? appPart.note : "\(receiptPart.note)\n\(appPart.note)"
                }
                if let cid = appPart.matchedCustomerId ?? receiptPart.matchedCustomerId {
                    merged.matchedCustomerId = cid
                }
                merged.matchReason = "Đã tự ghép Bill giấy + Ảnh màn hình trong cùng lô!"
                result[matchIdx] = merged
            } else {
                result.append(draft)
            }
        }

        return result
    }

    private func findExistingOrderToMerge(
        sourceType: GeminiImageSourceType,
        invoiceCode: String,
        deliveryCode: String,
        phoneLast4: String,
        customerName: String,
        collectAmount: Int,
        deliveryTime: Date
    ) -> (Order?, String?) {
        // Ưu tiên 1: Khớp chính xác Số CT (OV...)
        if !invoiceCode.isEmpty {
            if let exact = orders.first(where: { $0.invoiceCode.normalizedOVCode == invoiceCode }) {
                return (exact, "Khớp Số CT \(invoiceCode)")
            }
        }

        // Ưu tiên 2: Khớp chính xác Mã đơn giao hàng
        if !deliveryCode.isEmpty {
            if let exact = orders.first(where: { $0.deliveryCode == deliveryCode }) {
                return (exact, "Khớp Mã ĐGH \(deliveryCode)")
            }
        }

        // Ưu tiên 3: Khớp 4 số cuối SĐT trong vòng 48h (đặc biệt hữu ích khi ghép màn hình Quản lý đơn hàng chưa hiện Mã OV với bill giấy!)
        if phoneLast4.count == 4 {
            let candidates = orders.filter { order in
                let sameLast4 = (order.customerPhoneLast4 == phoneLast4 || order.customerPhoneHint.phoneLast4 == phoneLast4)
                let within48h = abs(order.deliveryTime.timeIntervalSince(deliveryTime)) <= 48 * 3600
                // Chỉ ghép 2 chiều (1 bên có ảnh bill, 1 bên chưa có ảnh bill hoặc chưa có mã ĐGH/địa chỉ)
                let complementary: Bool
                if sourceType == .appScreenshot {
                    complementary = (order.deliveryAddress.isEmpty || order.customerPhoneHint.isEmpty || order.deliveryCode.isEmpty)
                } else {
                    complementary = (order.localImagePath == nil)
                }
                return sameLast4 && within48h && complementary
            }

            if let best = candidates.first(where: { order in
                if collectAmount > 0 && order.collectAmount > 0 && abs(order.collectAmount - collectAmount) <= 1000 {
                    return true
                }
                let n1 = order.customerNameHint.vietnameseNormalized
                let n2 = customerName.vietnameseNormalized
                if !n1.isEmpty && !n2.isEmpty && (n1.contains(n2) || n2.contains(n1)) {
                    return true
                }
                return false
            }) ?? candidates.first {
                return (best, "Khớp 4 số cuối SĐT ***\(phoneLast4)")
            }
        }

        return (nil, nil)
    }

    /// Lưu tất cả đơn/thông tin đã chọn:
    /// - Ảnh hóa đơn giấy (receiptPhoto) có mã OV hợp lệ: tạo đơn mới hoặc gộp ảnh + tiền vào đơn có sẵn
    /// - Ảnh chụp màn hình App BHX (appScreenshot): CHỈ lấy thông tin giao hàng (gộp vào đơn đã có & lưu/cập nhật khách hàng), TUYỆT ĐỐI KHÔNG tạo đơn mới!
    func commitReviewDrafts(_ drafts: [DraftScannedOrder], originalImage: UIImage) -> (savedNew: Int, merged: Int, savedCustomersOnly: Int) {
        // Không bao giờ lưu các đơn trùng mã OV hoặc hóa đơn giấy thiếu mã OV hợp lệ
        let selected = drafts.filter { d in
            guard d.isSelected && !d.isDuplicateBlocked else { return false }
            if d.sourceType == .receiptPhoto && !d.invoiceCode.isValidBHXInvoiceCode {
                return false
            }
            return true
        }
        guard !selected.isEmpty else { return (0, 0, 0) }

        let receiptDraftsCount = selected.filter { $0.sourceType == .receiptPhoto }.count
        let batchId = receiptDraftsCount > 1 ? UUID().uuidString : nil
        var originalBatchPath: String? = nil
        if receiptDraftsCount > 1 {
            originalBatchPath = ImageStorageService.shared.saveImage(
                originalImage,
                folder: .receipts,
                fileName: "batch_\(batchId ?? UUID().uuidString)",
                maxDimension: 2000,
                quality: 0.78
            )
        }

        var savedNew = 0
        var mergedCount = 0
        var savedCustomersOnly = 0
        var seenInvoiceCodesInCommit: Set<String> = []

        for draft in selected {
            let normInv = draft.invoiceCode.normalizedOVCode
            if !normInv.isEmpty && draft.sourceType == .receiptPhoto {
                if seenInvoiceCodesInCommit.contains(normInv) {
                    continue
                }
                seenInvoiceCodesInCommit.insert(normInv)
            }

            // Lưu ảnh hóa đơn giấy: LUÔN cắt background & xoay thẳng đứng trước khi lưu!
            var savedReceiptPath: String? = nil
            if draft.sourceType == .receiptPhoto {
                let fallbackOrig = draft.sourceOriginalImage ?? originalImage
                let rawChosen = (draft.useCroppedImage ? draft.croppedImage : nil) ?? fallbackOrig
                let trimmedImage = draft.useCroppedImage && draft.croppedImage != nil
                    ? rawChosen
                    : ImageStorageService.shared.trimBackgroundAroundReceipt(rawChosen)
                savedReceiptPath = ImageStorageService.shared.saveImage(
                    trimmedImage,
                    folder: .receipts,
                    fileName: "receipt_\(UUID().uuidString)",
                    maxDimension: 1800,
                    quality: 0.82
                )
            }

            // Tạo/cập nhật hồ sơ khách hàng nếu có SĐT 10 số (cả khách đặt và nếu cần thì lưu danh bạ)
            var resolvedCustomerId = draft.matchedCustomerId
            var updatedCustomerFromApp = false
            if draft.customerPhoneHint.count >= 9 {
                if let cust = upsertCustomerFromOrderInfo(
                    name: draft.customerNameHint,
                    phone: draft.customerPhoneHint,
                    address: draft.deliveryAddress
                ) {
                    resolvedCustomerId = cust.id
                    updatedCustomerFromApp = true
                }
            }

            if draft.mergeWithExisting,
               let existingId = draft.matchedExistingOrderId,
               var existing = orders.first(where: { $0.id == existingId }) {
                // SMART MERGE: Kết hợp tinh hoa từ cả 2 nguồn mà không mất dữ liệu
                if !draft.invoiceCode.isEmpty { existing.invoiceCode = draft.invoiceCode.normalizedOVCode }
                if !draft.deliveryCode.isEmpty { existing.deliveryCode = draft.deliveryCode }
                if !draft.deliverySlot.isEmpty { existing.deliverySlot = draft.deliverySlot }
                if !draft.customerNameHint.isEmpty && (existing.customerNameHint.isEmpty || draft.sourceType == .appScreenshot) {
                    existing.customerNameHint = draft.customerNameHint
                }
                if !draft.customerPhoneHint.isEmpty { existing.customerPhoneHint = draft.customerPhoneHint }
                if !draft.customerPhoneLast4.isEmpty { existing.customerPhoneLast4 = draft.customerPhoneLast4 }
                if !draft.receiverName.isEmpty { existing.receiverName = draft.receiverName }
                if !draft.receiverPhone.isEmpty { existing.receiverPhone = draft.receiverPhone }
                if !draft.deliveryAddress.isEmpty { existing.deliveryAddress = draft.deliveryAddress }
                if !draft.note.isEmpty {
                    existing.note = existing.note.isEmpty ? draft.note : "\(existing.note)\n\(draft.note)"
                }
                if let cid = resolvedCustomerId { existing.customerId = cid }

                if draft.sourceType == .receiptPhoto {
                    // Hóa đơn giấy là nguồn chuẩn cho mặt hàng, ảnh bill, và tiền thu khách hàng
                    if !draft.summary.isEmpty { existing.summary = draft.summary }
                    existing.deliveryTime = draft.deliveryTime
                    existing.orderType = draft.orderType
                    existing.paymentMethod = draft.paymentMethod
                    existing.totalAmount = draft.totalAmount
                    existing.collectAmount = draft.collectAmount
                    existing.transferAmount = draft.transferAmount
                    existing.pointsUsed = draft.pointsUsed
                    if !draft.staffCode.isEmpty { existing.staffCode = draft.staffCode }
                    if let newImg = savedReceiptPath {
                        existing.localImagePath = newImg
                        existing.cloudImageUrl = nil // Cần upload ảnh mới lên Supabase
                    }
                    if let bPath = originalBatchPath { existing.originalBatchImagePath = bPath }
                    existing.ocrStatus = .done
                    if existing.status != .handedOver && existing.status != .cancelled {
                        existing.status = draft.status
                    }
                } else {
                    // Ảnh màn hình app giao hàng (không ghi đè tiền thu khách nếu bill giấy đã xác nhận Chuyển khoản 0đ)
                    if existing.status != .paidOnline && existing.collectAmount == 0 && draft.collectAmount > 0 {
                        existing.collectAmount = draft.collectAmount
                        if existing.totalAmount == 0 {
                            existing.totalAmount = draft.totalAmount
                        }
                    }
                }

                existing.updatedAt = Date()
                existing.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(existing)
                mergedCount += 1
            } else if draft.sourceType == .appScreenshot {
                // QUY TẮC BẮT BUỘC: Ảnh chụp màn hình App BHX là ảnh THÔNG TIN GIAO HÀNG —
                // CHỈ lấy thông tin (đã cập nhật danh bạ khách nếu có SĐT), TUYỆT ĐỐI KHÔNG tạo đơn mới!
                if updatedCustomerFromApp {
                    savedCustomersOnly += 1
                }
            } else {
                let status = draft.status
                let newOrder = Order(
                    id: UUID().uuidString,
                    customerId: resolvedCustomerId,
                    batchCaptureId: batchId,
                    orderType: draft.orderType,
                    paymentMethod: draft.paymentMethod,
                    status: status,
                    invoiceCode: draft.invoiceCode.normalizedOVCode,
                    deliveryCode: draft.deliveryCode,
                    deliverySlot: draft.deliverySlot,
                    summary: draft.summary,
                    deliveryTime: draft.deliveryTime,
                    totalAmount: draft.totalAmount,
                    collectAmount: draft.collectAmount,
                    transferAmount: draft.transferAmount,
                    pointsUsed: draft.pointsUsed,
                    customerNameHint: draft.customerNameHint,
                    customerPhoneHint: draft.customerPhoneHint,
                    customerPhoneLast4: draft.customerPhoneLast4,
                    receiverName: draft.receiverName,
                    receiverPhone: draft.receiverPhone,
                    deliveryAddress: draft.deliveryAddress,
                    cashierName: "",
                    handoverTime: nil,
                    localImagePath: savedReceiptPath,
                    cloudImageUrl: nil,
                    originalBatchImagePath: originalBatchPath,
                    ocrStatus: .done,
                    syncStatus: .pending,
                    note: draft.note,
                    staffCode: draft.staffCode,
                    createdAt: Date(),
                    updatedAt: Date()
                )
                DatabaseManager.shared.upsertOrder(newOrder)
                savedNew += 1
            }
        }

        reloadAll()
        BackgroundSyncManager.shared.scheduleNightSync(settings: settings)
        return (savedNew, mergedCount, savedCustomersOnly)
    }

    // MARK: - Analytics for Dashboard

    func orders(on date: Date) -> [Order] {
        let cal = Calendar.current
        return orders.filter { cal.isDate($0.deliveryTime, inSameDayAs: date) }
    }

    func cashierBreakdown(for dayOrders: [Order]) -> [CashierBreakdownItem] {
        let handedOver = dayOrders.filter { $0.status == .handedOver && !$0.cashierName.isEmpty }
        let grouped = Dictionary(grouping: handedOver, by: { $0.cashierName })
        return grouped.map { name, list in
            CashierBreakdownItem(
                cashierName: name,
                orderCount: list.count,
                totalAmount: list.reduce(0) { $0 + $1.collectAmount }
            )
        }.sorted { $0.totalAmount > $1.totalAmount }
    }

    // MARK: - Sync Orchestration

    func syncNow(silentIfNotConfigured: Bool = false) async {
        guard settings.isSupabaseConfigured else {
            if !silentIfNotConfigured {
                lastSyncMessage = "Chưa bật đồng bộ Supabase trong Cài đặt."
                showToast("Chưa bật Supabase — dữ liệu đang lưu an toàn trên máy")
            }
            return
        }
        guard !isSyncing else { return }

        isSyncing = true
        defer { isSyncing = false }

        let summary = await SupabaseSyncService.shared.syncPending(settings: settings)
        reloadAll()

        if summary.failedCount == 0 {
            var updated = settings
            updated.lastSyncDate = Date()
            updateSettings(updated)
            let total = summary.syncedOrders + summary.syncedCustomers + summary.deletedCount
            lastSyncMessage = total > 0
                ? "Đã cập nhật \(summary.syncedOrders) đơn, \(summary.syncedCustomers) khách & \(summary.deletedCount) lệnh xóa lên Supabase."
                : "Tất cả dữ liệu đã cập nhật mới nhất."
            if !silentIfNotConfigured {
                showToast(lastSyncMessage ?? "Cập nhật xong")
            }
        } else {
            lastSyncMessage = "Cập nhật \(summary.syncedOrders + summary.syncedCustomers + summary.deletedCount) thành công, \(summary.failedCount) lỗi: \(summary.errorMessage ?? "")"
            if !silentIfNotConfigured {
                showToast("Có \(summary.failedCount) mục chưa cập nhật được, sẽ tự thử lại")
            }
        }
    }

    /// Tự động đồng bộ nhẹ khi mở app / vào nền nếu đang kết nối Wi-Fi và có dữ liệu chờ
    func triggerIdleWiFiSyncIfEligible() {
        guard settings.isSupabaseConfigured, pendingSyncCount > 0 else { return }
        if settings.syncWifiOnly && !BackgroundSyncManager.shared.isOnWiFi {
            return
        }
        Task {
            await syncNow(silentIfNotConfigured: true)
        }
    }
}
