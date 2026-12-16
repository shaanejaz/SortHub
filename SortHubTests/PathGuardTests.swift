import Foundation
import Testing
@testable import SortHub

struct PathGuardTests {
    private let pathGuard = PathGuard(home: "/Users/tester")

    @Test(arguments: [
        "/", "/System", "/System/Library/Fonts", "/Library", "/Library/Fonts", "/Applications", "/applications/Utilities",
        "/Users", "/Users/someoneelse", "/Volumes", "/usr/local", "/private/var", "/System/Volumes/Data/Users/tester/Downloads",
        "/Users/tester", "/users/TESTER", "/Users/tester/Library", "/Users/tester/Library/Application Support",
        "/Users/tester/Library/Mobile Documents", "/Users/tester/Library/CloudStorage",
        "/Users/tester/Applications", "/Users/tester/.Trash/old",
    ])
    func refuses(path: String) {
        #expect(pathGuard.rejection(forCanonicalPath: path) != nil)
    }

    @Test(arguments: [
        "/Users/tester/Downloads", "/Users/tester/Desktop/Stuff", "/Users/tester/Library Photos", "/Users/Shared", "/Volumes/USB Stick",
        "/Users/tester/Library/Mobile Documents/com~apple~CloudDocs/Receipts", "/Users/tester/Library/CloudStorage/Dropbox/Work",
        "/Users/tester/Systematic",
    ])
    func allows(path: String) {
        #expect(pathGuard.rejection(forCanonicalPath: path) == nil)
    }

    @Test func seesThroughSymlinks() throws {
        let folder = try TestFolder()
        let link = folder.root.appending(path: "shortcut")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(filePath: "/Library"))
        #expect(PathGuard(home: folder.home.path).rejection(for: link) == .system)
    }

    @Test func refusesFilesAndPackages() throws {
        let folder = try TestFolder()
        let file = try folder.file("a.txt")
        try folder.file("Tool.app/Contents/Info.plist")
        let pathGuard = PathGuard(home: folder.home.path)
        #expect(pathGuard.rejection(for: file) == .notAFolder)
        #expect(pathGuard.rejection(for: folder.root.appending(path: "Tool.app")) == .notAFolder)
        #expect(pathGuard.rejection(for: folder.root) == nil)
    }
}
