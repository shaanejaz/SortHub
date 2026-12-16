import AppKit
import SwiftUI
import Testing
@testable import SortHub

/// Tests that share the main thread run one at a time, so that drawing screens
/// doesn't distort the speed measurements.
@Suite(.serialized) enum WindowTests {}

extension WindowTests {
/// Drives the view model the way the window does, and renders each screen to
/// PNG files in the sandbox's temporary folder for a visual check.
@MainActor
struct OrganizeFlowTests {
    private func makeModel(_ folder: TestFolder) throws -> OrganizeViewModel {
        let defaults = try #require(UserDefaults(suiteName: "SortHubTests-flow"))
        defaults.removePersistentDomain(forName: "SortHubTests-flow")
        return OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: folder.historyModel(defaults), scanner: folder.scanner, pace: .none)
    }

    private func waitForReview(_ model: OrganizeViewModel) async throws {
        for _ in 0..<500 where model.phase == .scanning { try await Task.sleep(for: .milliseconds(10)) }
        try #require(model.phase == .review)
    }

    @Test func scanFillsCategoriesThenResets() async throws {
        let folder = try TestFolder()
        try folder.file("a.jpg", bytes: 10)
        try folder.file("sub/b.png", bytes: 20)
        try folder.file("c.pdf", bytes: 5)
        let model = try makeModel(folder)

        model.open(folder.root)
        #expect(model.phase == .scanning)
        try await waitForReview(model)
        #expect(model.visibleCategories == [.images, .pdfs])
        #expect(model.stats[.images] == CategoryStats(count: 2, size: 30))
        #expect(model.totalSize == 35)

        // Scanning again must replace the results, not add to them.
        model.rescan()
        model.rescan()
        try await waitForReview(model)
        #expect(model.files.count == 3)
        #expect(model.stats[.images]?.count == 2)

        model.reset()
        #expect(model.phase == .pick)
        #expect(model.files.isEmpty)
    }

