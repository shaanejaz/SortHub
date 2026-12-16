import SwiftUI

/// Picks how files are grouped, showing the result on a real file.
struct ArrangeBar: View {
    @Environment(OrganizeViewModel.self) private var model
    @State private var isEditingSizes = false
    @Namespace private var selection

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 14) {
            firstLevel
            Menu {
                Picker("Then by", selection: $model.rule.second) {
                    Text("Nothing else").tag(Arrangement?.none)
                    ForEach(Arrangement.allCases.filter { $0 != model.rule.first }) { Text($0.title).tag(Optional($0)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                MenuLabel(title: secondTitle)
            }
            .menuStyle(.button)
            .buttonStyle(GlassButtonStyle())
            .fixedSize()
            if model.rule.uses(.date) { dateMenu }
            if model.rule.uses(.size) {
                Button("Edit Sizes…") { isEditingSizes = true }
                    .buttonStyle(GlassButtonStyle())
                    .popover(isPresented: $isEditingSizes, arrowEdge: .bottom) { SizeEditor().padding(18).frame(width: 300) }
            }
            Spacer(minLength: 8)
            example
        }
        .controlSize(.large)
        .padding(.leading, 6)
        .padding(.trailing, 18)
        .frame(height: 50)
        .glass(radius: 17)
        .onChange(of: model.rule.first) { _, first in
            if model.rule.second == first { model.rule.second = nil }
        }
    }

    private var secondTitle: String {
        guard let second = model.rule.second, second != model.rule.first else { return "Then by…" }
        return "Then by \(second.title)"
    }

    private var firstLevel: some View {
        HStack(spacing: 2) {
            ForEach(Arrangement.allCases) { option in
                let isSelected = model.rule.first == option
                Button {
                    withAnimation(.snappy(duration: 0.25)) { model.rule.first = option }
                } label: {
                    Label("By \(option.title)", systemImage: option.symbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(LinearGradient(colors: [.white.opacity(0.36), .white.opacity(0.18)], startPoint: .top, endPoint: .bottom))
                                    .strokeBorder(.white.opacity(0.35))
                                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                                    .matchedGeometryEffect(id: "selected", in: selection)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Arrange")
    }

    private var dateMenu: some View {
        @Bindable var model = model
        return Menu {
            Picker("Use", selection: $model.rule.dateSource) { ForEach(DateSource.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.inline)
            Picker("Folders", selection: $model.rule.dateGrouping) {
                ForEach(DateGrouping.allCases) { Text("\($0.title) (\($0.example))").tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            MenuLabel(title: model.rule.dateSource.title)
        }
        .menuStyle(.button)
        .buttonStyle(GlassButtonStyle())
        .fixedSize()
    }

    /// The first file's destination, so the rule needs no explaining.
    @ViewBuilder private var example: some View {
        if let plan = model.plan, let move = plan.groups.first?.moves.first {
            let parts = plan.folders[move.folder].split(separator: "/").map(String.init) + [move.newName ?? model.files[move.file].name]
            HStack(spacing: 5) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    if index > 0 { Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary) }
                    Text(part).lineLimit(1).truncationMode(.middle)
                }
            }
            .font(.callout)
            .foregroundStyle(Color.supporting)
            .help("Where the first file would go")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Example: \(parts.joined(separator: ", then "))")
        }
    }
}

/// Edits the bucket edges. Changes apply as soon as a field is committed.
struct SizeEditor: View {
    @Environment(OrganizeViewModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                field("Medium starts at", $model.rule.sizes.medium)
                field("Large starts at", $model.rule.sizes.large)
                field("Huge is over", $model.rule.sizes.huge)
            }
            Button("Use Standard Sizes") { model.rule.sizes = SizeThresholds() }
                .disabled(model.rule.sizes == SizeThresholds())
            let sizes = model.rule.sizes
            if sizes != sizes.normalized {
                Text("Each size should be bigger than the one before it.").font(.callout).foregroundStyle(.orange)
            }
        }
    }

    private func field(_ title: String, _ value: Binding<Double>) -> some View {
        GridRow {
            Text(title)
            HStack(spacing: 6) {
                TextField(title, value: value, format: .number)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("\(title), in megabytes")
                    .frame(width: 76)
                Text("MB").foregroundStyle(Color.supporting)
            }
        }
    }
}
