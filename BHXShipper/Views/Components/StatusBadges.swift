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
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(status.color.opacity(0.14))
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
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.14))
        .foregroundColor(color)
        .clipShape(Capsule())
    }

    private var color: Color {
        switch method {
        case .cash: return .green
        case .bankTransferStore: return .blue
        case .bankTransferShipper: return .purple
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
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(severity.color.opacity(0.15))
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
                .background(tint.opacity(0.14))
                .foregroundColor(tint)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel.isEmpty ? systemName : accessibilityLabel)
    }
}

/// Khung cảnh báo khách hàng (gọn, nổi bật màu Đỏ / Cam / Xanh)
struct CustomerWarningBanner: View {
    let customer: Customer

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: customer.severity.iconName)
                    .foregroundColor(customer.severity.color)
                Text(customer.name.isEmpty ? "Khách hàng" : customer.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(customer.severity.color)
                    .lineLimit(1)
                Spacer()
                CustomerSeverityBadge(severity: customer.severity)
            }

            if !customer.aiWarningSummary.isEmpty {
                Text(customer.aiWarningSummary)
                    .font(.caption.weight(.semibold))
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
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(customer.severity.color.opacity(0.16))
                                .foregroundColor(customer.severity.color)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(customer.severity.color.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(customer.severity.color.opacity(0.38), lineWidth: 1)
        )
        .cornerRadius(12)
    }
}
