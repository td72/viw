import Foundation
import TOMLDecoder

/// User configuration, read from `$XDG_CONFIG_HOME/viw/config.toml`
/// (default `~/.config/viw/config.toml`) or the file named by `VIW_CONFIG`.
///
/// The file is TOML. A file that does not parse is not used at all (what was in force
/// stays); a value that makes no sense is left out and the rest applies. Either way
/// `problems` says what was wrong.
struct Config {
    var font: String?          // body font family, e.g. "Hiragino Sans"
    var codeFont: String?      // code font family, e.g. "JetBrains Mono"
    var size: CGFloat?         // base font size in points
    var codeScale: CGFloat?    // code size relative to body (default 0.88)
    var maxWidth: CGFloat?     // readable column width in points (default 900)
    var detailPane: DetailPane?  // where a detail pane goes
    var pdfMode: PDFMode?        // PDF: continuous scrolling or one page at a time
    var toc: TOC?                // Markdown table of contents
    var closeEmpty: CloseEmpty?  // `q` / ⌘W on a window with no tabs
    /// `[keys]` and its sections: the key and the action of each binding, as written.
    var keys: [KeyScope: [(key: String, action: String)]] = [:]
    /// Key prefixes declared as tables (`[keys.s]`), by scope: the keys the table makes into
    /// the start of sequences, so whatever they were bound to on their own goes.
    var keyPrefixes: [KeyScope: [String]] = [:]
    /// What was wrong with the file, one line each.
    var problems: [String] = []
    /// The file is not TOML: nothing of it was read.
    var syntaxError = false

    // The settings that are a choice. The raw value is what the config writes, and the first
    // case is what viw does when the setting is not there.
    enum DetailPane: String, ConfigChoice { case right, bottom }
    enum PDFMode: String, ConfigChoice { case scroll, page }
    enum TOC: String, ConfigChoice { case closed, open }
    /// `window`: close it; `keep`: leave it open; `quit`: quit viw.
    enum CloseEmpty: String, ConfigChoice { case window, keep, quit }

    /// The settings by the name the config uses.
    private enum Setting: String, CaseIterable {
        case font
        case codeFont = "code_font"
        case size
        case codeScale = "code_scale"
        case maxWidth = "max_width"
        case detailPane = "detail_pane"
        case pdfMode = "pdf_mode"
        case toc
        case closeEmpty = "close_empty"
        case keys
    }

