import AppKit
import SwiftUI
import Testing
@testable import SortHub

extension WindowTests {
/// Puts thousands of files on screen and measures the longest time the main thread
/// is unavailable, which is what a person feels as a freeze.
@MainActor @Suite(.serialized)
struct ResponsivenessTests {
    /// Runs on the main actor and records the biggest gap between its ticks.
    @MainActor private final class Heartbeat {
        private(set) var longest = Duration.zero
        private var task: Task<Void, Never>?

        func start() {
            task = Task { @MainActor [weak self] in
                var last = ContinuousClock.now
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(2))
                    let now = ContinuousClock.now
                    if let self { self.longest = max(self.longest, now - last) }
                    last = now
                }
            }
        }
        func take() -> Duration { defer { longest = .zero }; return longest }
        func stop() { task?.cancel() }
    }

    @Test func staysResponsiveWithManyFiles() async throws {
        let folder = try TestFolder()
        for group in 0..<TestFolder.groups {
            let directory = folder.root.path + "/Group \(group)"
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            for index in 0..<1000 {
                // 90% of them share one category, the worst case for the list.
                close(open("\(directory)/file \(group * 1000 + index).\(index % 10 == 0 ? "pdf" : "jpg")", O_CREAT | O_WRONLY, 0o644))
            }
        }
        let defaults = try #require(UserDefaults(suiteName: "SortHubTests-speed"))
        defaults.removePersistentDomain(forName: "SortHubTests-speed")
        let model = OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: folder.historyModel(defaults), scanner: folder.scanner, pace: .none)

        let host = NSHostingView(rootView: RootView(section: .constant(.organize)).environment(model).environment(model.settings).environment(model.history))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1120, height: 740), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(1))

        let heartbeat = Heartbeat()
        heartbeat.start()
        defer { heartbeat.stop() }
        func measure(_ name: String, _ action: () -> Void, until done: () -> Bool) async throws {
            _ = heartbeat.take()
            let start = ContinuousClock.now
            action()
            while !done() {
                try #require(ContinuousClock.now - start < .seconds(90), "\(name) never finished")
                try await Task.sleep(for: .milliseconds(5))
            }
            let finished = ContinuousClock.now - start
            try await Task.sleep(for: .milliseconds(700))
            let stall = heartbeat.take()
            print("PERF ui \(name): done in \(finished), longest stall \(stall)")
            #expect(stall < .milliseconds(400), "\(name) froze the window")
        }

        try await measure("scan and plan", { model.open(folder.root) }, until: { model.phase == .review })
        #expect(model.plan?.moveCount == TestFolder.manyFiles)
        let images = try #require(model.plan?.groups.first)
        try await measure("open list", { model.open(images) }, until: { model.rows.count == TestFolder.manyFiles * 9 / 10 })
        let firstByName = model.rows.first?.id
        try await measure("sort by name, descending", { model.sort(by: PreviewSort(key: .name, ascending: false)) }, until: { model.rows.first?.id != firstByName })
        let table = try #require(Self.findTable(in: host))
        #expect(table.numberOfRows == TestFolder.manyFiles * 9 / 10)
        // Header clicks and the view model must agree on the order.
        table.sortDescriptors = [NSSortDescriptor(key: "size", ascending: true)]
        #expect(model.sort == PreviewSort(key: .size, ascending: true))
        try await measure("untick one", { model.setIncluded(false, file: model.rows[0].id, in: images) }, until: { true })
        try await measure("untick all", { model.setIncluded(false, group: images) }, until: { true })
        #expect(model.selectedTotal.count == TestFolder.manyFiles / 10)
        model.setIncluded(true, group: images)
        try await measure("rearrange by size", { model.closeGroup(); model.rule.first = .size }, until: { !model.isPlanning })
        try await measure("organize", { model.organize() }, until: { model.phase == .done })
        #expect(model.outcome?.report.count == TestFolder.manyFiles)
        try await measure("undo", { model.undoOutcome() }, until: { model.phase == .done })
        #expect(model.outcome?.report.count == TestFolder.manyFiles)
    }

    /// A small folder at normal speed, where the screens follow each other
    /// quickly and any hitch shows.
    @Test func movesSmoothlyFromScreenToScreen() async throws {
        let folder = try TestFolder()
        for name in ["jpg", "mov", "mp3", "txt", "pdf", "xlsx", "key", "zip", "swift", "dmg", "ttf", "qqq"] {
            for copy in 0..<30 { try folder.file("\(name) \(copy).\(name)") }
        }
        let defaults = try #require(UserDefaults(suiteName: "SortHubTests-smooth"))
        defaults.removePersistentDomain(forName: "SortHubTests-smooth")
        let model = OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: folder.historyModel(defaults), scanner: folder.scanner, pace: .standard)
        await PaperArt.prepare(width: FolderArtwork.paperWidth, scale: 2)
        _ = StormRenderer.shared
        let host = NSHostingView(rootView: RootView(section: .constant(.organize)).environment(model).environment(model.settings).environment(model.history))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1120, height: 740), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(1))

        let heartbeat = Heartbeat()
        heartbeat.start()
        defer { heartbeat.stop() }
        func step(_ name: String, atLeast shortest: Duration, _ action: () -> Void, until phase: OrganizeViewModel.Phase) async throws {
            let start = ContinuousClock.now
            _ = heartbeat.take()
            action()
            try await Task.sleep(for: .milliseconds(450))
            let entering = heartbeat.take()
            while model.phase != phase {
                try #require(ContinuousClock.now - start < .seconds(20))
                try await Task.sleep(for: .milliseconds(5))
            }
            let shown = ContinuousClock.now - start
            let staying = heartbeat.take()
            try await Task.sleep(for: .milliseconds(900))
            print("PERF smooth \(name): shown for \(shown), longest stall entering \(entering), staying \(staying), leaving \(heartbeat.take())")
            #expect(shown >= shortest, "\(name) only flashed by")
            #expect(max(entering, staying) < .milliseconds(250))
        }
        try await step("scan", atLeast: .milliseconds(1350), { model.open(folder.root) }, until: .review)
        try await step("sort", atLeast: .seconds(4.5), { model.organize() }, until: .done)
        #expect(model.outcome?.report.count == 360)
        try await step("undo", atLeast: .seconds(4.5), { model.undoOutcome() }, until: .done)
        #expect(model.outcome?.report.count == 360)
    }

    private static func findTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView, table.accessibilityLabel() == "Files" { return table }
        return view.subviews.lazy.compactMap(findTable).first
    }

    @Test func sortsNamesTheWayFinderDoes() {
        let names = ["file 10", "File 2", "file 1", "éclair", "eclipse", "Zebra", "apple", "file 02", "10 a", "9 b", "file"]
        let sorted = names.map { ($0, NameKey($0)) }.sorted { $0.1 < $1.1 }.map(\.0)
        #expect(sorted.filter { $0 != "file 02" } == ["9 b", "10 a", "apple", "éclair", "eclipse", "file", "file 1", "File 2", "file 10", "Zebra"])
        // Must be a strict order, or sorting could crash or shuffle.
        for a in names { for b in names { #expect(!(NameKey(a) < NameKey(b) && NameKey(b) < NameKey(a))) } }
    }

    @Test func sortsRowsBothWays() {
        let rows = [(0, "b", 5), (1, "a", 9), (2, "c", 5)].map { id, name, size in
            PreviewRow(id: id, name: name, newName: nil, origin: "", destination: "", size: Int64(size), date: Date(timeIntervalSince1970: Double(size)), category: .others)
        }
        func ids(_ key: PreviewSort.Key, _ ascending: Bool) -> [Int] { PreviewSorter.sort(rows, by: PreviewSort(key: key, ascending: ascending)).map(\.id) }
        #expect(ids(.name, true) == [1, 0, 2])
        #expect(ids(.name, false) == [2, 0, 1])
        #expect(ids(.size, true) == [0, 2, 1])
        #expect(ids(.size, false) == [1, 0, 2])
        #expect(ids(.date, false) == [1, 0, 2])
    }
}
}
