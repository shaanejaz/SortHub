import Foundation
import Observation

/// The list of past organizations, and the one place undo is started from.
@MainActor @Observable
final class HistoryViewModel {
    struct Activity: Equatable {
        let id: HistoryEntry.ID
        var progress = MoveProgress()
    }

    private(set) var entries: [HistoryEntry] = []
    private(set) var activity: Activity?
    /// Result of the latest undo started from the History screen.
    var lastReport: MoveReport?
    var problem: String?

    let service: UndoManagerService
    private let folders: FolderAccess

    init(folders: FolderAccess, service: UndoManagerService = UndoManagerService()) {
        self.folders = folders
        self.service = service
    }

    func load() async {
        let service = service
        entries = await Task.detached { service.entriesAfterLaunch() }.value
    }

    func record(_ entry: HistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        if entry.movedCount > 0 || entry.state == .undone { entries.insert(entry, at: 0) }
        entries.sort { $0.date > $1.date }
    }

    func forget(_ entry: HistoryEntry) {
        guard activity?.id != entry.id else { return }
        service.remove(entry.id)
        entries.removeAll { $0.id == entry.id }
    }

    /// What ⌘Z would undo.
    var latestUndoable: HistoryEntry? { entries.first(where: \.canUndo) }

    /// A later organization of the same files that has to be undone first,
    /// or files would be looked for in the wrong place.
    func blocker(of entry: HistoryEntry) -> HistoryEntry? {
        entries.last { $0.canUndo && $0.date > entry.date && Self.overlaps($0.folderPath, entry.folderPath) }
    }

    static func overlaps(_ a: String, _ b: String) -> Bool { a == b || a.hasPrefix(b + "/") || b.hasPrefix(a + "/") }

    /// Returns `nil` if the undo couldn't start.
    func undo(_ entry: HistoryEntry) async -> MoveReport? {
        guard activity == nil, entry.canUndo, blocker(of: entry) == nil else { return nil }
        activity = Activity(id: entry.id)
        defer { activity = nil }
        guard let url = await openFolder(of: entry) else { return nil }
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }

        for await event in service.undo(entry, root: url.path) {
            switch event {
            case .progress(let progress): activity?.progress = progress
            case .finished(let report):
                record(report.entry)
                return report
            }
        }
        return nil
    }

    /// The saved bookmark finds the folder even if it was renamed. If access
    /// has lapsed, asks for that same folder again.
    private func openFolder(of entry: HistoryEntry) async -> URL? {
        var isStale = false
        if let bookmark = entry.bookmark,
           let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale) { return url }
        if let url = folders.reopen(path: entry.folderPath) { return url }
        let last = URL(filePath: entry.folderPath, directoryHint: .isDirectory)
        guard let chosen = await folders.chooseFolder(startingAt: last) else { return nil }
        guard PathGuard.canonical(chosen.path) == PathGuard.canonical(entry.folderPath) else {
            problem = "To undo this, choose “\(entry.folderName)” in \((entry.folderPath as NSString).deletingLastPathComponent)."
            return nil
        }
        return chosen
    }
}
