import AppKit

/// A key that goes by name rather than by the character it types. The raw value is how the
/// config writes it, between angle brackets: `<space>`, `<pageup>`.
enum NamedKey: String, CaseIterable {
    case space, enter, esc, tab
    case up, down, left, right
    case home, end
    case pageUp = "pageup"
    case pageDown = "pagedown"
    case backspace, delete

    /// Other spellings the config may use.
    private static let aliases: [String: NamedKey] = [
        "return": .enter, "cr": .enter, "escape": .esc, "pgup": .pageUp, "pgdn": .pageDown, "pgdown": .pageDown, "bs": .backspace, "del": .delete,
    ]

    /// The key called `name` in a config, in any case and by any of its spellings.
    init?(name: String) {
        let lower = name.lowercased()
        guard let key = NamedKey(rawValue: lower) ?? Self.aliases[lower] else { return nil }
        self = key
    }

    /// On a key cap in the help.
    var display: String {
        switch self {
        case .space: return "Space"
        case .enter: return "Enter"
        case .esc: return "Esc"
        case .tab: return "Tab"
        case .up: return "↑"
        case .down: return "↓"
        case .left: return "←"
        case .right: return "→"
        case .home: return "Home"
        case .end: return "End"
        case .pageUp: return "PgUp"
        case .pageDown: return "PgDn"
        case .backspace: return "⌫"
        case .delete: return "⌦"
        }
    }

    /// The character a menu item's key equivalent uses for it.
    var menuCharacter: String {
        func function(_ code: Int) -> String { String(UnicodeScalar(code)!) }
        switch self {
        case .space: return " "
        case .enter: return "\r"
        case .esc: return "\u{1B}"
        case .tab: return "\t"
        case .up: return function(NSUpArrowFunctionKey)
        case .down: return function(NSDownArrowFunctionKey)
        case .left: return function(NSLeftArrowFunctionKey)
        case .right: return function(NSRightArrowFunctionKey)
        case .home: return function(NSHomeFunctionKey)
        case .end: return function(NSEndFunctionKey)
        case .pageUp: return function(NSPageUpFunctionKey)
        case .pageDown: return function(NSPageDownFunctionKey)
        case .backspace: return "\u{8}"
        case .delete: return "\u{7F}"
        }
    }
}

/// What a key press is of: a printable key is the character as typed (`g`, `G`, `]`), so
/// Shift is already in it; the others go by name.
enum Key: Hashable {
    case character(Character)
    case named(NamedKey)
}

/// One key press: a key with its modifiers.
struct KeyStroke: Hashable {
    struct Mods: OptionSet, Hashable {
        let rawValue: Int
        static let command = Mods(rawValue: 1)
        static let control = Mods(rawValue: 2)
        static let option = Mods(rawValue: 4)
        static let shift = Mods(rawValue: 8)
    }

    var mods: Mods
    var key: Key

    init(_ key: Key, _ mods: Mods = []) {
        self.key = key
        self.mods = mods
    }

    init(_ character: Character, _ mods: Mods = []) { self.init(.character(character), mods) }
    init(_ named: NamedKey, _ mods: Mods = []) { self.init(.named(named), mods) }

    /// The digit an unmodified 0 – 9 types: a count (1 – 9 always, 0 after another digit),
    /// never a binding of its own.
    var digit: Int? {
        guard mods.isEmpty, case .character(let c) = key, c.isASCII else { return nil }
        return c.wholeNumberValue
    }

