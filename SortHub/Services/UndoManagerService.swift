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
        for record in todo {
            switch putBack(record, root: root) {
            case .success(let name):
                report.count += 1
                report.size += record.size
                if let name, name != (record.from as NSString).lastPathComponent { report.renamedCount += 1 }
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

    /// Returns the name used, or `nil` if the file was already back.
    private func putBack(_ record: MoveRecord, root: String) -> Result<String?, MoveProblem> {
        let current = root + "/" + record.to, original = root + "/" + record.from
        let found = DiskOperations.info(current)
        // A finished move is trusted even if the file was since edited, which
        // often replaces it. An unfinished one must be the very same file: the
        // name may belong to something else.
        let isOurs = found?.isFile == true && (record.status == .done || found?.inode == record.inode)
        guard isOurs else {
            // An earlier undo may have moved it just before being cut short.
            return DiskOperations.info(original)?.inode == record.inode ? .success(nil) : .failure(.missing)
        }
        do {
            let folder = (record.from as NSString).deletingLastPathComponent
            try DiskOperations.makeFolder(folder, in: root) { _ in }
            let parent = folder.isEmpty ? root : root + "/" + folder
            let name = try DiskOperations.moveNumbering(current, toFolder: parent, name: (record.from as NSString).lastPathComponent) { _ in }
            if let added = record.added { DiskOperations.setDateAdded(added, parent + "/" + name) }
            return .success(name)
        } catch { return .failure(error as? MoveProblem ?? .other) }
    }
}
