import AppKit
@testable import viw

/// `ViewerCommands` that writes down what it is asked to do.
final class RecordingCommands: ViewerCommands {
    var log: [String] = []
    var keyScope = KeyScope.all
    /// What `togglePlayback` / `copyMarkdown` answer: whether there was something to do.
    var plays = false
    var hasVisualSelection = false

    func take() -> [String] { defer { log = [] }; return log }

    func scrollLines(_ n: Int) { log.append("lines \(n)") }
    func scrollHalfPages(_ n: Int) { log.append("half \(n)") }
    func scrollPages(_ n: Int) { log.append("pages \(n)") }
    func scrollHorizontal(_ n: Int) { log.append("horizontal \(n)") }
    func scrollToTop() { log.append("top") }
    func scrollToBottom() { log.append("bottom") }
    func scrollToPercent(_ percent: Int) { log.append("percent \(percent)") }
    func find() { log.append("find") }
    func filter() { log.append("filter") }
    func followLinkInNewTab() { log.append("hints-new-tab") }
    func sortRows() { log.append("sort") }
    func unsortRows() { log.append("unsort") }
    func findNext(reverse: Bool) { log.append(reverse ? "find-previous" : "find-next") }
    func copySelection() { log.append("copy") }
    func copyRow() { log.append("copy-row") }
    func copyColumn() { log.append("copy-column") }
    func fold(_ action: FoldAction) { log.append("fold \(action)") }
    func moveSibling(_ n: Int) { log.append("sibling \(n)") }
    func moveHeading(_ n: Int) { log.append("heading \(n)") }
    func toggleVisual(_ mode: VisualMode) { log.append("visual \(mode)") }
    func copyMarkdown() -> Bool { if hasVisualSelection { log.append("copy-markdown") }; return hasVisualSelection }
    func clearSelection() { log.append("clear") }
    func toggleDetail() { log.append("toggle-pane") }
    func switchPane() { log.append("switch-pane") }
    func focusPane(_ direction: PaneDirection) { log.append("focus \(direction)") }
    func togglePanePosition() { log.append("pane-position") }
    func togglePageMode() { log.append("page-mode") }
    func toggleThumbnails() { log.append("overview") }
    func selectSheet(offset: Int) { log.append("sheet \(offset)") }
    func showHelp() { log.append("help") }
    func pick(_ kind: PickerKind) { log.append("pick \(kind)") }
    func togglePlayback() -> Bool { if plays { log.append("play-pause") }; return plays }
    func toggleMute() { log.append("mute") }
    func reload() { log.append("reload") }
    func rotateBack() { log.append("rotate-left") }
    func openFile() { log.append("open") }
    func closeWindow() { log.append("close-tab") }
    func selectTab(offset: Int) { log.append("tab-offset \(offset)") }
    func selectTab(index: Int) { log.append("tab-index \(index == .max ? "last" : String(index))") }
    func zoom(_ delta: Int) { log.append("zoom \(delta)") }
    func resetZoom() { log.append("zoom-reset") }
    func goBack(_ n: Int) { log.append("back \(n)") }
    func goForward(_ n: Int) { log.append("forward \(n)") }
}

enum Keys {
    /// A key-down event for one key written as in the config (`j`, `G`, `⌃e`, `<down>`, `⇧<space>`).
    static func event(_ notation: String) -> NSEvent {
        let stroke = KeyStroke.parse(notation)![0]
        var flags: NSEvent.ModifierFlags = []
        if stroke.mods.contains(.command) { flags.insert(.command) }
        if stroke.mods.contains(.control) { flags.insert(.control) }
        if stroke.mods.contains(.option) { flags.insert(.option) }
        if stroke.mods.contains(.shift) { flags.insert(.shift) }
        func function(_ code: Int) -> String { String(UnicodeScalar(code)!) }
        let chars: String
        var typedWithShift = false
        switch stroke.key {
        case .named(.space): chars = " "
        case .named(.esc): chars = "\u{1B}"
        case .named(.enter): chars = "\r"
        case .named(.tab): chars = stroke.mods.contains(.shift) ? "\u{19}" : "\t" // Shift-Tab arrives as back-tab
        case .named(.backspace): chars = "\u{7F}"
        case .named(.delete): chars = function(NSDeleteFunctionKey)
        case .named(.up): chars = function(NSUpArrowFunctionKey)
        case .named(.down): chars = function(NSDownArrowFunctionKey)
        case .named(.left): chars = function(NSLeftArrowFunctionKey)
        case .named(.right): chars = function(NSRightArrowFunctionKey)
        case .named(.home): chars = function(NSHomeFunctionKey)
        case .named(.end): chars = function(NSEndFunctionKey)
        case .named(.pageUp): chars = function(NSPageUpFunctionKey)
        case .named(.pageDown): chars = function(NSPageDownFunctionKey)
        case .character(let c):
            chars = String(c)
            // A capital or a shifted symbol is typed with Shift held.
            typedWithShift = c.isUppercase || "~!@#$%^&*()_+{}|:\"<>?".contains(c)
        }
        if typedWithShift { flags.insert(.shift) }
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: 0)!
    }

    /// The keys of `sequence` one by one: `"5 j"`, `"g g"`, `"⌃w w"`, `"3 ] ]"`.
    static func events(_ sequence: String) -> [NSEvent] { sequence.split(separator: " ").map { event(String($0)) } }
}
