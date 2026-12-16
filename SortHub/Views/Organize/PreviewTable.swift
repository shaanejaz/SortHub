import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The file list. Uses `NSTableView` directly: SwiftUI's `Table` works out how
/// every row moved when the order changes, which froze the window for minutes
/// with 90,000 files. This reloads only the rows on screen.
struct PreviewTable: NSViewRepresentable {
    let rows: [PreviewRow]
    /// Changes whenever `rows` is replaced.
    let rowsVersion: Int
    /// Changes whenever any tick changes.
    let ticksVersion: Int
    let sort: PreviewSort
    let dateTitle: String
    let isIncluded: (Int) -> Bool
    let setIncluded: (Bool, [Int]) -> Void
    let setSort: (PreviewSort) -> Void
    let openFile: (Int) -> Void
    let revealFile: (Int) -> Void

    enum Column: String, CaseIterable {
        case tick, name, destination, size, date

        var sortKey: PreviewSort.Key? {
            switch self {
            case .name: .name
            case .size: .size
            case .date: .date
            case .tick, .destination: nil
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = KeyTable()
        table.style = .inset
        table.backgroundColor = .clear
        table.rowHeight = 28
        table.usesAutomaticRowHeights = false
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.setAccessibilityLabel("Files")
        for (column, title, width, minimum, maximum) in [
            (Column.tick, "", 24.0, 24.0, 24.0), (.name, "Name", 300, 160, 2000), (.destination, "Goes to", 200, 110, 2000),
            (.size, "Size", 80, 72, 100), (.date, dateTitle, 124, 112, 150),
        ] {
            let tableColumn = NSTableColumn(identifier: .init(column.rawValue))
            tableColumn.title = title
            tableColumn.width = width
            tableColumn.minWidth = minimum
            tableColumn.maxWidth = maximum
            if column == .tick { tableColumn.resizingMask = [] }
            if let key = column.sortKey { tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: key.rawValue, ascending: true) }
            table.addTableColumn(tableColumn)
        }
        let header = GlassHeader(frame: NSRect(x: 0, y: 0, width: 0, height: 30))
        table.headerView = header
        table.cornerView = nil
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.onSpace = { [weak coordinator = context.coordinator] in coordinator?.toggleSelection() }
        table.onReturn = { [weak coordinator = context.coordinator] in coordinator?.openSelection() }
        table.target = context.coordinator
        table.action = #selector(Coordinator.rowClicked)
        table.menu = context.coordinator.makeMenu()
        context.coordinator.table = table

        let scroll = FittingScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) { context.coordinator.update(to: self) }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private var view: PreviewTable
        private var shownRows = -1
        private var shownTicks = -1
        private var isSyncingSort = false
        weak var table: NSTableView?

        init(_ view: PreviewTable) { self.view = view }

        func update(to view: PreviewTable) {
            self.view = view
            guard let table else { return }
            table.tableColumn(withIdentifier: .init(Column.date.rawValue))?.title = view.dateTitle

            let descriptor = NSSortDescriptor(key: view.sort.key.rawValue, ascending: view.sort.ascending)
            if table.sortDescriptors.first != descriptor {
                isSyncingSort = true
                table.sortDescriptors = [descriptor]
                isSyncingSort = false
            }
            if shownRows != view.rowsVersion {
                table.deselectAll(nil)
                table.reloadData()
                if !view.rows.isEmpty { table.scrollRowToVisible(0) }
            } else if shownTicks != view.ticksVersion {
                table.enumerateAvailableRowViews { rowView, row in
                    guard view.rows.indices.contains(row) else { return }
                    let isOn = view.isIncluded(view.rows[row].id)
                    for column in 0..<rowView.numberOfColumns { (rowView.view(atColumn: column) as? PreviewCell)?.showIncluded(isOn) }
                }
            }
            shownRows = view.rowsVersion
            shownTicks = view.ticksVersion
        }

