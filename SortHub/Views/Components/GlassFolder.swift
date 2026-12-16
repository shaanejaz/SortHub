import SwiftUI

/// A folder whose front is frosted glass, so the papers inside show through.
struct GlassFolder<Papers: View, Glyph: View>: View {
    let tint: Color
    /// Share of the height taken by the front pane.
    var frontRatio: CGFloat = 0.62
    @ViewBuilder let papers: Papers
    @ViewBuilder let glyph: Glyph

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let frontHeight = size.height * frontRatio
            ZStack(alignment: .bottom) {
                GlassFolderBack(tint: tint).frame(height: size.height)
                papers.frame(width: size.width, height: size.height)
                // The same papers again, blurred and seen only through the pane.
                papers.frame(width: size.width, height: size.height)
                    .environment(\.isFrosted, true)
                    .mask(alignment: .bottom) { GlassFolderFront<Glyph>.shape(size.height).frame(height: frontHeight) }
                GlassFolderFront(tint: tint, folderHeight: size.height) { glyph }.frame(height: frontHeight)
            }
            .frame(width: size.width, height: size.height, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// The colored back of a glass folder. Fills the folder's whole frame.
struct GlassFolderBack: View {
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            FolderBackShape()
                .fill(LinearGradient(colors: [tint, tint.deepened(0.55)], startPoint: .top, endPoint: .bottom))
                .overlay { FolderBackShape().stroke(.white.opacity(0.22), lineWidth: 1) }
                .padding(.horizontal, 2)
                .padding(.bottom, 3)
                .frame(height: proxy.size.height * 0.9)
                .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// The frosted pane that papers disappear behind.
struct GlassFolderFront<Glyph: View>: View {
    let tint: Color
    /// Height of the whole folder, which the corners are sized by.
    let folderHeight: CGFloat
    @ViewBuilder let glyph: Glyph

    static func shape(_ folderHeight: CGFloat) -> UnevenRoundedRectangle {
        let corner = folderHeight * 0.14
        return UnevenRoundedRectangle(topLeadingRadius: corner * 0.8, bottomLeadingRadius: corner, bottomTrailingRadius: corner,
                                      topTrailingRadius: corner * 0.8, style: .continuous)
    }

    var body: some View {
        let front = Self.shape(folderHeight)
        front
            .fill(LinearGradient(colors: [tint.opacity(0.60), tint.deepened(0.72).opacity(0.86)], startPoint: .top, endPoint: .bottom))
            .overlay {
                // Light sweeping across the pane.
                front.fill(LinearGradient(stops: [.init(color: .white.opacity(0.42), location: 0), .init(color: .white.opacity(0.06), location: 0.45),
                                                  .init(color: .white.opacity(0), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                front.strokeBorder(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.18)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .overlay {
                glyph.foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            }
            .shadow(color: .black.opacity(0.22), radius: 7, y: -3)
    }
}