    /// The key of a key-down event; nil for keys that are never bound (function keys, …).
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods: Mods = []
        if flags.contains(.command) { mods.insert(.command) }
        if flags.contains(.control) { mods.insert(.control) }
        if flags.contains(.option) { mods.insert(.option) }
        if flags.contains(.shift) { mods.insert(.shift) }
        if let special = event.specialKey {
            switch special {
            case .downArrow: key = .named(.down)
            case .upArrow: key = .named(.up)
            case .leftArrow: key = .named(.left)
            case .rightArrow: key = .named(.right)
            case .pageDown: key = .named(.pageDown)
            case .pageUp: key = .named(.pageUp)
            case .home: key = .named(.home)
            case .end: key = .named(.end)
            case .tab: key = .named(.tab)
            case .backTab: // Shift-Tab arrives as a key of its own
                key = .named(.tab)
                mods.insert(.shift)
            case .carriageReturn, .enter, .newline: key = .named(.enter)
            case .delete, .backspace: key = .named(.backspace)
            case .deleteForward: key = .named(.delete)
            default: return nil
            }
        } else {
            guard let chars = event.charactersIgnoringModifiers, chars.count == 1, let c = chars.first else { return nil }
            switch c {
            case " ": key = .named(.space)
            case "\u{1B}": key = .named(.esc)
            case "\r", "\u{3}": key = .named(.enter)
            case "\t": key = .named(.tab)
            default: key = .character(c)
            }
        }
        self.mods = mods
    }

    /// What to look up for this press, most exact first: as pressed, then without Shift (it
    /// is part of a printable key already, and `shift-<space>` falls back to `<space>`), then
    /// without Option (never needed to type a binding, so it is ignored unless bound).
    var variants: [KeyStroke] {
        var out = [self]
        for drop in [Mods.shift, .option, [.shift, .option]] where !mods.isDisjoint(with: drop) {
            let v = KeyStroke(key, mods.subtracting(drop))
            if !out.contains(v) { out.append(v) }
        }
        return out
    }

    // MARK: - Notation

    /// Modifiers spelled out, as the config writes them (`cmd-shift-r`).
    private static let modifierWords: [(String, Mods)] = [
        ("command-", .command), ("cmd-", .command), ("control-", .control), ("ctrl-", .control),
        ("option-", .option), ("opt-", .option), ("alt-", .option), ("shift-", .shift),
    ]
    /// … as symbols, and as vim's letters inside `<…>` (`<C-e>`, `<D-k>`).
    private static let modifierSymbols: [Character: Mods] = ["⌘": .command, "⌃": .control, "⌥": .option, "⇧": .shift]
    private static let vimLetters: [Character: Mods] = ["c": .control, "d": .command, "a": .option, "m": .option, "s": .shift]

    /// A sequence as written in the config: `gg`, `]]`, `ctrl-e`, `cmd-shift-r`, `ctrl-ww`,
    /// `shift-<space>`; vim's `<C-e>`, `<D-k>`, `<S-Tab>` and the symbols `⌘` `⌃` `⌥` `⇧` are
    /// read too. nil when it cannot be read.
    static func parse(_ text: String) -> [KeyStroke]? {
        let chars = Array(text.trimmingCharacters(in: .whitespaces))
        var out: [KeyStroke] = []
        var i = 0
        while i < chars.count {
            var mods: Mods = []
            scan: while i < chars.count {
                if let symbol = modifierSymbols[chars[i]] {
                    mods.insert(symbol)
                    i += 1
                    continue
                }
                // A word only when a key follows its hyphen: `ctrl` alone is four keys.
                let rest = String(chars[i...]).lowercased()
                guard let (word, mod) = modifierWords.first(where: { rest.hasPrefix($0.0) && rest.count > $0.0.count }) else { break scan }
                mods.insert(mod)
                i += word.count
            }
            guard i < chars.count else { return nil } // modifiers with no key
            if chars[i] == "<", let close = chars[i...].firstIndex(of: ">"), close > i + 1 {
                var inner = Array(chars[(i + 1)..<close])
                // vim's `<C-e>`, `<D-S-r>`, `<S-Tab>`: C control, D command, A / M option, S shift.
                var vim: Mods = []
                while inner.count > 2, inner[1] == "-", let letter = inner[0].lowercased().first, let m = vimLetters[letter] {
                    vim.insert(m)
                    inner.removeFirst(2)
                }
                let name = String(inner)
                if let named = NamedKey(name: name) {
                    out.append(KeyStroke(named, mods.union(vim)))
                } else if name.lowercased() == "lt" {
                    out.append(KeyStroke("<", mods.union(vim)))
                } else if !vim.isEmpty, inner.count == 1 {
                    out.append(KeyStroke(inner[0], mods.union(vim)))
                } else {
                    return nil // `<something>` that is not a key
                }
                i = close + 1
                continue
            }
            guard !chars[i].isWhitespace else { return nil } // a space is `<space>`
            out.append(KeyStroke(chars[i], mods))
            i += 1
        }
        return out.isEmpty ? nil : out
    }

    /// As it is written in the config (and in messages about it): modifiers spelled out,
    /// which needs no special characters — `cmd-shift-r`, `ctrl-e`, `shift-<space>`.
    var notation: String {
        let name: String
        switch key {
        case .character(let c): name = String(c)
        case .named(let n): name = "<\(n.rawValue)>"
        }
        return (mods.contains(.command) ? "cmd-" : "") + (mods.contains(.control) ? "ctrl-" : "") + (mods.contains(.option) ? "alt-" : "")
            + (mods.contains(.shift) ? "shift-" : "") + name
    }

    /// As a key cap in the help: the symbols macOS uses.
    var display: String {
        let name: String
        switch key {
        case .character(let c): name = String(c)
        case .named(let n): name = n.display
        }
        return (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "") + (mods.contains(.shift) ? "⇧" : "")
            + (mods.contains(.command) ? "⌘" : "") + name
    }

    static func notation(_ sequence: [KeyStroke]) -> String { sequence.map(\.notation).joined() }

    /// As a menu item's key equivalent and modifier mask.
    var menuKeyEquivalent: (String, NSEvent.ModifierFlags) {
        var mask: NSEvent.ModifierFlags = []
        if mods.contains(.command) { mask.insert(.command) }
        if mods.contains(.control) { mask.insert(.control) }
        if mods.contains(.option) { mask.insert(.option) }
        if mods.contains(.shift) { mask.insert(.shift) }
        switch key {
        case .named(let n): return (n.menuCharacter, mask)
        // A capital letter is the key with Shift, which AppKit reads off the letter itself.
        case .character(let c): return (String(c), mask)
        }
    }
}

/// How a key is written in a TOML file: bare when TOML allows it (`j`, `ctrl-e`), quoted otherwise.
enum ConfigKey {
    static func quote(_ key: String) -> String {
        let bare = !key.isEmpty && key.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "-" || $0 == "_") }
        return bare ? key : "\"" + key.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

