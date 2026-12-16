import Foundation

/// Works out where every file should go. It reads folder listings to spot name
/// conflicts but never creates, moves or deletes anything.
struct SortPlanner: Sendable {
    /// One folder's contents: conflict key to "is a real folder".
    typealias Listing = [String: Bool]

    /// Lists a folder, or returns an empty listing if it doesn't exist.
    var list: @Sendable (_ path: String) -> Listing = SortPlanner.listDisk
    /// Whether a folder must stay untouched because it is a code project.
    var isProject: @Sendable (_ path: String) -> Bool = { path in
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return ProjectDetector.isProject(names: names, folderName: (path as NSString).lastPathComponent)
    }

    /// `files` must be in scan order, so that each file's `id` is its index.
    /// Returns `nil` if the surrounding task is cancelled.
    func plan(_ files: [FileItem], root: String, rule: ArrangeRule) -> MovePlan? {
        var plan = MovePlan(root: root, rule: rule)
        var builder = DestinationBuilder(root: root, rule: rule, planner: self)
        var dates = DateReader()
        let sizes = rule.sizes.normalized
        let levels = rule.levels
        let usesDate = rule.uses(.date)
        var target = [Int](repeating: 0, count: files.count)

        // Pass 1: choose folders, and note names that are staying put.
        for (index, file) in files.enumerated() {
            if index & 4095 == 0, Task.isCancelled { return nil }
            var key = DestinationKey(category: .others, year: 0, month: 0, bucket: .small)
            if rule.uses(.type) { key.category = file.category }
            if rule.uses(.size) { key.bucket = sizes.bucket(for: file.size) }
            if usesDate, let date = date(of: file, rule.dateSource), let parts = dates.yearMonth(date) {
                key.year = parts.year
                key.month = rule.dateGrouping == .year ? 0 : parts.month
            }
            let folder = builder.index(for: key, levels: levels)
            if Self.isSameFolder(file.directory, builder.folders[folder].path) {
                builder.folders[folder].names.reserve(file.name)
                target[index] = -1
                plan.inPlaceCount += 1
            } else {
                target[index] = folder
            }
        }

        // Pass 2: give every moving file a free name and collect the groups.
        var groupIndex: [String: Int] = [:]
        var categoryCounts: [[Int]] = []
        var usedFolders: [Set<Int>] = []
        for (index, file) in files.enumerated() where target[index] >= 0 {
            if index & 4095 == 0, Task.isCancelled { return nil }
            let folder = target[index]
            let name = builder.folders[folder].names.claim(file.name)
            let renamed = name != file.name

            let top = builder.folders[folder].topName
            let group: Int
            if let known = groupIndex[top] { group = known } else {
                group = plan.groups.count
                groupIndex[top] = group
                plan.groups.append(PlanGroup(id: top, kind: builder.folders[folder].kind))
                categoryCounts.append([Int](repeating: 0, count: FileCategory.allCases.count))
                usedFolders.append([])
            }
            plan.groups[group].moves.append(PlannedMove(file: index, folder: folder, newName: renamed ? name : nil))
            plan.groups[group].size += file.size
            categoryCounts[group][Self.categoryIndex[file.category]!] += 1
            usedFolders[group].insert(folder)
            plan.moveCount += 1
            if renamed { plan.renamedCount += 1 }
        }

        for group in plan.groups.indices {
            let counts = categoryCounts[group]
            plan.groups[group].categories = counts.indices.filter { counts[$0] > 0 }
                .sorted { counts[$0] > counts[$1] }.prefix(3).map { FileCategory.allCases[$0] }
            plan.groups[group].folderCount = usedFolders[group].count
        }
        plan.folders = builder.folders.map(\.relativePath)
        plan.groups.sort { Self.order($0.kind, $0.id) < Self.order($1.kind, $1.id) }
        return plan
    }

    private func date(of file: FileItem, _ source: DateSource) -> Date? {
        switch source {
        case .created: file.created
        case .modified: file.modified
        // Some volumes, such as USB sticks, don't record this one.
        case .added: file.added ?? file.created
        }
    }

    private static let categoryIndex = Dictionary(uniqueKeysWithValues: FileCategory.allCases.enumerated().map { ($1, $0) })

    /// Types in their usual order, newest dates first, biggest sizes first.
    private static func order(_ kind: GroupKind, _ id: String) -> (Int, String) {
        switch kind {
        case .category(let category): (categoryIndex[category]!, id)
        case .date(let year?, let month): (-(year * 12 + (month ?? 0)), id)
        case .date: (Int.max, id)
        case .size(let bucket): (-bucket.rawValue, id)
        }
    }

