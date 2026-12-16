import Foundation

/// Keeps the history of organizations on disk and reverses them.
///
/// Each one has a folder in Application Support holding `entry.json`, the
/// summary, and `moves.jsonl`, the log of every move.
struct UndoManagerService: Sendable {
    let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "SortHub/History", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    private func folder(_ id: UUID) -> URL { directory.appending(path: id.uuidString, directoryHint: .isDirectory) }
    private func entryURL(_ id: UUID) -> URL { folder(id).appending(path: "entry.json", directoryHint: .notDirectory) }
    func journalURL(_ id: UUID) -> URL { folder(id).appending(path: "moves.jsonl", directoryHint: .notDirectory) }

    func save(_ entry: HistoryEntry) throws {
        try FileManager.default.createDirectory(at: folder(entry.id), withIntermediateDirectories: true)
        try JSONEncoder().encode(entry).write(to: entryURL(entry.id), options: .atomic)
    }

    /// Forgets an organization. The organized files are not touched.
    func remove(_ id: UUID) { try? FileManager.default.removeItem(at: folder(id)) }

    /// All organizations, newest first.
    func entries() -> [HistoryEntry] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder in
            UUID(uuidString: folder.lastPathComponent).flatMap { id in
                (try? Data(contentsOf: entryURL(id))).flatMap { try? JSONDecoder().decode(HistoryEntry.self, from: $0) }
            }
        }
        .sorted { $0.date > $1.date }
    }

    /// Like `entries()`, after closing off any the app was in the middle of
    /// when it last stopped. Call once at launch.
    func entriesAfterLaunch() -> [HistoryEntry] {
        entries().compactMap { entry in
            guard entry.state == .running else { return entry }
            let records = MoveJournal.read(journalURL(entry.id)).records
            // Moves caught mid-way count as done here. Undo checks each one.
            let moved = records.filter { $0.status == .done || $0.status == .pending }
            guard !moved.isEmpty else { remove(entry.id); return nil }
            var entry = entry
            entry.state = .finished
            entry.wasInterrupted = true
            entry.movedCount = moved.count
            entry.size = moved.reduce(0) { $0 + $1.size }
            entry.folderCount = Set(moved.map { ($0.to as NSString).deletingLastPathComponent }).count
            try? save(entry)
            return entry
        }
    }

    /// Puts every file back. Safe to run again if it was cut short.
    func undo(_ entry: HistoryEntry, root: String) -> AsyncStream<MoveEvent> {
        AsyncStream { continuation in
            Task.detached(priority: .userInitiated) {
                continuation.yield(.finished(reverse(entry, root: root) { continuation.yield(.progress($0)) }))
                continuation.finish()
            }
        }
    }

    private func reverse(_ entry: HistoryEntry, root: String, report progress: (MoveProgress) -> Void) -> MoveReport {
        var report = MoveReport(entry: entry)
        let (records, folders) = MoveJournal.read(journalURL(entry.id))
        // Newest first, so renamed files return in the right order.
        let todo = records.filter { $0.status == .done || $0.status == .pending }.reversed()
        var state = MoveProgress(done: 0, total: todo.count)
        progress(state)
        guard !todo.isEmpty else { return report }
        guard let journal = try? MoveJournal(url: journalURL(entry.id)) else {
            report.failures = todo.map { MoveFailure(path: $0.to, problem: .noLog) }
            return report
        }

        let clock = ContinuousClock()
        var lastReport = clock.now
        var finished: [Int] = []
        let finder = RenamedFileFinder(root: root, records: Array(todo))
        for record in todo {
            switch putBack(record, root: root, finder: finder) {
            case .success(let restored):
                report.count += 1
                report.size += record.size
                if let restored {
                    if restored.name != restored.wanted { report.renamedCount += 1 }
                    if restored.wasRenamed { report.keptNameCount += 1 }
                }
                finished.append(record.id)
            case .failure(.missing):
                // A move that never happened isn't a missing file.
                if record.status == .done { report.failures.append(MoveFailure(path: record.to, problem: .missing)) }
                finished.append(record.id)
            case .failure(let problem):
                report.failures.append(MoveFailure(path: record.to, problem: problem))
            }
            state.done += 1
            if finished.count >= 256 {
                try? journal.undone(finished)
                try? journal.flush()
                finished.removeAll(keepingCapacity: true)
            }
            let now = clock.now
            if now - lastReport > .milliseconds(60) { progress(state); lastReport = now }
        }
        try? journal.undone(finished)
        try? journal.flush()

        for folder in folders.sorted(by: { $0.utf8.count > $1.utf8.count }) { DiskOperations.removeIfEmpty(root + "/" + folder) }

        // Anything that couldn't go back yet can be tried again later.
        let remaining = report.failures.filter { $0.problem != .missing }.count
        report.entry.movedCount = remaining
        report.entry.state = remaining == 0 ? .undone : .finished
        try? save(report.entry)
        progress(state)
        return report
    }

    private struct Restored {
        /// The name it has now, and the one it should have had.
        let name: String, wanted: String
        /// Someone gave it a new name after it was sorted.
        let wasRenamed: Bool
    }

    /// Returns `nil` for a file that was already back.
    private func putBack(_ record: MoveRecord, root: String, finder: RenamedFileFinder) -> Result<Restored?, MoveProblem> {
        let original = root + "/" + record.from
        var current = root + "/" + record.to
        let found = DiskOperations.info(current)
        // A finished move is trusted even if the file was since edited, which
        // often replaces it. An unfinished one must be the very same file: the
        // name may belong to something else.
        var isOurs = found?.isFile == true && (record.status == .done || found?.inode == record.inode)
        var newName: String?
        if found?.inode != record.inode {
            // Not the file that was put there, or nothing at all. An undo cut
            // short may have put it back already.
            if finder.isReliable, DiskOperations.info(original)?.inode == record.inode { return .success(nil) }
            if let name = finder.newName(of: record) {
                newName = name
                current = (current as NSString).deletingLastPathComponent + "/" + name
                isOurs = true
            } else if let found, finder.belongsToAnother(found.inode, than: record) { isOurs = false }
        }
        guard isOurs else {
            // An earlier undo may have moved it just before being cut short.
            return DiskOperations.info(original)?.inode == record.inode ? .success(nil) : .failure(.missing)
        }
        do {
            let folder = (record.from as NSString).deletingLastPathComponent
            try DiskOperations.makeFolder(folder, in: root) { _ in }
            let parent = folder.isEmpty ? root : root + "/" + folder
            let wanted = newName ?? (record.from as NSString).lastPathComponent
            let name = try DiskOperations.moveNumbering(current, toFolder: parent, name: wanted) { _ in }
            if let added = record.added { DiskOperations.setDateAdded(added, parent + "/" + name) }
            return .success(Restored(name: name, wanted: wanted, wasRenamed: newName != nil))
        } catch { return .failure(error as? MoveProblem ?? .other) }
    }
}

