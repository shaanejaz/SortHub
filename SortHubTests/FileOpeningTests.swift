import AppKit
import SwiftUI
import Testing
@testable import SortHub

extension WindowTests {
@MainActor
struct FileOpeningTests {
    @MainActor private final class Log { var opened: [String] = [], revealed: [String] = [] }

    /// Counts as active without taking focus from whoever is using the Mac.
    /// Otherwise macOS spends the first click on bringing the window forward.
    private final class ActiveWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    @Test func runnableFilesAreShownNotRun() throws {
        let folder = try TestFolder()
        #expect(FileOpener.action(for: try folder.file("photo.jpg")) == .open)
        #expect(FileOpener.action(for: try folder.file("setup.command")) == .reveal)
        #expect(FileOpener.action(for: try folder.file("README")) == .open)
        let program = try folder.file("program")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        #expect(FileOpener.action(for: program) == .reveal)
        #expect(FileOpener.action(for: folder.root.appending(path: "gone.txt")) == .missing)
    }

    /// Sends real mouse events to the real list, with opening stubbed out.
    @Test func clickingARowOpensThatFile() async throws {
        let folder = try TestFolder()
        for name in ["a.jpg", "b.jpg", "c.jpg"] { try folder.file(name) }
        let defaults = try #require(UserDefaults(suiteName: "SortHubTests-open"))
        defaults.removePersistentDomain(forName: "SortHubTests-open")
        let log = Log()
        let model = OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: folder.historyModel(defaults), scanner: folder.scanner,
                                      opener: FileOpener(open: { log.opened.append($0.lastPathComponent) }, reveal: { log.revealed.append($0.lastPathComponent) }), pace: .none)
        model.open(folder.root)
        for _ in 0..<500 where model.phase != .review { try await Task.sleep(for: .milliseconds(10)) }
        model.open(try #require(model.plan?.groups.first))

        // The smallest window allowed, where columns are most likely to be cut off.
        let host = NSHostingView(rootView: RootView(section: .constant(.organize)).environment(model).environment(model.settings).environment(model.history))
        let window = ActiveWindow(contentRect: NSRect(x: -5000, y: -5000, width: 940, height: 620), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(1))

        let table = try #require(findTable(in: host))
        let visible = try #require(table.enclosingScrollView).contentSize.width
        #expect(table.numberOfRows == 3)
        #expect(table.rect(ofColumn: table.numberOfColumns - 1).maxX <= visible)

        func click(_ row: Int, column: Int = 1, _ flags: NSEvent.ModifierFlags = []) async throws {
            let cell = table.frameOfCell(atColumn: column, row: row)
            let point = table.convert(NSPoint(x: cell.midX, y: cell.midY), to: nil)
            func event(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            // The list waits for the button to come up, so queue that first.
            NSApp.postEvent(try event(.leftMouseUp), atStart: false)
            window.sendEvent(try event(.leftMouseDown))
            try await Task.sleep(for: .milliseconds(200))
        }

        try await click(1)
        #expect(log.opened == ["b.jpg"])
        try await click(2, column: 3)
        #expect(log.opened == ["b.jpg", "c.jpg"])
        // Command-click only adds to the selection.
        try await click(0, .command)
        #expect(log.opened.count == 2)
        #expect(table.selectedRowIndexes == [0, 2])
        // The checkbox ticks without opening.
        try await click(0, column: 0)
        #expect(log.opened.count == 2)
        #expect(model.selectedTotal.count == 1)

        try FileManager.default.removeItem(at: folder.root.appending(path: "b.jpg"))
        try await click(1)
        #expect(log.opened.count == 2)
        #expect(model.notice?.isAboutFolder == false)
    }

    private func findTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView, table.accessibilityLabel() == "Files" { return table }
        return view.subviews.lazy.compactMap { findTable(in: $0) }.first
    }
}
}
