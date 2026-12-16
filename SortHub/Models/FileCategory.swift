import Foundation

/// The destination groups used when arranging by type.
enum FileCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case images, videos, audio, documents, pdfs, spreadsheets
    case presentations, archives, code, installers, fonts, others

    var id: String { rawValue }

    /// Used both as the on-screen title and as the folder name on disk.
    var title: String {
        switch self {
        case .images: "Images"
        case .videos: "Videos"
        case .audio: "Audio"
        case .documents: "Documents"
        case .pdfs: "PDFs"
        case .spreadsheets: "Spreadsheets"
        case .presentations: "Presentations"
        case .archives: "Archives"
        case .code: "Code"
        case .installers: "Installers"
        case .fonts: "Fonts"
        case .others: "Others"
        }
    }

    var symbolName: String {
        switch self {
        case .images: "photo.fill"
        case .videos: "film.fill"
        case .audio: "music.note"
        case .documents: "doc.text.fill"
        case .pdfs: "doc.richtext.fill"
        case .spreadsheets: "tablecells.fill"
        case .presentations: "play.rectangle.fill"
        case .archives: "archivebox.fill"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .installers: "shippingbox.fill"
        case .fonts: "textformat"
        case .others: "square.stack.3d.up.fill"
        }
    }
}