extension KeyBindings {
    /// The key tables as the `[keys]` part of a config file, one section per scope.
    var toml: String {
        var out = ""
        var section: KeyScope?
        for b in all {
            if b.scope != section {
                section = b.scope
                out += (out.isEmpty ? "" : "\n") + b.scope.section + "\n"
            }
            out += "\(ConfigKey.quote(b.key)) = \"\(b.action)\"\n"
        }
        return out
    }
}

/// The count typed before a key: `n` for "that many times" (1 when none), `given` for
/// actions that read it as a value (`50G`, `3gt`, `2zR`).
struct KeyCount {
    var given: Int?
    var n: Int { max(given ?? 1, 1) }
}

/// Where keys are looked up: a view (`text`, `table`, …) or a state of one (`table.visual`).
/// The raw value is the name of its section in the config (`[keys.table.visual]`); `all` is
/// `[keys]` itself, the keys every document view shares.
enum KeyScope: String, CaseIterable {
    case all = ""
    case text
    case textTOC = "text.toc"
    case table
    case tableVisual = "table.visual"
    case tablePane = "table.pane"
    case json, archive
    case pdf
    case pdfOverview = "pdf.overview"
    case image, diagram, media
    /// The `?` overlay, the picker, a window with no tabs and the menu bar: each on its own.
    case help, picker, empty, menu

    /// The scope a key falls back to when this one has nothing for it.
    var parent: KeyScope? {
        switch self {
        case .all, .help, .picker, .empty, .menu: return nil
        case .textTOC: return .text
        case .tableVisual, .tablePane: return .table
        case .pdfOverview: return .pdf
        case .diagram: return .image
        case .text, .table, .json, .archive, .pdf, .image, .media: return .all
        }
    }

    /// This scope and what it falls back to, most specific first.
    var chain: [KeyScope] {
        var out = [self]
        while let next = out.last?.parent { out.append(next) }
        return out
    }

    var root: KeyScope { chain.last ?? self }
    /// The view a state belongs to: `table` for `table.visual`.
    var view: KeyScope { chain.dropLast().last ?? self }
    /// As the config heads it.
    var section: String { self == .all ? "[keys]" : "[keys.\(rawValue)]" }

    static var sectionNames: String { allCases.filter { $0 != .all }.map(\.rawValue).sorted().joined(separator: ", ") }
}

/// Every action a key can be bound to. The raw value is the name the config uses.
enum KeyAction: String, CaseIterable {
    case scrollDown = "scroll-down"
    case scrollUp = "scroll-up"
    case scrollLeft = "scroll-left"
    case scrollRight = "scroll-right"
    case scrollFarLeft = "scroll-far-left"
    case scrollFarRight = "scroll-far-right"
    case halfPageDown = "half-page-down"
    case halfPageUp = "half-page-up"
    case pageDown = "page-down"
    case pageUp = "page-up"
    case goTop = "go-top"
    case goBottom = "go-bottom"
    case back
    case forward
    case nextHeading = "next-heading"
    case previousHeading = "previous-heading"
    case nextSibling = "next-sibling"
    case previousSibling = "previous-sibling"
    case find
    case findNext = "find-next"
    case findPrevious = "find-previous"
    case filter
    case linkHints = "link-hints"
    case linkHintsNewTab = "link-hints-new-tab"
    case sort
    case unsort
    case copy
    case copyRow = "copy-row"
    case copyColumn = "copy-column"
    case copyMarkdown = "copy-markdown"
    case visualCells = "visual-cells"
    case visualRows = "visual-rows"
    case visualColumns = "visual-columns"
    case clear
    case switchPane = "switch-pane"
    case focusNext = "focus-next"
    case focusPrevious = "focus-previous"
    case focusLeft = "focus-left"
    case focusRight = "focus-right"
    case focusUp = "focus-up"
    case focusDown = "focus-down"
    case togglePane = "toggle-pane"
    case panePosition = "pane-position"
    case foldToggle = "fold-toggle"
    case foldOpen = "fold-open"
    case foldClose = "fold-close"
    case foldOpenRecursive = "fold-open-recursive"
    case foldCloseRecursive = "fold-close-recursive"
    case foldOpenAll = "fold-open-all"
    case foldCloseAll = "fold-close-all"
    case pageMode = "page-mode"
    case jsonText = "json-text"
    case overview
    case toggleTOC = "toggle-toc"
    case jsonTable = "json-table"
    case nextSheet = "next-sheet"
    case previousSheet = "previous-sheet"
    case playPause = "play-pause"
    case mute
    case reload
    case rotateRight = "rotate-right"
    case rotateLeft = "rotate-left"
    case open
    case closeTab = "close-tab"
    case nextTab = "next-tab"
    case previousTab = "previous-tab"
    case goTab = "go-tab"
    case tab1 = "tab-1"
    case tab2 = "tab-2"
    case tab3 = "tab-3"
    case tab4 = "tab-4"
    case tab5 = "tab-5"
    case tab6 = "tab-6"
    case tab7 = "tab-7"
    case tab8 = "tab-8"
    case lastTab = "last-tab"
    case zoomIn = "zoom-in"
    case zoomOut = "zoom-out"
    case zoomReset = "zoom-reset"
    case help
    // The menu bar's own: no document key does these, their menu item does.
    case newWindow = "new-window"
    case newTab = "new-tab"
    case revealInFinder = "reveal-in-finder"
    case closeWindow = "close-window"
    case selectAll = "select-all"
    case findBar = "find-bar"
    case useSelectionForFind = "use-selection-for-find"
    case fullScreen = "full-screen"
    case minimize
    case hide
    case quit
    // The pickers: what opens one (files under the document's directory or repository, the
    // open tabs, files opened lately) …
    case pickFile = "pick-file"
    case pickTab = "pick-tab"
    case pickRecent = "pick-recent"
    case pickPlace = "pick-place"
    case pickCommand = "pick-command"
    // … and the keys inside one, where the letters go to the input.
    case nextItem = "next-item"
    case previousItem = "previous-item"
    case accept
    case acceptNewTab = "accept-new-tab"
    case clearInput = "clear-input"
    case togglePreview = "toggle-preview"
    case previewDown = "preview-down"
    case previewUp = "preview-up"
    // The `?` overlay's and the picker's own.
    case close

