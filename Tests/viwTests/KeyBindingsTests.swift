import AppKit
import Testing
@testable import viw

@Suite struct KeyNotationTests {
    @Test func readsKeysAsWritten() {
        #expect(KeyStroke.parse("j") == [KeyStroke("j")])
        #expect(KeyStroke.parse("gg") == [KeyStroke("g"), KeyStroke("g")])
        #expect(KeyStroke.parse("zR") == [KeyStroke("z"), KeyStroke("R")])
        #expect(KeyStroke.parse("]]") == [KeyStroke("]"), KeyStroke("]")])
        #expect(KeyStroke.parse("⌃e") == [KeyStroke("e", .control)])
        #expect(KeyStroke.parse("⌃ww") == [KeyStroke("w", .control), KeyStroke("w")])
        #expect(KeyStroke.parse("⌃⌘f") == [KeyStroke("f", [.control, .command])])
        #expect(KeyStroke.parse("ctrl-e") == [KeyStroke("e", .control)])
        #expect(KeyStroke.parse("Cmd-Shift-r") == [KeyStroke("r", [.command, .shift])])
        #expect(KeyStroke.parse("alt-<left>") == [KeyStroke(.left, .option)])
        #expect(KeyStroke.parse("<space>") == [KeyStroke(.space)])
        #expect(KeyStroke.parse("⇧<Space>") == [KeyStroke(.space, .shift)])
        #expect(KeyStroke.parse("<return>") == [KeyStroke(.enter)])
        #expect(KeyStroke.parse("<esc><esc>") == [KeyStroke(.esc), KeyStroke(.esc)])
        #expect(KeyStroke.parse("<lt>") == [KeyStroke("<")])
        // vim's way of writing modifiers.
        #expect(KeyStroke.parse("<C-e>") == [KeyStroke("e", .control)])
        #expect(KeyStroke.parse("<D-k>") == [KeyStroke("k", .command)])
        #expect(KeyStroke.parse("<D-S-r>") == [KeyStroke("r", [.command, .shift])])
        #expect(KeyStroke.parse("<S-Tab>") == [KeyStroke(.tab, .shift)])
        #expect(KeyStroke.parse("<A-Left>") == [KeyStroke(.left, .option)])
        #expect(KeyStroke.parse("<M-x>") == [KeyStroke("x", .option)])
        #expect(KeyStroke.parse("<C-w>w") == [KeyStroke("w", .control), KeyStroke("w")])
        #expect(KeyStroke.parse("<C-nope>") == nil)
        #expect(KeyStroke.parse("cmd--") == [KeyStroke("-", .command)])
        #expect(KeyStroke.parse("<") == [KeyStroke("<")])
        #expect(KeyStroke.parse("=") == [KeyStroke("=")])
        #expect(KeyStroke.parse("-") == [KeyStroke("-")])
        #expect(KeyStroke.parse("ctrl") == "ctrl".map { KeyStroke($0) })   // four keys: no hyphen, no modifier
        #expect(KeyStroke.parse("") == nil)
        #expect(KeyStroke.parse("⌃") == nil)
        #expect(KeyStroke.parse("<nope>") == nil)
        #expect(KeyStroke.parse("a b") == nil)
    }

    @Test func writesThemBack() {
        // Modifiers spelled out: nothing to hunt for on the keyboard.
        for text in ["gg", "ctrl-ww", "]]", "shift-<space>", "cmd-ctrl-f", "<enter>", "=", "cmd-}", "cmd--", "cmd-shift-r", "alt-<left>"] {
            #expect(KeyStroke.notation(KeyStroke.parse(text)!) == text)
        }
        #expect(KeyStroke.notation(KeyStroke.parse("⌃ww")!) == "ctrl-ww")       // symbols are read, not written
        #expect(KeyStroke.notation(KeyStroke.parse("⇧⌘r")!) == "cmd-shift-r")
        #expect(KeyStroke.parse("⇧<space>")!.map(\.display) == ["⇧Space"])
        #expect(KeyStroke.parse("<down>")!.map(\.display) == ["↓"])
    }
}

