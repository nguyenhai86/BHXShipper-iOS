import WidgetKit
import SwiftUI

struct BHXWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: BHXWidgetSnapshot
}

struct BHXWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BHXWidgetEntry {
        BHXWidgetEntry(date: Date(), snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (BHXWidgetEntry) -> Void) {
        let snap = context.isPreview ? BHXWidgetSnapshot.preview : BHXWidgetDataStore.load()
        completion(BHXWidgetEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BHXWidgetEntry>) -> Void) {
        let now = Date()
        let snap = BHXWidgetDataStore.load()
        let entry = BHXWidgetEntry(date: now, snapshot: snap)
        // Tự làm mới lại sau 30 phút (và App chính luôn gọi reloadAllTimelines ngay khi có thay đổi)
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

@main
struct BHXShipperWidget: Widget {
    let kind: String = "BHXShipperWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BHXWidgetProvider()) { entry in
            BHXWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("BHX Shipper")
        .description("Theo dõi tiền cần nộp, khách chưa trả tiền và hẹn/nợ hàng ngay trên màn hình.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryRectangular,
            .accessoryCircular
        ])
    }
}

private struct BHXWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BHXWidgetEntry

    private var snap: BHXWidgetSnapshot { entry.snapshot }

    var body: some View {
        switch family {
        case .systemSmall:
            smallWidgetView
                .widgetURL(WidgetDeepLink.dashboard.url)
                .bhxWidgetBackground { smallGradientBackground }
        case .systemMedium:
            mediumWidgetView
                .widgetURL(WidgetDeepLink.dashboard.url)
                .bhxWidgetBackground { Color(.systemBackground) }
        case .systemLarge:
            largeWidgetView
                .widgetURL(WidgetDeepLink.dashboard.url)
                .bhxWidgetBackground { Color(.systemBackground) }
        case .accessoryRectangular:
            lockScreenRectangularView
                .widgetURL(WidgetDeepLink.dashboard.url)
                .bhxWidgetBackground(isAccessory: true) { Color.clear }
        case .accessoryCircular:
            lockScreenCircularView
                .widgetURL(WidgetDeepLink.dashboard.url)
                .bhxWidgetBackground(isAccessory: true) { Color.clear }
        @unknown default:
            smallWidgetView
                .widgetURL(WidgetDeepLink.dashboard.url)
                .bhxWidgetBackground { smallGradientBackground }
        }
    }

    // MARK: - 1. SMALL WIDGET (2x2)

    private var smallGradientBackground: some View {
        LinearGradient(
            colors: snap.cashHoldingToday > 0
                ? [Color.orange, Color(red: 0.85, green: 0.35, blue: 0.12)]
                : [Color(red: 0.0, green: 0.56, blue: 0.31), Color(red: 0.0, green: 0.40, blue: 0.22)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var smallWidgetView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: snap.cashHoldingToday > 0 ? "banknote.fill" : "checkmark.seal.fill")
                    .font(.caption.weight(.bold))
                Text(snap.cashHoldingToday > 0 ? "Cần nộp" : "Đã nộp đủ")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("\(snap.pendingDayOrderCount)")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.22))
                    .clipShape(Capsule())
            }
            .foregroundColor(.white.opacity(0.95))

            Spacer(minLength: 0)

            Text(BHXWidgetDataStore.formatCompactVND(snap.cashHoldingToday))
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .minimumScaleFactor(0.65)
                .lineLimit(1)

            if snap.cashHoldingAll > snap.cashHoldingToday {
                Text("Tổng: \(BHXWidgetDataStore.formatCompactVND(snap.cashHoldingAll))")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(1)
            } else {
                Text("\(snap.totalDayOrderCount) đơn hôm nay")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                smallPill(
                    icon: "bell.badge.fill",
                    count: snap.unpaidDebtCount,
                    activeBg: Color.red.opacity(0.92)
                )
                smallPill(
                    icon: "shippingbox.fill",
                    count: snap.openPromiseCount,
                    activeBg: Color.purple.opacity(0.92)
                )
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func smallPill(icon: String, count: Int, activeBg: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
            Text("\(count)")
                .font(.caption2.weight(.bold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(count > 0 ? activeBg : Color.white.opacity(0.18))
        .clipShape(Capsule())
    }

    // MARK: - 2. MEDIUM WIDGET (4x2 — Khuyên dùng nhất)

    private var mediumWidgetView: some View {
        HStack(spacing: 10) {
            // Cột trái: Tiền cần nộp + nút Chụp đơn
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: snap.cashHoldingToday > 0 ? "banknote.fill" : "checkmark.seal.fill")
                        .font(.caption2.weight(.bold))
                    Text(snap.cashHoldingToday > 0 ? "Cần nộp" : "Đã nộp đủ")
                        .font(.caption2.weight(.bold))
                        .lineLimit(1)
                }
                .foregroundColor(.white.opacity(0.92))

                Text(BHXWidgetDataStore.formatCompactVND(snap.cashHoldingToday))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)

                Text("\(snap.pendingDayOrderCount)/\(snap.totalDayOrderCount) đơn")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(1)

                Spacer(minLength: 2)

                Link(destination: WidgetDeepLink.capture.url) {
                    HStack(spacing: 4) {
                        Image(systemName: "camera.fill")
                            .font(.caption2.weight(.bold))
                        Text("Chụp đơn")
                            .font(.caption2.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color.white)
                    .foregroundColor(snap.cashHoldingToday > 0 ? .orange : Color(red: 0.0, green: 0.50, blue: 0.28))
                    .cornerRadius(8)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(smallGradientBackground)
            .cornerRadius(14)

            // Cột phải: Khách chưa trả tiền + Hẹn/Nợ hàng
            VStack(spacing: 8) {
                Link(destination: WidgetDeepLink.debts.url) {
                    HStack(spacing: 8) {
                        ZStack {
                            (snap.unpaidDebtCount > 0 ? Color.red : Color.green).opacity(0.15)
                            Image(systemName: snap.unpaidDebtCount > 0 ? "bell.badge.fill" : "checkmark.circle.fill")
                                .font(.caption.weight(.bold))
                                .foregroundColor(snap.unpaidDebtCount > 0 ? .red : .green)
                        }
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(snap.unpaidDebtCount > 0 ? "Nợ tiền (\(snap.unpaidDebtCount))" : "Nợ tiền")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(snap.unpaidDebtCount > 0 ? .red : .primary)
                                    .lineLimit(1)
                                if snap.olderDebtCount > 0 {
                                    Text("\(snap.olderDebtCount) cũ")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.orange.opacity(0.2))
                                        .foregroundColor(.orange)
                                        .clipShape(Capsule())
                                }
                            }
                            Text(snap.unpaidDebtCount > 0 ? BHXWidgetDataStore.formatVND(snap.totalOwedAmount) : "Đã thu đủ")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(snap.unpaidDebtCount > 0 ? Color.red.opacity(0.08) : Color(.secondarySystemBackground))
                    .cornerRadius(12)
                }

                Link(destination: WidgetDeepLink.promises.url) {
                    HStack(spacing: 8) {
                        ZStack {
                            (snap.openPromiseCount > 0 ? Color.purple : Color.indigo).opacity(0.15)
                            Image(systemName: snap.owedItemCount > 0 ? "shippingbox.fill" : "megaphone.fill")
                                .font(.caption.weight(.bold))
                                .foregroundColor(snap.owedItemCount > 0 ? .purple : .indigo)
                        }
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 1) {
                            Text(snap.openPromiseCount > 0 ? "Hẹn / Nợ (\(snap.openPromiseCount))" : "Hẹn / Nợ hàng")
                                .font(.caption.weight(.bold))
                                .foregroundColor(snap.openPromiseCount > 0 ? .purple : .primary)
                                .lineLimit(1)

                            if let first = snap.topPromises.first {
                                let label = first.customerName.isEmpty ? first.itemName : "\(first.customerName): \(first.itemName)"
                                Text(label)
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text("Chưa có mục nào")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(snap.openPromiseCount > 0 ? Color.purple.opacity(0.08) : Color(.secondarySystemBackground))
                    .cornerRadius(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 3. LARGE WIDGET (4x4 — Chi tiết danh sách)

    private var largeWidgetView: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Tiền cần nộp + Đã nộp + Nút Chụp
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: snap.cashHoldingToday > 0 ? "banknote.fill" : "checkmark.seal.fill")
                            .font(.caption.weight(.bold))
                        Text(snap.cashHoldingToday > 0 ? "Cần nộp (\(snap.pendingDayOrderCount) đơn)" : "Đã nộp đủ hôm nay")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundColor(.white.opacity(0.92))

                    Text(BHXWidgetDataStore.formatVND(snap.cashHoldingToday))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)

                    Text("Đã nộp: \(BHXWidgetDataStore.formatCompactVND(snap.handedOverToday)) • \(snap.totalDayOrderCount) đơn")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.white.opacity(0.86))
                }

                Spacer(minLength: 4)

                Link(destination: WidgetDeepLink.capture.url) {
                    VStack(spacing: 3) {
                        Image(systemName: "camera.fill")
                            .font(.subheadline.weight(.bold))
                        Text("Chụp")
                            .font(.caption2.weight(.bold))
                    }
                    .frame(width: 58, height: 54)
                    .background(Color.white)
                    .foregroundColor(snap.cashHoldingToday > 0 ? .orange : Color(red: 0.0, green: 0.50, blue: 0.28))
                    .cornerRadius(12)
                }
            }
            .padding(12)
            .background(smallGradientBackground)
            .cornerRadius(14)

            // Danh sách Khách chưa trả tiền
            Link(destination: WidgetDeepLink.debts.url) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "bell.badge.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(snap.unpaidDebtCount > 0 ? .red : .green)
                        Text("Khách chưa trả (\(snap.unpaidDebtCount))")
                            .font(.caption.weight(.bold))
                            .foregroundColor(snap.unpaidDebtCount > 0 ? .red : .secondary)
                        Spacer()
                        if snap.unpaidDebtCount > 0 {
                            Text(BHXWidgetDataStore.formatVND(snap.totalOwedAmount))
                                .font(.caption.weight(.bold))
                                .foregroundColor(.red)
                        }
                    }

                    if snap.topDebts.isEmpty {
                        Text("Không có khách nợ tiền")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(snap.topDebts.prefix(3)) { item in
                            HStack(spacing: 6) {
                                Text(item.customerName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                if item.isOlder {
                                    Text(item.dateLabel)
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.orange.opacity(0.18))
                                        .foregroundColor(.orange)
                                        .clipShape(Capsule())
                                }
                                Spacer(minLength: 4)
                                Text(BHXWidgetDataStore.formatCompactVND(item.amount))
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.red)
                            }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(snap.unpaidDebtCount > 0 ? Color.red.opacity(0.07) : Color(.secondarySystemBackground))
                .cornerRadius(12)
            }

            // Danh sách Hẹn / Nợ hàng
            Link(destination: WidgetDeepLink.promises.url) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "shippingbox.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(snap.openPromiseCount > 0 ? .purple : .secondary)
                        Text("Hẹn & Nợ hàng (\(snap.openPromiseCount))")
                            .font(.caption.weight(.bold))
                            .foregroundColor(snap.openPromiseCount > 0 ? .purple : .secondary)
                        Spacer()
                    }

                    if snap.topPromises.isEmpty {
                        Text("Chưa có mục hẹn / nợ hàng")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(snap.topPromises.prefix(3)) { item in
                            HStack(spacing: 6) {
                                Image(systemName: item.isOwedItem ? "shippingbox.fill" : "megaphone.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(item.isOwedItem ? .purple : .indigo)
                                Text(item.customerName.isEmpty ? item.itemName : "\(item.customerName): \(item.itemName)")
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if let due = item.dueDateLabel, !due.isEmpty {
                                    Text(due)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(.orange)
                                }
                            }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(snap.openPromiseCount > 0 ? Color.purple.opacity(0.07) : Color(.secondarySystemBackground))
                .cornerRadius(12)
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - 4. LOCK SCREEN WIDGETS (iOS 16+)

    private var lockScreenRectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: snap.cashHoldingToday > 0 ? "banknote.fill" : "checkmark.seal.fill")
                    .font(.caption2)
                Text(snap.cashHoldingToday > 0
                     ? "Nộp: \(BHXWidgetDataStore.formatCompactVND(snap.cashHoldingToday)) (\(snap.pendingDayOrderCount))"
                     : "BHX: Đã nộp đủ")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }

            Text(snap.unpaidDebtCount > 0
                 ? "Nợ tiền: \(snap.unpaidDebtCount) đơn • \(BHXWidgetDataStore.formatCompactVND(snap.totalOwedAmount))"
                 : "Nợ tiền: 0 đơn")
                .font(.caption2)
                .lineLimit(1)

            if let first = snap.topPromises.first {
                let prefix = first.customerName.isEmpty ? "" : "\(first.customerName) - "
                Text("Hẹn/Nợ: \(prefix)\(first.itemName)")
                    .font(.caption2)
                    .lineLimit(1)
            } else {
                Text("Hẹn/Nợ hàng: 0")
                    .font(.caption2)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lockScreenCircularView: some View {
        ZStack {
            if #available(iOS 16.0, *) {
                AccessoryWidgetBackground()
            }
            VStack(spacing: 1) {
                Image(systemName: snap.totalAlertCount > 0 ? "bell.badge.fill" : "checkmark.seal.fill")
                    .font(.caption.weight(.bold))
                Text(snap.totalAlertCount > 0 ? "\(snap.totalAlertCount)" : "\(snap.pendingDayOrderCount)")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func bhxWidgetBackground<BG: View>(isAccessory: Bool = false, @ViewBuilder _ bg: () -> BG) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) {
                bg()
            }
        } else if isAccessory {
            self.background(bg())
        } else {
            self
                .padding(12)
                .background(bg())
        }
    }
}
