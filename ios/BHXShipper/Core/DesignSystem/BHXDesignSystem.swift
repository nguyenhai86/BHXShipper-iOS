import SwiftUI
import UIKit

// MARK: - Environment Key cho Giao diện Hyper-Aurora V8

private struct BHXVisualVibeKey: EnvironmentKey {
    static let defaultValue: VisualVibeOption = .cyber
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

/// Bảng màu & phong cách BHX Shipper V8.0 Hyper-Aurora (Cyber Ảo Ma · Hyper Neon · Pha Lê Sáng)
enum BHXTheme {
    // Màu nền tảng tương thích ngược toàn app
    static let emerald = Color(red: 0.05, green: 0.72, blue: 0.45)
    static let deepEmerald = Color(red: 0.01, green: 0.44, blue: 0.30)
    static let mintHighlight = Color(red: 0.14, green: 0.92, blue: 0.64)
    static let warmAmber = Color(red: 0.98, green: 0.52, blue: 0.12)
    static let deepAmber = Color(red: 0.84, green: 0.28, blue: 0.10)
    static let royalBlue = Color(red: 0.14, green: 0.52, blue: 0.98)
    static let deepIndigo = Color(red: 0.24, green: 0.22, blue: 0.72)

    // Bảng màu Neon Hyper-Aurora V8
    static let neonCyan = Color(red: 0.08, green: 0.86, blue: 0.98)
    static let neonEmerald = Color(red: 0.06, green: 0.92, blue: 0.60)
    static let neonViolet = Color(red: 0.58, green: 0.36, blue: 1.00)
    static let neonPink = Color(red: 0.98, green: 0.28, blue: 0.68)
    static let neonAmber = Color(red: 1.00, green: 0.68, blue: 0.16)

