import AppKit
import SwiftUI

/// The source of a file, with its marks in color.
final class Editor: NSScrollView, NSTextViewDelegate {
    var onChange: ((String) -> Void)?
    var onScroll: ((Double) -> Void)?
    let input = SourceView(frame: CGRect(x: 0, y: 0, width: 500, height: 700))

    private let rules: [Rule]

    init(kind: Kind, language: String) {
        rules = kind == .markdown ? Self.markdown : Self.code(language)
        input.helpsWithMarkdown = kind == .markdown
        super.init(frame: CGRect(x: 0, y: 0, width: 500, height: 700))
        drawsBackground = false
        hasVerticalScroller = true
        scrollerStyle = .overlay
        automaticallyAdjustsContentInsets = false
        contentInsets = NSEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
        input.delegate = self
        input.isRichText = false
        input.allowsUndo = true
        input.drawsBackground = false
        input.textContainerInset = CGSize(width: 22, height: 16)
        input.autoresizingMask = .width
        input.isVerticallyResizable = true
        input.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        input.insertionPointColor = NSColor(Palette.hot)
        input.selectedTextAttributes = [.backgroundColor: NSColor(Palette.hot).withAlphaComponent(0.35)]
        // Curly quotes and long dashes would change what the file means.
        input.isAutomaticQuoteSubstitutionEnabled = false
        input.isAutomaticDashSubstitutionEnabled = false
        input.isAutomaticTextReplacementEnabled = false
        input.isAutomaticSpellingCorrectionEnabled = false
        input.typingAttributes = Self.base
        documentView = input
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: contentView)
    }

    required init?(coder: NSCoder) { nil }

    var source: String {
        get { input.string }
        set {
            let selection = input.selectedRange()
            input.string = newValue
            input.undoManager?.removeAllActions(withTarget: input)
            input.setSelectedRange(NSRange(location: min(selection.location, (newValue as NSString).length), length: 0))
            paint()
        }
    }

    func textDidChange(_ notification: Notification) {
        paint()
        onChange?(input.string)
    }

    // MARK: Scrolling

    private var reach: Double { max(0, input.frame.height + contentInsets.top + contentInsets.bottom - contentView.bounds.height) }

    func scroll(to fraction: Double) {
        input.layoutSubtreeIfNeeded()
        contentView.scroll(to: CGPoint(x: 0, y: reach * fraction - contentInsets.top))
        reflectScrolledClipView(contentView)
    }

    /// Only a hand on the trackpad moves the page: while typing, the page goes to what changed.
    @objc private func scrolled() {
        guard NSApplication.shared.currentEvent?.type == .scrollWheel, reach > 0 else { return }
        onScroll?(min(1, max(0, (contentView.bounds.minY + contentInsets.top) / reach)))
    }

    // MARK: Color

    private static let font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
    private static let bold = NSFont.monospacedSystemFont(ofSize: 14, weight: .bold)
    private static let base: [NSAttributedString.Key: Any] = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 6
        return [.font: font, .foregroundColor: NSColor(Palette.text), .paragraphStyle: paragraph]
    }()
    private static let ink: [NSAttributedString.Key: Any] = [.font: bold, .foregroundColor: NSColor(Palette.ink)]
    private static let mark: [NSAttributedString.Key: Any] = [.font: bold, .foregroundColor: NSColor(Palette.mark)]
    private static let code: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(Palette.code)]
    private static let soft: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(Palette.soft)]

    private typealias Rule = (NSRegularExpression, [[NSAttributedString.Key: Any]])
    private static func rule(_ pattern: String, _ styles: [NSAttributedString.Key: Any]...) -> Rule {
        (try! NSRegularExpression(pattern: pattern, options: .anchorsMatchLines), styles)
    }
    /// The first style is for the whole match and the others for its groups. Later rules win, so code comes last.
    private static let markdown = [
        rule(#"^(#{1,6})[ \t].*$"#, ink, mark),
        rule(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#, ink, mark),
        rule(#"^[ \t]*([-*+]|\d+[.)])[ \t]+(\[[ xX]\])?"#, [:], mark, mark),
        rule(#"^[ \t]*(>+)"#, mark),
        rule(#"!?\[[^\]\n]*\](\([^)\n]*\))"#, [.foregroundColor: NSColor(Palette.ink)], soft),
        rule(#"^\|?[ \t:|-]*-{2,}[ \t:|-]*$"#, soft),
        rule(#"</?[A-Za-z][^>\n]*>|<!--[\s\S]*?-->"#, soft),
        rule(#"(`+)(?!`)[^\n]+?(?<!`)\1(?!`)"#, code),
        rule(#"^[ \t]*(```+|~~~+)[\s\S]*?(?:^[ \t]*\1[ \t]*$|\z)"#, code)
    ]

    private static func code(_ language: String) -> [Rule] {
        let number = rule(#"\b\d[\w.]*"#, [.foregroundColor: NSColor(Palette.number)])
        if ["csv", "tsv", "tab"].contains(language) { return [number, rule("[,;\t|]", mark)] }
        if ["txt", "log", ""].contains(language) { return [] }
        let string = rule(#""(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'"#, code)
        if ["json", "geojson", "webmanifest"].contains(language) { return [rule(#"\b(true|false|null)\b"#, mark), number, string, rule(#""(?:\\.|[^"\\\n])*"(?=\s*:)"#, ink)] }
        if ["svg", "xml", "html", "htm", "plist", "vue"].contains(language) { return [rule(#"</?[\w:-]+|/?>"#, mark), string, rule(#"<!--[\s\S]*?-->"#, soft)] }
        let isHash = ["py", "rb", "sh", "bash", "zsh", "yaml", "yml", "toml", "ini", "conf", "dockerfile", "makefile", "r", "pl", "ex", "exs", "nix", "env", "gitignore"].contains(language)
        let keys = isHash ? rule(#"^[ \t-]*([\w.-]+)[ \t]*[:=]"#, [:], ink) : rule(#"\b([A-Za-z_]\w*)(?=\()"#, ink)
        return [keys, number, string, rule(isHash ? #"(?<!\S)#.*$"# : language == "sql" || language == "lua" ? "--.*$" : #"(?<!:)//.*$|/\*[\s\S]*?\*/"#, soft)]
    }

    private func paint() {
        guard let storage = input.textStorage else { return }
        let all = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes(Self.base, range: all)
        // A huge file stays plain, so that typing in it stays quick.
        if storage.length < 300_000 {
            let text = storage.string
            for (pattern, styles) in rules {
                pattern.enumerateMatches(in: text, range: all) { match, _, _ in
                    guard let match else { return }
                    for (group, style) in styles.enumerated() where match.range(at: group).length > 0 { storage.addAttributes(style, range: match.range(at: group)) }
                }
            }
        }
        storage.endEditing()
        input.typingAttributes = Self.base
    }
}

/// Typing help: lists continue by themselves and the usual shortcuts wrap the selection.
final class SourceView: NSTextView {
    var helpsWithMarkdown = true

    private func replace(_ range: NSRange, with text: String, select: NSRange) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(select)
        scrollRangeToVisible(select)
    }

    override func insertNewline(_ sender: Any?) {
        let text = string as NSString, caret = selectedRange()
        let line = text.lineRange(for: NSRange(location: caret.location, length: 0))
        let before = text.substring(with: NSRange(location: line.location, length: caret.location - line.location))
        guard helpsWithMarkdown else {
            // Code keeps the indent of the line above.
            return insertText("\n" + before.prefix { $0 == " " || $0 == "\t" }, replacementRange: caret)
        }
        guard caret.length == 0, let match = before.prefixMatch(of: /([ \t]*)((?:[-*+]|\d+[.)])[ \t]+(?:\[[ xX]\][ \t]+)?|(?:>[ \t]?)+)/) else { return super.insertNewline(sender) }
        // Enter on an empty item ends the list.
        if match.0.count == before.count {
            let start = NSRange(location: line.location, length: caret.location - line.location)
            return replace(start, with: "", select: NSRange(location: line.location, length: 0))
        }
        var mark = String(match.2).replacing(/\[[xX]\]/, with: "[ ]")
        if let number = mark.prefixMatch(of: /\d+/), let value = Int(number.0) { mark = "\(value + 1)" + mark.dropFirst(number.0.count) }
        insertText("\n" + match.1 + mark, replacementRange: caret)
    }

    private func wrap(_ mark: String) {
        let text = string as NSString, range = selectedRange(), size = (mark as NSString).length
        let outer = NSRange(location: range.location - size, length: range.length + size * 2)
        if outer.location >= 0, NSMaxRange(outer) <= text.length, text.substring(with: outer) == mark + text.substring(with: range) + mark {
            return replace(outer, with: text.substring(with: range), select: NSRange(location: outer.location, length: range.length))
        }
        replace(range, with: mark + text.substring(with: range) + mark, select: NSRange(location: range.location + size, length: range.length))
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let isFormat = [#selector(makeBold), #selector(makeItalic), #selector(makeCode), #selector(makeLink)].contains(item.action)
        return isFormat ? helpsWithMarkdown : super.validateMenuItem(item)
    }

    @objc func makeBold(_ sender: Any?) { wrap("**") }
    @objc func makeItalic(_ sender: Any?) { wrap("_") }
    @objc func makeCode(_ sender: Any?) { wrap("`") }
    @objc func makeLink(_ sender: Any?) {
        let range = selectedRange(), label = (string as NSString).substring(with: range)
        let caret = range.location + 1 + (label.isEmpty ? 0 : range.length + 2)
        replace(range, with: "[\(label)]()", select: NSRange(location: caret, length: 0))
    }
}