    static let menuOnly: Set<KeyAction> = [.newWindow, .newTab, .revealInFinder, .closeWindow, .selectAll, .findBar, .useSelectionForFind, .fullScreen, .minimize, .hide, .quit]
    static let ofHelp: Set<KeyAction> = [.scrollDown, .scrollUp, .halfPageDown, .halfPageUp, .pageDown, .pageUp, .goTop, .goBottom, .filter, .close, .back]
    static let ofEmptyWindow: Set<KeyAction> = [.open, .pickFile, .pickTab, .pickRecent, .pickPlace, .pickCommand, .help, .closeTab]
    static let ofPicker: Set<KeyAction> = [.nextItem, .previousItem, .pageDown, .pageUp, .accept, .acceptNewTab, .clearInput,
                                           .togglePreview, .previewDown, .previewUp, .close]
    /// Only an overlay does these: not a document, not the menu.
    private static let overlayOnly: Set<KeyAction> = [.nextItem, .previousItem, .accept, .acceptNewTab, .clearInput,
                                                      .togglePreview, .previewDown, .previewUp, .close]

    /// Whether a section of the config may bind a key to it.
    func isValid(in scope: KeyScope) -> Bool {
        switch scope.root {
        case .help: return Self.ofHelp.contains(self)
        case .empty: return Self.ofEmptyWindow.contains(self)
        case .picker: return Self.ofPicker.contains(self)
        case .menu: return !Self.overlayOnly.contains(self)
        default: return !Self.overlayOnly.contains(self) && !Self.menuOnly.contains(self)
        }
    }

