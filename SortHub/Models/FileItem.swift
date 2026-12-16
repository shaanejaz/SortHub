import Foundation

/// A scanned file. Everything the app needs is captured during the single
/// enumeration pass, so later steps never go back to the disk for metadata.
struct FileItem: Identifiable, Hashable, Sendable {
    /// Position in scan order; unique within one scan.
    let id: Int
    let name: String
    /// Path of the containing folder. Siblings share one string buffer.
    let directory: String
    let size: Int64
    let created: Date
    let modified: Date
    /// Date added to its folder, when the volume records it.
    let added: Date?
    let category: FileCategory

    var path: String { directory == "/" ? "/" + name : directory + "/" + name }
    var url: URL { URL(filePath: path, directoryHint: .notDirectory) }
}
