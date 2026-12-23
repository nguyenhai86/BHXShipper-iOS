import Foundation
import SwiftUI
import UIKit
import CoreLocation

extension AppStore {
    // MARK: - Analytics for Dashboard

    func orders(on date: Date) -> [Order] {
        let cal = Calendar.current
        return orders.filter { cal.isDate($0.deliveryTime, inSameDayAs: date) }
    }

    func cashierBreakdown(for dayOrders: [Order]) -> [CashierBreakdownItem] {
        let handedOver = dayOrders.filter { $0.status == .handedOver && !$0.cashierName.isEmpty }
        let grouped = Dictionary(grouping: handedOver, by: { $0.cashierId ?? $0.cashierName })
        return grouped.compactMap { _, list in
            guard let first = list.first else { return nil }
            let resolvedName = cashier(forId: first.cashierId)?.name ?? first.cashierName
            return CashierBreakdownItem(
                cashierId: first.cashierId,
                cashierName: resolvedName,
                orderCount: list.count,
                totalAmount: list.reduce(0) { $0 + $1.collectAmount }
            )
        }.sorted { $0.totalAmount > $1.totalAmount }
    }

    /// Tổng hợp thống kê Tuần này / Tháng này / Tháng trước
    func periodAnalytics(for period: AnalyticsPeriod, referenceDate: Date = Date()) -> PeriodAnalyticsSummary {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Tuần bắt đầu từ Thứ 2 (chuẩn Việt Nam)

        let startDate: Date
        let endDate: Date
        switch period {
        case .thisWeek:
            let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: referenceDate)
            startDate = cal.date(from: comps) ?? cal.startOfDay(for: referenceDate)
            endDate = cal.date(byAdding: .day, value: 7, to: startDate) ?? referenceDate
        case .thisMonth:
            let comps = cal.dateComponents([.year, .month], from: referenceDate)
            startDate = cal.date(from: comps) ?? cal.startOfDay(for: referenceDate)
            endDate = cal.date(byAdding: .month, value: 1, to: startDate) ?? referenceDate
        case .lastMonth:
            let thisComps = cal.dateComponents([.year, .month], from: referenceDate)
            let startOfThisMonth = cal.date(from: thisComps) ?? cal.startOfDay(for: referenceDate)
            startDate = cal.date(byAdding: .month, value: -1, to: startOfThisMonth) ?? startOfThisMonth
            endDate = startOfThisMonth
        }

        let df = DateFormatter()
        df.dateFormat = "dd/MM"
        let displayEnd = cal.date(byAdding: .day, value: -1, to: endDate) ?? endDate
        let rangeText = "\(df.string(from: startDate)) – \(df.string(from: displayEnd))"

        let periodOrders = orders.filter { $0.deliveryTime >= startDate && $0.deliveryTime < endDate }
        let activeOrders = periodOrders.filter { $0.status != .cancelled }
        let uniqueDays = Set(activeOrders.map { cal.startOfDay(for: $0.deliveryTime) })

        let deliveryCount = activeOrders.filter { $0.orderType == .delivery }.count
        let storePickupCount = activeOrders.filter { $0.orderType == .storePickup }.count
        let ckStoreCount = activeOrders.filter { $0.paymentMethod == .bankTransferStore && $0.collectAmount == 0 }.count
        let cancelledCount = periodOrders.filter { $0.status == .cancelled }.count

        let totalValue = activeOrders.reduce(0) { $0 + ($1.totalAmount > 0 ? $1.totalAmount : $1.collectAmount) }
        let handedOverAmt = activeOrders.filter { $0.status == .handedOver }.reduce(0) { $0 + $1.collectAmount }
        let pendingAmt = activeOrders.filter { $0.needsCashHandover }.reduce(0) { $0 + $1.collectAmount }
        let owedAmt = activeOrders.filter { $0.isCustomerOwing }.reduce(0) { $0 + $1.customerOwedAmount }

