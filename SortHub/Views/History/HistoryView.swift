import SwiftUI

struct HistoryView: View {
    @Environment(HistoryViewModel.self) private var history
    @Environment(OrganizeViewModel.self) private var organize
    @State private var forgetting: HistoryEntry?

    var body: some View {
        @Bindable var history = history
        Group {
            if history.entries.isEmpty { emptyState } else { list }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog("Remove “\(forgetting?.folderName ?? "")” from History?", isPresented: Binding(
            get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }
        ), presenting: forgetting) { entry in
            Button("Remove", role: .destructive) { history.forget(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text(entry.canUndo ? "The files stay where they are, but you won’t be able to undo this organization." : "The files stay where they are.")
        }
        .alert("That’s a different folder", isPresented: Binding(get: { history.problem != nil }, set: { if !$0 { history.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(history.problem ?? "") }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("History").font(.system(size: 32, weight: .bold)).padding(.bottom, 6)
                if let report = history.lastReport { UndoResult(report: report) { history.lastReport = nil } }
                LazyVStack(spacing: 12) {
                    ForEach(history.entries) { entry in
                        HistoryRow(entry: entry, undo: { undo(entry) }, forget: { forgetting = entry })
                    }
                }
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 32)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .animation(.smooth(duration: 0.3), value: history.entries)
    }

    private func undo(_ entry: HistoryEntry) {
        history.lastReport = nil
        Task {
            guard let report = await history.undo(entry) else { return }
            history.lastReport = report
            organize.folderChanged(entry.folderPath)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 46, weight: .semibold))
                .frame(width: 108, height: 108)
                .glass(radius: 32, tint: Color(hex: 0x35C9E8))
                .padding(.bottom, 16)
                .accessibilityHidden(true)
            Text("Nothing organized yet").font(.system(size: 28, weight: .bold))
            Text("Each folder you sort will be listed here, so you can undo it later.")
                .font(.system(size: 15))
                .foregroundStyle(Color.supporting)
        }
        .padding(32)
    }
}

private struct HistoryRow: View {
    @Environment(HistoryViewModel.self) private var history
    @Environment(OrganizeViewModel.self) private var organize
    let entry: HistoryEntry
    let undo: () -> Void
    let forget: () -> Void
    @State private var isHovered = false

    private var isUndone: Bool { entry.state == .undone }

    var body: some View {
        HStack(spacing: 18) {
            GlassFolder(tint: entry.categories.first?.tint ?? .gray) {
                ZStack {
                    ForEach(Array(entry.categories.enumerated()), id: \.offset) { index, category in
                        let slot = CGFloat(index) - CGFloat(entry.categories.count - 1) / 2
                        Paper(category: category, width: 24).rotationEffect(.degrees(Double(slot) * 7)).offset(x: slot * 19, y: -13)
                    }
                }
            } glyph: { EmptyView() }
                .frame(width: 78, height: 58)
                .saturation(isUndone ? 0.2 : 1)
                .opacity(isUndone ? 0.6 : 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.folderName).font(.system(size: 16, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(detail).foregroundStyle(Color.supporting).lineLimit(1)
                Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.callout).foregroundStyle(Color.supporting)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            action
        }
        .padding(16)
        .glass(radius: 20, isHovered: isHovered)
        .onHover { isHovered = $0 }
        .help(entry.folderPath)
        .contextMenu { Button("Remove from History…", action: forget).disabled(history.activity != nil) }
    }

    private var detail: String {
        if isUndone { return "Files were put back" }
        let text = "\(entry.movedCount.filesText) into \(entry.folderCount.formatted()) \(entry.folderCount == 1 ? "folder" : "folders"), \(entry.arrangement.lowercased())"
        return entry.wasInterrupted ? text + " (interrupted)" : text
    }

    @ViewBuilder private var action: some View {
        if let activity = history.activity, activity.id == entry.id {
            ProgressView(value: activity.progress.fraction).frame(width: 110).accessibilityLabel("Undoing")
        } else if isUndone {
            Label("Undone", systemImage: "checkmark").foregroundStyle(Color.supporting)
        } else {
            let blocker = history.blocker(of: entry)
            Button(action: undo) { Label("Undo", systemImage: "arrow.uturn.backward") }
                .buttonStyle(GlassButtonStyle())
                .disabled(blocker != nil || history.activity != nil || organize.isBusy || !entry.canUndo)
                .opacity(blocker == nil ? 1 : 0.45)
                .help(blocker == nil ? "Put every file back" : "Undo the newer organization of this folder first")
        }
    }
}

/// Short note after an undo, with details only if something went wrong.
private struct UndoResult: View {
    let report: MoveReport
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("\(report.count.filesText) put back in “\(report.entry.folderName)”", systemImage: "checkmark.circle.fill").font(.headline)
                Spacer()
                Button("Dismiss", systemImage: "xmark", action: dismiss).labelStyle(.iconOnly).buttonStyle(.plain).padding(6).contentShape(.rect)
            }
            .padding(.horizontal, 16)
            .frame(height: 46)
            .glass(radius: 16, tint: Color(hex: 0x34D57B))
            if let kept = report.keptNameText {
                Text(kept).foregroundStyle(Color.supporting).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16)
            }
            if !report.failures.isEmpty { ProblemsCard(report: report) }
        }
    }
}
