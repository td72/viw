import AppKit
import UniformTypeIdentifiers

/// The files opened lately, newest first, for the picker (kept in the user defaults).
struct RecentFiles {
    static let shared = RecentFiles(defaults: .standard)
    static let limit = 200
    private static let key = "viw.recentFiles"

    let defaults: UserDefaults

    /// Every path remembered, whether the file is still there or not.
    var paths: [String] { defaults.stringArray(forKey: Self.key) ?? [] }

    /// The remembered files that still exist.
    var urls: [URL] { paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) } }

    /// `url` was opened: it goes to the front. What viw unpacked for itself into the
    /// temporary directory (a zip entry) is not something to come back to.
    func note(_ url: URL) {
        let path = url.standardizedFileURL.path
        guard !path.hasPrefix(FileManager.default.temporaryDirectory.standardizedFileURL.path) else { return }
        var all = paths.filter { $0 != path }
        all.insert(path, at: 0)
        defaults.set(Array(all.prefix(Self.limit)), forKey: Self.key)
    }
}

/// The sources the picker starts with: files under a directory, the open tabs, recent files.
enum PickerSources {
    /// More files than this are not listed (a home directory, a checkout with its dependencies).
    static let fileLimit = 50_000
    private static let batchSize = 2_000

    /// Where the file picker looks, for a document at `url`: the root of the git repository
    /// it is in, else its directory; with no document, the directory viw was started in
    /// (the home directory when that is `/`, as for an app started from the Finder).
    static func root(for url: URL?) -> URL {
        guard let url else {
            let cwd = FileManager.default.currentDirectoryPath
            return URL(fileURLWithPath: cwd == "/" ? NSHomeDirectory() : cwd)
        }
        let directory = url.deletingLastPathComponent().standardizedFileURL
        return gitRoot(of: directory) ?? directory
    }

    /// The nearest directory at or above `directory` that holds a `.git`.
    static func gitRoot(of directory: URL) -> URL? {
        var d = directory.standardizedFileURL
        // Up to the root. (The parent of `/` is written `/..`: standardized, it is `/` again,
        // which is how the top is recognised; the count is a second way out.)
        for _ in 0..<256 {
            if FileManager.default.fileExists(atPath: d.appendingPathComponent(".git").path) { return d }
            let parent = d.deletingLastPathComponent().standardizedFileURL
            if parent.path == d.path || d.path == "/" { return nil }
            d = parent
        }
        return nil
    }

    /// Files under `root` by their path from it. In a git repository this is what git has or
    /// would add (so `.gitignore` is honoured); elsewhere everything but hidden files and
    /// the insides of packages. Files viw can show come before those it cannot.
    static func files(root: URL, open: @escaping (URL, PickerAcceptMode) -> Void) -> PickerSource {
        let state = FileListing()
        var source = PickerSource(prompt: "Open a file in \(root.lastPathComponent)/", offersNewTab: true, emptyMessage: "No files in \(root.lastPathComponent)/") {
            AsyncStream { continuation in
                let work = Task.detached(priority: .userInitiated) {
                    var batch: [PickerItem] = []
                    var count = 0
                    let emit: (String) -> Bool = { relative in
                        guard count < fileLimit else {
                            state.truncated = true
                            return false
                        }
                        count += 1
                        let url = root.appendingPathComponent(relative)
                        var item = PickerItem(text: relative, icon: { FileIcons.icon(for: url) },
                                              priority: FileKind.of(url).isViewable ? 0 : 1) { mode in open(url, mode) }
                        item.file = url
                        batch.append(item)
                        if batch.count >= batchSize {
                            continuation.yield(batch)
                            batch = []
                        }
                        return !Task.isCancelled
                    }
                    if gitRoot(of: root)?.path != root.path || !listWithGit(root: root, emit: emit) {
                        if count == 0 { listByWalking(root: root, emit: emit) }
                    }
                    if !batch.isEmpty { continuation.yield(batch) }
                    continuation.finish()
                }
                continuation.onTermination = { _ in work.cancel() }
            }
        }
        source.previews = true
        source.note = { state.truncated ? "the first \(NumberFormatter.localizedString(from: fileLimit as NSNumber, number: .decimal)) files" : nil }
        return source
    }

    private final class FileListing {
        var truncated = false
    }

