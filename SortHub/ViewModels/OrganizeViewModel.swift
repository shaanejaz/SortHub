import AppKit
import Observation

@MainActor @Observable
final class OrganizeViewModel {
    enum Phase: Equatable { case pick, scanning, review, working, done }

    /// How the last organization or undo went, for the Done screen.
    struct Outcome: Equatable {
        var report: MoveReport
        let isUndo: Bool
        /// Empty folders moved to the Trash from the Done screen.
        var trashedCount = 0
    }

    struct Notice: Equatable, Identifiable {
        let title: String
        let message: String
        /// Whether picking a different folder would solve it.
        var isAboutFolder = true
        var id: String { title }
    }

    /// A folder shown while its files fly in.
    struct Destination: Equatable {
        let title: String
        let kind: GroupKind
        let count: Int
        let categories: [FileCategory]
    }

    /// Shortest time to show screens that a small folder would only flash by.
    struct Pace: Sendable {
        var scanning: Duration
        var working: Duration
        /// For the papers still in the air once the work is done.
        var settling: Duration

        static let standard = Pace(scanning: .milliseconds(1400), working: .milliseconds(3600), settling: .seconds(Double(StormScene.settling)))
        static let none = Pace(scanning: .zero, working: .zero, settling: .zero)
    }

    private(set) var phase = Phase.pick
    private(set) var folder: URL?
    private(set) var files: [FileItem] = []
    private(set) var stats: [FileCategory: CategoryStats] = [:]
    private(set) var totalSize: Int64 = 0
    private(set) var summary: ScanSummary?
    var notice: Notice?

    private(set) var plan: MovePlan?
    private(set) var isPlanning = false
    /// True until the folders for a new scan have made their entrance.
    private(set) var isFreshScan = false
    /// Ticked files per group, kept up to date as boxes change.
    private(set) var selected: [PlanGroup.ID: CategoryStats] = [:]
    private(set) var selectedTotal = CategoryStats()
    /// Unticked files, by scan index. Kept when the arrangement changes, so a
    /// file someone chose to leave alone is never quietly ticked again.
    private var excluded: [Bool] = [] { didSet { ticksVersion += 1 } }

    /// Paths unticked before a scan that has to remember them.
    @ObservationIgnored private var leftOut: Set<String> = []

    private(set) var progress = MoveProgress()
    private(set) var isUndoing = false
    /// The work is done and the last papers are landing.
    private(set) var isSettling = false
    /// Where files are going, most notable folders only. An undo right after
    /// shows the same ones.
    private(set) var destinations: [Destination] = []
    private(set) var flyers: [StormScene.Flyer] = []
    private(set) var outcome: Outcome?

    /// The group whose files are listed.
    private(set) var openGroup: PlanGroup?
    private(set) var rows: [PreviewRow] = [] { didSet { rowsVersion += 1 } }
    /// Cheap stand-ins for comparing 100,000 rows or ticks at a time.
    private(set) var rowsVersion = 0
    private(set) var ticksVersion = 0
    private(set) var sort = PreviewSort()

    let folders: FolderAccess
    let settings: AppSettings
    let history: HistoryViewModel
    @ObservationIgnored private let cleaner: EmptyFolderCleaner
    @ObservationIgnored private var stopSignal: StopSignal?
    @ObservationIgnored private let pace: Pace
    @ObservationIgnored private var phaseStart = ContinuousClock.now
    @ObservationIgnored private var showTask: Task<Void, Never>?
    @ObservationIgnored private let scanner: FileScanner
    @ObservationIgnored private let planner: SortPlanner
    @ObservationIgnored private let opener: FileOpener
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var planTask: Task<Void, Never>?
    @ObservationIgnored private var rowsTask: Task<Void, Never>?

    init(folders: FolderAccess, settings: AppSettings, history: HistoryViewModel, scanner: FileScanner = FileScanner(),
         planner: SortPlanner = SortPlanner(), opener: FileOpener = FileOpener(), cleaner: EmptyFolderCleaner = EmptyFolderCleaner(),
         pace: Pace = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .none : .standard) {
        self.pace = pace
        self.history = history
        self.cleaner = cleaner
        self.folders = folders
        self.settings = settings
        self.scanner = scanner
        self.planner = planner
        self.opener = opener
        settings.subfoldersChanged = { [weak self] in self?.subfoldersChanged() }
    }