    /// Do it on a document. Most actions are the same in every view and do what the view
    /// makes of them (`filter` narrows the rows of a table and labels the links of a text).
    /// False: there was nothing to do, and the key falls through to the next scope.
    func run(_ c: ViewerCommands, _ count: KeyCount) -> Bool {
        let n = count.n
        switch self {
        case .scrollDown: c.scrollLines(n)
        case .scrollUp: c.scrollLines(-n)
        case .scrollLeft: c.scrollHorizontal(-n)
        case .scrollRight: c.scrollHorizontal(n)
        case .scrollFarLeft: c.scrollHorizontal(-1_000_000)
        case .scrollFarRight: c.scrollHorizontal(1_000_000)
        case .halfPageDown: c.scrollHalfPages(n)
        case .halfPageUp: c.scrollHalfPages(-n)
        case .pageDown: c.scrollPages(n)
        case .pageUp: c.scrollPages(-n)
        case .goTop: c.scrollToTop()
        // With a count, that many percent of the way down (`50G`).
        case .goBottom: if let p = count.given { c.scrollToPercent(min(100, p)) } else { c.scrollToBottom() }
        case .back: c.goBack(n)
        case .forward: c.goForward(n)
        case .nextHeading: c.moveHeading(n)
        case .previousHeading: c.moveHeading(-n)
        case .nextSibling: c.moveSibling(n)
        case .previousSibling: c.moveSibling(-n)
        case .find: c.find()
        case .findNext: c.findNext(reverse: false)
        case .findPrevious: c.findNext(reverse: true)
        case .filter, .linkHints: c.filter()
        case .linkHintsNewTab: c.followLinkInNewTab()
        case .sort: c.sortRows()
        case .unsort: c.unsortRows()
        case .copy: c.copySelection()
        case .copyRow: c.copyRow()
        case .copyColumn: c.copyColumn()
        case .copyMarkdown: return c.copyMarkdown()
        case .visualCells: c.toggleVisual(.cells)
        case .visualRows: c.toggleVisual(.rows)
        case .visualColumns: c.toggleVisual(.columns)
        case .clear: c.clearSelection()
        case .switchPane: c.switchPane()
        case .focusNext: c.focusPane(.next)
        case .focusPrevious: c.focusPane(.previous)
        case .focusLeft: c.focusPane(.left)
        case .focusRight: c.focusPane(.right)
        case .focusUp: c.focusPane(.up)
        case .focusDown: c.focusPane(.down)
        case .togglePane: c.toggleDetail()
        case .panePosition: c.togglePanePosition()
        case .foldToggle: c.fold(.toggle)
        case .foldOpen: c.fold(.open)
        case .foldClose: c.fold(.close)
        case .foldOpenRecursive: c.fold(.openSubtree)
        case .foldCloseRecursive: c.fold(.closeSubtree)
        // With a count, that many levels open and the rest folded (`2zR`).
        case .foldOpenAll: c.fold(.openAll(depth: count.given))
        case .foldCloseAll: c.fold(.closeAll)
        // `p`: PDF page view ⇄ scrolling; JSON as text ⇄ the tree.
        case .pageMode, .jsonText: c.togglePageMode()
        // `t`: the PDF page overview, a Markdown table of contents, a JSON array as a table.
        case .overview, .toggleTOC, .jsonTable: c.toggleThumbnails()
        case .nextSheet: c.selectSheet(offset: n)
        case .previousSheet: c.selectSheet(offset: -n)
        case .playPause: return c.togglePlayback()
        case .mute: c.toggleMute()
        // `r`: reload; PDF, images and video rotate clockwise instead.
        case .reload, .rotateRight: c.reload()
        case .rotateLeft: c.rotateBack()
        case .open: c.openFile()
        case .closeTab: c.closeWindow()
        case .nextTab: c.selectTab(offset: n)
        case .previousTab: c.selectTab(offset: -n)
        // `gt`: the next tab; with a count, that tab (`3gt`).
        case .goTab: if let i = count.given { c.selectTab(index: i - 1) } else { c.selectTab(offset: 1) }
        case .tab1: c.selectTab(index: 0)
        case .tab2: c.selectTab(index: 1)
        case .tab3: c.selectTab(index: 2)
        case .tab4: c.selectTab(index: 3)
        case .tab5: c.selectTab(index: 4)
        case .tab6: c.selectTab(index: 5)
        case .tab7: c.selectTab(index: 6)
        case .tab8: c.selectTab(index: 7)
        case .lastTab: c.selectTab(index: .max)
        case .zoomIn: c.zoom(1)
        case .zoomOut: c.zoom(-1)
        case .zoomReset: c.resetZoom()
        case .help: c.showHelp()
        case .pickFile: c.pick(.files)
        case .pickTab: c.pick(.tabs)
        case .pickRecent: c.pick(.recent)
        case .pickPlace: c.pick(.places)
        case .pickCommand: c.pick(.commands)
        case .newWindow, .newTab, .revealInFinder, .closeWindow, .selectAll, .findBar, .useSelectionForFind, .fullScreen, .minimize, .hide, .quit, .close,
             .nextItem, .previousItem, .accept, .acceptNewTab, .clearInput, .togglePreview, .previewDown, .previewUp:
            return false // not a document's: the menu item or the overlay does it
        }
        return true
    }
}

/// The key tables: the defaults with the config's `[keys]` on top, one level per scope.
/// A key is looked up in the most specific scope first and falls back towards `[keys]`.
final class KeyBindings {
    /// What is in force. Replaced as a whole when the config is (re)read.
    static var shared = KeyBindings(overrides: [:])

    /// What the config writes in place of an action to take a key away.
    static let unbind = "none"

    /// Sequences that swallow the key that fails to continue them, as before the tables
    /// (`zx` does nothing). After any other prefix the stray key acts on its own (`gj`).
    private static let swallowing: Set<[KeyStroke]> = [[KeyStroke("z")], [KeyStroke("w", .control)]]

    /// What a key is bound to in one level; `stop` is the config's `"none"` in a view's
    /// section: nothing, and no falling back to what `[keys]` has for the key.
    private enum Bound: Equatable {
        case action(KeyAction)
        case stop
    }

    private struct Level {
        var order: [[KeyStroke]] = []
        var bound: [[KeyStroke]: Bound] = [:]
        var prefixes: Set<[KeyStroke]> = []

        mutating func set(_ sequence: [KeyStroke], _ to: Bound) {
            if bound[sequence] == nil { order.append(sequence) }
            bound[sequence] = to
        }

        mutating func remove(_ sequence: [KeyStroke]) {
            guard bound.removeValue(forKey: sequence) != nil else { return }
            order.removeAll { $0 == sequence }
        }

        mutating func index() {
            prefixes = []
            for s in order where bound[s] != .stop { for n in 1..<max(1, s.count) { prefixes.insert(Array(s.prefix(n))) } }
        }

        /// Another binding that `sequence` runs into: one is the start of the other.
        func clash(with sequence: [KeyStroke]) -> [KeyStroke]? {
            order.first { other in
                other != sequence && bound[other] != .stop
                    && (other.starts(with: sequence) || sequence.starts(with: other))
            }
        }

        func keys(for action: KeyAction) -> [[KeyStroke]] { order.filter { bound[$0] == .action(action) } }
    }

    private var levels: [KeyScope: Level] = [:]
    /// What was wrong with the overrides, one line each; those bindings are left out.
    private(set) var problems: [String] = []

