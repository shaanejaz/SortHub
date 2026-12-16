import SwiftUI

/// Files on the move: a storm picks them up and throws each kind into its own
/// folder. During an undo it runs backward, pulling them out again.
struct WorkingView: View {
    @Environment(OrganizeViewModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { proxy in
                let folders = model.destinations
                let layout = StormLayout(size: proxy.size, folderCount: folders.count)
                ZStack {
                    ForEach(Array(zip(folders, layout.folders)), id: \.0.title) { folder, frame in
                        GlassFolderBack(tint: folder.kind.tint).frame(width: frame.width, height: frame.height).position(x: frame.midX, y: frame.midY)
                    }
                    if !reduceMotion {
                        StormView(scene: StormScene(layout: layout, motion: model.isUndoing ? .undo : .sort,
                                                    flyers: model.flyers, tints: folders.map(\.kind.stormTint)),
                                  isSettling: model.isSettling)
                    }
                    ForEach(Array(zip(folders, layout.folders)), id: \.0.title) { folder, frame in
                        FolderFront(folder: folder, frame: frame)
                    }
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            status
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    private var isMoved: Bool { model.progress.done >= model.progress.total }
    /// An undo is quick and half an undo helps nobody, so it runs through.
    /// With all files moved, what's left is the animation, which can be skipped.
    private var canStop: Bool { !model.isSettling && (isMoved || !model.isUndoing) }

    private var status: some View {
        VStack(spacing: 0) {
            Text(model.isUndoing ? "Putting files back" : "Sorting your files")
                .font(.system(size: 28, weight: .bold))
            RunningCount(done: Double(model.progress.done), total: model.progress.total)
                .animation(reduceMotion ? nil : .smooth(duration: 0.9), value: model.progress.done)
                .padding(.top, 4)
            ProgressBar(fraction: model.progress.fraction)
                .frame(width: 340, height: 8)
                .padding(.top, 16)
            Button(isMoved ? "Skip" : "Stop") { model.stopOrganizing() }
                .buttonStyle(GlassButtonStyle())
                .keyboardShortcut(.cancelAction)
                .help(isMoved ? "All files are moved. Skip the rest of the animation." : "Stop here. Files already moved can be put back.")
                .opacity(canStop ? 1 : 0)
                .disabled(!canStop)
                .accessibilityHidden(!canStop)
                .padding(.top, 20)
        }
        .padding(.bottom, 26)
        .frame(height: StormLayout.footer, alignment: .bottom)
    }
}

extension GroupKind {
    /// Brightened, as light on a dark background.
    var stormTint: SIMD3<Float> {
        let color = NSColor(tint).usingColorSpace(.sRGB) ?? .white
        return SIMD3(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent)) * 0.85 + 0.15
    }
}

/// Covers the papers that have landed. The back is drawn behind the storm.
private struct FolderFront: View {
    let folder: OrganizeViewModel.Destination
    let frame: CGRect

    var body: some View {
        GlassFolderFront(tint: folder.kind.tint, folderHeight: frame.height) {
            switch folder.kind {
            case .date(_, let month?): Text(Calendar.current.shortStandaloneMonthSymbols[month - 1]).font(.system(size: frame.height * 0.21, weight: .bold))
            default: Image(systemName: folder.kind.symbolName).font(.system(size: frame.height * 0.24, weight: .semibold))
            }
        }
        .frame(width: frame.width, height: frame.height * 0.62)
        .position(x: frame.midX, y: frame.maxY - frame.height * 0.31)
        Text(folder.title)
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: frame.width + 12)
            .position(x: frame.midX, y: frame.maxY + 14)
    }
}

/// Counts up to the real number, never past it.
private struct RunningCount: View, Animatable {
    // SwiftUI may animate away from the main thread.
    nonisolated var done: Double
    let total: Int
    nonisolated var animatableData: Double {
        get { done }
        set { done = newValue }
    }

    var body: some View {
        Text("\(min(max(Int(done.rounded()), 0), total).formatted()) of \(total.filesText)")
            .font(.system(size: 15))
            .monospacedDigit()
            .foregroundStyle(Color.supporting)
    }
}

private struct ProgressBar: View {
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            // Slid into view rather than resized, which needs no new layout.
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0x5CC8FF), Color(hex: 0x8B6BFF), Color(hex: 0xFF6BC5)], startPoint: .leading, endPoint: .trailing))
                .offset(x: proxy.size.width * (min(fraction, 1) - 1))
                .animation(reduceMotion ? nil : .smooth(duration: 0.9), value: fraction)
        }
        .background(.white.opacity(0.14))
        .clipShape(.capsule)
        .overlay { Capsule().strokeBorder(.white.opacity(0.22)) }
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }
}
