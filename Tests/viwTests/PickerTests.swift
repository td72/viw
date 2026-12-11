import AppKit
import Testing
@testable import viw

@Suite struct PickerSourceTests {
    private static var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func all(_ source: PickerSource) async -> [PickerItem] {
        var out: [PickerItem] = []
        for await batch in source.items() { out += batch }
        return out
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("viw-picker-\(UUID().uuidString)").standardizedFileURL
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func theFilePickerLooksFromTheRepositoryRoot() throws {
        let repo = Self.repository
        #expect(PickerSources.gitRoot(of: repo.appendingPathComponent("Sources/viw"))?.path == repo.path)
        #expect(PickerSources.root(for: repo.appendingPathComponent("Sources/viw/Fuzzy.swift")).path == repo.path)
        // Outside any repository: the document's own directory.
        let loose = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: loose) }
        #expect(PickerSources.gitRoot(of: loose) == nil)
        #expect(PickerSources.root(for: loose.appendingPathComponent("a.md")).path == loose.path)
    }

    @Test func filesOfARepositoryAreWhatGitHasOrWouldAdd() async {
        let repo = Self.repository
        var opened: [(String, PickerAcceptMode)] = []
        let items = await all(PickerSources.files(root: repo) { url, mode in opened.append((url.lastPathComponent, mode)) })
        let paths = Set(items.map(\.text))
        #expect(paths.contains("Package.swift"))
        #expect(paths.contains("Sources/viw/Fuzzy.swift"))
        #expect(paths.contains("Tests/viwTests/PickerTests.swift"))
        #expect(!paths.contains { $0.hasPrefix(".build/") || $0.hasPrefix(".git/") })      // ignored, and git's own
        #expect(items.count < PickerSources.fileLimit)
        // What viw can show comes before what it cannot.
        #expect(items.first { $0.text == "README.md" }?.priority == 0)
        #expect(items.first { $0.text == "Tests/viwTests/Fixtures/badcrc.zip" }?.priority == 0)
        // Choosing one opens that file, the way that was asked.
        items.first { $0.text == "Package.swift" }?.accept(.newTab)
        #expect(opened.count == 1 && opened[0].0 == "Package.swift" && opened[0].1 == .newTab)
    }

    @Test func filesOutsideARepositoryAreWalked() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("docs/deep"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".hidden"), withIntermediateDirectories: true)
        for name in ["a.md", "docs/b.md", "docs/deep/c.csv", ".secret", ".hidden/d.md", "blob.xyz"] {
            try "x".write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let source = PickerSources.files(root: root) { _, _ in }
        let items = await all(source)
        #expect(Set(items.map(\.text)) == ["a.md", "docs/b.md", "docs/deep/c.csv", "blob.xyz"])     // no hidden files, no directories
        #expect(items.first { $0.text == "blob.xyz" }?.priority == 1)                             // not something viw shows
        #expect(source.offersNewTab && source.note?() == nil)
        #expect(await all(PickerSources.files(root: root.appendingPathComponent(".hidden/nowhere")) { _, _ in }).isEmpty)
    }

    @Test func tabsAndRecentFiles() async {
        var selected: [Int] = []
        let tabs = await all(PickerSources.tabs([("a.md", "~/notes"), ("b.csv", "~/data")]) { selected.append($0) })
        #expect(tabs.map(\.text) == ["a.md", "b.csv"])
        #expect(tabs.map(\.detail) == ["~/notes", "~/data"])
        tabs[1].accept(.here)
        #expect(selected == [1])

        var opened: [String] = []
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let recent = await all(PickerSources.recent([home.appendingPathComponent("notes/a.md"), URL(fileURLWithPath: "/etc/hosts")]) { url, _ in opened.append(url.path) })
        #expect(recent.map(\.text) == ["~/notes/a.md", "/etc/hosts"])
        recent[1].accept(.here)
        #expect(opened == ["/etc/hosts"])
    }

    @Test func recentFilesAreKeptNewestFirst() throws {
        let suite = "viw-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let recent = RecentFiles(defaults: defaults)
        #expect(recent.paths.isEmpty)
        let repo = Self.repository
        recent.note(repo.appendingPathComponent("README.md"))
        recent.note(repo.appendingPathComponent("Package.swift"))
        recent.note(repo.appendingPathComponent("gone.md"))
        recent.note(repo.appendingPathComponent("Sources/../README.md"))          // the same file again: to the front
        #expect(recent.paths.map { ($0 as NSString).lastPathComponent } == ["README.md", "gone.md", "Package.swift"])
        #expect(recent.urls.map(\.lastPathComponent) == ["README.md", "Package.swift"])     // only what is still there
        // What viw unpacked into the temporary directory is not remembered.
        recent.note(FileManager.default.temporaryDirectory.appendingPathComponent("viw-zip/entry.md"))
        #expect(recent.paths.count == 3)
        for i in 0..<(RecentFiles.limit + 20) { recent.note(URL(fileURLWithPath: "/tmp-does-not-exist/\(i).md")) }
        #expect(recent.paths.count == RecentFiles.limit)
    }

    @Test func rowsShowWhatMatched() {
        let item = PickerItem(text: "Sources/viw/Config.swift", detail: "~/src") { _ in }
        let row = PickerOverlay.rowText(item, matched: [12, 13, 14, 15])
        #expect(row.string == "Sources/viw/Config.swift   ~/src")
        var bold: [String] = []
        row.enumerateAttribute(.font, in: NSRange(location: 0, length: row.length)) { value, range, _ in
            if let font = value as? NSFont, font.fontDescriptor.symbolicTraits.contains(.bold) { bold.append((row.string as NSString).substring(with: range)) }
        }
        #expect(bold == ["Conf"])
        // Positions count characters, also where one is more than a UTF-16 unit.
        let emoji = PickerOverlay.rowText(PickerItem(text: "😀/日本語.md") { _ in }, matched: [2, 3])
        var marked = ""
        emoji.enumerateAttribute(.font, in: NSRange(location: 0, length: emoji.length)) { value, range, _ in
            if let font = value as? NSFont, font.fontDescriptor.symbolicTraits.contains(.bold) { marked += (emoji.string as NSString).substring(with: range) }
        }
        #expect(marked == "日本")
    }
}

