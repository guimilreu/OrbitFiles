import AppKit
import UniformTypeIdentifiers
import WebKit

/// An open file: what is in it, the view for reading it and, while editing, its source.
@Observable final class Page: NSObject, Identifiable, WKNavigationDelegate, WKScriptMessageHandler {
    let id = UUID()
    /// Nil until a new file is saved for the first time.
    private(set) var url: URL?
    let kind: Kind
    /// PDFs have a view of their own. Everything else is a web page made here.
    let paper: Paper?
    private(set) var text = ""
    private(set) var isDirty = false
    private(set) var failure: String?
    var isEditing = false { didSet { if isEditing != oldValue { editingChanged() } } }

    @ObservationIgnored private(set) lazy var view = makeView()
    @ObservationIgnored private let files = Files()
    @ObservationIgnored private(set) lazy var editor = makeEditor()
    @ObservationIgnored var onOpen: ((URL, String?) -> Void)?
    @ObservationIgnored private var saved = ""
    @ObservationIgnored private var encoding = String.Encoding.utf8
    @ObservationIgnored private var stamp: Date?
    @ObservationIgnored private var watcher: Timer?
    @ObservationIgnored private var pendingRender: Timer?
    @ObservationIgnored private var anchor: String?
    @ObservationIgnored private var isReady = false
    /// What the files without a source of their own were turned into.
    @ObservationIgnored private var content: Content?
    @ObservationIgnored private var reading = 0
    @ObservationIgnored private var delimited: Delimited?
    @ObservationIgnored private var undoable: [Change] = []
    @ObservationIgnored private var redoable: [Change] = []

    private nonisolated enum Content: Sendable { case html(String, Archive?), sheets(String), failed(String) }

