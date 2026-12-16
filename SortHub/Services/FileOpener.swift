import AppKit

/// Opens files from the preview in their usual app.
@MainActor
struct FileOpener {
    enum Action: Equatable { case open, reveal, missing }

    var open: (URL) async throws -> Void = { _ = try await NSWorkspace.shared.open($0, configuration: NSWorkspace.OpenConfiguration()) }
    var reveal: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }

    /// These run something the moment they open, so a stray click only shows
    /// them in Finder.
    private static let runnable: Set<String> = ["command", "tool", "terminal", "jar", "workflow", "action", "scpt", "fileloc", "inetloc"]

    static func action(for url: URL) -> Action {
        let path = url.path
        guard FileManager.default.fileExists(atPath: path) else { return .missing }
        let ext = url.pathExtension.lowercased()
        if runnable.contains(ext) { return .reveal }
        // Programs often have no extension. Elsewhere the permission means
        // little: on USB sticks every file looks executable.
        return ext.isEmpty && FileManager.default.isExecutableFile(atPath: path) ? .reveal : .open
    }
}
