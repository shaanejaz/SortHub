import SwiftUI

/// The dry run: one folder card for each place files will go.
struct ReviewView: View {
    @Environment(OrganizeViewModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 32)
                .padding(.top, 8)
            if let plan = model.plan, !plan.groups.isEmpty {
                ArrangeBar()
                    .padding(.horizontal, 32)
                    .padding(.top, 20)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if model.summary?.rootIsProject == true { projectWarning }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 196, maximum: 320), spacing: 16)], spacing: 16) {
                            ForEach(Array(plan.groups.enumerated()), id: \.element.id) { index, group in
                                FolderCard(group: group, entranceDelay: model.isFreshScan ? min(Double(index) * 0.035, 0.4) : nil)
                            }
                        }
                        notes
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom, spacing: 0) { OrganizeBar() }
                .task {
                    // Cards scrolled to later, or returned to, are simply there.
                    try? await Task.sleep(for: .milliseconds(600))
                    model.entranceFinished()
                }
            } else {
                emptyState
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            BackButton(destination: "Start") { model.goBack() }
            VStack(alignment: .leading, spacing: 4) {
                Text(model.folder?.lastPathComponent ?? "")
                    .font(.system(size: 32, weight: .bold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let plan = model.plan, !plan.groups.isEmpty {
                    Text("\(plan.moveCount.filesText) would go into \(plan.groups.count.formatted()) \(plan.groups.count == 1 ? "folder" : "folders")")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.supporting)
                }
            }
            Spacer(minLength: 20)
            Button("Scan Again", systemImage: "arrow.clockwise") { model.rescan() }
                .labelStyle(.iconOnly)
                .buttonStyle(GlassButtonStyle())
                .help("Scan again (⌘R)")
            Button("Change Folder…") { model.chooseFolder() }
                .buttonStyle(GlassButtonStyle())
        }
    }

    private var projectWarning: some View {
        Label("This folder looks like a code project. Sorting its files could stop the project from working.",
              systemImage: "exclamationmark.triangle.fill")
            .symbolRenderingMode(.multicolor)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(radius: 14)
    }

    @ViewBuilder private var notes: some View {
        let lines = [subfolderText, renameText, inPlaceText, model.summary?.skips.sentence].compactMap { $0 }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) { ForEach(lines, id: \.self) { Text($0) } }
                .font(.callout)
                .foregroundStyle(Color.supporting)
        }
    }

    private var subfolderText: String? {
        model.settings.includeSubfolders ? nil : "Subfolders are off in Settings, so files inside them stay where they are."
    }

    private var renameText: String? {
        guard let count = model.plan?.renamedCount, count > 0 else { return nil }
        return "\(count.filesText) will get a number added, because the name is already taken."
    }

    private var inPlaceText: String? {
        guard let count = model.plan?.inPlaceCount, count > 0 else { return nil }
        return "\(count.filesText) \(count == 1 ? "is" : "are") already in the right place."
    }

    private var emptyState: some View {
        let isSorted = (model.plan?.inPlaceCount ?? 0) > 0
        return VStack(spacing: 14) {
            Spacer()
            Image(systemName: isSorted ? "checkmark.circle.fill" : "folder")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.tint)
            Text(isSorted ? "Already sorted" : "No files to sort here").font(.title.bold())
            Text(isSorted ? "Every file is where this arrangement would put it."
                 : model.settings.includeSubfolders ? "This folder has no loose files."
                 : "Subfolders are off. Turn them on in Settings to look deeper.")
                .foregroundStyle(Color.supporting)
            if isSorted { ArrangeBar().fixedSize().padding(.top, 12) }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }
}

extension ScanSkips {
    /// "Left alone: 2 project folders and 1 link", or `nil` when nothing was skipped.
    var sentence: String? {
        let parts = [
            (projects, "project folder", "project folders"),
            (packages, "app or package", "apps and packages"),
            (links, "link", "links"),
            (unfinishedDownloads, "unfinished download", "unfinished downloads"),
            (unreadable, "item SortHub couldn’t open", "items SortHub couldn’t open"),
        ].filter { $0.0 > 0 }.map { "\($0.0.formatted()) \($0.0 == 1 ? $0.1 : $0.2)" }
        return parts.isEmpty ? nil : "Left alone: \(parts.formatted(.list(type: .and)))."
    }
}

/// Sits under the cards with the running total and the one button that matters.
struct OrganizeBar: View {
    @Environment(OrganizeViewModel.self) private var model

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(model.selectedTotal.count.filesText) selected")
                    .font(.system(size: 17, weight: .semibold))
                    .contentTransition(.numericText(value: Double(model.selectedTotal.count)))
                Text(model.selectedTotal.size.fileSizeText).foregroundStyle(Color.supporting)
            }
            .monospacedDigit()
            .animation(.snappy(duration: 0.25), value: model.selectedTotal)
            .accessibilityElement(children: .combine)
            Spacer()
            Button("Organize") { model.organize() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canOrganize)
                .help("Move the selected files (⌘↩). You can undo this.")
        }
        .padding(.leading, 24)
        .padding(.trailing, 12)
        .frame(height: 76)
        .glass(radius: 38, isFloating: true)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .padding(.top, 8)
    }
}
