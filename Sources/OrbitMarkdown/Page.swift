import AppKit
import UniformTypeIdentifiers
import WebKit

/// An open file: its text, the reading view and, while editing, the source beside it.
@Observable final class Page: NSObject, Identifiable, WKNavigationDelegate, WKScriptMessageHandler {
    let id = UUID()
    /// Nil until a new file is saved for the first time.
    private(set) var url: URL?
    private(set) var text = ""
    private(set) var isDirty = false
    var isEditing = false { didSet { if isEditing != oldValue { editingChanged() } } }

    @ObservationIgnored let view: WKWebView
    @ObservationIgnored private(set) lazy var editor = makeEditor()
    @ObservationIgnored var onOpen: ((URL, String?) -> Void)?
    @ObservationIgnored private var saved = ""
    @ObservationIgnored private var encoding = String.Encoding.utf8
    @ObservationIgnored private var stamp: Date?
    @ObservationIgnored private var watcher: Timer?
    @ObservationIgnored private var pendingRender: Timer?
    @ObservationIgnored private var anchor: String?
    @ObservationIgnored private var isReady = false

    init(url: URL?, anchor: String? = nil) {
        (self.url, self.anchor) = (url, anchor)
        let setup = WKWebViewConfiguration()
        // Nothing in a downloaded file runs: only the app's page.js does, in a world of its own.
        setup.defaultWebpagePreferences.allowsContentJavaScript = false
        setup.setURLSchemeHandler(Files(), forURLScheme: Files.scheme)
        let script = (try? String(contentsOf: Files.resources.appending(path: "page.js"), encoding: .utf8)) ?? ""
        setup.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        view = WebView(frame: CGRect(x: 0, y: 0, width: 900, height: 700), configuration: setup)
        super.init()
        setup.userContentController.add(self, contentWorld: .defaultClient, name: "copy")
        view.navigationDelegate = self
        view.underPageBackgroundColor = .clear
        view.setValue(false, forKey: "drawsBackground")
        load()
        readDisk()
        watcher = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readDisk() }
        }
        watcher?.tolerance = 0.4
    }

    var name: String { url?.deletingPathExtension().lastPathComponent ?? "Untitled" }

    func close() {
        watcher?.invalidate()
        pendingRender?.invalidate()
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
        guard !isDirty, let date = diskDate, date != stamp, let source = diskText() else { return }
        stamp = date
        guard source != text || saved != text || source.isEmpty else { return }
        (text, saved) = (source, source)
        if isEditing { editor.source = source }
        render()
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
        } else if diskDate != stamp, let disk = diskText(), disk != saved, disk != text {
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
            try text.write(to: target, atomically: true, encoding: text.canBeConverted(to: encoding) ? encoding : .utf8)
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
        let editor = Editor()
        editor.source = text
        editor.onChange = { [weak self] source in
            guard let self else { return }
            (text, isDirty) = (source, source != saved)
            pendingRender?.invalidate()
            pendingRender = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.render(follows: true) }
            }
        }
        editor.onScroll = { [weak self] in self?.call("scrollToFraction(fraction)", ["fraction": $0]) }
        return editor
    }

    private func editingChanged() {
        guard isEditing else { return }
        if editor.source != text { editor.source = text }
        call("readFraction()") { [weak self] in
            if let fraction = $0 as? Double { self?.editor.scroll(to: fraction) }
        }
    }

    // MARK: Reading

    private func load() { view.load(URLRequest(url: Files.address(of: url ?? URL.homeDirectory.appending(path: "Untitled.md")))) }

    private func render(follows: Bool = false) {
        guard isReady else { return }
        let words = text.split(whereSeparator: \.isWhitespace).count { $0.contains(where: \.isLetter) }
        let minutes = max(1, Int((Double(words) / 220).rounded()))
        let length = "\(words.formatted()) \(words == 1 ? "word" : "words"), \(minutes) min read"
        call("render(html, length, anchor, follows)", ["html": Markdown.html(from: text), "length": length, "anchor": anchor ?? NSNull(), "follows": follows])
        anchor = nil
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
            if Reader.canOpen(file) {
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

    static func address(of file: URL) -> URL {
        var parts = URLComponents()
        (parts.scheme, parts.host, parts.path) = (scheme, "file", file.path)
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
        } else if type?.conforms(to: .image) == true || type?.conforms(to: .audiovisualContent) == true {
            body = try? Data(contentsOf: URL(filePath: path), options: .mappedIfSafe)
        } else if task.request.mainDocumentURL == url {
            (body, mime) = (Data(Self.shell.utf8), "text/html")
        }
        guard let body else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
        // No cache: an image changed on the disk shows up the next time it is read.
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": mime, "Content-Length": "\(body.count)", "Cache-Control": "no-store"])!)
        task.didReceive(body)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
