import SwiftUI

/// Every file headed for one folder, each with its own checkbox.
struct GroupDetailView: View {
    @Environment(OrganizeViewModel.self) private var model
    let group: PlanGroup

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 32)
                .padding(.top, 8)
                .padding(.bottom, 18)
            table
                .sheet()
                .overlay { if model.rows.isEmpty { ProgressView() } }
                .padding(.horizontal, 24)
            OrganizeBar()
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            BackButton(destination: "Folders") { model.goBack() }
                .keyboardShortcut(.cancelAction)
            Image(systemName: group.kind.symbolName)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(group.kind.tint.gradient, in: .rect(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom)) }
                .shadow(color: group.kind.tint.opacity(0.7), radius: 14)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title).font(.system(size: 26, weight: .bold)).lineLimit(1)
                let chosen = model.selected[group.id] ?? CategoryStats()
                Text(chosen.count == group.moves.count ? "\(group.moves.count.filesText), \(group.size.fileSizeText)"
                     : "\(chosen.count.formatted()) of \(group.moves.count.filesText) selected")
                    .foregroundStyle(Color.supporting)
                    .monospacedDigit()
            }
            Spacer()
            sortMenu
            Button(model.tick(for: group) == .on ? "Deselect All" : "Select All") {
                model.setIncluded(model.tick(for: group) != .on, group: group)
            }
            .buttonStyle(GlassButtonStyle())
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: Binding(get: { model.sort.key }, set: { model.sort(by: PreviewSort(key: $0, ascending: model.sort.ascending)) })) {
                ForEach(PreviewSort.Key.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Order", selection: Binding(get: { model.sort.ascending }, set: { model.sort(by: PreviewSort(key: model.sort.key, ascending: $0)) })) {
                Text("Ascending").tag(true)
                Text("Descending").tag(false)
            }
            .pickerStyle(.inline)
        } label: {
            MenuLabel(title: "Sort by \(model.sort.key.rawValue.capitalized)", symbolName: "arrow.up.arrow.down")
        }
        .menuStyle(.button)
        .buttonStyle(GlassButtonStyle())
        .fixedSize()
    }

    private var table: some View {
        PreviewTable(
            rows: model.rows, rowsVersion: model.rowsVersion, ticksVersion: model.ticksVersion,
            sort: model.sort, dateTitle: model.rule.dateSource.title,
            isIncluded: { model.isIncluded($0) },
            setIncluded: { model.setIncluded($0, files: $1, in: group) },
            setSort: { model.sort(by: $0) },
            openFile: { model.openFile($0) },
            revealFile: { model.revealFile($0) }
        )
    }
}
