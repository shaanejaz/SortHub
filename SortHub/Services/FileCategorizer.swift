import Foundation
import UniformTypeIdentifiers

/// Maps a file to a category from its name alone; contents are never read.
/// Results are cached per extension, so 100,000 files cost only a few hundred
/// type lookups. Use one instance per scan (it is not shared across tasks).
struct FileCategorizer {
    private var cache: [String: FileCategory] = [:]

    /// `.ts` is both TypeScript and MPEG video. Source files are never this big.
    private static let largestSourceFile: Int64 = 5_000_000

    mutating func category(forName name: String, size: Int64 = 0) -> FileCategory {
        let ext = Self.fileExtension(of: name)
        guard !ext.isEmpty else { return .others }
        if ext == "ts" || ext == "mts" { return size > Self.largestSourceFile ? .videos : .code }
        if let known = cache[ext] { return known }
        let category = Self.resolve(extension: ext)
        cache[ext] = category
        return category
    }

    static func fileExtension(of name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        return name[name.index(after: dot)...].lowercased()
    }

    private static func resolve(extension ext: String) -> FileCategory {
        if let fixed = fixedExtensions[ext] { return fixed }
        guard let type = UTType(filenameExtension: ext), !type.isDynamic else { return .others }
        // Order matters: specific types come before the broad ones they conform to.
        return conformances.first { type.conforms(to: $0.type) }?.category ?? .others
    }

    private static let conformances: [(type: UTType, category: FileCategory)] = [
        (.pdf, .pdfs),
        (.font, .fonts),
        (.image, .images),
        (.movie, .videos),
        (.audio, .audio),
        (.playlist, .audio),
        (.audiovisualContent, .videos),
        (.spreadsheet, .spreadsheets),
        (.delimitedText, .spreadsheets),
        (.presentation, .presentations),
        (.diskImage, .archives),
        (.archive, .archives),
        (.sourceCode, .code),
        (.script, .code),
        (.html, .code),
        (.xml, .code),
        (.json, .code),
        (.yaml, .code),
        (.propertyList, .code),
        (.text, .documents),
        (.compositeContent, .documents),
    ]

    /// Extensions macOS may not know without extra apps installed, or that it
    /// files somewhere people wouldn't expect.
    private static let fixedExtensions: [String: FileCategory] = {
        let groups: [(FileCategory, String)] = [
            (.installers, "dmg pkg mpkg"),
            (.images, "webp avif jxl svg psd ai eps raw cr2 cr3 nef arw dng orf rw2 raf sketch fig xcf"),
            (.videos, "mkv webm avi flv wmv ogv m2ts mts2 vob 3gp"),
            (.audio, "ogg oga opus flac wma mid midi ape"),
            (.documents, "doc docx docm dot dotx odt pages rtf rtfd md markdown txt log tex epub mobi azw3 ics vcf eml"),
            (.spreadsheets, "xls xlsx xlsm xlsb xltx ods numbers csv tsv"),
            (.presentations, "ppt pptx pptm ppsx potx odp key"),
            (.archives, "zip rar 7z tar gz tgz bz2 tbz xz txz zst lz4 iso jar cab"),
            (.fonts, "ttf otf ttc woff woff2 eot"),
            (.code, """
                swift m mm h c cc cpp hpp cs java kt kts scala go rs rb py pyw ipynb php pl lua r dart ex exs \
                js jsx mjs cjs tsx vue svelte css scss sass less html htm xml json jsonc yaml yml toml ini conf \
                sql sh bash zsh fish ps1 bat gradle cmake plist graphql proto
                """),
        ]
        var map: [String: FileCategory] = [:]
        for (category, list) in groups {
            for ext in list.split(whereSeparator: \.isWhitespace) { map[String(ext)] = category }
        }
        return map
    }()
}