    /// `git ls-files` for tracked files and untracked ones that are not ignored. False when
    /// git could not be run (then the directory is walked instead).
    private static func listWithGit(root: URL, emit: (String) -> Bool) -> Bool {
        let git = Process()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        // Nothing a repository's own config can make git run (fsmonitor), and no lock taken.
        git.arguments = ["-C", root.path, "-c", "core.fsmonitor=false", "-c", "core.untrackedCache=false",
                         "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
        git.environment = ProcessInfo.processInfo.environment.merging(["GIT_OPTIONAL_LOCKS": "0"]) { _, new in new }
        let pipe = Pipe()
        git.standardOutput = pipe
        git.standardError = FileHandle.nullDevice
        do { try git.run() } catch { return false }
        var pending = Data()
        var listed = false
        var wanted = true
        while wanted {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            while wanted, let end = pending.firstIndex(of: 0) {
                let name = String(decoding: pending[pending.startIndex..<end], as: UTF8.self)
                pending.removeSubrange(pending.startIndex...end)
                if !name.isEmpty {
                    listed = true
                    wanted = emit(name)
                }
            }
        }
        if git.isRunning { git.terminate() }
        git.waitUntilExit()
        return listed || git.terminationStatus == 0
    }

    private static func listByWalking(root: URL, emit: (String) -> Bool) {
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return }
        let prefix = root.standardizedFileURL.path + "/"
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(prefix) else { continue }
            if !emit(String(path.dropFirst(prefix.count))) { return }
        }
    }

    /// A short list that is there at once.
    static func list(prompt: String, verb: String = "go", offersNewTab: Bool = false, emptyMessage: String = "Nothing to choose from",
                     initial: Int? = nil, cancel: (() -> Void)? = nil, _ items: [PickerItem]) -> PickerSource {
        var source = PickerSource(prompt: prompt, offersNewTab: offersNewTab, emptyMessage: emptyMessage) {
            AsyncStream { continuation in
                continuation.yield(items)
                continuation.finish()
            }
        }
        source.verb = verb
        source.initial = initial
        source.cancel = cancel
        return source
    }

    /// For a view that has nowhere to go.
    static func nothing(_ message: String) -> PickerSource { list(prompt: message, emptyMessage: message, []) }

    /// The actions run from the palette lately, newest first (while viw runs).
    private(set) static var recentCommands: [KeyAction] = []

    static func noteCommand(_ action: KeyAction) {
        recentCommands.removeAll { $0 == action }
        recentCommands.insert(action, at: 0)
    }

    /// What viw can do where the reader is, by the action's name (as the config has it) and
    /// what the help says about it, with its key: the entries of `sections` (the view's own
    /// first, read in `scope`), then what only the menu bar has. A section about a state the
    /// view is not in (a table's visual mode, its pane) is left out: the action would do
    /// nothing, and its wording would stand for the shared one. An action is listed once,
    /// and those run lately come first.
    static func commands(sections: [KeyHelp.Section], scope: KeyScope, menu: [(action: KeyAction, title: String)],
                         bindings: KeyBindings = .shared, run: @escaping (KeyAction) -> Void) -> PickerSource {
        var listed: Set<KeyAction> = []
        var items: [PickerItem] = []
        func add(_ action: KeyAction, _ what: String, in scope: KeyScope) {
            guard listed.insert(action).inserted else { return }
            let key = (bindings.keys(for: action, scope: scope).first ?? bindings.menuKey(for: action).map { [$0] } ?? []).map(\.display).joined()
            items.append(PickerItem(text: "\(action.rawValue) — \(what)", detail: key,
                                    priority: recentCommands.firstIndex(of: action) ?? Int.max) { _ in
                noteCommand(action)
                run(action)
            })
        }
        for section in sections where section.scope.map(scope.chain.contains) ?? true {
            // A line of the help about two actions ("Line down / up") stands after each: the name says which.
            for entry in section.entries {
                for action in entry.actions { add(action, entry.action, in: section.scope ?? scope) }
            }
        }
        for (action, title) in menu { add(action, title.replacingOccurrences(of: "…", with: ""), in: .menu) }
        return list(prompt: "Run a command", verb: "run", emptyMessage: "No commands", items)
    }

    /// The open tabs of a window, in their order.
    static func tabs(_ tabs: [(title: String, directory: String)], select: @escaping (Int) -> Void) -> PickerSource {
        PickerSource(prompt: "Go to a tab", emptyMessage: "No tabs") {
            AsyncStream { continuation in
                continuation.yield(tabs.enumerated().map { i, tab in
                    PickerItem(text: tab.title, detail: tab.directory) { _ in select(i) }
                })
                continuation.finish()
            }
        }
    }

    /// The files opened lately that still exist, newest first, by their path (`~` for home).
    static func recent(_ urls: [URL], open: @escaping (URL, PickerAcceptMode) -> Void) -> PickerSource {
        var source = PickerSource(prompt: "Open a recent file", offersNewTab: true, emptyMessage: "No recent files") {
            AsyncStream { continuation in
                let home = NSHomeDirectory()
                continuation.yield(urls.map { url in
                    let path = url.path.hasPrefix(home + "/") ? "~" + url.path.dropFirst(home.count) : url.path
                    var item = PickerItem(text: path, icon: { FileIcons.icon(for: url) }) { mode in open(url, mode) }
                    item.file = url
                    return item
                })
                continuation.finish()
            }
        }
        source.previews = true
        return source
    }
}

/// The Finder's icon for a kind of file, by extension (main thread; kept, since there are few).
enum FileIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for url: URL) -> NSImage {
        let key = url.pathExtension.lowercased()
        if let image = cache[key] { return image }
        let image = NSWorkspace.shared.icon(for: UTType(filenameExtension: key) ?? .data)
        image.size = NSSize(width: 16, height: 16)
        cache[key] = image
        return image
    }
}
