import AppKit
import UniformTypeIdentifiers

/// The open files, and what the person chose for reading them.
@Observable final class Reader {
    enum Look: String, CaseIterable { case system, light, dark }

    private(set) var pages: [Page] = []
    private(set) var current: Page?
    private(set) var recents: [URL] = []
    var look: Look { didSet { store.set(look.rawValue, forKey: "look"); applyLook() } }
    var zoom: Double { didSet { store.set(zoom, forKey: "zoom"); pages.forEach { $0.view.pageZoom = zoom } } }

    private(set) var isFinding = false
    var query = "" { didSet { if query != oldValue { find() } } }
    private(set) var matches = (index: 0, count: 0)

    private let store = UserDefaults.standard
    static let markdown = UTType("net.daringfireball.markdown") ?? .plainText

    init() {
        look = store.string(forKey: "look").flatMap(Look.init) ?? .system
        zoom = store.object(forKey: "zoom") as? Double ?? 1
        loadRecents()
        applyLook()
    }

    static func canOpen(_ url: URL) -> Bool { ["md", "markdown", "mdown", "mkd", "txt"].contains(url.pathExtension.lowercased()) }

    // MARK: Files

    func open(_ url: URL, at anchor: String? = nil) {
        let url = url.standardizedFileURL.resolvingSymlinksInPath()
        if let page = pages.first(where: { $0.url == url }) {
            select(page)
            if let anchor { page.jump(to: anchor) }
            return
        }
        guard Self.canOpen(url), FileManager.default.isReadableFile(atPath: url.path) else { return NSSound.beep() }
        add(Page(url: url, anchor: anchor))
        remember(url)
    }

    func create() {
        let page = Page(url: nil)
        page.isEditing = true
        add(page)
    }

    private func add(_ page: Page) {
        page.view.pageZoom = zoom
        page.onOpen = { [weak self] in self?.open($0, at: $1) }
        pages.append(page)
        select(page)
    }

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.markdown, .plainText]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { panel.urls.forEach { open($0) } }
    }

    func select(_ page: Page) {
        if page !== current { endFind() }
        current = page
    }

    @discardableResult func save(_ page: Page) -> Bool {
        guard page.save() else { return false }
        if let url = page.url { remember(url) }
        return true
    }

    /// Returns false when the person wants to stay.
    func canLeave(_ page: Page) -> Bool {
        guard page.isDirty else { return true }
        select(page)
        let alert = NSAlert()
        alert.messageText = "Save your changes to “\(page.name)”?"
        alert.informativeText = "If you don't save, they are lost."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save").hasDestructiveAction = true
        return switch alert.runModal() {
        case .alertFirstButtonReturn: save(page)
        case .alertThirdButtonReturn: true
        default: false
        }
    }

    func close(_ page: Page) {
        guard canLeave(page), let index = pages.firstIndex(where: { $0 === page }) else { return }
        pages.remove(at: index)
        page.close()
        if current === page {
            endFind()
            current = pages.isEmpty ? nil : pages[min(index, pages.count - 1)]
        }
    }

    func step(_ offset: Int) {
        guard let index = pages.firstIndex(where: { $0 === current }) else { return }
        select(pages[(index + offset + pages.count) % pages.count])
    }

    /// Two files with the same name bring their folder along.
    func name(of page: Page) -> String {
        guard let url = page.url, pages.contains(where: { $0 !== page && $0.url?.lastPathComponent == url.lastPathComponent }) else { return page.name }
        return url.deletingLastPathComponent().lastPathComponent + "/" + page.name
    }

    private func remember(_ url: URL) {
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        loadRecents()
    }

    private func loadRecents() {
        recents = NSDocumentController.shared.recentDocumentURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Looks

    private func applyLook() {
        NSApplication.shared.appearance = switch look {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    func resize(_ factor: Double) { zoom = min(2.5, max(0.6, zoom * factor)) }

    // MARK: Search

    func beginFind() {
        guard current != nil else { return }
        isFinding = true
    }

    func endFind() {
        isFinding = false
        query = ""
    }

    private func find() { current?.call("find(query)", ["query": query]) { [weak self] in self?.show($0) } }

    func findNext(_ offset: Int) { current?.call("findNext(offset)", ["offset": offset]) { [weak self] in self?.show($0) } }

    private func show(_ result: Any?) {
        guard let numbers = result as? [Int], numbers.count == 2 else { return }
        matches = (numbers[0], numbers[1])
    }
}