    /// Categories that have files, in their fixed display order.
    var visibleCategories: [FileCategory] { FileCategory.allCases.filter { stats[$0] != nil } }

    // MARK: Choosing

    func chooseFolder() {
        Task {
            if let url = await folders.chooseFolder() { open(url) }
        }
    }

    /// Opens a shortcut directly once allowed; the first time, asks.
    func open(_ quick: QuickFolder) {
        Task {
            if let url = folders.reopen(path: quick.url.path) { return open(url) }
            if let url = await folders.chooseFolder(startingAt: quick.url) { open(url) }
        }
    }

    func open(_ recent: RecentFolder) {
        Task {
            if let url = folders.reopen(path: recent.path) { return open(url) }
            let last = URL(filePath: recent.path, directoryHint: .isDirectory)
            if let url = await folders.chooseFolder(startingAt: last) { open(url) }
        }
    }

    func open(_ url: URL) {
        guard !isBusy else { return }
        folders.activate(url)
        if let rejection = scanner.pathGuard.rejection(for: url) {
            reset()
            notice = Notice(title: rejection.title, message: rejection.message)
            return
        }
        folders.remember(url)
        folder = url
        rescan()
    }

    // MARK: Scanning

    func rescan() {
        leftOut = []
        scan()
    }

    /// The plan on screen was made with the old setting. Organizing it could
    /// move files out of folders that were meant to be left alone.
    private func subfoldersChanged() {
        guard phase == .review || phase == .scanning else { return }
        let seen = Set(files.map(\.path))
        leftOut = leftOut.filter { !seen.contains($0) }
        for (file, isExcluded) in zip(files, excluded) where isExcluded { leftOut.insert(file.path) }
        scan()
    }

    private func scan() {
        guard let folder, !isBusy else { return }
        outcome = nil
        scanTask?.cancel()
        clearResults()
        notice = nil
        phase = .scanning
        let start = ContinuousClock.now
        let events = scanner.scan(folder, options: ScanOptions(includeSubfolders: settings.includeSubfolders))
        scanTask = Task {
            for await event in events {
                if Task.isCancelled { return }
                if case .finished = event {
                    try? await Task.sleep(until: start + pace.scanning)
                    if Task.isCancelled { return }
                }
                handle(event)
            }
        }
    }

    func reset() {
        guard !isBusy else { return }
        outcome = nil
        scanTask?.cancel()
        scanTask = nil
        clearResults()
        folder = nil
        phase = .pick
    }

    /// Files are on the move, so nothing else may start.
    var isBusy: Bool { phase == .working }
    func entranceFinished() { isFreshScan = false }

    var canGoBack: Bool { phase != .pick && !isBusy }

    /// One step back: file list to folders, folders to the first screen.
    func goBack() {
        if openGroup != nil { closeGroup() } else { reset() }
    }

    private func handle(_ event: ScanEvent) {
        switch event {
        case .batch(let items):
            files.append(contentsOf: items)
            // Total the batch first so observers see one change, not thousands.
            var updated = stats
            var added: Int64 = 0
            for item in items {
                updated[item.category, default: CategoryStats()].count += 1
                updated[item.category, default: CategoryStats()].size += item.size
                added += item.size
            }
            stats = updated
            totalSize += added
        case .finished(let summary):
            self.summary = summary
            excluded = leftOut.isEmpty ? [Bool](repeating: false, count: files.count) : files.map { leftOut.contains($0.path) }
            isFreshScan = true
            replan()
        case .failed(let failure):
            reset()
            notice = switch failure {
            case .blocked(let rejection): Notice(title: rejection.title, message: rejection.message)
            case .unreadable: Notice(title: "SortHub can’t open that folder",
                                     message: "It may have been moved, or macOS may need your permission. Try choosing it again.")
            }
        }
    }

    private func clearResults() {
        planTask?.cancel()
        rowsTask?.cancel()
        files = []
        stats = [:]
        totalSize = 0
        summary = nil
        plan = nil
        isPlanning = false
        selected = [:]
        selectedTotal = CategoryStats()
        excluded = []
        openGroup = nil
        rows = []
    }

    // MARK: Organizing

    var canOrganize: Bool { phase == .review && !isPlanning && selectedTotal.count > 0 && history.activity == nil }

