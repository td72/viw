import AppKit

/// How the chosen item is to be taken.
enum PickerAcceptMode {
    /// Enter: where the reader is (the current tab, for a file).
    case here
    /// `⌃t`: in a new tab, where the source can.
    case newTab
}

/// One candidate of a picker.
struct PickerItem {
    /// What the query is matched against, and the main text of the row.
    let text: String
    /// Shown dimmed after it; not matched.
    var detail: String = ""
    /// Made when the row comes on screen (main thread), not when the item is listed.
    var icon: (() -> NSImage?)?
    /// Among equally good matches, lower comes first (files viw can show before the rest).
    var priority = 0
    /// Show what choosing it would lead to, while the selection is on it (a heading: the
    /// text scrolls there). The source's `cancel` takes it back.
    var preview: (() -> Void)?
    /// The file it stands for: shown beside the list while the selection is on it.
    var file: URL?
    let accept: (PickerAcceptMode) -> Void

    init(text: String, detail: String = "", icon: (() -> NSImage?)? = nil, priority: Int = 0, preview: (() -> Void)? = nil,
         accept: @escaping (PickerAcceptMode) -> Void) {
        self.text = text
        self.detail = detail
        self.icon = icon
        self.priority = priority
        self.preview = preview
        self.accept = accept
    }
}

/// Where a picker's candidates come from. The picker itself knows nothing about files or
/// tabs: a source lists items, and each item says what choosing it does.
struct PickerSource {
    /// Shown in the empty input: "Open a file in viw/".
    let prompt: String
    /// "In a new tab" means something for its items (the hint says so).
    var offersNewTab = false
    /// What to say when the list is over and nothing is in it.
    var emptyMessage = "Nothing to choose from"
    /// Something to add to the footer about the list as it stands ("the first 50,000 files").
    var note: (() -> String?)?
    /// Its items are files to show beside the list (`PickerItem.file`).
    var previews = false
    /// What Enter does, in the hint: "open", "go".
    var verb = "open"
    /// The item the selection starts on while nothing is typed (the sheet on show, the
    /// section being read): an index into what `items` gives. Nil: the first.
    var initial: Int?
    /// The picker went away, or on to another list, without an item being chosen: undo
    /// what the previews did.
    var cancel: (() -> Void)?
    /// The candidates, in batches as they are found: the reader can type while a large
    /// directory is still being walked. The stream ends when the list is complete.
    let items: () -> AsyncStream<[PickerItem]>
}