@Suite struct KeyNameTests {
    @Test func actionsAndScopesAreNamedForTheConfig() {
        // The raw value is what the config says: kebab-case (a case added without one would leak `camelCase`).
        for action in KeyAction.allCases {
            #expect(action.rawValue.wholeMatch(of: #/[a-z0-9]+(-[a-z0-9]+)*/#) != nil, "\(action)")
            #expect(KeyScope.allCases.contains { action.isValid(in: $0) }, "\(action.rawValue) cannot be bound anywhere")
        }
        #expect(KeyAction(rawValue: "toggle-toc") == .toggleTOC)
        #expect(KeyAction(rawValue: "none") == nil)                   // not an action: it unbinds
        for scope in KeyScope.allCases {
            #expect(scope.rawValue.wholeMatch(of: #/([a-z]+(\.[a-z]+)?)?/#) != nil, "\(scope)")
            #expect(scope.chain.first == scope && scope.chain.last == scope.root)
        }
        #expect(KeyScope.tableVisual.chain == [.tableVisual, .table, .all])
        #expect(KeyScope.tableVisual.view == .table && KeyScope.text.view == .text && KeyScope.all.view == .all && KeyScope.help.view == .help)
        #expect(KeyScope.all.section == "[keys]" && KeyScope.pdfOverview.section == "[keys.pdf.overview]")
    }
}

@Suite @MainActor struct KeyMapTests {
    private let defaults = KeyBindings(overrides: [:])

    /// What typing `keys` does in `scope`, as the calls it makes.
    private func type(_ keys: String, scope: KeyScope = .all, bindings: KeyBindings? = nil, setup: (RecordingCommands) -> Void = { _ in }) -> [String] {
        let c = RecordingCommands()
        c.keyScope = scope
        setup(c)
        var map = VimKeyMap()
        for e in Keys.events(keys) {
            guard let stroke = KeyStroke(e) else { continue }
            _ = map.press(stroke, scope: scope, bindings: bindings ?? defaults) { action, count in action.run(c, count) }
        }
        return c.log
    }

    @Test func motionsAndCounts() {
        #expect(type("j k ⌃e ⌃y <down> <up>") == ["lines 1", "lines -1", "lines 1", "lines -1", "lines 1", "lines -1"])
        #expect(type("5 j") == ["lines 5"])
        #expect(type("1 2 k") == ["lines -12"])
        #expect(type("3 d u") == ["half 3", "half -1"])                 // a count is for one key
        #expect(type("<space> ⇧<space> b ⌃f ⌃b") == ["pages 1", "pages -1", "pages -1", "pages 1", "pages -1"])
        #expect(type("0 $ h l") == ["horizontal -1000000", "horizontal 1000000", "horizontal -1", "horizontal 1"])
        #expect(type("1 0 j") == ["lines 10"])                           // 0 after a digit is part of the count
        #expect(type("g g G 5 0 G <home> <end>") == ["top", "bottom", "percent 50", "top", "bottom"])
        #expect(type("H L 3 H ⌃o") == ["back 1", "forward 1", "back 3", "back 1"])
    }

    @Test func sequences() {
        #expect(type("g t 3 g t g T") == ["tab-offset 1", "tab-index 2", "tab-offset -1"])
        #expect(type("z a z o z c z R 2 z R z M") == ["fold toggle", "fold open", "fold close", "fold openAll(depth: nil)", "fold openAll(depth: Optional(2))", "fold closeAll"])
        #expect(type("⌃w w ⌃w ⌃w ⌃w p") == ["focus next", "focus next", "focus previous"])
        #expect(type("⌃w h ⌃w j ⌃w k ⌃w l ⌃w ⌃l") == ["focus left", "focus down", "focus up", "focus right", "focus right"])
        #expect(type("g j") == ["lines 1"])                               // a stray key after `g` acts on its own …
        #expect(type("5 g j") == ["lines 5"])                             // … with the count
        #expect(type("z j j") == ["lines 1"])                             // … but `z` and `⌃w` swallow it
        #expect(type("⌃w x j") == ["lines 1"])
        #expect(type("g g g g") == ["top", "top"])
    }

    @Test func theRestOfTheDefaults() {
        #expect(type("/ n N f F s S y Y C") == ["find", "find-next", "find-previous", "filter", "hints-new-tab", "sort", "unsort", "copy", "copy-row", "copy-column"])
        #expect(type("v V ⌃v <esc> ⌃[") == ["visual cells", "visual rows", "visual columns", "clear", "clear"])
        #expect(type("<enter> i . I p t") == ["switch-pane", "switch-pane", "toggle-pane", "pane-position", "page-mode", "overview"])
        #expect(type("e c J K 3 J") == ["fold openSubtree", "fold closeSubtree", "sibling 1", "sibling -1", "sibling 3"])
        #expect(type("r R o q ?") == ["reload", "rotate-left", "open", "close-tab", "help"])
        #expect(type("+ - = ⇧=") == ["zoom 1", "zoom -1", "zoom-reset", "zoom 1"])
        #expect(type("<tab> ⇧<tab> 2 <tab>") == ["tab-offset 1", "tab-offset -1", "tab-offset 2"])
        #expect(type("⌘1 ⌘8 ⌘9") == ["tab-index 0", "tab-index 7", "tab-index last"])
        #expect(type("] [ 3 ]") == ["sheet 1", "sheet -1", "sheet 3"])
        #expect(type("x a w , ⌃g").isEmpty)                               // unbound: nothing
    }

