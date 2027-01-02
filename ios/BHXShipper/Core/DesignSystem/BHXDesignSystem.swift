import SwiftUI
import UIKit

// MARK: - Environment Key cho giao diện TIDE Minimalist

private struct BHXVisualVibeKey: EnvironmentKey {
    static let defaultValue: VisualVibeOption = .aurora
}

private struct BHXLiteModeKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var bhxVisualVibe: VisualVibeOption {
        get { self[BHXVisualVibeKey.self] }
        set { self[BHXVisualVibeKey.self] = newValue }
    }

    var bhxLiteMode: Bool {
        get { self[BHXLiteModeKey.self] }
        set { self[BHXLiteModeKey.self] = newValue }
    }
}

/// Bảng màu & phong cách tối giản TIDE (êm dịu, kính mờ, thoáng, không viền neon chói)
enum BHXTheme {
    // Tông màu cốt lõi TIDE (giữ nguyên tên token để toàn bộ app tự động hài hòa)
    static let emerald = Color(red: 0.16, green: 0.62, blue: 0.46)
    static let deepEmerald = Color(red: 0.10, green: 0.42, blue: 0.32)
    static let mintHighlight = Color(red: 0.36, green: 0.78, blue: 0.64)
    static let warmAmber = Color(red: 0.92, green: 0.54, blue: 0.36)
    static let deepAmber = Color(red: 0.76, green: 0.34, blue: 0.28)
    static let royalBlue = Color(red: 0.29, green: 0.45, blue: 0.91)
    static let deepIndigo = Color(red: 0.22, green: 0.27, blue: 0.56)

    // Tông màu nhấn TIDE (Coral-Peach, Serenity Slate Blue, Sage, Dusk Lavender)
    static let tideCoral = Color(red: 0.95, green: 0.45, blue: 0.52)
    static let tidePeach = Color(red: 0.98, green: 0.62, blue: 0.49)
    static let tideSlate = Color(red: 0.32, green: 0.49, blue: 0.92)

    // Token tương thích ngược toàn app — đã tinh chỉnh về dải màu êm dịu của TIDE
    static let neonCyan = Color(red: 0.32, green: 0.53, blue: 0.92)
    static let neonEmerald = Color(red: 0.20, green: 0.68, blue: 0.52)
    static let neonViolet = Color(red: 0.49, green: 0.45, blue: 0.88)
    static let neonPink = Color(red: 0.94, green: 0.45, blue: 0.54)
    static let neonAmber = Color(red: 0.91, green: 0.56, blue: 0.34)

