import AppKit
import CoreImage
import SwiftUI

/// Papers drawn once and reused as pictures. Moving a picture costs almost
/// nothing, while redrawing shapes, shadows and blurs on every frame stutters.
@MainActor
enum PaperArt {
    enum Finish: Hashable { case plain, shadowed, frosted }

    private struct Key: Hashable { let category: FileCategory, width: CGFloat, scale: CGFloat, finish: Finish }
    private static var cache: [Key: CGImage] = [:]

    /// Empty room around the paper for its shadow or blur, as a share of its width.
    nonisolated static let margin: CGFloat = 0.36

    static func image(_ category: FileCategory, width: CGFloat, scale: CGFloat, finish: Finish) -> CGImage? {
        let key = Key(category: category, width: width, scale: scale, finish: finish)
        if let image = cache[key] { return image }
        let image = draw(category, width: width, scale: scale, finish: finish)
        cache[key] = image
        return image
    }

    /// Draws the pictures the next screens need, so they appear without a hitch.
    static func prepare(width: CGFloat, scale: CGFloat) async {
        for category in FileCategory.allCases {
            for finish in [Finish.shadowed, .frosted] {
                let key = Key(category: category, width: width, scale: scale, finish: finish)
                guard cache[key] == nil else { continue }
                cache[key] = await Task.detached(priority: .utility) { draw(category, width: width, scale: scale, finish: finish) }.value
            }
        }
    }

    nonisolated private static let blurrer = CIContext()

    nonisolated static func draw(_ category: FileCategory, width: CGFloat, scale: CGFloat, finish: Finish) -> CGImage? {
        let height = width * Paper.aspect, pad = width * margin
        let pixels = CGSize(width: ((width + pad * 2) * scale).rounded(), height: ((height + pad * 2) * scale).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        // Top-left origin, in points, with the paper's corner at zero.
        context.translateBy(x: 0, y: pixels.height)
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: pad, y: pad)

        let tint = category.nsTint.usingColorSpace(.sRGB) ?? .gray
        func gradient(_ from: CGFloat, _ to: CGFloat) -> CGGradient? {
            CGGradient(colorsSpace: space, colors: [tint.withAlphaComponent(from).cgColor, tint.withAlphaComponent(to).cgColor] as CFArray, locations: nil)
        }
        let fold = width * 0.26
        let sheet = PaperShape(fold: fold).path(in: CGRect(x: 0, y: 0, width: width, height: height)).cgPath
        context.saveGState()
        if finish == .shadowed {
            // Shadow offsets ignore the flipped coordinates above.
            context.setShadow(offset: CGSize(width: 0, height: -width * 0.06 * scale), blur: width * 0.2 * scale, color: NSColor.black.withAlphaComponent(0.34).cgColor)
        }
        context.addPath(sheet)
        context.setFillColor(.white)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(sheet)
        context.clip()
        if let wash = gradient(0.02, 0.30) { context.drawLinearGradient(wash, start: .zero, end: CGPoint(x: 0, y: height), options: []) }
        context.restoreGState()

        context.saveGState()
        context.addPath(FoldShape().path(in: CGRect(x: width - fold, y: 0, width: fold, height: fold)).cgPath)
        context.clip()
        if let corner = gradient(0.75, 0.35) { context.drawLinearGradient(corner, start: CGPoint(x: width - fold, y: fold), end: CGPoint(x: width, y: 0), options: []) }
        context.restoreGState()

        let style = NSImage.SymbolConfiguration(pointSize: width * 0.36, weight: .semibold).applying(.init(paletteColors: [tint]))
        if let symbol = NSImage(systemSymbolName: category.symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(style) {
            let size = symbol.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            symbol.draw(in: CGRect(x: (width - size.width) / 2, y: height * 0.56 - size.height / 2, width: size.width, height: size.height),
                        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let image = context.makeImage() else { return nil }
        guard finish == .frosted else { return image }
        let blurred = CIImage(cgImage: image).applyingGaussianBlur(sigma: width * 0.11 * scale)
        return blurrer.createCGImage(blurred, from: CGRect(origin: .zero, size: pixels), format: .BGRA8, colorSpace: space)
    }
}
