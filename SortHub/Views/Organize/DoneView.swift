import SwiftUI

struct DoneView: View {
    @Environment(OrganizeViewModel.self) private var model
    let outcome: OrganizeViewModel.Outcome
    @State private var isConfirmingTrash = false

    private var report: MoveReport { outcome.report }
    private var wentWell: Bool { report.count > 0 || (outcome.isUndo && report.failures.isEmpty) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SuccessMark(isSuccess: wentWell)
                Text(title)
                    .font(.system(size: 38, weight: .bold))
                    .multilineTextAlignment(.center)
                    .padding(.top, 28)
                Text(subtitle)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.supporting)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                buttons.padding(.top, 30)
                VStack(spacing: 12) {
                    if !report.emptyFolders.isEmpty { emptyFoldersCard }
                    if outcome.trashedCount > 0 {
                        Label("\(outcome.trashedCount.formatted()) empty \(outcome.trashedCount == 1 ? "folder" : "folders") moved to the Trash", systemImage: "checkmark")
                            .foregroundStyle(Color.supporting)
                    }
                    if !report.failures.isEmpty { ProblemsCard(report: report) }
                }
                .frame(maxWidth: 540)
                .padding(.top, 34)
            }
            .padding(32)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height }
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topLeading) {
            Button { model.goBack() } label: { Label("Home", systemImage: "house.fill") }
                .buttonStyle(GlassButtonStyle())
                .help("Back to the first screen (⌘[)")
                .padding(.horizontal, 32)
                .padding(.top, 8)
        }
        .confirmationDialog(report.emptyFolders.count == 1 ? "Move the empty folder to the Trash?" : "Move \(report.emptyFolders.count.formatted()) empty folders to the Trash?",
                            isPresented: $isConfirmingTrash) {
            Button("Move to Trash", role: .destructive) { model.trashEmptyFolders() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They have no files left in them. If you undo this organization, they come back.")
        }
    }

    private var title: String {
        if outcome.isUndo { return report.failures.isEmpty ? "Everything is back" : report.count > 0 ? "Most files are back" : "Nothing could be put back" }
        if report.count == 0 { return "Nothing was moved" }
        if report.wasStopped { return "Stopped partway" }
        return report.failures.isEmpty ? "All sorted" : "Mostly sorted"
    }

    private var subtitle: String {
        let files = report.count.filesText
        let verb = report.count == 1 ? "is" : "are"
        var text = if outcome.isUndo {
            report.count > 0 ? "\(files) \(verb) where \(report.count == 1 ? "it was" : "they were") before." : "The details are below."
        } else if report.count == 0 {
            report.wasStopped ? "You stopped before any file was moved." : "The details are below."
        } else {
            "\(files), \(report.size.fileSizeText), \(verb) now in \(report.entry.folderCount.formatted()) \(report.entry.folderCount == 1 ? "folder" : "folders")."
        }
        if report.renamedCount > 0 { text += report.renamedCount == 1 ? " 1 got a number, because its name was taken." : " \(report.renamedCount.formatted()) got a number, because their names were taken." }
        if let kept = report.keptNameText { text += " " + kept }
        return text
    }

    private var buttons: some View {
        HStack(spacing: 14) {
            if model.canUndoOutcome {
                Button { model.undoOutcome() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(GlassButtonStyle())
                    .help("Put every file back (⌘Z)")
            }
            Button("Show in Finder") { model.showFolder() }
                .buttonStyle(PrimaryButtonStyle())
            Button("Sort Another Folder") { model.reset() }
                .buttonStyle(GlassButtonStyle())
        }
    }

    private var emptyFoldersCard: some View {
        let count = report.emptyFolders.count
        return HStack(spacing: 14) {
            Image(systemName: "folder.badge.minus").font(.system(size: 22)).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(count == 1 ? "1 folder is now empty" : "\(count.formatted()) folders are now empty").font(.headline)
                Text(report.emptyFolders.prefix(3).joined(separator: ", ") + (count > 3 ? " and \((count - 3).formatted()) more" : ""))
                    .foregroundStyle(Color.supporting)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("Move to Trash…") { isConfirmingTrash = true }.buttonStyle(GlassButtonStyle())
        }
        .padding(16)
        .glass(radius: 18)
    }
}

/// A glass disc whose checkmark draws itself in.
private struct SuccessMark: View {
    let isSuccess: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    var body: some View {
        let tint = isSuccess ? Color(hex: 0x34D57B) : Color(hex: 0xFFB23E)
        ZStack {
            EllipticalGradient(colors: [tint.opacity(0.6), tint.opacity(0)], center: .center).frame(width: 340, height: 340)
            Circle().fill(.white.opacity(0.12)).frame(width: 152, height: 152)
                .overlay { Circle().strokeBorder(.white.opacity(0.35)) }
            Circle().fill(tint.gradient).frame(width: 124, height: 124)
                .overlay { Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: .init(x: 0.5, y: 0.02), startRadius: 0, endRadius: 84)) }
                .overlay { Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5) }
            if isSuccess {
                CheckShape()
                    .trim(from: 0, to: isDrawn ? 1 : 0)
                    .stroke(.white, style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
                    .frame(width: 52, height: 40)
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
            } else {
                Image(systemName: "exclamationmark").font(.system(size: 56, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(height: 170)
        .scaleEffect(isDrawn || reduceMotion ? 1 : 0.7)
        .onAppear {
            if reduceMotion { isDrawn = true } else { withAnimation(.spring(duration: 0.6, bounce: 0.35).delay(0.1)) { isDrawn = true } }
        }
        .accessibilityHidden(true)
    }
}

private struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

/// Says plainly which files stayed put, and why.
struct ProblemsCard: View {
    let report: MoveReport

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("\(report.failures.count.filesText) stayed where \(report.failures.count == 1 ? "it was" : "they were")", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .symbolRenderingMode(.multicolor)
            ForEach(report.problems, id: \.problem) { group in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(group.paths.prefix(30), id: \.self) { Text($0).lineLimit(1).truncationMode(.middle) }
                        if group.paths.count > 30 { Text("and \((group.paths.count - 30).formatted()) more") }
                    }
                    .font(.callout)
                    .foregroundStyle(Color.supporting)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                } label: {
                    Text("\(group.paths.count.filesText) \(group.problem.explanation(group.paths.count))")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet()
    }
}

extension MoveReport {
    /// Explains names that differ from before, or `nil` when there are none.
    var keptNameText: String? {
        switch keptNameCount {
        case 0: nil
        case 1: "1 file you renamed kept its new name."
        default: "\(keptNameCount.formatted()) files you renamed kept their new names."
        }
    }
}