/// The picker: a dialog in the middle of the window with an input and the candidates under
/// it, narrowed down fuzzily as the reader types (Telescope, fzf, the ⌘K palettes). Drawn
/// inside the window like the `?` help, not as a window of its own, which a tiling window
/// manager would lay out as one more tile.
final class PickerOverlay: NSView, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onClose: (() -> Void)?

    /// The list for each kind; the input's prefix says which is on show.
    private let sources: (PickerKind) -> PickerSource
    private var kind: PickerKind
    private var source: PickerSource
    private let card = CardView()
    private let field = NSTextField()
    private let rule = NSBox()
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private let footer = NSTextField(labelWithString: "")
    private let previewPane = PickerPreview()
    private var monitor: Any?
    private var loading: Task<Void, Never>?

    /// Every candidate so far, with the text taken apart for matching.
    private var items: [(item: PickerItem, candidate: Fuzzy.Candidate)] = []
    private var complete = false
    private var accepted = false
    /// What is on show: indices into `items`, best first, with the matched characters.
    private var shown: [(index: Int, positions: [Int])] = []
    private var matchCount = 0
    /// Bumped for every new query (and every new batch): an answer for an older one is dropped.
    private var generation = 0
    private let matching = DispatchQueue(label: "viw.picker.match", qos: .userInitiated)

    private static let rowHeight: CGFloat = 26
    private static let inputHeight: CGFloat = 44
    private static let footerHeight: CGFloat = 24
    /// More matches than this are not listed (the count says how many there are).
    static let listLimit = 300

    /// `kind`: the list to start with (its prefix is put in the input, where it can be
    /// deleted or changed for another).
    init(kind: PickerKind = .files, sources: @escaping (PickerKind) -> PickerSource) {
        self.sources = sources
        self.kind = kind
        self.source = sources(kind)
        super.init(frame: .zero)
        field.stringValue = kind.prefix.map(String.init) ?? ""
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

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17)
        field.placeholderString = source.prompt
        field.delegate = self
        field.lineBreakMode = .byTruncatingHead
        field.cell?.isScrollable = true
        field.cell?.usesSingleLineMode = true
        rule.boxType = .separator

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.dataSource = self
        table.delegate = self
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.style = .plain
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.refusesFirstResponder = true // the keyboard stays in the input
        table.target = self
        table.action = #selector(clicked)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        footer.font = .systemFont(ofSize: 11)
        footer.textColor = .tertiaryLabelColor
        footer.lineBreakMode = .byTruncatingTail
        for v in [field, rule, scroll, footer, previewPane] as [NSView] { card.addSubview(v) }
        updateFooter()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Take the keyboard and start listing. Call once the overlay is in its window.
    func begin() {
        window?.makeFirstResponder(field)
        // The caret after the prefix, not the prefix selected (typing would replace it). The
        // field selects its text as it takes the keyboard, and once more after this turn.
        let caret = { [weak self] in
            guard let self, let editor = self.field.currentEditor() else { return }
            editor.selectedRange = NSRange(location: (self.field.stringValue as NSString).length, length: 0)
        }
        caret()
        if !field.stringValue.isEmpty { DispatchQueue.main.async { [weak self] in if self?.query.isEmpty == true { caret() } } }
        // The input is a real text field (for the input method), so the keys the picker has
        // for itself — next, previous, accept, close — are picked off before it sees them.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            return self.intercept(event) ? nil : event
        }
        list()
    }

    /// Start listing what the current source has (dropping what another one listed).
    private func list() {
        loading?.cancel()
        items = []
        shown = []
        matchCount = 0
        complete = false
        table.reloadData()
        field.placeholderString = source.prompt
        let listed = kind
        loading = Task { @MainActor [weak self] in
            guard let stream = self?.source.items() else { return }
            for await batch in stream {
                guard let self, !Task.isCancelled, self.kind == listed else { return }
                self.items += batch.map { ($0, Fuzzy.Candidate($0.text)) }
                self.refresh()
            }
            guard let self, !Task.isCancelled, self.kind == listed else { return }
            self.complete = true
            self.refresh()
        }
        refresh()
    }

    /// What is typed after the prefix.
    private var query: String { PickerKind.parse(field.stringValue).query }

    /// Stop listing and let go of the keys. The owner removes the view.
    func end() {
        loading?.cancel()
        loading = nil
        if !accepted { source.cancel?() }
        previewPane.show(nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        generation += 1
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    // MARK: - Layout

    override func layout() {
        super.layout()
        // With a preview the card is wide and as tall as it gets: the file beside the list
        // should not jump about as the list grows and shrinks.
        let previewing = previewShown
        let width = previewing ? min(1400, bounds.width - 48) : min(720, max(280, bounds.width - 48))
        let listWidth = previewing ? min(520, (width * 0.4).rounded()) : width
        let room = max(Self.rowHeight * 3, bounds.height * 0.7 - Self.inputHeight - Self.footerHeight)
        let most = (room / Self.rowHeight).rounded(.down)
        let rows = previewing ? most : max(1, min(CGFloat(shown.count), most))
        let list = rows * Self.rowHeight
        let height = Self.inputHeight + list + Self.footerHeight
        // Its top stays put while the list grows and shrinks under the input.
        let top = (bounds.height * 0.82).rounded()
        card.frame = NSRect(x: ((bounds.width - width) / 2).rounded(), y: top - height, width: width, height: height)
        field.frame = NSRect(x: 16, y: height - Self.inputHeight + 10, width: width - 32, height: 24)
        rule.frame = NSRect(x: 0, y: height - Self.inputHeight, width: width, height: 1)
        scroll.frame = NSRect(x: 0, y: Self.footerHeight, width: listWidth, height: list)
        previewPane.isHidden = !previewing
        previewPane.frame = NSRect(x: listWidth, y: Self.footerHeight, width: width - listWidth, height: list)
        if previewing { showFile() } else { previewPane.show(nil) }
        footer.frame = NSRect(x: 16, y: 5, width: width - 32, height: 14)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill()
        bounds.fill()
    }

    // MARK: - Matching

    func controlTextDidChange(_ obj: Notification) { inputChanged() }

    /// The prefix may have come, gone or changed: then it is another list.
    private func inputChanged() {
        let wanted = PickerKind.parse(field.stringValue).kind
        if wanted != kind {
            source.cancel?()
            kind = wanted
            source = sources(wanted)
            list()
        } else {
            refresh()
        }
    }

    /// Match the query against what has been listed, off the main thread; the answer is
    /// shown only if no newer question has been asked meanwhile.
    private func refresh() {
        generation += 1
        let asked = generation
        let query = Fuzzy.Query(self.query)
        let candidates = items.map(\.candidate)
        let priorities = items.map(\.item.priority)
        matching.async { [weak self] in
            var hits: [(index: Int, score: Int, positions: [Int])] = []
            hits.reserveCapacity(min(candidates.count, 4096))
            for (i, candidate) in candidates.enumerated() {
                if i & 1023 == 0, self?.generation != asked { return } // overtaken: stop early
                if let m = Fuzzy.match(query, in: candidate) { hits.append((i, m.score, m.positions)) }
            }
            // Best first; among equals the source's own preference, the shorter text, then the
            // order the source gave them in (which is all there is to go by with no query).
            hits.sort { a, b in
                if a.score != b.score { return a.score > b.score }
                if priorities[a.index] != priorities[b.index] { return priorities[a.index] < priorities[b.index] }
                if !query.isEmpty {
                    let la = candidates[a.index].text.count, lb = candidates[b.index].text.count
                    if la != lb { return la < lb }
                }
                return a.index < b.index
            }
            let total = hits.count
            let top = hits.prefix(PickerOverlay.listLimit).map { (index: $0.index, positions: $0.positions) }
            DispatchQueue.main.async {
                guard let self, self.generation == asked else { return }
                self.shown = top
                self.matchCount = total
                self.table.reloadData()
                if !top.isEmpty {
                    // Nothing typed: where the reader is, and nothing moves. Else the best match, shown at once.
                    let start = query.isEmpty ? self.source.initial.flatMap { i in top.firstIndex { $0.index == i } } : nil
                    self.table.selectRowIndexes([start ?? 0], byExtendingSelection: false)
                    self.table.scrollRowToVisible(start ?? 0)
                    if !query.isEmpty { self.preview() }
                }
                self.showFile()
                self.updateFooter()
                self.needsLayout = true
            }
        }
    }

    private func updateFooter() {
        let b = KeyBindings.shared
        func key(_ action: KeyAction) -> String { b.keys(for: action, scope: .picker).first.map { $0.map(\.display).joined() } ?? "" }
        var parts: [String] = []
        if items.isEmpty {
            parts.append(complete ? source.emptyMessage : "Listing…")
        } else {
            let f = NumberFormatter()
            f.numberStyle = .decimal
            let count = f.string(from: matchCount as NSNumber) ?? "\(matchCount)", all = f.string(from: items.count as NSNumber) ?? "\(items.count)"
            parts.append((query.isEmpty ? all : "\(count) of \(all)") + (complete ? "" : " …"))
            if matchCount > shown.count { parts.append("the best \(shown.count) shown") }
        }
        if let note = source.note?() { parts.append(note) }
        // With nothing typed: how to get at the other lists.
        if field.stringValue.isEmpty {
            parts.append(PickerKind.allCases.compactMap { k in k.prefix.map { "\($0) \(k.label)" } }.joined(separator: "   "))
        }
        parts.append("\(key(.accept)) \(source.verb)" + (source.offersNewTab ? "   \(key(.acceptNewTab)) in a new tab" : "") + "   \(key(.close)) close")
        footer.stringValue = parts.joined(separator: "   ·   ")
    }

    // MARK: - List

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let id = NSUserInterfaceItemIdentifier("row")
        if let reused = tableView.makeView(withIdentifier: id, owner: nil) as? PickerRowView { return reused }
        let view = PickerRowView()
        view.identifier = id
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard shown.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = id
            let icon = NSImageView()
            icon.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(icon)
            cell.imageView = icon
            let label = NSTextField(labelWithString: "")
            label.maximumNumberOfLines = 1
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 14),
                icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 16), icon.heightAnchor.constraint(equalToConstant: 16),
                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -14),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
        let entry = shown[row]
        let item = items[entry.index].item
        cell.imageView?.image = item.icon?()
        cell.textField?.attributedStringValue = Self.rowText(item, matched: entry.positions)
        return cell
    }

    /// The text with the matched characters picked out, and the detail dimmed after it. A
    /// path keeps its end in sight when it is too long for the row.
    static func rowText(_ item: PickerItem, matched positions: [Int]) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        let font = NSFont.systemFont(ofSize: 13)
        let out = NSMutableAttributedString(string: item.text, attributes: [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
        // Positions count characters; the string is addressed in UTF-16.
        var offset = item.text.startIndex, at = 0
        for p in positions {
            guard p >= at, let next = item.text.index(offset, offsetBy: p - at, limitedBy: item.text.endIndex), next < item.text.endIndex else { break }
            offset = next
            at = p
            let range = NSRange(offset..<item.text.index(after: offset), in: item.text)
            out.addAttributes([.font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: NSColor.controlAccentColor], range: range)
        }
        if !item.detail.isEmpty {
            out.append(NSAttributedString(string: "   " + item.detail, attributes: [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style]))
        }
        return out
    }

    // MARK: - Keys

    private var keys = VimKeyMap()

    /// A key before the input has it: true when the picker took it for one of its own
    /// (`[keys.picker]`). What types text goes to the input — a key is only looked up when
    /// it is not a plain character — and so does everything while the input method is
    /// composing, where Enter and Esc belong to the conversion.
    private func intercept(_ event: NSEvent) -> Bool {
        guard window?.firstResponder === field.currentEditor() || window?.firstResponder === field else { return false }
        if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() { return false }
        guard let stroke = KeyStroke(event) else { return false }
        if case .character = stroke.key, stroke.mods.isDisjoint(with: [.command, .control]) { return false }
        for variant in stroke.variants {
            for match in KeyBindings.shared.matches([variant], scope: .picker) {
                if case .action(let action) = match, perform(action) { return true }
            }
        }
        return false
    }

    private func perform(_ action: KeyAction) -> Bool {
        switch action {
        case .nextItem: move(1)
        case .previousItem: move(-1)
        case .pageDown: move(max(1, Int(scroll.contentSize.height / Self.rowHeight) - 1))
        case .pageUp: move(-max(1, Int(scroll.contentSize.height / Self.rowHeight) - 1))
        case .accept: accept(.here)
        case .acceptNewTab: accept(source.offersNewTab ? .newTab : .here)
        case .clearInput:
            field.stringValue = ""
            inputChanged()
        case .togglePreview: togglePreview()
        case .previewDown: previewPane.scroll(1)
        case .previewUp: previewPane.scroll(-1)
        case .close: onClose?()
        default: return false
        }
        return true
    }

    /// Up from the first goes to the last and down from the last to the first.
    private func move(_ delta: Int) {
        guard !shown.isEmpty else { return }
        let n = shown.count
        let current = table.selectedRow < 0 ? (delta > 0 ? -1 : n) : table.selectedRow
        var row = current + delta
        if abs(delta) == 1 { row = (row % n + n) % n } else { row = max(0, min(n - 1, row)) }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
        preview()
        showFile()
    }

    // MARK: - Preview

    private static let previewKey = "viw.pickerPreview"
    /// Narrower than this, the window has no room for a file beside the list.
    private static let previewMinWidth: CGFloat = 900
    /// `⌃.`: wanted or not (remembered). Shown when the list is of files and there is room.
    private var previewEnabled = UserDefaults.standard.object(forKey: PickerOverlay.previewKey) as? Bool ?? true
    private var previewShown: Bool { previewEnabled && source.previews && bounds.width >= Self.previewMinWidth }
    private var previewWork: DispatchWorkItem?

    /// Show the selected item's file beside the list, once the selection has rested on it
    /// for a moment (typing moves it with every letter).
    private func showFile() {
        previewWork?.cancel()
        guard previewShown else { return }
        let file = shown.indices.contains(table.selectedRow) ? items[shown[table.selectedRow].index].item.file : nil
        guard file != previewPane.file else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.previewShown else { return }
            self.previewPane.show(file)
        }
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func togglePreview() {
        previewEnabled.toggle()
        UserDefaults.standard.set(previewEnabled, forKey: Self.previewKey)
        needsLayout = true
    }

    /// Let the selected item show where it leads.
    private func preview() {
        guard shown.indices.contains(table.selectedRow) else { return }
        items[shown[table.selectedRow].index].item.preview?()
    }

    private func accept(_ mode: PickerAcceptMode) {
        guard shown.indices.contains(table.selectedRow) else { return }
        let item = items[shown[table.selectedRow].index].item
        source.cancel?() // the item starts from where the reader was, not from a preview
        accepted = true
        onClose?() // first: what the item does may put up something of its own
        item.accept(mode)
    }

    @objc private func clicked() {
        guard table.clickedRow >= 0 else { return }
        table.selectRowIndexes([table.clickedRow], byExtendingSelection: false)
        accept(NSApp.currentEvent?.modifierFlags.contains(.command) == true ? .newTab : .here)
    }

    override func cancelOperation(_ sender: Any?) { onClose?() }
    override func mouseDown(with event: NSEvent) { onClose?() } // a click outside the card

    /// Opaque rounded card, as the help has.
    private final class CardView: NSView {
        override var isOpaque: Bool { false }
        override func draw(_ dirtyRect: NSRect) {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
            NSColor.controlBackgroundColor.setFill()
            path.fill()
            NSColor.separatorColor.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        override func mouseDown(with event: NSEvent) {} // clicks on the card keep it open
    }
}

/// The file of the selected item, drawn by the view a tab would show it in: Markdown
/// rendered, code highlighted, a table as a grid, an image, a PDF. Only to look at: clicks
/// go through it and the keyboard stays in the input.
final class PickerPreview: NSView {
    private(set) var file: URL?
    private var document: DocumentView?
    private let message = NSTextField(labelWithString: "")
    private let rule = NSBox()

    /// Text and tables are read whole: larger files than this are not shown.
    static let sizeLimit = 2_000_000

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        message.font = .systemFont(ofSize: 12)
        message.textColor = .tertiaryLabelColor
        message.alignment = .center
        rule.boxType = .separator
        addSubview(message)
        addSubview(rule)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        rule.frame = NSRect(x: 0, y: 0, width: 1, height: bounds.height)
        message.frame = NSRect(x: 12, y: (bounds.height / 2 - 8).rounded(), width: max(0, bounds.width - 24), height: 16)
        document?.view.frame = NSRect(x: 1, y: 0, width: max(0, bounds.width - 1), height: bounds.height)
    }

    /// Why `url` is not shown, if it is not: gone, or too large to read for a glance.
    static func refusal(for url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { return "No such file" }
        switch FileKind.of(url) {
        case .pdf, .image, .video, .audio, .archive, .database: return nil // read as far as they are looked at
        default: return (values.fileSize ?? 0) > sizeLimit ? "Too large to preview" : nil
        }
    }

    /// Show `url` (nil: nothing). The view before it is dropped.
    func show(_ url: URL?) {
        guard url != file || (url == nil && document != nil) else { return }
        file = url
        document?.view.removeFromSuperview()
        document = nil
        message.stringValue = ""
        guard let url else { return }
        if let refusal = Self.refusal(for: url) {
            message.stringValue = refusal
            return
        }
        let source = Source.file(url)
        let kind = FileKind.of(url)
        let view = DocumentController.makeView(for: source, kind: kind)
        var theme = Theme.load()
        theme.baseSize = 12 // a glance, not a read
        theme.tocOpen = false
        view.view.frame = NSRect(x: 1, y: 0, width: max(0, bounds.width - 1), height: bounds.height)
        addSubview(view.view, positioned: .below, relativeTo: rule)
        view.load(source: source, kind: kind, theme: theme, preserveScroll: false)
        document = view
    }

    /// Half pages down (positive) or up.
    func scroll(_ halfPages: Int) { document?.scrollHalfPages(halfPages) }

    /// What is on show (tests).
    var shownKind: FileKind? { document == nil ? nil : file.map(FileKind.of) }
    var messageText: String { message.stringValue }
}

/// A row whose selection is a tint: the matched letters keep their colour on it.
private final class PickerRowView: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.22).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1), xRadius: 5, yRadius: 5).fill()
    }
}
