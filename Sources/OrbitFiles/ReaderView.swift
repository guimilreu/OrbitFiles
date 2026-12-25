import SwiftUI
import WebKit

struct ReaderView: View {
    let reader: Reader
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            Bar(reader: reader).frame(height: 56)
            if let page = reader.current {
                HStack(spacing: 0) {
                    if let failure = page.failure {
                        Text(failure).font(.wide(20, .heavy)).foregroundStyle(Palette.soft).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let paper = page.paper {
                        PaperScreen(paper: paper)
                    } else if page.isEditing {
                        Host(view: page.editor, takesFocus: true)
                            .background(Palette.mist)
                            .clipShape(.rect(cornerRadius: 32, style: .continuous))
                            .padding([.leading, .bottom], 14)
                            .padding(.trailing, page.kind.showsPageBesideSource ? 0 : 14)
                            .padding(.top, 4)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    if page.paper == nil, !page.isEditing || page.kind.showsPageBesideSource { Host(view: page.view, takesFocus: !page.isEditing) }
                }
                .animation(.liquid, value: page.isEditing)
            } else {
                Welcome(reader: reader, isTargeted: isTargeted)
            }
        }
        .overlay {
            if isTargeted, reader.current != nil {
                RoundedRectangle(cornerRadius: 26).strokeBorder(Palette.hot, lineWidth: 5).padding(8).allowsHitTesting(false)
            }
        }
        .background(Palette.back)
        .foregroundStyle(Palette.ink)
        .ignoresSafeArea()
        .frame(minWidth: 620, minHeight: 460)
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach { reader.open($0) }
            return !urls.isEmpty
        } isTargeted: { isTargeted = $0 }
        .animation(.liquid, value: isTargeted)
    }
}

/// Swaps the view without making it again: each one keeps its scroll position.
struct Host: NSViewRepresentable {
    let view: NSView
    let takesFocus: Bool

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ host: NSView, context: Context) {
        guard view.superview !== host else { return }
        host.subviews.forEach { $0.removeFromSuperview() }
        view.frame = host.bounds
        view.autoresizingMask = [.width, .height]
        host.addSubview(view)
        guard takesFocus else { return }
        // The window only accepts the focus once the view is in it.
        DispatchQueue.main.async { view.window?.makeFirstResponder((view as? Editor)?.input ?? view) }
    }
}

/// Open files in the middle, tools on the right.
private struct Bar: View {
    let reader: Reader
    @Namespace private var mark
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 76, height: 1)
            tabs.frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                if let page = reader.current {
                    if page.isDirty {
                        Button("Save") { reader.save(page) }.buttonStyle(Pill(tone: .hot)).transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                    if let paper = page.paper, paper.canMark {
                        Group {
                            tool("highlighter", "Highlight the selected text") { paper.highlight() }
                            tool("note.text.badge.plus", "Write a note on the selected text") { paper.highlight(withNote: true) }
                        }
                        .disabled(!paper.hasSelection)
                        .opacity(paper.hasSelection ? 1 : 0.45)
                    }
                    if page.kind.hasSource { tool(page.isEditing ? "eye.fill" : "pencil", page.isEditing ? "Read" : "Edit the source") { page.isEditing.toggle() } }
                    if reader.isFinding { FindField(reader: reader).transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity)) } else {
                        tool("magnifyingglass", "Find") { reader.beginFind() }
                    }
                    tool("list.bullet", "Contents") { page.toggleContents() }
                }
                tool(scheme == .dark ? "sun.max.fill" : "moon.fill", "Switch light and dark") { reader.look = scheme == .dark ? .light : .dark }
            }
        }
        .padding(.horizontal, 12)
        .animation(.liquid, value: reader.isFinding)
        .animation(.liquid, value: reader.current?.id)
        .animation(.liquid, value: reader.current?.isDirty)
        .animation(.liquid, value: reader.pages.count)
    }

    private func tool(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(Pill(isRound: true))
            .help(name)
            .accessibilityLabel(name)
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            files
            if !reader.pages.isEmpty { tool("plus", "Open file") { reader.openPanel() } }
        }
    }

    private var files: some View {
        ViewThatFits(in: .horizontal) {
            row
            ScrollViewReader { scroll in
                ScrollView(.horizontal) { row }
                    .scrollIndicators(.never)
                    .clipShape(.capsule)
                    .onChange(of: reader.current?.id, initial: true) { _, id in DispatchQueue.main.async { withAnimation(.liquid) { scroll.scrollTo(id, anchor: .center) } } }
            }
        }
    }

    private var row: some View {
        HStack(spacing: 6) {
            ForEach(reader.pages) { page in
                Tab(name: reader.name(of: page), kind: page.kind, path: page.url?.path ?? "Not saved yet", isDirty: page.isDirty, isOn: page === reader.current, mark: mark, select: { reader.select(page) }, close: { reader.close(page) })
                    .id(page.id)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
    }
}

private struct Tab: View {
    let name: String, kind: Kind, path: String
    let isDirty: Bool, isOn: Bool
    let mark: Namespace.ID
    let select: () -> Void, close: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: select) {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol).font(.system(size: 12, weight: .heavy)).foregroundStyle(isOn ? kind.color : Palette.soft)
                Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 190).fixedSize()
            }
            .padding(.leading, 15)
            .padding(.trailing, 34)
            .frame(height: 36)
            .foregroundStyle(isOn ? Palette.onInk : Palette.ink)
            .background {
                Capsule().fill(isHovered ? Palette.mistHover : Palette.mist)
                if isOn { Capsule().fill(Palette.ink).matchedGeometryEffect(id: "mark", in: mark) }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            Button(action: close) {
                Group {
                    if isDirty, !isHovered { Circle().fill(Palette.hot).frame(width: 9, height: 9) } else { Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)) }
                }
                .frame(width: 22, height: 22)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(isOn ? Palette.onInk : Palette.ink)
            .opacity(isHovered || isDirty ? 1 : 0.4)
            .padding(.trailing, 8)
            .accessibilityLabel("Close \(name)")
        }
        .onHover { isHovered = $0 }
        .help(path)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct FindField: View {
    @Bindable var reader: Reader
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold))
            TextField("Find in text", text: $reader.query)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .focused($isFocused)
                .onSubmit { reader.findNext(1); isFocused = true }
                .onExitCommand { reader.endFind() }
            if !reader.query.isEmpty {
                Text("\(reader.matches.index)/\(reader.matches.count)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.soft)
            }
            Button { reader.endFind() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)).frame(width: 22, height: 22).contentShape(.circle) }
                .buttonStyle(.plain)
                .accessibilityLabel("Close search")
        }
        .padding(.leading, 13)
        .padding(.trailing, 7)
        .frame(width: 230, height: 36)
        .background(Palette.mist, in: .capsule)
        .onAppear { isFocused = true }
    }
}