        // Tạo dữ liệu biểu đồ theo ngày (Swift Charts)
        let dailyPoints: [DailyChartPoint] = {
            let groupedByDay = Dictionary(grouping: activeOrders) { cal.startOfDay(for: $0.deliveryTime) }
            let dayFmt = DateFormatter()
            dayFmt.locale = Locale(identifier: "vi_VN")
            dayFmt.dateFormat = period == .thisWeek ? "EEE" : "dd"

            var pts: [DailyChartPoint] = []
            var cursor = startDate
            let maxCursor = period == .thisWeek ? endDate : min(endDate, cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: referenceDate)) ?? endDate)
            let effectiveEnd = period == .lastMonth ? endDate : max(maxCursor, startDate)

            while cursor < effectiveEnd {
                let dayList = groupedByDay[cursor] ?? []
                let amt = dayList.reduce(0) { $0 + $1.collectAmount }
                let rawLabel = dayFmt.string(from: cursor)
                    .replacingOccurrences(of: "Th ", with: "T")
                pts.append(DailyChartPoint(
                    date: cursor,
                    label: rawLabel,
                    orderCount: dayList.count,
                    totalAmount: amt
                ))
                guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = next
            }
            return pts
        }()

        // Phân bổ theo khung ca trong ngày (Sáng / Chiều / Tối)
        let morningCount = activeOrders.filter {
            let h = cal.component(.hour, from: $0.deliveryTime)
            return h >= 5 && h < 12
        }.count
        let afternoonCount = activeOrders.filter {
            let h = cal.component(.hour, from: $0.deliveryTime)
            return h >= 12 && h < 18
        }.count
        let eveningCount = activeOrders.filter {
            let h = cal.component(.hour, from: $0.deliveryTime)
            return h >= 18 || h < 5
        }.count
        let shiftBuckets: [ShiftHourBucket] = [
            ShiftHourBucket(id: "morning", label: "Sáng (6–12h)", orderCount: morningCount, color: .orange),
            ShiftHourBucket(id: "afternoon", label: "Chiều (12–18h)", orderCount: afternoonCount, color: Color(red: 0.0, green: 0.56, blue: 0.31)),
            ShiftHourBucket(id: "evening", label: "Tối (18–23h)", orderCount: eveningCount, color: .indigo)
        ]

        return PeriodAnalyticsSummary(
            period: period,
            dateRangeText: rangeText,
            totalOrders: activeOrders.count,
            deliveryCount: deliveryCount,
            storePickupCount: storePickupCount,
            bankTransferStoreCount: ckStoreCount,
            cancelledCount: cancelledCount,
            activeDaysCount: uniqueDays.count,
            totalOrderValue: totalValue,
            totalHandedOverAmount: handedOverAmt,
            totalPendingAmount: pendingAmt,
            totalOwedAmount: owedAmt,
            cashierBreakdowns: cashierBreakdown(for: activeOrders),
            dailyPoints: dailyPoints,
            shiftBuckets: shiftBuckets
        )
    }

    // MARK: - V6.0: Buồng lái Đi giao (Active Delivery Run & Nearest-Neighbor Optimizer)

    func ensureDeliveryRunIsToday() {
        if !deliveryRun.isToday {
            deliveryRun = DeliveryRunState()
            deliveryRun.save()
        }
    }

    /// Toàn bộ đơn giao hàng hợp lệ trong ngày hôm nay (loại đơn hủy và đơn nhận tại siêu thị)
    var todayDeliverableOrders: [Order] {
        orders(on: Date()).filter { $0.status != .cancelled && $0.orderType == .delivery }
    }

    /// Tổng đơn hợp lệ hôm nay (cho thanh tiến độ mục tiêu ngày)
    var todayActiveOrdersCount: Int {
        orders(on: Date()).filter { $0.status != .cancelled }.count
    }

    /// Số tiền thưởng ước tính hôm nay (nếu shipper bật cấu hình thưởng/đơn trong Cài đặt)
    var todayEstimatedBonusAmount: Int {
        guard settings.estimatedBonusPerOrder > 0 else { return 0 }
        return todayDeliverableOrders.count * settings.estimatedBonusPerOrder
    }

    /// Kiểm tra một đơn có phải khung giao gấp (Siêu tốc / 30 phút) để ưu tiên lên đầu tuyến
    func isUrgentDeliveryOrder(_ order: Order) -> Bool {
        let norm = order.deliverySlot.vietnameseNormalized
        return norm.contains("sieu toc") || norm.contains("30 phut") || norm.contains("gap")
    }

    /// Danh sách đơn đang nằm trong chuyến đi giao hiện tại (giữ đúng thứ tự đã sắp xếp; nếu chưa khởi tạo thì tự lấy các đơn giao hôm nay)
    var activeDeliveryRunOrders: [Order] {
        let lookup = Dictionary(uniqueKeysWithValues: orders.map { ($0.id, $0) })
        if deliveryRun.isToday && !deliveryRun.orderedOrderIds.isEmpty {
            let valid = deliveryRun.orderedOrderIds.compactMap { id -> Order? in
                guard let ord = lookup[id], ord.status != .cancelled else { return nil }
                return ord
            }
            if !valid.isEmpty {
                return valid
            }
        }
        return todayDeliverableOrders.sorted { a, b in
            let aUrg = isUrgentDeliveryOrder(a)
            let bUrg = isUrgentDeliveryOrder(b)
            if aUrg != bUrg { return aUrg }
            return a.deliveryTime < b.deliveryTime
        }
    }

    func isOrderDeliveredInRun(_ orderId: String) -> Bool {
        deliveryRun.isToday && deliveryRun.deliveredOrderIds.contains(orderId)
    }

    /// Khởi tạo hoặc cập nhật chuyến đi giao (hỗ trợ chạy ngay cho các đơn được chọn từ Danh sách đơn hoặc toàn bộ đơn giao hôm nay)
    func startOrSyncDeliveryRun(orderIds: [String]? = nil, from currentLocation: CLLocationCoordinate2D? = nil) {
        ensureDeliveryRunIsToday()
        let lookup = Dictionary(uniqueKeysWithValues: orders.map { ($0.id, $0) })

        if let customIds = orderIds, !customIds.isEmpty {
            let validIds = customIds.filter { id in
                guard let ord = lookup[id] else { return false }
                return ord.status != .cancelled
            }
            deliveryRun.orderedOrderIds = validIds
            deliveryRun.startedAt = deliveryRun.startedAt ?? Date()
            deliveryRun.isGPSOptimized = false
        } else {
            // Đồng bộ thêm các đơn giao mới quét trong hôm nay mà chưa có trong chuyến
            let existingSet = Set(deliveryRun.orderedOrderIds)
            var currentIds = deliveryRun.orderedOrderIds.filter { id in
                guard let ord = lookup[id] else { return false }
                return ord.status != .cancelled
            }
            let todayIds = todayDeliverableOrders
                .sorted { $0.deliveryTime < $1.deliveryTime }
                .map { $0.id }
            for id in todayIds where !existingSet.contains(id) {
                currentIds.append(id)
            }
            deliveryRun.orderedOrderIds = currentIds
            if deliveryRun.startedAt == nil && !currentIds.isEmpty {
                deliveryRun.startedAt = Date()
            }
        }

        if let loc = currentLocation {
            reoptimizeDeliveryRun(from: loc, silent: true)
        } else {
            deliveryRun.save()
        }
    }

    /// Tối ưu hóa lộ trình giao hàng bằng thuật toán Nearest-Neighbor từ vị trí GPS hiện tại:
    /// 1) Giữ nguyên các điểm đã giao xong ở đầu/cuối lịch sử
    /// 2) Ưu tiên đơn giao gấp (Siêu tốc / 30 phút) lên đầu nhóm chưa giao
    /// 3) Sắp xếp các điểm có tọa độ GPS từ gần -> xa nối tiếp nhau
    /// 4) Đưa các điểm chưa có GPS xuống cuối để dễ theo dõi & bổ sung tọa độ
    func reoptimizeDeliveryRun(from startCoord: CLLocationCoordinate2D, silent: Bool = false) {
        ensureDeliveryRunIsToday()
        let currentOrders = activeDeliveryRunOrders
        guard !currentOrders.isEmpty else { return }

        let delivered = currentOrders.filter { deliveryRun.deliveredOrderIds.contains($0.id) }
        let remaining = currentOrders.filter { !deliveryRun.deliveredOrderIds.contains($0.id) }

        func coord(for order: Order) -> CLLocationCoordinate2D? {
            guard let cust = customer(forOrder: order),
                  let lat = cust.latitude,
                  let lng = cust.longitude else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lng)
        }

        func sortNearestNeighbor(_ pool: [Order], start: CLLocationCoordinate2D) -> ([Order], CLLocationCoordinate2D) {
            var withGPS = pool.filter { coord(for: $0) != nil }
            let withoutGPS = pool.filter { coord(for: $0) == nil }
            var ordered: [Order] = []
            var cursor = CLLocation(latitude: start.latitude, longitude: start.longitude)

            while !withGPS.isEmpty {
                var bestIdx = 0
                var bestDist = CLLocationDistance.greatestFiniteMagnitude
                for (idx, ord) in withGPS.enumerated() {
                    if let c = coord(for: ord) {
                        let d = cursor.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
                        if d < bestDist {
                            bestDist = d
                            bestIdx = idx
                        }
                    }
                }
                let picked = withGPS.remove(at: bestIdx)
                ordered.append(picked)
                if let c = coord(for: picked) {
                    cursor = CLLocation(latitude: c.latitude, longitude: c.longitude)
                }
            }
            ordered.append(contentsOf: withoutGPS)
            return (ordered, cursor.coordinate)
        }

        let urgentPool = remaining.filter { isUrgentDeliveryOrder($0) }
        let normalPool = remaining.filter { !isUrgentDeliveryOrder($0) }

        let (sortedUrgent, afterUrgentCoord) = sortNearestNeighbor(urgentPool, start: startCoord)
        let (sortedNormal, _) = sortNearestNeighbor(normalPool, start: afterUrgentCoord)

        let combined = sortedUrgent + sortedNormal + delivered
        deliveryRun.orderedOrderIds = combined.map { $0.id }
        deliveryRun.isGPSOptimized = true
        if deliveryRun.startedAt == nil {
            deliveryRun.startedAt = Date()
        }
        deliveryRun.save()

        if !silent {
            let gpsCount = remaining.filter { coord(for: $0) != nil }.count
            showToast(gpsCount > 0 ? "Đã sắp tuyến tối ưu \(gpsCount) điểm có GPS!" : "Chưa có điểm nào gắn GPS để tối ưu")
        }
    }

    func moveDeliveryRunStops(from source: IndexSet, to destination: Int) {
        ensureDeliveryRunIsToday()
        var ids = activeDeliveryRunOrders.map { $0.id }
        ids.move(fromOffsets: source, toOffset: destination)
        deliveryRun.orderedOrderIds = ids
        deliveryRun.isGPSOptimized = false
        deliveryRun.save()
    }

    func markOrderDeliveredInRun(_ orderId: String, delivered: Bool = true) {
        ensureDeliveryRunIsToday()
        if !deliveryRun.orderedOrderIds.contains(orderId) {
            deliveryRun.orderedOrderIds = activeDeliveryRunOrders.map { $0.id }
            if !deliveryRun.orderedOrderIds.contains(orderId) {
                deliveryRun.orderedOrderIds.append(orderId)
            }
        }
        if delivered {
            deliveryRun.deliveredOrderIds.insert(orderId)
        } else {
            deliveryRun.deliveredOrderIds.remove(orderId)
        }
        if deliveryRun.startedAt == nil {
            deliveryRun.startedAt = Date()
        }
        deliveryRun.save()
    }

    func toggleOrderDeliveredInRun(_ orderId: String) {
        let nowDelivered = !isOrderDeliveredInRun(orderId)
        markOrderDeliveredInRun(orderId, delivered: nowDelivered)
    }

    func toggleOrderInDeliveryRun(_ orderId: String) {
        ensureDeliveryRunIsToday()
        var ids = activeDeliveryRunOrders.map { $0.id }
        if let idx = ids.firstIndex(of: orderId) {
            ids.remove(at: idx)
            deliveryRun.deliveredOrderIds.remove(orderId)
        } else {
            ids.append(orderId)
        }
        deliveryRun.orderedOrderIds = ids
        deliveryRun.save()
    }

    func resetDeliveryRun() {
        deliveryRun = DeliveryRunState()
        deliveryRun.save()
        showToast("Đã làm mới chuyến giao hôm nay")
    }

}
