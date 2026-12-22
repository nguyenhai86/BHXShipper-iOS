import SwiftUI
import UIKit

/// Bảng màu & phong cách BHX Shipper V6.0 (tối ưu độ rõ nét ngoài trời nắng & Dark Mode)
enum BHXTheme {
    static let emerald = Color(red: 0.0, green: 0.55, blue: 0.30)
    static let deepEmerald = Color(red: 0.0, green: 0.38, blue: 0.22)
    static let mintHighlight = Color(red: 0.16, green: 0.72, blue: 0.44)
    static let warmAmber = Color(red: 0.95, green: 0.47, blue: 0.08)
    static let deepAmber = Color(red: 0.80, green: 0.28, blue: 0.08)
    static let royalBlue = Color(red: 0.12, green: 0.44, blue: 0.88)
    static let deepIndigo = Color(red: 0.18, green: 0.24, blue: 0.62)

    static let emeraldGradient = LinearGradient(
        colors: [emerald, deepEmerald],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let amberGradient = LinearGradient(
        colors: [warmAmber, deepAmber],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cockpitGradient = LinearGradient(
        colors: [Color(red: 0.06, green: 0.48, blue: 0.34), Color(red: 0.04, green: 0.30, blue: 0.36)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let captureOrbGradient = LinearGradient(
        colors: [mintHighlight, emerald, deepEmerald],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static var shiftGreeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "Chào buổi sáng"
        case 11..<14: return "Ca trưa thuận lợi"
        case 14..<18: return "Chào buổi chiều"
        default: return "Ca tối cẩn thận nhé"
        }
    }

    static var shiftIconName: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "sunrise.fill"
        case 11..<17: return "sun.max.fill"
        case 17..<19: return "sunset.fill"
        default: return "moon.stars.fill"
        }
    }
}

/// Phản hồi rung xúc giác nhẹ nhàng cho thao tác 1 tay
enum BHXHaptic {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

/// Khung thẻ hiện đại có viền mảnh + dải màu chỉ thị trạng thái tùy chọn bên trái
struct BHXModernCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    var accentStripColor: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(Color(.secondarySystemGroupedBackground))
            .overlay(alignment: .leading) {
                if let strip = accentStripColor {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(strip)
                        .frame(width: 4)
                        .padding(.vertical, 10)
                        .padding(.leading, 3)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
}

extension View {
    func bhxModernCard(cornerRadius: CGFloat = 16, accentStrip: Color? = nil) -> some View {
        modifier(BHXModernCardModifier(cornerRadius: cornerRadius, accentStripColor: accentStrip))
    }
}

// MARK: - Thanh điều hướng nổi kiểu kính mờ (Floating Glass Dock) + Nút Chụp AI

struct BHXDockTabItem: Identifiable {
    let tag: Int
    let title: String
    let icon: String
    let badgeCount: Int

    var id: Int { tag }
}

struct FloatingGlassDock: View {
    @Binding var selectedTab: Int
    let items: [BHXDockTabItem]
    let onCaptureTap: () -> Void

    @Namespace private var tabHighlightNS

    var body: some View {
        HStack(spacing: 10) {
            // Cụm 5 tab nằm trong thanh kính mờ nổi bo tròn
            HStack(spacing: 2) {
                ForEach(items) { item in
                    let isSelected = (selectedTab == item.tag)
                    Button {
                        if selectedTab != item.tag {
                            BHXHaptic.light()
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                                selectedTab = item.tag
                            }
                        }
                    } label: {
                        VStack(spacing: 2.5) {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 17, weight: isSelected ? .bold : .medium))
                                    .frame(height: 20)

                                if item.badgeCount > 0 {
                                    Text(item.badgeCount > 99 ? "99+" : "\(item.badgeCount)")
                                        .font(.system(size: 9, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.red)
                                        .clipShape(Capsule())
                                        .offset(x: 9, y: -5)
                                }
                            }

                            Text(item.title)
                                .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundColor(isSelected ? BHXTheme.emerald : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(BHXTheme.emerald.opacity(0.14))
                                    .matchedGeometryEffect(id: "ACTIVE_DOCK_PILL", in: tabHighlightNS)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.primary.opacity(0.10), lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: Color.black.opacity(0.14), radius: 14, x: 0, y: 6)

            // Nút Chụp Hóa Đơn AI tách riêng tinh tế cùng hàng, dễ bấm 1 ngón cái
            Button {
                BHXHaptic.medium()
                onCaptureTap()
            } label: {
                ZStack {
                    Circle()
                        .fill(BHXTheme.captureOrbGradient)
                        .frame(width: 54, height: 54)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.32), lineWidth: 1.2)
                        )
                        .shadow(color: BHXTheme.emerald.opacity(0.42), radius: 10, x: 0, y: 5)

                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Chụp hóa đơn mới")
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}
