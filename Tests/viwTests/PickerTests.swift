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
