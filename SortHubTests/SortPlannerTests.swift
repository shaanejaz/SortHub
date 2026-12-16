import Foundation
import Testing
@testable import SortHub

struct SortPlannerTests {
    private static let root = "/Users/tester/Messy"
    /// A planner that believes the folder holds only what the test says.
    private func planner(_ disk: [String: SortPlanner.Listing] = [:], projects: Set<String> = []) -> SortPlanner {
        SortPlanner(list: { disk[$0] ?? [:] }, isProject: { projects.contains($0) })
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int = 15) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private struct File {
        var name: String
        var folder = ""
        var size: Int64 = 10
        var created = SortPlannerTests.date(2024, 7)
        var modified = SortPlannerTests.date(2025, 1)
        var added: Date? = SortPlannerTests.date(2026, 3)
    }

    private func items(_ files: [File]) -> [FileItem] {
        var categorizer = FileCategorizer()
        return files.enumerated().map { index, file in
            FileItem(id: index, name: file.name, directory: file.folder.isEmpty ? Self.root : Self.root + "/" + file.folder,
                     size: file.size, created: file.created, modified: file.modified, added: file.added,
                     category: categorizer.category(forName: file.name, size: file.size))
        }
    }

    /// Flattens a plan to "where each file ends up", in file order.
    private func destinations(_ files: [File], _ rule: ArrangeRule, _ planner: SortPlanner? = nil) throws -> [String] {
        let files = items(files)
        let plan = try #require((planner ?? self.planner()).plan(files, root: Self.root, rule: rule))
        let moves = plan.groups.flatMap(\.moves).sorted { $0.file < $1.file }
        return moves.map { plan.folders[$0.folder] + "/" + ($0.newName ?? files[$0.file].name) }
    }

    @Test func arrangesByType() throws {
        let result = try destinations([File(name: "a.jpg"), File(name: "b.pdf", folder: "Old"), File(name: "c.zzz")], ArrangeRule())
        #expect(result == ["Images/a.jpg", "PDFs/b.pdf", "Others/c.zzz"])
    }

    @Test(arguments: [
        (DateSource.created, DateGrouping.year, "2024/a.jpg"), (.created, .month, "2024-07/a.jpg"), (.created, .yearThenMonth, "2024/07/a.jpg"),
        (.modified, .month, "2025-01/a.jpg"), (.added, .month, "2026-03/a.jpg"),
    ])
    func arrangesByDate(source: DateSource, grouping: DateGrouping, expected: String) throws {
        let rule = ArrangeRule(first: .date, dateSource: source, dateGrouping: grouping)
        #expect(try destinations([File(name: "a.jpg")], rule) == [expected])
    }

