import SwiftUI

// MARK: Color

extension FileCategory {
    var tint: Color { Color(nsColor: nsTint) }

    var nsTint: NSColor {
        switch self {
        case .images: NSColor(red: 0.12, green: 0.68, blue: 0.93, alpha: 1)
        case .videos: .systemPurple
        case .audio: .systemPink
        case .documents: .systemBlue
        case .pdfs: NSColor(red: 0.90, green: 0.26, blue: 0.16, alpha: 1)
        case .spreadsheets: .systemGreen
        case .presentations: .systemOrange
        case .archives: .systemBrown
        case .code: .systemIndigo
        case .installers: NSColor(red: 0.93, green: 0.71, blue: 0.10, alpha: 1)
        case .fonts: NSColor(red: 0.16, green: 0.62, blue: 0.56, alpha: 1)
        case .others: .systemGray
        }
    }
}

extension GroupKind {
    var tint: Color {
        switch self {
        case .category(let category): return category.tint
        case .size(let bucket):
            return switch bucket {
            case .small: .teal
            case .medium: .blue
            case .large: .indigo
            case .huge: .purple
            }
        case .date(let year?, _):
            // One color per year, so a run of months reads as belonging together.
            let tints: [Color] = [.blue, .purple, .pink, .orange, .green, .teal, .indigo]
            return tints[year % tints.count]
        case .date: return .gray
        }
    }

    var symbolName: String {
        switch self {
        case .category(let category): category.symbolName
        case .date: "calendar"
        case .size: "chart.bar.fill"
        }
    }
}

/// The deep color wash behind a section. SortHub is always dark, so these are
/// fixed rather than adapting to the system appearance.
struct Palette: Equatable {
    var base: Color, top: Color, glow: Color, bottom: Color

    static let organize = Palette(base: Color(hex: 0x150C33), top: Color(hex: 0x4A28C9), glow: Color(hex: 0xB02E8F), bottom: Color(hex: 0x1C4FD6))
    static let history = Palette(base: Color(hex: 0x061C30), top: Color(hex: 0x0D6C8C), glow: Color(hex: 0x2347C4), bottom: Color(hex: 0x0F8A72))
    static let support = Palette(base: Color(hex: 0x1A0D30), top: Color(hex: 0x6B2FB8), glow: Color(hex: 0xC2417A), bottom: Color(hex: 0x3140C0))
    static let settings = Palette(base: Color(hex: 0x15142B), top: Color(hex: 0x41458A), glow: Color(hex: 0x6E3E8E), bottom: Color(hex: 0x27557F))

    /// Leans the wash toward the folder being looked at.
    func tinted(_ tint: Color?) -> Palette {
        guard let tint else { return self }
        var palette = self
        palette.top = tint.deepened(0.62)
        palette.glow = tint.deepened(0.48)
        return palette
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// The same hue with its brightness scaled down, keeping it rich, not gray.
    func deepened(_ factor: Double) -> Color {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .black
        return Color(hue: color.hueComponent, saturation: min(color.saturationComponent * 1.08, 1), brightness: color.brightnessComponent * factor)
    }
}

extension EnvironmentValues {
    @Entry var windowSize = CGSize.zero
}

/// Draws its part of one wash that spans the whole window, so the sidebar and
/// the content join without a seam.
struct WindowBackground: View {
    let palette: Palette
    @Environment(\.windowSize) private var windowSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            let window = windowSize == .zero ? frame.size : windowSize
            let reach = max(window.width, window.height)
            ZStack {
                if reduceTransparency { palette.base } else {
                    DesktopBlur()
                    palette.base.opacity(0.72)
                }
                glow(palette.top, CGPoint(x: 0.36, y: -0.08), reach * 0.75, window, frame)
                glow(palette.bottom, CGPoint(x: 0.16, y: 1.1), reach * 0.55, window, frame)
                glow(palette.glow, CGPoint(x: 1.04, y: 0.78), reach * 0.62, window, frame)
            }
        }
        .animation(.smooth(duration: 0.6), value: palette)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// `position` is a fraction of the window, converted to this view's own
    /// coordinates. Centers may fall outside the view.
    private func glow(_ color: Color, _ position: CGPoint, _ radius: CGFloat, _ window: CGSize, _ frame: CGRect) -> some View {
        let center = UnitPoint(x: (position.x * window.width - frame.minX) / max(frame.width, 1),
                               y: (position.y * window.height - frame.minY) / max(frame.height, 1))
        return RadialGradient(stops: [.init(color: color.opacity(0.95), location: 0), .init(color: color.opacity(0.42), location: 0.48), .init(color: color.opacity(0), location: 1)],
                              center: center, startRadius: 0, endRadius: max(radius, 1))
    }
}

/// Blurs whatever is behind the window, so a little of the desktop shows through.
private struct DesktopBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: Glass