        func numberOfRows(in tableView: NSTableView) -> Int { view.rows.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
            guard let tableColumn, let column = Column(rawValue: tableColumn.identifier.rawValue), view.rows.indices.contains(index) else { return nil }
            let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? PreviewCell ?? PreviewCell(column: column)
            let row = view.rows[index]
            cell.show(row, isIncluded: view.isIncluded(row.id)) { [weak self] isOn in self?.setTick(isOn, row: row.id) }
            return cell
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
            guard !isSyncingSort, let first = tableView.sortDescriptors.first, let key = first.key.flatMap(PreviewSort.Key.init) else { return }
            view.setSort(PreviewSort(key: key, ascending: first.ascending))
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            view.rows.indices.contains(row) ? view.rows[row].name : nil
        }

        /// Ticking a selected row applies to the whole selection, as in Finder.
        private func setTick(_ isOn: Bool, row id: Int) {
            let selected = selectedFiles
            view.setIncluded(isOn, selected.contains(id) ? selected : [id])
        }

        /// A plain click opens the file. With Command or Shift held, or after
        /// dragging over several rows, it only selects.
        @objc func rowClicked() {
            guard let table, view.rows.indices.contains(table.clickedRow), table.selectedRowIndexes.count == 1 else { return }
            if let event = NSApp.currentEvent {
                guard event.modifierFlags.isDisjoint(with: [.command, .shift, .control, .option]), event.clickCount <= 1 else { return }
            }
            view.openFile(view.rows[table.clickedRow].id)
        }

        /// Only for one file at a time, so Return can't launch hundreds.
        func openSelection() {
            let selected = selectedFiles
            if selected.count == 1 { view.openFile(selected[0]) }
        }

        func makeMenu() -> NSMenu {
            let menu = NSMenu()
            menu.addItem(withTitle: "Open", action: #selector(openClicked), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Show in Finder", action: #selector(revealClicked), keyEquivalent: "").target = self
            return menu
        }

        private var clickedFile: Int? {
            table.flatMap { view.rows.indices.contains($0.clickedRow) ? view.rows[$0.clickedRow].id : nil }
        }
        @objc private func openClicked() { clickedFile.map(view.openFile) }
        @objc private func revealClicked() { clickedFile.map(view.revealFile) }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let identifier = NSUserInterfaceItemIdentifier("row")
            if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? HoverRow { return reused }
            let rowView = HoverRow()
            rowView.identifier = identifier
            return rowView
        }

        func toggleSelection() {
            let selected = selectedFiles
            guard let first = selected.first else { return }
            view.setIncluded(!view.isIncluded(first), selected)
        }

        private var selectedFiles: [Int] {
            table?.selectedRowIndexes.compactMap { view.rows.indices.contains($0) ? view.rows[$0].id : nil } ?? []
        }
    }
}

/// Lets Space tick the selected files and Return open one.
private final class KeyTable: NSTableView {
    var onSpace: (() -> Void)?
    var onReturn: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        guard !selectedRowIndexes.isEmpty else { return super.keyDown(with: event) }
        switch event.charactersIgnoringModifiers {
        case " ": onSpace?()
        case "\r", "\u{3}": onReturn?()
        default: super.keyDown(with: event)
        }
    }
}

/// Column titles without the system's opaque strip behind them.
private final class GlassHeader: NSTableHeaderView {
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let tableView else { return }
        NSColor.white.withAlphaComponent(0.07).setFill()
        bounds.fill(using: .sourceOver)
        NSColor.white.withAlphaComponent(0.16).setFill()
        NSRect(x: bounds.minX, y: bounds.maxY - 1, width: bounds.width, height: 1).fill(using: .sourceOver)

