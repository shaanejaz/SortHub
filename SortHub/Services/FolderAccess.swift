import AppKit
import Observation

/// Everyday folders offered as one-click shortcuts.
enum QuickFolder: String, CaseIterable, Identifiable {
    case downloads = "Downloads", desktop = "Desktop", documents = "Documents"

    var id: String { rawValue }
    var symbolName: String {
        switch self {
        case .downloads: "arrow.down.circle.fill"
        case .desktop: "menubar.dock.rectangle"
        case .documents: "doc.on.doc.fill"
        }
    }
    var url: URL { URL(filePath: PathGuard.realHome, directoryHint: .isDirectory).appending(path: rawValue, directoryHint: .isDirectory) }
}

struct RecentFolder: Codable, Identifiable, Equatable, Sendable {
    let path: String
    var bookmark: Data
    var lastUsed: Date

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var displayLocation: String {
        let parent = (path as NSString).deletingLastPathComponent
        let home = PathGuard.realHome
        if parent == home { return "~" }
        return parent.hasPrefix(home + "/") ? "~" + parent.dropFirst(home.count) : parent
    }
}

/// Asks for folders and remembers them with security-scoped bookmarks, the
/// only way a sandboxed app keeps access between launches.
@MainActor @Observable
final class FolderAccess {
    private(set) var recents: [RecentFolder]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var active: URL?
    private static let storageKey = "recentFolders"
    private static let limit = 8

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recents = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([RecentFolder].self, from: $0) } ?? []
    }

    /// Shows the open panel, starting in `directory` when given.
    func chooseFolder(startingAt directory: URL? = nil) async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Choose"
        panel.message = directory.map { "Allow SortHub to look through “\($0.lastPathComponent)”. Nothing moves until you say so." }
            ?? "Choose a folder to sort. Nothing moves until you say so."
        panel.directoryURL = directory
        return await panel.begin() == .OK ? panel.url : nil
    }

    /// Reopens a remembered folder, or `nil` if access has lapsed.
    func reopen(path: String) -> URL? {
        guard let index = recents.firstIndex(where: { $0.path == path }) else { return nil }
        var isStale = false
        return try? URL(resolvingBookmarkData: recents[index].bookmark, options: .withSecurityScope,
                        relativeTo: nil, bookmarkDataIsStale: &isStale)
    }

    /// Holds access to `url` until another folder is activated.
    func activate(_ url: URL) {
        active?.stopAccessingSecurityScopedResource()
        active = url.startAccessingSecurityScopedResource() ? url : nil
    }

    func remember(_ url: URL) {
        guard let bookmark = try? url.bookmarkData(options: .withSecurityScope) else { return }
        recents.removeAll { $0.path == url.path }
        recents.insert(RecentFolder(path: url.path, bookmark: bookmark, lastUsed: .now), at: 0)
        // Shortcut folders keep their bookmark, or they'd start asking again.
        let shortcuts = Set(QuickFolder.allCases.map(\.url.path))
        var kept = 0
        recents = recents.filter { recent in
            kept += 1
            return kept <= Self.limit || shortcuts.contains(recent.path)
        }
        save()
    }

    func forget(_ recent: RecentFolder) {
        recents.removeAll { $0.id == recent.id }
        save()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(recents), forKey: Self.storageKey)
    }
}
