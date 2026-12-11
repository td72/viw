<img src="Resources/icon-tile-1024.png" width="96" align="right" alt="">

# viw — vim-keyed viewer

A small, fast, native viewer for macOS with vim keybindings. It renders GitHub Flavored Markdown, shows source
files with syntax highlighting, CSV / TSV, Excel workbooks and SQLite databases as a grid, Word / RTF documents, Jupyter notebooks, zip archives as a tree, PDFs and images. It was called `mdv` until
v0.2; the old `~/.config/mdv/config.toml` is still read until you move it.

- **Native AppKit** — `NSTextView` + TextKit 1, no Electron; the document itself is never a web page. Opens in well under a second, a 4,500-line document parses, renders and lays out in ~150 ms.
- **GFM** via [swift-markdown](https://github.com/swiftlang/swift-markdown) (cmark-gfm): tables, task lists, strikethrough, fenced code, block quotes, images, autolinks, front matter.
- **Syntax highlighting** in fenced code blocks with [tree-sitter](https://tree-sitter.github.io) grammars from
  [CodeEditLanguages](https://github.com/CodeEditApp/CodeEditLanguages) (JSON / JSONL, YAML, TOML, shell, Swift, Python, JS / TS, Go, Rust, C / C++, SQL, HTML, CSS, … 30+ languages), in GitHub's light / dark colors. Highlighting runs off the main thread, so opening stays instant.
- **Mermaid** — ` ```mermaid ` blocks are drawn as diagrams by the official [mermaid.js](https://mermaid.js.org) (bundled, offline), in the light / dark theme of the window.
- **Vim keys** for navigation, plus normal trackpad / mouse-wheel scrolling.
- **Live reload** — the file is watched with kqueue; saves (including atomic saves) re-render while keeping the scroll position.
- Light / dark mode follows the system. Typography follows GitHub's markdown CSS (San Francisco 16pt, SF Mono at 85%, 1.5 line height, 948pt column, centered), and fonts are configurable.

## Install

Requires macOS 14+ (Apple silicon).

### Homebrew

```sh
brew install --cask td72/tap/viw     # viw.app into /Applications, `viw` CLI into Homebrew's bin
```

Homebrew 7 refuses casks from third-party taps until you trust them, so run `brew trust --cask td72/tap/viw` first
(the error message says the same). The app is signed ad hoc, not notarized, so macOS blocks the first launch with a
dialog whose buttons are "Move to Trash" and "Done": choose Done, then allow it once in System Settings › Privacy &
Security › "Open Anyway". Or clear the quarantine flag before the first launch (`xattr -d com.apple.quarantine
/Applications/viw.app`, or install with `--no-quarantine`). Then `viw --set-default` makes viw the default app for its
file types. The cask lives in [td72/homebrew-tap](https://github.com/td72/homebrew-tap); its `version` / `sha256` are
bumped by hand per release.

### From a release zip

Download `viw-<version>-macos.zip` from [Releases](https://github.com/td72/viw/releases), unzip it and move `viw.app`
to `~/Applications`. Clear the quarantine flag once (see above), then link the CLI and (optionally) make viw the
default app for its file types.

```sh
xattr -d com.apple.quarantine ~/Applications/viw.app
ln -sf ~/Applications/viw.app/Contents/MacOS/viw ~/.local/bin/viw
viw --version
viw --set-default
```

A `v*` tag builds the zip in CI (`.github/workflows/release.yml`, the same `mise r app` as below, with the version
taken from the tag); a `.sha256` file sits next to each zip.

### From source (development)

Needs Xcode Command Line Tools (Swift 5.9+) and [mise](https://mise.jdx.dev).

```sh
mise trust
mise r install        # builds build/viw.app, copies it to ~/Applications, symlinks ~/.local/bin/viw
```

Or just `mise r app` and drag `build/viw.app` wherever you like. `swift build -c release` also works on its own: the bare binary at `.build/release/viw` is a complete GUI app.

| Task | What |
|------|------|
| `mise r build` | release build |
| `mise r icon` | build `build/viw.icns` from `Resources/icon-1024.png` (sips + iconutil) |
| `mise r app` | assemble `build/viw.app` |
| `mise r install` | install to `~/Applications` + `~/.local/bin/viw` |
| `mise r run [file]` | build and open a file |
| `mise r snapshot [file] [-o out.png] [--dark] [--width 700]` | render to PNG (debug) |
| `mise r clean` | remove `.build` and `build` |
| `mise r test` | run the logic tests (`swift test` with the toolchain's swift-testing plugin, so the Command Line Tools suffice) |

## Usage

```sh
viw README.md               # open a file (several files → several tabs)
viw main.swift config.toml  # source files open as one highlighted code block
viw data.json log.jsonl     # JSON / JSON Lines as a foldable tree (t: an array of objects as a table, p: text)
viw export.csv data.tsv     # delimited text as a grid (RFC 4180 quoting, delimiter / encoding detected)
viw book.xlsx               # Excel workbooks: the same grid, one sheet at a time (zip + XML read by viw itself)
viw paper.pdf photo.png     # PDF (PDFKit) and images, fitted to the window
viw design.drawio           # draw.io diagrams, drawn by viw itself (no WebKit); ] / [ turn the pages
viw clip.mp4 talk.m4a       # video and audio (AVKit): whatever macOS decodes plays, with vim keys for transport
cat notes.md | viw          # read from stdin
open -a viw README.md       # or double-click / drag a .md onto the Dock icon
```

To make viw the default app for its file types (Finder double-click, `open`), run `viw --set-default` once after
`mise r install`; it registers every extension viw declares (Markdown, text, source code, JSON, CSV / TSV, xlsx, PDF,
images, video and audio, but not `.html` or `.zip`, which stay with the browser and Archive Utility) and prints what each now opens with. `viw --set-default md csv`
limits it to those extensions. viw ships with
`LSHandlerRank = Alternate`, so installing alone never takes a type away from Preview or TextEdit.

A bare `viw` (or the Dock icon) opens an empty window: drop a file on it, press `o`, or run `viw FILE` and the file
lands there as a tab. Closing the last tab leaves the window empty rather than closing it; what `q` / ⌘W do on that
empty window is `close_empty` in the config: close the window (default), keep it, or quit viw.

viw is single-instance: while one is running, another `viw file.md` hands the file over and exits, and the file
opens as a new tab in the existing window. Tabs are drawn by viw inside one window rather than with native
macOS window tabs, so tiling window managers (AeroSpace, yabai) see a single window; the tab bar appears once
there are two or more tabs. Click a tab to select it, middle-click to close it.

What a file is depends on its name: `.md` / `.markdown` / `.txt` and most extension-less files render as Markdown,
anything with a known source extension (or a name like `Dockerfile`) as a single highlighted code block, and unknown
extensions as plain monospace text. Very large files are cut off at 1 MB of displayed text with a notice, so a
100 MB dump still opens in a few seconds.

`.json` opens as a tree, after [jless](https://jless.io): one row per value, with key order, duplicate keys and the
spelling of numbers as in the file. `j` / `k` move, `h` folds an object or array (or goes up to its parent) and `l`
unfolds it (or steps in); Enter or Space toggles (so Space does not page here — `Ctrl-f` / `Ctrl-b` do). vim's
fold keys work too: `za` / `zo` / `zc` for the node, `zR` / `zM` to unfold / fold the whole tree, and `2zR` to open
two levels and fold the rest. `e` / `c` unfold / fold a node with everything inside it, and `J` / `K` go to the
next / previous sibling, past whatever is open. A folded container shows a preview of what is inside
(`{id: 1, name: "Alice", …}`), an open one its size, and the pane has the selected value in full (`.` hides it).
`/` finds in keys and values. `y` copies the value — a string's text, an object or array as JSON — and `Y` its path
as a jq filter (`.users[2].name`). `t` shows the array of objects the cursor is on or inside as a table, with one
column per key: sorting, filtering and the visual mode of the grid all work there, and `t` again goes back to the
tree where it was left. `p` switches to the re-indented, highlighted text and back. `.jsonl` / `.ndjson` is the
same with one row per record (`t` makes a table of the whole file; a line that is not JSON is marked and kept).
Files that are not valid JSON (`.jsonc` with comments) or larger than 32 MB are shown as text.

A ` ```mermaid ` block in Markdown is drawn as a diagram. viw ships mermaid.js and runs it in a web view that is
never shown — started with the first diagram, so other documents do not pay for it — then puts each diagram into the
text as a vector image. The document appears at once with the block as code; the diagram replaces it when it is
ready (about a second for the first one after launch, a few dozen milliseconds after that), and diagrams drawn before
are there immediately on a reload or a step back. A block mermaid cannot parse stays code. Diagrams follow the zoom
level and light / dark; nothing is loaded from the network, and links inside a diagram are not followed.

`.csv` / `.tsv` open as a table: the first row is the header, columns are sized from the data, and each column
gets a type inferred from its cells (integer, number, boolean, date or text, shown in the header and the detail
pane): numeric columns are right-aligned and sorting compares by type (numbers as numbers, dates by date, booleans
false < true, text case-insensitively) while the cell text stays exactly as written. Quoted fields (commas, `""`, line breaks inside) follow RFC 4180; the delimiter (`,` `\t` `;`) is
guessed from the first lines and the encoding is UTF-8 with a Shift_JIS fallback for CSVs that Excel writes.
100k rows × 20 columns parse in about 0.1 s; past 500k rows the rest is cut off with a notice.

`.xlsx` / `.xlsm` open in the same grid with a sheet bar underneath: click a sheet, or `]` / `[` (View › Next /
Previous Sheet, `⌘]` / `⌘[`) to switch; the window subtitle names the sheet. viw reads the OOXML parts itself
(no library): shared strings (rich-text runs joined, furigana `rPh` dropped), inline strings, booleans, errors and the
cached result of formulas. The formula itself shows under the value in the detail pane and in the cell's tooltip. A file
saved without cached values (openpyxl and other libraries write none) gets a small evaluator for the cells that need it:
references (`B3`, `$B$3`, `Sheet2!C4`, `'売上 2026'!C4`, shared formulas), `+ - * / ^ & %`, comparisons and parentheses,
with Excel's errors (`#DIV/0!`, `#REF!` for a circular reference, `#VALUE!`, `#NAME?`), defined names (`=SUM(Sales)`,
`=Rate*B2`; workbook and sheet-scoped, constants too), and the common functions with ranges as arguments — `A1:B3` as
well as whole columns and rows (`A:A`, `'売上'!E:E`, `1:1`, cut down to the sheet's used cells): SUM, PRODUCT, AVERAGE, COUNT, COUNTA, COUNTBLANK, MIN, MAX, ABS, INT, SQRT, MOD, POWER, ROUND / ROUNDUP / ROUNDDOWN, IF,
IFERROR, AND, OR, NOT, LEN, UPPER, LOWER, TRIM, LEFT, RIGHT, MID, CONCAT / CONCATENATE, TEXT, VALUE, ISBLANK / ISNUMBER / ISTEXT /
ISERROR. A formula using anything else (VLOOKUP, structured references) stays empty with its formula in the pane. Number formats are applied in a simple form — dates and times
(1900 and 1904 systems, `[h]` elapsed), decimals, thousands grouping, percent; `General` shows up to 10 significant
digits and keeps integers exact; currency symbols and colors are not rendered — so the grid reads like Excel and the
column types still infer (`1,234` and `12.5%` count as numbers). Column widths come from the sheet's `<cols>` when the
author set them, merged cells show their top-left value, hidden sheets are listed (marked in the tooltip), chart
sheets are skipped. Sheets parse on demand with a byte-level XML scanner: 100k rows × 12 columns take about 1 s.

`.pdf` opens with PDFKit, continuous and fitted to the width: the usual keys scroll, `gg` / `G` / `50G` move through
the document, `/` finds (all hits highlighted, `n` / `N` step through them), `+` / `-` / `=` zoom, `r` / `R` rotate,
and a badge in the corner (and the window subtitle) shows the page. `p` (or View › PDF, `⌘⇧P`) switches to a page view, one page at a time:
`j` / `k` scroll the page and flip at its edges, `d` / `u` / `Ctrl-f` / `b` flip pages, `gg` / `G` / `50G` pick a page.
The choice is remembered; `pdf_mode = "page"` in the config makes it the default. `t` (View › PDF: Page Overview,
`⌘⇧T`) replaces the document with a grid of all pages: `h` / `j` / `k` / `l` / `gg` / `G` move the cursor, Enter or `i`
(or a double-click) opens that page, Esc or `t` goes back to where you were. Images (png, jpg, gif, heic, webp, tiff, svg, …) are fitted to the width and
centered; `+` / `-` / `=` zoom, `r` / `R` rotate, `y` copies the image. Animated GIF / WebP / APNG / HEICS play frame by
frame (so rotation and zoom apply to every frame) with the frame number in the badge: Space pauses and resumes, `n` / `N`
step one frame; a hidden tab stops the timer.

`.docx` is converted to Markdown and rendered like a `.md` file: headings, bold / italic / strikethrough, lists,
tables, hyperlinks, pictures, block quotes and monospace runs as code (colours, underline and page layout are not
kept). `.sqlite` / `.sqlite3` / `.db` (when the file really is SQLite) open in the same grid, read-only, with every table and
view as a sheet in the bar under the grid: `]` / `[` switch, the status shows the row count, NULL is empty, BLOBs show
their size, and the first 500,000 rows of each table are loaded.

`.zip` (and `.jar` / `.whl`) opens as a tree of the entries with size and date columns and a pane showing the
selected entry's details and the start of its text. `j` / `k` move, `h` folds a folder (or goes to its parent), `l`
unfolds (or steps in), Enter extracts the selected file to a temporary folder and opens it in a new tab, whatever
kind it is (a nested zip included), `/` finds by path, `y` copies the path. Encrypted entries and zip64 archives are
listed but cannot be opened. `viw --set-default` leaves `.zip` with Archive Utility unless you name it
(`viw --set-default zip`).

`.drawio` / `.dio` (draw.io / diagrams.net) are drawn by viw from the file's XML, compressed pages included, and shown
like an image (fit, `+` / `-` zoom, `y` copies the picture); `]` / `[` turn the pages of a multi-page file, with the page name in
the badge. Rectangles (rounded), ellipses, rhombi, triangles, hexagons, parallelograms, cylinders, documents, notes,
processes, clouds, swimlanes / containers, tables (ER), text, embedded images and groups keep their look: fill, gradient,
stroke, dash, shadow, rotation, label alignment and `<b>` / `<i>` / `<u>` runs. Edges follow their waypoints
(orthogonal, straight or curved, rounded corners) with the usual arrow heads (classic, block, open, oval, diamond, ER
crow's feet) and labels. Icon libraries and stencils (AWS, UML, …) are not drawn: such a shape becomes a box in its
colours with its label, so the layout survives. Shapes without an explicit colour take the current appearance's
colours; a coloured box gets black or white text to stay readable in dark mode.

`.pptx` is converted the same way, one section per slide: `## Slide N: title`, the body placeholders as (nested)
bullet lists, text boxes as paragraphs, tables, pictures, hyperlinks, and the speaker notes as a quote under the slide
(layout, shapes and colours are not kept; charts and SmartArt leave a note). `.ipynb` (Jupyter) is converted the same way: Markdown cells as they are, code cells as fenced blocks in the
kernel's language with `In [n]:` above, outputs below them (text as plain blocks, pictures inline, errors with the terminal
colours stripped, HTML-only outputs as a note), raw cells as written. `.doc` / `.odt` and `.rtf` / `.rtfd` open through the importers macOS ships with, as formatted text with the
document's own fonts (scaled so a 12 pt body matches the Markdown body) and black-on-white recoloured for the current
appearance. The usual movement, search and `y` apply to both.

`.mp4` / `.mov` / `.m4v` and `.m4a` / `.mp3` / `.wav` / `.aiff` / `.flac` open in an AVKit player: whatever macOS can decode
plays (H.264 / HEVC, AAC / MP3 / …); `.mkv` / `.webm` / `.avi` / `.ogg` are recognised but get a note saying another player is
needed. A file opens paused, like QuickTime Player; Space plays / pauses (at the end: from the top), `j` / `k` seek 5 s, `d` / `u` 30 s, `Ctrl-f` / `Ctrl-b` a minute,
`h` / `l` step a frame (pausing), `0` / `$` / `gg` / `G` / `50G` jump, `+` / `-` / `=` set the volume, `m` mutes, `r` / `R`
rotate the video, `y` copies the file. The badge and the subtitle show `time / length`; a hidden tab pauses. The mouse
gets the usual inline scrubber.

Relative links to other Markdown or source files open in the same tab, and `H` (or `Ctrl-o`, or a two-finger swipe to
the right) goes back to where the link was — the file and how far it was scrolled; `L` (or a swipe to the left) goes
forward again. The page follows the fingers during a swipe, as in Safari, and letting go early leaves you where you
were. `#heading` links within a document are part of the same history. ⌘-click opens a file link in a new tab
instead, leaving the current one where it is. `http(s)` / `mailto` links open in the default
browser; links to other local files are revealed in Finder rather than launched, and other URL schemes are ignored.
`f` labels the links in sight (home-row letters, two when there are many) so they can be followed from the keyboard,
exactly as a click would; `F` does the same but opens a file viw can show in a new tab.
Drop files on the window to open them in new tabs.

`:` opens a picker in the middle of the window: type a few letters of a file's name or path and the list narrows
down to what matches them in order, best first (the start of a word, of a path component or of a camelCase hump
counts for more, as in fzf; words separated by spaces must all match; a capital makes a word case-sensitive).
`⌃N` / `⌃P` (or ↓ / ↑, `⌃J` / `⌃K`) move, Enter opens the file in the current tab (so `H` comes back), `⌃T` in a
new tab, Esc closes. The files are those under the document's directory — or, in a git repository, under its root,
and then what git has or would add, so `.gitignore` is honoured; files viw can show come first. Start the input
with `@` for the open tabs or `!` for the files opened lately instead (the footer of the empty picker lists the
prefixes). `pick-tab` and `pick-recent` open it with the prefix already there; they have no key until the config gives
them one, and neither does the menu (File › Open Quickly…, Open Recent…, Window › Go to Tab…).

Beside the list of files the picker shows the selected one, drawn as a tab would draw it (Markdown rendered, code
highlighted, a table as a grid, an image, a PDF), when the window is at least 900 points wide. `⌃.` hides it and
shows it again (remembered), `⌃F` / `⌃B` scroll it. Text and tables over 2 MB are not read for it.

`#` lists the places in the document on show, and `gO` opens the picker with it: the headings of a Markdown document
(each with the ones above it, `Install › Homebrew`; the text follows the selection, and Esc brings it back), the
sheets of a workbook, the tables of a database, the pages of a PDF (its bookmarks first) or of a draw.io file, the
files in a zip (Enter goes to the entry in the tree, `⌃T` opens it in a new tab). The selection starts on where the
reader is.

`>` is the command palette: what viw can do in the view on show, by the action's name (the one the config uses) and
the line the help has for it, with its key. Enter runs it, as its key would without a count; what was run lately
comes first. Actions that only the menu bar has (a new window, full screen) are there too. The picker is drawn
inside the window, like the help, so a tiling window manager does not get another window to place.

`t` opens a table of contents beside a Markdown document — its headings as a tree — and moves the keyboard into
it: `j` / `k` move, Enter goes to the heading (and back to the text), `h` / `l` and vim's `zR` / `zM` fold and
unfold, `/` narrows the headings down, and Esc returns to the text. While you read, the pane marks the section at
the top of the window. `t` again closes it; whether it is open is remembered (`toc = "open"` in the config sets the
default). From the text, Enter or `i` steps into the pane, `.` shows or hides it without moving the keyboard and
`I` puts it at the bottom instead; `⌃W` + `W` / `H` / `J` / `K` / `L` move the keyboard between the text and the pane as
they do in a table. `]]` / `[[` go to the next / previous heading without the pane (`3]]`: three on).
Every jump is in the tab's history, so `H` comes back. Word, PowerPoint and notebook files get the same contents,
and `#heading` links now land on the heading they name, duplicates (`#setup-1`) included.

## Keys

| Key | Action |
|-----|--------|
| `j` / `k`, `Ctrl-e` / `Ctrl-y`, ↓ / ↑ | scroll down / up |
| `d` / `u`, `Ctrl-d` / `Ctrl-u` | half page down / up |
| `Ctrl-f` / `Ctrl-b`, `Space` / `Shift-Space`, PgDn / PgUp, `b` | page down / up |
| `gg` / `G`, Home / End | top / bottom |
| `50G` | go to 50% |
| `5j`, `3d`, … | counts work with every motion |
| `h` / `l`, `0` / `$` | horizontal scroll (when content is wider than the window) |
| `/` | find (incremental find bar); `Esc` returns to the document |
| `f` | filter rows (tables); in a text document link hints: every visible link gets a label, typing it follows the link (`Esc` cancels) |
| `F` | link hints that open the link in a new tab (text documents) |
| `n` / `N` | next / previous match |
| `y` | copy the selection |
| `r` | reload (PDF / images: rotate clockwise; `R` counter-clockwise) |
| `H` / `L`, `Ctrl-o` | back / forward through the links followed in this tab (file and scroll position); `3H` three steps. In a text document a two-finger swipe right / left does the same |
| `t`, `]]` / `[[` | Markdown: the table of contents (`t` again closes it); next / previous heading (`3]]` three on) |
| `o` | open file… (in a new tab) |
| `gt` / `gT`, `Tab` / `Shift-Tab` | next / previous tab |
| `3gt` | go to tab 3 |
| `]` / `[` | next / previous sheet (xlsx) or page (drawio); `3]` three ahead |
| `+` / `-` / `=` | zoom in / out / reset (persisted) |
| `q` | close the tab; the last one leaves an empty window, and `q` there closes the window (the app quits with its last window) |
| `Esc` | clear pending count / selection |
| `gO` | picker for the places in the document: headings, sheets, tables, pages, zip entries |
| `:` | picker: open a file by name; `@` first in the input for the open tabs, `!` for recent files, `#` for the places in the document, `>` for the command palette (type to narrow down, `⌃N` / `⌃P` move, Enter opens, `⌃T` in a new tab, Esc closes) |
| `?` | key help as an overlay (Help › Keyboard Shortcuts, `⌘/`): the current view's keys first, then the common ones, as key caps. `/` filters by key or description (`Esc` clears), `j` / `k` / `d` / `u` / `gg` / `G` scroll when it does not fit; `?` / `Esc` / `q` closes it |
| `Space`, `n` / `N` | animated images: pause / play, step a frame |
| `Space`, `j` / `k`, `d` / `u`, `h` / `l`, `m` | video / audio: play / pause, seek 5 s / 30 s, step a frame, mute (`+` / `-` volume) |

In a table, the same keys move a cell cursor: `j` / `k` rows, `h` / `l` columns (`0` / `$` first / last column),
`d` / `u` / `b` by (half) pages of rows, `gg` / `G` / `50G`, `/` opens an incremental search over all cells (Enter keeps the hit,
Esc goes back to where you were), `n` / `N` jump to the next / previous matching row. `f` opens a filter instead:
only rows with a cell containing the text stay (incrementally, row numbers unchanged, the footer counts the
matches); Enter keeps the filter while you navigate, search and copy, Esc shows all rows again. Click a column
header to sort by it (again for descending; by the column's type, empty cells last); `s` sorts by the cursor
column (again to flip), `s` in the detail pane sorts by the highlighted field, `S` restores the file order. Selecting a row opens a
detail pane on the right with every column in full, long and multi-line cells included; drag its divider to
resize it, `.` hides / shows it, `I` (or View › Detail Pane, `⌘⇧D`) moves it between the right side and the
bottom (remembered; `detail_pane = "bottom"` in the config sets the default). Enter or `i` moves the keyboard
into the pane (its title turns blue). `⌃W` moves the keyboard as in vim, without doing anything else: `⌃W W` / `⌃W P`
go to the other of the two (opening the pane if it is closed), `⌃W H` / `J` / `K` / `L` to the one that lies left /
below / above / right — with the pane on the right, `⌃W L` enters it and `⌃W H` leaves it. In the pane `j` / `k` / `gg` / `G` move a cursor over the
record's fields, `y` / `⌘C` copy the highlighted field's value, `h` / `l` go to the previous / next record,
`d` / `u` / `f` / `b` scroll the pane's text, and Esc returns to the grid. Esc in the grid deselects and closes
the pane. In the grid, `y` or `⌘C` copies the cell under the cursor, `Y` the whole row as tab-separated text and `C` the whole column (one cell per
line, in the order shown); entering the
pane puts its field cursor on the grid's column, and leaving it brings the column back.

`v` starts a visual selection at the cursor, as in vim: the movement keys (`h` / `j` / `k` / `l`, `gg` / `G`, `0` / `$`,
`d` / `u` …) stretch a block of cells from there. `V` selects whole rows instead and `⌃V` whole columns; pressing
another of the three switches, and Esc or the same key again leaves the mode. `y` or `⌘C` copies the selection as
tab-separated text — cells holding a tab or a line break are quoted, so it pastes into a spreadsheet cell for cell —
`Y` does the same with the header row on top, and `m` copies it as a Markdown table (header included, numeric
columns right-aligned). `C` copies the selected columns from top to bottom.

The usual macOS shortcuts (`⌘C`, `⌘A`, `⌘F`, `⌘W`, `⌘Q`, `⌘+`, `⌘-`, `⌘0`, `⌃⌘F`) are in the menu bar, plus `⌘T` (open a file
in a new tab), `⌘⇧]` / `⌘⇧[` (next / previous tab) and `⌘1`…`⌘8` / `⌘9` (nth / last tab). No shortcut uses the Option key, so
AeroSpace-style `⌥hjkl` bindings are untouched.

## Configuration

Optional, read from `~/.config/viw/config.toml` (`$XDG_CONFIG_HOME` is honored, `VIW_CONFIG=path` overrides). The
file is applied the moment it is saved — to every open window and tab, the menu bar and an open `?` help — so there
is nothing to restart or reload. See [`examples/config.toml`](examples/config.toml).

```toml
font = "Hiragino Sans"        # body / heading font family (default: system font, San Francisco)
code_font = "JetBrains Mono"  # code font family (default: SF Mono)
size = 16                     # base font size in points; `=` resets zoom to this
code_scale = 0.85             # code size relative to body
max_width = 948               # readable column width in points
detail_pane = "right"         # default side for the CSV detail pane: "right" or "bottom" (`I` switches at runtime)
pdf_mode = "scroll"           # PDF: "scroll" (continuous) or "page" (one page at a time; `p` switches at runtime)
toc = "closed"                # Markdown table of contents: "closed" or "open" (`t` switches at runtime)
close_empty = "window"        # `q` / ⌘W on a window with no tabs: "window" (close it), "keep" (leave it open), "quit" (quit viw)
```

The file is TOML (read with [TOMLDecoder](https://github.com/dduan/TOMLDecoder)), so strings are quoted. A file
that does not parse is not used at all: what was in force stays, and a toast gives the line. A value that makes no
sense (an unknown setting, a choice that does not exist, a key that cannot be bound) is left out, said so, and the
rest applies. `viw --check-config` prints the same complaints and exits non-zero when there are any.

### Keys

Every key can be changed in `[keys]`: the key on the left, the action on the right. Only what is written
overrides the defaults.

```toml
[keys]                  # every view
x = "close-tab"
"=" = "zoom-in"
ctrl-e = "none"         # take a default away
cmd-k = "reload"        # a ⌘ key bound to a menu action becomes that menu item's shortcut

[keys.text]             # one view: wins over [keys] there
t = "none"
T = "toggle-toc"

[keys.table.visual]     # a state of a view
M = "copy-markdown"

[keys.help]             # the ? overlay has its own keys
x = "close"

[keys.s]                # a key prefix: what is inside continues it
s = "sort"              # ss
v = "visual-cells"      # sv
```

- **Sections**: `[keys]` is shared by all document views. The views are `text`, `table`, `json`, `archive`, `pdf`,
  `image`, `diagram` and `media`; their states `text.toc` (the contents pane), `table.visual`, `table.pane` (the
  detail pane) and `pdf.overview`. `help` (the `?` overlay), `picker`, `empty` (a window with no tabs) and `menu`
  (the menu bar) stand on their own. A key is looked up in the most specific section first. In `picker` only keys
  that do not type a character can be bound (the letters go to its input).
- **Keys**: modifiers are spelled `cmd-` `ctrl-` `alt-` `shift-` (`cmd-shift-r`), so most keys need no quotes; vim's
  `<C-e>` / `<D-k>` / `<S-Tab>` and the symbols `⌘` `⌃` `⌥` `⇧` are read too. A sequence is written in one go (`gg`,
  `]]`, `ctrl-ww`); other keys go by name: `<space>` `<enter>` `<esc>` `<tab>` `<up>` `<down>` `<left>` `<right>`
  `<home>` `<end>` `<pageup>` `<pagedown>` `<backspace>` `<delete>`. A capital letter is the key with Shift.
- **Prefixes**: a table under `[keys]` (or under a view's section, `[keys.text.s]`) whose name is not a section is
  a key prefix of one or two keys, and its entries continue it. Declaring it frees the key itself: with `[keys.s]`,
  `s` alone no longer sorts (bind `ss` to `"sort"` to keep it within reach).
- **Counts** (`5j`, `3gt`, `50G`) work before any key and are not bindings: digits cannot be bound, except `0` alone.
- **`"none"`** unbinds. A key cannot be bound while another binding of the same section starts with it (`g` and
  `gg`): set the longer ones to `"none"` first.
- [`examples/config.default.toml`](examples/config.default.toml) is the defaults written out as a config file
  (`viw --default-config` prints it): every setting and every key, to copy from.
- `viw --actions` lists the action names, `viw --keys` every key in force in the form the config takes, and the
  `?` help, the menu bar and `viw -h` show the keys as they are after your changes.

Not configurable yet: what is typed into a find / filter field (Enter, Esc) and the letters of the link hints.

## Layout

| Path | What |
|------|------|
| `Sources/viw/main.swift` | app delegate, menu bar, CLI parsing |
| `Sources/viw/ViewerWindow.swift` | window, in-window tab bar, tab switching / closing |
| `Sources/viw/Document.swift` | `Source` / `FileKind`, the `DocumentView` protocol, and `DocumentController` (one tab: file, theme, watcher, vim commands) |
| `Sources/viw/TextDocumentView.swift` | `DocumentView` for text: rendering, async highlighting, link handling, scrolling, find, snapshot |
| `Sources/viw/TableDocumentView.swift` | `DocumentView` for tables (CSV / xlsx / SQLite): NSTableView grid, row cursor, search bar, TSV copy, sheet bar |
| `Sources/viw/PDFDocumentView.swift` | `DocumentView` for PDFs: PDFKit, find, zoom, rotate |
| `Sources/viw/ImageDocumentView.swift` | `DocumentView` for images: fit / zoom / rotate, ImageIO frame playback for animated images; draw.io pages via `Drawio` |
| `Sources/viw/Drawio.swift` | draw.io file → pages → cells (compressed pages inflated), layout (absolute bounds, edge routing) and Core Graphics rendering |
| `Sources/viw/MediaDocumentView.swift` | `DocumentView` for video / audio: AVPlayerView with vim transport keys |
| `Sources/viw/CSV.swift` | RFC 4180 parser with delimiter and encoding detection |
| `Sources/viw/ZipArchive.swift` | dependency-free zip reader (central directory, stored / deflate via Compression, CRC-32) for xlsx |
| `Sources/viw/ArchiveDocumentView.swift` | `DocumentView` for zip archives: NSOutlineView tree, details / preview pane, find, vim keys |
| `Sources/viw/Archive.swift` | `ArchiveBrowser` / `ArchiveNode`: a zip as a tree, text preview, extraction of one entry for a tab |
| `Sources/viw/XLSX.swift` | `Workbook`: sheets / shared strings / styles from the OOXML parts, number-format spelling, byte-level XML scanner |
| `Sources/viw/Formula.swift` | xlsx formula tokenizer / evaluator (references, whole columns / rows, defined names, arithmetic, 38 functions) |
| `Sources/viw/SQLite.swift` | `SheetSource` (what the sheet bar switches between) and `SQLiteDatabase` over the system sqlite3 |
| `Sources/viw/XMLTree.swift` | small XMLParser-backed DOM for the OOXML parts read whole (Word body) |
| `Sources/viw/DOCX.swift` | Word body → Markdown (headings, runs, lists, tables, links, pictures) |
| `Sources/viw/PPTX.swift` | PowerPoint slides → Markdown (one section per slide: title, bullets, tables, pictures, notes) |
| `Sources/viw/Notebook.swift` | Jupyter notebook → Markdown (cells, outputs, pictures) |
| `Sources/viw/RichDocument.swift` | doc / odt / rtf / rtfd through NSAttributedString's importers, restyled for the theme |
| `Sources/viw/VimKeys.swift` | `ViewerCommands`: what a view can be asked to do |
| `Sources/viw/KeyBindings.swift` | keys as data: key notation, the actions by name, the default tables per view and state with the config's `[keys]` on top, and `VimKeyMap`, which turns key presses (counts, sequences) into actions |
| `Sources/viw/Fuzzy.swift` | fuzzy matching for the picker: fzf-style scoring and the matched positions, pure functions |
| `Sources/viw/Picker.swift` | the picker overlay: input, candidate list, matching off the main thread, its own keys (`[keys.picker]`) |
| `Sources/viw/PickerSources.swift` | where a picker's candidates come from: files (git or a directory walk), tabs, recent files; the recent-files store |
| `Sources/viw/KeyHelp.swift` | the key bindings as data (keys as ways × counterparts × sequences, an action and a note) for the `?` overlay, the Help menu and `viw -h`, and the overlay that draws them as key caps |
| `Sources/viw/Toast.swift` | the short-lived "Copied …" pill |
| `Sources/viw/SingleInstance.swift` | CFMessagePort hand-off from a second `viw` process to the running one |
| `Sources/viw/VimTextView.swift` | read-only text view (centered column) that feeds keys to the vim key map |
| `Sources/viw/Renderer.swift` | swift-markdown AST → `NSAttributedString` (blocks are `NSTextTable` cells) |
| `Sources/viw/MermaidRenderer.swift` | ` ```mermaid ` blocks: mermaid.js in an offscreen `WKWebView`, each diagram cut out as a PDF; cache by source, theme and width |
| `Sources/viw/Mermaid/` | the vendored `mermaid.min.js`, the page that runs it, and `THIRD_PARTY_LICENSES.txt` for what it bundles (`scripts/update-mermaid.py VERSION` refreshes both) |
| `Sources/viw/Highlighter.swift` | fence language → tree-sitter grammar, `highlights.scm` queries, capture spans |
| `Sources/viw/JSONPretty.swift` | order-preserving JSON re-indenter (JSONSerialization only validates) |
| `Sources/viw/TOC.swift` | Markdown table of contents: the heading tree, GitHub-style anchors, and the pane that shows it |
| `Sources/viw/JSONTree.swift` | strict JSON parser into a tree that keeps key order and number spelling; jq paths, previews, array of objects → table |
| `Sources/viw/JSONDocumentView.swift` | JSON / JSON Lines as a foldable tree (NSOutlineView) with a value pane |
| `Sources/viw/Theme.swift` | fonts, sizes, dynamic colors and the syntax color palette |
| `Sources/viw/Config.swift` | `~/.config/viw/config.toml` (TOML): settings, `[keys]`, and what is wrong with the file |
| `Sources/viw/FileWatcher.swift` | kqueue file watcher that survives atomic saves and notices a file that appears later (documents, the config) |
| `.github/workflows/` | CI: `test.yml` runs the tests on PRs and main, `release.yml` builds the zip for a `v*` tag; `dependabot.yml` bumps the actions weekly and the SwiftPM lock monthly |

Debug helpers: `viw --unzip archive.zip [entry]` lists an archive's entries or writes one to stdout; `viw --xlsx book.xlsx [N | name]`
lists a workbook's sheets or writes one as TSV (`--formulas` appends `{=…}` to cells that have a formula). `viw --markdown file.docx|file.pptx|file.ipynb`
prints the Markdown a Word file or notebook is rendered from. `viw --drawio file.drawio [N out.png]` lists a diagram's pages
or renders page N to a PNG (`VIW_DARK=1` for the dark appearance).
Environment variables (wrapped by `mise r snapshot`): `VIW_TIMING=1` prints parse / render / layout /
highlight-query times and scroll offsets to stderr, `VIW_SNAPSHOT=out.png` renders the whole document to a PNG and exits (`VIW_SNAPSHOT_WIDTH=700`,
`VIW_DARK=1` to vary).

## License

MIT. The bundled mermaid.js and the packages inside it keep their own licenses (MIT, ISC, BSD-3-Clause, Apache-2.0,
and EPL-2.0 for elkjs): see [`Sources/viw/Mermaid/THIRD_PARTY_LICENSES.txt`](Sources/viw/Mermaid/THIRD_PARTY_LICENSES.txt),
which is also inside `viw.app`. viw links [swift-markdown](https://github.com/swiftlang/swift-markdown) (Apache-2.0),
[CodeEditLanguages](https://github.com/CodeEditApp/CodeEditLanguages) with tree-sitter (MIT) and
[TOMLDecoder](https://github.com/dduan/TOMLDecoder) (MIT).