    /// `overrides`: what the config wrote in each section, the key and the action still as
    /// text. `prefixes`: keys declared as the start of sequences (`[keys.s]`): their own
    /// bindings in that section go.
    init(overrides: [KeyScope: [(key: String, action: String)]], prefixes: [KeyScope: [String]] = [:]) {
        for scope in KeyScope.allCases {
            var level = Level()
            for (key, action) in Self.defaults[scope] ?? [] {
                guard let sequence = KeyStroke.parse(key) else { preconditionFailure("default key \(key)") }
                level.set(sequence, .action(action))
            }
            levels[scope] = level
        }
        for scope in KeyScope.allCases {
            // A declared prefix frees itself: `[keys.s]` cannot sit beside `s = "none"` in TOML.
            for prefix in prefixes[scope] ?? [] {
                guard let sequence = KeyStroke.parse(prefix) else { continue }
                for n in 1...sequence.count { levels[scope]?.remove(Array(sequence.prefix(n))) }
            }
            apply(overrides[scope] ?? [], scope: scope)
        }
        for scope in KeyScope.allCases { levels[scope]?.index() }
    }

    private func apply(_ bindings: [(key: String, action: String)], scope: KeyScope) {
        let section = scope.section
        var seen: Set<[KeyStroke]> = []
        var accepted: [(sequence: [KeyStroke], action: KeyAction?, key: String)] = [] // nil: unbind
        for (key, name) in bindings {
            guard let sequence = KeyStroke.parse(key) else {
                problems.append("\(section) \"\(key)\": not a key")
                continue
            }
            if let digit = sequence[0].digit, !(sequence.count == 1 && digit == 0) {
                problems.append("\(section) \"\(key)\": digits are counts and cannot be bound (only 0 on its own)")
                continue
            }
            let action = KeyAction(rawValue: name)
            // A menu-only action (`new-window`) may be written in `[keys]` itself; it goes to the menu.
            guard name == Self.unbind || action.map({ $0.isValid(in: scope) || (scope == .all && KeyAction.menuOnly.contains($0)) }) == true else {
                problems.append("\(section) \"\(key)\" = \"\(name)\": no such action")
                continue
            }
            guard seen.insert(sequence).inserted else {
                problems.append("\(section) \"\(key)\": bound twice")
                continue
            }
            accepted.append((sequence, action, key))
        }
        // Removals first, so that `"gg" = "none"` frees `g` whatever the order in the file.
        for b in accepted where b.action == nil {
            // In a section that falls back to nothing the key is simply gone; in a view's
            // section it stays as a stop, so that the key does not fall back to `[keys]`.
            if scope.parent == nil { levels[scope]?.remove(b.sequence) } else { levels[scope]?.set(b.sequence, .stop) }
            if scope == .all { levels[.menu]?.remove(b.sequence) }
        }
        for b in accepted {
            guard let action = b.action else { continue }
            // A menu action written in `[keys]` is the menu's.
            let target: KeyScope = scope == .all && KeyAction.menuOnly.contains(action) ? .menu : scope
            if let other = levels[target]?.clash(with: b.sequence) {
                problems.append("\(section) \"\(b.key)\": clashes with \"\(KeyStroke.notation(other))\" (one starts the other); set that to \"\(Self.unbind)\" first")
                continue
            }
            levels[target]?.set(b.sequence, .action(action))
            // A key taken for something else is no longer the menu's shortcut.
            if scope == .all, target == .all { levels[.menu]?.remove(b.sequence) }
        }
    }

    enum Match: Equatable {
        case action(KeyAction)
        /// Unbound on purpose in this scope (`"none"`): nothing, and no falling back.
        case stop
        /// The start of a longer binding: wait for the next key.
        case pending
    }

    /// What `sequence` is in `scope`, one answer per level from the most specific: a level
    /// that knows the sequence (or a longer one starting with it) hides the levels below
    /// for it, except that an action which declines lets the key fall through.
    func matches(_ sequence: [KeyStroke], scope: KeyScope) -> [Match] {
        var out: [Match] = []
        for level in scope.chain {
            guard let l = levels[level] else { continue }
            switch l.bound[sequence] {
            case .action(let action)?: out.append(.action(action))
            case .stop?:
                out.append(.stop)
                return out
            case nil:
                if l.prefixes.contains(sequence) {
                    out.append(.pending)
                    return out
                }
            }
        }
        return out
    }

    func swallowsAfter(_ pending: [KeyStroke]) -> Bool { Self.swallowing.contains(pending) }

    /// The keys that run `action` in `scope`, the scope's own first; a key hidden by a more
    /// specific level (bound to something else there, or the start of a binding) is left out.
    func keys(for action: KeyAction, scope: KeyScope) -> [[KeyStroke]] {
        var out: [[KeyStroke]] = []
        var above: [Level] = []
        for name in scope.chain {
            guard let level = levels[name] else { continue }
            for sequence in level.keys(for: action) {
                let hidden = above.contains { $0.bound[sequence] != nil || $0.prefixes.contains(sequence) || $0.clash(with: sequence) != nil }
                if !hidden { out.append(sequence) }
            }
            above.append(level)
        }
        return out
    }

