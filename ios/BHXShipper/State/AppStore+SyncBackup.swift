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

    func pullFromCloud() async {
        guard settings.isSupabaseConfigured else {
            showToast("Chưa bật Supabase trong Cài đặt")
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let summary = await SupabaseSyncService.shared.pullFromSupabase(settings: settings)
        if summary.totalRestored > 0 {
            reloadAll()
        }

        if let err = summary.errorMessage {
            lastSyncMessage = "Lỗi tải về: \(err)"
            showToast("Lỗi tải dữ liệu từ Cloud")
        } else {
            var updated = settings
            updated.lastSyncDate = Date()
            updateSettings(updated)
            if summary.totalRestored == 0 {
                lastSyncMessage = "Dữ liệu trên iPhone đã khớp mới nhất với Cloud."
                showToast("Dữ liệu đã mới nhất")
            } else {
                let promiseText = summary.restoredPromises > 0 ? ", \(summary.restoredPromises) hẹn/nợ" : ""
                let interestText = summary.restoredInterests > 0 ? ", \(summary.restoredInterests) chào hàng" : ""
                lastSyncMessage = "Cập nhật \(summary.restoredOrders) đơn, \(summary.restoredCustomers) khách, \(summary.restoredCustomerPhotos) ảnh, \(summary.restoredBatches) đợt nộp\(promiseText)\(interestText)."
                showToast("Đã tải \(summary.totalRestored) mục mới từ Cloud")
            }
            if settings.phoneContactsSyncEnabled && summary.restoredCustomers > 0 {
                Task {
                    _ = await PhoneContactsSyncService.shared.syncAllCustomers(customers)
                }
            }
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


    // MARK: - Sync Orchestration (7 bảng, 2 chiều)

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

        let summary = await SupabaseSyncService.shared.syncAllPending(settings: settings)
        if summary.totalSynced > 0 || summary.failedCount > 0 {
            reloadAll()
        }

        if summary.failedCount == 0 {
            var updated = settings
            updated.lastSyncDate = Date()
            updateSettings(updated)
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

    /// Tự động đồng bộ 2 chiều (đẩy thay đổi pending + kéo dữ liệu mới từ Web Laptop) mỗi khi quay lại app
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
                let summary = await SupabaseSyncService.shared.pullFromSupabase(settings: settings)
                isSyncing = false
                if summary.errorMessage == nil {
                    if summary.totalRestored > 0 {
                        var updated = settings
                        updated.lastSyncDate = Date()
                        updateSettings(updated)
                        reloadAll()
                    }
                }
            }
        }
    }
}