    @Test func scopes() {
        // Text: a second bracket moves by heading, and one alone waits for it.
        #expect(type("] ] [ [ 3 ] ]", scope: .text) == ["heading 1", "heading -1", "heading 3"])
        #expect(type("] j", scope: .text) == ["lines 1"])
        #expect(type("] ]", scope: .textTOC) == ["heading 1"])         // a state has its view's keys
        // Space plays where there is something to play, and pages where there is not.
        #expect(type("<space> ⇧<space>", scope: .image) { $0.plays = true } == ["play-pause", "play-pause"])
        #expect(type("<space> ⇧<space>", scope: .image) == ["pages 1", "pages -1"])
        #expect(type("<space>", scope: .diagram) { $0.plays = true } == ["play-pause"])
        #expect(type("<space> m", scope: .media) { $0.plays = true } == ["play-pause", "mute"])
        #expect(type("<space> ⇧<space>", scope: .json) == ["fold toggle", "fold toggle"])
        // `m`: Markdown in a table's visual mode, mute in media, nothing elsewhere.
        #expect(type("m", scope: .tableVisual) { $0.hasVisualSelection = true } == ["copy-markdown"])
        #expect(type("m", scope: .table).isEmpty)
        #expect(type("m").isEmpty)
        #expect(type("s", scope: .tablePane) == ["sort"])
    }

    @Test func unboundCommandKeysAreLeftToTheMenu() {
        let c = RecordingCommands()
        var map = VimKeyMap()
        func press(_ key: String) -> Bool {
            map.press(KeyStroke(Keys.event(key))!, scope: .all, bindings: defaults) { action, count in action.run(c, count) }
        }
        #expect(press("⌘1"))
        #expect(!press("⌘r"))             // the menu's
        #expect(press("x"))               // swallowed: no beep in a viewer
        #expect(press("⌃g"))
    }

    @Test func halfTypedKeysAreDroppedWhenTheTablesChange() {
        let c = RecordingCommands()
        var map = VimKeyMap()
        let other = KeyBindings(overrides: [:])
        func press(_ key: String, _ b: KeyBindings) {
            _ = map.press(KeyStroke(Keys.event(key))!, scope: .all, bindings: b) { action, count in action.run(c, count) }
        }
        press("5", defaults); press("g", defaults)
        press("g", other)                 // not `5gg`: a fresh `g`
        #expect(c.log.isEmpty)
        press("g", other)
        #expect(c.log == ["top"])
    }
}

@Suite @MainActor struct KeyOverrideTests {
    private func type(_ keys: String, scope: KeyScope = .all, _ b: KeyBindings, setup: (RecordingCommands) -> Void = { _ in }) -> [String] {
        let c = RecordingCommands()
        setup(c)
        var map = VimKeyMap()
        for e in Keys.events(keys) {
            _ = map.press(KeyStroke(e)!, scope: scope, bindings: b) { action, count in action.run(c, count) }
        }
        return c.log
    }

    @Test func overridesAddReplaceAndRemove() {
        let b = KeyBindings(overrides: [.all: [("x", "close-tab"), ("j", "scroll-up"), ("⌃e", "none"), ("=", "zoom-in"), ("<space>", "find")]])
        #expect(b.problems.isEmpty)
        #expect(type("x j ⌃e = <space> k", b) == ["close-tab", "lines -1", "zoom 1", "find", "lines -1"])
        #expect(type("q", b) == ["close-tab"])                            // what is not written stays
    }

    @Test func aViewsSectionWinsOverTheSharedKeys() {
        let b = KeyBindings(overrides: [
            .text: [("t", "none"), ("T", "toggle-toc"), ("j", "half-page-down")],
            .tableVisual: [("m", "none"), ("M", "copy-markdown")],
        ])
        #expect(b.problems.isEmpty)
        #expect(type("t T j", scope: .text, b) == ["overview", "half 1"])  // `t` stops there; `T` is the contents now
        #expect(type("t j", scope: .pdf, b) == ["overview", "lines 1"])
        #expect(type("j", scope: .textTOC, b) == ["half 1"])
        #expect(type("m M", scope: .tableVisual, b) { $0.hasVisualSelection = true } == ["copy-markdown"])
    }