/// `>`: the actions by name, for the view on show.
@Suite @MainActor struct PickerCommandTests {
    private func all(_ source: PickerSource) async -> [PickerItem] {
        var out: [PickerItem] = []
        for await batch in source.items() { out += batch }
        return out
    }

    @Test func commandsOfATable() async throws {
        var ran: [KeyAction] = []
        let b = KeyBindings(overrides: [:])
        let source = PickerSources.commands(sections: [KeyHelp.table, KeyHelp.tableVisual] + KeyHelp.common, scope: .table,
                                            menu: [(.copy, "Copy"), (.newWindow, "New Window"), (.pickCommand, "Command Palette…")], bindings: b) { ran.append($0) }
        let items = await all(source)
        let texts = items.map(\.text)
        #expect(Set(texts).count == texts.count)                                // each action once
        #expect(texts.contains("scroll-down — Line down / up") && texts.contains("scroll-up — Line down / up"))
        #expect(items.first { $0.text.hasPrefix("sort ") }?.detail == "s")       // its key in this view
        #expect(!texts.contains { $0.hasPrefix("copy-markdown ") })              // visual mode's own: not while the grid has no selection
        #expect(items.first { $0.text == "new-window — New Window" }?.detail == "⌘n") // only the menu has it
        #expect(items.first { $0.text == "pick-command — Command Palette" }?.detail == "")
        #expect(source.verb == "run")
        try #require(items.first { $0.text.hasPrefix("sort ") }).accept(.here)
        #expect(ran == [.sort])
        // What was run lately comes first when nothing is typed.
        let again = await all(PickerSources.commands(sections: [KeyHelp.table], scope: .table, menu: [], bindings: b) { _ in })
        #expect(again.min { $0.priority < $1.priority }?.text.hasPrefix("sort ") == true)
    }
}

/// The file beside the list.
@Suite @MainActor struct PickerPreviewTests {
    private static var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test func showsAFileAsATabWould() throws {
        let repo = Self.repository
        let pane = PickerPreview(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        pane.show(repo.appendingPathComponent("examples/sample.md"))
        #expect(pane.subviews.contains { $0 is NSScrollView || !$0.subviews.isEmpty })
        if case .markdown? = pane.shownKind {} else { Issue.record("not shown as Markdown") }
        pane.show(repo.appendingPathComponent("examples/sample.csv"))
        if case .table? = pane.shownKind {} else { Issue.record("not shown as a table") }
        pane.scroll(1)                                                          // nothing to see here, but it must not trap
        // Clicks go through it: the keyboard stays in the input.
        #expect(pane.hitTest(NSPoint(x: 100, y: 100)) == nil)
        // What cannot be shown says why, and nothing is left of the file before.
        pane.show(repo.appendingPathComponent("examples/gone.md"))
        #expect(pane.shownKind == nil && pane.messageText == "No such file")
        pane.show(nil)
        #expect(pane.file == nil && pane.messageText.isEmpty)
    }

    @Test func largeTextIsNotRead() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("viw-preview-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let big = dir.appendingPathComponent("big.csv"), image = dir.appendingPathComponent("big.png"), small = dir.appendingPathComponent("small.md")
        let bytes = Data(count: PickerPreview.sizeLimit + 1)
        try bytes.write(to: big)
        try bytes.write(to: image)
        try "x".write(to: small, atomically: true, encoding: .utf8)
        #expect(PickerPreview.refusal(for: big) == "Too large to preview")
        #expect(PickerPreview.refusal(for: image) == nil)                       // decoded at the size it is shown
        #expect(PickerPreview.refusal(for: small) == nil)
        #expect(PickerPreview.refusal(for: dir) == "No such file")              // a directory is not a file to show
    }

    @Test func onlyFileListsHaveOne() async {
        let repo = Self.repository
        let files = PickerSources.files(root: repo.appendingPathComponent("examples")) { _, _ in }
        var first: PickerItem?
        for await batch in files.items() where first == nil { first = batch.first }
        #expect(files.previews && first?.file != nil)
        #expect(PickerSources.recent([repo.appendingPathComponent("README.md")]) { _, _ in }.previews)
        #expect(!PickerSources.tabs([("a.md", "~")]) { _ in }.previews)
        #expect(!PickerSources.commands(sections: [], scope: .all, menu: []) { _ in }.previews)
    }
}

/// What `#` lists in each kind of view (the places a picker can go to in the document).
@Suite @MainActor struct PickerPlacesTests {
    private func example(_ name: String) -> Source {
        .file(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("examples/\(name)"))
    }

