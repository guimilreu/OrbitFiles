import Foundation

/// A Jupyter notebook as one page: text, code and what the code answered.
nonisolated enum Notebook {
    static func html(from data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Unreadable(reason: "This notebook is damaged.") }
        // The oldest format keeps the cells inside worksheets.
        let cells = root["cells"] as? [[String: Any]] ?? (root["worksheets"] as? [[String: Any]])?.first?["cells"] as? [[String: Any]] ?? []
        let about = root["metadata"] as? [String: Any], info = about?["language_info"] as? [String: Any], kernel = about?["kernelspec"] as? [String: Any]
        let language = info?["name"] as? String ?? kernel?["language"] as? String ?? "python"
        return cells.map { cell in
            let source = text(cell["source"] ?? cell["input"])
            switch cell["cell_type"] as? String {
            case "markdown": return Markdown.html(from: embed(cell["attachments"], in: source))
            case "heading": return "<h2>\(Markdown.escape(source))</h2>"
            case "code":
                let code = source.isEmpty ? "" : "<pre data-language=\"\(Markdown.escape(language))\"><code>\(Markdown.escape(source))</code></pre>"
                return code + (cell["outputs"] as? [[String: Any]] ?? []).map(output).joined()
            default: return source.isEmpty ? "" : "<pre><code>\(Markdown.escape(source))</code></pre>"
            }
        }.joined()
    }

    private static func text(_ value: Any?) -> String { (value as? [String])?.joined() ?? value as? String ?? "" }

    /// Pictures pasted in a text cell live in the cell itself.
    private static func embed(_ attachments: Any?, in source: String) -> String {
        (attachments as? [String: [String: Any]] ?? [:]).reduce(source) { source, item in
            guard let picture = item.value.first(where: { $0.key.hasPrefix("image/") }) else { return source }
            return source.replacing("attachment:" + item.key, with: "data:\(picture.key);base64," + text(picture.value).filter { !$0.isWhitespace })
        }
    }

    private static func output(_ output: [String: Any]) -> String {
        if output["output_type"] as? String == "error" {
            let trace = text(output["traceback"]), lines = trace.isEmpty ? text(output["evalue"]) : (output["traceback"] as? [String])?.joined(separator: "\n") ?? trace
            return "<pre class=\"output failed\">\(Markdown.escape(plain(lines)))</pre>"
        }
        if let stream = output["text"], output["data"] == nil { return written(text(stream)) }
        let data = output["data"] as? [String: Any] ?? output
        for type in ["image/png", "image/jpeg", "image/gif"] {
            if let picture = data[type] { return "<p><img src=\"data:\(type);base64,\(Markdown.escape(text(picture).filter { !$0.isWhitespace }))\" alt=\"\"></p>" }
        }
        if let picture = data["image/svg+xml"] { return "<p><img src=\"data:image/svg+xml;base64,\(Data(text(picture).utf8).base64EncodedString())\" alt=\"\"></p>" }
        // The page doesn't let anything in here run.
        if let html = data["text/html"] { return "<div class=\"result\">\(text(html))</div>" }
        if let markdown = data["text/markdown"] { return Markdown.html(from: text(markdown)) }
        return written(text(data["text/plain"]))
    }

    private static func written(_ text: String) -> String { text.isEmpty ? "" : "<pre class=\"output\">\(Markdown.escape(plain(text)))</pre>" }

    /// Without the codes that color a terminal.
    private static func plain(_ text: String) -> String { text.replacing(/\u{1B}\[[0-9;]*[A-Za-z]/, with: "") }
}
