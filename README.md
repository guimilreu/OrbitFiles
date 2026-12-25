<p align="center">
  <img src="docs/icon.png" width="128" alt="">
</p>

<h1 align="center">OrbitMarkdown</h1>

<p align="center">A Mac app that makes Markdown files beautiful to read, and quick to edit.</p>

![A Markdown file open in the app, with its title, alerts and the strip of dots on the right edge](docs/read.png)

**Open a `.md` file and read it. Press ⌘E and write.**

## What you can do

| | |
| --- | --- |
| ![](docs/edit.png) | ![](docs/table.png) |
| **Edit with the page beside you.** The source is on the left and the page follows what you type. | **Read tables and code that look good.** Numbers line up, code has colors and a copy button. |
| ![](docs/contents.png) | ![](docs/welcome.png) |
| **See where you are.** The dots on the right edge heat up at your position. Rest the pointer there to see the headings, or click to go. | **Drop files anywhere.** Several files stay open in the same window. |

It understands GitHub Flavored Markdown: tables, task lists, alerts, footnotes, front matter, strikethrough and the HTML that READMEs use. When another app changes the file, the page updates by itself. If you were editing, your text stays and the app asks before replacing anything.

| Shortcut | |
| --- | --- |
| ⌘E | Edit or read |
| ⌘S | Save |
| ⌘B, ⌘I, ⌘J, ⌘K | Bold, italic, code and link |
| ⌘L | Contents |
| ⌘F, ⌘G | Find, find next |
| ⌘+, ⌘– | Text size |
| ⌃⇥ | Next file |
| ⌘P | Print, or save as PDF |

## Install

You need macOS 15 or later.

### Ready-made app

1. Download `OrbitMarkdown.zip` from [Releases](https://github.com/guimilreu/OrbitMarkdown/releases) and drag the app to your Applications folder.
2. Open the app. It isn't signed with a paid Apple certificate, so macOS blocks it the first time. Go to **System Settings → Privacy & Security** and click **Open Anyway**.
3. To open every Markdown file with it, choose **OrbitMarkdown → Open all Markdown files with this app** in the menu bar.

### Build it yourself

You need Xcode 26 or later.

```bash
git clone https://github.com/guimilreu/OrbitMarkdown.git
cd OrbitMarkdown
scripts/build-app.sh
open build/OrbitMarkdown.app
```

## Privacy

The app doesn't collect anything and has no account. It only uses the internet to load images that a file points to on the web.

Files can't run anything: scripts, styles, forms and embedded pages inside them are blocked. A link to a local file that isn't Markdown is shown in the Finder and never opened.

## Known limits

- Mermaid diagrams and math formulas show up as code.
- Saving is up to you, with ⌘S. The orange dot on a file means there are changes to save.

## Development

| File | What's inside |
| --- | --- |
| `Sources/OrbitMarkdown/Markdown.swift` | Markdown to HTML, on top of the parser that comes with macOS. |
| `Sources/OrbitMarkdown/Page.swift` | An open file: disk, reading view and what it may load. |
| `Sources/OrbitMarkdown/Editor.swift` | The source editor. |
| `Resources/Page` | The style and the script of the page, and the fonts. |

The project has no external dependencies.

```bash
swift test    # Markdown, editing, saving and the real window
```

To ask for something or report a problem, open an [issue](https://github.com/guimilreu/OrbitMarkdown/issues).

## License

[MIT](LICENSE). The fonts, [Mona Sans](https://github.com/github/mona-sans) and [Geist Mono](https://github.com/vercel/geist-font), have the SIL Open Font License.
