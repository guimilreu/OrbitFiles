import AppKit
import PDFKit
import SwiftUI

/// A PDF on the screen: where the reading is, its highlights and its notes.
@Observable final class Paper: NSObject {
    struct Entry: Identifiable { let id = UUID(); let title: String; let depth: Int; let page: Int }

    private(set) var fraction = 0.0
    private(set) var hasSelection = false
    private(set) var entries: [Entry] = []
    private(set) var starts: [Double] = []
    var showsContents = false
    var zoom = 1.0 { didSet { fit() } }

    @ObservationIgnored let view = PaperView()
    /// Tells the page that something changed, and how to undo it.
    @ObservationIgnored var onChange: ((Change) -> Void)?
    @ObservationIgnored private var found: [PDFSelection] = []
    @ObservationIgnored private var chosen = 0
    @ObservationIgnored private(set) var popover: NSPopover?

    override init() {
        super.init()
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top: 6, left: 0, bottom: 14, right: 0)
        view.pageShadowsEnabled = false
        view.backgroundColor = NSColor(Palette.canvas)
        view.onHit = { [weak self] in self?.showNote(of: $0) }
        view.onResize = { [weak self] in self?.fit() }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: view)
        center.addObserver(self, selector: #selector(unlocked), name: .PDFDocumentDidUnlock, object: nil)
    }

    func load(_ data: Data) throws {
        guard let document = PDFDocument(data: data) else { throw Unreadable(reason: "This PDF is damaged.") }
        // A file made again by another program stays at the same place.
        let place = view.document == nil ? nil : fraction
        popover?.close()
        view.document = document
        if let clip = view.documentView?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
        }
        fit()
        readContents()
        DispatchQueue.main.async { [self] in scroll(to: place ?? 0) }
    }

    var data: Data? { view.document?.dataRepresentation() }
    /// A PDF with a password would lose it when saved, and others don't allow marks.
    var canMark: Bool { view.document.map { !$0.isEncrypted && $0.allowsCommenting } ?? false }

    @objc private func unlocked(_ notification: Notification) {
        guard notification.object as? PDFDocument === view.document else { return }
        fit()
        readContents()
    }

    private func readContents() {
        guard let document = view.document, !document.isLocked else { return entries = [] }
        var found: [Entry] = []
        func add(_ parent: PDFOutline, depth: Int) {
            for index in 0..<parent.numberOfChildren where found.count < 2000 && depth < 8 {
                guard let child = parent.child(at: index) else { continue }
                if let page = child.destination?.page ?? (child.action as? PDFActionGoTo)?.destination.page, let title = child.label { found.append(Entry(title: title, depth: depth, page: document.index(for: page))) }
                add(child, depth: depth + 1)
            }
        }
        document.outlineRoot.map { add($0, depth: 0) }
        entries = found.isEmpty ? (0..<document.pageCount).map { Entry(title: "Page \($0 + 1)", depth: 0, page: $0) } : found
        let heights = (0..<document.pageCount).map { index in
            document.page(at: index).map { page in
                let box = page.bounds(for: .cropBox)
                return (page.rotation % 180 == 0 ? box.height : box.width) + 20
            } ?? 0
        }
        let total = max(1, heights.reduce(0, +)), visible = Double(view.bounds.height / max(0.1, view.scaleFactor))
        var top = 0.0
        starts = heights.map { height in
            defer { top += height }
            return min(1, top / max(1, total - visible))
        }
    }

    // MARK: Place

    private var clip: NSClipView? { view.documentView?.enclosingScrollView?.contentView }

    /// As wide as the window, up to a size that is still good to read.
    private func fit() {
        guard view.document != nil, view.bounds.width > 0 else { return }
        let place = fraction
        view.scaleFactor = min(view.scaleFactorForSizeToFit, 1.6) * zoom
        scroll(to: place)
    }

    @objc private func scrolled() {
        guard let clip, let document = clip.documentView else { return }
        let reach = document.frame.height - clip.bounds.height
        guard reach > 0 else { return fraction = 0 }
        let top = (clip.bounds.minY - document.frame.minY) / reach
        fraction = min(1, max(0, document.isFlipped ? top : 1 - top))
    }

    func scroll(to fraction: Double) {
        guard let clip, let document = clip.documentView else { return }
        let reach = max(0, document.frame.height - clip.bounds.height), top = document.isFlipped ? fraction : 1 - fraction
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: document.frame.minY + reach * top))
        clip.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    func go(to page: Int) {
        guard let target = view.document?.page(at: page) else { return }
        view.go(to: CGRect(x: 0, y: target.bounds(for: .cropBox).maxY, width: 1, height: 1), on: target)
        showsContents = false
    }

    // MARK: Search

    func find(_ query: String) -> [Int] {
        found = query.isEmpty ? [] : view.document?.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive]) ?? []
        chosen = 0
        return showFound()
    }

    func findNext(_ offset: Int) -> [Int] {
        if !found.isEmpty { chosen = (chosen + offset + found.count) % found.count }
        return showFound()
    }

    private func showFound() -> [Int] {
        for (index, selection) in found.enumerated() { selection.color = NSColor(index == chosen ? Palette.hot : Palette.heat[3]).withAlphaComponent(0.6) }
        view.highlightedSelections = found.isEmpty ? nil : found
        if found.indices.contains(chosen) { view.go(to: found[chosen]) }
        return [found.isEmpty ? 0 : chosen + 1, found.count]
    }

    // MARK: Marks

    @objc private func selectionChanged() { hasSelection = view.currentSelection?.string?.isEmpty == false }

    func highlight(withNote: Bool = false) {
        guard canMark, let selection = view.currentSelection else { return NSSound.beep() }
        let lines = selection.selectionsByLine()
        let marks = selection.pages.compactMap { page -> (PDFPage, PDFAnnotation)? in
            let boxes = lines.filter { $0.pages.contains(page) }.map { $0.bounds(for: page) }.filter { !$0.isEmpty }
            guard let first = boxes.first else { return nil }
            let bounds = boxes.dropFirst().reduce(first) { $0.union($1) }
            let mark = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
            mark.color = NSColor(Palette.heat[3])
            mark.quadrilateralPoints = boxes.flatMap { box in
                [(box.minX, box.maxY), (box.maxX, box.maxY), (box.minX, box.minY), (box.maxX, box.minY)].map { NSValue(point: CGPoint(x: $0.0 - bounds.minX, y: $0.1 - bounds.minY)) }
            }
            return (page, mark)
        }
        guard !marks.isEmpty else { return }
        onChange?(add(marks))
        view.clearSelection()
        if withNote, let last = marks.last { showNote(of: last.1) }
    }

    private func add(_ marks: [(PDFPage, PDFAnnotation)]) -> Change {
        for (page, mark) in marks { page.addAnnotation(mark) }
        return Change { self.remove(marks) }
    }

    private func remove(_ marks: [(PDFPage, PDFAnnotation)]) -> Change {
        popover?.close()
        for (page, mark) in marks { page.removeAnnotation(mark) }
        return Change { self.add(marks) }
    }

    private func write(_ note: String, on mark: PDFAnnotation) -> Change {
        let old = mark.contents ?? ""
        mark.contents = note.isEmpty ? nil : note
        return Change { self.write(old, on: mark) }
    }

    private func showNote(of mark: PDFAnnotation) {
        guard let page = mark.page else { return }
        popover?.close()
        let card = NoteCard(text: mark.contents ?? "", canEdit: canMark) { [weak self] note in
            guard let self, note != mark.contents ?? "" else { return }
            onChange?(write(note, on: mark))
        } remove: { [weak self] in
            guard let self else { return }
            onChange?(remove([(page, mark)]))
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: card)
        popover.show(relativeTo: view.convert(mark.bounds, from: page), of: view, preferredEdge: .maxY)
        self.popover = popover
    }
}

