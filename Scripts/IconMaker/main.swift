import AppKit
import SwiftUI

/// Draws the app icon from the same folder and papers the app itself uses.
struct AppIcon: View {
    /// Small sizes drop the side papers, which would only be specks.
    let isSmall: Bool

    var body: some View {
        // Apple's grid: an 824-point tile centered on a 1024-point canvas.
        let tile = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            tile.fill(LinearGradient(colors: [Color(hex: 0x6B4BFF), Color(hex: 0x2A1270)], startPoint: .top, endPoint: .bottom))
            tile.fill(RadialGradient(colors: [Color(hex: 0xFF4FB0).opacity(0.85), Color(hex: 0xFF4FB0).opacity(0)], center: .init(x: 1, y: 0.95), startRadius: 0, endRadius: 640))
            tile.fill(RadialGradient(colors: [Color(hex: 0x38B6FF).opacity(0.8), Color(hex: 0x38B6FF).opacity(0)], center: .init(x: 0, y: 1), startRadius: 0, endRadius: 560))
            tile.fill(RadialGradient(colors: [.white.opacity(0.38), .white.opacity(0)], center: .init(x: 0.5, y: -0.05), startRadius: 0, endRadius: 520))
            GlassFolder(tint: Color(hex: 0x9C86FF), frontRatio: 0.58) {
                ZStack {
                    if !isSmall {
                        paper(.images, x: -138, y: -118, angle: -13)
                        paper(.pdfs, x: 138, y: -118, angle: 13)
                    }
                    paper(isSmall ? .images : .audio, x: 0, y: isSmall ? -120 : -150, angle: 0, width: isSmall ? 330 : 236)
                }
            } glyph: {
                Image(systemName: "arrow.down").font(.system(size: isSmall ? 170 : 128, weight: .heavy))
            }
            .frame(width: 590, height: 440)
            .offset(y: 62)
            tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 5)
        }
        .frame(width: 824, height: 824)
        .compositingGroup()
        .shadow(color: .black.opacity(0.32), radius: 14, y: 11)
        .frame(width: 1024, height: 1024)
    }

    private func paper(_ category: FileCategory, x: CGFloat, y: CGFloat, angle: Double, width: CGFloat = 214) -> some View {
        Paper(category: category, width: width)
            .shadow(color: .black.opacity(0.28), radius: 18, y: 10)
            .rotationEffect(.degrees(angle))
            .offset(x: x, y: y)
    }
}

@MainActor func draw(_ pixels: Int, to path: String) throws {
    let renderer = ImageRenderer(content: AppIcon(isSmall: pixels <= 64).scaleEffect(CGFloat(pixels) / 1024).frame(width: CGFloat(pixels), height: CGFloat(pixels)))
    renderer.scale = 1
    guard let image = renderer.cgImage, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fatalError("Could not draw \(pixels)") }
    try data.write(to: URL(filePath: path))
}

let folder = CommandLine.arguments[1]
try MainActor.assumeIsolated { for pixels in [16, 32, 64, 128, 256, 512, 1024] { try draw(pixels, to: "\(folder)/icon-\(pixels).png") } }
