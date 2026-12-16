import Foundation
import Testing
@testable import SortHub

struct FileScannerTests {
    @Test func readsMetadataInOnePass() async throws {
        let folder = try TestFolder()
        let url = try folder.file("Trip/photo.jpg", bytes: 1234)
        let date = Date(timeIntervalSince1970: 1_600_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)

        let result = await folder.scan()
        let item = try #require(result.items.first)
        #expect(result.items.count == 1)
        #expect(item.name == "photo.jpg")
        #expect(item.size == 1234)
        #expect(item.modified == date)
        #expect(item.added != nil)
        #expect(item.category == .images)
        #expect(FileManager.default.fileExists(atPath: item.path))
        #expect(result.summary?.fileCount == 1)
        #expect(result.summary?.totalSize == 1234)
    }

    @Test func leavesSpecialItemsAlone() async throws {
        let folder = try TestFolder()
        try folder.file("keep.txt")
        try folder.file(".hidden")
        try folder.file(".secret/inside.txt")
        try folder.file("Tool.app/Contents/MacOS/Tool")
        try folder.file("movie.mp4.crdownload")
        try folder.file("site/package.json")
        try folder.file("site/src/index.js")
        try folder.file("repo/.git/HEAD")
        try folder.file("repo/logo.png")
        try FileManager.default.createSymbolicLink(at: folder.root.appending(path: "link.txt"),
                                                   withDestinationURL: folder.root.appending(path: "keep.txt"))

        let result = await folder.scan()
        #expect(result.names == ["keep.txt"])
        #expect(result.summary?.skips == ScanSkips(projects: 2, packages: 1, links: 1, unfinishedDownloads: 1))
    }

    @Test func subfoldersAreOptional() async throws {
        let folder = try TestFolder()
        try folder.file("top.txt")
        try folder.file("a/b/c/deep.txt")
        #expect(await folder.scan().names == ["top.txt", "deep.txt"])
        #expect(await folder.scan(ScanOptions(includeSubfolders: false)).names == ["top.txt"])
    }

    @Test @MainActor func subfoldersAreOnByDefault() throws {
        let name = "SortHubTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(AppSettings(defaults: defaults).includeSubfolders)
        AppSettings(defaults: defaults).includeSubfolders = false
        #expect(!AppSettings(defaults: defaults).includeSubfolders)
    }

    @Test func warnsWhenTheChosenFolderIsAProject() async throws {
        let folder = try TestFolder()
        try folder.file("Package.swift")
        #expect(await folder.scan().summary?.rootIsProject == true)
    }

    @Test func reportsProblemsInsteadOfStopping() async throws {
        let folder = try TestFolder()
        try folder.file("fine.txt")
        try folder.file("locked/secret.txt")
        let locked = folder.root.appending(path: "locked").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked) }

        let result = await folder.scan()
        #expect(result.names == ["fine.txt"])
        #expect(result.summary?.skips.unreadable == 1)
    }

    @Test func refusesTheHomeFolder() async throws {
        let folder = try TestFolder()
        var failure: ScanFailure?
        for await event in folder.scanner.scan(folder.home) {
            if case .failed(let reason) = event { failure = reason }
        }
        #expect(failure == .blocked(.home))
    }

    @Test func handlesEmptyFoldersAndOddNames() async throws {
        let folder = try TestFolder()
        #expect(await folder.scan().summary?.fileCount == 0)
        let names: Set<String> = ["naïve café.txt", "emoji 🎉.png", "a:b.txt", "  spaces  .pdf", "100%.csv"]
        for name in names { try folder.file(name) }
        let result = await folder.scan()
        #expect(result.names == names)
        #expect(result.items.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    /// 100,000 files must stream in, with the first results well under a second.
    @Test func scansManyFiles() async throws {
        let folder = try TestFolder()
        let extensions = ["jpg", "mov", "mp3", "txt", "pdf", "xlsx", "key", "zip", "swift", "dmg", "ttf", "xyz"]
        for group in 0..<TestFolder.groups {
            let directory = folder.root.appending(path: "Group \(group)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for index in 0..<1000 {
                let path = directory.path + "/file \(index).\(extensions[index % extensions.count])"
                close(open(path, O_CREAT | O_WRONLY, 0o644))
            }
        }

        let result = await folder.scan()
        let first = try #require(result.firstBatch)
        let total = try #require(result.summary?.duration)
        print("PERF scan \(TestFolder.manyFiles): first batch \(first), total \(total), \(result.batches) batches")
        #expect(result.items.count == TestFolder.manyFiles)
        #expect(Set(result.items.map(\.id)).count == TestFolder.manyFiles)
        #expect(first < .seconds(1))
        #expect(result.batches > 1)
    }
}
