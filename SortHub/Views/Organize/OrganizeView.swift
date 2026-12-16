import SwiftUI

struct OrganizeView: View {
    @Environment(OrganizeViewModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDropTarget = false

    var body: some View {
        ZStack {
            switch model.phase {
            case .pick:
                PickFolderView(isDropTarget: isDropTarget).transition(.opacity)
            case .scanning:
                ScanningView().transition(.opacity)
            case .review:
                if let group = model.openGroup {
                    GroupDetailView(group: group).transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    ReviewView().transition(.opacity)
                }
            case .working:
                WorkingView().transition(.opacity)
            case .done:
                if let outcome = model.outcome {
                    DoneView(outcome: outcome).transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: model.phase)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: model.openGroup?.id)
        .onChange(of: model.phase) { _, phase in
            if let text = announcement(for: phase) { AccessibilityNotification.Announcement(text).post() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.tint, lineWidth: 3)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.open(url)
            return true
        } isTargeted: { isDropTarget = $0 }
        .alert(model.notice?.title ?? "", isPresented: Binding(
            get: { model.notice != nil },
            set: { if !$0 { model.notice = nil } }
        )) {
            if model.notice?.isAboutFolder == false {
                Button("OK", role: .cancel) {}
            } else {
                Button("Choose Another Folder…") { model.chooseFolder() }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text(model.notice?.message ?? "")
        }
    }

    /// Told to VoiceOver users when the screen moves on by itself.
    private func announcement(for phase: OrganizeViewModel.Phase) -> String? {
        switch phase {
        case .scanning: return "Scanning \(model.folder?.lastPathComponent ?? "folder")"
        case .review:
            guard let plan = model.plan else { return nil }
            return plan.groups.isEmpty ? "No files to sort" : "\(plan.moveCount.filesText) ready to sort into \(plan.groups.count.formatted()) folders"
        case .working: return model.isUndoing ? "Putting files back" : "Sorting files"
        case .done:
            guard let outcome = model.outcome else { return nil }
            let problems = outcome.report.failures.isEmpty ? "" : ", \(outcome.report.failures.count.filesText) stayed where they were"
            return "\(outcome.report.count.filesText) \(outcome.isUndo ? "put back" : "sorted")\(problems)"
        case .pick: return nil
        }
    }
}
