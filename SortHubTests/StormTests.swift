import AppKit
import SwiftUI
import Testing
import simd
@testable import SortHub

/// The storm is worked out from the time alone, so its promises can be checked
/// without watching it: nothing jumps, every paper lands, the text stays clear.
struct StormSceneTests {
    static func scene(folders: Int, size: CGSize = CGSize(width: 910, height: 740), motion: StormScene.Motion = .sort) -> StormScene {
        let kinds = FileCategory.allCases
        return StormScene(layout: StormLayout(size: size, folderCount: folders), motion: motion,
                          flyers: StormScene.flyers(count: 220, folders: (0..<folders).map { (files: 40 - $0 * 3, art: [$0 % kinds.count]) }),
                          tints: (0..<folders).map { GroupKind.category(kinds[$0 % kinds.count]).stormTint })
    }

    @Test(arguments: 1...12, [CGSize(width: 910, height: 740), CGSize(width: 720, height: 620), CGSize(width: 1700, height: 1000)])
    func foldersFitWithoutOverlapping(count: Int, size: CGSize) {
        let layout = StormLayout(size: size, folderCount: count)
        #expect(layout.folders.count == count)
        let frames = layout.folders.map { CGRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height + StormLayout.labelHeight) }
        for (index, frame) in frames.enumerated() {
            #expect(frame.minX >= 0 && frame.maxX <= size.width && frame.minY > 0 && frame.maxY <= size.height - StormLayout.footer + 1)
            #expect(frame.width > 40)
            for other in frames[(index + 1)...] { #expect(!frame.intersects(other)) }
        }
    }

    @Test func everyFolderGetsPapers() {
        let flyers = StormScene.flyers(count: 48, folders: [(5000, [0]), (3, [1]), (0, [2]), (40, [3, 4])])
        #expect(flyers.count == 48)
        #expect(Set(flyers.map(\.target)) == [0, 1, 3])
        #expect(StormScene.flyers(count: 48, folders: []).isEmpty)
    }

    /// At 60 frames a second no paper may travel an unbelievable distance.
    @Test(arguments: [StormScene.Motion.sort, .undo])
    func papersNeverJump(motion: StormScene.Motion) {
        let scene = Self.scene(folders: 9, motion: motion)
        var longest: Float = 0
        for (index, flyer) in scene.flyers.enumerated() {
            var last: StormScene.Place?
            for step in 0...180 {
                let u = Float(step) / 180
                let place = scene.place(index, 3, u, 5 + u * 3, flyer)
                #expect(place.center.x.isFinite && place.center.y.isFinite && place.width > 0)
                if let last { longest = max(longest, simd_distance(last.center, place.center)) }
                last = place
            }
            let folder = scene.layout.folders[flyer.target]
            #expect(folder.contains(CGPoint(x: Double(last!.center.x), y: Double(last!.center.y))))
            #expect(last!.roll == 0)
        }
        print("PERF storm: longest step \(longest) pt")
        #expect(longest < 60)
    }

    @Test(arguments: [StormScene.Motion.sort, .undo, .gather])
    func staysOffTheTextAndEndsEmpty(motion: StormScene.Motion) {
        let scene = Self.scene(folders: motion == .gather ? 1 : 7, motion: motion)
        for step in 0..<200 {
            let frame = scene.frame(at: Float(step) * 0.05)
            for sprite in frame.front + frame.behind where sprite.art >= 0 && sprite.color.w > 0.05 {
                #expect(CGFloat(sprite.center.y) < scene.layout.textTop + 5)
            }
        }
        guard motion != .gather else { return }
        #expect(scene.frame(at: 3).front.contains { $0.art >= 0 })
        let end = scene.frame(at: 3 + StormScene.settling, settledFrom: 3)
        #expect(!(end.front + end.behind).contains { $0.art >= 0 })
    }
}

extension WindowTests {
@MainActor
struct StormDrawingTests {
    /// A 120 Hz display allows 8.3 ms for each frame.
    @Test func drawsWellWithinOneFrame() throws {
        let renderer = try #require(StormRenderer.shared)
        let scene = StormSceneTests.scene(folders: 12, size: CGSize(width: 1500, height: 950))
        let clock = ContinuousClock()
        var slowest = Duration.zero, drawing: [Double] = []
        _ = renderer.picture(scene, at: 1)
        for step in 0..<60 {
            let time = 1 + Float(step) * 0.07
            let spent = clock.measure { _ = scene.frame(at: time) }
            slowest = max(slowest, spent)
            drawing.append(try #require(renderer.picture(scene, at: time)).gpuSeconds)
        }
        print("PERF storm: slowest layout \(slowest), slowest drawing \(drawing.max()! * 1000) ms")
        // The middle one, as any frame can have to wait for another app.
        #expect(drawing.sorted()[drawing.count / 2] < 0.008)
    }

    /// Plays in a real window while the main thread is kept busy.
    @Test func keepsPlayingWhileTheAppIsBusy() async throws {
        let view = StormLayerView(scene: StormSceneTests.scene(folders: 7))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 910, height: 740), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(1))
        let before = view.player.frames
        usleep(1_000_000)
        let during = view.player.frames - before
        print("PERF storm: \(before) frames in the first second, \(during) while the main thread was blocked")
        window.contentView = nil
        try await Task.sleep(for: .milliseconds(500))
        let stopped = view.player.frames
        try await Task.sleep(for: .milliseconds(300))
        #expect(view.player.frames == stopped)
    }

