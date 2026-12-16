import Foundation

/// Walks a folder once on a background task and streams what it finds.
struct FileScanner: Sendable {
    var pathGuard = PathGuard()

    private static let fileKeys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .isVolumeKey,
        .fileSizeKey, .creationDateKey, .contentModificationDateKey, .addedToDirectoryDateKey,
    ]

    /// The scan stops when the consuming task is cancelled or drops the stream.
    func scan(_ root: URL, options: ScanOptions = ScanOptions()) -> AsyncStream<ScanEvent> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                walk(root, options: options, into: continuation)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func walk(_ root: URL, options: ScanOptions, into output: AsyncStream<ScanEvent>.Continuation) {
        let clock = ContinuousClock()
        let start = clock.now

        if let rejection = pathGuard.rejection(for: root) {
            output.yield(.failed(.blocked(rejection)))
            return
        }
        // Listing the root up front tells "no permission" apart from "empty".
        guard let rootNames = try? FileManager.default.contentsOfDirectory(atPath: root.path) else {
            output.yield(.failed(.unreadable))
            return
        }

        var summary = ScanSummary()
        summary.rootIsProject = ProjectDetector.isProject(names: rootNames)

        let unreadable = Counter()
        var enumerationOptions: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
        if !options.includeSubfolders { enumerationOptions.insert(.skipsSubdirectoryDescendants) }

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(Self.fileKeys),
            options: enumerationOptions,
            errorHandler: { _, _ in unreadable.value += 1; return true }
        ) else {
            output.yield(.failed(.unreadable))
            return
        }

        var categorizer = FileCategorizer()
        var batch: [FileItem] = []
        var lastFlush = clock.now
        var directory = ""
        var isDone = false

        while !isDone {
            if Task.isCancelled { return }

            // Each pass drains its own temporary objects, keeping memory flat.
            autoreleasepool {
                for _ in 0..<256 {
                    guard let url = enumerator.nextObject() as? URL else { isDone = true; return }
                    guard let values = try? url.resourceValues(forKeys: Self.fileKeys) else {
                        summary.skips.unreadable += 1
                        continue
                    }
                    if values.isSymbolicLink == true { summary.skips.links += 1; continue }
                    if values.isDirectory == true {
                        inspect(url, isVolume: values.isVolume == true, options: options,
                                enumerator: enumerator, skips: &summary.skips)
                        continue
                    }
                    guard values.isRegularFile == true else { continue }

                    let path = url.path
                    guard let slash = path.lastIndex(of: "/") else { continue }
                    let name = String(path[path.index(after: slash)...])
                    if Self.unfinishedExtensions.contains(FileCategorizer.fileExtension(of: name)) {
                        summary.skips.unfinishedDownloads += 1
                        continue
                    }
                    // Reuse the previous string so siblings share storage.
                    if path[..<slash] != directory { directory = String(path[..<slash]) }

                    let size = Int64(values.fileSize ?? 0)
                    let modified = values.contentModificationDate ?? .distantPast
                    batch.append(FileItem(
                        id: summary.fileCount,
                        name: name,
                        directory: directory,
                        size: size,
                        created: values.creationDate ?? modified,
                        modified: modified,
                        added: values.addedToDirectoryDate,
                        category: categorizer.category(forName: name, size: size)
                    ))
                    summary.fileCount += 1
                    summary.totalSize += size
                }
            }

            // Flush on a timer, not per file, so the UI updates a steady ~12 times
            // a second. The first batch goes out immediately.
            let now = clock.now
            let isFirst = summary.fileCount == batch.count
            if !batch.isEmpty, isFirst || now - lastFlush > .milliseconds(80) {
                output.yield(.batch(batch))
                batch.removeAll(keepingCapacity: true)
                lastFlush = now
            }
        }

        if Task.isCancelled { return }
        if !batch.isEmpty { output.yield(.batch(batch)) }
        summary.skips.unreadable += unreadable.value
        summary.duration = clock.now - start
        output.yield(.finished(summary))
    }

    /// Decides whether to descend into a folder.
    private func inspect(_ url: URL, isVolume: Bool, options: ScanOptions,
                         enumerator: FileManager.DirectoryEnumerator, skips: inout ScanSkips) {
        // Checked here, not for every file: it's slow and only matters for folders.
        if (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true {
            skips.packages += 1
            enumerator.skipDescendants()
            return
        }
        guard options.includeSubfolders else { return }
        if isVolume || pathGuard.rejection(forCanonicalPath: url.path) != nil {
            enumerator.skipDescendants()
            return
        }
        if let names = try? FileManager.default.contentsOfDirectory(atPath: url.path),
           ProjectDetector.isProject(names: names, folderName: url.lastPathComponent) {
            skips.projects += 1
            enumerator.skipDescendants()
        }
    }

    private static let unfinishedExtensions: Set<String> = ["crdownload", "part", "partial", "download", "opdownload"]

    /// Lets the enumerator's escaping error handler report back. Only ever
    /// touched from the walking task.
    private final class Counter: @unchecked Sendable { var value = 0 }
}

/// Spots folders that are code projects, whose files must stay together.
enum ProjectDetector {
    static let undatedFolder = "No Date"

    /// Things SortHub never moves, so finding one always means a real project.
    private static let strongMarkers: Set<String> = [".git", ".hg", ".svn", "node_modules"]
    private static let strongExtensions: Set<String> = ["xcodeproj", "xcworkspace"]
    /// Plain files that usually sit at the top of a project.
    private static let fileMarkers: Set<String> = [
        "package.json", "Package.swift", "Cargo.toml", "go.mod", "pyproject.toml", "setup.py", "requirements.txt",
        "pom.xml", "build.gradle", "build.gradle.kts", "Gemfile", "composer.json", "CMakeLists.txt", "Makefile",
        "pubspec.yaml", "mix.exs",
    ]
    private static let fileExtensions: Set<String> = ["sln", "csproj"]

    /// A folder SortHub made, such as "Code", can hold a stray package.json
    /// without being a project, so those need stronger evidence.
    static func isProject(names: [String], folderName: String = "") -> Bool {
        let isOurs = isSortedFolder(folderName)
        return names.contains { name in
            if strongMarkers.contains(name) { return true }
            if !isOurs, fileMarkers.contains(name) { return true }
            guard name.contains(".") else { return false }
            let ext = FileCategorizer.fileExtension(of: name)
            return strongExtensions.contains(ext) || (!isOurs && fileExtensions.contains(ext))
        }
    }

    private static let sortedNames = Set(FileCategory.allCases.map(\.title) + SizeBucket.allCases.map(\.title) + [undatedFolder])

    /// Whether a name matches the ones SortHub gives its folders, "Code 2" included.
    static func isSortedFolder(_ name: String) -> Bool {
        if sortedNames.contains(name) || name.wholeMatch(of: /\d{4}(-\d{2})?|\d{2}/) != nil { return true }
        guard let match = name.wholeMatch(of: /(.+) \d+/) else { return false }
        return sortedNames.contains(String(match.1))
    }
}