/// A pane of glass: brighter where light falls at the top left, with a lit rim
/// and a soft shadow. `tint` gives it a colored glow from within.
private struct Glass<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: S
    let tint: Color?
    let isHovered: Bool
    /// Content scrolls beneath it, so it needs real blur to stay readable.
    let isFloating: Bool

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    if reduceTransparency { shape.fill(Color(hex: 0x2A2440)) }
                    if isFloating {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Color(hex: 0x3A2A78).opacity(0.45))
                    }
                    shape.fill(LinearGradient(colors: [.white.opacity(isHovered ? 0.26 : 0.17), .white.opacity(isHovered ? 0.11 : 0.05)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                    if let tint {
                        shape.fill(RadialGradient(colors: [tint.opacity(isHovered ? 0.62 : 0.42), tint.opacity(0.04)],
                                                  center: .init(x: 0.5, y: 0.35), startRadius: 0, endRadius: 190))
                    }
                }
                .shadow(color: .black.opacity(isHovered ? 0.36 : 0.22), radius: isHovered ? 22 : 14, y: isHovered ? 12 : 7)
            }
            .overlay {
                shape.strokeBorder(contrast == .increased ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(Self.rim), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    private static var rim: LinearGradient {
        LinearGradient(stops: [.init(color: .white.opacity(0.55), location: 0), .init(color: .white.opacity(0.10), location: 0.42),
                               .init(color: .white.opacity(0.06), location: 0.7), .init(color: .white.opacity(0.28), location: 1)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Smoked glass for lists and forms: darker, so text stays easy to read.
private struct SmokedGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(reduceTransparency ? Color(hex: 0x1C182C) : .black.opacity(0.34), in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(contrast == .increased ? 0.8 : 0.30), .white.opacity(contrast == .increased ? 0.8 : 0.08)],
                                                  startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.25), radius: 18, y: 9)
    }
}

extension View {
    func glass(radius: CGFloat = 16, tint: Color? = nil, isHovered: Bool = false, isFloating: Bool = false) -> some View {
        modifier(Glass(shape: RoundedRectangle(cornerRadius: radius, style: .continuous), tint: tint, isHovered: isHovered, isFloating: isFloating))
    }
    func sheet(radius: CGFloat = 18) -> some View { modifier(SmokedGlass(radius: radius)) }
}

extension ShapeStyle where Self == Color {
    /// Supporting text on the colored window, where system gray is too faint.
    /// Keeps at least 4.5:1 contrast on the brightest parts of the background.
    static var supporting: Color { .white.opacity(0.88) }
}

// MARK: Buttons

private extension Color {
    /// White vanishes on a yellow accent, so bright accents get dark text.
    static var onAccent: Color {
        guard let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) else { return .white }
        let brightness = 0.299 * accent.redComponent + 0.587 * accent.greenComponent + 0.114 * accent.blueComponent
        return brightness > 0.68 ? .black : .white
    }
}

/// The first screen's big round button: an accent-colored lens in a glass ring.
struct LensButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { LensButton(configuration: configuration) }

    private struct LensButton: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 17, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.onAccent)
                .frame(width: 112, height: 112)
                .background {
                    ZStack {
                        Circle().fill(Color.accentColor.gradient)
                        Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: .init(x: 0.5, y: 0.02), startRadius: 0, endRadius: 74))
                        Circle().fill(RadialGradient(colors: [.black.opacity(0), .black.opacity(0.22)], center: .init(x: 0.5, y: 0.35), startRadius: 34, endRadius: 74))
                        Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                    }
                    .shadow(color: .accentColor.opacity(isHovered ? 0.95 : 0.65), radius: isHovered ? 34 : 24)
                }
                .padding(9)
                .background {
                    Circle().fill(.white.opacity(isHovered ? 0.20 : 0.11))
                    Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                }
                .scaleEffect(configuration.isPressed ? 0.95 : isHovered && !reduceMotion ? 1.04 : 1)
                .contentShape(.circle)
                .onHover { isHovered = $0 }
                .animation(.spring(duration: 0.3, bounce: 0.3), value: isHovered)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

/// The one big action on every other screen.
struct PrimaryButtonStyle: ButtonStyle {
    /// For use inside a card.
    var isCompact = false
    func makeBody(configuration: Configuration) -> some View { PrimaryButton(configuration: configuration, isCompact: isCompact) }

    private struct PrimaryButton: View {
        let configuration: Configuration
        let isCompact: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.onAccent)
                .padding(.horizontal, isCompact ? 18 : 34)
                .frame(height: isCompact ? 40 : 50)
                .background {
                    Capsule().fill(Color.accentColor.gradient)
                        .overlay { Capsule().fill(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0)], startPoint: .top, endPoint: .center)) }
                        .overlay { Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom)) }
                        .shadow(color: .accentColor.opacity(isEnabled ? (isHovered ? 0.9 : 0.6) : 0), radius: isHovered ? 24 : 16)
                }
                .brightness(isHovered && isEnabled ? 0.06 : 0)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(isEnabled ? 1 : 0.5)
                .contentShape(.capsule)
                .onHover { isHovered = $0 }
                .animation(.easeOut(duration: 0.18), value: isHovered)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

/// Small secondary actions.
struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { GlassButton(configuration: configuration) }

    private struct GlassButton: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .glass(radius: 17, isHovered: isHovered)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .contentShape(.capsule)
                .onHover { isHovered = $0 }
                .animation(.easeOut(duration: 0.15), value: isHovered)
        }
    }
}

/// Label for a glass button that opens a menu.
struct MenuLabel: View {
    let title: String
    var symbolName: String?

    var body: some View {
        HStack(spacing: 7) {
            if let symbolName { Image(systemName: symbolName) }
            Text(title)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.75)
        }
    }
}

/// Always at the top left, so going back works the same on every screen.
struct BackButton: View {
    let destination: String
    let action: () -> Void

    var body: some View {
        Button("Back to \(destination)", systemImage: "chevron.left", action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(GlassButtonStyle())
            .help("Back to \(destination) (⌘[)")
    }
}

// MARK: Text

extension Int {
    var filesText: String { "\(formatted()) \(self == 1 ? "file" : "files")" }
}

extension Int64 {
    var fileSizeText: String { formatted(.byteCount(style: .file)) }
}