    @Test func freeingAPrefix() {
        // `g` cannot be bound while `gg`, `gt`, `gT`, `gO` start with it …
        let clash = KeyBindings(overrides: [.all: [("g", "go-top")]])
        #expect(clash.problems == ["[keys] \"g\": clashes with \"gg\" (one starts the other); set that to \"none\" first"])
        #expect(type("g g", clash) == ["top"])
        // … and can once they are gone, whatever the order in the file.
        let freed = KeyBindings(overrides: [.all: [("g", "go-top"), ("gg", "none"), ("gt", "none"), ("gT", "none"), ("gO", "none")]])
        #expect(freed.problems.isEmpty)
        #expect(type("g g", freed) == ["top", "top"])
        // A view's own sequence takes the shared single key out of the way there, as `]]` does.
        let seq = KeyBindings(overrides: [.json: [("jj", "go-bottom")]])
        #expect(seq.problems.isEmpty)
        #expect(type("j j", scope: .json, seq) == ["bottom"])
        #expect(type("j j", scope: .text, seq) == ["lines 1", "lines 1"])
    }

    @Test func aDeclaredPrefixFreesItsKey() {
        // `[keys.s]`: `s` alone (sort) goes, without a `"none"` that TOML would not allow beside the table.
        let b = KeyBindings(overrides: [.all: [("ss", "sort"), ("sv", "visual-cells")]], prefixes: [.all: ["s"]])
        #expect(b.problems.isEmpty)
        #expect(type("s s s v s j", b) == ["sort", "visual cells", "lines 1"])
        #expect(b.keys(for: .sort, scope: .all).map(KeyStroke.notation) == ["ss"])
        // In a view's section the shared key is only hidden there.
        let text = KeyBindings(overrides: [.text: [("sh", "go-top")]], prefixes: [.text: ["s"]])
        #expect(text.problems.isEmpty)
        #expect(type("s h", scope: .text, text) == ["top"])
        #expect(type("s", scope: .table, text) == ["sort"])
        // A prefix that already starts other keys keeps them: `gg` lives on beside `gx…`.
        let deep = KeyBindings(overrides: [.all: [("gxy", "copy")]], prefixes: [.all: ["g", "gx"]])
        #expect(deep.problems.isEmpty)
        #expect(type("g x y g g", deep) == ["copy", "top"])
    }

    @Test func whatIsWrongIsLeftOutAndSaid() {
        let b = KeyBindings(overrides: [
            .all: [("5j", "scroll-down"), ("<nope>", "help"), ("q", "fly"), ("ctrl-j", "scroll-down"), ("⌃j", "scroll-up"), ("0", "go-top"), ("x", "close")],
            .help: [("x", "close"), ("j", "open")],
        ])
        #expect(b.problems.count == 6)
        #expect(b.problems.contains("[keys] \"5j\": digits are counts and cannot be bound (only 0 on its own)"))
        #expect(b.problems.contains("[keys] \"<nope>\": not a key"))
        #expect(b.problems.contains("[keys] \"q\" = \"fly\": no such action"))
        #expect(b.problems.contains("[keys] \"⌃j\": bound twice"))
        #expect(b.problems.contains("[keys] \"x\" = \"close\": no such action"))      // the help's action, not a document's
        #expect(b.problems.contains("[keys.help] \"j\" = \"open\": no such action"))
        #expect(type("q ⌃j 0", b) == ["close-tab", "lines 1", "top"])       // the good lines apply
        #expect(b.keys(for: .close, scope: .help).map(KeyStroke.notation) == ["?", "q", "<enter>", "x"])
    }

