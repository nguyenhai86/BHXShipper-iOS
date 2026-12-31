import Foundation
import SwiftUI
import UIKit
import CoreLocation

extension AppStore {
    // MARK: - Pending Sync Count & Cloud Cleanup (7 bảng)

    var pendingSyncCount: Int {
        let pCashiers = cashiers.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pCustomers = customers.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pPhotos = customerPhotos.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pBatches = handoverBatches.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pOrders = orders.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pPromises = customerPromises.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        let pInterests = customerInterests.filter { $0.syncStatus == .pending || $0.syncStatus == .failed }.count
        return pCashiers + pCustomers + pPhotos + pBatches + pOrders + pPromises + pInterests + pendingDeletionCount
    }

    func forceResyncAll() async {
        DatabaseManager.shared.markAllRecordsPendingForResync()
        reloadAll()
        await syncNow(silentIfNotConfigured: false)
    }

    private var deltaSyncCursorKey: String {
        let host = settings.supabaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "bhx_delta_sync_cursor_v1_\(host)"
    }

    private var savedDeltaSyncCursor: Date? {
        get {
            let ts = UserDefaults.standard.double(forKey: deltaSyncCursorKey)
            return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        }
        set {
            if let date = newValue {
                UserDefaults.standard.set(date.timeIntervalSince1970, forKey: deltaSyncCursorKey)
            } else {
                UserDefaults.standard.removeObject(forKey: deltaSyncCursorKey)
            }
        }
    }

