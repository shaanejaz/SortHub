import Foundation
@testable import SortHub

/// A throwaway home folder. Tests run inside SortHub's sandbox, so they have
/// no access to real user folders even by mistake.
final class TestFolder {
    /// How many folders of 1,000 files the large tests use. 100,000 files keep
    /// a Mac busy for minutes, so that size is only used when asked for, with
    /// TEST_RUNNER_FULL_SIZE=1 in front of the test command.
    static let groups = ProcessInfo.processInfo.environment["FULL_SIZE"] == nil ? 5 : 100
    static let manyFiles = groups * 1000

    let home: URL
    let root: URL

    init() throws {
        // Spotlight skips ".noindex" folders. Otherwise it would spend minutes
        // indexing 100,000 files that are about to be deleted.
        home = FileManager.default.temporaryDirectory.appending(path: "SortHubTests-\(UUID().uuidString).noindex", directoryHint: .isDirectory)
        root = home.appending(path: "Messy", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    var scanner: FileScanner { FileScanner(pathGuard: PathGuard(home: home.path)) }

    /// A private history, so tests never touch the real one.
    @MainActor func historyModel(_ defaults: UserDefaults) -> HistoryViewModel {
        HistoryViewModel(folders: FolderAccess(defaults: defaults), service: UndoManagerService(directory: home.appending(path: "History", directoryHint: .isDirectory)))
    }

    @discardableResult
    func file(_ path: String, bytes: Int = 1) throws -> URL {
        let url = root.appending(path: path, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 65, count: bytes).write(to: url)
        return url
    }

    struct ScanResult {
        var items: [FileItem] = []
        var batches = 0
        var firstBatch: Duration?
        var summary: ScanSummary?
        var failure: ScanFailure?
        var names: Set<String> { Set(items.map(\.name)) }
    }

    func scan(_ options: ScanOptions = ScanOptions()) async -> ScanResult {
        var result = ScanResult()
        let start = ContinuousClock.now
        for await event in scanner.scan(root, options: options) {
            switch event {
            case .batch(let items):
                result.firstBatch = result.firstBatch ?? (.now - start)
                result.batches += 1
                result.items += items
            case .finished(let summary): result.summary = summary
            case .failed(let failure): result.failure = failure
            }
        }
        return result
    }
}
