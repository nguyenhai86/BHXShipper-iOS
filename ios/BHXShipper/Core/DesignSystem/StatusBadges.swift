import SwiftUI

struct OrderStatusBadge: View {
    let status: OrderStatus

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: status.iconName)
                .font(.caption2)
            Text(status.displayName)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(status.color.opacity(0.11))
        .foregroundColor(status.color)
        .clipShape(Capsule())
    }
}

struct PaymentBadge: View {
    let method: PaymentMethod

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: method.iconName)
                .font(.caption2)
            Text(method.shortLabel)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(color.opacity(0.11))
        .foregroundColor(color)
        .clipShape(Capsule())
    }

    private var color: Color {
        switch method {
        case .cash: return BHXTheme.emerald
        case .bankTransferStore: return BHXTheme.tideSlate
        case .bankTransferShipper: return BHXTheme.neonViolet
        }
    }
}

/// Chỉ dùng trong màn hình Cài đặt (Cloud)
struct SyncStatusBadge: View {
    let status: SyncStatus

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: status.iconName)
                .font(.caption2)
            Text(status.displayName)
                .font(.caption2)
        }
        .foregroundColor(status.color)
    }
}

struct CustomerSeverityBadge: View {
    let severity: CustomerSeverity

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: severity.iconName)
                .font(.caption2)
            Text(severity.shortName)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(severity.color.opacity(0.12))
        .foregroundColor(severity.color)
        .clipShape(Capsule())
    }
}

/// Nút tròn icon tối giản dùng chung toàn app (Gọi / Zalo / Maps / Copy / Xoay / Lưu...)
struct CircleIconButton: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = 34
    var accessibilityLabel: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
                .background(tint.opacity(0.11))
                .foregroundColor(tint)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel.isEmpty ? systemName : accessibilityLabel)
    }
}

/// Khung cảnh báo khách hàng tối giản
struct CustomerWarningBanner: View {
    let customer: Customer

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: customer.severity.iconName)
                    .foregroundColor(customer.severity.color)
                Text(customer.name.isEmpty ? "Khách hàng" : customer.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(customer.severity.color)
                    .lineLimit(1)
                Spacer()
                CustomerSeverityBadge(severity: customer.severity)
            }

            if !customer.aiWarningSummary.isEmpty {
                Text(customer.aiWarningSummary)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.primary)
            }

            if !customer.note.isEmpty && customer.note != customer.aiWarningSummary {
                Text(customer.note)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            if !customer.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(customer.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(customer.severity.color.opacity(0.12))
                                .foregroundColor(customer.severity.color)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(customer.severity.color.opacity(0.07))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(customer.severity.color.opacity(0.24), lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
