import AppKit
import PDFKit
import Testing
@testable import OrbitFiles

struct FormatTests {
    private func zip(_ parts: [String: String]) throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, text) in parts {
            let file = folder.appending(path: name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        let tool = Process()
        tool.executableURL = URL(filePath: "/usr/bin/zip")
        tool.currentDirectoryURL = folder
        tool.arguments = ["-qr", "out.zip", "."]
        try tool.run()
        tool.waitUntilExit()
        return try Data(contentsOf: folder.appending(path: "out.zip"))
    }

    // MARK: CSV

    @Test func aCellChangesOnlyItsRow() throws {
        let text = "\u{FEFF}a;b\r\n\"1\" ;\"x;\"\"y\"\r\n3;  4\r\n"
        var table = Delimited(text, isTabbed: false)
        #expect(table.rows.map(\.cells) == [["a", "b"], ["1 ", "x;\"y"], ["3", "  4"]])
        #expect(table.text == text)
        let change = table.set("5;6", row: 2, column: 1)
        let old = try #require(change)
        #expect(table.text == "\u{FEFF}a;b\r\n\"1\" ;\"x;\"\"y\"\r\n3;\"5;6\"\r\n")
        table.put(old, at: 2)
        #expect(table.text == text)
    }

    @Test func linesInsideCellsAndMissingEnds() {
        var table = Delimited("a,b\n\"one\ntwo\",2", isTabbed: false)
        #expect(table.rows[1].cells == ["one\ntwo", "2"])
        table.addRow()
        #expect(table.text == "a,b\n\"one\ntwo\",2\n,\n")
        #expect(Delimited("", isTabbed: false).rows.isEmpty)
        #expect(Delimited("a,b\tc", isTabbed: true).rows[0].cells == ["a,b", "c"])
    }

    // MARK: Excel

    @Test(arguments: [
        ("General", "0.30000000000000004", "0.3"), ("#,##0.00", "1234.5", "1,234.50"), ("0%", "0.256", "26%"), ("\"$\"#,##0.00", "-1234.5", "-$1,234.50"),
        ("[$€-407] #,##0", "1234", "€1,234"), ("yyyy-mm-dd", "46023", "2026-01-01"), ("d mmm yyyy", "46023", "1 Jan 2026"), ("h:mm AM/PM", "0.75", "6:00 PM"),
        ("yyyy-mm-dd hh:mm", "46023.5", "2026-01-01 12:00"), ("[h]:mm:ss", "1.5", "36:00:00"), ("0.00E+00", "12345", "1.23E+04"), ("0.0", "-0.01", "0.0"), ("0.##", "2", "2")
    ])
    func numbersLookLikeInExcel(code: String, raw: String, shown: String) {
        #expect(NumberStyle(code).text(raw) == shown)
    }

    @Test func sheetsKeepEveryCellInPlace() throws {
        let relations = "<Relationships><Relationship Id=\"r1\" Target=\"worksheets/a.xml\"/><Relationship Id=\"r2\" Target=\"/xl/worksheets/b.xml\"/></Relationships>"
        let book = try Workbook(zip([
            "xl/workbook.xml": "<x:workbook xmlns:x=\"m\" xmlns:r=\"r\"><x:sheets><x:sheet name=\"One\" r:id=\"r1\"/><x:sheet name=\"Two\" state=\"hidden\" r:id=\"r2\"/></x:sheets></x:workbook>",
            "xl/_rels/workbook.xml.rels": relations,
            "xl/sharedStrings.xml": "<sst><si><t>Hi</t></si><si><r><t>two </t></r><r><t>parts</t></r><rPh><t>no</t></rPh></si></sst>",
            "xl/styles.xml": "<styleSheet><cellXfs><xf numFmtId=\"0\"/><xf numFmtId=\"9\"/></cellXfs></styleSheet>",
            "xl/worksheets/a.xml": "<worksheet><sheetData><row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c><c r=\"C1\" t=\"s\"><v>1</v></c></row><row r=\"3\"><c r=\"AA3\" s=\"1\"><f>B1*2</f><v>0.5</v></c></row></sheetData></worksheet>",
            "xl/worksheets/b.xml": "<worksheet/>"
        ]))
        #expect(book.sheets.map(\.name) == ["One"])
        #expect(book.sheets[0].rows[0] == ["Hi", "", "two parts"])
        #expect(book.sheets[0].rows[1] == [])
        #expect(book.sheets[0].rows[2].count == 27 && book.sheets[0].rows[2][26] == "50%")
        #expect(book.sheets[0].formulas["2,26"] == "=B1*2")
    }

    @Test func brokenFilesAreRefused() {
        #expect(throws: Unreadable.self) { try Workbook(Data("not a zip".utf8)) }
        #expect(throws: Unreadable.self) { try Archive(Data(repeating: 0xFF, count: 4000)) }
        // Sizes that point outside of the file.
        var zip = Data([0x50, 0x4B, 0x05, 0x06]) + Data(repeating: 0xFF, count: 18)
        zip[10] = 1
        #expect(throws: Never.self) { _ = try Archive(zip)["a"] }
    }

    // MARK: Word, books and notebooks

    @Test func wordKeepsTheMeaning() throws {
        func item(_ text: String, _ level: Int, _ list: Int = 1) -> String { "<w:p><w:pPr><w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(list)\"/></w:numPr></w:pPr><w:r><w:t>\(text)</w:t></w:r></w:p>" }
        let field = "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText> HYPERLINK \"http://a.b\" </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r><w:r><w:t>link</w:t></w:r><w:r><w:fldChar w:fldCharType=\"end\"/></w:r>"
        let html = try Word.html(from: Archive(zip([
            "word/document.xml": "<w:document xmlns:w=\"w\"><w:body><w:p><w:pPr><w:pStyle w:val=\"T1\"/></w:pPr><w:r><w:t>Title</w:t></w:r></w:p><w:p><w:r><w:rPr><w:b/><w:i w:val=\"0\"/></w:rPr><w:t>a &lt; b</w:t></w:r><w:del><w:r><w:delText>gone</w:delText></w:r></w:del>\(field)</w:p>\(item("one", 0))\(item("in", 1))\(item("two", 0))\(item("n", 0, 2))<w:tbl><w:tr><w:tc><w:p><w:r><w:t>c</w:t></w:r></w:p></w:tc></w:tr></w:tbl></w:body></w:document>",
            "word/styles.xml": "<w:styles xmlns:w=\"w\"><w:style w:styleId=\"T1\"><w:name w:val=\"heading 1\"/></w:style></w:styles>",
            "word/numbering.xml": "<w:numbering xmlns:w=\"w\"><w:abstractNum w:abstractNumId=\"5\"><w:lvl w:ilvl=\"0\"><w:numFmt w:val=\"bullet\"/></w:lvl><w:lvl w:ilvl=\"1\"><w:numFmt w:val=\"bullet\"/></w:lvl></w:abstractNum><w:abstractNum w:abstractNumId=\"6\"><w:lvl w:ilvl=\"0\"><w:numFmt w:val=\"decimal\"/></w:lvl></w:abstractNum><w:num w:numId=\"1\"><w:abstractNumId w:val=\"5\"/></w:num><w:num w:numId=\"2\"><w:abstractNumId w:val=\"6\"/></w:num></w:numbering>"
        ])))
        #expect(html == "<h1>Title</h1><p><strong>a &lt; b</strong><a href=\"http://a.b\">link</a></p><ul><li><p>one</p><ul><li><p>in</p></li></ul></li><li><p>two</p></li></ul><ol><li value=\"1\"><p>n</p></li></ol><table><tr><td><p>c</p></td></tr></table>")
    }

    @Test func richTextFindsHeadingsAndLists() {
        let text = NSMutableAttributedString(string: "Big\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 30)])
        text.append(NSAttributedString(string: "Plain text that is most of the file\n", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        let list = NSMutableParagraphStyle()
        list.textLists = [NSTextList(markerFormat: .disc, options: 0)]
        text.append(NSAttributedString(string: "\t•\tone\n\t•\ttwo\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 12), .paragraphStyle: list]))
        #expect(RichText.html(from: text) == "<h1>Big</h1><p>Plain text that is most of the file</p><ul><li><p><strong>one</strong></p></li><li><p><strong>two</strong></p></li></ul>")
    }

    @Test func bookChaptersLinkToEachOther() throws {
        let html = try Book.html(from: Archive(zip([
            "META-INF/container.xml": "<container><rootfiles><rootfile full-path=\"O/b.opf\"/></rootfiles></container>",
            "O/b.opf": "<package><manifest><item id=\"a\" href=\"t/a.xhtml\"/><item id=\"b\" href=\"t/b.xhtml\"/></manifest><spine><itemref idref=\"b\"/><itemref idref=\"a\"/></spine></package>",
            "O/t/a.xhtml": "<html><body><div id=\"x\">Text</div><script>bad()</script></body></html>",
            "O/t/b.xhtml": "<html><body><section><p><a href=\"a.xhtml#x\" onclick=\"bad()\">go</a></p><img src=\"../i/p.png\"/></section></body></html>"
        ])))
        #expect(html == "<a id=\"c0\"></a><p><a href=\"#c1-x\">go</a></p><img src=\"/.part/O/i/p.png\" alt=\"\"><a id=\"c1\"></a><p id=\"c1-x\">Text</p>")
    }

    @Test func notebooksShowCodeAndAnswers() throws {
        let html = try Notebook.html(from: Data(##"{"metadata":{"language_info":{"name":"python"}},"cells":[{"cell_type":"markdown","source":["# A"]},{"cell_type":"code","source":"1 < 2","outputs":[{"output_type":"stream","text":["ok\n"]},{"output_type":"error","traceback":["\u001b[31mBad\u001b[0m"]}]}]}"##.utf8))
        #expect(html == "<h1>A</h1><pre data-language=\"python\"><code>1 &lt; 2</code></pre><pre class=\"output\">ok\n</pre><pre class=\"output failed\">Bad</pre>")
    }

    // MARK: Kinds

    @Test func kindsComeFromTheNameOrTheBytes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "all:".write(to: folder.appending(path: "Makefile"), atomically: true, encoding: .utf8)
        try Data([0, 1, 2]).write(to: folder.appending(path: "thing.zzz"))
        #expect(Kind(folder.appending(path: "Makefile")) == .code)
        #expect(Kind(folder.appending(path: "thing.zzz")) == nil)
        #expect(["a.MD", "a.tsv", "a.ts", "a.py", "a.heic", "a.docx", "a.ipynb", "a.yaml", "a.toml"].map { Kind(folder.appending(path: $0)) } == [.markdown, .table, .code, .code, .image, .word, .notebook, .code, .code])
    }
}