    func organize() {
        guard canOrganize, let plan, let folder else { return }
        planTask?.cancel()
        let job = MoveJob(root: folder.path, bookmark: try? folder.bookmarkData(options: .withSecurityScope), plan: plan, files: files, excluded: excluded)
        let stop = StopSignal()
        stopSignal = stop
        destinations = Self.destinations(in: plan, selected: selected)
        begin(total: selectedTotal.count, isUndo: false)
        Task {
            for await event in FileMover(history: history.service, pathGuard: scanner.pathGuard).run(job, stop: stop) {
                switch event {
                case .progress(let progress): self.progress = progress
                case .finished(let report):
                    stopSignal = nil
                    if report.count > 0 { history.record(report.entry) }
                    await settle(atOnce: report.wasStopped)
                    finish(Outcome(report: report, isUndo: false))
                }
            }
        }
    }

    /// Finishes the current file, then stops. What's been moved can be undone.
    /// Once every file is moved, only the animation is left to stop.
    func stopOrganizing() {
        stopSignal?.stop()
        showTask?.cancel()
    }

    /// Lets the animation come to its end. Every file has been moved by now,
    /// and Stop or quitting cuts it short.
    private func settle(atOnce: Bool = false) async {
        let start = phaseStart
        let show = Task { [pace] in
            if !atOnce { try? await Task.sleep(until: start + pace.working) }
            isSettling = true
            if !Task.isCancelled { try? await Task.sleep(for: pace.settling) }
        }
        showTask = show
        await show.value
        showTask = nil
    }

    private static func destinations(in plan: MovePlan, selected: [PlanGroup.ID: CategoryStats]) -> [Destination] {
        let groups = plan.groups.filter { (selected[$0.id]?.count ?? 0) > 0 }
        let largest = Set(groups.sorted { (selected[$0.id]?.count ?? 0) > (selected[$1.id]?.count ?? 0) }.prefix(StormLayout.maxFolders).map(\.id))
        return groups.filter { largest.contains($0.id) }
            .map { Destination(title: $0.title, kind: $0.kind, count: selected[$0.id]?.count ?? 0, categories: $0.categories) }
    }

    var canUndoOutcome: Bool { phase == .done && outcome?.isUndo == false && outcome?.report.entry.canUndo == true }

    func undoOutcome() {
        guard canUndoOutcome, let entry = outcome?.report.entry else { return }
        let previous = outcome
        begin(total: entry.movedCount, isUndo: true)
        Task {
            let watcher = Task {
                while !Task.isCancelled {
                    if let current = history.activity?.progress, current.total > 0 { progress = current }
                    try? await Task.sleep(for: .milliseconds(60))
                }
            }
            let report = await history.undo(entry)
            watcher.cancel()
            if let report {
                progress.done = report.count + report.failures.count
                await settle()
            }
            if let report { finish(Outcome(report: report, isUndo: true)) } else {
                outcome = previous
                phase = .done
            }
        }
    }

    private func begin(total: Int, isUndo: Bool) {
        closeGroup()
        progress = MoveProgress(done: 0, total: total)
        isUndoing = isUndo
        isSettling = false
        // Even a few files get a proper storm, and many get a fuller one.
        flyers = StormScene.flyers(count: min(max(total, 130), 220), folders: destinations.map { folder in
            (folder.count, folder.categories.compactMap { FileCategory.allCases.firstIndex(of: $0) })
        })
        outcome = nil
        phaseStart = .now
        phase = .working
    }

    private func finish(_ outcome: Outcome) {
        self.outcome = outcome
        phase = .done
        // The scan no longer matches the folder.
        clearResults()
    }

    func trashEmptyFolders() {
        guard let outcome, let root = folder?.path, !outcome.report.emptyFolders.isEmpty else { return }
        let left = cleaner.clean(outcome.report.emptyFolders, in: root)
        self.outcome?.trashedCount += outcome.report.emptyFolders.count - left.count
        self.outcome?.report.emptyFolders = left
        if !left.isEmpty {
            notice = Notice(title: left.count == 1 ? "One folder stayed" : "\(left.count.formatted()) folders stayed",
                            message: "They aren’t empty anymore, or macOS wouldn’t let SortHub move them.", isAboutFolder: false)
        }
    }

    func showFolder() {
        guard let folder else { return }
        Task { try? await opener.open(folder) }
    }

    /// Called after an undo from History, which may change the folder on screen.
    func folderChanged(_ path: String) {
        guard let current = folder?.path, HistoryViewModel.overlaps(current, path) else { return }
        switch phase {
        case .review, .scanning: rescan()
        case .done: reset()
        case .pick, .working: break
        }
    }

    // MARK: Arranging

