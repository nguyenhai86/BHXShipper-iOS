import SwiftUI
import UIKit

// MARK: - Environment Key cho Giao diện Hyper-Aurora V8

private struct BHXVisualVibeKey: EnvironmentKey {
    static let defaultValue: VisualVibeOption = .cyber
}

extension EnvironmentValues {
    var bhxVisualVibe: VisualVibeOption {
        get { self[BHXVisualVibeKey.self] }
        set { self[BHXVisualVibeKey.self] = newValue }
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

// MARK: - Nền Cực Quang Chuyển Động Hyper-Aurora V8 (60fps, iOS 16+)

struct BHXAuroraBackground: View {
    @Environment(\.bhxVisualVibe) private var envVibe
    var overrideVibe: VisualVibeOption? = nil

    @State private var drift: Bool = false

    private var vibe: VisualVibeOption {
        overrideVibe ?? envVibe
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
        case .cyber: return BHXTheme.neonCyan.opacity(0.32)
        case .hyper: return BHXTheme.neonPink.opacity(0.36)
        case .aurora: return BHXTheme.neonCyan.opacity(0.24)
        }
    }

    private var orb2Color: Color {
        switch vibe {
        case .cyber: return BHXTheme.neonEmerald.opacity(0.26)
        case .hyper: return BHXTheme.neonViolet.opacity(0.34)
        case .aurora: return BHXTheme.neonEmerald.opacity(0.22)
        }
    }

    private var orb3Color: Color {
        switch vibe {
        case .cyber: return BHXTheme.neonViolet.opacity(0.30)
        case .hyper: return BHXTheme.neonCyan.opacity(0.28)
        case .aurora: return BHXTheme.neonViolet.opacity(0.18)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 320)
            let h = max(geo.size.height, 600)

            ZStack {
                LinearGradient(
                    colors: baseColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                // Quả cầu cực quang #1 (Trên trái)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [orb1Color, orb1Color.opacity(0.0)],
                            center: .center,
                            startRadius: 10,
                            endRadius: w * 0.72
                        )
                    )
                    .frame(width: w * 1.18, height: w * 1.18)
                    .offset(
                        x: drift ? -w * 0.14 : -w * 0.34,
                        y: drift ? -h * 0.24 : -h * 0.36
                    )

                // Quả cầu cực quang #2 (Giữa phải)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [orb2Color, orb2Color.opacity(0.0)],
                            center: .center,
                            startRadius: 10,
                            endRadius: w * 0.68
                        )
                    )
                    .frame(width: w * 1.10, height: w * 1.10)
                    .offset(
                        x: drift ? w * 0.34 : w * 0.20,
                        y: drift ? -h * 0.02 : h * 0.10
                    )

                // Quả cầu cực quang #3 (Đáy màn hình)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [orb3Color, orb3Color.opacity(0.0)],
                            center: .center,
                            startRadius: 10,
                            endRadius: w * 0.76
                        )
                    )
                    .frame(width: w * 1.24, height: w * 1.24)
                    .offset(
                        x: drift ? -w * 0.22 : w * 0.08,
                        y: drift ? h * 0.34 : h * 0.42
                    )
            }
            .drawingGroup()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 9.0).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }
}

/// Viền Hologram xoay vòng 360° ảo diệu cho thẻ Hero & thẻ nổi bật
struct BHXHoloBorderModifier: ViewModifier {
    @Environment(\.bhxVisualVibe) private var vibe
    var cornerRadius: CGFloat = 20
    var lineWidth: CGFloat = 1.6

    @State private var angle: Double = 0

