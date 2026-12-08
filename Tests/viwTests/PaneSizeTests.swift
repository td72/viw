import AppKit
import Testing
@testable import viw

/// The side panes keep their size through everything that lays them out again (issue #104:
/// they lost a point per reload, and far more each time they were hidden and shown).
@Suite @MainActor struct PaneSizeTests {
    private func example(_ name: String) -> Source {
        .file(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("examples/\(name)"))
    }

    /// Let work queued on the main queue run (the trees unfold and select a row there).
    private func turn() async { await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } } }

    @Test func tableDetailPane() {
        let v = TableDocumentView()
        v.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        v.load(source: example("sample.csv"), kind: .table, theme: Theme(), preserveScroll: false)
        #expect(v.detailPaneSize == nil)            // nothing selected yet
        v.scrollLines(1)
        #expect(v.detailPaneSize == 320)
        for _ in 0..<10 { v.load(source: example("sample.csv"), kind: .table, theme: Theme(), preserveScroll: true) }
        #expect(v.detailPaneSize == 320)            // a reload used to cost a point
        for _ in 0..<20 { v.scrollLines(1); v.scrollLines(-1) }
        for _ in 0..<5 { v.toggleDetail(); v.toggleDetail() }
        #expect(v.detailPaneSize == 320)
        for width in [1100, 1300, 900, 1200] as [CGFloat] { v.view.frame.size.width = width }
        #expect(v.detailPaneSize == 320)
        // Too narrow for it: it gives way, and comes back when there is room again.
        v.view.frame.size.width = 400
        #expect((v.detailPaneSize ?? 0) < 320)
        v.view.frame.size.width = 1200
        v.load(source: example("sample.csv"), kind: .table, theme: Theme(), preserveScroll: true)
        #expect(v.detailPaneSize == 320)
        // At the bottom it starts at its own height.
        var bottom = Theme()
        bottom.detailPaneOnRight = false
        v.load(source: example("sample.csv"), kind: .table, theme: bottom, preserveScroll: true)
        for _ in 0..<5 { v.load(source: example("sample.csv"), kind: .table, theme: bottom, preserveScroll: true) }
        #expect(v.detailPaneSize == 180)
    }

    @Test func jsonAndZipPanes() async {
        let json = JSONDocumentView()
        json.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        json.load(source: example("sample.json"), kind: .json, theme: Theme(), preserveScroll: false)
        let zip = ArchiveDocumentView()
        zip.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        zip.load(source: example("sample.zip"), kind: .archive, theme: Theme(), preserveScroll: false)
        await turn()
        #expect(json.paneSizeOnScreen == 320)
        #expect(zip.paneSizeOnScreen == 320)

        for _ in 0..<10 { json.toggleDetail(); json.toggleDetail(); zip.toggleDetail(); zip.toggleDetail() }
        #expect(json.paneSizeOnScreen == 320)       // hiding and showing it used to halve it in ten goes
        #expect(zip.paneSizeOnScreen == 320)
        for width in [1100, 1300, 900, 1200] as [CGFloat] {
            json.view.frame.size.width = width
            zip.view.frame.size.width = width
        }
        #expect(json.paneSizeOnScreen == 320)
        #expect(zip.paneSizeOnScreen == 320)
        for _ in 0..<10 {
            json.load(source: example("sample.json"), kind: .json, theme: Theme(), preserveScroll: true)
            zip.load(source: example("sample.zip"), kind: .archive, theme: Theme(), preserveScroll: true)
            await turn()
        }
        #expect(json.paneSizeOnScreen == 320)
        #expect(zip.paneSizeOnScreen == 320)
        // Too narrow: the tree keeps 30 % and the pane takes what is left, then comes back.
        json.view.frame.size.width = 400
        #expect((json.paneSizeOnScreen ?? 0) < 320)
        json.view.frame.size.width = 1200
        #expect(json.paneSizeOnScreen == 320)
    }
}
