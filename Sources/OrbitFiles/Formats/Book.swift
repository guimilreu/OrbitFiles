import Foundation

/// An .epub file as one long page, in the order of reading.
nonisolated struct Book {
    private let archive: Archive
    private var chapters: [String: Int] = [:]
    private var folder = ""
    private var chapter = 0

    static func html(from archive: Archive) throws -> String {
        let broken = Unreadable(reason: "This doesn't look like an EPUB book.")
        guard let path = archive.tree("META-INF/container.xml")?.all("rootfile").first?["full-path"], let package = archive.tree(path) else { throw broken }
        if archive["META-INF/encryption.xml"] != nil, archive["META-INF/rights.xml"] != nil { throw Unreadable(reason: "This book is protected by the store that sold it.") }
        let root = (path as NSString).deletingLastPathComponent
        var files: [String: String] = [:]
        for item in package.first("manifest")?.elements ?? [] {
            if let id = item["id"], let target = item["href"]?.removingPercentEncoding { files[id] = Archive.join(root, target) }
        }
        let order = (package.first("spine")?.elements ?? []).compactMap { $0["idref"].flatMap { files[$0] } }
        guard !order.isEmpty else { throw broken }
        var book = Book(archive: archive)
        for (index, file) in order.enumerated() { book.chapters[file] = index }
        var html = ""
        for (index, file) in order.enumerated() {
            guard let data = archive[file] else { continue }
            (book.chapter, book.folder) = (index, (file as NSString).deletingLastPathComponent)
            // Well written books are XML. The others go through the repair for web pages.
            let document = (try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace])) ?? (try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever, .documentTidyHTML]))
            guard let body = document?.rootElement()?.all("body").first else { continue }
            html += "<a id=\"c\(index)\"></a>" + book.write(body)
        }
        return html
    }

    private init(archive: Archive) { self.archive = archive }

    private static let kept: Set<String> = [
        "a", "abbr", "b", "blockquote", "br", "caption", "cite", "code", "dd", "del", "dfn", "dl", "dt", "em", "figcaption", "figure", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i", "img", "kbd", "li",
        "mark", "ol", "p", "pre", "q", "s", "small", "strong", "sub", "sup", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "u", "ul"
    ]
    private static let blocks: Set<String> = ["address", "article", "aside", "blockquote", "div", "dl", "figure", "footer", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "main", "nav", "ol", "p", "pre", "section", "table", "ul"]
    private static let dropped: Set<String> = ["head", "script", "style", "title", "iframe", "object", "audio", "video", "form"]

    private func write(_ parent: XMLElement) -> String {
        (parent.children ?? []).map { node in
            guard let element = node as? XMLElement else { return node.kind == .text ? Markdown.escape(node.stringValue ?? "") : "" }
            let name = element.localName?.lowercased() ?? ""
            if Self.dropped.contains(name) { return "" }
            if name == "img" || name == "image" { return image(element["src"] ?? element["href"], alt: element["alt"]) }
            let anchor = element["id"].map { " id=\"\(Markdown.escape(self.anchor($0, chapter)))\"" } ?? ""
            guard Self.kept.contains(name) else {
                // Boxes only hold other blocks. One with text alone is a paragraph.
                let content = write(element), isText = Self.blocks.contains(name) && !element.elements.contains { Self.blocks.contains($0.localName?.lowercased() ?? "") }
                if isText, !content.allSatisfy(\.isWhitespace) { return "<p\(anchor)>\(content)</p>" }
                return (anchor.isEmpty ? "" : "<a\(anchor)></a>") + content
            }
            if name == "br" || name == "hr" { return "<\(name)>" }
            var link = ""
            if name == "a", let target = element["href"] { link = " href=\"\(Markdown.escape(address(target)))\"" }
            for span in ["colspan", "rowspan"] { if let value = element[span].flatMap({ Int($0) }) { link += " \(span)=\"\(min(max(value, 1), 100))\"" } }
            return "<\(name)\(anchor)\(link)>\(write(element))</\(name)>"
        }.joined()
    }

    private func image(_ source: String?, alt: String?) -> String {
        guard let path = source?.removingPercentEncoding, !path.contains(":") else { return "" }
        return "<img src=\"/.part/\(Markdown.escape(Archive.join(folder, path)))\" alt=\"\(Markdown.escape(alt ?? ""))\">"
    }

    private func anchor(_ id: String, _ chapter: Int) -> String { "c\(chapter)-\(id)" }

    /// Links between chapters become links inside the page.
    private func address(_ target: String) -> String {
        if target.contains(":") { return target }
        let parts = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map { String($0).removingPercentEncoding ?? String($0) }
        guard let number = parts[0].isEmpty ? chapter : chapters[Archive.join(folder, parts[0])] else { return "#" }
        return "#" + (parts.count > 1 ? anchor(parts[1], number) : "c\(number)")
    }
}
