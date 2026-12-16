import Foundation
import os

/// Asks a running move to finish the current file and stop.
final class StopSignal: Sendable {
    private let flag = OSAllocatedUnfairLock(initialState: false)
    var isStopped: Bool { flag.withLock { $0 } }
    func stop() { flag.withLock { $0 = true } }
}

/// Everything needed to carry out a reviewed plan.
struct MoveJob: Sendable {
    let root: String
    let bookmark: Data?
    let plan: MovePlan
    let files: [FileItem]
    /// Unticked files, by scan index.
    let excluded: [Bool]
}

/// Carries out a plan, one file at a time, logging as it goes.
struct FileMover: Sendable {
    let history: UndoManagerService
    var pathGuard = PathGuard()

    /// Moves per log write. Larger is faster; smaller leaves less to work out
    /// after a crash.
    private static let batchSize = 1024

    /// The work continues even if nobody is listening. Use `stop` to end it.
    func run(_ job: MoveJob, stop: StopSignal = StopSignal()) -> AsyncStream<MoveEvent> {
        AsyncStream { continuation in
            Task.detached(priority: .userInitiated) {
                continuation.yield(.finished(execute(job, stop: stop) { continuation.yield(.progress($0)) }))
                continuation.finish()
            }
        }
    }

    private func execute(_ job: MoveJob, stop: StopSignal, report progress: (MoveProgress) -> Void) -> MoveReport {
        let root = job.root
        let moves = job.plan.groups.flatMap(\.moves).filter { !job.excluded[$0.file] }
        var counts: [FileCategory: Int] = [:]
        for move in moves { counts[job.files[move.file].category, default: 0] += 1 }
        let entry = HistoryEntry(id: UUID(), date: .now, folderPath: root, bookmark: job.bookmark, arrangement: job.plan.rule.summary,
                                 categories: counts.sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }.prefix(3).map(\.key))
        var report = MoveReport(entry: entry)
        func relative(_ file: FileItem) -> String {
            file.directory == root ? file.name : file.directory.dropFirst(root.count + 1) + "/" + file.name
        }
        func fail(_ remaining: some Sequence<PlannedMove>, _ problem: MoveProblem) {
            report.failures += remaining.map { MoveFailure(path: relative(job.files[$0.file]), problem: problem) }
        }

        guard pathGuard.rejection(for: URL(filePath: root, directoryHint: .isDirectory)) == nil else {
            fail(moves, .permission)
            return report
        }
        // No log, no moves: without it there would be no way back.
        let journal: MoveJournal
        do {
            try history.save(entry)
            journal = try MoveJournal(url: history.journalURL(entry.id))
        } catch {
            fail(moves, .noLog)
            history.remove(entry.id)
            return report
        }

        var state = MoveProgress(done: 0, total: moves.count)
        var folderProblems: [Int: MoveProblem?] = [:]
        var created: [String] = []
        var usedFolders: Set<Int> = []
        let clock = ContinuousClock()
        var lastReport = clock.now
        progress(state)

