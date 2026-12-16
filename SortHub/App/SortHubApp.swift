import SwiftUI

@main
struct SortHubApp: App {
    @State private var settings: AppSettings
    @State private var organize: OrganizeViewModel
    @State private var history: HistoryViewModel
    @State private var section = AppSection.organize
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        // SortHub has one look, dark glass. Set for the whole app so that
        // panels, menus and alerts match the window.
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        let settings = AppSettings()
        let folders = FolderAccess()
        let history = HistoryViewModel(folders: folders)
        let organize = OrganizeViewModel(folders: folders, settings: settings, history: history)
        _settings = State(initialValue: settings)
        _history = State(initialValue: history)
        _organize = State(initialValue: organize)
    }

    var body: some Scene {
        Window("SortHub", id: "main") {
            RootView(section: $section)
                .environment(settings)
                .environment(organize)
                .environment(history)
                .task {
                    delegate.model = organize
                    // Ready before the first storm needs it.
                    Task.detached(priority: .utility) { _ = StormRenderer.shared }
                    await history.load()
                    await PaperArt.prepare(width: FolderArtwork.paperWidth, scale: max(NSScreen.main?.backingScaleFactor ?? 2, 2))
                }
                .frame(minWidth: 940, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose Folder…") { section = .organize; organize.chooseFolder() }
                    .keyboardShortcut("o")
                    .disabled(organize.isBusy)
                Button("Scan Again") { organize.rescan() }
                    .keyboardShortcut("r")
                    .disabled(organize.phase != .review)
                Divider()
                Button("Organize Files") { organize.organize() }
                    .keyboardShortcut(.return)
                    .disabled(section != .organize || !organize.canOrganize)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Last Organization") { undoLast() }
                    .keyboardShortcut("z")
                    .disabled(history.latestUndoable == nil || history.activity != nil || organize.isBusy)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { section = .settings }.keyboardShortcut(",")
            }
            CommandGroup(before: .sidebar) {
                Button("Back") { organize.goBack() }
                    .keyboardShortcut("[")
                    .disabled(section != .organize || !organize.canGoBack)
                Divider()
                Button("Organize") { section = .organize }.keyboardShortcut("1")
                Button("History") { section = .history }.keyboardShortcut("2")
                Divider()
            }
            CommandGroup(replacing: .help) {
                Button("SortHub Support") { section = .support }.keyboardShortcut("?")
                Divider()
                Link("Report a Problem…", destination: SupportLink.problems)
                Link("Message on LinkedIn…", destination: SupportLink.linkedIn)
            }
            CommandMenu("Arrange") { ArrangeMenu(model: organize) }
        }
    }

    private func undoLast() {
        // While typing, ⌘Z belongs to the text field.
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
            text.undoManager?.undo()
            return
        }
        guard let entry = history.latestUndoable else { return }
        if organize.canUndoOutcome, organize.outcome?.report.entry.id == entry.id {
            section = .organize
            organize.undoOutcome()
        } else {
            section = .history
            Task {
                guard let report = await history.undo(entry) else { return }
                history.lastReport = report
                organize.folderChanged(entry.folderPath)
            }
        }
    }
}

/// Stops a move cleanly before quitting, so no file is caught halfway.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: OrganizeViewModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.isBusy else { return .terminateNow }
        model.stopOrganizing()
        Task {
            while model.isBusy { try? await Task.sleep(for: .milliseconds(50)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// Every arranging and sorting choice, also reachable from the menu bar.
private struct ArrangeMenu: View {
    @Bindable var model: OrganizeViewModel

    var body: some View {
        Picker("Group By", selection: $model.rule.first) { ForEach(Arrangement.allCases) { Text($0.title).tag($0) } }
        Picker("Then By", selection: $model.rule.second) {
            Text("Nothing Else").tag(Arrangement?.none)
            ForEach(Arrangement.allCases.filter { $0 != model.rule.first }) { Text($0.title).tag(Optional($0)) }
        }
        Divider()
        Picker("Date Used", selection: $model.rule.dateSource) { ForEach(DateSource.allCases) { Text($0.title).tag($0) } }
        Picker("Date Folders", selection: $model.rule.dateGrouping) { ForEach(DateGrouping.allCases) { Text($0.title).tag($0) } }
        Divider()
        Picker("Sort Files By", selection: Binding(get: { model.sort.key }, set: { model.sort(by: PreviewSort(key: $0, ascending: model.sort.ascending)) })) {
            ForEach(PreviewSort.Key.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
        }
        Toggle("Ascending", isOn: Binding(get: { model.sort.ascending }, set: { model.sort(by: PreviewSort(key: model.sort.key, ascending: $0)) }))
    }
}