    /// Xin iOS cấp thêm ~30s chạy nền khi người dùng vừa khóa màn hình / chuyển sang Zalo lúc đang đồng bộ hoặc up ảnh
    private func runWithBackgroundTask<T>(named name: String, operation: () async -> T) async -> T {
        var bgTaskId: UIBackgroundTaskIdentifier = .invalid
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: name) {
            if bgTaskId != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskId)
                bgTaskId = .invalid
            }
        }
        defer {
            if bgTaskId != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskId)
                bgTaskId = .invalid
            }
        }
        return await operation()
    }

    func pullFromCloud(includeAllHistory: Bool = false) async {
        guard settings.isSupabaseConfigured else {
            showToast("Chưa bật Supabase trong Cài đặt")
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let now = Date()
        // Nếu người dùng bấm kéo thủ công: vẫn ưu tiên 7 ngày gần nhất (hoặc delta nếu đã đồng bộ gần đây) để tải siêu nhanh!
        let useDelta: Date? = includeAllHistory ? nil : savedDeltaSyncCursor
        let summary = await runWithBackgroundTask(named: "BHXPullFromCloud") {
            await SupabaseSyncService.shared.pullFromSupabase(
                settings: settings,
                deltaSince: useDelta,
                recentOrdersDays: 7,
                includeAllHistory: includeAllHistory
            )
        }
        if summary.totalRestored > 0 {
            reloadAll()
        }

        if let err = summary.errorMessage {
            lastSyncMessage = "Lỗi tải về: \(err)"
            showToast("Lỗi tải dữ liệu từ Cloud")
        } else {
            savedDeltaSyncCursor = now
            var updated = settings
            updated.lastSyncDate = now
            updateSettings(updated)
            if summary.totalRestored == 0 {
                lastSyncMessage = "Dữ liệu 7 ngày gần đây trên iPhone đã khớp mới nhất với Cloud."
                showToast("Dữ liệu đã mới nhất")
            } else {
                let promiseText = summary.restoredPromises > 0 ? ", \(summary.restoredPromises) hẹn/nợ" : ""
                let interestText = summary.restoredInterests > 0 ? ", \(summary.restoredInterests) chào hàng" : ""
                lastSyncMessage = "Cập nhật \(summary.restoredOrders) đơn (7 ngày gần đây), \(summary.restoredCustomers) khách, \(summary.restoredBatches) đợt nộp\(promiseText)\(interestText)."
                showToast("Đã tải \(summary.totalRestored) mục mới từ Cloud")
            }
            autoPruneOldSyncedReceiptImagesIfNeeded()
            if settings.phoneContactsSyncEnabled && summary.restoredCustomers > 0 {
                Task {
                    _ = await PhoneContactsSyncService.shared.syncAllCustomers(customers)
                }
            }
        }
    }

    /// Tải thêm các đơn cũ hơn (trước 7 ngày gần đây hoặc trước đơn cũ nhất đang có) theo yêu cầu khi kéo xuống / cần tra cứu!
    func loadOlderOrdersFromCloud(limit: Int = 80) async {
        guard settings.isSupabaseConfigured else {
            showToast("Chưa bật Supabase trong Cài đặt")
            return
        }
        guard !isLoadingOlderOrders else { return }
        isLoadingOlderOrders = true
        defer { isLoadingOlderOrders = false }

        let cal = Calendar.current
        let sevenDaysStart = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date())) ?? Date().addingTimeInterval(-7 * 86_400)
        let oldestLocal = orders.map(\.deliveryTime).min()
        let cursor = oldestCloudOrderCursor ?? min(sevenDaysStart, oldestLocal ?? sevenDaysStart)

        let res = await SupabaseSyncService.shared.pullOlderOrders(
            settings: settings,
            before: cursor,
            limit: limit
        )
        if let err = res.errorMessage {
            showToast("Lỗi tải đơn cũ: \(err)")
            return
        }
        hasMoreOlderOrdersOnCloud = res.hasMore
        if let oldestFetched = res.oldestFetchedDate {
            oldestCloudOrderCursor = oldestFetched
        }
        if res.restoredCount > 0 {
            reloadAll()
            showToast("Đã tải thêm \(res.restoredCount) đơn cũ từ Cloud")
        } else if res.fetchedCount == 0 {
            hasMoreOlderOrdersOnCloud = false
            showToast("Đã tải hết lịch sử đơn cũ trên Cloud")
        } else {
            showToast("Đã có sẵn \(res.fetchedCount) đơn cũ trong đợt này")
        }
    }

    /// Tải đầy đủ danh sách đơn phản ánh lệch km cuối tháng (siêu nhẹ, chỉ kéo các đơn có đánh dấu lệch km)
    func loadComplaintsHistoryFromCloudIfNeeded(force: Bool = false) async {
        guard settings.isSupabaseConfigured else { return }
        if loadedComplaintsHistoryFromCloud && !force { return }
        let res = await SupabaseSyncService.shared.pullDistanceComplaintOrders(settings: settings)
        if res.errorMessage == nil {
            loadedComplaintsHistoryFromCloud = true
            if res.restoredCount > 0 {
                reloadAll()
            }
        }
    }

    /// Tải danh sách ảnh nhà (`customer_photos`) CHỈ KHI người dùng bấm mở đúng khách hàng đó!
    func fetchCustomerPhotosOnDemand(for customer: Customer, force: Bool = false) async {
        guard settings.isSupabaseConfigured else { return }
        if loadedHousePhotoCustomerIds.contains(customer.id) && !force { return }
        let res = await SupabaseSyncService.shared.pullCustomerPhotos(
            settings: settings,
            customerId: customer.id,
            customerPhone: customer.normalizedPhone
        )
        if res.errorMessage == nil {
            loadedHousePhotoCustomerIds.insert(customer.id)
            if res.restoredCount > 0 {
                customerPhotos = DatabaseManager.shared.fetchAllCustomerPhotos()
                rebuildPhotoIndexes()
            }
        }
    }

    /// Tự động dọn an toàn ảnh hóa đơn cục bộ của các ngày TRƯỚC HÔM NAY (chỉ xóa khi đã đồng bộ & có `cloudImageUrl` trên Cloud -> giữ 100% ảnh đơn hôm nay!)
    func autoPruneOldSyncedReceiptImagesIfNeeded() {
        guard settings.isSupabaseConfigured else { return }
        let cal = Calendar.current
        let todayKey = Date().shortDateVN
        let pruneKey = "bhx_last_receipt_prune_day_v1"
        if UserDefaults.standard.string(forKey: pruneKey) == todayKey {
            return
        }
        let startOfToday = cal.startOfDay(for: Date())
        var prunedOrders: [Order] = []
        DatabaseManager.shared.performInTransaction {
            for var order in orders where order.deliveryTime < startOfToday && order.syncStatus == .synced && !(order.cloudImageUrl ?? "").isEmpty {
                var changed = false
                if let local = order.localImagePath, !local.isEmpty {
                    ImageStorageService.shared.deleteImage(relativePath: local)
                    order.localImagePath = nil
                    changed = true
                }
                if let orig = order.originalBatchImagePath, !orig.isEmpty {
                    ImageStorageService.shared.deleteImage(relativePath: orig)
                    order.originalBatchImagePath = nil
                    changed = true
                }
                if changed {
                    DatabaseManager.shared.upsertOrder(order)
                    prunedOrders.append(order)
                }
            }
        }
        UserDefaults.standard.set(todayKey, forKey: pruneKey)
        if !prunedOrders.isEmpty {
            applyOrderUpdatesInMemory(prunedOrders)
        }
    }

    /// Tính dung lượng ảnh cục bộ có thể dọn an toàn (CHỈ các ảnh đã lên Supabase Cloud)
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

        for photo in customerPhotos where photo.syncStatus == .synced && !(photo.cloudUrl ?? "").isEmpty {
            if olderThanDays > 0 && photo.updatedAt > cutoff { continue }
            if let local = photo.localPath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                if sz > 0 { count += 1; bytes += sz }
            }
        }

        for batch in handoverBatches where batch.syncStatus == .synced && !(batch.collageCloudUrl ?? "").isEmpty {
            if olderThanDays > 0 && batch.handoverTime > cutoff { continue }
            if let local = batch.collageLocalPath, !local.isEmpty {
                let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                if sz > 0 { count += 1; bytes += sz }
            }
        }

        return (count, bytes)
    }

    @discardableResult
    func cleanSyncedLocalImages(olderThanDays: Int) -> (deletedFiles: Int, freedBytes: Int64) {
        let cutoff = olderThanDays > 0
            ? (Calendar.current.date(byAdding: .day, value: -olderThanDays, to: Date()) ?? Date())
            : Date.distantFuture
        var deletedFiles = 0
        var freedBytes: Int64 = 0

        DatabaseManager.shared.performInTransaction {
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
                    DatabaseManager.shared.upsertOrder(order)
                }
            }

            for var photo in customerPhotos where photo.syncStatus == .synced && !(photo.cloudUrl ?? "").isEmpty {
                if olderThanDays > 0 && photo.updatedAt > cutoff { continue }
                if let local = photo.localPath, !local.isEmpty {
                    let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                    ImageStorageService.shared.deleteImage(relativePath: local)
                    photo.localPath = nil
                    if sz > 0 { deletedFiles += 1; freedBytes += sz }
                    DatabaseManager.shared.upsertCustomerPhoto(photo)
                }
            }

            for var batch in handoverBatches where batch.syncStatus == .synced && !(batch.collageCloudUrl ?? "").isEmpty {
                if olderThanDays > 0 && batch.handoverTime > cutoff { continue }
                if let local = batch.collageLocalPath, !local.isEmpty {
                    let sz = ImageStorageService.shared.fileSizeBytes(relativePath: local)
                    ImageStorageService.shared.deleteImage(relativePath: local)
                    batch.collageLocalPath = nil
                    if sz > 0 { deletedFiles += 1; freedBytes += sz }
                    DatabaseManager.shared.upsertHandoverBatch(batch)
                }
            }
        }

        if deletedFiles > 0 {
            reloadAll()
            showToast("Đã giải phóng \(ImageStorageService.formatBytes(freedBytes)) (\(deletedFiles) ảnh)")
        } else {
            showToast("Không có ảnh đã lên Cloud cần dọn")
        }
        return (deletedFiles, freedBytes)
    }


    // MARK: - Sync Orchestration (7 bảng, 2 chiều + Delta Sync siêu nhẹ)

    func syncNow(silentIfNotConfigured: Bool = false) async {
        guard settings.isSupabaseConfigured else {
            if !silentIfNotConfigured {
                lastSyncMessage = "Chưa bật Supabase trong Cài đặt."
                showToast("Chưa bật Supabase")
            }
            return
        }
        guard !isSyncing else { return }

        isSyncing = true
        defer { isSyncing = false }

        let summary = await runWithBackgroundTask(named: "BHXSyncNow") {
            await SupabaseSyncService.shared.syncAllPending(settings: settings)
        }
        if summary.totalSynced > 0 || summary.failedCount > 0 {
            reloadAll()
        }

        if summary.failedCount == 0 {
            var updated = settings
            updated.lastSyncDate = Date()
            updateSettings(updated)
            autoPruneOldSyncedReceiptImagesIfNeeded()
            let promiseText = summary.syncedPromises > 0 ? ", \(summary.syncedPromises) hẹn/nợ" : ""
            let interestText = summary.syncedInterests > 0 ? ", \(summary.syncedInterests) chào hàng" : ""
            lastSyncMessage = summary.totalSynced > 0
                ? "Đã đồng bộ \(summary.syncedOrders) đơn, \(summary.syncedCustomers) khách, \(summary.syncedCustomerPhotos) ảnh, \(summary.syncedBatches) đợt nộp\(promiseText)\(interestText)."
                : "Dữ liệu đã mới nhất."
            if !silentIfNotConfigured {
                showToast(summary.totalSynced > 0 ? "Đã đồng bộ \(summary.totalSynced) mục" : "Dữ liệu đã mới nhất")
            }
        } else {
            lastSyncMessage = "Đồng bộ \(summary.totalSynced) xong, \(summary.failedCount) lỗi: \(summary.errorMessage ?? "")"
            if !silentIfNotConfigured {
                showToast("\(summary.failedCount) mục lỗi — sẽ tự thử lại")
            }
        }
    }

    private var canAutoSyncOnCurrentNetwork: Bool {
        guard settings.isSupabaseConfigured else { return false }
        if !settings.forceCellularOnly && settings.syncWifiOnly && !BackgroundSyncManager.shared.isOnWiFi {
            return false
        }
        return true
    }

    /// Tự động đẩy ngầm lên Supabase sau 3 giây khi vừa lưu/sửa đơn hoặc tích phản ánh km trên iPhone
    func scheduleDebouncedAutoPushIfEligible() {
        guard canAutoSyncOnCurrentNetwork, pendingSyncCount > 0, !isSyncing else { return }
        autoSyncDebounceTask?.cancel()
        autoSyncDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self = self else { return }
            guard self.canAutoSyncOnCurrentNetwork, self.pendingSyncCount > 0, !self.isSyncing else { return }
            await self.syncNow(silentIfNotConfigured: true)
        }
    }

    /// Tự động đồng bộ 2 chiều (đẩy thay đổi pending + Delta Sync kéo phần mới từ Web Laptop trong ~50ms!) mỗi khi quay lại app
    func triggerIdleWiFiSyncIfEligible() {
        guard canAutoSyncOnCurrentNetwork, !isSyncing else { return }
        let hasPending = pendingSyncCount > 0
        let shouldPull = Date().timeIntervalSince(lastAutoForegroundSyncAt) >= 45
        guard hasPending || shouldPull else { return }

        Task {
            if hasPending {
                await syncNow(silentIfNotConfigured: true)
            }
            if shouldPull && !isSyncing {
                lastAutoForegroundSyncAt = Date()
                isSyncing = true
                let pullStartedAt = Date()
                let summary = await SupabaseSyncService.shared.pullFromSupabase(
                    settings: settings,
                    deltaSince: savedDeltaSyncCursor,
                    recentOrdersDays: 7,
                    includeAllHistory: false
                )
                isSyncing = false
                if summary.errorMessage == nil {
                    savedDeltaSyncCursor = pullStartedAt
                    if summary.totalRestored > 0 {
                        var updated = settings
                        updated.lastSyncDate = pullStartedAt
                        updateSettings(updated)
                        reloadAll()
                    }
                    autoPruneOldSyncedReceiptImagesIfNeeded()
                }
            }
        }
    }
}
