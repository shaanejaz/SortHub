import SwiftUI

extension EnvironmentValues {
    /// Papers inside this view are seen through frosted glass.
    @Entry var isFrosted = false
}

/// A sheet of paper standing in for a file of some category. SortHub's main
/// visual motif: loose on the first screen, filed into folders after a scan.
struct Paper: View {
    let category: FileCategory
    var width: CGFloat = 84
    var hasShadow = false
    @Environment(\.isFrosted) private var isFrosted
    @Environment(\.displayScale) private var displayScale

    nonisolated static let aspect: CGFloat = 1.26

    var body: some View {
        let scale = max(displayScale, 2), pad = width * PaperArt.margin
        Color.clear
            .frame(width: width, height: width * Self.aspect)
            .overlay {
                if let image = PaperArt.image(category, width: width, scale: scale, finish: isFrosted ? .frosted : hasShadow ? .shadowed : .plain) {
                    Image(decorative: image, scale: scale).resizable().frame(width: width + pad * 2, height: width * Self.aspect + pad * 2)
                }
            }
            .accessibilityHidden(true)
    }
}

struct PaperShape: Shape {
    var fold: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = rect.width * 0.11
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: r)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: r)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: r)
        path.closeSubpath()
        return path
    }
}

struct FoldShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: rect.width * 0.28)
        path.closeSubpath()
        return path
    }
}

/// The back of a folder, with its tab.
struct FolderBackShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = rect.height * 0.14
        let tabWidth = rect.width * 0.42, tabHeight = rect.height * 0.11, slope = tabHeight
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + tabWidth, y: rect.minY), radius: min(r, tabHeight))
        path.addLine(to: CGPoint(x: rect.minX + tabWidth - slope, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.minX + tabWidth + slope, y: rect.minY + tabHeight),
                      control1: CGPoint(x: rect.minX + tabWidth, y: rect.minY),
                      control2: CGPoint(x: rect.minX + tabWidth, y: rect.minY + tabHeight))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY + tabHeight), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: r)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: r)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.midY), radius: r)
        path.closeSubpath()
        return path
    }
}
