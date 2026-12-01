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

    /// Thông báo trường hợp ngoại lệ (VD: trùng 4 số cuối nhưng khác mã OV, nhiều đơn cùng 4 số cuối, SĐT khác tên đã lưu, ảnh App không khớp đơn nào...)
    var exceptionWarning: String? = nil

    /// Khách hàng khớp trong danh bạ (để bật cảnh báo màu Đỏ / Cam / Xanh ngay khi quét)
    var matchedCustomerId: String? = nil

    /// ID bộ đệm thông tin App BHX gửi trước đó (nếu tự động khớp & đắp vào hóa đơn giấy này)
    var matchedPendingAppInfoId: String? = nil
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

    /// Bộ đệm 48h lưu thông tin từ ảnh App BHX khi người dùng gửi ảnh App TRƯỚC hóa đơn giấy (không tạo đơn)
    private var pendingAppInfos: [PendingAppDeliveryInfo] = []
    private let pendingAppInfoStorageKey = "bhx_pending_app_delivery_infos_v1"

    init() {
        loadPendingAppInfos()
        reloadAll()
    }

    // MARK: - 48h Pending App Delivery Info Cache & Duplicate Pre-Check

    /// Kiểm tra nhanh mã OV đã tồn tại kèm ảnh bill hay chưa (chặn gửi Gemini ngay ở Giai đoạn 1 để 0 tốn lượt API!)
    func hasExistingOrderWithReceiptImage(invoiceCode: String) -> Bool {
        let norm = invoiceCode.normalizedOVCode
        guard norm.isValidBHXInvoiceCode else { return false }
        return orders.contains { order in
            order.invoiceCode.normalizedOVCode == norm &&
            (order.localImagePath != nil || !(order.cloudImageUrl ?? "").isEmpty)
        }
    }

    /// Đánh dấu / Bỏ đánh dấu "Không có Zalo" cho khách hàng (1 chạm, tự đồng bộ Cloud qua mảng tags)
    func toggleCustomerNoZalo(_ customer: Customer) {
        var updated = customer
        if updated.hasNoZalo {
            updated.tags.removeAll { $0 == Customer.noZaloTag }
            showToast("Đã bỏ đánh dấu Không Zalo")
        } else {
            updated.tags.append(Customer.noZaloTag)
            showToast("Đã đánh dấu Không có Zalo")
        }
        saveCustomer(updated)
    }

    private func loadPendingAppInfos() {
        guard let data = UserDefaults.standard.data(forKey: pendingAppInfoStorageKey),
              let decoded = try? JSONDecoder().decode([PendingAppDeliveryInfo].self, from: data) else {
            pendingAppInfos = []
            return
        }
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        pendingAppInfos = decoded.filter { $0.createdAt >= cutoff }
    }

    private func persistPendingAppInfos() {
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        pendingAppInfos = pendingAppInfos.filter { $0.createdAt >= cutoff }
        if let data = try? JSONEncoder().encode(pendingAppInfos) {
            UserDefaults.standard.set(data, forKey: pendingAppInfoStorageKey)
        }
    }

    private func storePendingAppInfo(from draft: DraftScannedOrder) -> Bool {
        let hasUsefulInfo =
            !draft.invoiceCode.isEmpty ||
            !draft.deliveryCode.isEmpty ||
            !draft.deliverySlot.isEmpty ||
            !draft.receiverName.isEmpty ||
            !draft.receiverPhone.isEmpty ||
            !draft.deliveryAddress.isEmpty ||
            !draft.note.isEmpty ||
            !draft.customerPhoneLast4.isEmpty
        guard hasUsefulInfo else { return false }

        let normInv = draft.invoiceCode.normalizedOVCode
        let last4 = draft.customerPhoneLast4.count == 4 ? draft.customerPhoneLast4 : draft.customerPhoneHint.phoneLast4

        // Tránh lưu trùng cùng 1 thông tin App BHX
        pendingAppInfos.removeAll { existing in
            if !normInv.isEmpty && existing.invoiceCode == normInv { return true }
            if !draft.deliveryCode.isEmpty && existing.deliveryCode == draft.deliveryCode { return true }
            return false
        }

        let item = PendingAppDeliveryInfo(
            invoiceCode: normInv,
            deliveryCode: draft.deliveryCode,
            deliverySlot: draft.deliverySlot,
            customerName: draft.customerNameHint,
            customerPhone: draft.customerPhoneHint.normalizedVNPhone,
            customerPhoneLast4: last4,
            receiverName: draft.receiverName,
            receiverPhone: draft.receiverPhone.normalizedVNPhone,
            deliveryAddress: draft.deliveryAddress,
            note: draft.note,
            createdAt: Date()
        )
        pendingAppInfos.insert(item, at: 0)
        if pendingAppInfos.count > 60 {
            pendingAppInfos = Array(pendingAppInfos.prefix(60))
        }
        persistPendingAppInfos()
        return true
    }

    private func findMatchingPendingAppInfo(invoiceCode: String, phoneLast4: String, nameHint: String) -> PendingAppDeliveryInfo? {
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        let active = pendingAppInfos.filter { $0.createdAt >= cutoff }
        guard !active.isEmpty else { return nil }

        let normInv = invoiceCode.normalizedOVCode
        if !normInv.isEmpty, let exact = active.first(where: { $0.invoiceCode == normInv }) {
            return exact
        }

        if phoneLast4.count == 4 {
            let matches = active.filter { $0.customerPhoneLast4 == phoneLast4 }
            if matches.count == 1 { return matches.first }
            if matches.count > 1 && !nameHint.isEmpty {
                let normHint = nameHint.vietnameseNormalized.replacingOccurrences(of: "a/c ", with: "")
                if let best = matches.first(where: {
                    $0.customerName.vietnameseNormalized.contains(normHint) || normHint.contains($0.customerName.vietnameseNormalized)
                }) {
                    return best
                }
            }
            return matches.first
        }
        return nil
    }

    private func consumePendingAppInfo(id: String?) {
        guard let id = id, !id.isEmpty else { return }
        pendingAppInfos.removeAll { $0.id == id }
        persistPendingAppInfos()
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

    /// Liên kết khách hàng hiện có theo SĐT — CHỈ cập nhật nếu thiếu thông tin, CHỈ tạo mới khi SĐT chưa tồn tại!
    /// Nếu khách hàng đã lưu và thông tin không khác/không thiếu -> KHÔNG tạo mới, KHÔNG ghi DB thừa, chỉ trả về để liên kết.
    @discardableResult
    func upsertCustomerFromOrderInfo(
        name: String,
        phone: String,
        address: String
    ) -> (customer: Customer, outcome: CustomerLinkOutcome)? {
        let cleanPhone = phone.normalizedVNPhone
        guard cleanPhone.count >= 9 else { return nil }

        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAddr = address.trimmingCharacters(in: .whitespacesAndNewlines)

        if var existing = customers.first(where: { $0.normalizedPhone == cleanPhone }) {
            var changed = false
            if existing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !cleanName.isEmpty {
                existing.name = cleanName
                changed = true
            }
            if existing.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !cleanAddr.isEmpty {
                existing.address = cleanAddr
                changed = true
            }
            if changed {
                existing.updatedAt = Date()
                existing.syncStatus = .pending
                saveCustomer(existing)
                return (existing, .updated)
            }
            return (existing, .linkedUnchanged)
        } else {
            let newCustomer = Customer(
                name: cleanName.isEmpty ? "Khách \(cleanPhone.phoneLast4)" : cleanName,
                phone: cleanPhone,
                zaloLink: "https://zalo.me/\(cleanPhone)",
                address: cleanAddr,
                syncStatus: .pending,
                createdAt: Date(),
                updatedAt: Date()
            )
            saveCustomer(newCustomer)
            return (newCustomer, .created)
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

        // Liên kết khách hàng nếu có SĐT đầy đủ (không tạo mới nếu đã lưu trùng thông tin)
        if updated.customerId == nil && updated.customerPhoneHint.count >= 9 {
            if let linked = upsertCustomerFromOrderInfo(
                name: updated.customerNameHint,
                phone: updated.customerPhoneHint,
                address: updated.deliveryAddress
            ) {
                updated.customerId = linked.customer.id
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

            // Tìm đơn có sẵn để tự động so sánh & ghép thông tin (theo đúng quy tắc: trùng Mã OV hoặc trùng 4 số cuối + bắt ngoại lệ)
            let (matchedOrder, reason, matchException) = findExistingOrderToMerge(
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

            // Nếu là hóa đơn giấy mới -> tự kiểm tra bộ đệm 48h xem có thông tin Ảnh App BHX gửi trước đó không!
            var resolvedDelCode = delCode
            var resolvedSlot = item.deliverySlot ?? ""
            var resolvedCustName = custName
            var resolvedPhone = cleanPhone
            var resolvedLast4 = last4
            var resolvedReceiverName = item.receiverName ?? ""
            var resolvedReceiverPhone = (item.receiverPhone ?? "").normalizedVNPhone
            var resolvedAddress = item.deliveryAddress ?? ""
            var resolvedNote = item.note ?? ""
            var matchedPendingInfoId: String? = nil
            var finalMatchReason = isDupBlocked ? nil : reason
            var exceptionNote: String? = isDupBlocked ? nil : matchException

            if analysis.sourceType == .receiptPhoto && !isDupBlocked && matchedOrder == nil,
               let pendingInfo = findMatchingPendingAppInfo(invoiceCode: invCode, phoneLast4: last4, nameHint: custName) {
                // Không ghép nếu cả 2 đều có Mã OV nhưng khác nhau!
                if !pendingInfo.invoiceCode.isEmpty && !invCode.isEmpty && pendingInfo.invoiceCode != invCode {
                    exceptionNote = "Ngoại lệ: Trùng •••\(last4) nhưng khác Mã OV (\(pendingInfo.invoiceCode))"
                } else {
                    matchedPendingInfoId = pendingInfo.id
                    if resolvedDelCode.isEmpty { resolvedDelCode = pendingInfo.deliveryCode }
                    if resolvedSlot.isEmpty { resolvedSlot = pendingInfo.deliverySlot }
                    if !pendingInfo.customerName.isEmpty { resolvedCustName = pendingInfo.customerName }
                    if resolvedPhone.isEmpty { resolvedPhone = pendingInfo.customerPhone }
                    if resolvedLast4.isEmpty { resolvedLast4 = pendingInfo.customerPhoneLast4 }
                    if resolvedReceiverName.isEmpty { resolvedReceiverName = pendingInfo.receiverName }
                    if resolvedReceiverPhone.isEmpty { resolvedReceiverPhone = pendingInfo.receiverPhone }
                    if resolvedAddress.isEmpty { resolvedAddress = pendingInfo.deliveryAddress }
                    if !pendingInfo.note.isEmpty {
                        resolvedNote = resolvedNote.isEmpty ? pendingInfo.note : "\(resolvedNote)\n\(pendingInfo.note)"
                    }
                    finalMatchReason = "Tự ghép từ ảnh App BHX trước đó"
                    if !invCode.isEmpty && pendingInfo.invoiceCode == invCode &&
                        last4.count == 4 && pendingInfo.customerPhoneLast4.count == 4 && last4 != pendingInfo.customerPhoneLast4 {
                        exceptionNote = "Ngoại lệ: Trùng Mã OV nhưng SĐT App khác •••\(last4) trên bill"
                    }
                }
            }

            // Tìm khách hàng cũ trong danh bạ để liên kết & kiểm tra ngoại lệ lệch tên
            let matchedCustomer = findMatchingCustomer(phone: resolvedPhone, last4: resolvedLast4, nameHint: resolvedCustName)
            if let existingCust = matchedCustomer,
               !resolvedPhone.isEmpty,
               existingCust.normalizedPhone == resolvedPhone,
               !resolvedCustName.isEmpty,
               !existingCust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let nExist = existingCust.name.vietnameseNormalized
                let nNew = resolvedCustName.vietnameseNormalized.replacingOccurrences(of: "a/c ", with: "")
                if !nExist.contains(nNew) && !nNew.contains(nExist) {
                    exceptionNote = exceptionNote ?? "Ngoại lệ: SĐT đã lưu tên '\(existingCust.name)' (ảnh ghi '\(resolvedCustName)')"
                }
            }

            let draft = DraftScannedOrder(
                isSelected: !isDupBlocked,
                sourceType: analysis.sourceType,
                invoiceCode: invCode,
                deliveryCode: resolvedDelCode,
                deliverySlot: resolvedSlot,
                summary: item.summary ?? "",
                deliveryTime: parsedDate,
                orderType: orderType,
                paymentMethod: paymentMethod,
                status: autoStatus,
                totalAmount: totalAmt,
                collectAmount: collectAmt,
                transferAmount: transferAmt,
                pointsUsed: item.pointsUsed ?? 0,
                customerNameHint: resolvedCustName,
                customerPhoneHint: resolvedPhone,
                customerPhoneLast4: resolvedLast4,
                receiverName: resolvedReceiverName,
                receiverPhone: resolvedReceiverPhone,
                deliveryAddress: resolvedAddress,
                note: resolvedNote,
                staffCode: item.staffCode ?? "",
                croppedImage: cropped,
                sourceOriginalImage: originalImage,
                useCroppedImage: true,
                matchedExistingOrderId: matchedOrder?.id,
                matchReason: finalMatchReason,
                mergeWithExisting: matchedOrder != nil && !isDupBlocked,
                duplicateWarning: dupWarning,
                isDuplicateBlocked: isDupBlocked,
                exceptionWarning: exceptionNote,
                matchedCustomerId: matchedCustomer?.id,
                matchedPendingAppInfoId: matchedPendingInfoId
            )
            drafts.append(draft)
        }

        return drafts
    }

    /// Tự động ghép chéo các đơn trong CÙNG MỘT LÔ (Bill giấy <-> Ảnh App BHX)
    /// Quy tắc chuẩn: Trùng Mã OV (ưu tiên 1) HOẶC Trùng 4 số cuối SĐT (khi 1 bên không có Mã OV).
    /// Mọi trường hợp ngoại lệ (trùng 4 số cuối nhưng khác Mã OV, trùng Mã OV nhưng khác 4 số cuối, nhiều đơn cùng 4 số cuối, ảnh App không khớp đơn nào) đều được gắn `exceptionWarning`!
    func mergeDraftsWithinBatch(_ incoming: [DraftScannedOrder]) -> [DraftScannedOrder] {
        var result: [DraftScannedOrder] = []

        for draft in incoming {
            let draftOV = draft.invoiceCode.normalizedOVCode
            let draftLast4 = draft.customerPhoneLast4

            // 1. Ưu tiên khớp chính xác Mã OV
            var matchedIndex: Int? = nil
            var matchByOV = false
            var conflictingOVFound = false
            var ambiguousLast4Count = 0

            if !draftOV.isEmpty {
                matchedIndex = result.firstIndex { existing in
                    existing.sourceType != draft.sourceType &&
                    !existing.invoiceCode.isEmpty &&
                    existing.invoiceCode.normalizedOVCode == draftOV
                }
                if matchedIndex != nil { matchByOV = true }
            }

            // 2. Nếu chưa khớp OV -> thử khớp Mã ĐGH
            if matchedIndex == nil && !draft.deliveryCode.isEmpty {
                matchedIndex = result.firstIndex { existing in
                    existing.sourceType != draft.sourceType &&
                    !existing.deliveryCode.isEmpty &&
                    existing.deliveryCode == draft.deliveryCode
                }
            }

            // 3. Nếu chưa khớp -> thử khớp 4 số cuối SĐT (CHỈ khi KHÔNG có xung đột khác Mã OV!)
            if matchedIndex == nil && draftLast4.count == 4 {
                var last4Candidates: [Int] = []
                for (idx, existing) in result.enumerated() {
                    guard existing.sourceType != draft.sourceType,
                          existing.customerPhoneLast4 == draftLast4 else { continue }
                    let existOV = existing.invoiceCode.normalizedOVCode
                    if !existOV.isEmpty && !draftOV.isEmpty && existOV != draftOV {
                        // NGOẠI LỆ: Trùng 4 số cuối nhưng KHÁC Mã OV -> TUYỆT ĐỐI KHÔNG ghép nhầm!
                        conflictingOVFound = true
                        continue
                    }
                    last4Candidates.append(idx)
                }
                ambiguousLast4Count = last4Candidates.count
                matchedIndex = last4Candidates.first
            }

            if let matchIdx = matchedIndex {
                var merged = result[matchIdx]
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
                merged.matchReason = matchByOV
                    ? "Khớp Mã OV (Bill + App BHX)"
                    : "Khớp •••\(merged.customerPhoneLast4) (Bill + App BHX)"

                // Gắn thông báo ngoại lệ nếu có bất thường khi ghép
                if matchByOV &&
                    receiptPart.customerPhoneLast4.count == 4 &&
                    appPart.customerPhoneLast4.count == 4 &&
                    receiptPart.customerPhoneLast4 != appPart.customerPhoneLast4 {
                    merged.exceptionWarning = "Ngoại lệ: Trùng Mã OV nhưng khác 4 số cuối (\(receiptPart.customerPhoneLast4) ≠ \(appPart.customerPhoneLast4))"
                } else if ambiguousLast4Count > 1 {
                    merged.exceptionWarning = "Ngoại lệ: Có \(ambiguousLast4Count) đơn trùng •••\(draftLast4) — kiểm tra ghép đúng đơn"
                } else {
                    merged.exceptionWarning = appPart.exceptionWarning ?? receiptPart.exceptionWarning
                }
                result[matchIdx] = merged
            } else {
                var unmatched = draft
                if conflictingOVFound {
                    unmatched.exceptionWarning = "Ngoại lệ: Trùng •••\(draftLast4) nhưng khác Mã OV nên không tự ghép"
                }
                result.append(unmatched)
            }
        }

        // Kiểm tra ngoại lệ: ảnh App BHX không khớp được với bất kỳ hóa đơn nào (cả trong lô lẫn trong DB)
        for i in result.indices {
            if result[i].sourceType == .appScreenshot &&
                result[i].matchedExistingOrderId == nil &&
                result[i].exceptionWarning == nil {
                result[i].exceptionWarning = "Ngoại lệ: Không khớp Mã OV hoặc 4 số cuối đơn nào"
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
    ) -> (order: Order?, reason: String?, exception: String?) {
        // Ưu tiên 1: Khớp chính xác Số CT (OV...)
        if !invoiceCode.isEmpty {
            if let exact = orders.first(where: { $0.invoiceCode.normalizedOVCode == invoiceCode }) {
                var exc: String? = nil
                let existingLast4 = exact.customerPhoneLast4.count == 4 ? exact.customerPhoneLast4 : exact.customerPhoneHint.phoneLast4
                if phoneLast4.count == 4 && existingLast4.count == 4 && phoneLast4 != existingLast4 {
                    exc = "Ngoại lệ: Trùng Mã OV nhưng khác 4 số cuối (\(existingLast4) ≠ \(phoneLast4))"
                }
                return (exact, "Khớp Mã OV \(invoiceCode)", exc)
            }
        }

        // Ưu tiên 2: Khớp chính xác Mã đơn giao hàng
        if !deliveryCode.isEmpty {
            if let exact = orders.first(where: { $0.deliveryCode == deliveryCode }) {
                return (exact, "Khớp Mã ĐGH \(deliveryCode)", nil)
            }
        }

        // Ưu tiên 3: Khớp 4 số cuối SĐT trong vòng 48h (KHÔNG ghép nếu cả 2 có Mã OV khác nhau!)
        if phoneLast4.count == 4 {
            var conflictingOV = false
            let candidates = orders.filter { order in
                let sameLast4 = (order.customerPhoneLast4 == phoneLast4 || order.customerPhoneHint.phoneLast4 == phoneLast4)
                let within48h = abs(order.deliveryTime.timeIntervalSince(deliveryTime)) <= 48 * 3600
                guard sameLast4 && within48h else { return false }

                if !invoiceCode.isEmpty && !order.invoiceCode.isEmpty && order.invoiceCode.normalizedOVCode != invoiceCode {
                    conflictingOV = true
                    return false
                }

                if sourceType == .appScreenshot {
                    return order.deliveryAddress.isEmpty || order.customerPhoneHint.isEmpty || order.deliveryCode.isEmpty || order.customerId == nil
                } else {
                    return order.localImagePath == nil
                }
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
                let exc = candidates.count > 1
                    ? "Ngoại lệ: Có \(candidates.count) đơn trùng •••\(phoneLast4) — kiểm tra lại"
                    : nil
                return (best, "Khớp 4 số cuối •••\(phoneLast4)", exc)
            }

            if conflictingOV {
                return (nil, nil, "Ngoại lệ: Trùng •••\(phoneLast4) nhưng khác Mã OV đơn đã lưu")
            }
        }

        return (nil, nil, nil)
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

            // Liên kết khách hàng hiện có (CHỈ cập nhật nếu thiếu thông tin, CHỈ tạo mới khi chưa có SĐT!)
            var resolvedCustomerId = draft.matchedCustomerId
            var updatedCustomerFromApp = false
            if draft.customerPhoneHint.count >= 9 {
                if let res = upsertCustomerFromOrderInfo(
                    name: draft.customerNameHint,
                    phone: draft.customerPhoneHint,
                    address: draft.deliveryAddress
                ) {
                    resolvedCustomerId = res.customer.id
                    updatedCustomerFromApp = (res.outcome == .created || res.outcome == .updated)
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
                // Lưu tạm 48h (để lát sau chụp hóa đơn giấy sẽ tự đắp đủ Mã ĐGH/Mốc giao/Người nhận/Ghi chú) + cập nhật danh bạ khách,
                // TUYỆT ĐỐI KHÔNG tạo đơn mới!
                let cached = storePendingAppInfo(from: draft)
                if updatedCustomerFromApp || cached {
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
                consumePendingAppInfo(id: draft.matchedPendingAppInfoId)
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
