import Foundation
import UniformTypeIdentifiers

/// What the app does with a file.
nonisolated enum Kind: Sendable {
    case markdown, table, json, code, svg, image, pdf, workbook, word, rich, book, notebook

    /// The files with text of their own can have it edited.
    var hasSource: Bool { [.markdown, .table, .json, .code, .svg].contains(self) }
    /// The page stays beside the source when it looks different from it.
    var showsPageBesideSource: Bool { [.markdown, .svg].contains(self) }
    var isGrid: Bool { self == .table || self == .workbook }

    init?(_ url: URL) {
        let ending = url.pathExtension.lowercased()
        switch ending {
        case "md", "markdown", "mdown", "mkd", "mdx": self = .markdown
        case "csv", "tsv", "tab": self = .table
        case "json", "geojson", "webmanifest": self = .json
        case "svg": self = .svg
        case "pdf": self = .pdf
        case "xlsx", "xlsm": self = .workbook
        case "docx": self = .word
        case "rtf", "rtfd", "doc", "odt": self = .rich
        case "epub": self = .book
        case "ipynb": self = .notebook
        // The system takes .ts for a video format.
        case "ts", "mts", "cts": self = .code
        default:
            let type = UTType(filenameExtension: ending)
            if type?.conforms(to: .image) == true { self = .image; return }
            guard type?.conforms(to: .text) == true || Self.looksLikeText(url) else { return nil }
            self = .code
        }
    }

    /// Names such as Makefile and .env say nothing, so the first bytes decide.
    private static func looksLikeText(_ url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url), let start = try? file.read(upToCount: 8192) else { return false }
        guard !start.contains(0) else { return false }
        // The cut can fall in the middle of a character.
        return start.isEmpty || (0...3).contains { String(data: start.dropLast($0), encoding: .utf8) != nil }
    }

    /// The name page.js and the editor know the language by.
    static func language(of url: URL) -> String {
        let ending = url.pathExtension.lowercased()
        return ending.isEmpty ? url.lastPathComponent.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) : ending
    }
}

/// Why a file could not be shown, in words for the person who opened it.
nonisolated struct Unreadable: Error {
    let reason: String
}
