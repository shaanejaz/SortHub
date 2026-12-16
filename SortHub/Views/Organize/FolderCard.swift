import SwiftUI

/// A destination shown the way Finder shows folders: artwork above, name and
/// totals below, with the files about to go in peeking out of the top.
struct FolderCard: View {
    @Environment(OrganizeViewModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let group: PlanGroup
    /// When set, the papers fly in from the middle of the window and the
    /// totals count up. The card works normally meanwhile.
    var entranceDelay: Double?
    @State private var isHovered = false
    @State private var hasArrived = false
    @State private var flight = CGSize.zero
    @Environment(\.windowSize) private var windowSize

    private var isSettled: Bool { hasArrived || entranceDelay == nil || reduceMotion }
    private var isOn: Bool { model.tick(for: group) != .off }

    var body: some View {
        VStack(spacing: 14) {
            Button { model.open(group) } label: {
                FolderArtwork(kind: group.kind, categories: shownPapers, isOpen: isHovered, flight: isSettled ? nil : flight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Show files")
            .accessibilityLabel("\(group.title), \(group.moves.count.filesText), \(group.size.fileSizeText)")
            .accessibilityHint("Shows the files")

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                GroupCheckbox(group: group)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title).font(.system(size: 15, weight: .semibold))
                    let count = isSettled ? group.moves.count : 0
                    Text("\(count.filesText), \(group.size.fileSizeText)")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(count)))
                        .foregroundStyle(Color.supporting)
                }
                .lineLimit(1)
                .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .saturation(isOn ? 1 : 0.15)
        .opacity(isOn ? 1 : 0.6)
        .glass(radius: 24, tint: isOn ? group.kind.tint : nil, isHovered: isHovered)
        .scaleEffect(isHovered && !reduceMotion ? 1.015 : 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            guard !hasArrived else { return }
            flight = CGSize(width: windowSize.width * 0.59 - frame.midX, height: windowSize.height * 0.42 - frame.midY)
        }
        .onAppear {
            guard let entranceDelay, !reduceMotion else { hasArrived = true; return }
            Task {
                // One frame, so the starting position is drawn first.
                try? await Task.sleep(for: .milliseconds(20))
                withAnimation(.spring(duration: 0.6, bounce: 0.22).delay(entranceDelay)) { hasArrived = true }
            }
        }
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.3), value: isHovered)
        .animation(.easeOut(duration: 0.2), value: isOn)
        .contextMenu {
            Button("Show Files") { model.open(group) }
            Button(isOn ? "Leave This Folder Out" : "Include This Folder") { model.setIncluded(!isOn, group: group) }
        }
    }

    /// A single kind of file still looks like a small stack.
    private var shownPapers: [FileCategory] {
        group.categories.count == 1 ? Array(repeating: group.categories[0], count: min(group.moves.count, 3)) : group.categories
    }
}

/// The folder itself, marked with what it stands for.
struct FolderArtwork: View {
    static let paperWidth: CGFloat = 54
    let kind: GroupKind
    let categories: [FileCategory]
    var isOpen = false
    /// Where the papers are still coming from, or `nil` once they're in.
    var flight: CGSize?

    var body: some View {
        GlassFolder(tint: kind.tint) { papers } glyph: {
            switch kind {
            case .date(_, let month?): Text(Calendar.current.shortStandaloneMonthSymbols[month - 1]).font(.system(size: 25, weight: .bold))
            default: Image(systemName: kind.symbolName).font(.system(size: 29, weight: .semibold))
            }
        }
        .frame(maxWidth: 190)
        .frame(height: 128)
    }

    private var papers: some View {
        ZStack {
            ForEach(Array(categories.enumerated()), id: \.offset) { index, category in
                let slot = CGFloat(index) - CGFloat(categories.count - 1) / 2
                Paper(category: category, width: Self.paperWidth, hasShadow: true)
                    .rotationEffect(.degrees(Double(slot) * (isOpen ? 12 : 6)))
                    .offset(x: slot * (isOpen ? 48 : 41), y: -28 + abs(slot) * 4 + (isOpen ? -12 : 0))
                    .scaleEffect(flight == nil ? 1 : 0.5)
                    .offset(flight ?? .zero)
                    .opacity(flight == nil ? 1 : 0)
            }
        }
    }
}

/// The system checkbox, including its dash for partly ticked folders.
struct GroupCheckbox: View {
    @Environment(OrganizeViewModel.self) private var model
    let group: PlanGroup

    private struct Part: Identifiable { let id: Int; let isOn: Binding<Bool> }

    var body: some View {
        // The system draws the dash when its sources disagree, so a partly
        // ticked folder is shown as one ticked source and one unticked.
        Toggle(sources: [
            Part(id: 0, isOn: source { $0 != .off }),
            Part(id: 1, isOn: source { $0 == .on }),
        ], isOn: \.isOn) { Text("Include \(group.title)") }
            .toggleStyle(.checkbox)
            .labelsHidden()
    }

    private func source(_ isOn: @escaping (OrganizeViewModel.Tick) -> Bool) -> Binding<Bool> {
        Binding { isOn(model.tick(for: group)) } set: { model.setIncluded($0, group: group) }
    }
}