        let sort = tableView.sortDescriptors.first
        for (index, column) in tableView.tableColumns.enumerated() where !column.title.isEmpty {
            let isSorted = sort != nil && column.sortDescriptorPrototype?.key == sort?.key
            let title = NSAttributedString(string: column.title, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: isSorted ? .semibold : .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(isSorted ? 1 : 0.75),
            ])
            let rect = headerRect(ofColumn: index), size = title.size()
            title.draw(at: NSPoint(x: rect.minX + 10, y: rect.midY - size.height / 2))
            guard isSorted, let sort else { continue }
            let configuration = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold).applying(.init(paletteColors: [.white]))
            if let arrow = NSImage(systemSymbolName: sort.ascending ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
                arrow.draw(in: NSRect(x: rect.minX + 16 + size.width, y: rect.midY - arrow.size.height / 2, width: arrow.size.width, height: arrow.size.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
    }
}

/// Keeps every column in view whenever the window changes width.
private final class FittingScrollView: NSScrollView {
    private var fittedWidth: CGFloat = 0

    override func layout() {
        super.layout()
        guard contentSize.width > 0, contentSize.width != fittedWidth else { return }
        fittedWidth = contentSize.width
        (documentView as? NSTableView)?.sizeToFit()
    }
}

/// Lights up under the pointer, showing that the row can be clicked.
private final class HoverRow: NSTableRowView {
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        // Scrolling moves rows without any pointer event.
        if let window { isHovered = window.isKeyWindow && bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func prepareForReuse() { super.prepareForReuse(); isHovered = false }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard isHovered, !isSelected else { return }
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0), xRadius: 6, yRadius: 6).fill()
    }
}

private final class PreviewCell: NSTableCellView {
    private let column: PreviewTable.Column
    private let label = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private lazy var checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(tick))
    private var onTick: ((Bool) -> Void)?

    init(column: PreviewTable.Column) {
        self.column = column
        super.init(frame: .zero)
        identifier = .init(column.rawValue)
        if column == .tick {
            place(checkbox)
            NSLayoutConstraint.activate([checkbox.centerXAnchor.constraint(equalTo: centerXAnchor), checkbox.centerYAnchor.constraint(equalTo: centerYAnchor)])
            return
        }
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.textColor = column == .name ? .labelColor : .secondaryLabelColor
        if column == .size || column == .date { label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular) }
        place(label)
        textField = label
        var leading = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2)
        if column == .name {
            place(icon)
            imageView = icon
            leading = label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2), icon.centerYAnchor.constraint(equalTo: centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 18), icon.heightAnchor.constraint(equalToConstant: 18),
            ])
        }
        NSLayoutConstraint.activate([
            leading, label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
        ])
    }

    required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    private func place(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
    }

    func show(_ row: PreviewRow, isIncluded: Bool, onTick: @escaping (Bool) -> Void) {
        self.onTick = onTick
        switch column {
        case .tick: checkbox.setAccessibilityLabel("Include \(row.name)")
        case .name:
            label.stringValue = row.name
            icon.image = FileIcons.icon(for: row.name)
            toolTip = row.origin.isEmpty ? row.name : "\(row.origin)/\(row.name)"
        case .destination:
            let text = NSMutableAttributedString(string: row.destination, attributes: [.foregroundColor: NSColor.secondaryLabelColor])
            if let newName = row.newName {
                text.append(NSAttributedString(string: "  as “\(newName)”", attributes: [.foregroundColor: NSColor.labelColor]))
            }
            label.attributedStringValue = text
            toolTip = row.newName.map { "Renamed to “\($0)”, because the name is already taken" } ?? row.destination
        case .size: label.stringValue = row.size.fileSizeText
        case .date: label.stringValue = row.date == .distantPast ? "None" : row.date.formatted(date: .abbreviated, time: .omitted)
        }
        showIncluded(isIncluded)
    }

    func showIncluded(_ isIncluded: Bool) {
        if column == .tick { checkbox.state = isIncluded ? .on : .off } else { alphaValue = isIncluded ? 1 : 0.45 }
    }

    @objc private func tick() { onTick?(checkbox.state == .on) }
}

/// The system's document icons, looked up once for each extension.
@MainActor
enum FileIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for name: String) -> NSImage {
        let ext = FileCategorizer.fileExtension(of: name)
        if let icon = cache[ext] { return icon }
        let icon = NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
        cache[ext] = icon
        return icon
    }
}
