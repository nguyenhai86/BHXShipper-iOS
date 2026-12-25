import SwiftUI
import UIKit

/// Tab / Màn hình tập hợp các đơn lệch km để phản ánh với cấp trên cuối tháng
/// Hiển thị rõ: Mã OV (1 chạm copy), Mã giao hàng ĐGH (1 chạm copy), Tên khách hàng, chênh lệch km & xuất báo cáo 1 chạm.
struct DistanceComplaintsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var isSheet: Bool = false

    private enum StatusScope: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case pending = "Chờ phản ánh"
        case resolved = "Đã phản ánh"
        var id: String { rawValue }
    }

    @State private var selectedMonthKey: String = DistanceComplaintsView.currentMonthKey()
    @State private var statusScope: StatusScope = .all
    @State private var searchText: String = ""

    private static func monthKey(for date: Date) -> String {
        let cal = Calendar.current
        let y = cal.component(.year, from: date)
        let m = cal.component(.month, from: date)
        return String(format: "%04d-%02d", y, m)
    }

    private static func currentMonthKey() -> String {
        monthKey(for: Date())
    }

    private static func monthDisplayLabel(for key: String) -> String {
        if key == "TODAY" { return "Hôm nay" }
        if key == "ALL" { return "Tất cả tháng" }
        let parts = key.split(separator: "-")
        if parts.count == 2 {
            return "Tháng \(parts[1])/\(parts[0])"
        }
        return key
    }

    private var todayComplaintCount: Int {
        let cal = Calendar.current
        return store.distanceComplaintOrders.filter { cal.isDateInToday($0.deliveryTime) }.count
    }

    private var availableMonthKeys: [String] {
        var keys = Set<String>()
        keys.insert(Self.currentMonthKey())
        for order in store.distanceComplaintOrders {
            keys.insert(Self.monthKey(for: order.deliveryTime))
        }
        return Array(keys).sorted(by: >)
    }

    private var monthScopedOrders: [Order] {
        if selectedMonthKey == "TODAY" {
            let cal = Calendar.current
            return store.distanceComplaintOrders.filter { cal.isDateInToday($0.deliveryTime) }
        }
        if selectedMonthKey == "ALL" {
            return store.distanceComplaintOrders
        }
        return store.distanceComplaintOrders.filter { Self.monthKey(for: $0.deliveryTime) == selectedMonthKey }
    }

    private var filteredOrders: [Order] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).vietnameseNormalized
        return monthScopedOrders.filter { order in
            switch statusScope {
            case .all: break
            case .pending: if order.distanceComplaintResolved { return false }
            case .resolved: if !order.distanceComplaintResolved { return false }
            }
            if !q.isEmpty {
                let custName = resolveCustomerName(for: order)
                let haystack = [
                    order.invoiceCode,
                    order.deliveryCode,
                    custName,
                    order.deliveryAddress,
                    order.distanceComplaintNote
                ].joined(separator: " ").vietnameseNormalized
                if !haystack.contains(q) { return false }
            }
            return true
        }
    }

    private var pendingInMonthCount: Int {
        monthScopedOrders.filter { !$0.distanceComplaintResolved }.count
    }

    private var resolvedInMonthCount: Int {
        monthScopedOrders.filter { $0.distanceComplaintResolved }.count
    }

    private var totalMissingKm: Double {
        filteredOrders.compactMap { $0.distanceGapKm }.filter { $0 > 0 }.reduce(0, +)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                summaryHeaderCard
                monthFilterStrip
                statusFilterStrip
                searchFieldRow
                quickReportActionBar

                if filteredOrders.isEmpty {
                    emptyStateCard
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(filteredOrders.enumerated()), id: \.element.id) { idx, order in
                            complaintRowCard(order: order, index: idx + 1)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, isSheet ? 32 : 108)
        }
        .bhxAuroraScreen()
        .navigationTitle(isSheet ? "Phản ánh cuối tháng" : "")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadComplaintsHistoryFromCloudIfNeeded()
        }
        .refreshable {
            await store.loadComplaintsHistoryFromCloudIfNeeded(force: true)
        }
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
    }

    // MARK: - Summary Banner

    private var summaryHeaderCard: some View {
        let vibe = store.settings.visualVibe
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "flag.fill")
                    .font(.headline.weight(.bold))
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.white.opacity(0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("PHẢN ÁNH LỆCH KM CUỐI THÁNG")
                        .font(.caption2.weight(.heavy))
                        .foregroundColor(.white.opacity(0.84))
                    Text(Self.monthDisplayLabel(for: selectedMonthKey))
                        .font(.title3.weight(.heavy))
                        .foregroundColor(.white)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(filteredOrders.count) đơn")
                        .font(.headline.weight(.heavy))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    if totalMissingKm > 0 {
                        Text(String(format: "Thiếu +%.1f km", totalMissingKm))
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(.yellow)
                    }
                }
            }

            HStack(spacing: 8) {
                bannerPill(title: "Chờ gửi: \(pendingInMonthCount)", color: .white)
                bannerPill(title: "Đã phản ánh: \(resolvedInMonthCount)", color: Color(red: 0.72, green: 1.0, blue: 0.85))
                Spacer()
            }
        }
        .padding(14)
        .background(BHXTheme.heroGradient(for: vibe, pendingCash: pendingInMonthCount > 0))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .bhxHoloBorder(cornerRadius: 18, lineWidth: 1.6)
        .shadow(color: BHXTheme.neonAmber.opacity(0.28), radius: 12, y: 5)
    }

    private func bannerPill(title: String, color: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.18))
            .foregroundColor(color)
            .clipShape(Capsule())
    }

    // MARK: - Month & Status Filters

    private var monthFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                filterPill(
                    title: "Hôm nay (\(todayComplaintCount))",
                    active: selectedMonthKey == "TODAY",
                    tint: BHXTheme.neonAmber
                ) {
                    BHXHaptic.light()
                    selectedMonthKey = "TODAY"
                }
                ForEach(availableMonthKeys, id: \.self) { key in
                    filterPill(
                        title: Self.monthDisplayLabel(for: key),
                        active: selectedMonthKey == key,
                        tint: BHXTheme.accentColor(for: store.settings.visualVibe)
                    ) {
                        BHXHaptic.light()
                        selectedMonthKey = key
                    }
                }
                filterPill(
                    title: "Tất cả (\(store.distanceComplaintOrders.count))",
                    active: selectedMonthKey == "ALL",
                    tint: BHXTheme.neonViolet
                ) {
                    BHXHaptic.light()
                    selectedMonthKey = "ALL"
                }
            }
        }
    }

    private var statusFilterStrip: some View {
        HStack(spacing: 7) {
            filterPill(title: "Tất cả (\(monthScopedOrders.count))", active: statusScope == .all, tint: BHXTheme.neonCyan) {
                statusScope = .all
            }
            filterPill(title: "Chờ gửi (\(pendingInMonthCount))", active: statusScope == .pending, tint: BHXTheme.neonAmber) {
                statusScope = .pending
            }
            filterPill(title: "Đã gửi (\(resolvedInMonthCount))", active: statusScope == .resolved, tint: BHXTheme.neonEmerald) {
                statusScope = .resolved
            }
            Spacer(minLength: 0)
        }
    }

    private func filterPill(title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? tint : Color.clear)
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(active ? Color.white.opacity(0.32) : Color.primary.opacity(0.14), lineWidth: 0.9)
                )
        }
        .buttonStyle(.plain)
    }

    private var searchFieldRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.caption.weight(.bold))
                .foregroundColor(.secondary)
            TextField("Tìm mã OV, mã ĐGH, tên khách...", text: $searchText)
                .font(.subheadline)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .bhxModernCard(cornerRadius: 12)
    }

    // MARK: - Quick Export & Copy Bar

    private var quickReportActionBar: some View {
        let pendingIds = filteredOrders.filter { !$0.distanceComplaintResolved }.map { $0.id }
        return VStack(spacing: 8) {
            Button {
                copyFullReport()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "doc.on.clipboard.fill")
                    Text("Copy báo cáo gửi cấp trên (\(filteredOrders.count) đơn)")
                        .font(.subheadline.weight(.bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(BHXTheme.captureOrbGradient(for: store.settings.visualVibe))
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(filteredOrders.isEmpty)
            .opacity(filteredOrders.isEmpty ? 0.5 : 1)

            HStack(spacing: 8) {
                Button {
                    copyInvoiceCodes()
                } label: {
                    Label("Copy DS OV", systemImage: "doc.on.doc")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .foregroundColor(BHXTheme.neonCyan)
                .bhxModernCard(cornerRadius: 10)
                .disabled(filteredOrders.isEmpty)

                Button {
                    copyDeliveryCodes()
                } label: {
                    Label("Copy DS ĐGH", systemImage: "shippingbox")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .foregroundColor(BHXTheme.neonViolet)
                .bhxModernCard(cornerRadius: 10)
                .disabled(filteredOrders.isEmpty)

                if !pendingIds.isEmpty {
                    Button {
                        BHXHaptic.success()
                        store.markDistanceComplaintsResolved(orderIds: pendingIds, resolved: true)
                    } label: {
                        Label("Đã gửi hết", systemImage: "checkmark.seal.fill")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(BHXTheme.neonEmerald)
                    .bhxModernCard(cornerRadius: 10)
                }
            }
        }
    }

    // MARK: - Order Complaint Row Card

    private func complaintRowCard(order: Order, index: Int) -> some View {
        let custName = resolveCustomerName(for: order)
        let statusTint: Color = order.distanceComplaintResolved ? BHXTheme.neonEmerald : BHXTheme.neonAmber

        return VStack(alignment: .leading, spacing: 9) {
            // Dòng 1: STT + Tên khách hàng + Trạng thái
            HStack(alignment: .center, spacing: 8) {
                Text("#\(index)")
                    .font(.caption2.weight(.heavy))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(statusTint.opacity(0.18))
                    .foregroundColor(statusTint)
                    .clipShape(Capsule())

                NavigationLink {
                    OrderDetailView(orderId: order.id)
                } label: {
                    Text(custName)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)

                Spacer()

                Text(order.distanceComplaintResolved ? "Đã gửi" : "Chờ phản ánh")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(statusTint.opacity(0.18))
                    .foregroundColor(statusTint)
                    .clipShape(Capsule())
            }

            // Dòng 2: Mã OV (copy 1 chạm)
            codeCopyRow(
                label: "Mã OV",
                value: order.invoiceCode.isEmpty ? "Chưa có mã OV" : order.invoiceCode,
                canCopy: !order.invoiceCode.isEmpty,
                accent: BHXTheme.neonCyan
            )

            // Dòng 3: Mã giao hàng ĐGH (copy 1 chạm)
            codeCopyRow(
                label: "Mã ĐGH",
                value: order.deliveryCode.isEmpty ? "Chưa có mã ĐGH" : order.deliveryCode,
                canCopy: !order.deliveryCode.isEmpty,
                accent: BHXTheme.neonViolet
            )

            // Dòng 4: Chi tiết chênh lệch km + ngày giao
            HStack(spacing: 8) {
                if let sys = order.systemDistanceKm, let act = order.actualDistanceKm {
                    let gap = act - sys
                    let gapText = gap > 0 ? String(format: " (+%.1fkm)", gap) : ""
                    HStack(spacing: 4) {
                        Image(systemName: "road.lanes")
                        Text(String(format: "App %.1fkm → Thực tế %.1fkm%@", sys, act, gapText))
                    }
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(BHXTheme.neonAmber.opacity(0.16))
                    .foregroundColor(BHXTheme.neonAmber)
                    .clipShape(Capsule())
                } else {
                    Text("Bấm vào đơn để nhập số km")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Text(order.deliveryTime.shortDateTimeVN)
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.secondary)
            }

            if !order.distanceComplaintNote.isEmpty {
                Text("Ghi chú: \(order.distanceComplaintNote)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            Divider().opacity(0.4)

            // Dòng 5: Nút mở đơn / Đánh dấu đã gửi / Bỏ phản ánh
            HStack(spacing: 8) {
                NavigationLink {
                    OrderDetailView(orderId: order.id)
                } label: {
                    Label("Chi tiết", systemImage: "doc.text.magnifyingglass")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.08))
                        .foregroundColor(.primary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    BHXHaptic.light()
                    store.markDistanceComplaintsResolved(
                        orderIds: [order.id],
                        resolved: !order.distanceComplaintResolved
                    )
                } label: {
                    Label(
                        order.distanceComplaintResolved ? "Mở lại" : "Đã gửi",
                        systemImage: order.distanceComplaintResolved ? "arrow.uturn.backward" : "checkmark.circle.fill"
                    )
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(order.distanceComplaintResolved ? Color.orange.opacity(0.16) : BHXTheme.neonEmerald.opacity(0.18))
                    .foregroundColor(order.distanceComplaintResolved ? .orange : BHXTheme.neonEmerald)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    BHXHaptic.light()
                    store.toggleOrderDistanceComplaint(order)
                } label: {
                    Image(systemName: "flag.slash")
                        .font(.caption.weight(.bold))
                        .padding(6)
                        .background(Color.red.opacity(0.14))
                        .foregroundColor(.red)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bỏ khỏi danh sách phản ánh")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
        .bhxModernCard(cornerRadius: 16, accentStrip: statusTint)
    }

    private func codeCopyRow(label: String, value: String, canCopy: Bool, accent: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundColor(.secondary)
                .frame(width: 52, alignment: .leading)

            Text(value)
                .font(.caption.monospaced().weight(.bold))
                .foregroundColor(canCopy ? .primary : .secondary)
                .lineLimit(1)
                .textSelection(.enabled)

            Spacer()

            if canCopy {
                Button {
                    BHXHaptic.light()
                    UIPasteboard.general.string = value
                    store.showToast("Đã copy \(label): \(value)")
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.doc.fill")
                        Text("Copy")
                    }
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(accent.opacity(0.18))
                    .foregroundColor(accent)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "flag.checkered")
                .font(.system(size: 36))
                .foregroundColor(BHXTheme.neonAmber)
            Text("Chưa có đơn phản ánh lệch km")
                .font(.subheadline.weight(.bold))
            Text("Mở bất kỳ đơn hàng nào rồi tích mục \"Phản ánh lệch km cuối tháng\" để tự động gom vào đây.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)

            if selectedMonthKey != "ALL" && !store.distanceComplaintOrders.isEmpty {
                Button {
                    selectedMonthKey = "ALL"
                    statusScope = .all
                } label: {
                    Label("Xem tất cả tháng (\(store.distanceComplaintOrders.count) đơn)", systemImage: "tray.full")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 16)
        .bhxModernCard(cornerRadius: 16)
    }

    // MARK: - Helpers

    private func resolveCustomerName(for order: Order) -> String {
        if let cust = store.customer(forOrder: order) {
            let trimmed = cust.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        let hint = order.customerNameHint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hint.isEmpty { return hint }
        if !order.customerPhoneHint.isEmpty { return order.customerPhoneHint }
        if !order.customerPhoneLast4.isEmpty { return "Khách •••\(order.customerPhoneLast4)" }
        return "Khách lẻ"
    }

    private func copyFullReport() {
        guard !filteredOrders.isEmpty else { return }
        let title = "PHẢN ÁNH ĐƠN LỆCH KM - \(Self.monthDisplayLabel(for: selectedMonthKey).uppercased())"
        var lines: [String] = [title, "Tổng số đơn: \(filteredOrders.count)"]
        if totalMissingKm > 0 {
            lines.append(String(format: "Tổng km lệch thêm: +%.1f km", totalMissingKm))
        }
        lines.append("------------------------")

        for (idx, order) in filteredOrders.enumerated() {
            let cust = resolveCustomerName(for: order)
            let ov = order.invoiceCode.isEmpty ? "(chưa có OV)" : order.invoiceCode
            let dgh = order.deliveryCode.isEmpty ? "(chưa có ĐGH)" : order.deliveryCode
            var kmPart = ""
            if let sys = order.systemDistanceKm, let act = order.actualDistanceKm {
                let gap = act - sys
                kmPart = String(format: " | App %.1fkm -> Thực tế %.1fkm (lệch +%.1fkm)", sys, act, max(0, gap))
            }
            let notePart = order.distanceComplaintNote.isEmpty ? "" : " | Ghi chú: \(order.distanceComplaintNote)"
            lines.append("\(idx + 1). OV: \(ov) | ĐGH: \(dgh) | Khách: \(cust) (\(order.deliveryTime.shortDateVN))\(kmPart)\(notePart)")
        }

        UIPasteboard.general.string = lines.joined(separator: "\n")
        BHXHaptic.success()
        store.showToast("Đã copy báo cáo \(filteredOrders.count) đơn gửi cấp trên!")
    }

    private func copyInvoiceCodes() {
        let codes = filteredOrders.map { $0.invoiceCode.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !codes.isEmpty else {
            store.showToast("Không có mã OV nào để copy")
            return
        }
        UIPasteboard.general.string = codes.joined(separator: "\n")
        BHXHaptic.light()
        store.showToast("Đã copy \(codes.count) mã OV!")
    }

    private func copyDeliveryCodes() {
        let codes = filteredOrders.map { $0.deliveryCode.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !codes.isEmpty else {
            store.showToast("Không có mã ĐGH nào để copy")
            return
        }
        UIPasteboard.general.string = codes.joined(separator: "\n")
        BHXHaptic.light()
        store.showToast("Đã copy \(codes.count) mã giao hàng (ĐGH)!")
    }
}