    static var path: URL {
        let env = ProcessInfo.processInfo.environment
        if let p = env["VIW_CONFIG"], !p.isEmpty { return URL(fileURLWithPath: NSString(string: p).expandingTildeInPath) }
        let base = env["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory() + "/.config"
        let new = URL(fileURLWithPath: base + "/viw/config.toml")
        if FileManager.default.fileExists(atPath: new.path) { return new }
        // The app was called mdv before; keep reading its config until the user moves it.
        let old = URL(fileURLWithPath: base + "/mdv/config.toml")
        return FileManager.default.fileExists(atPath: old.path) ? old : new
    }

    // MARK: - The config in force

    private static var current: Config?

    /// The config in force: the file as it last parsed (read on first use).
    static func load() -> Config {
        if let current { return current }
        return reload()
    }

    /// Read the file again and put it in force — settings and key tables. A file with a
    /// syntax error changes nothing; the returned config then only carries the complaint.
    @discardableResult
    static func reload() -> Config {
        let fresh = FileManager.default.contents(atPath: path.path).map { parse(String(decoding: $0, as: UTF8.self)) } ?? Config()
        if fresh.syntaxError {
            if current == nil { current = Config() }
            return fresh
        }
        var adopted = fresh
        let bindings = KeyBindings(overrides: fresh.keys, prefixes: fresh.keyPrefixes)
        adopted.problems += bindings.problems
        current = adopted
        KeyBindings.shared = bindings
        return adopted
    }

    /// A config file that says what viw does with no config at all: every setting at its
    /// default and every default key. Something to copy from (`viw --default-config`).
    static var defaultText: String {
        let theme = Theme() // the built-in values, untouched by any config
        func number(_ v: CGFloat) -> String { v == v.rounded() ? String(Int(v)) : String(Double(v)) }
        /// `commentedOut`: a setting with no default to write, shown as an example.
        func line(_ setting: Setting, _ value: String, _ comment: String, commentedOut: Bool = false) -> String {
            ((commentedOut ? "# " : "") + "\(setting.rawValue) = \(value)").padding(toLength: 30, withPad: " ", startingAt: 0) + "# " + comment
        }
        /// A choice at its default, with what else it can be: `"right"`, then `"right" or "bottom"`.
        func choice<T: ConfigChoice>(_ setting: Setting, _: T.Type, _ comment: String) -> String {
            let all = T.allCases.map { "\"\($0.rawValue)\"" }
            return line(setting, all[0], comment + ": " + all.dropLast().joined(separator: ", ") + " or " + all[all.count - 1])
        }
        return """
        # viw's defaults, written out as a config file: with this in ~/.config/viw/config.toml
        # nothing changes. Copy the lines you want to change into your own config.
        # Generated by `viw --default-config`.

        \(line(.font, "\"\"", "body / heading font family; unset: the system font", commentedOut: true))
        \(line(.codeFont, "\"\"", "code font family; unset: SF Mono", commentedOut: true))
        \(line(.size, number(theme.defaultSize), "base font size in points"))
        \(line(.codeScale, number(theme.codeScale), "code size relative to body"))
        \(line(.maxWidth, number(theme.maxWidth), "readable column width in points"))
        \(choice(.detailPane, DetailPane.self, "detail pane"))
        \(choice(.pdfMode, PDFMode.self, "PDF"))
        \(choice(.toc, TOC.self, "Markdown table of contents"))
        \(choice(.closeEmpty, CloseEmpty.self, "q on a window with no tabs"))

        # Keys. [keys] is every document view; [keys.<view>] wins over it in that view, and
        # [keys.<view>.<state>] in that state. help, empty and menu stand on their own.


        """ + KeyBindings(overrides: [:]).toml
    }

    // MARK: - Parsing

    static func parse(_ text: String) -> Config {
        var c = Config()
        let table: TOMLTable
        do {
            table = try TOMLTable(source: text)
        } catch {
            c.syntaxError = true
            c.problems = ["not valid TOML: \(error)"]
            return c
        }
        for raw in table.keys.sorted() {
            // `code-scale`, `Code_Scale` and `code_scale` are the same setting.
            guard let setting = Setting(rawValue: raw.lowercased().replacingOccurrences(of: "-", with: "_")) else {
                c.problems.append("\(raw): no such setting")
                continue
            }
            switch setting {
            case .font: c.font = string(table, raw, &c).flatMap { $0.isEmpty ? nil : $0 }
            case .codeFont: c.codeFont = string(table, raw, &c).flatMap { $0.isEmpty ? nil : $0 }
            case .size: c.size = number(table, raw, 8...48, &c)
            case .codeScale: c.codeScale = number(table, raw, 0.5...1.5, &c)
            case .maxWidth: c.maxWidth = number(table, raw, 300...10_000, &c)
            case .detailPane: c.detailPane = choice(table, raw, &c)
            case .pdfMode: c.pdfMode = choice(table, raw, &c)
            case .toc: c.toc = choice(table, raw, &c)
            case .closeEmpty: c.closeEmpty = choice(table, raw, &c)
            case .keys:
                if let keys = try? table.table(forKey: raw) { collect(keys, scope: .all, prefix: "", into: &c) } else { c.problems.append("keys: must be a table ([keys])") }
            }
        }
        return c
    }

    /// `[keys]`: a string is a binding. A table is a section when its name is one
    /// (`[keys.text]`, `[keys.table.visual]`); otherwise it is a key prefix, and what is
    /// inside continues it: `[keys.s]` with `v = "…"` binds `sv`.
    private static func collect(_ table: TOMLTable, scope: KeyScope, prefix: String, into c: inout Config) {
        let here = scope.section
        for key in table.keys.sorted() {
            if let action = try? table.string(forKey: key) {
                c.keys[scope, default: []].append((prefix + key, action))
            } else if let inner = try? table.table(forKey: key) {
                if prefix.isEmpty, let section = KeyScope(rawValue: scope == .all ? key : scope.rawValue + "." + key) {
                    collect(inner, scope: section, prefix: "", into: &c)
                } else if let strokes = KeyStroke.parse(prefix + key), strokes.count <= 2, strokes[0].digit == nil {
                    c.keyPrefixes[scope, default: []].append(prefix + key)
                    collect(inner, scope: scope, prefix: prefix + key, into: &c)
                } else {
                    // Longer than a prefix would be: far more likely a section name gone wrong.
                    c.problems.append("\(here) \"\(prefix + key)\": not a section (\(KeyScope.sectionNames)) nor a key prefix (one or two keys)")
                }
            } else {
                c.problems.append("\(here) \"\(prefix + key)\": the action must be a string")
            }
        }
    }

    private static func string(_ table: TOMLTable, _ key: String, _ c: inout Config) -> String? {
        if let s = try? table.string(forKey: key) { return s }
        c.problems.append("\(key): must be a string")
        return nil
    }

    /// A number, clamped to `range`; a number written as a string is read too.
    private static func number(_ table: TOMLTable, _ key: String, _ range: ClosedRange<CGFloat>, _ c: inout Config) -> CGFloat? {
        let value: Double?
        if let i = try? table.integer(forKey: key) { value = Double(i) }
        else if let f = try? table.float(forKey: key) { value = f }
        else { value = (try? table.string(forKey: key)).flatMap(Double.init) }
        guard let value else {
            c.problems.append("\(key): must be a number")
            return nil
        }
        return Swift.max(range.lowerBound, Swift.min(range.upperBound, CGFloat(value)))
    }

    private static func choice<T: ConfigChoice>(_ table: TOMLTable, _ key: String, _ c: inout Config) -> T? {
        guard let s = string(table, key, &c)?.lowercased() else { return nil }
        guard let value = T(rawValue: s) else {
            c.problems.append("\(key): \"\(s)\" is not one of \(T.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", "))")
            return nil
        }
        return value
    }
}

/// A setting that is one of a few words. The first case is the default.
protocol ConfigChoice: RawRepresentable, CaseIterable where RawValue == String {}

extension ConfigChoice {
    static var standard: Self { allCases[allCases.startIndex] }
}
