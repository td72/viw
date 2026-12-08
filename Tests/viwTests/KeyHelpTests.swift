import Testing
@testable import viw

@Suite struct KeyHelpTests {
    private let defaults = KeyBindings(overrides: [:])

    @Test func keysComeFromTheBindings() {
        let e = KeyHelp.Entry(do: [.goTop, .goBottom], "Top / bottom")
        #expect(e.groups(scope: .all, bindings: defaults) == [[["g", "g"], ["G"]], [["Home"], ["End"]]])
        #expect(e.keysText(scope: .all, bindings: defaults) == "gg / G   Home / End")
        let lines = KeyHelp.Entry(do: [.scrollDown, .scrollUp], "Line down / up")
        #expect(lines.keysText(scope: .all, bindings: defaults) == "j / k   ⌃e / ⌃y   ↓ / ↑")
        // Many keys for one action: three ways at most.
        #expect(KeyHelp.Entry(do: [.switchPane], "Into the pane").groups(scope: .all, bindings: defaults) == [[["Enter"]], [["i"]]])
        #expect(KeyHelp.Entry(do: [.focusLeft, .focusRight], "Panes").keysText(scope: .all, bindings: defaults) == "⌃wh / ⌃wl   ⌃w⌃h / ⌃w⌃l")
        #expect(KeyHelp.Entry(do: [.pageDown, .pageUp], "Pages").groups(scope: .all, bindings: defaults).count == 3)   // many keys: three ways at most
        // A scope shows what is in force there.
        #expect(KeyHelp.Entry(do: [.nextSheet, .previousSheet], "Sheets").keysText(scope: .table, bindings: defaults) == "] / [")
        #expect(KeyHelp.Entry(do: [.nextSheet, .previousSheet], "Sheets").isUnbound(scope: .text, bindings: defaults)) // `]]` took `]`
        #expect(KeyHelp.Entry(do: [.copyMarkdown], "Markdown").keysText(scope: .tableVisual, bindings: defaults) == "m")
        #expect(KeyHelp.Entry(do: [.copyMarkdown], "Markdown").isUnbound(scope: .table, bindings: defaults))
    }

    @Test func aRemappedKeyShowsAsRemapped() {
        let b = KeyBindings(overrides: [.all: [("j", "none"), ("x", "scroll-down"), ("⌃e", "none"), ("<down>", "none")], .text: [("t", "none")]])
        #expect(b.problems.isEmpty)
        #expect(KeyHelp.Entry(do: [.scrollDown, .scrollUp], "Line down / up").keysText(scope: .all, bindings: b) == "x / k   ⌃y   ↑")
        #expect(KeyHelp.Entry(do: [.overview], "Contents").isUnbound(scope: .text, bindings: b))
        #expect(!KeyHelp.Entry(do: [.overview], "Overview").isUnbound(scope: .pdf, bindings: b))
    }

    @Test func literalAndPlainEntries() {
        let e = KeyHelp.Entry("3 g t | ⌘3", "Tab 3")
        #expect(e.groups(scope: .all, bindings: defaults) == [[["3", "g", "t"]], [["⌘3"]]])
        #expect(e.keysText(scope: .all, bindings: defaults) == "3gt   ⌘3")
        let plain = KeyHelp.Entry(plain: "click a link", "Follow the link")
        #expect(plain.groups(scope: .all, bindings: defaults).isEmpty)
        #expect(plain.keysText(scope: .all, bindings: defaults) == "click a link")
        #expect(!plain.isUnbound(scope: .all, bindings: defaults))
    }

    @Test func filterLooksAtKeysActionsAndNotes() {
        let sections = [
            KeyHelp.Section(title: "Move", entries: [KeyHelp.Entry("j / k", "Line down / up"), KeyHelp.Entry("g g / G", "Top / bottom")]),
            KeyHelp.Section(title: "Copy", entries: [KeyHelp.Entry("y", "Copy the selection", "tables: the cell")]),
        ]
        #expect(KeyHelp.filter(sections, "").map(\.title) == ["Move", "Copy"])
        #expect(KeyHelp.filter(sections, "  ").count == 2)
        let top = KeyHelp.filter(sections, "TOP")
        #expect(top.map(\.title) == ["Move"])
        #expect(top[0].entries.map(\.action) == ["Top / bottom"])
        #expect(KeyHelp.filter(sections, "gg").first?.entries.count == 1)        // by key
        #expect(KeyHelp.filter(sections, "cell").map(\.title) == ["Copy"])       // by note
        #expect(KeyHelp.filter(sections, "move").first?.entries.count == 2)      // a title keeps its section whole
        #expect(KeyHelp.filter(sections, "zzz").isEmpty)
    }

    @Test func everyEntryIsAboutActionsThatHaveAKey() {
        for section in KeyHelp.all {
            #expect(!section.entries.isEmpty, "\(section.title)")
            let scope = section.scope ?? .all
            for e in section.entries {
                #expect(!e.action.isEmpty, "\(section.title)")
                for action in e.actions {
                    #expect(action.isValid(in: scope), "\(section.title): \(action.rawValue) is not an action of \(scope.section)")
                    // By default nothing in the help is without a key.
                    #expect(!defaults.keys(for: action, scope: scope).isEmpty, "\(section.title): \(action.rawValue) has no key in \(scope.section)")
                }
            }
        }
    }

    @Test func plainTextListsKeysActionsAndNotes() {
        let text = KeyHelp.plainText([KeyHelp.Section(title: "Move", entries: [
            KeyHelp.Entry(do: [.findNext, .findPrevious], "Next / previous match"),
            KeyHelp.Entry(do: [.scrollFarLeft, .scrollFarRight], "Far left / right", "tables: the first / last column"),
            KeyHelp.Entry(do: [.copyMarkdown], "Not bound here"),
        ])], bindings: defaults)
        #expect(text == "  Move\n    n / N   Next / previous match\n    0 / $   Far left / right (tables: the first / last column)\n\n")
    }
}
