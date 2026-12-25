import Testing
@testable import OrbitFiles

struct MarkdownTests {
    @Test func blocksCloseInOrder() {
        #expect(Markdown.html(from: "# A *b*\n\n- c\n  - d\n\n3. e") == "<h1>A <em>b</em></h1><ul><li><p>c</p><ul><li><p>d</p></li></ul></li></ul><ol><li value=\"3\"><p>e</p></li></ol>")
    }

    @Test func emptyCellsKeepTheirPlace() {
        let html = Markdown.html(from: "| a | b | c |\n|--|:-:|--:|\n| 1 | | 3 |\n| 4 | | |")
        #expect(html.contains("<tr><td align=\"left\">1</td><td></td><td align=\"right\">3</td></tr>"))
        #expect(html.contains("<tr><td align=\"left\">4</td><td></td><td></td></tr>"))
    }

    @Test func textIsEscaped() {
        #expect(Markdown.html(from: "`<b>` a \\< b\n\n```js\n</code><script>\n```").contains("<code>&lt;b&gt;</code> a &lt; b</p><pre data-language=\"js\"><code>&lt;/code&gt;&lt;script&gt;\n</code></pre>"))
    }

    @Test func footnotesSkipCode() {
        let html = Markdown.html(from: "a[^x] b[^y]\n\n```\n[^x]: code\n```\n\n[^x]: **note**")
        #expect(html.contains("<a class=\"note\" id=\"ref-1\" href=\"#note-1\">1</a>"))
        #expect(html.contains("b[^y]"))
        #expect(html.contains("[^x]: code"))
        #expect(html.contains("<li id=\"note-1\"><p><strong>note</strong></p>"))
    }

    @Test func badgesKeepTheImage() {
        #expect(Markdown.html(from: "[![CI](a.svg)](http://b.c) ok").contains("<a href=\"http://b.c\"><img src=\"a.svg\" alt=\"CI\"></a>"))
    }

    @Test func aNewLineIsANewLine() {
        #expect(Markdown.html(from: "**a** - b\n**c** - d") == "<p><strong>a</strong> - b<br> <strong>c</strong> - d</p>")
        #expect(Markdown.html(from: "a<br>\nb") == "<p>a<br> b</p>")
        #expect(!Markdown.html(from: "[![a](a.svg)](http://b.c)\n[![d](d.svg)](http://e.f)\n![g](g.svg)").contains("<br>"))
    }

    @Test func frontMatterIsNotText() {
        #expect(Markdown.html(from: "---\na: 1\ntags:\n  - x\n  - y\n---\nb") == "<dl class=\"properties\"><div><dt>a</dt><dd>1</dd></div><div><dt>tags</dt><dd>x, y</dd></div></dl><p>b</p>")
        #expect(Markdown.html(from: "---\n\nplain text\n\n---\n").contains("plain text"))
    }
}
