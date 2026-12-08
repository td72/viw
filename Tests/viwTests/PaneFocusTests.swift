import AppKit
import Testing
@testable import viw

/// `⌃w` + `w` / `p` / `h` / `j` / `k` / `l` (issue #98): the keyboard goes to the pane that
/// lies that way, and nothing else happens.
@Suite @MainActor struct PaneFocusTests {
    private func example(_ name: String) -> Source {
        .file(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("examples/\(name)"))
    }

    /// A window to hold the view, so that there is a first responder to move (never shown).
    private func host(_ view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled], backing: .buffered, defer: true)
        view.frame = window.contentView!.bounds
        window.contentView!.addSubview(view)
        return window
    }

    @Test func tableGridAndDetailPane() {
        let v = TableDocumentView()
        let window = host(v.view)
        defer { _ = window }
        v.load(source: example("sample.csv"), kind: .table, theme: Theme(), preserveScroll: false)
        v.focus()
        v.scrollLines(1)                            // a row is selected: the pane is on show, on the right
        #expect(!v.detailHasKeyboard)

        v.focusPane(.left); v.focusPane(.up); v.focusPane(.down)
        #expect(!v.detailHasKeyboard)               // nothing lies that way
        v.focusPane(.right)
        #expect(v.detailHasKeyboard)
        v.focusPane(.right); v.focusPane(.up); v.focusPane(.down)
        #expect(v.detailHasKeyboard)                // already there
        v.focusPane(.left)
        #expect(!v.detailHasKeyboard)
        v.focusPane(.next)
        #expect(v.detailHasKeyboard)
        v.focusPane(.previous)
        #expect(!v.detailHasKeyboard)

        // With the pane closed there is nothing in any direction; `⌃w w` opens it and goes in.
        v.toggleDetail()
        #expect(v.detailPaneSize == nil)
        v.focusPane(.right)
        #expect(!v.detailHasKeyboard && v.detailPaneSize == nil)
        v.focusPane(.next)
        #expect(v.detailHasKeyboard && v.detailPaneSize != nil)
        v.focusPane(.next)

        // At the bottom it is down and up.
        var bottom = Theme()
        bottom.detailPaneOnRight = false
        v.load(source: example("sample.csv"), kind: .table, theme: bottom, preserveScroll: true)
        v.focusPane(.right)
        #expect(!v.detailHasKeyboard)
        v.focusPane(.down)
        #expect(v.detailHasKeyboard)
        v.focusPane(.left)
        #expect(v.detailHasKeyboard)
        v.focusPane(.up)
        #expect(!v.detailHasKeyboard)
    }

    @Test func textAndContentsPane() {
        let v = TextDocumentView()
        let window = host(v.view)
        defer { _ = window }
        let filler = String(repeating: "filler paragraph\n\n", count: 80)
        v.load(source: .text("# A\n\n\(filler)## B\n\n\(filler)## C\n\n\(filler)", title: "t"), kind: .markdown, theme: Theme(), preserveScroll: false)
        v.focus()
        #expect(v.keyScope == .text)

        v.focusPane(.right)                         // the pane is closed: nothing that way
        #expect(v.keyScope == .text)
        v.focusPane(.next)                          // `⌃w w` opens it and goes in
        #expect(v.keyScope == .textTOC)
        v.focusPane(.right); v.focusPane(.down)
        #expect(v.keyScope == .textTOC)

        // Leaving with `⌃w` only moves the keyboard: the text stays where it is, whatever
        // heading the pane has selected. (Enter there goes to the heading.)
        v.scrollLines(2)
        v.focusPane(.left)
        #expect(v.keyScope == .text)
        #expect(v.scrollPosition.y == 0)
        v.focusPane(.right)
        #expect(v.keyScope == .textTOC)
        v.focusPane(.previous)
        #expect(v.keyScope == .text && v.scrollPosition.y == 0)
        v.focusPane(.next)
        v.switchPane()                              // Enter
        #expect(v.keyScope == .text && v.scrollPosition.y > 0)

        // A document without headings has no pane to go to.
        v.load(source: .text("no headings\n", title: "t"), kind: .markdown, theme: Theme(), preserveScroll: false)
        v.focusPane(.next)
        #expect(v.keyScope == .text)
    }
}