    @Test func backGoesOneScreenAtATime() async throws {
        let folder = try TestFolder()
        try folder.file("a.jpg")
        let model = try makeModel(folder)
        #expect(!model.canGoBack)
        model.open(folder.root)
        try await waitForReview(model)
        model.open(try #require(model.plan?.groups.first))
        model.goBack()
        #expect(model.openGroup == nil)
        #expect(model.phase == .review)
        model.goBack()
        #expect(model.phase == .pick)
        #expect(!model.canGoBack)
    }

    /// Turning subfolders off must take effect at once. Otherwise the plan on
    /// screen would still move files out of them.
    @Test func turningSubfoldersOffUpdatesThePlan() async throws {
        let folder = try TestFolder()
        for name in ["top.jpg", "keep.jpg", "Trip/inside.jpg", "Trip/Day 1/deep.pdf"] { try folder.file(name) }
        let model = try makeModel(folder)
        model.open(folder.root)
        try await waitForReview(model)
        #expect(Set(model.files.map(\.name)) == ["top.jpg", "keep.jpg", "inside.jpg", "deep.pdf"])
        let images = try #require(model.plan?.groups.first { $0.title == "Images" })
        for file in model.files where file.name == "keep.jpg" || file.name == "inside.jpg" { model.setIncluded(false, file: file.id, in: images) }

        model.settings.includeSubfolders = false
        // At once, so the old plan can't be organized in between.
        #expect(!model.canOrganize)
        try await waitForReview(model)
        #expect(Set(model.files.map(\.name)) == ["top.jpg", "keep.jpg"])
        #expect(model.selectedTotal.count == 1, "an unticked file was ticked again")
        // On and off again, even quickly, still remembers what was unticked.
        model.settings.includeSubfolders = true
        model.settings.includeSubfolders = false
        model.settings.includeSubfolders = true
        try await waitForReview(model)
        #expect(Set(model.files.filter { !model.isIncluded($0.id) }.map(\.name)) == ["keep.jpg", "inside.jpg"])
        model.settings.includeSubfolders = false
        try await waitForReview(model)
        model.organize()
        try await waitUntilDone(model)
        #expect(FileManager.default.fileExists(atPath: folder.root.path + "/Trip/inside.jpg"))
        #expect(FileManager.default.fileExists(atPath: folder.root.path + "/Trip/Day 1/deep.pdf"))
        #expect(FileManager.default.fileExists(atPath: folder.root.path + "/keep.jpg"))
        #expect(FileManager.default.fileExists(atPath: folder.root.path + "/Images/top.jpg"))
        #expect(model.outcome?.report.emptyFolders == [])
    }

    @Test func refusedFolderExplainsWhy() throws {
        let folder = try TestFolder()
        let model = try makeModel(folder)
        model.open(folder.home)
        #expect(model.phase == .pick)
        #expect(model.notice?.title == PathGuard.Rejection.home.title)
    }

    @Test func tickingKeepsTotalsRight() async throws {
        let folder = try TestFolder()
        for (name, bytes) in [("a.jpg", 10), ("b.jpg", 20), ("c.pdf", 5)] { try folder.file(name, bytes: bytes) }
        let model = try makeModel(folder)
        model.open(folder.root)
        try await waitForReview(model)
        let images = try #require(model.plan?.groups.first { $0.title == "Images" })
        #expect(model.selectedTotal == CategoryStats(count: 3, size: 35))
        #expect(model.tick(for: images) == .on)

        let bFile = try #require(model.files.first { $0.name == "b.jpg" }).id
        model.setIncluded(false, file: bFile, in: images)
        model.setIncluded(false, file: bFile, in: images)
        #expect(model.tick(for: images) == .mixed)
        #expect(model.selectedTotal == CategoryStats(count: 2, size: 15))

        // A file left out stays out when the arrangement changes.
        model.rule.first = .size
        try await waitForPlan(model)
        #expect(model.plan?.groups.map(\.title) == ["Small"])
        #expect(!model.isIncluded(bFile))
        #expect(model.selectedTotal == CategoryStats(count: 2, size: 15))

        let small = try #require(model.plan?.groups.first)
        model.setIncluded(false, group: small)
        #expect(model.selectedTotal == CategoryStats())
        model.setIncluded(true, group: small)
        #expect(model.selectedTotal == CategoryStats(count: 3, size: 35))
    }

    private func waitUntilDone(_ model: OrganizeViewModel) async throws {
        for _ in 0..<6000 where model.phase == .working { try await Task.sleep(for: .milliseconds(10)) }
        try #require(model.phase == .done)
    }

    @Test func organizeThenUndoFromTheDoneScreen() async throws {
        let folder = try TestFolder()
        for name in ["a.jpg", "Old/b.jpg", "c.pdf"] { try folder.file(name) }
        let before = try FileManager.default.subpathsOfDirectory(atPath: folder.root.path).sorted()
        let model = try makeModel(folder)
        #expect(!model.canOrganize)
        model.open(folder.root)
        try await waitForReview(model)
        let pdfs = try #require(model.plan?.groups.first { $0.title == "PDFs" })
        model.setIncluded(false, group: pdfs)

        model.organize()
        #expect(model.isBusy)
        // Nothing else may start while files are moving.
        model.open(folder.home)
        model.reset()
        model.organize()
        #expect(model.phase == .working)
        try await waitUntilDone(model)
        #expect(model.outcome?.report.count == 2)
        #expect(model.outcome?.report.emptyFolders == ["Old"])
        #expect(FileManager.default.fileExists(atPath: folder.root.path + "/c.pdf"))
        #expect(model.history.entries.count == 1)
        #expect(model.history.latestUndoable?.movedCount == 2)

        model.undoOutcome()
        try await waitUntilDone(model)
        #expect(model.outcome?.isUndo == true)
        #expect(model.outcome?.report.count == 2)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: folder.root.path).sorted() == before)
        #expect(model.history.latestUndoable == nil)
        #expect(!model.canUndoOutcome)

        // Home, from the result screen.
        #expect(model.canGoBack)
        model.goBack()
        #expect(model.phase == .pick)
        #expect(model.outcome == nil)
    }

    @Test func newerOrganizationsAreUndoneFirst() async throws {
        let folder = try TestFolder()
        for name in ["a.jpg", "b.pdf"] { try folder.file(name) }
        let model = try makeModel(folder)
        for first in [Arrangement.type, .size] {
            model.rule.first = first
            model.open(folder.root)
            try await waitForReview(model)
            model.organize()
            try await waitUntilDone(model)
        }
        let entries = model.history.entries
        #expect(entries.count == 2)
        #expect(model.history.blocker(of: entries[1])?.id == entries[0].id)
        #expect(await model.history.undo(entries[1]) == nil)
        #expect(await model.history.undo(entries[0])?.count == 2)
        #expect(await model.history.undo(entries[1])?.count == 2)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.root.path)) == ["a.jpg", "b.pdf"])

        // A relaunch reads the same history back from disk.
        let reloaded = try #require(UserDefaults(suiteName: "SortHubTests-flow")).self
        let fresh = folder.historyModel(reloaded)
        await fresh.load()
        #expect(fresh.entries == model.history.entries)
    }

    private func waitForPlan(_ model: OrganizeViewModel) async throws {
        for _ in 0..<500 where model.isPlanning { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!model.isPlanning)
    }

    @Test func rendersEveryScreen() async throws {
        let folder = try TestFolder()
        let counts = ["jpg": 48, "mov": 9, "mp3": 23, "txt": 17, "pdf": 31, "xlsx": 6, "key": 3, "zip": 12, "swift": 8, "dmg": 4, "ttf": 2, "qqq": 1]
        for (ext, count) in counts {
            for index in 0..<count { try folder.file("\(index % 3 == 0 ? "Old/" : "")\(ext) file \(index).\(ext)", bytes: 4_000 * (index + 3)) }
        }
        try folder.file("Old/jpg file 1.jpg", bytes: 9_000)
        try folder.file("Tool.app/Contents/Info.plist")
        // Spread the dates out so date folders have something to show.
        for (index, path) in try FileManager.default.subpathsOfDirectory(atPath: folder.root.path).enumerated() where path.contains(" file ") {
            let date = Date(timeIntervalSince1970: 1_735_000_000 + Double(index % 9) * 2_700_000)
            try FileManager.default.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: folder.root.path + "/" + path)
        }
        let model = try makeModel(folder)
        let output = FileManager.default.temporaryDirectory.appending(path: "SortHubScreens", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        func shot(_ name: String, _ section: AppSection = .organize, size: NSSize = NSSize(width: 1120, height: 740), delay: Duration = .milliseconds(1100)) async throws {
            try await render(RootView(section: .constant(section)), model, size, delay, to: output.appending(path: "\(name).png"))
        }
        try await shot("pick")
        try await shot("pick-small", size: NSSize(width: 940, height: 620))
        model.open(folder.root)
        try await waitForReview(model)
        #expect(model.isFreshScan)
        // Real scans are over too quickly to photograph, so show the same totals.
        try await render(ScanningView().frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.white).background { WindowBackground(palette: .organize) },
                         model, NSSize(width: 910, height: 740), .milliseconds(900), to: output.appending(path: "scanning.png"))
        try await shot("review-arriving", delay: .milliseconds(260))
        try await shot("review")
        #expect(!model.isFreshScan, "the entrance should play once")
        let images = try #require(model.plan?.groups.first)
        model.setIncluded(false, file: images.moves[1].file, in: images)
        model.setIncluded(false, group: try #require(model.plan?.groups.last { $0.title == "PDFs" }))
        model.open(images)
        try await shot("detail")
        model.closeGroup()
        try await shot("review-small", size: NSSize(width: 940, height: 620))
        model.rule = ArrangeRule(first: .date, second: .type)
        try await waitForPlan(model)
        try await shot("dates")
        try await shot("settings", .settings)
        try await shot("support", .support)
        try await shot("support-small", .support, size: NSSize(width: 940, height: 620))
        try await shot("history-empty", .history)

        model.rule = ArrangeRule()
        try await waitForPlan(model)
        model.organize()
        try await waitUntilDone(model)
        try await shot("done")
        // Files that can't move, to see how problems are explained.
        model.open(folder.root)
        try await waitForReview(model)
        for index in 0..<3 { try folder.file("extra \(index).jpg") }
        model.rescan()
        try await waitForReview(model)
        try FileManager.default.removeItem(atPath: folder.root.path + "/extra 0.jpg")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: folder.root.path + "/extra 1.jpg")
        model.organize()
        try await waitUntilDone(model)
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: folder.root.path + "/extra 1.jpg")
        try await shot("done-problems")
        _ = await model.history.undo(try #require(model.history.latestUndoable))
        try await shot("history", .history)

        model.reset()
        for index in 0..<30_000 { close(open(folder.root.path + "/bulk \(index).jpg", O_CREAT | O_WRONLY, 0o644)) }
        model.open(folder.root)
        try await waitForReview(model)
        model.organize()
        try await Task.sleep(for: .milliseconds(700))
        try await shot("working", delay: .milliseconds(500))
        #expect(model.isBusy, "finished before the picture was taken")
        model.stopOrganizing()
        try await waitUntilDone(model)
        #expect(model.outcome?.report.wasStopped == true)
        print("SCREENS \(output.path)")
    }

    private func render(_ view: some View, _ model: OrganizeViewModel, _ size: NSSize, _ delay: Duration, to url: URL) async throws {
        let host = NSHostingView(rootView: view.environment(model).environment(model.settings).environment(model.history))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: delay)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}
}
