import Foundation

/// An Excel file as rows of text, written the way Excel shows them.
nonisolated struct Workbook: Sendable {
    struct Sheet: Encodable, Sendable { let name: String; var rows: [[String]]; var formulas: [String: String] = [:] }
    private(set) var sheets: [Sheet] = []

    init(_ data: Data) throws {
        let archive = try Archive(data)
        let relations = archive.relations(of: "xl/workbook.xml")
        guard let book = archive.tree("xl/workbook.xml") else { throw Unreadable(reason: "This doesn't look like an Excel file.") }
        let starts1904 = ["1", "true"].contains(book.first("workbookPr")?["date1904"])
        let strings = Self.sharedStrings(archive["xl/sharedStrings.xml"])
        let formats = Self.formats(archive.tree("xl/styles.xml"), starts1904: starts1904)
        for sheet in book.first("sheets")?.elements ?? [] where (sheet["state"] ?? "visible") == "visible" {
            // Charts have a sheet of their own, with no rows.
            guard let id = (sheet.attributes ?? []).first(where: { $0.localName == "id" })?.stringValue, let part = relations[id], part.contains("worksheets/"), let source = archive[part] else { continue }
            sheets.append(Self.read(source, name: sheet["name"] ?? "Sheet", strings: strings, formats: formats))
        }
        if sheets.isEmpty { throw Unreadable(reason: "This file has no sheets to show.") }
    }

    private static func sharedStrings(_ data: Data?) -> [String] {
        var found: [String] = [], text = "", isPhonetic = false
        XMLReader.read(data) { name, _ in
            if name == "si" { text = "" } else if name == "rPh" { isPhonetic = true }
        } end: { name, content in
            if name == "t", !isPhonetic { text += content } else if name == "rPh" { isPhonetic = false } else if name == "si" { found.append(text) }
        }
        return found
    }

    private static func read(_ data: Data, name: String, strings: [String], formats: [NumberStyle]) -> Sheet {
        var sheet = Sheet(name: name, rows: [])
        var row = -1, column = -1, type = "", style = 0, value = "", formula = ""
        XMLReader.read(data) { element, attributes in
            switch element {
            case "row":
                row = attributes["r"].flatMap { Int($0) }.map { $0 - 1 } ?? row + 1
                column = -1
            case "c":
                column = attributes["r"].map(Self.column) ?? column + 1
                (type, style, value, formula) = (attributes["t"] ?? "n", attributes["s"].flatMap { Int($0) } ?? 0, "", "")
            default: break
            }
        } end: { element, content in
            switch element {
            case "v": value = content
            case "t" where type == "inlineStr": value += content
            case "f": formula = content
            case "c":
                guard (0..<1_048_576).contains(row), (0..<16_384).contains(column), !value.isEmpty || !formula.isEmpty else { return }
                let result = switch type {
                case "s": Int(value).flatMap { strings.indices.contains($0) ? strings[$0] : nil } ?? ""
                case "b": value == "1" ? "TRUE" : "FALSE"
                case "n": formats.indices.contains(style) ? formats[style].text(value) : NumberStyle.plain(value)
                default: value
                }
                // Some programs save a formula without its result.
                let text = value.isEmpty ? "=" + formula : result
                while sheet.rows.count <= row { sheet.rows.append([]) }
                while sheet.rows[row].count < column { sheet.rows[row].append("") }
                if sheet.rows[row].count == column { sheet.rows[row].append(text) } else { sheet.rows[row][column] = text }
                if !formula.isEmpty { sheet.formulas["\(row),\(column)"] = "=" + formula }
            default: break
            }
        }
        return sheet
    }

    /// "AB12" is column 27.
    private static func column(_ reference: String) -> Int {
        reference.utf8.prefix { (65...90).contains($0) }.prefix(4).reduce(0) { $0 * 26 + Int($1) - 64 } - 1
    }

    private static func formats(_ styles: XMLElement?, starts1904: Bool) -> [NumberStyle] {
        var codes: [Int: String] = [
            1: "0", 2: "0.00", 3: "#,##0", 4: "#,##0.00", 9: "0%", 10: "0.00%", 11: "0.00E+00", 14: "yyyy-mm-dd", 15: "d-mmm-yy", 16: "d-mmm", 17: "mmm-yy",
            18: "h:mm AM/PM", 19: "h:mm:ss AM/PM", 20: "h:mm", 21: "h:mm:ss", 22: "yyyy-mm-dd h:mm", 37: "#,##0", 38: "#,##0", 39: "#,##0.00", 40: "#,##0.00",
            44: "#,##0.00", 45: "mm:ss", 46: "[h]:mm:ss", 47: "mm:ss", 48: "0.0E+0"
        ]
        for format in styles?.first("numFmts")?.elements ?? [] {
            if let id = format["numFmtId"].flatMap({ Int($0) }) { codes[id] = format["formatCode"] }
        }
        return (styles?.first("cellXfs")?.elements ?? []).map { NumberStyle(codes[$0["numFmtId"].flatMap { Int($0) } ?? 0] ?? "", starts1904: starts1904) }
    }
}

