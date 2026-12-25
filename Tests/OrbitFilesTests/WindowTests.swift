import AppKit
import PDFKit
import Testing
import WebKit
@testable import OrbitFiles

/// The whole app, with the real page in WebKit.
@Suite(.serialized) struct WindowTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let app: AppDelegate = {
        Files.resources = root.appending(path: "Resources/Page")
        NSApplication.shared.setActivationPolicy(.regular)
        let app = AppDelegate()
        app.applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
        app.window.setFrameAutosaveName("")
        app.window.setContentSize(CGSize(width: 1120, height: 800))
        app.window.orderFrontRegardless()
        return app
    }()
    private var reader: Reader { Self.app.reader }

    private func ask(_ page: Page, _ code: String) async -> Any? {
        await withCheckedContinuation { done in
            nonisolated(unsafe) var answer: Any?
            page.view.callAsyncJavaScript("return " + code, arguments: [:], in: nil, in: .defaultClient) { result in
                answer = try? result.get()
                done.resume(returning: answer)
            }
        }
    }

    private func wait(_ page: Page, until code: String) async throws {
        for _ in 0..<100 {
            if await ask(page, code) as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("never true: \(code)")
    }

    private func open(_ text: String, name: String = "test.md") throws -> Page {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: name)
        try text.write(to: file, atomically: true, encoding: .utf8)
        reader.open(file)
        return try #require(reader.current)
    }

    @Test func nothingInTheFileRuns() async throws {
        let page = try open("""
            # Safe

            <style>h1 { display: none }</style>
            <img src="missing.png" onerror="document.title = 'ran'">
            <script>document.title = 'ran'</script>
            <iframe src="https://example.com"></iframe>
            """)
        defer { reader.close(page) }
        try await wait(page, until: "!!document.querySelector('article h1')")
        try await Task.sleep(for: .milliseconds(400))
        #expect(await ask(page, "document.title") as? String == "")
        #expect(await ask(page, "getComputedStyle(document.querySelector('h1')).display") as? String == "block")
    }

    @Test func aSavedFileShowsAtOnce() async throws {
        let page = try open("# One")
        defer { reader.close(page) }
        try await wait(page, until: "document.querySelector('h1')?.textContent === 'One'")
        try "# Two".write(to: #require(page.url), atomically: true, encoding: .utf8)
        try await wait(page, until: "document.querySelector('h1')?.textContent === 'Two'")
    }

    @Test func editingShowsAndSaves() async throws {
        let page = try open("# One\n\n- a")
        defer { reader.close(page) }
        try await wait(page, until: "!!document.querySelector('article li')")
        page.isEditing = true
        let input = page.editor.input
        input.setSelectedRange(NSRange(location: (input.string as NSString).length, length: 0))
        input.insertNewline(nil)
        input.insertText("b", replacementRange: input.selectedRange())
        #expect(page.text == "# One\n\n- a\n- b")
        #expect(page.isDirty)
        try await wait(page, until: "document.querySelectorAll('article li').length === 2")
        // Nothing reaches the disk before saving.
        let url = try #require(page.url)
        #expect(try String(contentsOf: url, encoding: .utf8) == "# One\n\n- a")
        #expect(reader.save(page))
        #expect(!page.isDirty)
        #expect(try String(contentsOf: url, encoding: .utf8) == "# One\n\n- a\n- b")
    }

    @Test func anotherAppNeverErasesWhatWasTyped() async throws {
        let page = try open("one")
        try await wait(page, until: "!!document.querySelector('article p')")
        page.isEditing = true
        page.editor.input.insertText("mine ", replacementRange: NSRange(location: 0, length: 0))
        try "theirs".write(to: #require(page.url), atomically: true, encoding: .utf8)
        try await Task.sleep(for: .seconds(2))
        #expect(page.text == "mine one")
        #expect(page.isDirty)
        page.editor.input.insertText("theirs", replacementRange: NSRange(location: 0, length: 8))
        #expect(reader.save(page))
        reader.close(page)
    }

    @Test func onlyWhatChangedIsDrawnAgain() async throws {
        let page = try open("# A\n\nfirst\n\nsecond\n\nthird")
        defer { reader.close(page) }
        try await wait(page, until: "document.querySelectorAll('article p').length === 3")
        _ = await ask(page, "document.querySelectorAll('article p').forEach((p) => p.dataset.kept = 'yes')")
        try "# A\n\nfirst\n\nnew **text**\n\nmore\n\nthird".write(to: #require(page.url), atomically: true, encoding: .utf8)
        try await wait(page, until: "document.querySelectorAll('article p').length === 4")
        #expect(await ask(page, "[...document.querySelectorAll('article p')].map((p) => p.textContent + (p.dataset.kept ?? '')).join()") as? String == "firstyes,new text,more,thirdyes")
    }

    @Test func searchCrossesStyles() async throws {
        let page = try open("One **two** three\n\nTWO three")
        defer { reader.close(page) }
        try await wait(page, until: "!!document.querySelector('article strong')")
        reader.beginFind()
        reader.query = "two three"
        for _ in 0..<50 where reader.matches.count == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(reader.matches == (1, 2))
        reader.findNext(1)
        for _ in 0..<50 where reader.matches.index == 1 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(reader.matches == (2, 2))
    }

    /// The empty toolbar of the window sits over the pills and must not take their clicks.
    @Test func theTopBarGetsTheClicks() async throws {
        let page = try open("# Clicks")
        defer { reader.close(page) }
        try await Task.sleep(for: .milliseconds(600))
        let window = try #require(Self.app.window), before = reader.look
        defer { reader.look = before }
        reader.look = .light
        try await Task.sleep(for: .milliseconds(300))
        let point = CGPoint(x: window.frame.width - 30, y: window.frame.height - 28)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(reader.look == .dark)
    }

    @Test func cellsAreEditedUndoneAndSaved() async throws {
        let page = try open("name,total\nB,2\nA,10\n", name: "t.csv")
        defer { reader.close(page) }
        try await wait(page, until: "document.querySelectorAll('.row').length === 2")
        // Sorting is only for the eyes: the file keeps its order.
        _ = await ask(page, "document.querySelectorAll('.head button')[0].click()")
        #expect(await ask(page, "document.querySelector('.row span:nth-child(2)').textContent") as? String == "A")
        _ = await ask(page, "(choose(0, 1), writeCell('1,5'), grid.input.blur())")
        for _ in 0..<50 where !page.isDirty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(page.text == "name,total\nB,2\nA,\"1,5\"\n")
        #expect(page.undo())
        #expect(page.text == "name,total\nB,2\nA,10\n" && !page.isDirty)
        #expect(page.redo())
        #expect(reader.save(page))
        #expect(try String(contentsOf: #require(page.url), encoding: .utf8) == "name,total\nB,2\nA,\"1,5\"\n")
    }

    @Test func longTablesOnlyDrawWhatIsSeen() async throws {
        let page = try open("n\n" + (0..<50_000).map { "v\($0)" }.joined(separator: "\n"), name: "long.csv")
        defer { reader.close(page) }
        try await wait(page, until: "document.querySelectorAll('.row').length > 5")
        #expect(await ask(page, "document.querySelectorAll('.row').length < 80") as? Bool == true)
        #expect(await ask(page, "(choose(49999, 0), cellAt(grid.at).textContent)") as? String == "v49999")
        #expect(await ask(page, "find('v4999')") as? [Int] == [11, 50_000])
    }

    @Test func jsonKeepsNumbersAndShowsMistakes() async throws {
        let page = try open(#"{"id": 12345678901234567890, "deep": [{"a": {"b": "needle"}}]}"#, name: "t.json")
        defer { reader.close(page) }
        try await wait(page, until: "!!document.querySelector('.tree')")
        #expect(await ask(page, "document.querySelector('.tree .n').textContent") as? String == "12345678901234567890")
        #expect(await ask(page, "find('needle')") as? [Int] == [1, 1])
        try "{\n\"a\": 1,\n}".write(to: #require(page.url), atomically: true, encoding: .utf8)
        try await wait(page, until: "document.querySelector('.alert')?.textContent.includes('line 3') === true")
    }

    @Test func pdfMarksAreSaved() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        text.string = "The tide moves the coast"
        try text.dataWithPDF(inside: text.bounds).write(to: file)
        reader.open(file)
        let page = try #require(reader.current), paper = try #require(page.paper)
        defer { reader.close(page) }
        #expect(paper.find("tide") == [1, 1])
        paper.view.setCurrentSelection(paper.view.document?.findString("tide moves", withOptions: []).first, animate: false)
        paper.highlight()
        #expect(page.isDirty)
        #expect(page.undo() && page.redo())
        #expect(reader.save(page))
        let marks = PDFDocument(url: file)?.page(at: 0)?.annotations ?? []
        #expect(marks.count == 1 && marks[0].type == "Highlight" && marks[0].bounds.width > 20)
    }

    @Test func aDoubleClickWritesInACell() async throws {
        let page = try open("name,total\nB,2\nA,10\n", name: "click.csv")
        defer { reader.close(page) }
        try await wait(page, until: "document.querySelectorAll('.row').length === 2")
        _ = await ask(page, "['mousedown', 'dblclick'].forEach((type) => document.querySelector('.row span:nth-child(2)').dispatchEvent(new MouseEvent(type, { bubbles: true })))")
        try await wait(page, until: "document.activeElement.tagName === 'TEXTAREA'")
    }

    /// A click stops the loop that is running, and the one outside belongs to the tests: this waits in a loop of its own.
    private func spin(until isDone: () -> Bool) {
        for _ in 0..<40 where !isDone() { RunLoop.main.run(mode: .default, before: .now + 0.05) }
    }

    @Test func aClickOnAHighlightOpensItsNote() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        text.string = "The tide moves the coast"
        try text.dataWithPDF(inside: text.bounds).write(to: file)
        reader.open(file)
        let page = try #require(reader.current), paper = try #require(page.paper)
        try await Task.sleep(for: .milliseconds(500))
        paper.view.setCurrentSelection(paper.view.document?.findString("tide moves", withOptions: []).first, animate: false)
        paper.highlight()
        let sheet = try #require(paper.view.document?.page(at: 0)), mark = try #require(sheet.annotations.first)
        let box = paper.view.convert(mark.bounds, from: sheet)
        let window = try #require(paper.view.window), place = paper.view.convert(CGPoint(x: box.midX, y: box.midY), to: nil)
        let events = try [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { type in
            try #require(NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        NSApplication.shared.postEvent(events[1], atStart: false)
        NSApplication.shared.sendEvent(events[0])
        NSApplication.shared.sendEvent(events[1])
        spin { paper.popover != nil }
        #expect(paper.popover != nil)
        paper.popover?.close()
        #expect(reader.save(page))
        reader.close(page)
    }
}
