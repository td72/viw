import AppKit

/// The key bindings as data: the `?` overlay, Help › Keyboard Shortcuts and `viw -h` all
/// print from here, so there is one list to keep in step with `VimKeyMap`.
enum KeyHelp {
    /// One line of the help: the keys, what they do, and a note for the small print.
    struct Entry {
        /// The actions the line is about (`scroll-down`, `scroll-up`): its keys are whatever
        /// is bound to them where the section applies, so a remapped key shows as remapped.
        let actions: [KeyAction]
        /// Keys spelled out instead, for what is not one action (`50 G`, `3 g t`).
        let literal: [[[String]]]
        /// What to do when it is not a key: "click a link".
        let plain: String?
        let action: String
        let note: String?

        /// `Entry(do: [.scrollDown, .scrollUp], "Line down / up")`.
        init(do actions: [KeyAction], _ action: String, _ note: String? = nil) {
            self.actions = actions
            literal = []
            plain = nil
            self.action = action
            self.note = note
        }

        /// Keys as written: `|` between the ways, ` / ` between counterparts, a space between
        /// the keys of a sequence — `"3 g t | ⌘3"`.
        init(_ keys: String, _ action: String, _ note: String? = nil) {
            actions = []
            literal = keys.components(separatedBy: " | ").map { way in
                way.components(separatedBy: " / ").map { $0.split(separator: " ").map(String.init) }
            }
            plain = nil
            self.action = action
            self.note = note
        }

        init(plain: String, _ action: String, _ note: String? = nil) {
            actions = []
            literal = []
            self.plain = plain
            self.action = action
            self.note = note
        }

        /// The keys as ways (`j / k`, `⌃e / ⌃y`), each a list of counterparts (`j`, `k`), each
        /// a sequence of key caps (`g`, `g`): the first key of every action together, then
        /// their second keys, and so on, three ways at most. Empty when nothing is bound.
        func groups(scope: KeyScope, bindings: KeyBindings = .shared) -> [[[String]]] {
            guard !actions.isEmpty else { return literal }
            let keys = actions.map { bindings.keys(for: $0, scope: scope).map { $0.map(\.display) } }
            let ways = min(3, keys.map(\.count).max() ?? 0)
            return (0..<ways).map { i in keys.compactMap { $0.indices.contains(i) ? $0[i] : nil } }
        }

        /// The keys on one line, as `viw -h` prints them: `gg / G   Home / End`.
        func keysText(scope: KeyScope, bindings: KeyBindings = .shared) -> String {
            plain ?? groups(scope: scope, bindings: bindings).map { $0.map { $0.joined() }.joined(separator: " / ") }.joined(separator: "   ")
        }

        /// Nothing to show: every key of the line has been unbound.
        func isUnbound(scope: KeyScope, bindings: KeyBindings = .shared) -> Bool {
            plain == nil && groups(scope: scope, bindings: bindings).isEmpty
        }
    }

    struct Section {
        let title: String
        /// The key table its entries are read from; nil: the scope of the view on show
        /// (the keys every view shares, as that view has them).
        let scope: KeyScope?
        let entries: [Entry]

        init(title: String, scope: KeyScope? = nil, entries: [Entry]) {
            self.title = title
            self.scope = scope
            self.entries = entries
        }
    }

