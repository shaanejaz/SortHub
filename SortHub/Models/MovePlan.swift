import Foundation

/// What a top-level destination folder stands for.
enum GroupKind: Hashable, Sendable {
    case category(FileCategory)
    /// `nil` collects files whose date is missing or nonsense.
    case date(year: Int?, month: Int?)
    case size(SizeBucket)
}

struct PlannedMove: Sendable, Equatable {
    /// Index into the scanned files.
    let file: Int
    /// Index into `MovePlan.folders`.
    let folder: Int
    /// Set only when the original name is taken at the destination.
    let newName: String?
}

struct PlanGroup: Identifiable, Sendable {
    /// Name of the top-level folder.
    let id: String
    let kind: GroupKind
    var moves: [PlannedMove] = []
    var size: Int64 = 0
    /// Most common categories inside, for the card's artwork.
    var categories: [FileCategory] = []
    var folderCount = 0

    var title: String { id }
    var stats: CategoryStats { CategoryStats(count: moves.count, size: size) }
}

/// A complete dry run. Building one never changes anything on disk.
struct MovePlan: Sendable {
    let root: String
    let rule: ArrangeRule
    /// Destination folders, relative to `root`.
    var folders: [String] = []
    var groups: [PlanGroup] = []
    var moveCount = 0
    var renamedCount = 0
    /// Files already where the rule would put them.
    var inPlaceCount = 0
}
