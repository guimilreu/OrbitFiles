import Foundation

/// A CSV or TSV file. Changing a cell rewrites its row only: the rest of the file stays as it was, byte by byte.
nonisolated struct Delimited: Sendable {
    struct Row: Sendable { var cells: [String]; var raw: String }
    private(set) var rows: [Row] = []
    private let separator: Character
    private let ending: String

    init(_ text: String, isTabbed: Bool) {
        separator = isTabbed ? "\t" : Self.separator(of: text)
        ending = text.contains("\r\n") ? "\r\n" : "\n"
        var cells: [String] = [], cell = "", raw = "", isQuoted = false, isStart = true
        var index = text.startIndex
        // The mark some programs put before the text is not part of the first cell.
        if text.first == "\u{FEFF}" { raw = "\u{FEFF}"; index = text.index(after: index) }
        while index < text.endIndex {
            let character = text[index]
            raw.append(character)
            index = text.index(after: index)
            if isQuoted {
                if character != "\"" { cell.append(character) } else if index < text.endIndex, text[index] == "\"" {
                    cell.append("\"")
                    raw.append("\"")
                    index = text.index(after: index)
                } else { isQuoted = false }
            } else if character == "\"", isStart {
                (isQuoted, isStart) = (true, false)
            } else if character == separator {
                cells.append(cell)
                (cell, isStart) = ("", true)
            } else if character.isNewline {
                rows.append(Row(cells: cells + [cell], raw: raw))
                (cells, cell, raw, isStart) = ([], "", "", true)
            } else {
                cell.append(character)
                isStart = false
            }
        }
        if !raw.isEmpty { rows.append(Row(cells: cells + [cell], raw: raw)) }
    }

    /// The most common of the usual separators in the first line.
    private static func separator(of text: String) -> Character {
        var counts: [Character: Int] = [:], isQuoted = false
        for character in text {
            if character == "\"" { isQuoted.toggle() } else if !isQuoted {
                if character.isNewline { break }
                if ",;\t|".contains(character) { counts[character, default: 0] += 1 }
            }
        }
        return ",;\t|".max { counts[$0, default: 0] < counts[$1, default: 0] || (counts[$0, default: 0] == counts[$1, default: 0] && $0 != ",") } ?? ","
    }

    var text: String { rows.map(\.raw).joined() }

    /// Returns the row as it was, to undo.
    mutating func set(_ value: String, row: Int, column: Int) -> Row? {
        guard rows.indices.contains(row), column >= 0 else { return nil }
        let old = rows[row], tail = old.raw.last.map { $0.isNewline ? String($0) : "" } ?? ""
        var cells = old.cells
        while cells.count <= column { cells.append("") }
        cells[column] = value
        rows[row] = Row(cells: cells, raw: (old.raw.hasPrefix("\u{FEFF}") ? "\u{FEFF}" : "") + encode(cells) + tail)
        return old
    }

    mutating func put(_ row: Row, at index: Int) { if rows.indices.contains(index) { rows[index] = row } }

    mutating func addRow() {
        if let last = rows.last, last.raw.last?.isNewline != true { rows[rows.count - 1].raw += ending }
        let cells = Array(repeating: "", count: rows.first?.cells.count ?? 1)
        rows.append(Row(cells: cells, raw: encode(cells) + ending))
    }

    mutating func removeLast() { _ = rows.popLast() }

    private func encode(_ cells: [String]) -> String {
        cells.map { cell in
            guard cell.contains(where: { $0 == separator || $0 == "\"" || $0.isNewline }) else { return cell }
            return "\"" + cell.replacing("\"", with: "\"\"") + "\""
        }.joined(separator: String(separator))
    }
}
