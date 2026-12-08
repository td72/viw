import Testing
@testable import viw

@Suite struct FuzzyTests {
    private func score(_ query: String, _ candidate: String) -> Int? { Fuzzy.match(query, in: candidate)?.score }
    private func positions(_ query: String, _ candidate: String) -> [Int]? { Fuzzy.match(query, in: candidate)?.positions }

    /// The candidates in the order the query ranks them (best first); those that do not match are left out.
    private func rank(_ query: String, _ candidates: [String]) -> [String] {
        candidates.compactMap { c in Fuzzy.match(query, in: c).map { (c, $0.score) } }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    @Test func lettersHaveToAppearInOrder() {
        #expect(score("abc", "a_b_c") != nil)
        #expect(score("abc", "cba") == nil)
        #expect(score("abc", "ab") == nil)
        #expect(score("", "anything") == 0)
        #expect(positions("", "anything") == [])
        #expect(positions("abc", "xxabcxx") == [2, 3, 4])
        #expect(positions("ac", "abc") == [0, 2])
    }

    @Test func smartCase() {
        #expect(score("config", "Config.swift") != nil)        // lower case: any case
        #expect(score("Config", "config.swift") == nil)        // a capital: exactly that
        #expect(score("Config", "Config.swift") != nil)
        #expect(score("kb", "KeyBindings.swift") != nil)
    }

    @Test func termsAreAllRequired() {
        #expect(score("conf swift", "Sources/viw/Config.swift") != nil)
        #expect(score("swift conf", "Sources/viw/Config.swift") != nil)    // in any order
        #expect(score("conf rust", "Sources/viw/Config.swift") == nil)
        #expect(positions("vi co", "viw/Config") == [0, 1, 4, 5])
        #expect(score("  conf   ", "Config") == score("conf", "Config"))   // spaces only separate
    }

    @Test func whereTheLettersLandDecides() {
        // A run beats the same letters scattered.
        #expect(rank("conf", ["c_o_n_f.txt", "config.txt"]) == ["config.txt", "c_o_n_f.txt"])
        // The start of a word, of a path component or of a hump beats the middle of a word.
        #expect(rank("kb", ["workbench.txt", "KeyBindings.swift", "key_bindings.swift"]).last == "workbench.txt")
        #expect(rank("config", ["Sources/viw/Reconfigure.swift", "Sources/viw/Config.swift"]).first == "Sources/viw/Config.swift")
        #expect(rank("tdv", ["Tests/detail/view.txt", "outdatedvalue.txt"]).first == "Tests/detail/view.txt")
        // The letters found as written stay together rather than at the first place each fits.
        #expect(positions("view", "viw/TableDocumentView.swift") == [17, 18, 19, 20])
        #expect(positions("read", "README.md") == [0, 1, 2, 3])
        // Shorter gaps beat longer ones.
        #expect((score("ab", "a-b") ?? 0) > (score("ab", "a----b") ?? 0))
    }

    @Test func positionsAreAscendingAndTheRightLetters() {
        let candidates = ["Sources/viw/KeyBindings.swift", "Tests/viwTests/KeyBindingsTests.swift", "README.md", "examples/config.default.toml", "日本語のファイル名.md"]
        for query in ["kbs", "viw", "test", "md", "s", "exdef", "本語"] {
            for c in candidates {
                guard let m = Fuzzy.match(query, in: c) else { continue }
                let chars = Array(c.lowercased())
                #expect(m.positions == m.positions.sorted() && Set(m.positions).count == m.positions.count, "\(query) in \(c)")
                #expect(String(m.positions.map { chars[$0] }) == query, "\(query) in \(c): \(m.positions)")
            }
        }
    }

    @Test func tooLongToMatch() {
        #expect(score("a", String(repeating: "a", count: Fuzzy.maxLength)) != nil)
        #expect(score("a", String(repeating: "a", count: Fuzzy.maxLength + 1)) == nil)
    }
}