    static func isSameFolder(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard a.utf8.count == b.utf8.count else { return false }
        return ConflictNamer.key(a) == ConflictNamer.key(b)
    }

    static func listDisk(_ path: String) -> Listing {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return [:] }
        var listing = Listing(minimumCapacity: names.count)
        for name in names {
            var info = stat()
            // lstat, so a link to a folder elsewhere doesn't count as a folder.
            let isFolder = lstat(path + "/" + name, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
            listing[ConflictNamer.key(name)] = isFolder
        }
        return listing
    }
}

private struct DestinationKey: Hashable {
    var category: FileCategory
    /// 0 means no usable date.
    var year: Int
    /// 0 means grouping by year only.
    var month: Int
    var bucket: SizeBucket
}

/// Creates each destination once and remembers the names used there.
private struct DestinationBuilder {
    struct Folder {
        let path: String
        let relativePath: String
        let topName: String
        let kind: GroupKind
        var names: ConflictNamer
    }

    let root: String
    let rule: ArrangeRule
    let planner: SortPlanner
    var folders: [Folder] = []
    private var indexes: [DestinationKey: Int] = [:]
    private var listings: [String: SortPlanner.Listing] = [:]
    private var resolved: [String: String] = [:]

    init(root: String, rule: ArrangeRule, planner: SortPlanner) {
        self.root = root
        self.rule = rule
        self.planner = planner
    }

    mutating func index(for key: DestinationKey, levels: [Arrangement]) -> Int {
        if let known = indexes[key] { return known }
        var path = root
        var parts: [String] = []
        for level in levels {
            for name in folderNames(level, key) {
                let usable = usableName(name, in: path)
                parts.append(usable)
                path += "/" + usable
            }
        }
        var names = ConflictNamer()
        for name in listing(path).keys { names.reserve(name) }
        folders.append(Folder(path: path, relativePath: parts.joined(separator: "/"), topName: parts[0],
                              kind: kind(levels[0], key), names: names))
        indexes[key] = folders.count - 1
        return folders.count - 1
    }

    private func folderNames(_ level: Arrangement, _ key: DestinationKey) -> [String] {
        switch level {
        case .type: return [key.category.title]
        case .size: return [key.bucket.title]
        case .date:
            guard key.year > 0 else { return [ProjectDetector.undatedFolder] }
            let year = String(format: "%04d", key.year), month = String(format: "%02d", key.month)
            return switch rule.dateGrouping {
            case .year: [year]
            case .month: ["\(year)-\(month)"]
            case .yearThenMonth: [year, month]
            }
        }
    }

    private func kind(_ level: Arrangement, _ key: DestinationKey) -> GroupKind {
        switch level {
        case .type: .category(key.category)
        case .size: .size(key.bucket)
        case .date: .date(year: key.year > 0 ? key.year : nil,
                          month: rule.dateGrouping == .month && key.year > 0 ? key.month : nil)
        }
    }

    /// Sidesteps a file or code project that already has the folder's name.
    private mutating func usableName(_ name: String, in parent: String) -> String {
        let wanted = parent + "/" + name
        if let known = resolved[wanted] { return known }
        let siblings = listing(parent)
        var candidate = name
        var number = 2
        while let isFolder = siblings[ConflictNamer.key(candidate)],
              !isFolder || planner.isProject(parent + "/" + candidate) {
            candidate = "\(name) \(number)"
            number += 1
        }
        resolved[wanted] = candidate
        return candidate
    }

    private mutating func listing(_ path: String) -> SortPlanner.Listing {
        if let known = listings[path] { return known }
        let listing = planner.list(path)
        listings[path] = listing
        return listing
    }
}

/// Turns dates into local year and month. Uses the C library directly because
/// `Calendar` is many times slower over 100,000 files.
private struct DateReader {
    mutating func yearMonth(_ date: Date) -> (year: Int, month: Int)? {
        let seconds = date.timeIntervalSince1970
        // Zeroed timestamps show up as 1904, 1970 or 1980, or as the distant past.
        guard seconds > 365 * 86_400, seconds < 32_503_680_000 else { return nil }
        var time = time_t(seconds)
        var parts = tm()
        guard localtime_r(&time, &parts) != nil else { return nil }
        return (Int(parts.tm_year) + 1900, Int(parts.tm_mon) + 1)
    }
}