    @Test func handlesMissingDates() throws {
        let rule = ArrangeRule(first: .date)
        #expect(try destinations([File(name: "a.jpg", created: .distantPast), File(name: "b.jpg", created: Date(timeIntervalSince1970: 0))], rule)
                == ["No Date/a.jpg", "No Date/b.jpg"])
        // Without a Date Added, fall back to Date Created.
        #expect(try destinations([File(name: "a.jpg", added: nil)], ArrangeRule(first: .date, dateSource: .added)) == ["2024-07/a.jpg"])
    }

    @Test func arrangesBySizeAtTheEdges() throws {
        let sizes: [Int64] = [0, 999_999, 1_000_000, 99_999_999, 100_000_000, 1_000_000_000, 1_000_000_001]
        let files = sizes.enumerated().map { File(name: "\($0.offset).bin", size: $0.element) }
        let folders = try destinations(files, ArrangeRule(first: .size)).map { $0.split(separator: "/")[0] }
        #expect(folders == ["Small", "Small", "Medium", "Medium", "Large", "Large", "Huge"])
    }

    @Test func respectsEditedThresholds() throws {
        let rule = ArrangeRule(first: .size, sizes: SizeThresholds(medium: 5, large: 10, huge: 20))
        let files = [4, 6, 15, 25].map { File(name: "\($0).bin", size: $0 * 1_000_000) }
        #expect(try destinations(files, rule) == ["Small/4.bin", "Medium/6.bin", "Large/15.bin", "Huge/25.bin"])
        // Out-of-order edges are straightened rather than producing nonsense.
        let fixed = SizeThresholds(medium: 50, large: 10, huge: -1).normalized
        #expect(fixed.medium <= fixed.large && fixed.large <= fixed.huge)
    }

    @Test func combinesLevels() throws {
        let file = [File(name: "a.jpg", size: 2_000_000)]
        #expect(try destinations(file, ArrangeRule(first: .type, second: .date)) == ["Images/2024-07/a.jpg"])
        #expect(try destinations(file, ArrangeRule(first: .type, second: .date, dateGrouping: .yearThenMonth)) == ["Images/2024/07/a.jpg"])
        #expect(try destinations(file, ArrangeRule(first: .size, second: .type)) == ["Medium/Images/a.jpg"])
        #expect(try destinations(file, ArrangeRule(first: .type, second: .type)) == ["Images/a.jpg"])
    }

    @Test func numbersConflictsLikeFinder() throws {
        let files = [File(name: "notes.txt"), File(name: "notes.txt", folder: "A"), File(name: "NOTES.txt", folder: "B"),
                     File(name: "backup.tar.gz"), File(name: "backup.tar.gz", folder: "A"), File(name: "README"), File(name: "README", folder: "A")]
        #expect(try destinations(files, ArrangeRule()) == [
            "Documents/notes.txt", "Documents/notes 2.txt", "Documents/NOTES 3.txt",
            "Archives/backup.tar.gz", "Archives/backup 2.tar.gz", "Others/README", "Others/README 2",
        ])
    }

    @Test func neverReusesANameAlreadyOnDisk() throws {
        let disk = planner([Self.root: ["documents": true], Self.root + "/Documents": ["notes.txt": false, "notes 2.txt": false]])
        #expect(try destinations([File(name: "notes.txt")], ArrangeRule(), disk) == ["Documents/notes 3.txt"])
    }

    @Test func matchesAccentsWrittenDifferently() {
        var namer = ConflictNamer()
        #expect(namer.claim("caf\u{E9}.txt") == "caf\u{E9}.txt")
        #expect(namer.claim("cafe\u{301}.txt") != "cafe\u{301}.txt")
    }

    @Test func keepsNumberedNamesWithinTheLimit() {
        let long = String(repeating: "é", count: 125) + ".txt"
        let numbered = ConflictNamer.numbered(long, 12)
        #expect(numbered.utf8.count <= 255)
        #expect(numbered.hasSuffix(" 12.txt"))
    }

    @Test func leavesSortedFilesInPlace() throws {
        let files = items([File(name: "a.jpg", folder: "Images"), File(name: "b.jpg", folder: "images"), File(name: "a.jpg")])
        let plan = try #require(planner().plan(files, root: Self.root, rule: ArrangeRule()))
        #expect(plan.inPlaceCount == 2)
        #expect(plan.moveCount == 1)
        #expect(plan.groups[0].moves == [PlannedMove(file: 2, folder: 0, newName: "a 2.jpg")])
        #expect(plan.renamedCount == 1)
    }

    @Test func avoidsFilesAndProjectsWithAFolderName() throws {
        let disk = planner([Self.root: ["images": false, "code": true]], projects: [Self.root + "/Code"])
        #expect(try destinations([File(name: "a.jpg"), File(name: "b.swift")], ArrangeRule(), disk) == ["Images 2/a.jpg", "Code 2/b.swift"])
    }

    @Test func totalsAndOrderAreRight() throws {
        let files = items([File(name: "a.zip", size: 5), File(name: "b.jpg", size: 7), File(name: "c.jpg", size: 1)])
        let plan = try #require(planner().plan(files, root: Self.root, rule: ArrangeRule()))
        #expect(plan.groups.map(\.title) == ["Images", "Archives"])
        #expect(plan.groups.map(\.stats) == [CategoryStats(count: 2, size: 8), CategoryStats(count: 1, size: 5)])

        let dated = items([File(name: "a", created: Self.date(2020, 1)), File(name: "b", created: Self.date(2024, 5)), File(name: "c", created: .distantPast)])
        let byDate = try #require(planner().plan(dated, root: Self.root, rule: ArrangeRule(first: .date)))
        #expect(byDate.groups.map(\.title) == ["2024-05", "2020-01", "No Date"])
    }

    /// Sorting twice must find nothing left to do, even when loose project
    /// files such as package.json end up in "Code".
    @Test func ownFoldersAreNotMistakenForProjects() async throws {
        let folder = try TestFolder()
        try folder.file("Code/package.json")
        try folder.file("2024-07/Makefile")
        try folder.file("Code 2/app/.git/HEAD")
        let scan = await folder.scan()
        #expect(scan.names == ["package.json", "Makefile"])
        #expect(scan.summary?.skips.projects == 1)
        let plan = try #require(SortPlanner().plan(scan.items, root: folder.root.path, rule: ArrangeRule()))
        #expect(plan.folders.allSatisfy { $0 == "Code" || $0 == "Others" })
    }

    @Test func planningChangesNothingOnDisk() async throws {
        let folder = try TestFolder()
        for name in ["a.jpg", "b/a.jpg", "c.pdf"] { try folder.file(name) }
        let before = try FileManager.default.subpathsOfDirectory(atPath: folder.root.path).sorted()
        _ = SortPlanner().plan(await folder.scan().items, root: folder.root.path, rule: ArrangeRule(first: .type, second: .date))
        #expect(try FileManager.default.subpathsOfDirectory(atPath: folder.root.path).sorted() == before)
    }

    @Test func plansOneHundredThousandFilesQuickly() throws {
        let extensions = ["jpg", "mov", "mp3", "txt", "pdf", "xlsx", "zip", "swift"]
        let files = items((0..<100_000).map { index in
            File(name: index % 4 == 0 ? "same.txt" : "file \(index).\(extensions[index % 8])", folder: "Group \(index / 1000)",
                 size: Int64(index) * 7919, created: Date(timeIntervalSince1970: 1_400_000_000 + Double(index) * 3000))
        })
        let start = ContinuousClock.now
        let plan = try #require(planner().plan(files, root: Self.root, rule: ArrangeRule(first: .type, second: .date)))
        let elapsed = ContinuousClock.now - start
        print("PERF 100k plan: \(elapsed)")
        #expect(plan.moveCount == 100_000)
        #expect(elapsed < .seconds(3))
        // Every destination must be unique, or a file could be overwritten.
        let paths = plan.groups.flatMap(\.moves).map { "\($0.folder)/" + ConflictNamer.key($0.newName ?? files[$0.file].name) }
        #expect(Set(paths).count == 100_000)
    }
}
