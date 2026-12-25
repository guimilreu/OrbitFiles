import Foundation

/// A .docx file as HTML: what the text means, without the fonts and colors it came with.
nonisolated struct Word {
    private let archive: Archive
    private let relations: [String: String]
    private var levels: [String: Int] = [:]
    private var bullets: Set<String> = []
    private var counters: [String: [Int]] = [:]
    private var html = ""
    /// The size of most of the text, in half points. Without styles, bigger paragraphs are the headings.
    private var base = 0
    /// Open lists, from the outside in.
    private var lists: [String] = []

    static func html(from archive: Archive) throws -> String {
        guard let body = archive.tree("word/document.xml")?.first("body") else { throw Unreadable(reason: "This doesn't look like a Word file.") }
        var word = Word(archive)
        var sizes: [Int: Int] = [:]
        for run in body.all("r") {
            if let size = Self.size(run) { sizes[size, default: 0] += run.stringValue?.count ?? 0 }
        }
        if !body.all("pStyle").contains(where: { word.levels[$0["val"] ?? ""] != nil }) { word.base = sizes.max { $0.value < $1.value }?.key ?? 0 }
        word.write(body)
        word.close(to: 0)
        return word.html
    }

    private init(_ archive: Archive) {
        self.archive = archive
        relations = archive.relations(of: "word/document.xml")
        let styles = archive.tree("word/styles.xml")?.all("style") ?? []
        for style in styles {
            guard let id = style["styleId"] else { continue }
            let name = style.first("name")?["val"]?.lowercased() ?? ""
            if name == "title" { levels[id] = 1 } else if name.hasPrefix("heading "), let level = Int(name.dropFirst(8)) { levels[id] = min(6, level) } else if let outline = style.first("pPr")?.first("outlineLvl")?["val"].flatMap({ Int($0) }), outline < 6 { levels[id] = outline + 1 }
        }
        // The shape of a list is two steps away from its number.
        let numbering = archive.tree("word/numbering.xml")
        var shapes: [String: Set<String>] = [:]
        for shape in numbering?.all("abstractNum") ?? [] {
            shapes[shape["abstractNumId"] ?? ""] = Set(shape.all("lvl").filter { ["bullet", "none"].contains($0.first("numFmt")?["val"]) }.compactMap { $0["ilvl"] })
        }
        for number in numbering?.elements.filter({ $0.localName == "num" }) ?? [] {
            for level in shapes[number.first("abstractNumId")?["val"] ?? ""] ?? [] { bullets.insert("\(number["numId"] ?? ""),\(level)") }
        }
    }

    private static func size(_ run: XMLElement) -> Int? { run.first("rPr")?.first("sz")?["val"].flatMap { Int($0) } }

    private func level(_ element: XMLElement, style: String) -> Int? {
        if let level = levels[style] { return level }
        let sizes = element.all("r").compactMap(Self.size)
        guard base > 0, let size = sizes.min(), (element.stringValue?.count ?? 0) < 150 else { return nil }
        let scale = Double(size) / Double(base)
        return scale >= 1.8 ? 1 : scale >= 1.4 ? 2 : scale >= 1.15 ? 3 : nil
    }

    private mutating func write(_ parent: XMLElement) {
        for element in parent.elements {
            switch element.localName {
            case "p": paragraph(element)
            case "tbl": table(element)
            case "sdt": element.first("sdtContent").map { write($0) }
            case "customXml", "ins", "smartTag": write(element)
            default: break
            }
        }
    }

    private mutating func paragraph(_ element: XMLElement) {
        let content = inline(element)
        guard !content.allSatisfy(\.isWhitespace) else { return }
        let properties = element.first("pPr"), style = properties?.first("pStyle")?["val"] ?? ""
        if let level = level(element, style: style) {
            close(to: 0)
            html += "<h\(level)>\(content)</h\(level)>"
        } else if let number = properties?.first("numPr"), let id = number.first("numId")?["val"], id != "0" {
            item(content, id: id, level: min(8, max(0, number.first("ilvl")?["val"].flatMap { Int($0) } ?? 0)))
        } else {
            close(to: 0)
            let isQuote = style.lowercased().contains("quote")
            html += isQuote ? "<blockquote><p>\(content)</p></blockquote>" : "<p>\(content)</p>"
        }
    }

    private mutating func item(_ content: String, id: String, level: Int) {
        let tag = bullets.contains("\(id),\(level)") ? "ul" : "ol"
        if lists.count > level + 1 { close(to: level + 1) }
        if lists.count == level + 1, lists[level] != tag { close(to: level) }
        if lists.count == level + 1 { html += "</li>" }
        while lists.count < level + 1 {
            // A list can start already indented.
            let isLast = lists.count == level
            html += isLast ? "<\(tag)>" : "<ul><li class=\"bare\">"
            lists.append(isLast ? tag : "ul")
        }
        var counts = counters[id] ?? Array(repeating: 0, count: 9)
        counts[level] += 1
        for deeper in (level + 1)..<9 where deeper < 9 { counts[deeper] = 0 }
        counters[id] = counts
        html += (tag == "ol" ? "<li value=\"\(counts[level])\">" : "<li>") + "<p>\(content)</p>"
    }

    private mutating func close(to depth: Int) {
        while lists.count > depth { html += "</li></\(lists.removeLast())>" }
    }

    private mutating func table(_ element: XMLElement) {
        close(to: 0)
        html += "<table>"
        for row in element.elements where row.localName == "tr" {
            html += "<tr>"
            for cell in row.elements where cell.localName == "tc" {
                let properties = cell.first("tcPr")
                // The rest of a cell that goes down over several rows.
                if let merge = properties?.first("vMerge"), merge["val"] != "restart" { html += "<td></td>"; continue }
                let span = properties?.first("gridSpan")?["val"].flatMap { Int($0) } ?? 1
                html += span > 1 ? "<td colspan=\"\(min(span, 100))\">" : "<td>"
                write(cell)
                close(to: 0)
                html += "</td>"
            }
            html += "</tr>"
        }
        html += "</table>"
    }

    private func inline(_ parent: XMLElement) -> String {
        // Older links are written as a field: its code, then its text, all in loose runs.
        var code = "", isCode = false, isLinked = false
        let html = parent.elements.map { element -> String in
            switch element.localName {
            case "r":
                switch element.first("fldChar")?["fldCharType"] {
                case "begin": (code, isCode) = ("", true)
                case "separate":
                    isCode = false
                    guard !isLinked, let target = code.firstMatch(of: /HYPERLINK\s+"([^"]+)"/) else { return "" }
                    isLinked = true
                    return "<a href=\"\(Markdown.escape(target.1))\">"
                case "end":
                    isCode = false
                    defer { isLinked = false }
                    return isLinked ? "</a>" : ""
                default: break
                }
                if isCode { code += element.first("instrText")?.stringValue ?? "" }
                return isCode ? "" : run(element)
            case "hyperlink":
                let target = element["id"].flatMap { relations[$0] } ?? element["anchor"].map { "#" + $0 }
                return target.map { "<a href=\"\(Markdown.escape($0))\">\(inline(element))</a>" } ?? inline(element)
            case "bookmarkStart": return element["name"].map { $0.hasPrefix("_GoBack") ? "" : "<a id=\"\(Markdown.escape($0))\"></a>" } ?? ""
            case "ins", "smartTag", "fldSimple", "customXml": return inline(element)
            case "sdt": return element.first("sdtContent").map(inline) ?? ""
            default: return ""
            }
        }.joined()
        return html + (isLinked ? "</a>" : "")
    }

    private func run(_ element: XMLElement) -> String {
        var content = ""
        for part in element.elements {
            switch part.localName {
            case "t": content += Markdown.escape(part.stringValue ?? "")
            case "tab": content += " "
            case "br" where part["type"] != "page", "cr": content += "<br>"
            case "noBreakHyphen": content += "‑"
            case "drawing", "pict", "AlternateContent":
                // The same picture comes twice, for new and for old programs.
                let source = part.localName == "AlternateContent" ? part.first("Choice") ?? part : part
                let ids = source.all("blip").compactMap { $0["embed"] } + source.all("imagedata").compactMap { $0["id"] }
                content += ids.compactMap { relations[$0] }.map { "<img src=\"/.part/\(Markdown.escape($0))\" alt=\"\">" }.joined()
            default: break
            }
        }
        guard !content.isEmpty, let style = element.first("rPr") else { return content }
        func has(_ name: String) -> Bool { style.first(name).map { !["0", "false", "none"].contains($0["val"]) } ?? false }
        if has("vanish") { return "" }
        var tags = [("b", "strong"), ("i", "em"), ("strike", "del")].filter { has($0.0) }.map(\.1)
        if let position = style.first("vertAlign")?["val"] { tags += position == "superscript" ? ["sup"] : position == "subscript" ? ["sub"] : [] }
        return tags.map { "<\($0)>" }.joined() + content + tags.reversed().map { "</\($0)>" }.joined()
    }
}
