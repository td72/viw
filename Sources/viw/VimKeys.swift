import AppKit

/// Actions a content view forwards to its owner (the document controller).
protocol ViewerCommands: AnyObject {
    func scrollLines(_ n: Int)
    func scrollHalfPages(_ n: Int)
    func scrollPages(_ n: Int)
    func scrollHorizontal(_ n: Int)
    func scrollToTop()
    func scrollToBottom()
    func scrollToPercent(_ percent: Int)
    func find()
    /// `f`: filter rows (tables) / link hints (text); `⌃f` / Space / PgDn page forward instead.
    func filter()
    /// `F`: link hints whose link opens in a new tab (text).
    func followLinkInNewTab()
    /// `s` / `S`: sort rows / restore file order (tables).
    func sortRows()
    func unsortRows()
    func findNext(reverse: Bool)
    func copySelection()
    /// `Y`: the whole line / row (tables: the row as TSV; `y` is the cell).
    func copyRow()
    /// `C`: the whole column under the cursor (tables).
    func copyColumn()
    /// `za` / `zo` / `zc`, `e` / `c`, `zR` / `zM`: folds in a tree (JSON).
    func fold(_ action: FoldAction)
    /// `J` / `K`: the next / previous sibling in a tree, skipping what is inside (JSON).
    func moveSibling(_ n: Int)
    /// Which table of `KeyBindings` the keys are read from: the view and its state
    /// (`.text`, `.tableVisual`, `.pdfOverview`); `.all` is the keys every view shares.
    var keyScope: KeyScope { get }
    /// `]]` / `[[`: the next / previous heading (`3]]`: three on).
    func moveHeading(_ n: Int)
    /// `v` / `V` / `⌃v`: visual mode in a table — select a block of cells / whole rows / whole
    /// columns; `y` copies it as TSV, `Y` with the header row.
    func toggleVisual(_ mode: VisualMode)
    /// `m` in visual mode: the selection as a Markdown table; false where there is none (→ mute).
    func copyMarkdown() -> Bool
    func clearSelection()
    /// `.`: show / hide the detail pane (tables: the selected row in full).
    func toggleDetail()
    /// Enter / `i`: into the pane (tables, a Markdown contents pane) — or whatever Enter does
    /// in the view: open the zip entry, fold the JSON value, go to the heading.
    func switchPane()
    /// `⌃w` + `w` / `p` / `h` / `j` / `k` / `l`: move the keyboard between the main view and
    /// its pane, as vim moves between windows. Only the focus moves; nothing is activated.
    func focusPane(_ direction: PaneDirection)
    /// `I`: move the detail pane between the right side and the bottom.
    func togglePanePosition()
    /// `p`: PDF page view ⇄ continuous scrolling.
    func togglePageMode()
    /// `t`: PDF page overview (a grid of thumbnails) ⇄ the document.
    func toggleThumbnails()
    /// `]` / `[`: next / previous sheet (xlsx).
    func selectSheet(offset: Int)
    /// `?`: the key list for the current view.
    func showHelp()
    /// Open a picker: files, the open tabs, recent files.
    func pick(_ kind: PickerKind)
    /// Space: play / pause where the view plays something (animated images, media); false → page down.
    func togglePlayback() -> Bool
    /// `m`: mute / unmute (media).
    func toggleMute()
    func reload()
    /// `R`: rotate counter-clockwise (PDF / images; `r` rotates clockwise there instead of reloading).
    func rotateBack()
    func openFile()
    func closeWindow()
    func selectTab(offset: Int)
    func selectTab(index: Int)
    func zoom(_ delta: Int)
    func resetZoom()
    /// `H` / `⌃o`, `L`: back / forward through the links followed in this tab (`3H`: three steps).
    func goBack(_ n: Int)
    func goForward(_ n: Int)
    /// A two-finger swipe back / forward, sliding the pages like Safari: `swipeBegan` goes
    /// there at once (false: nowhere to go), `swipeMoved` follows the fingers (0 … 1) and
    /// `swipeEnded` settles it — a swipe that was not completed returns to where it began.
    func swipeBegan(back: Bool) -> Bool
    func swipeMoved(_ progress: CGFloat)
    func swipeEnded(completed: Bool)
}

extension ViewerCommands {
    // Only the document controller slides pages.
    func swipeBegan(back: Bool) -> Bool { false }
    func swipeMoved(_ progress: CGFloat) {}
    func swipeEnded(completed: Bool) {}

    func followLinkInNewTab() {} // only the document controller has links to follow
    // The grid only; the detail pane selects text with the mouse.
    func toggleVisual(_ mode: VisualMode) {}
    func copyMarkdown() -> Bool { false }
    func copyColumn() {}
    // Trees only.
    func fold(_ action: FoldAction) {}
    func moveSibling(_ n: Int) {}
    func focusPane(_ direction: PaneDirection) {} // views whose pane takes the keyboard
    var keyScope: KeyScope { .all }
    func moveHeading(_ n: Int) {}
}

/// What the fold keys do to a tree: to the node under the cursor, to it and everything inside
/// it, or to the whole tree (`openAll(depth: 2)`: two levels open, the rest folded).
enum FoldAction {
    case toggle, open, close
    case openSubtree, closeSubtree
    case openAll(depth: Int?), closeAll
}

/// What a picker lists. One picker has them all: the first character of its input says
/// which (`@` the tabs, `!` the files opened lately, `#` the places in the document on show:
/// headings, sheets, pages, entries, `>` what viw can do), and with none of them it is the files.
enum PickerKind: CaseIterable {
    case files, tabs, recent, places, commands

    /// What the input starts with for this one; nil for the one that needs nothing.
    var prefix: Character? {
        switch self {
        case .files: return nil
        case .tabs: return "@"
        case .recent: return "!"
        case .places: return "#"
        case .commands: return ">"
        }
    }

    /// In the hint under an empty input: "@ tabs".
    var label: String {
        switch self {
        case .files: return "files"
        case .tabs: return "tabs"
        case .recent: return "recent files"
        case .places: return "places in this document"
        case .commands: return "commands"
        }
    }

    /// The list an input is for, and the query in it (what follows the prefix).
    static func parse(_ input: String) -> (kind: PickerKind, query: String) {
        if let first = input.first, let kind = allCases.first(where: { $0.prefix == first }) { return (kind, String(input.dropFirst())) }
        return (.files, input)
    }
}

/// Where `⌃w` sends the keyboard: the other pane (there are two: `next` and `previous` are
/// the same move), or the one in a direction, if there is one that way.
enum PaneDirection { case next, previous, left, right, up, down }

/// What a visual selection in a table is made of.
enum VisualMode { case cells, rows, columns }
