import AppKit
import SwiftUI
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    let reader = Reader()
    private(set) var window: NSWindow!
    private let recentMenu = NSMenu()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        buildMenu()
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1120, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: ReaderView(reader: reader))
        window.title = "OrbitMarkdown"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // The empty toolbar only moves the window buttons down to the middle of the pills.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.backgroundColor = NSColor(Palette.back)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("reader")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach { reader.open($0) }
        window.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        reader.pages.allSatisfy(reader.canLeave) ? .terminateNow : .terminateCancel
    }

    /// Closing the window is quitting, which asks about unsaved files once.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApplication.shared.terminate(nil)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // In full screen the empty toolbar would become a strip over the text.
    func windowWillEnterFullScreen(_ notification: Notification) { window.toolbar = nil }
    func windowDidExitFullScreen(_ notification: Notification) { window.toolbar = NSToolbar() }

    // MARK: Menu

    private func buildMenu() {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem(), menu = NSMenu(title: title)
            menu.items = items
            item.submenu = menu
            main.addItem(item)
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ flags: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            (item.keyEquivalentModifierMask, item.tag) = (flags, tag)
            return item
        }
        menu("OrbitMarkdown", [
            item("About OrbitMarkdown", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Open all Markdown files with this app", #selector(becomeDefault)),
            .separator(),
            item("Hide OrbitMarkdown", #selector(NSApplication.hide(_:)), "h"),
            item("Quit OrbitMarkdown", #selector(NSApplication.terminate(_:)), "q")
        ])
        let recent = item("Open Recent", nil)
        recentMenu.delegate = self
        recent.submenu = recentMenu
        menu("File", [
            item("New", #selector(newFile), "n"),
            item("Open…", #selector(openFile), "o"),
            recent,
            .separator(),
            item("Show in Finder", #selector(reveal), "r", [.command, .shift]),
            item("Print…", #selector(printPage), "p"),
            .separator(),
            item("Close", #selector(closePage), "w"),
            item("Save", #selector(savePage), "s")
        ])
        menu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item("Find", #selector(beginFind), "f"),
            item("Find Next", #selector(findNext), "g"),
            item("Find Previous", #selector(findPrevious), "g", [.command, .shift])
        ])
        menu("Format", [
            item("Bold", #selector(SourceView.makeBold), "b"),
            item("Italic", #selector(SourceView.makeItalic), "i"),
            item("Code", #selector(SourceView.makeCode), "j"),
            item("Link", #selector(SourceView.makeLink), "k")
        ])
        menu("View", [
            item("Edit Source", #selector(toggleEditing), "e"),
            item("Contents", #selector(toggleContents), "l"),
            .separator(),
            item("Larger Text", #selector(zoomIn), "+"),
            item("Smaller Text", #selector(zoomOut), "-"),
            item("Actual Size", #selector(zoomReset), "0"),
            .separator(),
            item("Same as macOS", #selector(setLook), tag: 0),
            item("Light", #selector(setLook), tag: 1),
            item("Dark", #selector(setLook), tag: 2),
            .separator(),
            item("Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
        ])
        menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            .separator(),
            item("Next File", #selector(nextPage), "\t", .control),
            item("Previous File", #selector(previousPage), "\u{19}", [.control, .shift])
        ])
        NSApplication.shared.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items = reader.recents.map { url in
            let item = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecent), keyEquivalent: "")
            (item.representedObject, item.toolTip) = (url, url.path)
            return item
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(setLook):
            item.state = Reader.Look.allCases[item.tag] == reader.look ? .on : .off
            return true
        case #selector(toggleEditing):
            item.state = reader.current?.isEditing == true ? .on : .off
            return reader.current != nil
        case #selector(savePage): return reader.current.map { $0.isDirty || $0.url == nil } ?? false
        case #selector(reveal): return reader.current?.url != nil
        case #selector(printPage), #selector(beginFind), #selector(toggleContents), #selector(nextPage), #selector(previousPage): return reader.current != nil
        case #selector(findNext), #selector(findPrevious): return reader.isFinding
        default: return true
        }
    }

    @objc private func becomeDefault() {
        Task {
            do { try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: Reader.markdown) } catch { NSSound.beep() }
        }
    }
    @objc private func newFile() { reader.create() }
    @objc private func savePage() { if let page = reader.current { reader.save(page) } }
    @objc private func toggleEditing() { reader.current?.isEditing.toggle() }
    @objc private func openFile() { reader.openPanel() }
    @objc private func openRecent(_ item: NSMenuItem) { if let url = item.representedObject as? URL { reader.open(url) } }
    @objc private func reveal() { if let url = reader.current?.url { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    @objc private func closePage() { if let page = reader.current { reader.close(page) } else { window.performClose(nil) } }
    @objc private func beginFind() { reader.beginFind() }
    @objc private func findNext() { reader.findNext(1) }
    @objc private func findPrevious() { reader.findNext(-1) }
    @objc private func toggleContents() { reader.current?.call("toggleContents()") }
    @objc private func zoomIn() { reader.resize(1.1) }
    @objc private func zoomOut() { reader.resize(1 / 1.1) }
    @objc private func zoomReset() { reader.zoom = 1 }
    @objc private func setLook(_ item: NSMenuItem) { reader.look = Reader.Look.allCases[item.tag] }
    @objc private func nextPage() { reader.step(1) }
    @objc private func previousPage() { reader.step(-1) }

    @objc private func printPage() {
        guard let page = reader.current else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (42, 42, 42, 42)
        let operation = page.view.printOperation(with: info)
        operation.jobTitle = reader.name(of: page)
        // Without a size, WebKit prints blank pages.
        operation.view?.frame = CGRect(origin: .zero, size: info.paperSize)
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
}
