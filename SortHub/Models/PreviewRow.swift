import Foundation

/// One line of the preview list: a file, and where it will go.
struct PreviewRow: Identifiable, Sendable, Equatable {
    /// The file's index in the scan.
    let id: Int
    let name: String
    let newName: String?
    /// Current folder, relative to the chosen one. Empty at the top level.
    let origin: String
    let destination: String
    let size: Int64
    let date: Date
    let category: FileCategory
}

struct PreviewSort: Equatable, Sendable {
    enum Key: String, CaseIterable, Sendable { case name, size, date }
    var key = Key.name
    var ascending = true
}

enum PreviewSorter {
    static func rows(for group: PlanGroup, in plan: MovePlan, files: [FileItem]) -> [PreviewRow] {
        // Siblings share these strings, so work each one out only once.
        var origins: [String: String] = [:]
        return group.moves.map { move in
            let file = files[move.file]
            let origin: String
            if let known = origins[file.directory] { origin = known } else {
                origin = file.directory.hasPrefix(plan.root + "/") ? String(file.directory.dropFirst(plan.root.count + 1)) : ""
                origins[file.directory] = origin
            }
            let date = switch plan.rule.dateSource {
            case .created: file.created
            case .modified: file.modified
            case .added: file.added ?? file.created
            }
            return PreviewRow(id: file.id, name: file.name, newName: move.newName, origin: origin,
                              destination: plan.folders[move.folder], size: file.size, date: date, category: file.category)
        }
    }

    /// Ties keep scan order in both directions, so the list never jitters.
    static func sort(_ rows: [PreviewRow], by sort: PreviewSort) -> [PreviewRow] {
        func ordered<T: Comparable>(_ value: (PreviewRow) -> T) -> [PreviewRow] {
            rows.sorted {
                let a = value($0), b = value($1)
                if a == b { return $0.id < $1.id }
                return sort.ascending ? a < b : a > b
            }
        }
        switch sort.key {
        case .size: return ordered(\.size)
        case .date: return ordered(\.date)
        case .name:
            // Building each key once makes 100,000 names sort many times faster
            // than asking for a localized comparison on every pair.
            let keys = rows.map { NameKey($0.name) }
            let order = rows.indices.sorted {
                if keys[$0] == keys[$1] { return rows[$0].id < rows[$1].id }
                return sort.ascending ? keys[$0] < keys[$1] : keys[$1] < keys[$0]
            }
            return order.map { rows[$0] }
        }
    }
}

/// Orders names as Finder does: ignoring case and accents, with "file 2"
/// before "file 10".
struct NameKey: Comparable {
    private let bytes: [UInt8]

    init(_ name: String) {
        let isASCII = name.utf8.allSatisfy { $0 < 0x80 }
        bytes = Array((isASCII ? name.lowercased() : name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)).utf8)
    }

    static func == (a: NameKey, b: NameKey) -> Bool { a.bytes == b.bytes }

    static func < (a: NameKey, b: NameKey) -> Bool {
        a.bytes.withUnsafeBufferPointer { a in b.bytes.withUnsafeBufferPointer { b in less(a, b) } }
    }

    private static func less(_ a: UnsafeBufferPointer<UInt8>, _ b: UnsafeBufferPointer<UInt8>) -> Bool {
        func isDigit(_ byte: UInt8) -> Bool { byte >= 48 && byte <= 57 }
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if isDigit(a[i]), isDigit(b[j]) {
                // Compare whole numbers: skip zeros, then longer is larger.
                while i < a.count, a[i] == 48 { i += 1 }
                while j < b.count, b[j] == 48 { j += 1 }
                let startA = i, startB = j
                while i < a.count, isDigit(a[i]) { i += 1 }
                while j < b.count, isDigit(b[j]) { j += 1 }
                if i - startA != j - startB { return i - startA < j - startB }
                for offset in 0..<(i - startA) where a[startA + offset] != b[startB + offset] {
                    return a[startA + offset] < b[startB + offset]
                }
            } else {
                if a[i] != b[j] { return a[i] < b[j] }
                i += 1
                j += 1
            }
        }
        if a.count - i != b.count - j { return a.count - i < b.count - j }
        // Equal except for leading zeros; any consistent order will do.
        return a.count != b.count ? a.count < b.count : a.lexicographicallyPrecedes(b)
    }
}