    @Test func menuShortcuts() {
        let defaults = KeyBindings(overrides: [:])
        #expect(defaults.menuKey(for: .reload)?.notation == "cmd-r")
        #expect(defaults.menuKey(for: .revealInFinder)?.notation == "cmd-R")
        #expect(defaults.menuKey(for: .fullScreen)?.notation == "cmd-ctrl-f")
        #expect(defaults.menuKey(for: .scrollDown) == nil)
        let b = KeyBindings(overrides: [.all: [("⌘r", "none"), ("⌘k", "reload"), ("⌘p", "new-window"), ("⌘n", "scroll-down")], .menu: [("⌘w", "close-window")]])
        #expect(b.problems.isEmpty)
        #expect(b.menuKey(for: .reload)?.notation == "cmd-k")               // a ⌘ key in [keys] is the menu's shortcut
        #expect(b.menuKey(for: .newWindow)?.notation == "cmd-p")           // … and so is a menu action written there
        #expect(b.menuKey(for: .closeWindow)?.notation == "cmd-w")
        #expect(b.menuKey(for: .closeTab) == nil)                       // its key went to Close Window
        #expect(type("⌘n ⌘k", b) == ["lines 1", "reload"])                  // ⌘N scrolls now; the menu no longer has it
        let key = KeyStroke.parse("⌘R")![0].menuKeyEquivalent
        #expect(key.0 == "R" && key.1 == .command)
        #expect(KeyStroke(.space, .control).menuKeyEquivalent.0 == " ")
    }

    @Test func thePickerHasItsOwnKeys() {
        let b = KeyBindings(overrides: [:])
        func action(_ key: String) -> KeyAction? {
            if case .action(let a)? = b.matches(KeyStroke.parse(key)!, scope: .picker).first { return a }
            return nil
        }
        #expect(action("<down>") == .nextItem && action("⌃n") == .nextItem && action("⌃j") == .nextItem)
        #expect(action("<up>") == .previousItem && action("⌃p") == .previousItem && action("⌃k") == .previousItem)
        #expect(action("<enter>") == .accept && action("⌃t") == .acceptNewTab)
        #expect(action("<esc>") == .close && action("⌃c") == .close && action("⌃u") == .clearInput)
        #expect(action("⌃.") == .togglePreview && action("⌃f") == .previewDown && action("⌃b") == .previewUp)
        #expect(action("j") == nil && action("q") == nil)                    // letters type; the documents' keys are not its keys
        // `:` opens it in every view and in an empty window; nothing of it is on ⌘ unless the config says so.
        #expect(type(":", b) == ["pick files"])
        #expect(type("g O", b) == ["pick places"] && PickerKind.parse("#inst") == (.places, "inst"))
        #expect(PickerKind.parse(">sort") == (.commands, "sort") && b.keys(for: .pickCommand, scope: .all).isEmpty)
        if case .action(let a)? = b.matches(KeyStroke.parse(":")!, scope: .empty).first { #expect(a == .pickFile) } else { Issue.record(": is not bound in an empty window") }
        for action in [KeyAction.pickFile, .pickTab, .pickRecent] { #expect(b.menuKey(for: action) == nil) }
        #expect(KeyBindings(overrides: [.menu: [("⌘p", "pick-tab")]]).menuKey(for: .pickTab)?.notation == "cmd-p")
        // The first character of the input says which list.
        #expect(PickerKind.parse("conf sw") == (.files, "conf sw") && PickerKind.parse("") == (.files, ""))
        #expect(PickerKind.parse("@read") == (.tabs, "read") && PickerKind.parse("!") == (.recent, ""))
        // It can be moved to a key of the documents', and the picker's keys rebound.
        let moved = KeyBindings(overrides: [.all: [("<space>f", "pick-file"), ("<space>", "none"), ("j", "accept")], .picker: [("⌃y", "accept"), ("⌃n", "pick-file")]])
        #expect(moved.problems == ["[keys] \"j\" = \"accept\": no such action", "[keys.picker] \"⌃n\" = \"pick-file\": no such action"])
        #expect(type("<space> f", moved) == ["pick files"])
        if case .action(let a)? = moved.matches(KeyStroke.parse("⌃y")!, scope: .picker).first { #expect(a == .accept) } else { Issue.record("⌃y is not bound") }
    }

    @Test func keysForAnAction() {
        let b = KeyBindings(overrides: [:])
        #expect(b.keys(for: .scrollDown, scope: .all).map(KeyStroke.notation) == ["j", "ctrl-e", "<down>"])
        #expect(b.keys(for: .nextHeading, scope: .text).map(KeyStroke.notation) == ["]]"])
        #expect(b.keys(for: .nextSheet, scope: .text).isEmpty)         // hidden by `]]`
        #expect(b.keys(for: .pageDown, scope: .json).map(KeyStroke.notation) == ["ctrl-f", "<pagedown>"])   // Space folds there
        #expect(b.keys(for: .foldToggle, scope: .json).map(KeyStroke.notation) == ["<space>", "shift-<space>", "za"])
    }
}
