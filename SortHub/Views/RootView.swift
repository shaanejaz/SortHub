import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case organize = "Organize", history = "History", settings = "Settings", support = "Support"

    var id: String { rawValue }
    var symbolName: String {
        switch self {
        case .organize: "tray.full.fill"
        case .history: "clock.arrow.circlepath"
        case .settings: "gearshape.fill"
        case .support: "questionmark.bubble.fill"
        }
    }
    var palette: Palette {
        switch self {
        case .organize: .organize
        case .history: .history
        case .settings: .settings
        case .support: .support
        }
    }
    var iconColors: [Color] {
        switch self {
        case .organize: [Color(hex: 0xA86BFF), Color(hex: 0x5B2FE0)]
        case .history: [Color(hex: 0x35C9E8), Color(hex: 0x1268C9)]
        case .settings: [Color(hex: 0xA3A9C9), Color(hex: 0x5B6188)]
        case .support: [Color(hex: 0xFF8AB8), Color(hex: 0xC93A7C)]
        }
    }
}

struct RootView: View {
    @Binding var section: AppSection
    @Environment(OrganizeViewModel.self) private var model

    private var palette: Palette {
        guard section == .organize else { return section.palette }
        if model.phase == .done, let outcome = model.outcome, outcome.report.count > 0 { return section.palette.tinted(Color(hex: 0x1FBF75)) }
        return section.palette.tinted(model.openGroup?.kind.tint)
    }

    var body: some View {
        GeometryReader { proxy in
            content.environment(\.windowSize, proxy.size)
        }
        .ignoresSafeArea()
    }

    private var content: some View {
        NavigationSplitView {
            Sidebar(section: $section, palette: palette)
                .navigationSplitViewColumnWidth(min: 184, ideal: 210, max: 260)
        } detail: {
            Group {
                switch section {
                case .organize: OrganizeView()
                case .history: HistoryView()
                case .settings: SettingsView()
                case .support: SupportView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.white)
            .background { WindowBackground(palette: palette) }
            .toolbarBackground(.hidden, for: .windowToolbar)
        }
        .tint(.accentColor)
    }
}

private struct Sidebar: View {
    @Binding var section: AppSection
    let palette: Palette
    @Environment(OrganizeViewModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Brand()
            ForEach(AppSection.allCases) { item in
                SidebarButton(item: item, isSelected: item == section) { choose(item) }
            }
            Spacer()
            Label("Works offline. Your files never leave this Mac.", systemImage: "lock.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.supporting)
                .fixedSize(horizontal: false, vertical: true)
                // Without a width, the text wraps letter by letter while the
                // window works out its smallest size, making it very tall.
                .frame(minWidth: 150, alignment: .leading)
                .padding(.horizontal, 6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            WindowBackground(palette: palette)
                .overlay { Color.black.opacity(0.28).ignoresSafeArea() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }
}

/// The logo above its name, large and centered, so it doesn't pass for one
/// more item in the list below.
private struct Brand: View {
    var body: some View {
        VStack(spacing: 6) {
            AppLogo(size: 88)
                .background {
                    // Ends above the name, which reads best on the dark background.
                    EllipticalGradient(colors: [Color(hex: 0xA77BFF).opacity(0.5), Color(hex: 0xA77BFF).opacity(0)], center: .center)
                        .frame(width: 150, height: 112)
                        .offset(y: -6)
                }
            Text("SortHub")
                .font(.system(size: 27, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(.white)
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.28), .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
                .padding(.top, 14)
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private extension Sidebar {
    /// Choosing Organize again after a sort starts over. Nowhere else, so a
    /// plan being looked at isn't lost to a stray click.
    func choose(_ item: AppSection) {
        if item == .organize, section == .organize, model.phase == .done { model.reset() }
        section = item
    }
}

private struct SidebarButton: View {
    let item: AppSection
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(LinearGradient(colors: item.iconColors, startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 8, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.35)) }
                Text(item.rawValue).font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white.opacity(isSelected || isHovered ? 1 : 0.85))
            .padding(.horizontal, 8)
            .frame(height: 44)
            .background {
                if isSelected { Color.clear.glass(radius: 13) } else if isHovered {
                    RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(0.07))
                }
            }
            .contentShape(.rect(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .animation(.snappy(duration: 0.2), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