    func body(content: Content) -> some View {
        let colors = BHXTheme.holoBorderColors(for: vibe)
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        AngularGradient(
                            gradient: Gradient(colors: colors),
                            center: .center,
                            angle: .degrees(angle)
                        ),
                        lineWidth: lineWidth
                    )
                    .opacity(vibe.isDark ? 0.92 : 0.70)
            )
            .onAppear {
                withAnimation(.linear(duration: 6.5).repeatForever(autoreverses: false)) {
                    angle = 360
                }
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

/// Khung thẻ kính mờ Hyper-Aurora V8 có viền lăng kính + dải màu chỉ thị trạng thái phát sáng
struct BHXModernCardModifier: ViewModifier {
    @Environment(\.bhxVisualVibe) private var vibe
    var cornerRadius: CGFloat = 16
    var accentStripColor: Color? = nil

    private var surfaceFill: Color {
        switch vibe {
        case .cyber:
            return Color(red: 0.06, green: 0.10, blue: 0.20).opacity(0.76)
        case .hyper:
            return Color(red: 0.10, green: 0.06, blue: 0.20).opacity(0.78)
        case .aurora:
            return Color.white.opacity(0.84)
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
        content
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(surfaceFill)
                }
            )
            .overlay(alignment: .leading) {
                if let strip = accentStripColor {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(strip)
                        .frame(width: 4)
                        .padding(.vertical, 10)
                        .padding(.leading, 3.5)
                        .shadow(color: strip.opacity(vibe.isDark ? 0.80 : 0.35), radius: 5, x: 0, y: 0)
                }
            }
            .overlay(
                shape.strokeBorder(borderGradient, lineWidth: vibe.isDark ? 1.0 : 0.9)
            )
            .clipShape(shape)
            .shadow(
                color: vibe.isDark ? Color.black.opacity(0.38) : Color.black.opacity(0.06),
                radius: vibe.isDark ? 10 : 6,
                x: 0,
                y: vibe.isDark ? 5 : 2
            )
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
    @Binding var selectedTab: Int
    let items: [BHXDockTabItem]
    let onCaptureTap: () -> Void

    @Namespace private var tabHighlightNS
    @State private var orbHaloAngle: Double = 0

    private var dockFill: Color {
        switch vibe {
        case .cyber: return Color(red: 0.04, green: 0.08, blue: 0.17).opacity(0.84)
        case .hyper: return Color(red: 0.09, green: 0.04, blue: 0.18).opacity(0.86)
        case .aurora: return Color.white.opacity(0.82)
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
            // Cụm 5 tab nằm trong thanh kính mờ lăng kính nổi bo tròn
            HStack(spacing: 2) {
                ForEach(items) { item in
                    let isSelected = (selectedTab == item.tag)
                    let tabTint = BHXTheme.dockTabColor(tag: item.tag, vibe: vibe)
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
                                    .shadow(
                                        color: isSelected && vibe.isDark ? tabTint.opacity(0.75) : .clear,
                                        radius: 6
                                    )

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
            .background(
                ZStack {
                    dockShape.fill(.ultraThinMaterial)
                    dockShape.fill(dockFill)
                }
            )
            .overlay(
                dockShape.strokeBorder(dockBorderGradient, lineWidth: 1.1)
            )
            .clipShape(dockShape)
            .shadow(
                color: vibe.isDark ? BHXTheme.accentColor(for: vibe).opacity(0.22) : Color.black.opacity(0.14),
                radius: 16,
                x: 0,
                y: 6
            )

            // Nút Chụp Hóa Đơn AI phát sáng với vòng Hologram xoay mượt
            Button {
                BHXHaptic.medium()
                onCaptureTap()
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(
                            AngularGradient(
                                gradient: Gradient(colors: BHXTheme.holoBorderColors(for: vibe)),
                                center: .center,
                                angle: .degrees(orbHaloAngle)
                            ),
                            lineWidth: 2.2
                        )
                        .frame(width: 58, height: 58)
                        .opacity(vibe.isDark ? 0.95 : 0.78)

                    Circle()
                        .fill(BHXTheme.captureOrbGradient(for: vibe))
                        .frame(width: 52, height: 52)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.38), lineWidth: 1.1)
                        )
                        .shadow(
                            color: BHXTheme.accentColor(for: vibe).opacity(vibe.isDark ? 0.62 : 0.40),
                            radius: 12,
                            x: 0,
                            y: 4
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
        .onAppear {
            withAnimation(.linear(duration: 5.5).repeatForever(autoreverses: false)) {
                orbHaloAngle = 360
            }
        }
    }
}
