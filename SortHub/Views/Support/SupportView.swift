import SwiftUI

/// Where to find the app and its maker. These open in the browser, so SortHub
/// itself still never goes online.
enum SupportLink {
    static let maker = "Shaan Ejaz"
    static let linkedIn = URL(string: "https://www.linkedin.com/in/shaanejaz")!
    static let problems = URL(string: "https://github.com/shaanejaz/SortHub/issues/new")!
    static let updates = URL(string: "https://github.com/shaanejaz/SortHub/releases/latest")!
}

/// The app's icon. A copy of its own, as macOS can still answer with a blank
/// one just after SortHub is installed.
struct AppLogo: View {
    let size: CGFloat

    var body: some View {
        Image(.logo)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct SupportView: View {
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Support").font(.system(size: 32, weight: .bold)).padding(.bottom, 4)
                about
                HStack(spacing: 18) {
                    LinkCard(title: "Report a problem", detail: "Tell me what went wrong, on GitHub.", symbolName: "ladybug.fill", tint: Color(hex: 0xFF7A59), url: SupportLink.problems)
                    LinkCard(title: "Check for updates", detail: "Compare with version \(Self.version).", symbolName: "arrow.down.circle.fill", tint: Color(hex: 0x35C9E8), url: SupportLink.updates)
                }
                .fixedSize(horizontal: false, vertical: true)
                questions
                Text("Links open in your browser. SortHub itself never goes online.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.supporting)
                    .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: 600)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var about: some View {
        HStack(spacing: 20) {
            AppLogo(size: 92)
            VStack(alignment: .leading, spacing: 3) {
                Text("SortHub").font(.system(size: 26, weight: .bold))
                Text("Version \(Self.version)").foregroundStyle(Color.supporting)
                Text("Made by \(SupportLink.maker)").font(.system(size: 15, weight: .medium)).padding(.top, 4)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Link(destination: SupportLink.linkedIn) {
                Label("Message on LinkedIn", systemImage: "bubble.left.fill").font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(PrimaryButtonStyle(isCompact: true))
            .help("Opens \(SupportLink.maker)’s LinkedIn profile in your browser")
        }
        .padding(20)
        .glass(radius: 24, tint: Color(hex: 0x8B6BFF))
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Common questions").font(.headline)
            answer("How do I get my files back?", "Click Undo after sorting, or press ⌘Z. Anything you sorted earlier is in History.")
            Divider()
            answer("Can I leave some files out?", "Yes. Click a folder to see its files, and untick the ones to leave alone before you click Organize.")
            Divider()
            answer("Why did some files stay where they were?", "Hidden files, apps, links, unfinished downloads and code projects are left alone. If a file couldn’t be moved, the result screen says why.")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet()
    }

    private func answer(_ question: String, _ answer: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(question).font(.system(size: 14, weight: .semibold))
            Text(answer).foregroundStyle(Color.supporting).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LinkCard: View {
    let title: String
    let detail: String
    let symbolName: String
    let tint: Color
    let url: URL
    @State private var isHovered = false

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 14) {
                Image(systemName: symbolName).font(.system(size: 22, weight: .semibold)).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    Text(detail).font(.system(size: 12)).foregroundStyle(Color.supporting).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)).opacity(0.7)
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(maxHeight: .infinity)
            .glass(radius: 18, tint: tint, isHovered: isHovered)
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityLabel(title)
        .accessibilityHint("Opens in your browser")
    }
}