    /// The menu shortcut of `action`: what `[keys.menu]` has for it, else a single ⌘ key
    /// that `[keys]` binds to it.
    func menuKey(for action: KeyAction) -> KeyStroke? {
        for scope in [KeyScope.menu, .all] {
            let found = levels[scope]?.keys(for: action).first { $0.count == 1 && (scope == .menu || $0[0].mods.contains(.command)) }
            if let found { return found[0] }
        }
        return nil
    }

    /// Every binding in force, by section, as the config writes them.
    var all: [(scope: KeyScope, key: String, action: String)] {
        KeyScope.allCases.sorted { $0.rawValue < $1.rawValue }.flatMap { scope -> [(KeyScope, String, String)] in
            guard let level = levels[scope] else { return [] }
            return level.order.map { sequence in
                let name: String
                if case .action(let a)? = level.bound[sequence] { name = a.rawValue } else { name = Self.unbind }
                return (scope, KeyStroke.notation(sequence), name)
            }
        }
    }

    // MARK: - Defaults

    /// The keys viw ships with. Nearly all are in `.all` (every document view): a view gives
    /// them its own meaning, and a key that means nothing there does nothing.
    static let defaults: [KeyScope: [(String, KeyAction)]] = [
        .all: [
            ("j", .scrollDown), ("k", .scrollUp), ("⌃e", .scrollDown), ("⌃y", .scrollUp), ("<down>", .scrollDown), ("<up>", .scrollUp),
            ("d", .halfPageDown), ("u", .halfPageUp), ("⌃d", .halfPageDown), ("⌃u", .halfPageUp),
            ("⌃f", .pageDown), ("⌃b", .pageUp), ("<space>", .pageDown), ("⇧<space>", .pageUp),
            ("<pagedown>", .pageDown), ("<pageup>", .pageUp), ("b", .pageUp),
            ("gg", .goTop), ("G", .goBottom), ("<home>", .goTop), ("<end>", .goBottom),
            ("h", .scrollLeft), ("l", .scrollRight), ("<left>", .scrollLeft), ("<right>", .scrollRight),
            ("0", .scrollFarLeft), ("$", .scrollFarRight),
            ("H", .back), ("L", .forward), ("⌃o", .back),
            ("/", .find), ("n", .findNext), ("N", .findPrevious),
            ("f", .filter), ("F", .linkHintsNewTab),
            ("s", .sort), ("S", .unsort),
            ("y", .copy), ("Y", .copyRow), ("C", .copyColumn),
            ("v", .visualCells), ("V", .visualRows), ("⌃v", .visualColumns),
            ("<esc>", .clear), ("⌃[", .clear),
            ("<enter>", .switchPane), ("i", .switchPane),
            // The keyboard between the main view and its pane, as vim moves between windows —
            // also with Control still held for the second key.
            ("⌃ww", .focusNext), ("⌃w⌃w", .focusNext), ("⌃wp", .focusPrevious), ("⌃w⌃p", .focusPrevious),
            ("⌃wh", .focusLeft), ("⌃w⌃h", .focusLeft), ("⌃wl", .focusRight), ("⌃w⌃l", .focusRight),
            ("⌃wk", .focusUp), ("⌃w⌃k", .focusUp), ("⌃wj", .focusDown), ("⌃w⌃j", .focusDown),
            (".", .togglePane), ("I", .panePosition),
            ("za", .foldToggle), ("zo", .foldOpen), ("zc", .foldClose), ("zR", .foldOpenAll), ("zM", .foldCloseAll),
            ("e", .foldOpenRecursive), ("c", .foldCloseRecursive),
            ("J", .nextSibling), ("K", .previousSibling),
            ("p", .pageMode), ("t", .overview),
            ("]", .nextSheet), ("[", .previousSheet),
            ("r", .reload), ("R", .rotateLeft),
            ("o", .open), ("q", .closeTab),
            ("<tab>", .nextTab), ("⇧<tab>", .previousTab), ("gt", .goTab), ("gT", .previousTab),
            ("⌘1", .tab1), ("⌘2", .tab2), ("⌘3", .tab3), ("⌘4", .tab4), ("⌘5", .tab5), ("⌘6", .tab6), ("⌘7", .tab7), ("⌘8", .tab8), ("⌘9", .lastTab),
            ("+", .zoomIn), ("⇧=", .zoomIn), ("-", .zoomOut), ("=", .zoomReset),
            (":", .pickFile), ("gO", .pickPlace), ("?", .help),
        ],
        // A second `]` / `[` instead of the sheet keys: text has headings, not sheets.
        .text: [("]]", .nextHeading), ("[[", .previousHeading)],
        .textTOC: [],
        .table: [],
        .tableVisual: [("m", .copyMarkdown)],
        .tablePane: [],
        .json: [("<space>", .foldToggle), ("⇧<space>", .foldToggle)],
        .archive: [],
        .pdf: [],
        .pdfOverview: [],
        // Space plays where there is something to play; where there is not, it pages.
        .image: [("<space>", .playPause), ("⇧<space>", .playPause)],
        .diagram: [],
        .media: [("<space>", .playPause), ("⇧<space>", .playPause), ("m", .mute)],
        .help: [
            ("j", .scrollDown), ("k", .scrollUp), ("<down>", .scrollDown), ("<up>", .scrollUp), ("⌃e", .scrollDown), ("⌃y", .scrollUp),
            ("d", .halfPageDown), ("u", .halfPageUp), ("⌃d", .halfPageDown), ("⌃u", .halfPageUp),
            ("⌃f", .pageDown), ("⌃b", .pageUp), ("<space>", .pageDown), ("⇧<space>", .pageUp), ("<pagedown>", .pageDown), ("<pageup>", .pageUp), ("b", .pageUp),
            ("gg", .goTop), ("G", .goBottom), ("<home>", .goTop), ("<end>", .goBottom),
            ("/", .filter), ("?", .close), ("q", .close), ("<enter>", .close), ("<esc>", .back), ("⌃[", .back),
        ],
        .empty: [("o", .open), (":", .pickFile), ("?", .help), ("q", .closeTab)],
        // Only keys that do not type: letters go to the input.
        .picker: [
            ("<down>", .nextItem), ("<up>", .previousItem), ("⌃n", .nextItem), ("⌃p", .previousItem), ("⌃j", .nextItem), ("⌃k", .previousItem),
            ("<pagedown>", .pageDown), ("<pageup>", .pageUp),
            ("<enter>", .accept), ("⌃t", .acceptNewTab),
            ("<esc>", .close), ("⌃[", .close), ("⌃c", .close),
            ("⌃u", .clearInput),
            ("⌃.", .togglePreview), ("⌃f", .previewDown), ("⌃b", .previewUp),
        ],
        .menu: [
            ("⌘h", .hide), ("⌘q", .quit),
            ("⌘n", .newWindow), ("⌘t", .newTab), ("⌘o", .open), ("⌘r", .reload), ("⌘R", .revealInFinder), ("⌘w", .closeTab), ("⌘W", .closeWindow),
            ("⌘c", .copy), ("⌘a", .selectAll), ("⌘f", .findBar), ("⌘g", .findNext), ("⌘G", .findPrevious), ("⌘e", .useSelectionForFind),
            ("⌘+", .zoomIn), ("⌘-", .zoomOut), ("⌘0", .zoomReset),
            ("⌘D", .panePosition), ("⌘P", .pageMode), ("⌘T", .overview), ("⌘]", .nextSheet), ("⌘[", .previousSheet),
            ("⌃⌘f", .fullScreen), ("⌘m", .minimize), ("⌘}", .nextTab), ("⌘{", .previousTab), ("⌘/", .help),
        ],
    ]
}

