import AppKit

final class Launcher: NSPanel, NSTextFieldDelegate {
    private let bar = SearchBar(frame: NSRect(x: 0, y: 0, width: Style.width, height: Style.header))
    private let results = Results(frame: NSRect(x: 0, y: 0, width: Style.width, height: 1))
    private let scroll = NSScrollView()
    private let hints = Hints()
    private let divider = NSBox()
    private let search = Search()
    private var anchor = NSPoint.zero
    private var maxBody = Style.maxHeight
    private var showing = false
    var capturing = false
    var settings: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        let frame = NSRect(x: 0, y: 0, width: Style.width, height: Style.header)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "BloodLight"
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        hasShadow = true
        isFloatingPanel = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        backgroundColor = .clear
        let glass = Glass(frame: frame)
        contentView = glass
        bar.field.delegate = self
        divider.boxType = .separator
        divider.frame = NSRect(x: 0, y: Style.header - 1, width: Style.width, height: 1)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = results
        for child in [bar, divider, scroll, hints] { glass.addSubview(child) }
        results.choose = { [weak self] in self?.openCurrent() }
        search.changed = { [weak self] items, waiting in self?.display(items, waiting: waiting) }
    }

    func warmUp() { search.refresh() }

    func toggle() {
        if showing { dismiss() } else { present() }
    }

    func present() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        maxBody = min(Style.maxHeight, visible.height - Style.header - Style.footer - 32)
        anchor = NSPoint(x: round(visible.midX - Style.width / 2),
                         y: round(max(visible.minY + Style.header + maxBody + Style.footer + 16,
                                      visible.maxY - visible.height * 0.235)))
        showing = true
        bar.field.stringValue = ""
        results.resetSelection()
        if !capturing { search.update("") }
        display([], waiting: false)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(bar.field)
        if let editor = bar.field.currentEditor() as? NSTextView {
            editor.insertionPointColor = Style.red
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
        }
        if !capturing { search.refresh() }
    }

    func dismiss() {
        guard showing else { return }
        showing = false
        orderOut(nil)
        bar.field.stringValue = ""
        results.resetSelection()
        search.update("")
    }

    override func resignKey() {
        super.resignKey()
        if !capturing { dismiss() }
    }

    func controlTextDidChange(_ obj: Notification) {
        results.resetSelection()
        search.update(bar.field.stringValue)
    }

    private func display(_ items: [Item], waiting: Bool) {
        guard showing else { return }
        let empty = bar.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let preserveScroll = scroll.contentView.bounds.minY > 0
        results.apply(items, waiting: waiting)
        let body = min(maxBody, results.frame.height)
        let height = Style.header + (empty ? 0 : body + Style.footer)
        let rect = NSRect(x: anchor.x, y: anchor.y - height, width: Style.width, height: height)
        if rect != frame { setFrame(rect, display: true) }
        for view in [divider, scroll, hints] { view.isHidden = empty }
        guard !empty else { return }
        scroll.hasVerticalScroller = results.frame.height > body && NSScroller.preferredScrollerStyle == .overlay
        scroll.frame = NSRect(x: 0, y: Style.header, width: Style.width, height: body)
        hints.frame = NSRect(x: 0, y: Style.header + body, width: Style.width, height: Style.footer)
        hints.status = items.isEmpty ? (waiting ? "Searching…" : "Try a different name") : ""
        if !preserveScroll { results.revealSelection() }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !((bar.field.currentEditor() as? NSTextView)?.hasMarkedText() ?? false) {
            let mods = event.modifierFlags.intersection([.command, .option, .shift, .control])
            if mods.isEmpty {
                switch event.keyCode {
                case 53: dismiss(); return
                case 125: results.move(1); return
                case 126: results.move(-1); return
                case 36, 76: openCurrent(); return
                default: break
                }
            } else if mods == .command {
                if event.keyCode == 36 || event.keyCode == 76 {
                    openCurrent(reveal: true)
                    return
                }
                let editor = bar.field.currentEditor() as? NSTextView
                switch event.charactersIgnoringModifiers {
                case ",": dismiss(); settings?(); return
                case "a": editor?.selectAll(nil); return
                case "c": editor?.copy(nil); return
                case "x": editor?.cut(nil); return
                case "v": editor?.pasteAsPlainText(nil); return
                case "z": editor?.undoManager?.undo(); return
                default: break
                }
            }
        }
        super.sendEvent(event)
    }

    private func openCurrent(reveal: Bool = false) {
        guard !capturing, let item = results.current else { NSSound.beep(); return }
        dismiss()
        if reveal {
            NSWorkspace.shared.activateFileViewerSelecting([item.url])
        } else {
            NSWorkspace.shared.open(item.url, configuration: .init()) { _, error in
                if let error {
                    DispatchQueue.main.async {
                        NSApp.activate()
                        NSApp.presentError(error)
                    }
                }
            }
        }
    }

    #if DEBUG
    func smokeTest() async {
        present()
        try? await Task.sleep(for: .milliseconds(500))
        guard let editor = bar.field.currentEditor() as? NSTextView else { fatalError("Missing field editor") }
        func enter(_ value: String) {
            editor.selectAll(nil)
            editor.insertText(value, replacementRange: editor.selectedRange())
        }
        func key(_ code: UInt16) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            sendEvent(event)
        }
        enter("ca")
        try? await Task.sleep(for: .milliseconds(60))
        let clock = ContinuousClock()
        let start = clock.now
        for term in ["f", "fi", "fin", "find", "finde", "finder"] {
            enter(term)
            displayIfNeeded()
        }
        print("Six edits through the AppKit field editor: \(start.duration(to: clock.now))")
        precondition(results.current?.url.lastPathComponent == "Finder.app", "App must be the first hit")
        try? await Task.sleep(for: .milliseconds(900))
        precondition(results.current?.url.lastPathComponent == "Finder.app", "Obsolete completion replaced the query")
        enter("a")
        let top = results.current
        precondition(top != nil)
        precondition((results.accessibilityChildren()?.count ?? 0) > 1)
        key(125)
        precondition(results.current != top)
        key(126)
        precondition(results.current == top)
        key(53)
        precondition(!isVisible)
        toggle()
        precondition(isVisible && bar.field.stringValue.isEmpty && results.current == nil)
        dismiss()
        print("Keyboard, selection, stale completion and reopen checks passed.")
    }

    func sample(_ query: String, _ items: [Item]) {
        bar.field.stringValue = query
        if let editor = bar.field.currentEditor() as? NSTextView {
            editor.string = query
            editor.setSelectedRange(NSRange(location: query.utf16.count, length: 0))
        }
        results.resetSelection()
        display(SearchIndex(items).find(query, limit: 9), waiting: false)
    }
    #endif
}