    var rule: ArrangeRule {
        get { settings.rule }
        set {
            guard newValue != settings.rule else { return }
            settings.rule = newValue
            if summary != nil { replan() }
        }
    }

    /// Rebuilds the plan from the files already scanned. The old plan stays on
    /// screen until the new one is ready.
    private func replan() {
        guard let root = folder?.path else { return }
        planTask?.cancel()
        isPlanning = true
        let work = Task.detached(priority: .userInitiated) { [planner, files, rule] in
            planner.plan(files, root: root, rule: rule)
        }
        planTask = Task {
            let plan = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled, let plan else { return }
            closeGroup()
            self.plan = plan
            recountSelection()
            isPlanning = false
            phase = .review
        }
    }

    // MARK: Ticking

    enum Tick { case on, off, mixed }

    func isIncluded(_ file: Int) -> Bool { excluded.indices.contains(file) && !excluded[file] }

    func tick(for group: PlanGroup) -> Tick {
        let count = selected[group.id]?.count ?? 0
        if count == 0 { return .off }
        return count == group.moves.count ? .on : .mixed
    }

    func setIncluded(_ included: Bool, file: Int, in group: PlanGroup) { setIncluded(included, files: [file], in: group) }

    func setIncluded(_ included: Bool, files changed: [Int], in group: PlanGroup) {
        var updated = excluded
        var change = CategoryStats()
        for file in changed where updated.indices.contains(file) && updated[file] == included {
            updated[file] = !included
            change.count += 1
            change.size += files[file].size
        }
        guard change.count > 0 else { return }
        excluded = updated
        let sign = included ? 1 : -1
        var chosen = selected[group.id] ?? CategoryStats()
        chosen.count += sign * change.count
        chosen.size += Int64(sign) * change.size
        selected[group.id] = chosen
        selectedTotal = CategoryStats(count: selectedTotal.count + sign * change.count, size: selectedTotal.size + Int64(sign) * change.size)
    }

    func setIncluded(_ included: Bool, group: PlanGroup) {
        var updated = excluded
        for move in group.moves { updated[move.file] = !included }
        excluded = updated
        let old = selected[group.id] ?? CategoryStats()
        let new = included ? group.stats : CategoryStats()
        selected[group.id] = new
        selectedTotal.count += new.count - old.count
        selectedTotal.size += new.size - old.size
    }

    private func recountSelection() {
        var counts: [PlanGroup.ID: CategoryStats] = [:]
        var total = CategoryStats()
        for group in plan?.groups ?? [] {
            var stats = CategoryStats()
            for move in group.moves where !excluded[move.file] {
                stats.count += 1
                stats.size += files[move.file].size
            }
            counts[group.id] = stats
            total.count += stats.count
            total.size += stats.size
        }
        selected = counts
        selectedTotal = total
    }

    // MARK: File list

    func open(_ group: PlanGroup) {
        openGroup = group
        rows = []
        loadRows()
    }

    /// Opens a listed file in its usual app.
    func openFile(_ file: Int) {
        guard files.indices.contains(file) else { return }
        let item = files[file]
        switch FileOpener.action(for: item.url) {
        case .reveal: opener.reveal(item.url)
        case .missing:
            notice = Notice(title: "“\(item.name)” isn’t there anymore",
                            message: "It was moved or deleted after the scan. Scan again to update the list.", isAboutFolder: false)
        case .open:
            Task {
                do { try await opener.open(item.url) } catch {
                    notice = Notice(title: "“\(item.name)” couldn’t be opened", message: error.localizedDescription, isAboutFolder: false)
                }
            }
        }
    }

    func revealFile(_ file: Int) {
        if files.indices.contains(file) { opener.reveal(files[file].url) }
    }

    func closeGroup() {
        rowsTask?.cancel()
        openGroup = nil
        rows = []
    }

    func sort(by sort: PreviewSort) {
        guard sort != self.sort else { return }
        self.sort = sort
        loadRows()
    }

    private func loadRows() {
        guard let group = openGroup, let plan else { return }
        rowsTask?.cancel()
        let existing = rows
        let work = Task.detached(priority: .userInitiated) { [files, sort] in
            PreviewSorter.sort(existing.isEmpty ? PreviewSorter.rows(for: group, in: plan, files: files) : existing, by: sort)
        }
        rowsTask = Task {
            let sorted = await work.value
            if !Task.isCancelled { rows = sorted }
        }
    }
}
