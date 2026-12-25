import AppKit

/// RTF, old Word and OpenDocument files, through the reader that comes with macOS.
enum RichText {
    static func html(from url: URL) throws -> String {
        // The type is always given: guessing could take the file for a web page and load things from the internet.
        let type: NSAttributedString.DocumentType = switch url.pathExtension.lowercased() {
        case "rtfd": .rtfd
        case "doc": .docFormat
        case "odt": .openDocument
        default: .rtf
        }
        let source: NSAttributedString
        do { source = try NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil) } catch { throw Unreadable(reason: "The file is damaged or is of another type.") }
        return html(from: source)
    }

    static func html(from source: NSAttributedString) -> String {
        let text = source.string as NSString
        var sizes: [CGFloat: Int] = [:]
        source.enumerateAttribute(.font, in: NSRange(location: 0, length: source.length)) { font, range, _ in
            sizes[(font as? NSFont)?.pointSize ?? 12, default: 0] += range.length
        }
        // The size of most of the text. Bigger paragraphs are headings.
        let base = sizes.max { $0.value < $1.value }?.key ?? 12
        var html = "", lists: [String] = [], table: NSTextTable?, row = -1, column = -1, position = 0

        func closeLists(to depth: Int) { while lists.count > depth { html += "</li></\(lists.removeLast())>" } }
        func closeTable() {
            if table != nil { html += "</td></tr></table>" }
            (table, row, column) = (nil, -1, -1)
        }

        while position < text.length {
            let range = text.paragraphRange(for: NSRange(location: position, length: 0))
            position = NSMaxRange(range)
            let style = source.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            var content = NSRange(location: range.location, length: range.length)
            while content.length > 0, let last = Unicode.Scalar(text.character(at: NSMaxRange(content) - 1)), CharacterSet.newlines.contains(last) { content.length -= 1 }

            if let cell = style?.textBlocks.first as? NSTextTableBlock {
                closeLists(to: 0)
                if cell.table !== table { closeTable(); html += "<table>" }
                if cell.startingRow != row { html += (row < 0 ? "" : "</td></tr>") + "<tr><td>" } else if cell.startingColumn != column { html += "</td><td>" }
                (table, row, column) = (cell.table, cell.startingRow, cell.startingColumn)
                if content.length > 0 { html += "<p>\(inline(source, content))</p>" }
                continue
            }
            closeTable()
            guard content.length > 0, !text.substring(with: content).allSatisfy(\.isWhitespace) else { continue }

            if let depth = style?.textLists.count, depth > 0, let list = style?.textLists.last {
                // The mark is written in the text, between tabs.
                let line = text.substring(with: content), mark = line.prefixMatch(of: /\t([^\t]*)\t/)
                if let mark {
                    let size = (String(mark.0) as NSString).length
                    content = NSRange(location: content.location + size, length: content.length - size)
                }
                let tag = list.isOrdered ? "ol" : "ul"
                closeLists(to: depth)
                if lists.count == depth, lists[depth - 1] != tag { closeLists(to: depth - 1) }
                if lists.count == depth { html += "</li>" }
                while lists.count < depth {
                    let isLast = lists.count == depth - 1
                    html += isLast ? "<\(tag)>" : "<ul><li class=\"bare\">"
                    lists.append(isLast ? tag : "ul")
                }
                let number = mark.flatMap { Int($0.1.filter(\.isNumber)) }
                html += (list.isOrdered ? "<li value=\"\(number ?? 1)\">" : "<li>") + "<p>\(inline(source, content))</p>"
                continue
            }
            closeLists(to: 0)
            let size = (source.attribute(.font, at: content.location, effectiveRange: nil) as? NSFont)?.pointSize ?? base
            let level = size >= base * 1.8 ? 1 : size >= base * 1.4 ? 2 : size >= base * 1.15 ? 3 : 0
            html += level > 0 ? "<h\(level)>\(inline(source, content, isHeading: true))</h\(level)>" : "<p>\(inline(source, content))</p>"
        }
        closeLists(to: 0)
        closeTable()
        return html
    }

    private static func inline(_ source: NSAttributedString, _ range: NSRange, isHeading: Bool = false) -> String {
        var html = ""
        source.enumerateAttributes(in: range) { attributes, part, _ in
            if let picture = (attributes[.attachment] as? NSTextAttachment)?.fileWrapper, let data = picture.regularFileContents {
                let ending = ((picture.preferredFilename ?? "") as NSString).pathExtension.lowercased()
                if ["png", "jpg", "jpeg", "gif", "tiff", "tif", "heic", "webp"].contains(ending) { html += "<img src=\"data:image/\(ending);base64,\(data.base64EncodedString())\" alt=\"\">" }
                return
            }
            let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits ?? []
            var tags: [String] = []
            if traits.contains(.bold), !isHeading { tags.append("strong") }
            if traits.contains(.italic) { tags.append("em") }
            if attributes[.strikethroughStyle] as? Int ?? 0 != 0 { tags.append("del") }
            if let raise = attributes[.superscript] as? Int, raise != 0 { tags.append(raise > 0 ? "sup" : "sub") }
            let text = Markdown.escape((source.string as NSString).substring(with: part)).replacing("\u{2028}", with: "<br>").replacing("\u{FFFC}", with: "")
            let body = tags.map { "<\($0)>" }.joined() + text + tags.reversed().map { "</\($0)>" }.joined()
            let link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
            html += link.map { "<a href=\"\(Markdown.escape($0))\">\(body)</a>" } ?? body
        }
        return html
    }
}