    init(url: URL?, kind: Kind = .markdown, anchor: String? = nil) {
        (self.url, self.kind, self.anchor) = (url, kind, anchor)
        paper = kind == .pdf ? Paper() : nil
        super.init()
        paper?.onChange = { [weak self] in self?.remember($0) }
        if paper == nil { load() }
        readDisk()
        watcher = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readDisk() }
        }
        watcher?.tolerance = 0.4
    }

    private func makeView() -> WKWebView {
        let setup = WKWebViewConfiguration()
        // Nothing in a downloaded file runs: only the app's page.js does, in a world of its own.
        setup.defaultWebpagePreferences.allowsContentJavaScript = false
        setup.setURLSchemeHandler(files, forURLScheme: Files.scheme)
        let script = (try? String(contentsOf: Files.resources.appending(path: "page.js"), encoding: .utf8)) ?? ""
        setup.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = WebView(frame: CGRect(x: 0, y: 0, width: 900, height: 700), configuration: setup)
        for name in ["copy", "cell", "row"] { setup.userContentController.add(self, contentWorld: .defaultClient, name: name) }
        view.navigationDelegate = self
        view.underPageBackgroundColor = .clear
        view.setValue(false, forKey: "drawsBackground")
        view.allowsMagnification = kind == .image || kind == .svg
        return view
    }

    var name: String { url?.lastPathComponent ?? "Untitled" }

    func close() {
        watcher?.invalidate()
        pendingRender?.invalidate()
        guard paper == nil else { return }
        view.configuration.userContentController.removeAllScriptMessageHandlers()
        view.removeFromSuperview()
    }

    // MARK: Disk

    private var diskDate: Date? {
        url.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date }
    }

    private func diskText() -> String? {
        guard let url else { return nil }
        var found = String.Encoding.utf8
        guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, usedEncoding: &found)) else { return nil }
        encoding = found
        return text
    }

    /// Editors save by swapping the file for another one, so what counts is the date and not an open file.
    /// Text being edited here is never replaced: `save` asks what to do.
    private func readDisk() {
        guard !isDirty, let url, let date = diskDate, date != stamp else { return }
        guard kind.hasSource else {
            stamp = date
            return convert(url)
        }
        guard let source = diskText() else { return }
        stamp = date
        guard source != text || saved != text || source.isEmpty else { return }
        (text, saved, undoable, redoable) = (source, source, [], [])
        if isEditing { editor.source = source }
        render()
    }

    private func convert(_ url: URL) {
        if let paper {
            // A file caught in the middle of being written is read again at its next change.
            do {
                try paper.load(Data(contentsOf: url))
                (failure, undoable, redoable) = (nil, [], [])
            } catch { failure = (error as? Unreadable)?.reason ?? "This file can't be read." }
            return
        }
        reading += 1
        let turn = reading, kind = kind
        Task {
            let content: Content
            if kind == .rich {
                do { content = .html(try RichText.html(from: url), nil) } catch { content = .failed((error as? Unreadable)?.reason ?? "This file can't be read.") }
            } else {
                content = await Self.convert(url, kind)
            }
            guard turn == reading else { return }
            self.content = content
            render()
        }
    }

    /// Big files take a while, so this happens away from the window.
    @concurrent private nonisolated static func convert(_ url: URL, _ kind: Kind) async -> Content {
        do {
            switch kind {
            case .image:
                // The date makes a changed picture a new one.
                let name = url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                return .html("<p><img src=\"\(name)?\(Date.now.timeIntervalSince1970)\" alt=\"\"></p>", nil)
            case .workbook: return .sheets(String(decoding: try JSONEncoder().encode(Workbook(Data(contentsOf: url)).sheets), as: UTF8.self))
            case .notebook: return .html(try Notebook.html(from: Data(contentsOf: url)), nil)
            default:
                let archive = try Archive(Data(contentsOf: url))
                return .html(try kind == .book ? Book.html(from: archive) : Word.html(from: archive), archive)
            }
        } catch {
            return .failed((error as? Unreadable)?.reason ?? "This file can't be read.")
        }
    }

    /// Returns false when the text is still not on the disk.
    @discardableResult func save() -> Bool {
        var target = url
        if target == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [Reader.markdown]
            panel.nameFieldStringValue = suggestedName
            guard panel.runModal() == .OK, let chosen = panel.url else { return false }
            target = chosen
        } else if diskDate != stamp, diskDate != nil, !kind.hasSource || diskText().map({ $0 != saved && $0 != text }) == true {
            let alert = NSAlert()
            alert.messageText = "Another app changed “\(name)”"
            alert.informativeText = "Saving replaces that version with yours."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
        }
        guard let target else { return false }
        do {
            // The file keeps the encoding it came with, unless the new text doesn't fit in it.
            if let paper {
                guard let data = paper.data else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: target, options: .atomic)
            } else {
                try text.write(to: target, atomically: true, encoding: text.canBeConverted(to: encoding) ? encoding : .utf8)
            }
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
        let isNew = url != target
        (url, saved, isDirty) = (target, text, false)
        stamp = diskDate
        if isNew {
            // Images are found from the folder of the file, which only now exists.
            isReady = false
            load()
        }
        return true
    }

    private var suggestedName: String {
        let title = text.split(separator: "\n").first { $0.hasPrefix("#") }?.drop { "# ".contains($0) } ?? "Untitled"
        return title.replacing("/", with: "-").replacing(":", with: "-") + ".md"
    }

    // MARK: Editing

    private func makeEditor() -> Editor {
        let editor = Editor(kind: kind, language: url.map(Kind.language) ?? "md")
        editor.source = text
        editor.onChange = { [weak self] source in
            guard let self else { return }
            (text, isDirty) = (source, source != saved)
            // The rows changed under these.
            (undoable, redoable) = ([], [])
            guard kind.showsPageBesideSource else { return }
            pendingRender?.invalidate()
            pendingRender = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.render(follows: true) }
            }
        }
        editor.onScroll = { [weak self] in self?.call("scrollToFraction(fraction)", ["fraction": $0]) }
        return editor
    }

    private func editingChanged() {
        guard isEditing else { return kind.showsPageBesideSource ? () : render() }
        if editor.source != text { editor.source = text }
        call("readFraction()") { [weak self] in
            if let fraction = $0 as? Double { self?.editor.scroll(to: fraction) }
        }
    }

    // MARK: Reading

    private func load() { view.load(URLRequest(url: Files.address(of: url ?? URL.homeDirectory.appending(path: "Untitled.md")))) }

    private func render(follows: Bool = false) {
        guard isReady else { return }
        switch kind {
        case .markdown: show(Markdown.html(from: text), follows: follows)
        case .svg: show("<p><img src=\"data:image/svg+xml;base64,\(Data(text.utf8).base64EncodedString())\" alt=\"\"></p>")
        case .code: call("renderCode(text, language)", ["text": text, "language": url.map(Kind.language) ?? ""])
        case .json: call("renderJSON(text)", ["text": text])
        case .table:
            let table = Delimited(text, isTabbed: ["tsv", "tab"].contains(url?.pathExtension.lowercased()))
            delimited = table
            let rows = (try? JSONEncoder().encode([Workbook.Sheet(name: name, rows: table.rows.map(\.cells))])) ?? Data()
            call("renderGrid(sheets, isTable)", ["sheets": String(decoding: rows, as: UTF8.self), "isTable": true])
        default:
            switch content {
            case .html(let html, let archive):
                files.archive = archive
                show(html)
            case .sheets(let sheets): call("renderGrid(sheets, isTable)", ["sheets": sheets, "isTable": false])
            case .failed(let reason): show("<p class=\"empty\">\(Markdown.escape(reason))</p>")
            case nil: return
            }
        }
        anchor = nil
    }

    private func show(_ html: String, follows: Bool = false) {
        call("render(html, anchor, follows, isPicture)", ["html": html, "anchor": anchor ?? NSNull(), "follows": follows, "isPicture": kind == .image || kind == .svg])
    }

    // MARK: Cells and marks

    private func remember(_ back: Change) {
        undoable.append(back)
        redoable = []
        isDirty = true
    }

    /// Returns false when there is nothing of its own to undo.
    func undo() -> Bool {
        guard !isEditing, let last = undoable.popLast() else { return false }
        redoable.append(last.run())
        return true
    }

    func redo() -> Bool {
        guard !isEditing, let last = redoable.popLast() else { return false }
        undoable.append(last.run())
        return true
    }

    private func tableChanged() {
        text = delimited?.text ?? text
        isDirty = text != saved
    }

    private func put(_ row: Delimited.Row, at index: Int) -> Change {
        let old = delimited!.rows[index]
        delimited!.put(row, at: index)
        tableChanged()
        call("setRow(index, cells)", ["index": index, "cells": row.cells])
        return Change { self.put(old, at: index) }
    }

    private func addRow() -> Change {
        delimited!.addRow()
        tableChanged()
        call("addRow(cells)", ["cells": delimited!.rows.last!.cells])
        return Change { self.removeRow() }
    }

    private func removeRow() -> Change {
        delimited!.removeLast()
        tableChanged()
        call("removeRow()")
        return Change { self.addRow() }
    }

    // MARK: What every view knows how to do

    func find(_ query: String, then: @escaping (Any?) -> Void) {
        if let paper { then(paper.find(query)) } else { call("find(query)", ["query": query], then: then) }
    }
    func findNext(_ offset: Int, then: @escaping (Any?) -> Void) {
        if let paper { then(paper.findNext(offset)) } else { call("findNext(offset)", ["offset": offset], then: then) }
    }
    func toggleContents() {
        if let paper { paper.showsContents.toggle() } else { call("toggleContents()") }
    }

    /// Text shares one size. Pictures and PDFs have each their own.
    var hasOwnZoom: Bool { [.pdf, .image, .svg].contains(kind) }
    private(set) var ownZoom = 1.0
    func zoom(to value: Double) {
        guard hasOwnZoom else { return view.pageZoom = value }
        ownZoom = min(6, max(0.2, value))
        if let paper { paper.zoom = ownZoom } else { call("scalePicture(scale)", ["scale": ownZoom]) }
    }

    func printOperation(_ info: NSPrintInfo) -> NSPrintOperation? {
        if let paper { return paper.view.document?.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true) }
        let operation = view.printOperation(with: info)
        // Without a size, WebKit prints blank pages.
        operation.view?.frame = CGRect(origin: .zero, size: info.paperSize)
        return operation
    }

    func jump(to anchor: String) { call("jump(anchor)", ["anchor": anchor]) }

    func call(_ code: String, _ arguments: [String: Any] = [:], then: ((Any?) -> Void)? = nil) {
        guard isReady else { return }
        view.callAsyncJavaScript("return " + code, arguments: arguments, in: nil, in: .defaultClient) { result in
            switch result {
            case .success(let value): then?(value)
            case .failure(let error): NSLog("page.js: %@", String(describing: error))
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        render()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isReady = false
        load()
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "row" { return remember(addRow()) }
        if message.name == "cell" {
            guard let body = message.body as? [String: Any], let row = body["row"] as? Int, let column = body["column"] as? Int, let value = body["value"] as? String else { return }
            guard let old = delimited?.set(value, row: row, column: column) else { return }
            remember(Change { self.put(old, at: row) })
            return tableChanged()
        }
        guard let text = message.body as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let target = action.request.url else { return .cancel }
        let isFile = target.scheme == Files.scheme || target.isFileURL
        if isFile, target.path == webView.url?.path || action.navigationType != .linkActivated && !isReady { return .allow }
        guard action.navigationType == .linkActivated else { return .cancel }
        if isFile {
            let file = URL(filePath: target.path)
            if Kind(file) != nil {
                onOpen?(file, target.fragment)
            } else {
                // Only shows it: opening it would let a downloaded text run a program.
                NSWorkspace.shared.activateFileViewerSelecting([file])
            }
        } else if ["http", "https", "mailto"].contains(target.scheme?.lowercased()) {
            NSWorkspace.shared.open(target)
        }
        return .cancel
    }
}

/// Files dropped on the window belong to the app, not to the page.
private final class WebView: WKWebView {
    override func registerForDraggedTypes(_ types: [NSPasteboard.PasteboardType]) {}
}

/// Gives the page what it uses from the disk: the app's fonts and style, and the images next to the text.
final class Files: NSObject, WKURLSchemeHandler {
    static let scheme = "markdown"
    static var resources = Bundle.main.resourceURL!.appending(path: "Page")

    /// The file whose pictures the page uses, for the formats that are a zip.
    var archive: Archive?

    static func address(of file: URL) -> URL {
        var parts = URLComponents()
        (parts.scheme, parts.host, parts.path, parts.query) = (scheme, "file", file.path, "page")
        return parts.url!
    }

    private static let shell = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src markdown: https: http: data:; media-src markdown: https:; style-src markdown:; font-src markdown:; base-uri 'none'; form-action 'none'">
        <link rel="stylesheet" href="/.app/page.css">
        </head>
        <body></body>
        </html>
        """

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let url = task.request.url!, path = url.path
        let type = UTType(filenameExtension: url.pathExtension)
        var body: Data?, mime = type?.preferredMIMEType ?? "application/octet-stream"
        if path.hasPrefix("/.app/"), !path.contains("..") {
            body = try? Data(contentsOf: Self.resources.appending(path: path.dropFirst(6)))
        } else if url.query == "page" {
            (body, mime) = (Data(Self.shell.utf8), "text/html")
        } else if path.hasPrefix("/.part/") {
            body = archive?[String(path.dropFirst(7))]
        } else if type?.conforms(to: .image) == true || type?.conforms(to: .audiovisualContent) == true {
            body = try? Data(contentsOf: URL(filePath: path), options: .mappedIfSafe)
        }
        guard let body else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
        // No cache: an image changed on the disk shows up the next time it is read.
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": mime, "Content-Length": "\(body.count)", "Cache-Control": "no-store"])!)
        task.didReceive(body)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