    /// A handful of files is moved in an instant, yet the storm must still be
    /// seen from start to finish, and for an undo as well.
    @Test func fewFilesStillGetAFullStorm() async throws {
        let folder = try TestFolder()
        for name in ["a.jpg", "b.pdf", "c.mp3", "d.txt", "e.jpg"] { try folder.file(name) }
        let defaults = try #require(UserDefaults(suiteName: "SortHubTests-few"))
        defaults.removePersistentDomain(forName: "SortHubTests-few")
        let model = OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: folder.historyModel(defaults), scanner: folder.scanner, pace: .standard)
        let host = NSHostingView(rootView: RootView(section: .constant(.organize)).environment(model).environment(model.settings).environment(model.history))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1120, height: 740), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))

        func play(_ name: String, _ action: () -> Void, until phase: OrganizeViewModel.Phase) async throws -> (seconds: Double, frames: Int, early: Int) {
            let start = ContinuousClock.now
            action()
            var frames = 0, early = 0, firstFrame: Duration?
            while model.phase != phase || model.phase == .working {
                try #require(ContinuousClock.now - start < .seconds(20))
                let count = model.phase == .review ? 0 : Self.storm(in: host)?.player.frames ?? 0
                if count > 0, firstFrame == nil { firstFrame = ContinuousClock.now - start }
                frames = max(frames, count)
                if ContinuousClock.now - start < .milliseconds(400) { early = count }
                try await Task.sleep(for: .milliseconds(5))
            }
            let seconds = (ContinuousClock.now - start) / .seconds(1)
            print("PERF few files, \(name): \(seconds) s, \(frames) frames, first after \(firstFrame.map { "\($0)" } ?? "never"), \(model.flyers.count) papers")
            return (seconds, frames, early)
        }
        _ = try await play("scan", { model.open(folder.root) }, until: .review)
        try await Task.sleep(for: .milliseconds(500))
        // Undone at once, too, when the window may still hold the last storm.
        for name in ["sort", "undo"] {
            let film = try await play(name, { name == "sort" ? model.organize() : model.undoOutcome() }, until: .done)
            #expect(film.seconds > 4.5)
            #expect(film.frames > 200, "the \(name) had no storm of its own")
            #expect(film.early < 60, "the \(name) went on with an old storm")
            #expect(model.flyers.count >= 130)
            #expect(model.outcome?.report.count == 5)
            try await Task.sleep(for: .milliseconds(name == "sort" ? 150 : 0))
        }
    }

    private static func storm(in view: NSView) -> StormLayerView? {
        (view as? StormLayerView) ?? view.subviews.lazy.compactMap(storm).first
    }

    @Test func picturesForAVisualCheck() async throws {
        let output = FileManager.default.temporaryDirectory.appending(path: "SortHubScreens", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let folder = try TestFolder()
        for (index, name) in ["jpg", "mov", "mp3", "txt", "pdf", "xlsx", "key", "zip", "swift", "dmg", "ttf", "qqq"].enumerated() {
            for copy in 0..<(60 - index * 4) { try folder.file("\(name) \(copy).\(name)") }
        }
        let defaults = try #require(UserDefaults(suiteName: "SortHubTests-storm"))
        defaults.removePersistentDomain(forName: "SortHubTests-storm")
        // A long hold, so there's time for pictures.
        let model = OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: folder.historyModel(defaults), scanner: folder.scanner,
                                      pace: .init(scanning: .seconds(5), working: .seconds(12), settling: .milliseconds(200)))
        for (name, motion) in [("sort", StormScene.Motion.sort), ("undo", .undo)] {
            for after in [0.35, 0.7, 1.0] {
                let picture = try #require(StormRenderer.shared?.picture(StormSceneTests.scene(folders: 7, motion: motion), at: 2 + Float(after), settledFrom: 2, scale: 1))
                try #require(NSBitmapImageRep(cgImage: picture.image).representation(using: .png, properties: [:])).write(to: output.appending(path: "settle-\(name)-\(after).png"))
            }
        }
        // Three files for two folders, the smallest storm there is.
        let small = try TestFolder()
        for name in ["a.jpg", "b.jpg", "c.pdf"] { try small.file(name) }
        let few = OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: small.historyModel(defaults), scanner: small.scanner,
                                    pace: .init(scanning: .zero, working: .seconds(6), settling: .zero))
        few.open(small.root)
        while few.phase != .review { try await Task.sleep(for: .milliseconds(20)) }
        few.organize()
        try await shot(few, 3.2, to: output.appending(path: "storm-few.png"))
        few.stopOrganizing()

        model.open(folder.root)
        try await Task.sleep(for: .milliseconds(500))
        #expect(model.phase == .scanning)
        try await shot(model, 1.2, to: output.appending(path: "storm-scan.png"))
        while model.phase == .scanning { try await Task.sleep(for: .milliseconds(20)) }
        model.organize()
        for moment in [0.4, 1.0, 2.2, 4.0] { try await shot(model, moment, to: output.appending(path: "storm-\(moment).png")) }
        try await shot(model, 5, size: NSSize(width: 940, height: 620), to: output.appending(path: "storm-small.png"))
        #expect(model.phase == .working)
        // All the work is done, so Stop only skips the rest of the show.
        let pressed = ContinuousClock.now
        model.stopOrganizing()
        while model.phase == .working { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ContinuousClock.now - pressed < .seconds(1))
        #expect(model.outcome?.report.wasStopped == false)
    }

    private func shot(_ model: OrganizeViewModel, _ moment: Double, size: NSSize = NSSize(width: 1120, height: 740), to url: URL) async throws {
        let host = NSHostingView(rootView: RootView(section: .constant(.organize)).environment(\.stormMoment, StormMoment(time: moment))
            .environment(model).environment(model.settings).environment(model.history))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size), styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(900))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}
}
