import Foundation

/// One planned move and what became of it. Paths are relative to the chosen
/// folder, so undo still works if that folder is renamed or moved.
struct MoveRecord: Equatable, Sendable {
    enum Status: Sendable { case pending, done, failed, undone }

    let id: Int
    let from: String
    var to: String
    /// Identifies the file itself, whatever its name.
    let inode: UInt64
    /// Original Date Added, which macOS resets on every move.
    let added: Date?
    let size: Int64
    var status = Status.pending
}

/// An append-only log of moves, one JSON object per line. Moves are written
/// down before they happen, so whatever was going on when the app stopped can
/// be worked out from the log and the disk.
final class MoveJournal {
    private struct Line: Codable {
        enum Kind: String, Codable { case plan, done, failed, undone, folder }
        var kind: Kind
        var ids: [Int]?
        var id: Int?
        var from: String?
        var to: String?
        var inode: UInt64?
        var added: Double?
        var size: Int64?
    }

    private let handle: FileHandle
    private let encoder = JSONEncoder()
    private var buffer = Data()

    /// Opens the log for appending, creating it if needed.
    init(url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) { try Data().write(to: url, options: .withoutOverwriting) }
        handle = try FileHandle(forWritingTo: url)
        // A crash can leave half a line; start on a fresh one.
        if try handle.seekToEnd() > 0 { buffer.append(0x0A) }
    }

    deinit { try? handle.close() }

    func plan(_ record: MoveRecord) throws {
        try append(Line(kind: .plan, id: record.id, from: record.from, to: record.to, inode: record.inode,
                        added: record.added?.timeIntervalSinceReferenceDate, size: record.size))
    }
    func done(_ ids: [Int]) throws { if !ids.isEmpty { try append(Line(kind: .done, ids: ids)) } }
    func failed(_ ids: [Int]) throws { if !ids.isEmpty { try append(Line(kind: .failed, ids: ids)) } }
    func undone(_ ids: [Int]) throws { if !ids.isEmpty { try append(Line(kind: .undone, ids: ids)) } }
    func createdFolder(_ path: String) throws { try append(Line(kind: .folder, to: path)) }

    private func append(_ line: Line) throws {
        buffer.append(try encoder.encode(line))
        buffer.append(0x0A)
    }

    /// Hands everything to the system. With `durably`, also makes sure it
    /// reaches the disk before anything written later, in case of a power cut.
    func flush(durably: Bool = false) throws {
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            buffer.removeAll(keepingCapacity: true)
        }
        if durably, fcntl(handle.fileDescriptor, F_BARRIERFSYNC) != 0 { try handle.synchronize() }
    }

    /// Reads a log back. Unreadable lines, such as a half-written last one, are skipped.
    static func read(_ url: URL) -> (records: [MoveRecord], folders: [String]) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return ([], []) }
        let decoder = JSONDecoder()
        var records: [MoveRecord] = []
        var index: [Int: Int] = [:]
        var folders: [String] = []
        func mark(_ ids: [Int]?, _ status: MoveRecord.Status) {
            for id in ids ?? [] { if let position = index[id] { records[position].status = status } }
        }
        for slice in data.split(separator: 0x0A) {
            guard let line = try? decoder.decode(Line.self, from: slice) else { continue }
            switch line.kind {
            case .plan:
                guard let id = line.id, let from = line.from, let to = line.to, let inode = line.inode else { continue }
                let record = MoveRecord(id: id, from: from, to: to, inode: inode,
                                        added: line.added.map(Date.init(timeIntervalSinceReferenceDate:)), size: line.size ?? 0)
                // Planned again under a new name after a conflict.
                if let position = index[id] { records[position] = record } else {
                    index[id] = records.count
                    records.append(record)
                }
            case .done: mark(line.ids, .done)
            case .failed: mark(line.ids, .failed)
            case .undone: mark(line.ids, .undone)
            case .folder: if let path = line.to { folders.append(path) }
            }
        }
        return (records, folders)
    }
}