    private func all(_ source: PickerSource) async -> [PickerItem] {
        var out: [PickerItem] = []
        for await batch in source.items() { out += batch }
        return out
    }

    private func load<V: DocumentView>(_ view: V, _ name: String) -> V {
        view.view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        view.load(source: example(name), kind: FileKind.of(example(name)), theme: Theme(), preserveScroll: false)
        return view
    }

    @Test func headingsWithTheOnesAboveThem() async throws {
        let v = load(TextDocumentView(), "sample.md")
        let source = try #require(v.places())
        let items = await all(source)
        // The one title everything is under is not repeated in front of each.
        #expect(items.map(\.text).prefix(4) == ["viw — markdown viewer (vi/vim)", "Headings & inline", "Headings & inline › Level 3",
                                                "Headings & inline › Level 3 › Level 4"])
        let two = TextDocumentView()
        two.load(source: .text("# A\n\n## Same\n\n# B\n\n## Same\n", title: "t"), kind: .markdown, theme: Theme(), preserveScroll: false)
        #expect(await all(try #require(two.places())).map(\.text) == ["A", "A › Same", "B", "B › Same"])
        #expect(source.initial == nil && source.verb == "go")       // at the top, above the first heading
        // The text follows the selection, comes back when the picker is left, and goes there when one is chosen.
        var jumps = 0
        v.onJump = { jumps += 1 }
        let code = try #require(items.first { $0.text == "Code" })
        code.preview?()
        let previewed = v.scrollPosition.y
        #expect(previewed > 0 && jumps == 0)
        source.cancel?()
        #expect(v.scrollPosition.y == 0)
        code.accept(.here)
        #expect(v.scrollPosition.y == previewed && jumps == 1)     // remembered for `H`
        // Text without headings has no places.
        #expect(load(TextDocumentView(), "config.toml").places() == nil)
    }

    @Test func sheetsTablesAndPages() async throws {
        let book = load(TableDocumentView(), "sample.xlsx")
        let sheets = await all(try #require(book.places()))
        #expect(sheets.count > 1 && book.places()?.initial == 0)
        sheets[1].accept(.here)
        #expect(book.status?.hasPrefix(sheets[1].text) == true && book.places()?.initial == 1)

        let database = load(TableDocumentView(), "sample.sqlite")
        #expect(await all(try #require(database.places())).isEmpty == false)
        #expect(load(TableDocumentView(), "sample.csv").places() == nil)       // one table: nowhere to go

        let diagram = load(ImageDocumentView(), "sample.drawio")
        let pages = await all(try #require(diagram.places()))
        #expect(pages.count > 1)
        pages[1].accept(.here)
        #expect(diagram.status?.hasPrefix(pages[1].text) == true)
    }

    @Test func archiveEntries() async throws {
        let v = load(ArchiveDocumentView(), "sample.zip")
        var opened: [URL] = []
        v.onOpenTab = { opened.append($0) }
        let source = try #require(v.places())
        let items = await all(source)
        #expect(source.offersNewTab && !items.isEmpty)
        #expect(!items.contains { $0.text.hasSuffix("/") })                     // files, by their whole path
        let nested = try #require(items.first { $0.text.contains("/") })
        nested.accept(.here)
        #expect(opened.isEmpty)                                                 // Enter only goes to it in the tree
        nested.accept(.newTab)
        #expect(opened.map(\.lastPathComponent) == [(nested.text as NSString).lastPathComponent])
    }
}
