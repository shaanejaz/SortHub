import SwiftUI

/// The first screen's illustration: loose files that drop into a glass folder
/// when pointed at, or when a folder is dragged over the window.
struct HeroFolder: View {
    let isTidy: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    private struct Loose { let category: FileCategory, x: CGFloat, y: CGFloat, angle: Double, scale: CGFloat }

    /// Offsets are from the folder's center.
    private static let papers: [Loose] = [
        Loose(category: .spreadsheets, x: -196, y: -6, angle: -24, scale: 0.84),
        Loose(category: .code, x: 198, y: 2, angle: 22, scale: 0.82),
        Loose(category: .audio, x: -126, y: -72, angle: -13, scale: 0.94),
        Loose(category: .pdfs, x: 130, y: -66, angle: 14, scale: 0.94),
        Loose(category: .videos, x: -46, y: -88, angle: -5, scale: 1.04),
        Loose(category: .images, x: 46, y: -84, angle: 7, scale: 1.08),
    ]

    var body: some View {
        GlassFolder(tint: Color(hex: 0x7B5CFF)) { papers } glyph: {
            Image(systemName: "arrow.down").font(.system(size: 34, weight: .bold)).opacity(isTidy ? 1 : 0.85)
        }
        .frame(width: 236, height: 168)
        .background {
            EllipticalGradient(colors: [Color(hex: 0xA77BFF).opacity(0.75), Color(hex: 0xA77BFF).opacity(0)], center: .center)
                .frame(width: 680, height: 440)
        }
        .scaleEffect(isTidy && !reduceMotion ? 1.04 : 1)
        .animation(motion(0), value: isTidy)
        .padding(.top, 74)
        .frame(width: 560)
        .contentShape(.rect)
        .onAppear { hasAppeared = true }
        .accessibilityHidden(true)
    }

    private var papers: some View {
        ZStack {
            ForEach(Array(Self.papers.enumerated()), id: \.offset) { index, paper in
                let slot = CGFloat(index) - CGFloat(Self.papers.count - 1) / 2
                Paper(category: paper.category, width: 78, hasShadow: true)
                    .scaleEffect(isTidy ? 0.92 : paper.scale)
                    .rotationEffect(.degrees(isTidy ? Double(slot) * 3 : paper.angle))
                    .offset(x: isTidy ? slot * 24 : paper.x, y: isTidy ? -36 + abs(slot) * 3 : paper.y)
                    .offset(y: hasAppeared ? 0 : 46)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(motion(index), value: isTidy)
                    .animation(motion(index), value: hasAppeared)
            }
        }
    }

    private func motion(_ index: Int) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.28).delay(Double(index) * 0.03)
    }
}
