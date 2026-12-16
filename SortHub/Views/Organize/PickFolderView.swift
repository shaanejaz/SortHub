import SwiftUI

struct PickFolderView: View {
    @Environment(OrganizeViewModel.self) private var model
    let isDropTarget: Bool
    @State private var isPointing = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HeroFolder(isTidy: isDropTarget || isPointing)
                .onHover { isPointing = $0 }
            Text(isDropTarget ? "Drop to take a look" : "Let’s sort a folder")
                .font(.system(size: 38, weight: .bold))
                .contentTransition(.opacity)
                .padding(.top, 22)
            Text("Choose one or drop it here. You’ll see every move before it happens.")
                .font(.system(size: 15))
                .foregroundStyle(Color.supporting)
                .padding(.top, 6)
            Spacer(minLength: 12)
            Button("Choose\nFolder") { model.chooseFolder() }
                .buttonStyle(LensButtonStyle())
                .onHover { isPointing = $0 }
                .accessibilityLabel("Choose Folder")
            Spacer(minLength: 12)
            places
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Shortcuts first, then other folders used lately.
    private var places: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(QuickFolder.allCases) { folder in
                    PlaceButton(title: folder.rawValue, symbolName: folder.symbolName, location: nil) { model.open(folder) }
                }
                let others = model.folders.recents.filter { recent in !QuickFolder.allCases.contains { $0.url.path == recent.path } }
                if !others.isEmpty {
                    Divider().frame(height: 24).padding(.horizontal, 4)
                    ForEach(others) { recent in
                        PlaceButton(title: recent.name, symbolName: "folder.fill", location: recent.displayLocation) { model.open(recent) }
                            .contextMenu { Button("Remove from Recents") { model.folders.forget(recent) } }
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(maxWidth: 760)
        .fixedSize(horizontal: false, vertical: true)
        .defaultScrollAnchor(.center)
    }
}

private struct PlaceButton: View {
    let title: String
    let symbolName: String
    let location: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbolName).lineLimit(1).frame(minHeight: 40)
        }
        .buttonStyle(GlassButtonStyle())
        .help(location.map { "\(title) in \($0)" } ?? "Sort \(title)")
        .accessibilityLabel(location.map { "Sort \(title) in \($0)" } ?? "Sort \(title)")
    }
}