/// Something that can be undone. Running it gives the way back.
final class Change {
    let run: () -> Change
    init(_ run: @escaping () -> Change) { self.run = run }
}

final class PaperView: PDFView {
    var onHit: ((PDFAnnotation) -> Void)?
    var onResize: (() -> Void)?

    private var monitor: Any?
    /// The highlight under a press, and where the press began.
    private var press: (mark: PDFAnnotation, start: CGPoint)?

    /// The pages inside take the mouse for themselves, so clicks are noticed before they get there.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.pressed(event)
            return event
        }
    }

    private func pressed(_ event: NSEvent) {
        guard event.window === window, event.clickCount == 1, let content = window?.contentView,
              content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? .zero)?.isDescendant(of: self) == true else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let page = page(for: point, nearest: false), let mark = page.annotation(at: convert(point, to: page)), mark.type == "Highlight" else { return }
        // Dragging from a highlight selects text: only a click that stays in place opens the note.
        press = (mark, NSEvent.mouseLocation)
        RunLoop.main.add(Timer(timeInterval: 0.02, target: self, selector: #selector(checkPress), userInfo: nil, repeats: true), forMode: .common)
    }

    @objc private func checkPress(_ timer: Timer) {
        guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
        timer.invalidate()
        guard let press else { return }
        self.press = nil
        let end = NSEvent.mouseLocation
        if hypot(end.x - press.start.x, end.y - press.start.y) < 4 { onHit?(press.mark) }
    }

    override func setFrameSize(_ size: NSSize) {
        let old = frame.width
        super.setFrameSize(size)
        if old != size.width { onResize?() }
    }

    /// Files dropped on the window belong to the app.
    override func registerForDraggedTypes(_ types: [NSPasteboard.PasteboardType]) {}
}

private struct NoteCard: View {
    @State var text: String
    let canEdit: Bool
    let save: (String) -> Void
    let remove: () -> Void
    @State private var isRemoved = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Write a note", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(3...10)
                .focused($isFocused)
                .disabled(!canEdit)
            if canEdit {
                Button("Remove highlight") { isRemoved = true; remove() }.buttonStyle(Pill())
            }
        }
        .padding(16)
        .frame(width: 270, alignment: .leading)
        .onAppear { isFocused = true }
        .onDisappear { if !isRemoved { save(text) } }
    }
}

