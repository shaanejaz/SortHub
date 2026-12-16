import SwiftUI

/// Progress while scanning. The total isn't known in advance, so instead of a
/// made-up percentage the ring shows the mix of files found so far.
struct ScanningView: View {
    @Environment(OrganizeViewModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let reach = CGSize(width: 900, height: 640)

    /// Papers of the kinds found so far, swirling into the ring.
    private var gathering: StormScene {
        StormScene(layout: StormLayout(size: Self.reach, folderCount: 0), motion: .gather,
                   flyers: found.prefix(6).compactMap { FileCategory.allCases.firstIndex(of: $0) }.map { StormScene.Flyer(target: 0, art: $0) })
    }

    /// Kinds of files found so far, most common first.
    private var found: [FileCategory] {
        FileCategory.allCases.filter { model.stats[$0] != nil }
            .sorted { (model.stats[$0]?.count ?? 0, $1.rawValue) > (model.stats[$1]?.count ?? 0, $0.rawValue) }
    }

    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            ZStack {
                // Larger than the ring without taking up its space.
                Color.clear.overlay {
                    if !reduceMotion { StormView(scene: gathering).frame(width: Self.reach.width, height: Self.reach.height) }
                }
                Circle().fill(.black.opacity(0.28)).padding(10)
                MixRing(stats: model.stats, total: model.files.count)
                VStack(spacing: 2) {
                    Text(model.files.count.formatted())
                        .font(.system(size: 54, weight: .bold))
                        .monospacedDigit()
                    Text("files found").font(.system(size: 15)).foregroundStyle(Color.supporting)
                }
            }
            .frame(width: 270, height: 270)
            VStack(spacing: 6) {
                Text("Looking through “\(model.folder?.lastPathComponent ?? "")”").font(.title2.weight(.semibold))
                Text(model.totalSize.fileSizeText).font(.title3).monospacedDigit().foregroundStyle(Color.supporting)
            }
            HStack(spacing: 8) {
                ForEach(found.prefix(6)) { CategoryTally(category: $0, count: model.stats[$0]?.count ?? 0) }
            }
            .animation(.spring(duration: 0.35, bounce: 0.25), value: found.prefix(6).map(\.id))
            .frame(height: 36)
            Spacer()
            Button("Stop") { model.reset() }
                .buttonStyle(GlassButtonStyle())
                .keyboardShortcut(.cancelAction)
        }
        .padding(32)
        .accessibilityElement(children: .contain)
    }
}

private struct CategoryTally: View {
    let category: FileCategory
    let count: Int

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: category.symbolName).foregroundStyle(.white)
            Text(count.formatted()).monospacedDigit().fixedSize()
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, 12)
        .frame(height: 32)
        .glass(radius: 16, tint: category.tint)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        .accessibilityElement()
        .accessibilityLabel("\(category.title), \(count.filesText)")
    }
}

/// A ring split by category, with a light running around it while it grows.
struct MixRing: View {
    let stats: [FileCategory: CategoryStats]
    let total: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSpinning = false
    private let width: CGFloat = 22

    private var segments: [(category: FileCategory, start: Double, end: Double)] {
        guard total > 0 else { return [] }
        var position = 0.0
        return FileCategory.allCases.compactMap { category in
            guard let count = stats[category]?.count else { return nil }
            defer { position += Double(count) / Double(total) }
            return (category, position, position + Double(count) / Double(total))
        }
    }

    var body: some View {
        ZStack {
            Circle().strokeBorder(.white.opacity(0.22), lineWidth: width)
            ForEach(segments, id: \.category) { segment in
                Circle().inset(by: width / 2)
                    .trim(from: segment.start, to: max(segment.end - 0.004, segment.start))
                    .stroke(segment.category.tint.gradient, style: StrokeStyle(lineWidth: width))
            }
            .rotationEffect(.degrees(-90))
            Circle().inset(by: width / 2)
                .trim(from: 0, to: 0.22)
                .stroke(AngularGradient(colors: [.white.opacity(0), .white.opacity(0.75)], center: .center, startAngle: .zero, endAngle: .degrees(79)),
                        style: StrokeStyle(lineWidth: width))
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .opacity(reduceMotion ? 0 : 1)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { isSpinning = true }
        }
        .accessibilityHidden(true)
    }
}
