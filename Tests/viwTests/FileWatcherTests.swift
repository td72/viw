import Foundation
import Testing
@testable import viw

@Suite @MainActor struct FileWatcherTests {
    private func temporaryFile(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("viw-watch-\(UUID().uuidString).txt")
        try text.write(to: url, atomically: false, encoding: .utf8)
        return url
    }

    /// Long enough for the watcher's debounce: for checking that nothing was reported.
    private func settle() async throws { try await Task.sleep(nanoseconds: 500_000_000) }

    /// Wait for `condition`, for as long as a slow machine may need (the watcher reopens a
    /// replaced or missing file on a timer); false when it never came true.
    private func wait(for condition: () -> Bool) async throws -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    @Test func touchingTheAccessTimeIsNotAChange() async throws {
        let url = try temporaryFile("one\n")
        defer { try? FileManager.default.removeItem(at: url) }
        var changes = 0
        let watcher = FileWatcher(path: url.path) { changes += 1 }
        defer { _ = watcher }
        try await settle()
        #expect(changes == 0)

        // What opening a PDF with PDFKit does to it: the access time moves, the content does not.
        // The watcher gets an attribute event for it, and a reload on that would loop for ever.
        var times = [timespec(tv_sec: Int(Date().timeIntervalSince1970) + 60, tv_nsec: 0), timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT))]
        #expect(utimensat(AT_FDCWD, url.path, &times, 0) == 0)
        try await settle()
        #expect(changes == 0)

        // Written in place.
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("two\n".utf8))
        try handle.close()
        #expect(try await wait { changes == 1 })

        // Replaced by an atomic save (another file under the same name).
        try "three, and longer\n".write(to: url, atomically: true, encoding: .utf8)
        #expect(try await wait { changes == 2 })
        try await settle()                  // … and once only: the reopened watcher does not report it again
        #expect(changes == 2)

        // Still watching the new file.
        try "four\n".write(to: url, atomically: false, encoding: .utf8)
        #expect(try await wait { changes == 3 })
    }

    @Test func aFileThatGoesAndComesBack() async throws {
        let url = try temporaryFile("one\n")
        defer { try? FileManager.default.removeItem(at: url) }
        var changes = 0
        let watcher = FileWatcher(path: url.path) { changes += 1 }
        defer { _ = watcher }
        try FileManager.default.removeItem(at: url)
        #expect(try await wait { changes == 1 })    // gone: the owner hears (and shows that it cannot be read)
        try "back\n".write(to: url, atomically: false, encoding: .utf8)
        #expect(try await wait { changes == 2 })    // and again when it is there again
        try await settle()
        #expect(changes == 2)
    }
}
