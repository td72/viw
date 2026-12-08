import Foundation

/// Fuzzy matching for the picker, after fzf: the letters of the query have to appear in the
/// candidate in order, and the score says how good a place they found — runs of consecutive
/// letters, the start of a word or of a path component and camelCase humps count for more,
/// gaps between the letters count against. Pure functions: no UI, no source.
enum Fuzzy {
    struct Match: Equatable {
        let score: Int
        /// Which characters of the candidate matched (offsets into its characters, ascending).
        let positions: [Int]
    }

    /// A query split into its terms once, to be matched against many candidates.
    struct Query {
        /// Each term with the characters to compare (lowercased unless the term has a capital).
        fileprivate let terms: [(chars: [Character], caseSensitive: Bool)]
        var isEmpty: Bool { terms.isEmpty }

        /// Terms are separated by spaces and all of them have to match (`conf swift`).
        /// Smart case: a term in lower case ignores case, one with a capital does not.
        init(_ text: String) {
            terms = text.split(separator: " ").map { term in
                let sensitive = term.contains { $0.isUppercase }
                return (Array(sensitive ? String(term) : term.lowercased()), sensitive)
            }
        }
    }

    /// A candidate with its characters taken apart once: a list is matched again on every key.
    struct Candidate {
        let text: String
        fileprivate let original: [Character]
        fileprivate let lowered: [Character]

        init(_ text: String) {
            self.text = text
            original = Array(text)
            // One character each, so that positions mean the same in both (ß stays ß).
            lowered = original.map { c in
                let l = c.lowercased()
                return l.count == 1 ? l.first! : c
            }
        }
    }

    static func match(_ query: String, in candidate: String) -> Match? { match(Query(query), in: Candidate(candidate)) }

    /// nil when a term does not match. An empty query matches everything with score 0.
    static func match(_ query: Query, in candidate: Candidate) -> Match? {
        guard !query.terms.isEmpty else { return Match(score: 0, positions: []) }
        guard candidate.original.count <= maxLength else { return nil }
        var score = 0
        var positions = Set<Int>()
        for term in query.terms {
            let text = term.caseSensitive ? candidate.original : candidate.lowered
            guard let m = best(term.chars, in: text, original: candidate.original) else { return nil }
            score += m.score
            positions.formUnion(m.positions)
        }
        return Match(score: score, positions: positions.sorted())
    }

    /// Candidates longer than this are not matched (a path is never that long; a line of a
    /// minified file can be, and the table below is quadratic in it).
    static let maxLength = 400

    private static let scoreMatch = 16
    private static let gapStart = -3
    private static let gapExtension = -1
    /// The first letter of a word or of a path component, after a separator.
    private static let bonusBoundary = 8
    /// A capital after a lower-case letter, a digit after a letter.
    private static let bonusCamel = 7
    private static let bonusConsecutive = 4
    /// The first letter of the query counts double where it lands.
    private static let firstLetterMultiplier = 2

    /// What a character is worth as a place to match, from what stands before it.
    private static func bonus(_ original: [Character], at i: Int) -> Int {
        guard i > 0 else { return bonusBoundary }
        let before = original[i - 1], here = original[i]
        if before == "/" || before == "\\" { return bonusBoundary + 2 } // a path component: the best place
        if !(before.isLetter || before.isNumber) { return (here.isLetter || here.isNumber) ? bonusBoundary : 0 }
        if before.isLowercase, here.isUppercase { return bonusCamel }
        if before.isLetter, here.isNumber { return bonusCamel }
        return 0
    }

    /// The best-scoring way to find `pattern` in `text` as a subsequence (Smith–Waterman over
    /// the stretch that can hold it, as fzf's second algorithm does).
    private static func best(_ pattern: [Character], in text: [Character], original: [Character]) -> Match? {
        let m = pattern.count, n = text.count
        guard m > 0, m <= n else { return m == 0 ? Match(score: 0, positions: []) : nil }
        // The stretch from the first place the pattern can start to the last place it can end.
        var first = -1, pi = 0, last = -1
        for (i, c) in text.enumerated() where pi < m {
            if c == pattern[pi] {
                if pi == 0 { first = i }
                pi += 1
                if pi == m { last = i }
            }
        }
        guard pi == m, first >= 0 else { return nil }
        // … and the last occurrence of the final letter after that widens the end.
        for i in stride(from: n - 1, through: last, by: -1) where text[i] == pattern[m - 1] { last = i; break }
        let width = last - first + 1

        // score[i][j]: best score with pattern[...i] matched and pattern[i] at text[first + j].
        // run[i][j]: how many letters in a row end there.
        var score = [Int](repeating: Int.min / 2, count: m * width)
        var run = [Int](repeating: 0, count: m * width)
        let bonuses = (0..<width).map { bonus(original, at: first + $0) }
        for i in 0..<m {
            // The best score of row i - 1 at least two columns back, with the gap to here paid:
            // kept as the columns go by, so a cell costs the same however wide the stretch is.
            var overGap = Int.min / 2
            for j in i..<width {
                if i > 0, j >= 2 {
                    overGap = max(overGap + gapExtension, score[(i - 1) * width + j - 2] + gapStart)
                }
                guard text[first + j] == pattern[i] else { continue }
                var best = Int.min / 2, length = 0
                if i == 0 {
                    best = scoreMatch + bonuses[j] * firstLetterMultiplier
                    length = 1
                } else if j > 0 {
                    // pattern[i - 1] sits right before: a run.
                    let diagonal = score[(i - 1) * width + j - 1]
                    if diagonal > Int.min / 4 {
                        length = run[(i - 1) * width + j - 1] + 1
                        // In a run, the place bonus of where the run began carries on.
                        var b = bonuses[j]
                        if length > 1 { b = max(b, bonusConsecutive, bonuses[j - length + 1]) }
                        best = diagonal + scoreMatch + b
                    }
                    // … or it matched further left, with a gap in between.
                    if overGap > Int.min / 4, overGap + scoreMatch + bonuses[j] > best {
                        best = overGap + scoreMatch + bonuses[j]
                        length = 1
                    }
                }
                score[i * width + j] = best
                run[i * width + j] = best > Int.min / 4 ? length : 0
            }
        }
        // The best end, then back along the choices that made it.
        var end = -1, total = Int.min / 2
        for j in (m - 1)..<width where score[(m - 1) * width + j] > total {
            total = score[(m - 1) * width + j]
            end = j
        }
        guard end >= 0, total > Int.min / 4 else { return nil }
        var positions = [Int](repeating: 0, count: m)
        var j = end
        for i in stride(from: m - 1, through: 0, by: -1) {
            positions[i] = first + j
            guard i > 0 else { break }
            if run[i * width + j] > 1 {
                j -= 1 // came along the run
            } else {
                // came over a gap (or straight on): the column of row i - 1 that gives this score
                let target = score[i * width + j] - scoreMatch - bonuses[j]
                var found = j - 1
                for k in stride(from: j - 1, through: i - 1, by: -1) {
                    let s = score[(i - 1) * width + k]
                    guard s > Int.min / 4 else { continue }
                    let via = k == j - 1 ? s : s + gapStart + gapExtension * (j - k - 2)
                    if via == target || (k == j - 1 && s + scoreMatch + max(bonuses[j], 0) == score[i * width + j]) { found = k; break }
                }
                j = found
            }
        }
        return Match(score: total, positions: positions)
    }
}