/// The PDF with the strip of dots, like the one in page.js.
struct PaperScreen: View {
    let paper: Paper

    var body: some View {
        Host(view: paper.view, takesFocus: true)
            .background(Palette.canvas)
            .clipShape(.rect(cornerRadius: 32, style: .continuous))
            .padding(.init(top: 4, leading: 14, bottom: 14, trailing: 64))
            .overlay(alignment: .trailing) { Edge(paper: paper).padding(.init(top: 4, leading: 0, bottom: 14, trailing: 14)) }
            .overlay(alignment: .topTrailing) {
                if paper.showsContents { contents.transition(.scale(scale: 0.8, anchor: .topTrailing).combined(with: .opacity)) }
            }
            .animation(.liquid, value: paper.showsContents)
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Contents").font(.wide(22, .heavy)).padding(.horizontal, 16)
            Text("\(paper.starts.count) \(paper.starts.count == 1 ? "page" : "pages")").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.6)).padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 14)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(paper.entries) { entry in
                        Button { paper.go(to: entry.page) } label: { Text(entry.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
                            .buttonStyle(Row())
                            .padding(.leading, CGFloat(min(entry.depth, 4)) * 16)
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(.init(top: 26, leading: 14, bottom: 14, trailing: 14))
        .frame(width: 350)
        .frame(maxHeight: 560)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white)
        .background(Palette.panel, in: .rect(cornerRadius: 36, style: .continuous))
        .background(Palette.back, in: .rect(cornerRadius: 44, style: .continuous).inset(by: -8))
        .padding(.top, 4)
        .padding(.trailing, 14)
    }

    private struct Row: ButtonStyle {
        @State private var isHovered = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(.white.opacity(isHovered ? 0.11 : 0), in: .capsule)
                .contentShape(.capsule)
                .onHover { isHovered = $0 }
        }
    }
}

private struct Edge: View {
    let paper: Paper
    @State private var finger: Double?
    private let pad = 22.0

    var body: some View {
        GeometryReader { box in
            let height = box.size.height, span = height - pad * 2
            Canvas { context, size in draw(&context, size: size, span: span) }
                .background(Palette.panel, in: .capsule)
                .contentShape(.capsule)
                .overlay(alignment: .topTrailing) {
                    if let finger {
                        Text(label(at: (finger - pad) / span))
                            .font(.wide(14, .heavy))
                            .lineLimit(1)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .frame(height: 44)
                            .background(Palette.panel, in: .capsule)
                            .frame(width: 340, alignment: .trailing)
                            .offset(x: -32, y: min(height - 44, max(0, finger - 22)))
                            .allowsHitTesting(false)
                            .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
                    }
                }
                .onContinuousHover { phase in
                    withAnimation(.liquid) { if case .active(let point) = phase { finger = point.y } else { finger = nil } }
                }
                .gesture(DragGesture(minimumDistance: 0).onChanged { finger = $0.location.y; paper.scroll(to: min(1, max(0, ($0.location.y - pad) / span))) })
        }
        .frame(width: 40)
        .accessibilityHidden(true)
    }

    private func label(at fraction: Double) -> String {
        let page = max(0, (paper.starts.firstIndex { $0 > fraction + 0.001 } ?? paper.starts.count) - 1)
        guard let entry = paper.entries.last(where: { $0.page <= page }), !entry.title.hasPrefix("Page ") else { return "Page \(page + 1)" }
        return "\(page + 1)  \(entry.title)"
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, span: Double) {
        let rows = max(1, Int(span / 13)), gap = span / Double(rows), at = pad + paper.fraction * span
        func near(_ y: Double, _ center: Double, _ spread: Double) -> Double { exp(-(y - center) * (y - center) / (2 * spread * spread)) }
        // With too many pages, a mark for each would be a wall.
        let marks = paper.starts.count <= rows / 2 ? Set(paper.starts.map { Int(($0 * span / gap).rounded()) }) : []
        for row in 0...rows {
            let y = pad + Double(row) * gap, isRead = y <= at
            let heat = max(near(y, at, 24), finger.map { near(y, $0, 16) * 0.7 } ?? 0)
            if marks.contains(row), heat < 0.5 {
                context.fill(Path(roundedRect: CGRect(x: size.width / 2 - 9, y: y - 2, width: 18, height: 4), cornerRadius: 2), with: .color(isRead ? Palette.read : .white))
                continue
            }
            let radius = heat > 0.12 ? 2 + heat * 4 : isRead ? 2 : 1.4
            let color = heat > 0.12 ? Palette.heat[min(4, Int(heat * 5))] : isRead ? Palette.read : .white.opacity(0.35)
            for x in [size.width / 2 - 6.5, size.width / 2 + 6.5] { context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(color)) }
        }
    }
}