    /// The sections with only the entries that mention `query` (in the keys, the action or
    /// the note); a section whose title matches keeps all of its entries.
    static func filter(_ sections: [Section], _ query: String, scope: KeyScope = .all) -> [Section] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return sections }
        return sections.compactMap { s in
            if s.title.lowercased().contains(q) { return s }
            let hits = s.entries.filter { e in
                [e.keysText(scope: s.scope ?? scope), e.action, e.note ?? ""].contains { $0.lowercased().contains(q) }
            }
            return hits.isEmpty ? nil : Section(title: s.title, scope: s.scope, entries: hits)
        }
    }

    /// Every view.
    static let common: [Section] = [
        Section(title: "Move", entries: [
            Entry(do: [.scrollDown, .scrollUp], "Line down / up"),
            Entry(do: [.halfPageDown, .halfPageUp], "Half page down / up"),
            Entry(do: [.pageDown, .pageUp], "Page down / up"),
            Entry(do: [.goTop, .goBottom], "Top / bottom"),
            Entry("50 G", "Go to 50 %", "a count before the bottom key"),
            Entry(do: [.scrollLeft, .scrollRight], "Sideways", "tables: the column cursor"),
            Entry(do: [.scrollFarLeft, .scrollFarRight], "Far left / right"),
            Entry(plain: "5j, 3d, …", "Counts work with every motion"),
        ]),
        Section(title: "Find & copy", entries: [
            Entry(do: [.find], "Find", "incremental; Esc goes back"),
            Entry(do: [.findNext, .findPrevious], "Next / previous match"),
            Entry(do: [.copy], "Copy the selection", "tables: the cell"),
            Entry(do: [.clear], "Clear count, selection, filter"),
        ]),
        Section(title: "Tabs & window", entries: [
            Entry(do: [.nextTab, .previousTab], "Next / previous tab"),
            Entry(do: [.goTab], "Next tab", "with a count, that tab: 3gt"),
            Entry(do: [.tab1, .lastTab], "Tab 1 … / the last tab", "⌘1 – ⌘8, ⌘9"),
            Entry(do: [.open], "Open a file in a new tab"),
            Entry(do: [.closeTab], "Close the tab", "the last one leaves the window empty; again closes it"),
            Entry(do: [.reload], "Reload", "PDF / images: rotate instead"),
            Entry(do: [.zoomIn, .zoomOut], "Zoom in / out"),
            Entry(do: [.zoomReset], "Reset the zoom"),
            Entry(do: [.help], "This help", "/ filters it"),
        ]),
    ]

    /// The picker: what opens it and the keys inside.
    static let pickers = Section(title: "Picker", scope: .all, entries: [
        Entry(do: [.pickFile], "Open a file by name", "under the document's directory, or its git repository"),
        Entry(plain: "@", "… the open tabs instead", "as the first character of the input"),
        Entry(plain: "!", "… the files opened lately instead"),
        Entry(do: [.pickPlace], "Go to a place in the document", "a heading, sheet, table, page or entry; `#` in the picker"),
        Entry(plain: ">", "… what viw can do instead", "find an action by name and run it"),
    ])

    static let pickerKeys = Section(title: "In a picker", scope: .picker, entries: [
        Entry(plain: "type", "Narrow the list down", "fuzzy; words separated by spaces must all match; a capital makes a word case-sensitive"),
        Entry(do: [.nextItem, .previousItem], "Next / previous"),
        Entry(do: [.accept], "Open it", "a file: in this tab"),
        Entry(do: [.acceptNewTab], "Open it in a new tab"),
        Entry(do: [.clearInput], "Clear the input"),
        Entry(do: [.togglePreview], "Show / hide the preview", "the selected file beside the list; remembered"),
        Entry(do: [.previewDown, .previewUp], "Scroll the preview"),
        Entry(do: [.close], "Close"),
    ])

    static let text = Section(title: "Text", scope: .text, entries: [
        Entry(plain: "click a link", "Follow the link", "files viw can show open in this tab; others in their app"),
        Entry(plain: "⌘-click a link", "Open it in a new tab"),
        Entry(do: [.back, .forward], "Back / forward", "through the links followed in this tab; 3H: three back"),
        Entry(plain: "swipe → / ←", "Back / forward", "two fingers on the trackpad"),
        Entry(do: [.filter, .linkHintsNewTab], "Link hints", "type a label to follow the link / to open it in a new tab; Esc cancels"),
        Entry(plain: "⌘F", "The system find bar", "same as find"),
    ])

    static let toc = Section(title: "Table of contents", scope: .text, entries: [
        Entry(do: [.overview], "Show the headings and move into them", "again closes; remembered"),
        Entry(do: [.nextHeading, .previousHeading], "Next / previous heading", "without the pane; 3]]: three on"),
        Entry(do: [.switchPane], "Into the pane"),
        Entry(do: [.focusNext], "Between the text and the pane"),
        Entry(do: [.focusLeft, .focusDown, .focusUp, .focusRight], "To the pane (or the text) that lies left / below / above / right"),
        Entry(do: [.togglePane], "Show / hide the pane"),
        Entry(do: [.panePosition], "Pane on the right / at the bottom"),
    ])

    static let tocPane = Section(title: "In the contents pane", scope: .textTOC, entries: [
        Entry(do: [.scrollDown, .scrollUp], "Move"),
        Entry(do: [.switchPane], "Go to the heading"),
        Entry(do: [.scrollLeft, .scrollRight], "Fold / unfold"),
        Entry(do: [.foldOpenAll, .foldCloseAll], "Unfold / fold all"),
        Entry(do: [.find], "Filter the headings"),
        Entry(do: [.clear], "Back to the text"),
    ])

    static let table = Section(title: "Table", scope: .table, entries: [
        Entry(do: [.scrollLeft, .scrollRight], "Column cursor", "the cell copied and the column sorted by"),
        Entry(do: [.filter], "Filter rows", "Enter keeps the filter, Esc clears it"),
        Entry(do: [.sort, .unsort], "Sort by the cursor column / file order", "sort again: reverse"),
        Entry(plain: "click a header", "Sort by that column"),
        Entry(do: [.copy, .copyRow, .copyColumn], "Copy the cell / row / column", "the row as TSV; the column one cell per line"),
        Entry(do: [.visualCells, .visualRows, .visualColumns], "Visual mode: cells / rows / columns", "select with the movement keys; Esc leaves"),
        Entry(do: [.switchPane], "Into the detail pane"),
        Entry(do: [.focusNext], "Between the grid and the pane"),
        Entry(do: [.focusLeft, .focusDown, .focusUp, .focusRight], "To the pane (or the grid) that lies left / below / above / right"),
        Entry(do: [.togglePane], "Show / hide the pane"),
        Entry(do: [.panePosition], "Pane on the right / at the bottom"),
    ])

    static let tableVisual = Section(title: "In visual mode", scope: .tableVisual, entries: [
        Entry(do: [.copy], "Copy as TSV"),
        Entry(do: [.copyRow], "Copy as TSV with the header row"),
        Entry(do: [.copyMarkdown], "Copy as a Markdown table"),
        Entry(do: [.copyColumn], "Copy the selected columns in full"),
    ])

    static let tablePane = Section(title: "In the detail pane", scope: .tablePane, entries: [
        Entry(do: [.scrollDown, .scrollUp], "Next / previous field"),
        Entry(do: [.scrollLeft, .scrollRight], "Next / previous row"),
        Entry(do: [.sort], "Sort by the field"),
        Entry(do: [.copy], "Copy the field"),
        Entry(do: [.clear], "Back to the grid"),
    ])

    static let json = Section(title: "JSON / JSON Lines", scope: .json, entries: [
        Entry(do: [.scrollDown, .scrollUp], "Move through the tree"),
        Entry(do: [.scrollLeft, .scrollRight], "Fold / unfold", "on a folded value: to its parent; on an open one: step in"),
        Entry(do: [.foldToggle], "Fold or unfold", "Space does not page here"),
        Entry(do: [.switchPane], "Fold or unfold"),
        Entry(do: [.foldOpen, .foldClose], "Unfold / fold"),
        Entry(do: [.foldOpenRecursive, .foldCloseRecursive], "Unfold / fold with everything inside"),
        Entry(do: [.foldOpenAll, .foldCloseAll], "Unfold / fold the whole tree", "2zR: two levels open, the rest folded"),
        Entry(do: [.nextSibling, .previousSibling], "Next / previous sibling", "past whatever is open; 3J: three on"),
        Entry(do: [.find], "Find in keys and values"),
        Entry(do: [.copy, .copyRow], "Copy the value / its jq path", "a string's text, an object or array as JSON; .items[2].id"),
        Entry(do: [.overview], "The array of objects here as a table", "sort, filter, visual mode; again: back to the tree"),
        Entry(do: [.pageMode], "Pretty-printed text ⇄ the tree"),
        Entry(do: [.togglePane], "Show / hide the pane", "the value in full"),
        Entry(do: [.panePosition], "Pane on the right / at the bottom"),
    ])

    /// JSON while it is shown as text or as a table.
    static let jsonViews = Section(title: "JSON", entries: [
        Entry(do: [.pageMode], "Pretty-printed text ⇄ the tree"),
        Entry(do: [.overview], "Table ⇄ the tree"),
    ])

    static let archive = Section(title: "Zip", scope: .archive, entries: [
        Entry(do: [.scrollDown, .scrollUp], "Move through the tree"),
        Entry(do: [.scrollLeft, .scrollRight], "Fold / unfold", "or go to the parent / step in"),
        Entry(do: [.switchPane], "Open the file in a new tab", "extracted to a temporary folder; folders fold / unfold"),
        Entry(do: [.find], "Find an entry by path"),
        Entry(do: [.copy], "Copy the entry's path"),
        Entry(do: [.togglePane], "Show / hide the pane", "details, the start of a text entry"),
        Entry(do: [.panePosition], "Pane on the right / at the bottom"),
    ])

    static let sheets = Section(title: "Sheets / tables", scope: .table, entries: [
        Entry(do: [.nextSheet, .previousSheet], "Next / previous sheet or table", "3]: three ahead; wraps; ⌘] / ⌘[ too"),
        Entry(plain: "click a sheet", "Show it", "in the bar under the grid"),
    ])

    static let pdf = Section(title: "PDF", scope: .pdf, entries: [
        Entry(do: [.pageMode], "Page view ⇄ continuous scrolling", "page view: one page at a time"),
        Entry(do: [.overview], "Page overview", "move with the motion keys, Enter opens the page, Esc goes back"),
        Entry(do: [.goTop, .goBottom], "First / last page"),
        Entry(do: [.reload, .rotateLeft], "Rotate clockwise / counter-clockwise"),
        Entry(do: [.zoomIn, .zoomOut], "Zoom in / out"),
        Entry(do: [.zoomReset], "Fit to width"),
        Entry(do: [.find], "Find", "every hit is highlighted"),
    ])

    static let image = Section(title: "Image", scope: .image, entries: [
        Entry(do: [.reload, .rotateLeft], "Rotate clockwise / counter-clockwise"),
        Entry(do: [.zoomIn, .zoomOut], "Zoom in / out"),
        Entry(do: [.zoomReset], "Fit to the window"),
        Entry(do: [.copy], "Copy the image", "animated: the frame shown"),
        Entry(do: [.playPause], "Pause / play", "animated GIF / WebP / PNG"),
        Entry(do: [.findNext, .findPrevious], "Next / previous frame", "animated; pauses"),
    ])

    static let diagram = Section(title: "draw.io", scope: .diagram, entries: [
        Entry(do: [.nextSheet, .previousSheet], "Next / previous page", "3]: three ahead; wraps; ⌘] / ⌘[ too"),
    ])

    static let media = Section(title: "Video / audio", scope: .media, entries: [
        Entry(do: [.playPause], "Play / pause", "at the end: from the top"),
        Entry(do: [.scrollDown, .scrollUp], "Seek 5 s"),
        Entry(do: [.halfPageDown, .halfPageUp], "Seek 30 s"),
        Entry(do: [.pageDown, .pageUp], "Seek 1 min"),
        Entry(do: [.scrollLeft, .scrollRight], "One frame back / on", "pauses"),
        Entry(do: [.scrollFarLeft, .scrollFarRight], "Start / end"),
        Entry(do: [.zoomIn, .zoomOut], "Volume"),
        Entry(do: [.zoomReset], "Volume 100 %"),
        Entry(do: [.mute], "Mute"),
        Entry(do: [.reload, .rotateLeft], "Rotate the video"),
        Entry(do: [.copy], "Copy the file"),
    ])

    /// A window with no tabs.
    static let emptyWindow = Section(title: "Empty window", scope: .empty, entries: [
        Entry(do: [.open], "Open a file"),
        Entry(do: [.pickFile], "Open a file by name"),
        Entry(do: [.help], "This help"),
        Entry(do: [.closeTab], "Close the window", "close_empty in the config decides"),
    ])

    /// The `?` overlay itself.
    static let helpKeys = Section(title: "In this help", scope: .help, entries: [
        Entry(do: [.scrollDown, .scrollUp], "Scroll"),
        Entry(do: [.filter], "Filter", "by key or description; Enter keeps, Esc clears"),
        Entry(do: [.close], "Close"),
    ])

    /// Every section there is, for `viw -h`.
    static let all: [Section] = common + [pickers, pickerKeys, text, toc, tocPane, json, jsonViews, table, tableVisual, tablePane, sheets, archive, pdf, image, diagram, media, emptyWindow, helpKeys]

    /// `viw -h`.
    static func plainText(_ sections: [Section], bindings: KeyBindings = .shared) -> String {
        var out = ""
        for s in sections {
            let scope = s.scope ?? .all
            let entries = s.entries.filter { !$0.isUnbound(scope: scope, bindings: bindings) }
            guard !entries.isEmpty else { continue }
            out += "  \(s.title)\n"
            let w = entries.map { $0.keysText(scope: scope, bindings: bindings).count }.max() ?? 0
            for e in entries {
                out += "    " + e.keysText(scope: scope, bindings: bindings).padding(toLength: w + 3, withPad: " ", startingAt: 0) + e.action + (e.note.map { " (\($0))" } ?? "") + "\n"
            }
            out += "\n"
        }
        return out
    }
}

