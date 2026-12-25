<p align="center">
  <img src="docs/icon.png" width="128" alt="">
</p>

<h1 align="center">OrbitFiles</h1>

<p align="center">A Mac app that opens your files, makes them beautiful to read, and lets you edit many of them.</p>

![The welcome screen, with a sheet of paper drawn in hot dots and the text "Drop your files here"](docs/welcome.png)

**Markdown, PDF, Excel, CSV, Word, books, images and code. One window, a tab for each file.**

## What you can do

| | |
| --- | --- |
| ![](docs/read.png) | ![](docs/edit.png) |
| **Read Markdown like a finished page.** Tables, alerts, task lists, footnotes and code with colors. | **Edit with the page beside you.** The source is on the left and the page follows what you type. |
| ![](docs/table.png) | ![](docs/excel.png) |
| **Work on a CSV.** Sort, filter and search. Double-click a cell to change it: only its row is rewritten in the file. | **Look inside a spreadsheet.** Every sheet, with dates, currencies and percentages as Excel shows them. |
| ![](docs/pdf.png) | ![](docs/code.png) |
| **Mark a PDF.** Highlight text and leave notes. They are saved in the file, so other PDF apps show them too. | **Read code and data.** Colors for each language, and JSON as a tree that opens and closes. |

The dots on the right edge heat up at your position. Rest the pointer there to see the headings or pages, or click to go.

| Files | Read | Change |
| --- | --- | --- |
| Markdown | ✓ | Text, with the page beside it |
| CSV, TSV | ✓ | Cell by cell, or as text |
| PDF | ✓ | Highlights and notes |
| JSON, YAML, TOML, code, logs, plain text | ✓ | Text |
| SVG | ✓ | Text, with the picture beside it |
| PNG, JPEG, HEIC, GIF, WebP and other images | ✓ | |
| Excel (`.xlsx`) | ✓ | |
| Word (`.docx`, `.doc`), RTF, OpenDocument text (`.odt`) | ✓ | |
| EPUB books, Jupyter notebooks (`.ipynb`) | ✓ | |

When another app changes a file, the page updates by itself. If you were editing, your text stays and the app asks before replacing anything.

| Shortcut | |
| --- | --- |
| ⌘E | Edit or read |
| ⌘S | Save |
| ⌘Z, ⇧⌘Z | Undo, redo |
| ⌘F, ⌘G | Find, find next |
| ⌘L | Contents |
| ⌘+, ⌘– | Zoom |
| ⌃⇥ | Next file |
| ⌘P | Print, or save as PDF |
| ⌘B, ⌘I, ⌘J, ⌘K | Bold, italic, code and link, in Markdown |

## Install

You need macOS 15 or later.

### Ready-made app

1. Download `OrbitFiles.zip` from [Releases](https://github.com/guimilreu/OrbitFiles/releases) and drag the app to your Applications folder.
2. Open the app. It isn't signed with a paid Apple certificate, so macOS blocks it the first time. Go to **System Settings → Privacy & Security** and click **Open Anyway**.
3. To always open a kind of file with it, open one and choose **OrbitFiles → Open All Files of This Kind with OrbitFiles** in the menu bar. The menu shows the kind of the file you have open.

### Build it yourself

You need Xcode 26 or later.

```bash
git clone https://github.com/guimilreu/OrbitFiles.git
cd OrbitFiles
scripts/build-app.sh
open build/OrbitFiles.app
```

## Privacy

The app doesn't collect anything and has no account. It only uses the internet to load images that a file points to on the web.

Files can't run anything: scripts, forms, embedded pages and macros inside them are ignored. A link to a local file of a kind the app doesn't read is shown in the Finder and never opened.

## Known limits

- Excel, Word, RTF, OpenDocument, EPUB and notebook files are for reading only.
- Word files take the app's typography, so page breaks, headers and columns are left out. Excel files show values, without charts or cell colors.
- Books with copy protection don't open.
- Mermaid diagrams and math formulas show up as code.
- Saving is up to you, with ⌘S. The orange dot on a file means there are changes to save.

## Development

| File | What's inside |
| --- | --- |
| `Sources/OrbitFiles/Formats` | One reader for each kind of file. `Kind.swift` decides which one is used. |
| `Sources/OrbitFiles/Page.swift` | An open file: disk, reading view, undo and what it may load. |
| `Sources/OrbitFiles/Paper.swift` | The PDF view, with highlights and notes. |
| `Sources/OrbitFiles/Editor.swift` | The source editor. |
| `Resources/Page` | The style and the script of the page, and the fonts. |

The project has no external dependencies.

```bash
swift test    # every format, editing, saving and the real window
```

To ask for something or report a problem, open an [issue](https://github.com/guimilreu/OrbitFiles/issues).

## License

[MIT](LICENSE). The fonts, [Mona Sans](https://github.com/github/mona-sans) and [Geist Mono](https://github.com/vercel/geist-font), have the SIL Open Font License.
