import Foundation

/// Decides which folders SortHub may work in. System locations and the home
/// folder itself are always refused, whatever the user picks.
struct PathGuard: Sendable {
    enum Rejection: Error, Sendable, Equatable {
        case system, home, library, notAFolder

        var title: String {
            switch self {
            case .system: "That folder belongs to macOS"
            case .home: "That’s your whole home folder"
            case .library: "That folder holds app data"
            case .notAFolder: "That isn’t a folder"
            }
        }

        var message: String {
            switch self {
            case .system: "Moving files there could stop your Mac or its apps from working. Choose a folder of your own instead."
            case .home: "Sorting it would disturb Desktop, Documents and the rest. Choose a folder inside it, such as Downloads."
            case .library: "Apps keep their settings and data there. Choose a folder with your own files instead."
            case .notAFolder: "Choose or drop a folder to sort the files inside it."
            }
        }
    }

    /// The real home folder. `NSHomeDirectory()` returns the sandbox container.
    static let realHome: String = {
        if let home = getpwuid(getuid())?.pointee.pw_dir { return String(cString: home) }
        return NSHomeDirectory()
    }()

    /// Refused along with everything inside them.
    private static let blockedTrees = [
        "/System", "/Library", "/Applications", "/bin", "/sbin", "/usr",
        "/private", "/etc", "/var", "/tmp", "/opt", "/dev", "/cores", "/Network",
    ]
    /// Refused themselves, though folders inside them may be fine.
    private static let blockedExact = ["/", "/Users", "/Volumes"]

    private let home: String

    init(home: String = PathGuard.realHome) {
        self.home = Self.canonical(home)
    }

    /// Returns why `url` can't be sorted, or `nil` if it can.
    func rejection(for url: URL) -> Rejection? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return .notAFolder }
        // Packages such as .app look like folders to the file system.
        if (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true { return .notAFolder }
        return rejection(forCanonicalPath: Self.canonical(url.path))
    }

    /// The path rules on their own, without touching the disk.
    func rejection(forCanonicalPath path: String) -> Rejection? {
        if Self.same(path, home) { return .home }

        if Self.isInside(path, home) {
            let library = home + "/Library"
            if Self.same(path, library) || Self.isInside(path, library) {
                return isCloudFolder(path, library: library) ? nil : .library
            }
            let trees = [home + "/Applications", home + "/.Trash"]
            return trees.contains { Self.same(path, $0) || Self.isInside(path, $0) } ? .system : nil
        }

        if Self.blockedExact.contains(where: { Self.same(path, $0) }) { return .system }
        if Self.blockedTrees.contains(where: { Self.same(path, $0) || Self.isInside(path, $0) }) { return .system }

        // Another account's home folder.
        let parts = path.split(separator: "/")
        if parts.count == 2, parts[0].lowercased() == "users", parts[1].lowercased() != "shared" { return .home }
        return nil
    }

    /// iCloud Drive and other cloud drives live in ~/Library but hold user files.
    private func isCloudFolder(_ path: String, library: String) -> Bool {
        let iCloud = library + "/Mobile Documents/com~apple~CloudDocs"
        if Self.same(path, iCloud) || Self.isInside(path, iCloud) { return true }
        return Self.isInside(path, library + "/CloudStorage")
    }

    /// Resolves symlinks and the true letter case.
    static func canonical(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: .caseInsensitive) == .orderedSame
    }

    private static func isInside(_ path: String, _ parent: String) -> Bool {
        path.range(of: parent + "/", options: [.caseInsensitive, .anchored]) != nil
    }
}