    static let emeraldGradient = LinearGradient(
        colors: [
            Color(red: 0.25, green: 0.43, blue: 0.78),
            Color(red: 0.24, green: 0.55, blue: 0.64),
            Color(red: 0.19, green: 0.60, blue: 0.49)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let amberGradient = LinearGradient(
        colors: [
            Color(red: 0.97, green: 0.62, blue: 0.47),
            Color(red: 0.93, green: 0.45, blue: 0.53),
            Color(red: 0.76, green: 0.37, blue: 0.56)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cockpitGradient = LinearGradient(
        colors: [
            Color(red: 0.31, green: 0.48, blue: 0.86),
            Color(red: 0.26, green: 0.58, blue: 0.70)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let captureOrbGradient = LinearGradient(
        colors: [tidePeach, tideCoral],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func accentColor(for vibe: VisualVibeOption) -> Color {
        switch vibe {
        case .aurora: return tideSlate
        case .cyber: return Color(red: 0.47, green: 0.63, blue: 0.98)
        case .hyper: return tidePeach
        }
    }

    static func titleGradient(for vibe: VisualVibeOption) -> LinearGradient {
        switch vibe {
        case .aurora:
            return LinearGradient(
                colors: [Color(red: 0.12, green: 0.15, blue: 0.24), Color(red: 0.25, green: 0.31, blue: 0.46)],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .cyber:
            return LinearGradient(
                colors: [Color.white, Color(red: 0.78, green: 0.85, blue: 0.98)],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .hyper:
            return LinearGradient(
                colors: [Color(red: 1.0, green: 0.94, blue: 0.92), Color(red: 0.99, green: 0.74, blue: 0.67)],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    static func holoBorderColors(for vibe: VisualVibeOption) -> [Color] {
        switch vibe {
        case .aurora:
            return [Color.white.opacity(0.85), Color.black.opacity(0.06)]
        case .cyber:
            return [Color.white.opacity(0.16), Color.white.opacity(0.04)]
        case .hyper:
            return [tidePeach.opacity(0.28), Color.white.opacity(0.06)]
        }
    }

    static func heroGradient(for vibe: VisualVibeOption, pendingCash: Bool) -> LinearGradient {
        if pendingCash {
            switch vibe {
            case .aurora:
                return LinearGradient(
                    colors: [
                        Color(red: 0.97, green: 0.61, blue: 0.47),
                        Color(red: 0.93, green: 0.44, blue: 0.53),
                        Color(red: 0.78, green: 0.40, blue: 0.59)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .cyber:
                return LinearGradient(
                    colors: [
                        Color(red: 0.78, green: 0.42, blue: 0.38),
                        Color(red: 0.65, green: 0.30, blue: 0.44),
                        Color(red: 0.34, green: 0.23, blue: 0.45)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .hyper:
                return LinearGradient(
                    colors: [
                        Color(red: 0.95, green: 0.54, blue: 0.46),
                        Color(red: 0.85, green: 0.36, blue: 0.50),
                        Color(red: 0.48, green: 0.25, blue: 0.46)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        } else {
            switch vibe {
            case .aurora:
                return LinearGradient(
                    colors: [
                        Color(red: 0.31, green: 0.46, blue: 0.82),
                        Color(red: 0.34, green: 0.56, blue: 0.78),
                        Color(red: 0.24, green: 0.63, blue: 0.58)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .cyber:
                return LinearGradient(
                    colors: [
                        Color(red: 0.18, green: 0.27, blue: 0.52),
                        Color(red: 0.20, green: 0.37, blue: 0.56),
                        Color(red: 0.16, green: 0.45, blue: 0.47)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .hyper:
                return LinearGradient(
                    colors: [
                        Color(red: 0.39, green: 0.34, blue: 0.64),
                        Color(red: 0.54, green: 0.41, blue: 0.60),
                        Color(red: 0.76, green: 0.48, blue: 0.54)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    static func captureOrbGradient(for vibe: VisualVibeOption) -> LinearGradient {
        switch vibe {
        case .aurora:
            return LinearGradient(
                colors: [tidePeach, tideCoral],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .cyber:
            return LinearGradient(
                colors: [Color(red: 0.38, green: 0.55, blue: 0.94), Color(red: 0.52, green: 0.46, blue: 0.88)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .hyper:
            return LinearGradient(
                colors: [tidePeach, tideCoral],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    static func dockTabColor(tag: Int, vibe: VisualVibeOption) -> Color {
        accentColor(for: vibe)
    }

    static var shiftGreeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "Buổi sáng"
        case 11..<14: return "Buổi trưa"
        case 14..<18: return "Buổi chiều"
        default: return "Buổi tối"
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

// MARK: - Nền Tĩnh Lặng Phong Cách TIDE (Dịu mắt, tiết kiệm GPU & pin)

struct BHXAuroraBackground: View {
    @Environment(\.bhxVisualVibe) private var envVibe
    @Environment(\.bhxLiteMode) private var liteMode
    var overrideVibe: VisualVibeOption? = nil

    private var vibe: VisualVibeOption {
        overrideVibe ?? envVibe
    }

    private var liteSolidColor: Color {
        switch vibe {
        case .aurora: return Color(red: 0.96, green: 0.97, blue: 0.985)
        case .cyber: return Color(red: 0.06, green: 0.09, blue: 0.15)
        case .hyper: return Color(red: 0.10, green: 0.08, blue: 0.12)
        }
    }

    private var baseColors: [Color] {
        switch vibe {
        case .aurora:
            return [
                Color(red: 0.965, green: 0.972, blue: 0.992),
                Color(red: 0.968, green: 0.962, blue: 0.980),
                Color(red: 0.984, green: 0.964, blue: 0.960)
            ]
        case .cyber:
            return [
                Color(red: 0.06, green: 0.09, blue: 0.16),
                Color(red: 0.08, green: 0.12, blue: 0.21),
                Color(red: 0.10, green: 0.13, blue: 0.22)
            ]
        case .hyper:
            return [
                Color(red: 0.10, green: 0.08, blue: 0.13),
                Color(red: 0.15, green: 0.10, blue: 0.16),
                Color(red: 0.17, green: 0.11, blue: 0.15)
            ]
        }
    }

    private var topMistColor: Color {
        switch vibe {
        case .aurora: return BHXTheme.tidePeach.opacity(0.14)
        case .cyber: return BHXTheme.tideSlate.opacity(0.18)
        case .hyper: return BHXTheme.tideCoral.opacity(0.18)
        }
    }

    private var bottomMistColor: Color {
        switch vibe {
        case .aurora: return BHXTheme.tideSlate.opacity(0.10)
        case .cyber: return BHXTheme.neonViolet.opacity(0.14)
        case .hyper: return BHXTheme.tidePeach.opacity(0.12)
        }
    }

    var body: some View {
        Group {
            if liteMode {
                liteSolidColor
            } else {
                ZStack {
                    LinearGradient(
                        colors: baseColors,
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    RadialGradient(
                        colors: [topMistColor, .clear],
                        center: UnitPoint(x: 0.18, y: 0.06),
                        startRadius: 10,
                        endRadius: 340
                    )

                    RadialGradient(
                        colors: [bottomMistColor, .clear],
                        center: UnitPoint(x: 0.85, y: 0.88),
                        startRadius: 10,
                        endRadius: 320
                    )
                }
                .drawingGroup(opaque: true)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Viền kính mảnh nhẹ (thay thế viền Hologram neon cũ)
struct BHXHoloBorderModifier: ViewModifier {
    @Environment(\.bhxVisualVibe) private var vibe
    var cornerRadius: CGFloat = 22
    var lineWidth: CGFloat = 0.8

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        vibe.isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.45),
                        lineWidth: min(1.0, lineWidth)
                    )
            )
    }
}

/// Phản hồi rung xúc giác nhẹ nhàng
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

/// Thẻ tối giản phong cách TIDE (nền mịn, bo tròn mềm, bóng đổ rất êm, không viền chói)
struct BHXModernCardModifier: ViewModifier {
    @Environment(\.bhxVisualVibe) private var vibe
    @Environment(\.bhxLiteMode) private var liteMode
    var cornerRadius: CGFloat = 20
    var accentStripColor: Color? = nil

    private var surfaceColor: Color {
        switch vibe {
        case .aurora: return Color.white.opacity(liteMode ? 1.0 : 0.96)
        case .cyber: return Color(red: 0.11, green: 0.15, blue: 0.24).opacity(liteMode ? 1.0 : 0.90)
        case .hyper: return Color(red: 0.16, green: 0.12, blue: 0.19).opacity(liteMode ? 1.0 : 0.90)
        }
    }

    private var strokeColor: Color {
        vibe.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(shape.fill(surfaceColor))
            .overlay(alignment: .leading) {
                if let strip = accentStripColor {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(strip.opacity(0.85))
                        .frame(width: 3)
                        .padding(.vertical, 12)
                        .padding(.leading, 4)
                }
            }
            .overlay(
                shape.strokeBorder(strokeColor, lineWidth: 0.7)
            )
            .clipShape(shape)
            .shadow(
                color: liteMode ? .clear : (vibe.isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.045)),
                radius: liteMode ? 0 : 12,
                x: 0,
                y: liteMode ? 0 : 4
            )
    }
}

extension View {
    func bhxModernCard(cornerRadius: CGFloat = 20, accentStrip: Color? = nil) -> some View {
        modifier(BHXModernCardModifier(cornerRadius: cornerRadius, accentStripColor: accentStrip))
    }

    func bhxHoloBorder(cornerRadius: CGFloat = 22, lineWidth: CGFloat = 0.8) -> some View {
        modifier(BHXHoloBorderModifier(cornerRadius: cornerRadius, lineWidth: lineWidth))
    }

    func bhxAuroraScreen() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(BHXAuroraBackground())
    }
}

// MARK: - Thanh điều hướng nổi Liquid Glass phong cách TIDE + Nút Chụp tối giản

struct BHXDockTabItem: Identifiable {
    let tag: Int
    let title: String
    let icon: String
    let badgeCount: Int

    var id: Int { tag }
}

struct FloatingGlassDock: View {
    @Environment(\.bhxVisualVibe) private var vibe
    @Environment(\.bhxLiteMode) private var liteMode
    @Binding var selectedTab: Int
    let items: [BHXDockTabItem]
    let onCaptureTap: () -> Void

    @Namespace private var tabHighlightNS

    private var dockFill: Color {
        if liteMode {
            switch vibe {
            case .aurora: return Color.white
            case .cyber: return Color(red: 0.10, green: 0.14, blue: 0.22)
            case .hyper: return Color(red: 0.15, green: 0.11, blue: 0.18)
            }
        }
        switch vibe {
        case .aurora: return Color.white.opacity(0.76)
        case .cyber: return Color(red: 0.10, green: 0.14, blue: 0.23).opacity(0.78)
        case .hyper: return Color(red: 0.15, green: 0.11, blue: 0.19).opacity(0.78)
        }
    }

    var body: some View {
        let dockShape = Capsule()
        let activeColor = BHXTheme.accentColor(for: vibe)

        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(items) { item in
                    let isSelected = (selectedTab == item.tag)
                    Button {
                        if selectedTab != item.tag {
                            BHXHaptic.light()
                            if liteMode {
                                selectedTab = item.tag
                            } else {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    selectedTab = item.tag
                                }
                            }
                        }
                    } label: {
                        VStack(spacing: 2.5) {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
                                    .frame(height: 20)

                                if item.badgeCount > 0 {
                                    Text(item.badgeCount > 99 ? "99+" : "\(item.badgeCount)")
                                        .font(.system(size: 9, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 4.5)
                                        .padding(.vertical, 1)
                                        .background(BHXTheme.tideCoral)
                                        .clipShape(Capsule())
                                        .offset(x: 9, y: -5)
                                }
                            }

                            Text(item.title)
                                .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundColor(isSelected ? activeColor : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(activeColor.opacity(vibe.isDark ? 0.18 : 0.11))
                                    .matchedGeometryEffect(id: "ACTIVE_DOCK_PILL", in: tabHighlightNS)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background {
                if liteMode {
                    dockShape.fill(dockFill)
                } else {
                    ZStack {
                        dockShape.fill(.ultraThinMaterial)
                        dockShape.fill(dockFill)
                    }
                }
            }
            .overlay(
                dockShape.strokeBorder(
                    vibe.isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.85),
                    lineWidth: 0.9
                )
            )
            .clipShape(dockShape)
            .shadow(
                color: liteMode ? .clear : (vibe.isDark ? Color.black.opacity(0.36) : Color.black.opacity(0.09)),
                radius: liteMode ? 0 : 18,
                x: 0,
                y: liteMode ? 0 : 6
            )

            // Nút chụp tối giản phong cách vòng tròn TIDE
            Button {
                BHXHaptic.medium()
                onCaptureTap()
            } label: {
                ZStack {
                    Circle()
                        .fill(BHXTheme.captureOrbGradient(for: vibe))
                        .frame(width: 54, height: 54)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.2)
                        )
                        .shadow(
                            color: liteMode ? .clear : BHXTheme.tideCoral.opacity(vibe.isDark ? 0.34 : 0.28),
                            radius: liteMode ? 0 : 12,
                            x: 0,
                            y: liteMode ? 0 : 5
                        )

                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Chụp hóa đơn")
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }
}
