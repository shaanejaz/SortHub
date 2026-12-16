import Foundation
import Testing
@testable import SortHub

struct MoveAndUndoTests {
    /// A folder, a private history, and shortcuts for running the real services.
    private final class Workbench {
        let folder: TestFolder
        let history: UndoManagerService
        var root: String { folder.root.path }

        init() throws {
            folder = try TestFolder()
            history = UndoManagerService(directory: folder.home.appending(path: "History", directoryHint: .isDirectory))
        }

        func job(_ rule: ArrangeRule = ArrangeRule(), excluding: Set<String> = []) async throws -> MoveJob {
            let files = await folder.scan().items
            let plan = try #require(SortPlanner().plan(files, root: root, rule: rule))
            return MoveJob(root: root, bookmark: nil, plan: plan, files: files, excluded: files.map { excluding.contains($0.name) })
        }

        func run(_ job: MoveJob, stop: StopSignal = StopSignal(), stopAfterFirst: Bool = false) async throws -> MoveReport {
            var report: MoveReport?
            for await event in FileMover(history: history, pathGuard: PathGuard(home: folder.home.path)).run(job, stop: stop) {
                if case .progress(let state) = event, stopAfterFirst, state.done > 0 { stop.stop() }
                if case .finished(let result) = event { report = result }
            }
            return try #require(report)
        }

        func undo(_ entry: HistoryEntry) async throws -> MoveReport {
            var report: MoveReport?
            for await event in history.undo(entry, root: root) { if case .finished(let result) = event { report = result } }
            return try #require(report)
        }

