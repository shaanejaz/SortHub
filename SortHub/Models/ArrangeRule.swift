import Foundation

enum Arrangement: String, CaseIterable, Codable, Sendable, Identifiable {
    case type, date, size

    var id: String { rawValue }
    var title: String {
        switch self {
        case .type: "Type"
        case .date: "Date"
        case .size: "Size"
        }
    }
    var symbolName: String {
        switch self {
        case .type: "square.grid.2x2.fill"
        case .date: "calendar"
        case .size: "chart.bar.fill"
        }
    }
}

enum DateSource: String, CaseIterable, Codable, Sendable, Identifiable {
    case created, modified, added

    var id: String { rawValue }
    var title: String {
        switch self {
        case .created: "Date Created"
        case .modified: "Date Modified"
        case .added: "Date Added"
        }
    }
}

enum DateGrouping: String, CaseIterable, Codable, Sendable, Identifiable {
    case year, month, yearThenMonth

    var id: String { rawValue }
    var title: String {
        switch self {
        case .year: "Year"
        case .month: "Year-Month"
        case .yearThenMonth: "Year, then month"
        }
    }
    var example: String {
        switch self {
        case .year: "2024"
        case .month: "2024-07"
        case .yearThenMonth: "2024/07"
        }
    }
}

enum SizeBucket: Int, CaseIterable, Codable, Sendable {
    case small, medium, large, huge

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .huge: "Huge"
        }
    }
}

/// Bucket edges in megabytes, counted the way Finder does (1 MB = 1,000,000 bytes).
struct SizeThresholds: Codable, Equatable, Sendable {
    var medium: Double = 1
    var large: Double = 100
    var huge: Double = 1000

    /// Edges must be positive and increasing, whatever was typed.
    var normalized: SizeThresholds {
        let medium = max(medium, 0.001)
        let large = max(large, medium)
        return SizeThresholds(medium: medium, large: large, huge: max(huge, large))
    }

    func bucket(for bytes: Int64) -> SizeBucket {
        let megabytes = Double(bytes) / 1_000_000
        if megabytes < medium { return .small }
        if megabytes < large { return .medium }
        return megabytes <= huge ? .large : .huge
    }

    func rangeText(_ bucket: SizeBucket) -> String {
        func text(_ megabytes: Double) -> String { Int64(megabytes * 1_000_000).formatted(.byteCount(style: .file)) }
        return switch bucket {
        case .small: "Under \(text(medium))"
        case .medium: "\(text(medium)) to \(text(large))"
        case .large: "\(text(large)) to \(text(huge))"
        case .huge: "Over \(text(huge))"
        }
    }
}

/// How files are grouped into folders, and optionally into folders within those.
struct ArrangeRule: Codable, Equatable, Sendable {
    var first = Arrangement.type
    var second: Arrangement?
    var dateSource = DateSource.created
    var dateGrouping = DateGrouping.month
    var sizes = SizeThresholds()

    /// The levels in force; repeating the first level would do nothing.
    var levels: [Arrangement] { [first] + (second.map { $0 == first ? [] : [$0] } ?? []) }
    func uses(_ arrangement: Arrangement) -> Bool { levels.contains(arrangement) }

    /// "By type, then date", for History.
    var summary: String { "By " + levels.map { $0.title.lowercased() }.joined(separator: ", then ") }
}