/// Turns key presses into actions with the tables of `KeyBindings`: counts (`5j`), sequences
/// (`gg`, `ctrl-ww`, `]]`) and the fall back from a view's scope to `[keys]`. One per view
/// that takes keys; it only holds what has been typed so far.
struct VimKeyMap {
    private var count = 0
    private var pending: [KeyStroke] = []
    /// The tables the pending keys were typed against.
    private weak var seen: KeyBindings?

    /// A document view's key: false when the view's own `keyDown` should have it (a ⌘
    /// shortcut that nothing here is bound to).
    mutating func handle(_ event: NSEvent, _ c: ViewerCommands) -> Bool {
        handle(event, scope: c.keyScope) { action, count in action.run(c, count) }
    }

    /// `perform` runs an action and says whether it did anything.
    mutating func handle(_ event: NSEvent, scope: KeyScope, perform: (KeyAction, KeyCount) -> Bool) -> Bool {
        guard let stroke = KeyStroke(event) else { return true } // a key nothing can be bound to: swallowed
        return press(stroke, scope: scope, perform: perform)
    }

    /// Forget what has been typed.
    mutating func reset() {
        count = 0
        pending = []
    }

    mutating func press(_ stroke: KeyStroke, scope: KeyScope, bindings: KeyBindings = .shared, perform: (KeyAction, KeyCount) -> Bool) -> Bool {
        if seen !== bindings { // the config was read again: half-typed keys were for the old tables
            reset()
            seen = bindings
        }
        // 1 – 9 always count, and so does 0 once a count has begun.
        if pending.isEmpty, let digit = stroke.digit, digit != 0 || count > 0 {
            count = min(count * 10 + digit, 1_000_000)
            return true
        }
        for variant in stroke.variants {
            let sequence = pending + [variant]
            let matches = bindings.matches(sequence, scope: scope)
            guard !matches.isEmpty else { continue }
            for match in matches {
                switch match {
                case .pending:
                    pending = sequence
                    return true
                case .stop:
                    reset()
                    return true
                case .action(let action):
                    if perform(action, KeyCount(given: count > 0 ? count : nil)) {
                        reset()
                        return true
                    }
                }
            }
            // Every level declined: the key did nothing.
            reset()
            return true
        }
        if !pending.isEmpty {
            // The key does not continue the sequence. It is swallowed with it, or it starts over.
            let swallow = bindings.swallowsAfter(pending)
            let keep = count
            reset()
            if swallow { return true }
            count = keep // `5gj` is still five lines down
            return press(stroke, scope: scope, bindings: bindings, perform: perform)
        }
        reset()
        return !stroke.mods.contains(.command) // an unbound ⌘ key is the menu bar's
    }
}