        var position = 0
        while position < moves.count {
            if stop.isStopped { report.wasStopped = true; break }
            let batch = moves[position..<min(position + Self.batchSize, moves.count)]
            var ready: [(move: PlannedMove, record: MoveRecord)] = []
            var failed: [Int] = []
            var done: [Int] = []
            do {
                for move in batch {
                    let file = job.files[move.file]
                    let folder = job.plan.folders[move.folder]
                    if folderProblems[move.folder] == nil {
                        do {
                            try DiskOperations.makeFolder(folder, in: root) { try journal.createdFolder($0); created.append($0) }
                            folderProblems[move.folder] = .some(nil)
                        } catch let problem as MoveProblem { folderProblems[move.folder] = problem }
                    }
                    if case .some(.some(let problem)) = folderProblems[move.folder] { fail([move], problem); continue }
                    guard let info = DiskOperations.info(file.path), info.isFile else { fail([move], .missing); continue }
                    let record = MoveRecord(id: move.file, from: relative(file), to: folder + "/" + (move.newName ?? file.name),
                                            inode: info.inode, added: file.added, size: file.size)
                    try journal.plan(record)
                    ready.append((move, record))
                }
                try journal.flush(durably: true)
            } catch {
                // The log can't be written, so nothing in this batch may move.
                fail(moves[position...], .noLog)
                break
            }

            var logFailed = false
            for (move, record) in ready {
                if stop.isStopped { failed.append(record.id); continue }
                let file = job.files[move.file]
                let folder = job.plan.folders[move.folder]
                let wanted = move.newName ?? file.name
                do {
                    let used = try DiskOperations.moveNumbering(file.path, toFolder: root + "/" + folder, name: wanted) { name in
                        var renamed = record
                        renamed.to = folder + "/" + name
                        do {
                            try journal.plan(renamed)
                            try journal.flush()
                        } catch { throw MoveProblem.noLog }
                    }
                    if let added = file.added { DiskOperations.setDateAdded(added, root + "/" + folder + "/" + used) }
                    done.append(record.id)
                    usedFolders.insert(move.folder)
                    report.count += 1
                    report.size += file.size
                    if used != file.name { report.renamedCount += 1 }
                } catch {
                    failed.append(record.id)
                    fail([move], error as? MoveProblem ?? .other)
                }
                state.done += 1
                let now = clock.now
                if now - lastReport > .milliseconds(60) { progress(state); lastReport = now }
            }
            do {
                try journal.done(done)
                try journal.failed(failed)
                try journal.flush()
            } catch { logFailed = true }
            position += batch.count
            if logFailed {
                fail(moves[position...], .noLog)
                break
            }
        }

        // Folders made for files that then couldn't be moved.
        for folder in created.reversed() { DiskOperations.removeIfEmpty(root + "/" + folder) }

        report.emptyFolders = emptiedFolders(job, moves)
        report.entry.state = .finished
        report.entry.movedCount = report.count
        report.entry.size = report.size
        report.entry.folderCount = usedFolders.count
        if report.count == 0 { history.remove(entry.id) } else { try? history.save(report.entry) }
        state.done = report.wasStopped ? state.done : state.total
        progress(state)
        return report
    }

    /// Folders that held moved files and now hold nothing. Only the topmost of
    /// nested ones are listed.
    private func emptiedFolders(_ job: MoveJob, _ moves: [PlannedMove]) -> [String] {
        let destinations = Set(job.plan.folders.flatMap { folder -> [String] in
            let parts = folder.split(separator: "/")
            return parts.indices.map { ConflictNamer.key(parts[...$0].joined(separator: "/")) }
        })
        var candidates: Set<String> = []
        for directory in Set(moves.map { job.files[$0.file].directory }) where directory != job.root {
            var path = String(directory.dropFirst(job.root.count + 1))
            while !path.isEmpty, candidates.insert(path).inserted { path = (path as NSString).deletingLastPathComponent }
        }
        var empty: [String] = []
        for path in candidates.sorted(by: { $0.utf8.count < $1.utf8.count }) {
            if destinations.contains(ConflictNamer.key(path)) || empty.contains(where: { path.hasPrefix($0 + "/") }) { continue }
            if DiskOperations.isHollow(job.root + "/" + path) { empty.append(path) }
        }
        return empty.sorted()
    }
}

/// Puts empty leftover folders in the Trash, never anything else.
struct EmptyFolderCleaner: Sendable {
    var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// Returns the folders that couldn't be moved to the Trash.
    func clean(_ folders: [String], in root: String) -> [String] {
        folders.filter { folder in
            let path = root + "/" + folder
            // Something may have been saved there since the list was made.
            guard DiskOperations.info(path)?.isFolder == true, DiskOperations.isHollow(path) else { return true }
            do { try trash(URL(filePath: path, directoryHint: .isDirectory)); return false } catch { return true }
        }
    }
}