    static let emeraldGradient = LinearGradient(
        colors: [
            Color(red: 0.04, green: 0.68, blue: 0.46),
            Color(red: 0.04, green: 0.44, blue: 0.56),
            Color(red: 0.12, green: 0.24, blue: 0.56)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let amberGradient = LinearGradient(
        colors: [
            Color(red: 0.98, green: 0.50, blue: 0.12),
            Color(red: 0.88, green: 0.24, blue: 0.28),
            Color(red: 0.54, green: 0.14, blue: 0.46)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cockpitGradient = LinearGradient(
        colors: [
            Color(red: 0.05, green: 0.58, blue: 0.48),
            Color(red: 0.06, green: 0.38, blue: 0.62),
            Color(red: 0.22, green: 0.18, blue: 0.58)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let captureOrbGradient = LinearGradient(
        colors: [neonEmerald, neonCyan, royalBlue],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func accentColor(for vibe: VisualVibeOption) -> Color {
        switch vibe {
        case .cyber: return neonCyan
        case .hyper: return neonPink
        case .aurora: return Color(red: 0.0, green: 0.58, blue: 0.36)
        }
    }

    static func titleGradient(for vibe: VisualVibeOption) -> LinearGradient {
        switch vibe {
        case .cyber:
            return LinearGradient(
                colors: [neonEmerald, neonCyan, Color(red: 0.72, green: 0.62, blue: 1.0)],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .hyper:
            return LinearGradient(
                colors: [neonPink, Color(red: 0.82, green: 0.42, blue: 1.0), neonCyan],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .aurora:
            return LinearGradient(
                colors: [deepEmerald, royalBlue, deepIndigo],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    static func holoBorderColors(for vibe: VisualVibeOption) -> [Color] {
        switch vibe {
        case .cyber:
            return [neonEmerald, neonCyan, neonViolet, neonPink, neonCyan, neonEmerald]
        case .hyper:
            return [neonPink, neonViolet, neonCyan, neonAmber, neonPink]
        case .aurora:
            return [emerald, royalBlue, neonViolet, neonCyan, emerald]
        }
    }

    static func heroGradient(for vibe: VisualVibeOption, pendingCash: Bool) -> LinearGradient {
        if pendingCash {
            switch vibe {
            case .cyber:
                return LinearGradient(
                    colors: [
                        Color(red: 0.96, green: 0.46, blue: 0.10),
                        Color(red: 0.86, green: 0.20, blue: 0.32),
                        Color(red: 0.36, green: 0.14, blue: 0.58)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .hyper:
                return LinearGradient(
                    colors: [
                        Color(red: 0.98, green: 0.30, blue: 0.48),
                        Color(red: 0.74, green: 0.16, blue: 0.68),
                        Color(red: 0.26, green: 0.16, blue: 0.64)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .aurora:
                return LinearGradient(
                    colors: [warmAmber, deepAmber, Color(red: 0.76, green: 0.18, blue: 0.26)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        } else {
            switch vibe {
            case .cyber:
                return LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.66, blue: 0.48),
                        Color(red: 0.04, green: 0.48, blue: 0.66),
                        Color(red: 0.18, green: 0.22, blue: 0.62)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .hyper:
                return LinearGradient(
                    colors: [
                        Color(red: 0.44, green: 0.18, blue: 0.84),
                        Color(red: 0.14, green: 0.42, blue: 0.82),
                        Color(red: 0.04, green: 0.64, blue: 0.66)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .aurora:
                return LinearGradient(
                    colors: [Color(red: 0.0, green: 0.58, blue: 0.34), Color(red: 0.04, green: 0.42, blue: 0.54)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    static func captureOrbGradient(for vibe: VisualVibeOption) -> LinearGradient {
        switch vibe {
        case .cyber:
            return LinearGradient(
                colors: [neonEmerald, neonCyan, Color(red: 0.22, green: 0.44, blue: 0.98)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .hyper:
            return LinearGradient(
                colors: [neonPink, neonViolet, neonCyan],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .aurora:
            return LinearGradient(
                colors: [mintHighlight, Color(red: 0.0, green: 0.58, blue: 0.36), royalBlue],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    static func dockTabColor(tag: Int, vibe: VisualVibeOption) -> Color {
        if vibe == .aurora {
            switch tag {
            case 0: return Color(red: 0.0, green: 0.56, blue: 0.34)
            case 1: return royalBlue
            case 2: return Color.purple
            case 3: return Color.teal
            default: return warmAmber
            }
        }
        switch tag {
        case 0: return vibe == .hyper ? neonPink : neonEmerald
        case 1: return neonCyan
        case 2: return neonViolet
        case 3: return neonEmerald
        default: return neonAmber
        }
    }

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

// MARK: - Nền Cực Quang Hyper-Aurora V8 (Siêu nhẹ GPU, 0% hao pin / giật khung hình khi cuộn 120fps)

struct BHXAuroraBackground: View {
    @Environment(\.bhxVisualVibe) private var envVibe
    @Environment(\.bhxLiteMode) private var liteMode
    var overrideVibe: VisualVibeOption? = nil

    private var vibe: VisualVibeOption {
        overrideVibe ?? envVibe
    }

    private var liteSolidColor: Color {
        switch vibe {
        case .cyber: return Color(red: 0.03, green: 0.06, blue: 0.13)
        case .hyper: return Color(red: 0.06, green: 0.03, blue: 0.13)
        case .aurora: return Color(red: 0.94, green: 0.96, blue: 0.99)
        }
    }

    private var baseColors: [Color] {
        switch vibe {
        case .cyber:
            return [
                Color(red: 0.02, green: 0.04, blue: 0.10),
                Color(red: 0.04, green: 0.08, blue: 0.18),
                Color(red: 0.05, green: 0.04, blue: 0.15)
            ]
        case .hyper:
            return [
                Color(red: 0.05, green: 0.02, blue: 0.11),
                Color(red: 0.11, green: 0.03, blue: 0.18),
                Color(red: 0.04, green: 0.05, blue: 0.16)
            ]
        case .aurora:
            return [
                Color(red: 0.93, green: 0.97, blue: 1.00),
                Color(red: 0.95, green: 0.94, blue: 1.00),
                Color(red: 0.92, green: 0.99, blue: 0.96)
            ]
        }
    }

    private var orb1Color: Color {
        switch vibe {
        case .cyber: return BHXTheme.neonCyan.opacity(0.30)
        case .hyper: return BHXTheme.neonPink.opacity(0.34)
        case .aurora: return BHXTheme.neonCyan.opacity(0.22)
        }
    }

    private var orb2Color: Color {
        switch vibe {
        case .cyber: return BHXTheme.neonEmerald.opacity(0.25)
        case .hyper: return BHXTheme.neonViolet.opacity(0.32)
        case .aurora: return BHXTheme.neonEmerald.opacity(0.20)
        }
    }

    private var orb3Color: Color {
        switch vibe {
        case .cyber: return BHXTheme.neonViolet.opacity(0.28)
        case .hyper: return BHXTheme.neonCyan.opacity(0.26)
        case .aurora: return BHXTheme.neonViolet.opacity(0.16)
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
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    RadialGradient(
                        colors: [orb1Color, .clear],
                        center: UnitPoint(x: 0.14, y: 0.10),
                        startRadius: 8,
                        endRadius: 310
                    )

                    RadialGradient(
                        colors: [orb2Color, .clear],
                        center: UnitPoint(x: 0.92, y: 0.42),
                        startRadius: 8,
                        endRadius: 290
                    )

                    RadialGradient(
                        colors: [orb3Color, .clear],
                        center: UnitPoint(x: 0.25, y: 0.92),
                        startRadius: 8,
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

/// Viền Hologram lăng kính đa sắc (tĩnh trên GPU; khi bật Siêu Nhẹ tự chuyển thành viền đơn siêu nhẹ)
struct BHXHoloBorderModifier: ViewModifier {
    @Environment(\.bhxVisualVibe) private var vibe
    @Environment(\.bhxLiteMode) private var liteMode
    var cornerRadius: CGFloat = 20
    var lineWidth: CGFloat = 1.6

    func body(content: Content) -> some View {
        if liteMode {
            content
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(BHXTheme.accentColor(for: vibe).opacity(0.45), lineWidth: 1.0)
                )
        } else {
            let colors = BHXTheme.holoBorderColors(for: vibe)
            content
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            AngularGradient(
                                gradient: Gradient(colors: colors),
                                center: .center,
                                angle: .degrees(32)
                            ),
                            lineWidth: lineWidth
                        )
                        .opacity(vibe.isDark ? 0.90 : 0.68)
                )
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

/// Khung thẻ kính Hyper-Aurora V8 siêu nhẹ (dùng gradient trong mờ hoặc nền phẳng tuyệt đối khi bật Siêu Nhẹ)
struct BHXModernCardModifier: ViewModifier {
    @Environment(\.bhxVisualVibe) private var vibe
    @Environment(\.bhxLiteMode) private var liteMode
    var cornerRadius: CGFloat = 16
    var accentStripColor: Color? = nil

    private var liteSurfaceColor: Color {
        switch vibe {
        case .cyber: return Color(red: 0.08, green: 0.13, blue: 0.22)
        case .hyper: return Color(red: 0.12, green: 0.07, blue: 0.21)
        case .aurora: return Color.white
        }
    }

    private var surfaceGradient: LinearGradient {
        switch vibe {
        case .cyber:
            return LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.14, blue: 0.26).opacity(0.86),
                    Color(red: 0.05, green: 0.09, blue: 0.18).opacity(0.82)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .hyper:
            return LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.08, blue: 0.26).opacity(0.86),
                    Color(red: 0.08, green: 0.05, blue: 0.17).opacity(0.82)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .aurora:
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.94),
                    Color(red: 0.96, green: 0.98, blue: 1.00).opacity(0.90)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var borderGradient: LinearGradient {
        switch vibe {
        case .cyber:
            return LinearGradient(
                colors: [
                    BHXTheme.neonCyan.opacity(0.42),
                    BHXTheme.neonEmerald.opacity(0.18),
                    BHXTheme.neonViolet.opacity(0.28)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .hyper:
            return LinearGradient(
                colors: [
                    BHXTheme.neonPink.opacity(0.46),
                    BHXTheme.neonViolet.opacity(0.24),
                    BHXTheme.neonCyan.opacity(0.32)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .aurora:
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.95),
                    BHXTheme.neonCyan.opacity(0.28),
                    BHXTheme.emerald.opacity(0.18)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if liteMode {
            content
                .background(shape.fill(liteSurfaceColor))
                .overlay(alignment: .leading) {
                    if let strip = accentStripColor {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(strip)
                            .frame(width: 4)
                            .padding(.vertical, 10)
                            .padding(.leading, 3.5)
                    }
                }
                .overlay(
                    shape.strokeBorder(vibe.isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 0.8)
                )
                .clipShape(shape)
        } else {
            content
                .background(shape.fill(surfaceGradient))
                .overlay(alignment: .leading) {
                    if let strip = accentStripColor {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(strip)
                            .frame(width: 4)
                            .padding(.vertical, 10)
                            .padding(.leading, 3.5)
                    }
                }
                .overlay(
                    shape.strokeBorder(borderGradient, lineWidth: vibe.isDark ? 1.0 : 0.9)
                )
                .clipShape(shape)
        }
    }
}

extension View {
    func bhxModernCard(cornerRadius: CGFloat = 16, accentStrip: Color? = nil) -> some View {
        modifier(BHXModernCardModifier(cornerRadius: cornerRadius, accentStripColor: accentStrip))
    }

    func bhxHoloBorder(cornerRadius: CGFloat = 20, lineWidth: CGFloat = 1.6) -> some View {
        modifier(BHXHoloBorderModifier(cornerRadius: cornerRadius, lineWidth: lineWidth))
    }

    func bhxAuroraScreen() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(BHXAuroraBackground())
    }
}

// MARK: - Thanh điều hướng nổi kính mờ lăng kính (Hyper-Aurora Floating Glass Dock) + Nút Chụp AI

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
            case .cyber: return Color(red: 0.06, green: 0.10, blue: 0.19)
            case .hyper: return Color(red: 0.11, green: 0.05, blue: 0.19)
            case .aurora: return Color.white
            }
        }
        switch vibe {
        case .cyber: return Color(red: 0.04, green: 0.08, blue: 0.17).opacity(0.86)
        case .hyper: return Color(red: 0.09, green: 0.04, blue: 0.18).opacity(0.88)
        case .aurora: return Color.white.opacity(0.86)
        }
    }

    private var dockBorderGradient: LinearGradient {
        switch vibe {
        case .cyber:
            return LinearGradient(
                colors: [BHXTheme.neonCyan.opacity(0.55), BHXTheme.neonEmerald.opacity(0.30), BHXTheme.neonViolet.opacity(0.45)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .hyper:
            return LinearGradient(
                colors: [BHXTheme.neonPink.opacity(0.60), BHXTheme.neonViolet.opacity(0.35), BHXTheme.neonCyan.opacity(0.50)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .aurora:
            return LinearGradient(
                colors: [Color.white, BHXTheme.neonCyan.opacity(0.38), BHXTheme.emerald.opacity(0.28)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    var body: some View {
        let dockShape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        HStack(spacing: 10) {
            // Cụm 5 tab nằm trong thanh kính mờ lăng kính nổi bo tròn (tắt blur khi bật Siêu Nhẹ)
            HStack(spacing: 2) {
                ForEach(items) { item in
                    let isSelected = (selectedTab == item.tag)
                    let tabTint = BHXTheme.dockTabColor(tag: item.tag, vibe: vibe)
                    Button {
                        if selectedTab != item.tag {
                            BHXHaptic.light()
                            if liteMode {
                                selectedTab = item.tag
                            } else {
                                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                    selectedTab = item.tag
                                }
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
                                        .background(
                                            LinearGradient(
                                                colors: [Color.red, BHXTheme.neonPink],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .clipShape(Capsule())
                                        .offset(x: 9, y: -5)
                                }
                            }

                            Text(item.title)
                                .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundColor(isSelected ? tabTint : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(tabTint.opacity(vibe.isDark ? 0.20 : 0.14))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(tabTint.opacity(vibe.isDark ? 0.45 : 0.25), lineWidth: 0.8)
                                    )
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
                Group {
                    if liteMode {
                        dockShape.strokeBorder(vibe.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10), lineWidth: 0.9)
                    } else {
                        dockShape.strokeBorder(dockBorderGradient, lineWidth: 1.1)
                    }
                }
            )
            .clipShape(dockShape)
            .shadow(
                color: liteMode ? .clear : (vibe.isDark ? Color.black.opacity(0.42) : Color.black.opacity(0.14)),
                radius: liteMode ? 0 : 12,
                x: 0,
                y: liteMode ? 0 : 5
            )

            // Nút Chụp Hóa Đơn AI phát sáng với vòng Hologram đa sắc (tối giản nhẹ GPU khi bật Siêu Nhẹ)
            Button {
                BHXHaptic.medium()
                onCaptureTap()
            } label: {
                ZStack {
                    if !liteMode {
                        Circle()
                            .strokeBorder(
                                AngularGradient(
                                    gradient: Gradient(colors: BHXTheme.holoBorderColors(for: vibe)),
                                    center: .center,
                                    angle: .degrees(45)
                                ),
                                lineWidth: 2.2
                            )
                            .frame(width: 58, height: 58)
                            .opacity(vibe.isDark ? 0.95 : 0.78)
                    }

                    Circle()
                        .fill(liteMode ? AnyShapeStyle(BHXTheme.accentColor(for: vibe)) : AnyShapeStyle(BHXTheme.captureOrbGradient(for: vibe)))
                        .frame(width: 52, height: 52)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.38), lineWidth: 1.1)
                        )
                        .shadow(
                            color: liteMode ? .clear : BHXTheme.accentColor(for: vibe).opacity(vibe.isDark ? 0.48 : 0.32),
                            radius: liteMode ? 0 : 8,
                            x: 0,
                            y: liteMode ? 0 : 3
                        )

                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 22, weight: .bold))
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
