import Foundation

struct ScanOptions: Sendable, Equatable {
    var includeSubfolders = true
}

/// Things deliberately left alone during a scan.
struct ScanSkips: Sendable, Equatable {
    /// Folders holding a code project, kept whole.
    var projects = 0
    /// Apps, photo libraries and other folders that present as one item.
    var packages = 0
    var links = 0
    /// Partial downloads a browser may still be writing.
    var unfinishedDownloads = 0
    /// Items macOS would not let us read.
    var unreadable = 0

    var isEmpty: Bool { self == ScanSkips() }
}

struct ScanSummary: Sendable, Equatable {
    var fileCount = 0
    var totalSize: Int64 = 0
    var skips = ScanSkips()
    /// The chosen folder is itself a code project, so sorting it may break it.
    var rootIsProject = false
    var duration: Duration = .zero
}

enum ScanEvent: Sendable {
    case batch([FileItem])
    case finished(ScanSummary)
    case failed(ScanFailure)
}

enum ScanFailure: Error, Sendable, Equatable {
    case blocked(PathGuard.Rejection)
    case unreadable
}

struct CategoryStats: Sendable, Equatable {
    var count = 0
    var size: Int64 = 0
}