        /// Every path with its contents and dates, to compare before and after.
        func snapshot() throws -> [String: String] {
            var result: [String: String] = [:]
            for path in try FileManager.default.subpathsOfDirectory(atPath: root) {
                let url = folder.root.appending(path: path)
                let values = try url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .creationDateKey, .addedToDirectoryDateKey])
                if values.isDirectory == true { result[path] = "folder"; continue }
                let added = values.addedToDirectoryDate.map { String(format: "%.3f", $0.timeIntervalSince1970) } ?? "none"
                result[path] = "\(try String(contentsOf: url, encoding: .utf8))|\(values.contentModificationDate!)|\(values.creationDate!)|\(added)"
            }
            return result
        }

        func write(_ path: String, _ text: String) throws {
            try folder.file(path)
            try text.write(toFile: root + "/" + path, atomically: false, encoding: .utf8)
        }
        func rename(_ from: String, _ to: String) throws { try FileManager.default.moveItem(atPath: root + "/" + from, toPath: root + "/" + to) }
        func read(_ path: String) -> String? { try? String(contentsOfFile: root + "/" + path, encoding: .utf8) }
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root + "/" + path) }
    }

    @Test func movesFilesWhereThePlanSays() async throws {
        let bench = try Workbench()
        try bench.write("a.jpg", "photo")
        try bench.write("Old/b.pdf", "paper")
        try bench.write("keep.txt", "stay")
        let report = try await bench.run(try await bench.job(excluding: ["keep.txt"]))
        #expect(report.count == 2)
        #expect(report.failures.isEmpty)
        #expect(bench.read("Images/a.jpg") == "photo")
        #expect(bench.read("PDFs/b.pdf") == "paper")
        #expect(bench.read("keep.txt") == "stay")
        #expect(!bench.exists("a.jpg") && !bench.exists("Documents"))
        #expect(bench.history.entries().map(\.movedCount) == [2])
    }

    /// The promise that matters most: undo leaves the folder exactly as it was,
    /// down to contents and dates, with none of our folders left over.
    @Test(arguments: [ArrangeRule(), ArrangeRule(first: .type, second: .date, dateGrouping: .yearThenMonth), ArrangeRule(first: .size)])
    func undoRestoresEverythingExactly(rule: ArrangeRule) async throws {
        let bench = try Workbench()
        for (path, text) in [("notes.txt", "one"), ("A/notes.txt", "two"), ("A/B/NOTES.txt", "three"), ("a.jpg", "x"), ("Images/a.jpg", "y"),
                             ("naïve café.txt", "é"), ("emoji 🎉.png", "🎉"), ("a:b.txt", "colon"), ("backup.tar.gz", "gz"), ("A/backup.tar.gz", "gz2")] {
            try bench.write(path, text)
        }
        let before = try bench.snapshot()
        // Long enough for a reset Date Added to be noticeable.
        try await Task.sleep(for: .milliseconds(1100))
        let report = try await bench.run(try await bench.job(rule))
        #expect(report.failures.isEmpty)
        let middle = try bench.snapshot()
        #expect(middle != before)
        #expect(middle.values.filter { $0 != "folder" }.sorted() == before.values.filter { $0 != "folder" }.sorted(), "organizing changed a file")

        let undo = try await bench.undo(report.entry)
        #expect(undo.count == report.count)
        #expect(undo.failures.isEmpty)
        #expect(try bench.snapshot() == before)
        #expect(bench.history.entries().first?.state == .undone)
    }

    @Test func neverOverwritesAFileThatAppearsLate() async throws {
        let bench = try Workbench()
        try bench.write("a.jpg", "mine")
        let job = try await bench.job()
        // Arrives after the preview was made.
        try bench.write("Images/a.jpg", "theirs")
        let report = try await bench.run(job)
        #expect(bench.read("Images/a.jpg") == "theirs")
        #expect(bench.read("Images/a 2.jpg") == "mine")
        #expect(report.renamedCount == 1)

        // And undo must return ours, not the stranger.
        _ = try await bench.undo(report.entry)
        #expect(bench.read("a.jpg") == "mine")
        #expect(bench.read("Images/a.jpg") == "theirs")
    }

    @Test func undoNeverOverwritesEither() async throws {
        let bench = try Workbench()
        try bench.write("a.jpg", "old")
        let report = try await bench.run(try await bench.job())
        try bench.write("a.jpg", "new")
        let undo = try await bench.undo(report.entry)
        #expect(bench.read("a.jpg") == "new")
        #expect(bench.read("a 2.jpg") == "old")
        #expect(undo.renamedCount == 1)
    }

    @Test func undoCopesWithEditedAndDeletedFiles() async throws {
        let bench = try Workbench()
        for name in ["a.jpg", "b.jpg", "c.jpg"] { try bench.write(name, name) }
        let report = try await bench.run(try await bench.job())
        try FileManager.default.removeItem(atPath: bench.root + "/Images/a.jpg")
        // Most apps save by replacing the file.
        try "edited".write(toFile: bench.root + "/Images/b.jpg", atomically: true, encoding: .utf8)
        let undo = try await bench.undo(report.entry)
        #expect(undo.count == 2)
        #expect(undo.failures == [MoveFailure(path: "Images/a.jpg", problem: .missing)])
        #expect(bench.read("b.jpg") == "edited")
        #expect(bench.read("c.jpg") == "c.jpg")
        #expect(undo.entry.state == .undone)
    }

    // MARK: Files renamed after sorting

    @Test func undoFindsRenamedFilesAndKeepsTheirNewNames() async throws {
        let bench = try Workbench()
        for name in ["Trip/photo.jpg", "Trip/other.jpg", "bill.pdf"] { try bench.write(name, name) }
        let report = try await bench.run(try await bench.job())
        try bench.rename("Images/photo.jpg", "Images/goa.jpg")
        try bench.rename("PDFs/bill.pdf", "PDFs/march bill.pdf")
        let undo = try await bench.undo(report.entry)
        #expect(undo.failures.isEmpty)
        #expect(undo.count == 3)
        #expect(undo.keptNameCount == 2)
        #expect(undo.renamedCount == 0, "a name someone chose isn't a name conflict")
        #expect(bench.read("Trip/goa.jpg") == "Trip/photo.jpg")
        #expect(bench.read("Trip/other.jpg") == "Trip/other.jpg")
        #expect(bench.read("march bill.pdf") == "bill.pdf")
        #expect(!bench.exists("Images") && !bench.exists("PDFs"))
        #expect(undo.entry.state == .undone)
    }

    /// The old name now belongs to a different file, which must stay put.
    @Test func undoIsNotFooledByANewFileWithTheOldName() async throws {
        let bench = try Workbench()
        try bench.write("photo.jpg", "mine")
        let report = try await bench.run(try await bench.job())
        try bench.rename("Images/photo.jpg", "Images/goa.jpg")
        try bench.write("Images/photo.jpg", "stranger")
        let undo = try await bench.undo(report.entry)
        #expect(undo.count == 1)
        #expect(bench.read("goa.jpg") == "mine")
        #expect(bench.read("Images/photo.jpg") == "stranger")
        #expect(!bench.exists("photo.jpg"))
    }

    @Test func undoSortsOutSwappedNames() async throws {
        let bench = try Workbench()
        try bench.write("One/a.jpg", "a")
        try bench.write("Two/b.jpg", "b")
        let report = try await bench.run(try await bench.job())
        try bench.rename("Images/a.jpg", "Images/temporary.jpg")
        try bench.rename("Images/b.jpg", "Images/a.jpg")
        try bench.rename("Images/temporary.jpg", "Images/b.jpg")
        let undo = try await bench.undo(report.entry)
        #expect(undo.count == 2 && undo.failures.isEmpty)
        // Each is back in its own folder, under the name it was given.
        #expect(bench.read("One/b.jpg") == "a")
        #expect(bench.read("Two/a.jpg") == "b")
    }

    @Test func undoNeverPutsOneFileInPlaceOfADeletedOne() async throws {
        let bench = try Workbench()
        try bench.write("One/a.jpg", "a")
        try bench.write("Two/b.jpg", "b")
        let report = try await bench.run(try await bench.job())
        try FileManager.default.removeItem(atPath: bench.root + "/Images/a.jpg")
        try bench.rename("Images/b.jpg", "Images/a.jpg")
        let undo = try await bench.undo(report.entry)
        #expect(undo.count == 1)
        #expect(undo.failures == [MoveFailure(path: "Images/a.jpg", problem: .missing)])
        #expect(bench.read("Two/a.jpg") == "b")
        #expect(!bench.exists("One/a.jpg"))
    }

    @Test func renamedFilesNeverOverwriteEither() async throws {
        let bench = try Workbench()
        try bench.write("photo.jpg", "mine")
        let report = try await bench.run(try await bench.job())
        try bench.rename("Images/photo.jpg", "Images/goa.jpg")
        try bench.write("goa.jpg", "already here")
        let undo = try await bench.undo(report.entry)
        #expect(bench.read("goa.jpg") == "already here")
        #expect(bench.read("goa 2.jpg") == "mine")
        #expect(undo.renamedCount == 1 && undo.keptNameCount == 1)
    }

    /// Two names for one file share its number, so the number alone can't
    /// tell them apart.
    @Test func hardLinksAreNotMixedUp() async throws {
        let bench = try Workbench()
        try bench.write("One/a.jpg", "shared")
        try FileManager.default.createDirectory(atPath: bench.root + "/Two", withIntermediateDirectories: true)
        try FileManager.default.linkItem(atPath: bench.root + "/One/a.jpg", toPath: bench.root + "/Two/b.jpg")
        let report = try await bench.run(try await bench.job())
        #expect(report.count == 2)
        try FileManager.default.removeItem(atPath: bench.root + "/Images/a.jpg")
        let undo = try await bench.undo(report.entry)
        #expect(undo.count == 1)
        #expect(bench.read("Two/b.jpg") == "shared")
        #expect(!bench.exists("One/a.jpg"))
    }

    @Test func filesTakenElsewhereAreLeftThere() async throws {
        let bench = try Workbench()
        try bench.write("photo.jpg", "mine")
        let report = try await bench.run(try await bench.job())
        try FileManager.default.createDirectory(atPath: bench.root + "/Album", withIntermediateDirectories: true)
        try bench.rename("Images/photo.jpg", "Album/best.jpg")
        let undo = try await bench.undo(report.entry)
        #expect(undo.failures == [MoveFailure(path: "Images/photo.jpg", problem: .missing)])
        #expect(bench.read("Album/best.jpg") == "mine")
    }

    /// Looking for a renamed file must not lead through a link to the outside.
    @Test func undoDoesNotSearchThroughLinks() async throws {
        let bench = try Workbench()
        try bench.write("photo.jpg", "mine")
        let report = try await bench.run(try await bench.job())
        let outside = bench.folder.home.path + "/Outside"
        try bench.rename("Images/photo.jpg", "Images/goa.jpg")
        try FileManager.default.moveItem(atPath: bench.root + "/Images", toPath: outside)
        try FileManager.default.createSymbolicLink(atPath: bench.root + "/Images", withDestinationPath: outside)
        let undo = try await bench.undo(report.entry)
        #expect(undo.count == 0)
        #expect(FileManager.default.fileExists(atPath: outside + "/goa.jpg"))
    }

    /// An undo cut short had put the file back. Something else has its sorted name now.
    @Test func resumedUndoLeavesNewFilesAlone() async throws {
        let bench = try Workbench()
        try bench.write("photo.jpg", "mine")
        let report = try await bench.run(try await bench.job())
        try bench.rename("Images/photo.jpg", "photo.jpg")
        try bench.write("Images/photo.jpg", "stranger")
        let undo = try await bench.undo(report.entry)
        #expect(undo.failures.isEmpty)
        #expect(bench.read("photo.jpg") == "mine")
        #expect(bench.read("Images/photo.jpg") == "stranger")
        #expect(!bench.exists("photo 2.jpg"))
    }

    @Test func keepsFilesAddedToOurFoldersLater() async throws {
        let bench = try Workbench()
        try bench.write("a.jpg", "a")
        let report = try await bench.run(try await bench.job())
        try bench.write("Images/later.jpg", "later")
        _ = try await bench.undo(report.entry)
        #expect(bench.read("Images/later.jpg") == "later")
        #expect(bench.read("a.jpg") == "a")
    }

    @Test func carriesOnPastFilesItCannotMove() async throws {
        let bench = try Workbench()
        for path in ["ok.jpg", "gone.jpg", "locked.jpg", "Shut/inside.jpg"] { try bench.write(path, path) }
        let job = try await bench.job()
        let manager = FileManager.default
        try manager.removeItem(atPath: bench.root + "/gone.jpg")
        try manager.setAttributes([.immutable: true], ofItemAtPath: bench.root + "/locked.jpg")
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: bench.root + "/Shut")
        defer {
            try? manager.setAttributes([.immutable: false], ofItemAtPath: bench.root + "/locked.jpg")
            try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bench.root + "/Shut")
        }
        let report = try await bench.run(job)
        #expect(report.count == 1)
        #expect(Set(report.failures.map { "\($0.path) \($0.problem)" }) == ["gone.jpg missing", "locked.jpg locked", "Shut/inside.jpg permission"])
        #expect(bench.read("locked.jpg") == "locked.jpg")
        #expect(bench.read("Shut/inside.jpg") == "Shut/inside.jpg")
        _ = try await bench.undo(report.entry)
        #expect(bench.read("ok.jpg") == "ok.jpg")
    }

    /// A link swapped in for a destination folder must not lead files away.
    @Test func linksCannotLeadFilesOutside() async throws {
        let bench = try Workbench()
        try bench.write("a.jpg", "a")
        let job = try await bench.job()
        let outside = bench.folder.home.appending(path: "Outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: bench.root + "/Images", withDestinationPath: outside.path)
        let report = try await bench.run(job)
        #expect(report.count == 0)
        #expect(report.failures.map(\.problem) == [.blockedFolder])
        #expect(bench.read("a.jpg") == "a")
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)
    }

    @Test func movesNothingWithoutALog() async throws {
        let bench = try Workbench()
        try bench.write("a.jpg", "a")
        // A file where the history folder should be makes saving impossible.
        try Data().write(to: bench.history.directory)
        let report = try await bench.run(try await bench.job())
        #expect(report.count == 0)
        #expect(report.failures.map(\.problem) == [.noLog])
        #expect(bench.read("a.jpg") == "a")
        #expect(!bench.exists("Images"))
    }

    @Test func refusesProtectedFolders() async throws {
        let bench = try Workbench()
        try bench.write("a.jpg", "a")
        let job = try await bench.job()
        var report: MoveReport?
        for await event in FileMover(history: bench.history, pathGuard: PathGuard(home: bench.root)).run(job) {
            if case .finished(let result) = event { report = result }
        }
        #expect(report?.count == 0)
        #expect(bench.read("a.jpg") == "a")
    }

    /// Rebuilds what a crash leaves behind: moves written down, some carried
    /// out, none confirmed, and the last line cut off.
    @Test func undoWorksAfterACrash() async throws {
        let bench = try Workbench()
        for index in 0..<6 { try bench.write("Old/\(index).jpg", "\(index)") }
        let before = try bench.snapshot()
        let report = try await bench.run(try await bench.job())

        let url = bench.history.journalURL(report.entry.id)
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").filter { !$0.contains("\"done\"") }
        try (lines.joined(separator: "\n") + "\n{\"kind\":\"done\",\"ids\":[0,1").write(to: url, atomically: true, encoding: .utf8)
        var entry = report.entry
        entry.state = .running
        entry.movedCount = 0
        try bench.history.save(entry)
        // Two of the planned moves hadn't happened yet. One of those names has
        // since been taken by an unrelated file.
        for name in ["4.jpg", "5.jpg"] { try FileManager.default.moveItem(atPath: "\(bench.root)/Images/\(name)", toPath: "\(bench.root)/Old/\(name)") }
        try bench.write("Images/5.jpg", "stranger")

        let recovered = try #require(bench.history.entriesAfterLaunch().first)
        #expect(recovered.state == .finished)
        #expect(recovered.wasInterrupted)
        #expect(recovered.canUndo)
        let undo = try await bench.undo(recovered)
        #expect(undo.failures.isEmpty)
        #expect(bench.read("Images/5.jpg") == "stranger")
        try FileManager.default.removeItem(atPath: bench.root + "/Images")
        #expect(try bench.snapshot().mapValues { $0.split(separator: "|")[0] } == before.mapValues { $0.split(separator: "|")[0] })
    }

    @Test func undoCanBeResumed() async throws {
        let bench = try Workbench()
        for index in 0..<4 { try bench.write("\(index).jpg", "\(index)") }
        let report = try await bench.run(try await bench.job())
        // As if an undo had moved one file back and then been cut short.
        try FileManager.default.moveItem(atPath: bench.root + "/Images/2.jpg", toPath: bench.root + "/2.jpg")
        let undo = try await bench.undo(report.entry)
        #expect(undo.count == 4)
        #expect(undo.failures.isEmpty)
        #expect((0..<4).allSatisfy { bench.read("\($0).jpg") == "\($0)" })
        #expect(!bench.exists("Images"))
        // Undoing twice does nothing more.
        #expect(try await bench.undo(undo.entry).count == 0)
    }

    @Test func stoppingPartwayCanStillBeUndone() async throws {
        let bench = try Workbench()
        for index in 0..<3000 { try bench.folder.file("\(index).jpg") }
        let report = try await bench.run(try await bench.job(), stopAfterFirst: true)
        #expect(report.wasStopped)
        #expect(report.failures.isEmpty)
        #expect(report.count > 0 && report.count < 3000)
        let undo = try await bench.undo(report.entry)
        #expect(undo.count == report.count)
        #expect(try FileManager.default.contentsOfDirectory(atPath: bench.root).count == 3000)
    }

    @Test func findsOnlyFoldersItEmptied() async throws {
        let bench = try Workbench()
        for path in ["Empty/Deep/a.jpg", "Empty/b.jpg", "Mixed/c.jpg", "Finder/d.jpg"] { try bench.write(path, path) }
        try bench.write("Mixed/.config", "hidden but important")
        try bench.write("Finder/.DS_Store", "x")
        try FileManager.default.createDirectory(atPath: bench.root + "/Was Already Empty", withIntermediateDirectories: true)
        let report = try await bench.run(try await bench.job())
        #expect(report.emptyFolders == ["Empty", "Finder"])

        // Stand-in for the Trash, so tests leave nothing in the real one.
        let bin = bench.folder.home.appending(path: "Bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let cleaner = EmptyFolderCleaner { try FileManager.default.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) }
        try bench.write("Finder/just saved.txt", "new")
        #expect(cleaner.clean(report.emptyFolders, in: bench.root) == ["Finder"])
        #expect(!bench.exists("Empty"))
        #expect(bench.read("Finder/just saved.txt") == "new")

        // Undo brings the trashed folders back.
        _ = try await bench.undo(report.entry)
        #expect(bench.read("Empty/Deep/a.jpg") == "Empty/Deep/a.jpg")
    }

    @Test func movesManyFilesAndBack() async throws {
        let bench = try Workbench()
        let extensions = ["jpg", "mov", "mp3", "txt", "pdf", "xlsx", "zip", "swift"]
        for group in 0..<TestFolder.groups {
            let directory = bench.root + "/Group \(group)"
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            for index in 0..<1000 { close(open("\(directory)/file \(index).\(extensions[index % 8])", O_CREAT | O_WRONLY, 0o644)) }
        }
        let job = try await bench.job()
        let clock = ContinuousClock()
        var start = clock.now
        let report = try await bench.run(job)
        print("PERF organize \(TestFolder.manyFiles): \(clock.now - start), \(report.renamedCount) renamed")
        #expect(report.count == TestFolder.manyFiles)
        #expect(report.failures.isEmpty)
        // Many renamed files mustn't make undo slow, or lose any.
        let photos = try FileManager.default.contentsOfDirectory(atPath: bench.root + "/Images")
        for (index, name) in photos.enumerated() { try bench.rename("Images/" + name, "Images/Holiday \(index).jpg") }
        start = clock.now
        let undo = try await bench.undo(report.entry)
        print("PERF undo: \(clock.now - start)")
        #expect(undo.count == TestFolder.manyFiles && undo.failures.isEmpty)
        #expect(undo.keptNameCount == photos.count)
        #expect(try FileManager.default.contentsOfDirectory(atPath: bench.root + "/Group 3").count == 1000)
        #expect(!bench.exists("Images"))
    }
}