/// The `?` overlay: dims the content and shows the keys in a centered card — the current
/// view's own first, then the common ones — as key caps in one to three columns, scrolling
/// when the window is too small for them. `/` filters; `?`, Esc, `q`, Enter or a click
/// outside closes it.
final class HelpOverlay: NSView {
    var onClose: (() -> Void)?
    private let card = CardView()
    private let header = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "")
    private let rule = NSBox()
    private let scroll = NSScrollView()
    private let content = HelpContentView()
    private let blocks: [HelpContentView.Block]
    /// nil: no filter. While `typing`, keys go into it.
    private var query: String?
    private var typing = false
    private var keys = VimKeyMap()

    private static let pad: CGFloat = 24
    private static let headerHeight: CGFloat = 46
    private static let columnWidth: CGFloat = 420
    private static let columnGap: CGFloat = 36

    /// `scope`: the key table of the view on show, for the sections every view shares.
    init(title: String, sections: [KeyHelp.Section], viewSections: [KeyHelp.Section], scope: KeyScope = .all) {
        // A line whose keys have all been unbound is left out, and a section with none left too.
        func block(_ section: KeyHelp.Section, own: Bool) -> HelpContentView.Block? {
            let s = section.scope ?? scope
            let entries = section.entries.filter { !$0.isUnbound(scope: s) }
            return entries.isEmpty ? nil : .init(section: KeyHelp.Section(title: section.title, scope: s, entries: entries), own: own)
        }
        blocks = viewSections.compactMap { block($0, own: true) }
            + (sections + [KeyHelp.pickers, KeyHelp.pickerKeys, KeyHelp.helpKeys]).compactMap { block($0, own: false) }
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        wantsLayer = true

        card.wantsLayer = true
        card.shadow = {
            let s = NSShadow()
            s.shadowColor = NSColor.black.withAlphaComponent(0.3)
            s.shadowBlurRadius = 24
            s.shadowOffset = NSSize(width: 0, height: -8)
            return s
        }()
        addSubview(card)

        header.stringValue = title
        header.font = .systemFont(ofSize: 15, weight: .semibold)
        header.lineBreakMode = .byTruncatingMiddle
        hint.font = .systemFont(ofSize: 11)
        hint.alignment = .right
        rule.boxType = .separator
        scroll.documentView = content
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        for v in [header, hint, rule, scroll] as [NSView] { card.addSubview(v) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        arrange()
    }

    /// Size the card for all the keys (so it does not jump while a filter narrows them down),
    /// then lay out what the filter leaves.
    private func arrange() {
        let pad = Self.pad
        let availableWidth = max(240, bounds.width - 48 - pad * 2)
        let availableHeight = max(120, bounds.height - 64 - Self.headerHeight - pad)
        let columnWidth = min(Self.columnWidth, availableWidth)
        let most = max(1, min(3, Int((availableWidth + Self.columnGap) / (columnWidth + Self.columnGap))))
        // As few columns as show everything without scrolling; all that fit when nothing does.
        var columns = 1
        var full = content.arrange(blocks, columns: 1, columnWidth: columnWidth, gap: Self.columnGap)
        while full.height > availableHeight, columns < most {
            columns += 1
            full = content.arrange(blocks, columns: columns, columnWidth: columnWidth, gap: Self.columnGap)
        }
        let shown: [HelpContentView.Block]
        if let query, !query.trimmingCharacters(in: .whitespaces).isEmpty {
            shown = blocks.compactMap { b in
                KeyHelp.filter([b.section], query).first.map { .init(section: $0, own: b.own) }
            }
        } else {
            shown = blocks
        }
        content.emptyMessage = shown.isEmpty ? "No key matches “\(query ?? "")”" : nil
        let size = content.arrange(shown, columns: columns, columnWidth: columnWidth, gap: Self.columnGap)

        let bodyHeight = min(full.height, availableHeight)
        let width = full.width + pad * 2
        let height = Self.headerHeight + bodyHeight + pad
        card.frame = NSRect(x: ((bounds.width - width) / 2).rounded(), y: ((bounds.height - height) / 2).rounded(), width: width, height: height)
        header.frame = NSRect(x: pad, y: height - 33, width: width * 0.55 - pad, height: 20)
        hint.frame = NSRect(x: width * 0.55, y: height - 31, width: width * 0.45 - pad, height: 16)
        rule.frame = NSRect(x: 0, y: height - Self.headerHeight, width: width, height: 1)
        // Wider than the text by most of the right padding, so the scroller has room beside it.
        scroll.frame = NSRect(x: pad, y: pad / 2, width: full.width + pad - 4, height: bodyHeight + pad / 2 - 12)
        content.frame = NSRect(x: 0, y: 0, width: full.width, height: max(size.height, scroll.contentSize.height))
        content.needsDisplay = true
        updateHint()
    }

    private func updateHint() {
        if let query {
            hint.stringValue = typing ? "/\(query)▏   Enter keeps · Esc clears" : "/\(query)   Esc clears the filter"
            hint.textColor = .controlAccentColor
        } else {
            func key(_ action: KeyAction) -> String { KeyBindings.shared.keys(for: action, scope: .help).first.map { $0.map(\.display).joined() } ?? "" }
            hint.stringValue = "\(key(.filter)) filter   ·   \(key(.close)) close"
            hint.textColor = .tertiaryLabelColor
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()
    }

    // MARK: - Keys

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers ?? ""
        if typing { return type(event, chars, flags) }
        // Its own table (`[keys.help]`); whatever is not bound there is swallowed, so the
        // document does not scroll under the card.
        _ = keys.handle(event, scope: .help) { [self] action, _ in
            let page = scroll.contentSize.height
            switch action {
            case .scrollDown: scrollBy(40)
            case .scrollUp: scrollBy(-40)
            case .halfPageDown: scrollBy(page / 2)
            case .halfPageUp: scrollBy(-page / 2)
            case .pageDown: scrollBy(page - 40)
            case .pageUp: scrollBy(40 - page)
            case .goTop: scrollTo(0)
            case .goBottom: scrollTo(.greatestFiniteMagnitude)
            case .filter:
                typing = true
                query = query ?? ""
                updateHint()
            case .close: onClose?()
            case .back: escape()
            default: return false
            }
            return true
        }
    }

    /// A key while the filter is being typed.
    private func type(_ event: NSEvent, _ chars: String, _ flags: NSEvent.ModifierFlags) {
        if chars == "\u{1B}" || (flags.contains(.control) && chars == "[") {
            typing = false
            query = nil
        } else if event.specialKey == .carriageReturn || event.specialKey == .enter {
            typing = false
            if query?.isEmpty ?? true { query = nil }
        } else if event.specialKey == .delete || event.specialKey == .backspace {
            if !(query ?? "").isEmpty { query?.removeLast() }
        } else if !flags.contains(.command), !flags.contains(.control), event.specialKey == nil, let typed = event.characters, !typed.isEmpty {
            query = (query ?? "") + typed
        } else {
            return
        }
        arrange()
        scrollTo(0)
    }

    /// Esc: drop the filter first, then close.
    private func escape() {
        if query != nil {
            query = nil
            arrange()
        } else {
            onClose?()
        }
    }

    private func scrollBy(_ dy: CGFloat) { scrollTo(scroll.contentView.bounds.origin.y + dy) }

    private func scrollTo(_ y: CGFloat) {
        let limit = max(0, content.frame.height - scroll.contentSize.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, min(y, limit))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    override func cancelOperation(_ sender: Any?) { escape() }
    override func mouseDown(with event: NSEvent) { onClose?() }

    /// Opaque rounded card, so the dimmed content underneath does not show through the text.
    private final class CardView: NSView {
        override var isOpaque: Bool { false }
        override func draw(_ dirtyRect: NSRect) {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
            NSColor.controlBackgroundColor.setFill() // white (near-black in dark mode): a dialog, not a dimmed panel
            path.fill()
            NSColor.separatorColor.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        override func mouseDown(with event: NSEvent) {} // clicks on the card keep it open
    }
}

/// The body of the help card: sections in columns, each entry a row of key caps with what
/// they do beside them and the small print under that. Everything is drawn here; `arrange`
/// works out where.
final class HelpContentView: NSView {
    struct Block {
        /// With its scope filled in: the table the keys are read from.
        let section: KeyHelp.Section
        /// One of the current view's own sections: its title stands out.
        let own: Bool
        var scope: KeyScope { section.scope ?? .all }
    }

    private enum Item {
        case title(NSRect, String, own: Bool)
        case rule(NSRect)
        case cap(NSRect, String)
        case mark(NSPoint, String)          // "/" between counterparts, "·" between ways
        case text(NSRect, NSAttributedString) // the action, the note, a plain "click a link"
    }

    private var items: [Item] = []
    var emptyMessage: String?

    override var isFlipped: Bool { true }

    private static let capFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
    private static let capHeight: CGFloat = 20
    private static let actionFont = NSFont.systemFont(ofSize: 12.5)
    private static let noteFont = NSFont.systemFont(ofSize: 11)
    private static let titleFont = NSFont.systemFont(ofSize: 10.5, weight: .bold)
    private static let markFont = NSFont.systemFont(ofSize: 11)
    private static let keysWidthLimit: CGFloat = 180

    private static func capWidth(_ key: String) -> CGFloat {
        max(capHeight, ((key as NSString).size(withAttributes: [.font: capFont]).width + 11).rounded(.up))
    }

    /// The keys of an entry flowed into `width`: one line when they fit, a new line per way
    /// when they do not. Returns what to draw (relative to the row's top left) and the size.
    private static func flow(_ entry: KeyHelp.Entry, scope: KeyScope, width: CGFloat) -> (items: [Item], size: NSSize) {
        if let plain = entry.plain {
            let s = NSAttributedString(string: plain, attributes: [.font: NSFont.systemFont(ofSize: 12).italic, .foregroundColor: NSColor.secondaryLabelColor])
            let h = s.boundingRect(with: NSSize(width: width, height: 1000), options: [.usesLineFragmentOrigin]).height.rounded(.up)
            return ([.text(NSRect(x: 0, y: 2, width: width, height: h), s)], NSSize(width: min(width, s.size().width.rounded(.up)), height: max(capHeight, h + 2)))
        }
        var items: [Item] = []
        var x: CGFloat = 0, y: CGFloat = 0, widest: CGFloat = 0
        for (g, way) in entry.groups(scope: scope).enumerated() {
            var wayWidth: CGFloat = 0
            for (c, sequence) in way.enumerated() {
                wayWidth += sequence.map(capWidth).reduce(0, +) + CGFloat(sequence.count - 1) * 2 + (c > 0 ? 13 : 0)
            }
            if g > 0 {
                if x + 15 + wayWidth > width { // the next way does not fit: its own line
                    x = 0
                    y += capHeight + 4
                } else {
                    items.append(.mark(NSPoint(x: x + 5, y: y + 3), "·"))
                    x += 15
                }
            }
            for (c, sequence) in way.enumerated() {
                if c > 0 {
                    items.append(.mark(NSPoint(x: x + 4, y: y + 3), "/"))
                    x += 13
                }
                for key in sequence {
                    let w = capWidth(key)
                    items.append(.cap(NSRect(x: x, y: y, width: w, height: capHeight), key))
                    x += w + 2
                }
                x -= 2
            }
            widest = max(widest, x)
        }
        return (items, NSSize(width: widest, height: y + capHeight))
    }

    /// Work out where everything goes and return the size it takes. Sections keep their
    /// order and fill the columns evenly.
    @discardableResult
    func arrange(_ blocks: [Block], columns: Int, columnWidth: CGFloat, gap: CGFloat) -> NSSize {
        items = []
        let natural = blocks.flatMap { b in b.section.entries.map { Self.flow($0, scope: b.scope, width: .greatestFiniteMagnitude).size.width } }.max() ?? 0
        let keysWidth = min(Self.keysWidthLimit, natural, columnWidth * 0.5)
        let textX = keysWidth + 14
        let textWidth = max(60, columnWidth - textX)

        // Each section laid out at x = 0, y = 0; then placed in its column.
        let laid: [(items: [Item], height: CGFloat)] = blocks.map { block in
            var out: [Item] = [.title(NSRect(x: 0, y: 0, width: columnWidth, height: 14), block.section.title.uppercased(), own: block.own),
                               .rule(NSRect(x: 0, y: 19, width: columnWidth, height: 1))]
            var y: CGFloat = 29
            for e in block.section.entries {
                let keys = Self.flow(e, scope: block.scope, width: keysWidth)
                out += keys.items.map { Self.offset($0, x: 0, y: y) }
                let action = NSAttributedString(string: e.action, attributes: [.font: Self.actionFont, .foregroundColor: NSColor.labelColor])
                var textHeight = action.boundingRect(with: NSSize(width: textWidth, height: 1000), options: [.usesLineFragmentOrigin]).height.rounded(.up)
                out.append(.text(NSRect(x: textX, y: y + 2, width: textWidth, height: textHeight), action))
                if let note = e.note {
                    let n = NSAttributedString(string: note, attributes: [.font: Self.noteFont, .foregroundColor: NSColor.secondaryLabelColor])
                    let h = n.boundingRect(with: NSSize(width: textWidth, height: 1000), options: [.usesLineFragmentOrigin]).height.rounded(.up)
                    out.append(.text(NSRect(x: textX, y: y + 2 + textHeight + 1, width: textWidth, height: h), n))
                    textHeight += h + 1
                }
                y += max(keys.size.height, textHeight + 2) + 9
            }
            return (out, y - 9)
        }

        let sectionGap: CGFloat = 22
        let total = laid.map(\.height).reduce(0, +) + sectionGap * CGFloat(max(0, laid.count - 1))
        let target = total / CGFloat(max(1, columns))
        var column = 0
        var y: CGFloat = 0
        var tallest: CGFloat = 0
        for section in laid {
            // Start the next column when this section would mostly hang below the target.
            if y > 0, column < columns - 1, y + section.height / 2 > target {
                column += 1
                y = 0
            }
            let x = CGFloat(column) * (columnWidth + gap)
            items += section.items.map { Self.offset($0, x: x, y: y) }
            y += section.height
            tallest = max(tallest, y)
            y += sectionGap
        }
        return NSSize(width: CGFloat(columns) * columnWidth + CGFloat(columns - 1) * gap, height: tallest)
    }

    private static func offset(_ item: Item, x: CGFloat, y: CGFloat) -> Item {
        switch item {
        case .title(let r, let s, let own): return .title(r.offsetBy(dx: x, dy: y), s, own: own)
        case .rule(let r): return .rule(r.offsetBy(dx: x, dy: y))
        case .cap(let r, let s): return .cap(r.offsetBy(dx: x, dy: y), s)
        case .mark(let p, let s): return .mark(NSPoint(x: p.x + x, y: p.y + y), s)
        case .text(let r, let s): return .text(r.offsetBy(dx: x, dy: y), s)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if let emptyMessage {
            let s = NSAttributedString(string: emptyMessage, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor])
            s.draw(at: NSPoint(x: ((bounds.width - s.size().width) / 2).rounded(), y: 24))
            return
        }
        for item in items {
            switch item {
            case .title(let r, let s, let own):
                guard r.intersects(dirtyRect) else { continue }
                (s as NSString).draw(at: r.origin, withAttributes: [.font: Self.titleFont, .kern: 0.7,
                                                                   .foregroundColor: own ? NSColor.controlAccentColor : NSColor.secondaryLabelColor])
            case .rule(let r):
                NSColor.separatorColor.setFill()
                r.fill()
            case .cap(let r, let s):
                guard r.intersects(dirtyRect) else { continue }
                // A key cap: a soft face, a hairline around it and a heavier bottom edge.
                let face = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5)
                NSColor.labelColor.withAlphaComponent(0.06).setFill()
                face.fill()
                NSColor.labelColor.withAlphaComponent(0.22).setStroke()
                face.lineWidth = 1
                face.stroke()
                NSColor.labelColor.withAlphaComponent(0.16).setFill()
                NSRect(x: r.minX + 3, y: r.maxY - 1.5, width: r.width - 6, height: 1).fill()
                let size = (s as NSString).size(withAttributes: [.font: Self.capFont])
                (s as NSString).draw(at: NSPoint(x: (r.midX - size.width / 2).rounded(), y: (r.midY - size.height / 2).rounded() - 0.5),
                                     withAttributes: [.font: Self.capFont, .foregroundColor: NSColor.labelColor])
            case .mark(let p, let s):
                (s as NSString).draw(at: p, withAttributes: [.font: Self.markFont, .foregroundColor: NSColor.tertiaryLabelColor])
            case .text(let r, let s):
                guard r.intersects(dirtyRect) else { continue }
                s.draw(with: r, options: [.usesLineFragmentOrigin])
            }
        }
    }

    override func mouseDown(with event: NSEvent) {} // a click on the card keeps it open
}

private extension NSFont {
    var italic: NSFont { NSFontManager.shared.convert(self, toHaveTrait: .italicFontMask) }
}