/// The part of Excel's number formats that people use: dates, times, percentages, decimals, thousands and currency.
nonisolated struct NumberStyle: Sendable {
    private enum Shape { case general, date(String), elapsed, exponent(Int), number(decimals: Int, optional: Int, groups: Bool, percent: Bool, before: String, after: String) }
    private let shape: Shape
    private let starts1904: Bool

    init(_ code: String, starts1904: Bool = false) {
        self.starts1904 = starts1904
        // Only the first section counts: the others are for negative numbers, zero and text.
        var bare = "", literal: [(at: Int, text: String)] = [], index = code.startIndex
        while index < code.endIndex, code[index] != ";" {
            let character = code[index]
            index = code.index(after: index)
            switch character {
            case "\"":
                let end = code[index...].firstIndex(of: "\"") ?? code.endIndex
                literal.append((bare.count, String(code[index..<end])))
                index = end < code.endIndex ? code.index(after: end) : end
            case "\\", "_", "*":
                if index < code.endIndex {
                    if character == "\\" { literal.append((bare.count, String(code[index]))) }
                    index = code.index(after: index)
                }
            case "[":
                let end = code[index...].firstIndex(of: "]") ?? code.endIndex, inside = code[index..<end]
                if inside.hasPrefix("$") { literal.append((bare.count, String(inside.dropFirst().prefix { $0 != "-" }))) }
                if ["h", "hh", "m", "mm", "s", "ss"].contains(inside.lowercased()) { bare += "\u{1}" }
                index = end < code.endIndex ? code.index(after: end) : end
            default: bare.append(character)
            }
        }
        let lower = bare.lowercased()
        if bare.isEmpty && literal.isEmpty || lower.contains("general") || bare == "@" { shape = .general; return }
        if lower.contains("\u{1}") { shape = .elapsed; return }
        if lower.contains(where: { "ymdhs".contains($0) }) { shape = .date(Self.pattern(lower)); return }
        let digits = bare.firstIndex { "0#?".contains($0) }, places = bare.split(separator: ".", maxSplits: 1).dropFirst().first ?? ""
        let decimals = places.prefix { "0#?".contains($0) }
        if lower.contains("e+") || lower.contains("e-") { shape = .exponent(decimals.count); return }
        let start = digits.map { bare.distance(from: bare.startIndex, to: $0) } ?? bare.count
        let outside = bare.filter { !"0#?.,% ".contains($0) }
        let symbolFirst = bare.prefix(start).contains { !"0#?.,% ".contains($0) }
        shape = .number(
            decimals: decimals.count, optional: decimals.count { $0 != "0" }, groups: bare.contains(#/[0#?],[0#?]/#), percent: bare.contains("%"),
            before: (symbolFirst ? outside.filter { $0 != ")" && $0 != "-" } : "") + literal.filter { $0.at <= start }.map(\.text).joined(),
            after: literal.filter { $0.at > start }.map(\.text).joined()
        )
    }

    private static func pattern(_ code: String) -> String {
        let hasHalves = code.contains("am/pm") || code.contains("a/p")
        var out = "", last: Character = " ", rest = Substring(code.replacing("am/pm", with: "\u{2}").replacing("a/p", with: "\u{2}"))
        while let character = rest.first {
            let run = rest.prefix { $0 == character }.count
            rest = rest.dropFirst(run)
            switch character {
            case "y": out += run > 2 ? "yyyy" : "yy"
            case "d": out += run > 3 ? "EEEE" : run == 3 ? "EEE" : String(repeating: "d", count: run)
            case "h": out += String(repeating: hasHalves ? "h" : "H", count: min(2, run))
            case "s": out += String(repeating: "s", count: min(2, run))
            // The same letter is month and minute: next to hours or seconds, it is minute.
            case "m":
                let isMinute = last == "h" || rest.first { "ymdhs".contains($0) } == "s"
                out += String(repeating: isMinute ? "m" : "M", count: isMinute ? min(2, run) : min(4, run))
            case "\u{2}": out += "a"
            case "0": out += String(repeating: "S", count: run)
            case let letter where letter.isLetter: break
            default: out += String(repeating: character, count: run)
            }
            if "ymdhs".contains(character) { last = character }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    func text(_ raw: String) -> String {
        guard let value = Double(raw), value.isFinite else { return raw }
        switch shape {
        case .general: return Self.plain(raw)
        case .date(let pattern):
            // Excel believes 1900 was a leap year, so the days before March 1900 are off by one.
            let days = starts1904 ? value + 1462 : value < 60 ? value + 1 : value
            let format = DateFormatter()
            (format.locale, format.timeZone, format.dateFormat) = (Locale(identifier: "en_US_POSIX"), TimeZone(identifier: "UTC"), pattern)
            return format.string(from: Date(timeIntervalSince1970: ((days - 25_569) * 86_400 * 1000).rounded() / 1000))
        case .elapsed:
            guard abs(value) < 1e9 else { return raw }
            let seconds = Int((value * 86_400).rounded())
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        case .exponent(let decimals): return String(format: "%.\(min(decimals, 15))E", value)
        case .number(let decimals, let optional, let groups, let percent, let before, let after):
            let format = NumberFormatter()
            format.locale = Locale(identifier: "en_US")
            format.numberStyle = .decimal
            format.usesGroupingSeparator = groups
            (format.minimumFractionDigits, format.maximumFractionDigits) = (min(decimals - optional, 15), min(decimals, 15))
            format.roundingMode = .halfUp
            let body = format.string(from: NSDecimalNumber(string: raw, locale: Locale(identifier: "en_US")).multiplying(byPowerOf10: percent ? 2 : 0).magnitude) ?? raw
            let isZero = !body.contains { ("1"..."9").contains($0) }
            return (value < 0 && !isZero ? "-" : "") + before + body + (percent ? "%" : "") + after
        }
    }

    /// Excel keeps 0.1 + 0.2 as 0.30000000000000004 and shows 0.3.
    static func plain(_ raw: String) -> String {
        guard raw.count > 12 || raw.contains("E"), let value = Double(raw), value.isFinite else { return raw }
        return abs(value) >= 1e15 || value != 0 && abs(value) < 1e-6 ? String(format: "%.6g", value) : value.formatted(.number.grouping(.never).precision(.significantDigits(1...15)).locale(Locale(identifier: "en_US")))
    }
}

private nonisolated extension NSDecimalNumber {
    var magnitude: NSDecimalNumber { compare(NSDecimalNumber.zero) == .orderedAscending ? multiplying(by: -1) : self }
}

/// Reads big XML parts without keeping them as a tree.
nonisolated final class XMLReader: NSObject, XMLParserDelegate {
    private let start: (String, [String: String]) -> Void
    private let end: (String, String) -> Void
    private var text = ""

    private init(start: @escaping (String, [String: String]) -> Void, end: @escaping (String, String) -> Void) { (self.start, self.end) = (start, end) }

    static func read(_ data: Data?, start: @escaping (String, [String: String]) -> Void, end: @escaping (String, String) -> Void) {
        guard let data else { return }
        let parser = XMLParser(data: data), reader = XMLReader(start: start, end: end)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        withExtendedLifetime(reader) { _ = parser.parse() }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        text = ""
        start(name, attributes)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        end(name, text)
        text = ""
    }
}
