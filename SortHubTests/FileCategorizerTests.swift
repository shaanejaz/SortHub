import Testing
@testable import SortHub

struct FileCategorizerTests {
    @Test(arguments: [
        ("photo.jpg", FileCategory.images), ("photo.HEIC", .images), ("logo.svg", .images), ("raw.cr3", .images), ("pic.webp", .images),
        ("clip.mov", .videos), ("clip.mp4", .videos), ("film.mkv", .videos),
        ("song.mp3", .audio), ("take.wav", .audio), ("song.flac", .audio), ("mix.m3u", .audio),
        ("letter.docx", .documents), ("notes.txt", .documents), ("readme.md", .documents), ("essay.pages", .documents), ("book.epub", .documents),
        ("invoice.pdf", .pdfs), ("INVOICE.PDF", .pdfs),
        ("budget.xlsx", .spreadsheets), ("data.csv", .spreadsheets), ("budget.numbers", .spreadsheets),
        ("pitch.pptx", .presentations), ("pitch.key", .presentations),
        ("files.zip", .archives), ("files.tar.gz", .archives), ("files.rar", .archives), ("files.7z", .archives), ("disc.iso", .archives),
        ("main.swift", .code), ("app.py", .code), ("index.html", .code), ("data.json", .code), ("view.tsx", .code),
        ("App.dmg", .installers), ("Setup.pkg", .installers),
        ("Inter.ttf", .fonts), ("Inter.otf", .fonts), ("Inter.woff2", .fonts),
        ("mystery.qqq", .others), ("README", .others), (".env", .others), ("trailing.", .others),
    ])
    func sortsByExtension(name: String, expected: FileCategory) {
        var categorizer = FileCategorizer()
        #expect(categorizer.category(forName: name) == expected)
        // The second lookup comes from the cache and must agree.
        #expect(categorizer.category(forName: name) == expected)
    }

    @Test func tellsTypeScriptFromVideoBySize() {
        var categorizer = FileCategorizer()
        #expect(categorizer.category(forName: "index.ts", size: 4_000) == .code)
        #expect(categorizer.category(forName: "recording.ts", size: 900_000_000) == .videos)
        #expect(categorizer.category(forName: "index.ts", size: 4_000) == .code)
    }

    @Test func folderNamesAreUniqueAndSafe() {
        let names = FileCategory.allCases.map(\.title)
        #expect(Set(names.map { $0.lowercased() }).count == names.count)
        #expect(names.allSatisfy { !$0.contains("/") && !$0.contains(":") && !$0.hasPrefix(".") })
    }
}
