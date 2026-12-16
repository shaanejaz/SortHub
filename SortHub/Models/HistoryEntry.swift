import Foundation

/// One organization, as listed in History. Its individual moves live in a
/// separate journal, since there can be 100,000 of them.
struct HistoryEntry: Codable, Identifiable, Equatable, Sendable {
    enum State: String, Codable, Sendable {
        /// Still moving, or cut short by a crash until the next launch tidies up.
        case running
        case finished
        case undone
    }

    let id: UUID
    let date: Date
    let folderPath: String
    /// Keeps access to the folder for undoing after a relaunch.
    var bookmark: Data?
    let arrangement: String
    var categories: [FileCategory]
    var state = State.running
    /// Files currently where this organization put them.
    var movedCount = 0
    var size: Int64 = 0
    var folderCount = 0
    var wasInterrupted = false

    var folderName: String { (folderPath as NSString).lastPathComponent }
    var canUndo: Bool { state == .finished && movedCount > 0 }
}

enum MoveProblem: String, Codable, CaseIterable, Sendable, Error {
    case missing, permission, locked, readOnly, nameTaken, blockedFolder, noLog, other

    /// Completes the sentence "3 files …".
    func explanation(_ count: Int) -> String {
        let one = count == 1
        return switch self {
        case .missing: one ? "wasn’t there anymore" : "weren’t there anymore"
        case .permission: one ? "needs a permission SortHub doesn’t have" : "need a permission SortHub doesn’t have"
        case .locked: one ? "is locked in Finder" : "are locked in Finder"
        case .readOnly: one ? "is on a disk that can’t be changed" : "are on a disk that can’t be changed"
        case .nameTaken: one ? "has a name that’s already taken" : "have names that are already taken"
        case .blockedFolder: one ? "would go into something that isn’t a folder" : "would go into something that isn’t a folder"
        case .noLog: one ? "stayed put, because the undo log couldn’t be saved" : "stayed put, because the undo log couldn’t be saved"
        case .other: one ? "couldn’t be moved" : "couldn’t be moved"
        }
    }
}

struct MoveFailure: Sendable, Equatable {
    /// Path inside the chosen folder.
    let path: String
    let problem: MoveProblem
}

struct MoveProgress: Sendable, Equatable {
    var done = 0
    var total = 0
    var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
}

/// How an organization or an undo turned out.
struct MoveReport: Sendable, Equatable {
    var entry: HistoryEntry
    var count = 0
    var size: Int64 = 0
    /// Files that got a number because their name was taken.
    var renamedCount = 0
    /// Files put back under the new name someone gave them after sorting.
    var keptNameCount = 0
    var failures: [MoveFailure] = []
    /// Folders left with nothing in them, relative to the chosen folder.
    var emptyFolders: [String] = []
    var wasStopped = false

    /// Failures grouped by cause, most common first.
    var problems: [(problem: MoveProblem, paths: [String])] {
        Dictionary(grouping: failures, by: \.problem)
            .map { ($0.key, $0.value.map(\.path)) }
            .sorted { ($0.1.count, $1.0.rawValue) > ($1.1.count, $0.0.rawValue) }
    }
}

enum MoveEvent: Sendable {
    case progress(MoveProgress)
    case finished(MoveReport)
}
