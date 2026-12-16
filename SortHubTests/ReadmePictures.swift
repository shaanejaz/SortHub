import AppKit
import SwiftUI
import Testing
@testable import SortHub

extension WindowTests {
/// Takes the pictures in README.md from the app itself, using dummy files.
/// Not part of a normal test run; see Scripts/make-readme-pictures.sh.
@MainActor
struct ReadmePictures {
    @Observable final class Clock { var moment = StormMoment(time: 0) }

    private struct Stage: View {
        let clock: Clock
        let section: AppSection
        var body: some View { RootView(section: .constant(section)).environment(\.stormMoment, clock.moment) }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["README_PICTURES"] != nil))
    func take() async throws {
        let folder = try TestFolder()
        let root = folder.root.appending(path: "Downloads", directoryHint: .isDirectory)
        let kinds: [(name: String, ext: String, count: Int, kilobytes: Int)] = [
            ("IMG_", "jpg", 34_000, 3_400), ("Invoice ", "pdf", 14_000, 420), ("Clip ", "mov", 6_000, 48_000), ("Track ", "mp3", 11_000, 5_200),
            ("Notes ", "txt", 12_000, 12), ("Budget ", "xlsx", 7_000, 90), ("Pitch ", "key", 2_000, 8_000), ("Backup ", "zip", 5_000, 22_000),
            ("View ", "swift", 8_000, 9), ("Installer ", "dmg", 1_000, 120_000),
        ]
        for kind in kinds {
            let directory = root.path + "/From old Mac/\(kind.ext)"
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            for index in 1...kind.count {
                let path = "\(directory)/\(kind.name)\(kind.name == "IMG_" ? index + 1000 : index).\(kind.ext)"
                let file = open(path, O_CREAT | O_WRONLY, 0o644)
                // Sparse, so they have a size without filling the disk.
                ftruncate(file, off_t(kind.kilobytes * 1000 * (40 + index * 37 % 120) / 100))
                close(file)
                let date = timeval(tv_sec: 1_700_000_000 + index * 7_919 % 80_000_000, tv_usec: 0)
                utimes(path, [date, date])
            }
        }
        let defaults = try #require(UserDefaults(suiteName: "SortHubTests-readme"))
        defaults.removePersistentDomain(forName: "SortHubTests-readme")
        let model = OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: folder.historyModel(defaults), scanner: folder.scanner,
                                      pace: .init(scanning: .zero, working: .zero, settling: .seconds(60)))
        let output = FileManager.default.temporaryDirectory.appending(path: "ReadmePictures", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let clock = Clock()
        let host = NSHostingView(rootView: Stage(clock: clock, section: .organize).environment(model).environment(model.settings).environment(model.history))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1120, height: 740), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        func shoot(_ name: String) throws {
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try #require(bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.95])).write(to: output.appending(path: name + ".jpg"))
        }

        try await Task.sleep(for: .seconds(1))
        try shoot("pick")
        model.open(root)
        while model.phase != .review { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .seconds(1.5))
        try shoot("review")
        model.open(try #require(model.plan?.groups.first))
        try await Task.sleep(for: .seconds(1.5))
        try shoot("files")
        model.closeGroup()
        try await Task.sleep(for: .milliseconds(600))

        // One frame for each step of real progress, so the counter is genuine
        // even though the film is shorter than the work.
        let rate = 25.0, length = 4.4
        model.organize()
        var frame = 0
        while !model.isSettling {
            let next = Double(frame) / (rate * length)
            while model.progress.fraction < next, !model.isSettling { try await Task.sleep(for: .milliseconds(2)) }
            if model.isSettling { break }
            clock.moment = StormMoment(time: Double(frame) / rate)
            try await Task.sleep(for: .milliseconds(1))
            try shoot(String(format: "storm-%03d", frame))
            frame += 1
        }
        let end = Double(frame) / rate
        try await Task.sleep(for: .seconds(1))
        for step in 0..<Int(Double(StormScene.settling) * rate) + 2 {
            clock.moment = StormMoment(time: end + Double(step) / rate, settledFrom: end)
            try await Task.sleep(for: .milliseconds(5))
            try shoot(String(format: "storm-%03d", frame))
            frame += 1
        }
        model.stopOrganizing()
        while model.phase != .done { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .seconds(1.5))
        try shoot("done")
        #expect(model.outcome?.report.count == 100_000)
        print("PERF pictures: \(frame) frames in \(output.path)")
    }
}
}
