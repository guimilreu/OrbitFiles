import Foundation

/// Markdown to HTML, with the parser that comes with macOS (GitHub Flavored Markdown).
/// Alerts, tasks and code colors are up to the page, in page.js.
nonisolated struct Markdown {
    private var html = ""
    private var open: [PresentationIntent.IntentType] = []
    private var link: URL?
    private var columns: [PresentationIntent.TableColumn] = []
    private var nextCell = 0

    static func html(from source: String) -> String {
        let (properties, body) = splitFrontMatter(String(source.trimmingPrefix("\u{FEFF}")).replacing("\r\n", with: "\n"))
        let (text, notes) = prepare(body)
        var writer = Markdown()
        writer.write(properties)
        writer.write(text)
        if !notes.isEmpty {
            writer.html += "<ol class=\"notes\">"
            for (number, note) in notes.enumerated() {
                writer.html += "<li id=\"note-\(number + 1)\">"
                writer.write(note)
                writer.html += "<a class=\"return\" href=\"#ref-\(number + 1)\">↑</a></li>"
            }
            writer.html += "</ol>"
        }
        return writer.html
    }

    // MARK: What the parser of macOS doesn't know

    private static func splitFrontMatter(_ source: String) -> ([(String, String)], String) {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(where: { $0 == "---" || $0 == "..." }) else { return ([], source) }
        var properties: [(String, String)] = []
        for line in lines[1..<end] where !line.allSatisfy(\.isWhitespace) {
            if let match = line.wholeMatch(of: /([\w][\w .-]*):(?:\s+(.*))?/) {
                properties.append((String(match.1), (match.2.map(String.init) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))))
            } else if var last = properties.popLast() {
                let item = line.trimmingCharacters(in: .whitespaces).replacing(/^-\s/, with: "")
                last.1 += last.1.isEmpty ? item : ", " + item
                properties.append(last)
            } else {
                // These were not properties, only a divider at the start.
                return ([], source)
            }
        }
        return (properties, lines[(end + 1)...].joined(separator: "\n"))
    }

    /// Handles footnotes and linked images, which the parser loses. Leaves code blocks alone.
    private static func prepare(_ source: String) -> (String, [String]) {
        var fence: (mark: Character, count: Int)?
        var lines: [(text: String, isCode: Bool)] = []
        var definitions: [String: String] = [:]
        var current: String?
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.drop { $0 == " " || $0 == ">" }
            let mark = trimmed.first ?? " ", count = trimmed.prefix { $0 == mark }.count
            if let inside = fence {
                lines.append((String(line), true))
                if mark == inside.mark, count >= inside.count, trimmed.dropFirst(count).allSatisfy(\.isWhitespace) { fence = nil }
                continue
            }
            if mark == "`" || mark == "~", count >= 3, !(mark == "`" && trimmed.dropFirst(count).contains("`")) {
                fence = (mark, count)
                current = nil
                lines.append((String(line), true))
            } else if let match = line.wholeMatch(of: /\[\^([^\]\s]+)\]:\s*(.*)/) {
                current = String(match.1)
                definitions[String(match.1)] = String(match.2)
            } else if let id = current, line.hasPrefix("  ") || line.hasPrefix("\t") {
                definitions[id, default: ""] += "\n" + line.trimmingCharacters(in: .whitespaces)
            } else {
                if !line.isEmpty { current = nil }
                lines.append((String(line), false))
            }
        }
        var order: [String] = []
        let text = lines.map { line, isCode in
            if isCode { return line }
            var line = line.replacing(/\[!\[([^\]]*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)\]\(([^)\s]+)(?:\s+"[^"]*")?\)/) {
                "<a href=\"\(escape($0.3))\"><img src=\"\(escape($0.2))\" alt=\"\(escape($0.1))\"></a>"
            }
            if !definitions.isEmpty {
                line = line.replacing(/\[\^([^\]\s]+)\]/) { match in
                    let id = String(match.1)
                    guard definitions[id] != nil else { return String(match.0) }
                    let isFirst = !order.contains(id)
                    if isFirst { order.append(id) }
                    let number = order.firstIndex(of: id)! + 1
                    return "<sup><a class=\"note\"\(isFirst ? " id=\"ref-\(number)\"" : "") href=\"#note-\(number)\">\(number)</a></sup>"
                }
            }
            return line
        }
        return (text.joined(separator: "\n"), order.map { definitions[$0]! })
    }

    static func escape(_ text: some StringProtocol) -> String {
        String(text).replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;").replacing("\"", with: "&quot;")
    }

    // MARK: Writing

    private mutating func write(_ properties: [(String, String)]) {
        guard !properties.isEmpty else { return }
        html += "<dl class=\"properties\">"
        for (key, value) in properties { html += "<div><dt>\(Self.escape(key))</dt><dd>\(Self.escape(value))</dd></div>" }
        html += "</dl>"
    }

    private mutating func write(_ source: String) {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let text = try? AttributedString(markdown: source, options: options) else {
            html += "<pre><code>\(Self.escape(source))</code></pre>"
            return
        }
        let runs = Array(text.runs)
        for (index, run) in runs.enumerated() {
            let content = String(text[run.range].characters), style = run.inlinePresentationIntent ?? []
            enter(Array((run.presentationIntent?.components ?? []).reversed()))
            if style.contains(.blockHTML) { html += content; continue }
            if case .thematicBreak = open.last?.kind { continue }
            if run.link != link {
                closeLink()
                if let target = run.link { html += "<a href=\"\(Self.escape(target.relativeString))\">" }
                link = run.link
            }
            if let image = run.imageURL {
                html += "<img src=\"\(Self.escape(image.relativeString))\" alt=\"\(Self.escape(content))\">"
            } else if style.contains(.inlineHTML) {
                html += content
            } else if style.contains(.lineBreak) {
                html += "<br>"
            } else if style.contains(.softBreak) {
                // A line in the file is a line on the page, but badges stay side by side.
                let isBetweenImages = index > 0 && index + 1 < runs.count && Self.isImage(runs[index - 1], in: text) && Self.isImage(runs[index + 1], in: text)
                html += isBetweenImages || html.hasSuffix("<br>") || html.hasSuffix("<br/>") || html.hasSuffix("<br />") ? " " : "<br> "
            } else {
                let tags = [(InlinePresentationIntent.stronglyEmphasized, "strong"), (.emphasized, "em"), (.strikethrough, "del"), (.code, "code")].filter { style.contains($0.0) }.map(\.1)
                html += tags.map { "<\($0)>" }.joined() + Self.escape(content) + tags.reversed().map { "</\($0)>" }.joined()
            }
        }
        enter([])
    }

    private static func isImage(_ run: AttributedString.Runs.Run, in text: AttributedString) -> Bool {
        run.imageURL != nil || run.inlinePresentationIntent?.contains(.inlineHTML) == true && String(text[run.range].characters).contains("<img")
    }

    private mutating func closeLink() {
        if link != nil { html += "</a>" }
        link = nil
    }

    /// Closes the blocks that ended and opens the ones that start, from the outside in.
    private mutating func enter(_ blocks: [PresentationIntent.IntentType]) {
        let shared = zip(open, blocks).prefix { $0.identity == $1.identity }.count
        guard shared < open.count || shared < blocks.count else { return }
        closeLink()
        while open.count > shared { end(open.removeLast().kind) }
        for block in blocks[shared...] {
            begin(block.kind)
            open.append(block)
        }
    }

    private mutating func begin(_ kind: PresentationIntent.Kind) {
        switch kind {
        case .paragraph: html += "<p>"
        case .header(let level): html += "<h\(level)>"
        case .orderedList: html += "<ol>"
        case .unorderedList: html += "<ul>"
        case .listItem(let ordinal):
            if case .orderedList = open.last?.kind { html += "<li value=\"\(ordinal)\">" } else { html += "<li>" }
        case .codeBlock(let hint):
            let name = hint?.split(whereSeparator: { " {,".contains($0) }).first.map(String.init) ?? ""
            html += "<pre data-language=\"\(Self.escape(name))\"><code>"
        case .blockQuote: html += "<blockquote>"
        case .thematicBreak: html += "<hr>"
        case .table(let list):
            columns = list
            html += "<table>"
        case .tableHeaderRow:
            nextCell = 0
            html += "<thead><tr>"
        case .tableRow:
            nextCell = 0
            html += "<tr>"
        case .tableCell(let index):
            // The parser skips empty cells.
            while nextCell < index { html += "<td></td>"; nextCell += 1 }
            nextCell = index + 1
            let align = switch index < columns.count ? columns[index].alignment : .left { case .center: "center"; case .right: "right"; default: "left" }
            if case .tableHeaderRow = open.last?.kind { html += "<th align=\"\(align)\">" } else { html += "<td align=\"\(align)\">" }
        @unknown default: html += "<div>"
        }
    }

    private mutating func end(_ kind: PresentationIntent.Kind) {
        switch kind {
        case .paragraph: html += "</p>"
        case .header(let level): html += "</h\(level)>"
        case .orderedList: html += "</ol>"
        case .unorderedList: html += "</ul>"
        case .listItem: html += "</li>"
        case .codeBlock: html += "</code></pre>"
        case .blockQuote: html += "</blockquote>"
        case .thematicBreak: break
        case .table: html += "</table>"
        case .tableHeaderRow, .tableRow:
            while nextCell < columns.count { html += "<td></td>"; nextCell += 1 }
            if case .tableHeaderRow = kind { html += "</tr></thead>" } else { html += "</tr>" }
        case .tableCell: if open.last.map({ if case .tableHeaderRow = $0.kind { true } else { false } }) == true { html += "</th>" } else { html += "</td>" }
        @unknown default: html += "</div>"
        }
    }
}
