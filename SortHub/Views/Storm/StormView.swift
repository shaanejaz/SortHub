import AppKit
import QuartzCore
import SwiftUI
import os

/// A point in a storm's life, in seconds.
struct StormMoment: Equatable {
    var time: Double
    /// When the work ended, if it has.
    var settledFrom: Double?
}

extension EnvironmentValues {
    /// Shows the storm as it looks at one moment instead of playing it. Used by
    /// tests, which can't photograph a running Metal layer.
    @Entry var stormMoment: StormMoment?
}

/// Plays a storm behind or between other views. Drawing happens on its own
/// thread, so it stays smooth however busy the rest of the app is.
struct StormView: View {
    let scene: StormScene
    /// Turned on when the work is done: papers still flying land in their folders.
    var isSettling = false
    @Environment(\.stormMoment) private var moment

    var body: some View {
        Group {
            if let moment {
                if let picture = StormRenderer.shared?.picture(scene, at: Float(moment.time), settledFrom: moment.settledFrom.map { Float($0) }) { Image(decorative: picture.image, scale: 2).resizable() }
            } else {
                StormSurface(scene: scene, isSettling: isSettling)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct StormSurface: NSViewRepresentable {
    let scene: StormScene
    let isSettling: Bool

    func makeNSView(context: Context) -> StormLayerView { StormLayerView(scene: scene) }
    func updateNSView(_ view: StormLayerView, context: Context) { view.player.update(scene, isSettling: isSettling) }
    static func dismantleNSView(_ view: StormLayerView, coordinator: ()) { view.player.stop() }
}

final class StormLayerView: NSView {
    let player: StormPlayer
    private let metalLayer = CAMetalLayer()

    init(scene: StormScene) {
        player = StormPlayer(scene: scene)
        super.init(frame: .zero)
        metalLayer.isOpaque = false
        metalLayer.pixelFormat = StormRenderer.pixelFormat
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.framebufferOnly = true
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }
    required init?(coder: NSCoder) { fatalError("Not used") }

    override func makeBackingLayer() -> CALayer { metalLayer }
    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { player.stop() } else { resize(); player.start(on: metalLayer) }
    }
    override func layout() { super.layout(); resize() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); resize() }

    private func resize() {
        let scale = window?.backingScaleFactor ?? 2
        let size = CGSize(width: max(bounds.width * scale, 1), height: max(bounds.height * scale, 1))
        guard size != metalLayer.drawableSize else { return }
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = size
    }
}

/// Runs a storm's clock and draws it in step with the display.
final class StormPlayer: Sendable {
    /// What the drawing thread reads, guarded by a lock.
    private struct State {
        var scene: StormScene
        var isSettling = false
        var isRunning = false
        var isStopped = false
        var frames = 0
        /// Goes up when a storm that had ended is needed again.
        var run = 0
    }
    private let state: OSAllocatedUnfairLock<State>

    init(scene: StormScene) { state = OSAllocatedUnfairLock(initialState: State(scene: scene)) }

    /// Frames drawn so far.
    var frames: Int { state.withLock { $0.frames } }

    func update(_ scene: StormScene, isSettling: Bool) {
        state.withLock { state in
            // SwiftUI may reuse the view for the next storm, such as an undo
            // right after a sort. That one has to start from the beginning.
            if state.isSettling, !isSettling { state.run += 1; state.frames = 0 }
            state.scene = scene
            state.isSettling = isSettling
        }
    }

    func stop() { state.withLock { $0.isStopped = true } }

    @MainActor func start(on layer: CAMetalLayer) {
        let shouldStart = state.withLock { state in
            defer { state.isRunning = true }
            return !state.isRunning && !state.isStopped
        }
        guard shouldStart else { return }
        nonisolated(unsafe) let layer = layer
        let thread = Thread { [self] in
            guard let renderer = StormRenderer.shared else { return }
            layer.device = renderer.device
            let driver = Driver(player: self, renderer: renderer)
            let link = CAMetalDisplayLink(metalLayer: layer)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.delegate = driver
            link.add(to: .current, forMode: .default)
            while !state.withLock({ $0.isStopped }) { _ = autoreleasepool { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.25)) } }
            link.invalidate()
        }
        thread.name = "SortHub storm"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private final class Driver: NSObject, CAMetalDisplayLinkDelegate {
        let player: StormPlayer
        let renderer: StormRenderer
        private var last: CFTimeInterval?
        private var time: Float = 0
        private var settledFrom: Float?
        private var run = 0

        init(player: StormPlayer, renderer: StormRenderer) {
            self.player = player
            self.renderer = renderer
        }

        func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
            let (scene, isSettling, isStopped, run) = player.state.withLock { ($0.scene, $0.isSettling, $0.isStopped, $0.run) }
            guard !isStopped, scene.layout.size.width > 1 else { return }
            if run != self.run {
                self.run = run
                time = 0
                settledFrom = nil
            }
            // Timed by when the frame will be seen, not when it's drawn. After a
            // pause, such as a hidden window, it carries on where it was.
            let shown = update.targetPresentationTimestamp
            time += Float(min(max(shown - (last ?? shown), 0), 0.05))
            last = shown
            if isSettling, settledFrom == nil { settledFrom = time }
            guard let buffer = renderer.encode(scene, at: time, settledFrom: settledFrom, into: update.drawable.texture) else { return }
            buffer.present(update.drawable)
            buffer.commit()
            player.state.withLock { $0.frames += 1 }
        }
    }
}
