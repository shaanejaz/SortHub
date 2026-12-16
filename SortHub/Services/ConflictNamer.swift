import Foundation

/// Finds a free name the way Finder does: "name.ext", "name 2.ext", "name 3.ext".
struct ConflictNamer {
    private var taken: Set<String> = []
    /// Where to resume counting, so thousands of same-named files stay fast.
    private var nextNumber: [String: Int] = [:]

    mutating func reserve(_ name: String) { taken.insert(Self.key(name)) }

    /// Claims and returns a free name, or the original if nothing has it.
    mutating func claim(_ name: String) -> String {
        let key = Self.key(name)
        if taken.insert(key).inserted { return name }
        var number = nextNumber[key] ?? 2
        while true {
            let candidate = Self.numbered(name, number)
            number += 1
            if taken.insert(Self.key(candidate)).inserted {
                nextNumber[key] = number
                return candidate
            }
        }
    }

    static func numbered(_ name: String, _ number: Int) -> String {
        let (base, ext) = split(name)
        let suffix = " \(number)" + ext
        var stem = base
        // File names are limited to 255 bytes; make room for the number.
        while !stem.isEmpty, stem.utf8.count + suffix.utf8.count > 255 { stem.removeLast() }
        return stem + suffix
    }

    /// Splits off the extension, dot included, keeping pairs like ".tar.gz" whole.
    static func split(_ name: String) -> (base: String, ext: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, "") }
        let base = name[..<dot]
        if base.lowercased().hasSuffix(".tar"), base.count > 4 {
            let cut = base.index(base.endIndex, offsetBy: -4)
            return (String(name[..<cut]), String(name[cut...]))
        }
        return (String(base), String(name[dot...]))
    }

    /// Mac volumes usually ignore letter case and accent encoding, so names
    /// that differ only in those ways count as the same.
    static func key(_ name: String) -> String {
        let isASCII = name.utf8.allSatisfy { $0 < 0x80 }
        return isASCII ? name.lowercased() : name.precomposedStringWithCanonicalMapping.lowercased()
    }
}
