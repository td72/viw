import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate? { NSApp.delegate as? AppDelegate }

    private var controllers: [ViewerWindowController] = []
    private var openedAny = false
    private var listener: SingleInstance.Listener?
    private let cliFiles: [URL]
    private let stdinText: String?

    init(cliFiles: [URL], stdinText: String?) {
        self.cliFiles = cliFiles
        self.stdinText = stdinText
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        startConfig() // before the menu: its shortcuts come from the config
        buildMenu()
        if ProcessInfo.processInfo.environment["VIW_SNAPSHOT"] == nil {
            listener = SingleInstance.Listener { [weak self] req in self?.handle(req) }
        }
        for url in cliFiles { open(url) }
        if let stdinText { show(.text(stdinText, title: "stdin")) }
        // Finder/`open` delivers URLs via application(_:open:) around launch; wait one tick,
        // then start with an empty window if nothing came.
        DispatchQueue.main.async { [self] in
            if !openedAny { showEmptyWindow() }
        }
        NSApp.activate(ignoringOtherApps: true)

        if let path = ProcessInfo.processInfo.environment["VIW_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                controllers.first?.snapshot(to: path)
                NSApp.terminate(nil)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls { open(u) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showEmptyWindow() }
        return true
    }

    func open(_ url: URL) { show(.file(url.standardizedFileURL)) }

    /// Arguments forwarded by a second `viw` process (see SingleInstance).
    private func handle(_ req: SingleInstance.Request) {
        for path in req.files { open(URL(fileURLWithPath: path)) }
        if let text = req.stdin { show(.text(text, title: "stdin")) }
        NSApp.activate(ignoringOtherApps: true)
        if req.files.isEmpty, req.stdin == nil, tabHost() == nil { showEmptyWindow() } // a bare `viw`: just come to the front
    }

    /// The first document gets a window; later ones join it as tabs (the key window if
    /// there are several). Tabs live inside the window — see ViewerWindowController.
    private func show(_ source: Source) {
        openedAny = true
        if let host = tabHost() {
            host.addTab(source)
            host.window?.makeKeyAndOrderFront(nil)
            return
        }
        newWindow(source)
    }

    /// File › New Window, a bare `viw`, Dock click with no window: a window with no tabs.
    func showEmptyWindow() { newWindow(nil) }

    private func newWindow(_ source: Source?) {
        let c = ViewerWindowController(source: source)
        c.onClose = { [weak self] c in self?.controllers.removeAll { $0 === c } }
        controllers.append(c)
        c.showWindow(nil)
        c.window?.makeKeyAndOrderFront(nil)
    }

    private func tabHost() -> ViewerWindowController? {
        let visible = controllers.filter { $0.window?.isVisible == true }
        return visible.first { $0.window?.isKeyWindow == true }
            ?? visible.first { $0.window?.isMainWindow == true }
            ?? visible.last
    }

    @objc func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, .text, .data]
        if panel.runModal() == .OK {
            for u in panel.urls { open(u) }
        }
    }

    // MARK: - Menu

    /// The menu bar. A shortcut is whatever the key tables bind to the item's action
    /// (`[keys.menu]`, or a ⌘ key in `[keys]`), so it is built again when the config changes.
    /// Every menu item that does a `KeyAction`, in menu order (the command palette lists
    /// what has no document key from here, and runs it through the item).
    private var actionItems: [(action: KeyAction, item: NSMenuItem)] {
        var out: [(KeyAction, NSMenuItem)] = []
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let action = item.representedObject as? KeyAction { out.append((action, item)) }
                if let sub = item.submenu { walk(sub) }
            }
        }
        if let main = NSApp.mainMenu { walk(main) }
        return out
    }

    var menuActions: [(action: KeyAction, title: String)] { actionItems.map { ($0.action, $0.item.title) } }

    func menuItem(for action: KeyAction) -> NSMenuItem? { actionItems.first { $0.action == action }?.item }

    private func buildMenu() {
        let bindings = KeyBindings.shared
        @discardableResult
        func add(_ menu: NSMenu, _ title: String, _ selector: Selector?, _ action: KeyAction? = nil) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: "")
            item.representedObject = action
            if let stroke = action.flatMap(bindings.menuKey(for:)) {
                (item.keyEquivalent, item.keyEquivalentModifierMask) = stroke.menuKeyEquivalent
            }
            return item
        }
        let main = NSMenu()

        let appMenu = NSMenu()
        add(appMenu, "About viw", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        appMenu.addItem(.separator())
        add(appMenu, "Hide viw", #selector(NSApplication.hide(_:)), .hide)
        add(appMenu, "Quit viw", #selector(NSApplication.terminate(_:)), .quit)
        main.addItem(submenu(appMenu, title: "viw"))

        let file = NSMenu(title: "File")
        add(file, "New Window", #selector(ViewerWindowController.newWindow(_:)), .newWindow)
        add(file, "New Tab…", #selector(showOpenPanel), .newTab)
        add(file, "Open…", #selector(showOpenPanel), .open)
        add(file, "Open Quickly…", #selector(ViewerWindowController.pickFile(_:)), .pickFile)
        add(file, "Open Recent…", #selector(ViewerWindowController.pickRecent(_:)), .pickRecent)
        add(file, "Reload", #selector(ViewerWindowController.reloadDocument(_:)), .reload)
        add(file, "Reveal in Finder", #selector(ViewerWindowController.revealInFinder(_:)), .revealInFinder)
        file.addItem(.separator())
        add(file, "Close Tab", #selector(ViewerWindowController.closeTab(_:)), .closeTab)
        add(file, "Close Window", #selector(NSWindow.performClose(_:)), .closeWindow)
        main.addItem(submenu(file, title: "File"))

        let edit = NSMenu(title: "Edit")
        add(edit, "Copy", #selector(NSText.copy(_:)), .copy)
        add(edit, "Select All", #selector(NSText.selectAll(_:)), .selectAll)
        edit.addItem(.separator())
        for (title, name, action) in [
            ("Find…", KeyAction.findBar, NSTextFinder.Action.showFindInterface),
            ("Find Next", .findNext, .nextMatch),
            ("Find Previous", .findPrevious, .previousMatch),
            ("Use Selection for Find", .useSelectionForFind, .setSearchString),
        ] {
            add(edit, title, #selector(NSTextView.performTextFinderAction(_:)), name).tag = action.rawValue
        }
        main.addItem(submenu(edit, title: "Edit"))

        let view = NSMenu(title: "View")
        add(view, "Zoom In", #selector(ViewerWindowController.zoomIn(_:)), .zoomIn)
        add(view, "Zoom Out", #selector(ViewerWindowController.zoomOut(_:)), .zoomOut)
        add(view, "Actual Size", #selector(ViewerWindowController.actualSize(_:)), .zoomReset)
        view.addItem(.separator())
        add(view, "Detail Pane: Right / Bottom", #selector(ViewerWindowController.togglePanePosition(_:)), .panePosition)
        add(view, "PDF: Page / Scroll View", #selector(ViewerWindowController.togglePageMode(_:)), .pageMode)
        add(view, "PDF: Page Overview", #selector(ViewerWindowController.toggleThumbnails(_:)), .overview)
        view.addItem(NSMenuItem.separator())
        add(view, "Next Sheet", #selector(ViewerWindowController.selectNextSheet(_:)), .nextSheet)
        add(view, "Previous Sheet", #selector(ViewerWindowController.selectPreviousSheet(_:)), .previousSheet)
        view.addItem(.separator())
        add(view, "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), .fullScreen)
        main.addItem(submenu(view, title: "View"))

        let windowMenu = NSMenu(title: "Window")
        add(windowMenu, "Minimize", #selector(NSWindow.performMiniaturize(_:)), .minimize)
        add(windowMenu, "Zoom", #selector(NSWindow.performZoom(_:)))
        windowMenu.addItem(.separator())
        add(windowMenu, "Show Next Tab", #selector(ViewerWindowController.selectNextTab(_:)), .nextTab)
        add(windowMenu, "Show Previous Tab", #selector(ViewerWindowController.selectPreviousTab(_:)), .previousTab)
        add(windowMenu, "Go to Tab…", #selector(ViewerWindowController.pickTab(_:)), .pickTab)
        add(windowMenu, "Go to Place in Document…", #selector(ViewerWindowController.pickPlace(_:)), .pickPlace)
        add(windowMenu, "Command Palette…", #selector(ViewerWindowController.pickCommand(_:)), .pickCommand)
        main.addItem(submenu(windowMenu, title: "Window"))
        NSApp.windowsMenu = windowMenu

        let help = NSMenu(title: "Help")
        add(help, "Keyboard Shortcuts", #selector(ViewerWindowController.toggleHelp(_:)), .help)
        main.addItem(submenu(help, title: "Help"))
        NSApp.helpMenu = help

        NSApp.mainMenu = main
    }

    // MARK: - Config

    private var configWatcher: FileWatcher?

    /// Read the config at launch, say what is wrong with it, and from then on apply the
    /// file whenever it is saved (or created): no restart, no reload key.
    private func startConfig() {
        report(Config.load().problems, reloaded: false)
        guard ProcessInfo.processInfo.environment["VIW_SNAPSHOT"] == nil else { return }
        configWatcher = FileWatcher(path: Config.path.path, retryInterval: 2) { [weak self] in self?.configChanged() }
    }

    private func configChanged() {
        let config = Config.reload()
        if !config.syntaxError { // a file that does not parse leaves everything as it was
            buildMenu()
            controllers.forEach { $0.configDidChange() }
        }
        report(config.problems, reloaded: true)
    }

    /// Problems go to stderr and, once a window is up, into a toast in each.
    private func report(_ problems: [String], reloaded: Bool) {
        for p in problems { FileHandle.standardError.write("viw: \(Config.path.path): \(p)\n".data(using: .utf8)!) }
        let message: String, detail: String?
        if problems.isEmpty {
            guard reloaded else { return }
            (message, detail) = ("Config reloaded", nil)
        } else {
            (message, detail) = ("Config: \(problems.count) \(problems.count == 1 ? "problem" : "problems")", problems.prefix(4).joined(separator: "\n"))
        }
        // At launch the windows are not there yet: one turn of the run loop later they are.
        DispatchQueue.main.async { [self] in controllers.forEach { $0.toast(message, detail: detail) } }
    }

    private func submenu(_ menu: NSMenu, title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

// MARK: - Entry point

/// The installed viw.app this executable lives in, also when it was started through the CLI
/// symlink (~/.local/bin/viw, Homebrew's bin): `Bundle.main` is then the symlink's directory,
/// which has no Info.plist. Nil for the bare binary (`swift build`).
func installedAppBundle() -> Bundle? {
    let exe = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
    let bundleURL = exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return bundleURL.pathExtension == "app" ? Bundle(url: bundleURL) : nil
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--version" {
    // From the app bundle's Info.plist (the release workflow fills it from the tag); the bare binary has none.
    let info = installedAppBundle()?.infoDictionary
    print("viw \(info?["CFBundleShortVersionString"] as? String ?? "dev")" + ((info?["CFBundleVersion"] as? String).map { " (\($0))" } ?? ""))
    exit(0)
}
// `viw --check-config`: what is wrong with the config file (nothing: exit 0).
if args.first == "--check-config" {
    let config = Config.reload()
    for p in config.problems { print("\(Config.path.path): \(p)") }
    if config.problems.isEmpty { print("\(Config.path.path): ok" + (FileManager.default.fileExists(atPath: Config.path.path) ? "" : " (no file: defaults)")) }
    exit(config.problems.isEmpty ? 0 : 1)
}
// `viw --keys`: every key in force (the defaults with the config on top), as the config writes them.
if args.first == "--keys" {
    _ = Config.load()
    print(KeyBindings.shared.toml, terminator: "")
    exit(0)
}
// `viw --default-config`: the defaults as a config file (whatever the user's own config says).
if args.first == "--default-config" {
    print(Config.defaultText, terminator: "")
    exit(0)
}
// `viw --actions`: the action names a key can be bound to.
if args.first == "--actions" {
    func list(_ title: String, _ scope: KeyScope, except: Set<KeyAction> = []) {
        print(title)
        for a in KeyAction.allCases.filter({ $0.isValid(in: scope) && !except.contains($0) }).map(\.rawValue).sorted() { print("  \(a)") }
    }
    list("document views ([keys], [keys.text], [keys.table], …):", .all)
    list("\nmenu bar ([keys.menu], or a ⌘ key in [keys]), besides the above:", .menu, except: Set(KeyAction.allCases.filter { $0.isValid(in: .all) }))
    list("\nhelp overlay ([keys.help]):", .help)
    list("\npicker ([keys.picker]; only keys that do not type a character):", .picker)
    list("\nempty window ([keys.empty]):", .empty)
    print("\n\"\(KeyBindings.unbind)\" unbinds a key.")
    exit(0)
}
if args.contains("-h") || args.contains("--help") {
    print("""
    viw — vim-keyed viewer (markdown, code, JSON, CSV, xlsx, PDF, images, draw.io)

    usage: viw [FILE ...]        open files (markdown, source code, .json, .csv / .tsv, .xlsx, .pdf, images, .drawio, video / audio); none: an empty window
           cat FILE | viw        read markdown from stdin
           viw --set-default     make viw the default app for its file types (or: --set-default md csv)
           viw --version         print the version
           viw --check-config    check the config file (~/.config/viw/config.toml)
           viw --keys            list every key in force, as the config writes them
           viw --actions         list the actions a key can be bound to
           viw --default-config  print the defaults as a config file

    keys (`?` in the app shows the ones for the current view):

    """)
    print(KeyHelp.plainText(KeyHelp.all))
    print("    A second `viw` hands its files to the running instance (they open as tabs).")
    exit(0)
}

// Debug: `viw --unzip archive.zip` lists the entries, `viw --unzip archive.zip name` writes one to stdout.
if args.first == "--unzip", args.count >= 2 {
    do {
        let zip = try ZipArchive(url: URL(fileURLWithPath: args[1]))
        if args.count == 2 {
            for n in zip.names { print("\(zip.entries[n]!.uncompressedSize)\t\(zip.entries[n]!.method == 8 ? "deflate" : "stored")\t\(n)") }
        } else {
            FileHandle.standardOutput.write(try zip.data(for: args[2]))
        }
        exit(0)
    } catch {
        FileHandle.standardError.write("viw: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

// Debug: `viw --xlsx book.xlsx` lists the sheets, `viw --xlsx book.xlsx N` (or a sheet name) writes that sheet as TSV
// (`--formulas` adds `{=formula}` after cells that have one).
// Debug: `viw --markdown file.docx|file.pptx|file.ipynb` prints the Markdown the file is rendered from.
if args.first == "--markdown", args.count >= 2 {
    do {
        print(try Converted.markdown(url: URL(fileURLWithPath: args[1])).markdown, terminator: "")
        exit(0)
    } catch {
        FileHandle.standardError.write("viw: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}
// Debug: `viw --drawio file.drawio` lists the pages, `viw --drawio file.drawio N out.png` renders page N (1-based) to a PNG.
if args.first == "--drawio", args.count >= 2 {
    do {
        let pages = try Drawio.parse(url: URL(fileURLWithPath: args[1]))
        if args.count < 4 {
            for (i, p) in pages.enumerated() {
                let b = Drawio.bounds(Drawio.layout(p))
                print("\(i + 1)\t\(p.name)\t\(p.cells.count) cells\t\(Int(b.width)) × \(Int(b.height))")
            }
        } else {
            guard let n = Int(args[2]), pages.indices.contains(n - 1) else { FileHandle.standardError.write("viw: no page \(args[2])\n".data(using: .utf8)!); exit(1) }
            let image = Drawio.render(pages[n - 1])
            let scale: CGFloat = 2
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * scale), pixelsHigh: Int(image.size.height * scale), bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = image.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let appearance = NSAppearance(named: ProcessInfo.processInfo.environment["VIW_DARK"] != nil ? .darkAqua : .aqua)!
            appearance.performAsCurrentDrawingAppearance { image.draw(in: NSRect(origin: .zero, size: image.size)) }
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
        }
        exit(0)
    } catch {
        FileHandle.standardError.write("viw: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}
if args.first == "--xlsx", args.count >= 2 {
    do {
        let t0 = CFAbsoluteTimeGetCurrent()
        let wb = try Workbook(url: URL(fileURLWithPath: args[1]))
        if args.count == 2 {
            for (i, s) in wb.sheets.enumerated() { print("\(i + 1)\t\(s.name)\(s.hidden ? "\t(hidden)" : "")") }
        } else {
            guard let i = Int(args[2]).map({ $0 - 1 }) ?? wb.sheets.firstIndex(where: { $0.name == args[2] }), wb.sheets.indices.contains(i) else {
                FileHandle.standardError.write("viw: no sheet \(args[2])\n".data(using: .utf8)!)
                exit(1)
            }
            let t = try wb.table(forSheet: i)
            let withFormulas = args.contains("--formulas") // cells with a formula print as `value {=formula}`
            var out = t.header.joined(separator: "\t") + "\n"
            for (r, row) in t.rows.enumerated() {
                out += row.enumerated().map { c, v in withFormulas ? (t.formulas[r]?[c].map { "\(v) {=\($0)}" } ?? v) : v }.joined(separator: "\t") + "\n"
            }
            FileHandle.standardOutput.write(out.data(using: .utf8)!)
            if ProcessInfo.processInfo.environment["VIW_TIMING"] != nil {
                FileHandle.standardError.write("xlsx: \(Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)) ms (\(t.rows.count) rows × \(t.columnCount) cols)\n".data(using: .utf8)!)
            }
        }
        exit(0)
    } catch {
        FileHandle.standardError.write("viw: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

// `viw --set-default [ext ...]`: make viw the default app for its document types (every
// extension in Info.plist when none is given). Needs the installed app bundle; the CLI symlink
// in ~/.local/bin resolves to it.
if args.first == "--set-default" {
    guard let bundle = installedAppBundle(), let bundleID = bundle.bundleIdentifier,
          let types = bundle.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]] else {
        FileHandle.standardError.write("viw: --set-default needs the installed app (mise r install, then viw --set-default)\n".data(using: .utf8)!)
        exit(1)
    }
    var exts = args.dropFirst().map { $0.hasPrefix(".") ? String($0.dropFirst()).lowercased() : $0.lowercased() }
    // Web pages stay with the browser and zips with Archive Utility unless asked for by name.
    let leaveAlone: Set<String> = ["html", "htm", "zip"]
    if exts.isEmpty { exts = types.flatMap { $0["CFBundleTypeExtensions"] as? [String] ?? [] }.filter { !leaveAlone.contains($0) } }
    let lock = NSLock()
    var errors: [String: String] = [:]
    let group = DispatchGroup()
    var wanted: [(String, UTType)] = []
    for ext in exts {
        guard let type = UTType(filenameExtension: ext) else { errors[ext] = "no type for the extension"; continue }
        wanted.append((ext, type))
        group.enter()
        NSWorkspace.shared.setDefaultApplication(at: bundle.bundleURL, toOpen: type) { error in
            if let error { lock.lock(); errors[ext] = error.localizedDescription; lock.unlock() }
            group.leave()
        }
    }
    // Completions may arrive on the main queue: pump it while waiting.
    while group.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
    var failed = 0
    for (ext, type) in wanted {
        let now = LSCopyDefaultRoleHandlerForContentType(type.identifier as CFString, .all)?.takeRetainedValue() as String? ?? "?"
        let ok = errors[ext] == nil && now == bundleID
        if !ok { failed += 1 }
        print(".\(ext)".padding(toLength: 10, withPad: " ", startingAt: 0) + type.identifier.padding(toLength: 56, withPad: " ", startingAt: 0)
              + (ok ? "viw" : "FAILED: \(errors[ext] ?? "still \(now)")"))
    }
    for (ext, e) in errors where !wanted.contains(where: { $0.0 == ext }) { print(".\(ext): \(e)"); failed += 1 }
    exit(failed == 0 ? 0 : 1)
}

var files: [URL] = []
var stdinText: String?
for a in args where !a.hasPrefix("-") || a == "-" {
    if a == "-" {
        stdinText = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    } else {
        files.append(URL(fileURLWithPath: a, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)))
    }
}
if files.isEmpty, stdinText == nil, isatty(STDIN_FILENO) == 0, ProcessInfo.processInfo.environment["VIW_SNAPSHOT"] == nil {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    if !data.isEmpty { stdinText = String(decoding: data, as: UTF8.self) }
}

if ProcessInfo.processInfo.environment["VIW_SNAPSHOT"] == nil,
   SingleInstance.forward(.init(files: files.map(\.standardizedFileURL.path), stdin: stdinText)) {
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
if ProcessInfo.processInfo.environment["VIW_DARK"] != nil { app.appearance = NSAppearance(named: .darkAqua) }
let delegate = AppDelegate(cliFiles: files, stdinText: stdinText)
app.delegate = delegate
app.run()