/// Finds sorted files that were renamed since, by the number the disk gives
/// each file. Looks only in the folder a file was sorted into, and never
/// guesses: without an exact match there is no answer.
private final class RenamedFileFinder {
    private let root: String
    /// Which moves each file on the list came from. Hard links share a number.
    private let owners: [UInt64: [MoveRecord]]
    /// Files by number, for each folder looked into so far.
    private var folders: [String: [UInt64: [String]]] = [:]
    let isReliable: Bool

    init(root: String, records: [MoveRecord]) {
        self.root = root
        // Only these keep a file's number for life. USB sticks and network
        // disks may hand it to another file.
        isReliable = ["apfs", "hfs"].contains(DiskOperations.fileSystem(root))
        owners = isReliable ? Dictionary(grouping: records, by: \.inode) : [:]
    }

    /// The file's current name, if it's still in its folder under another one.
    func newName(of record: MoveRecord) -> String? {
        guard isReliable else { return nil }
        let folder = (record.to as NSString).deletingLastPathComponent
        let candidates = contents(of: folder)[record.inode] ?? []
        let names = candidates.filter { name in
            let path = folder + "/" + name
            // Another hard link to it that has a move of its own.
            if owners[record.inode]?.contains(where: { $0.id != record.id && $0.to == path }) == true { return false }
            // The list may be out of date by now.
            let info = DiskOperations.info(root + "/" + path)
            return info?.isFile == true && info?.inode == record.inode
        }
        return names.count == 1 ? names[0] : nil
    }

    /// Whether a file is known to have come from a different move.
    func belongsToAnother(_ inode: UInt64, than record: MoveRecord) -> Bool {
        owners[inode]?.contains { $0.id != record.id } == true
    }

    private func contents(of folder: String) -> [UInt64: [String]] {
        if let known = folders[folder] { return known }
        let files = DiskOperations.filesByNumber(in: folder, root: root)
        folders[folder] = files
        return files
    }
}
