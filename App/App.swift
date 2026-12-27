import Carbon.HIToolbox
import SwiftUI

@MainActor @Observable
final class Shortcut {
    static let options: [(String, Int)] = [
        ("⌥ Space", optionKey), ("⌃ Space", controlKey), ("⌃ ⌥ Space", controlKey | optionKey),
        ("⌘ ⇧ Space", cmdKey | shiftKey)
    ]
    private var reference: EventHotKeyRef?
    var active = false
    var choice = UserDefaults.standard.integer(forKey: "shortcut") {
        didSet {
            UserDefaults.standard.set(choice, forKey: "shortcut")
            register()
        }
    }

    func register() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        let modifiers = Self.options[Self.options.indices.contains(choice) ? choice : 0].1
        let id = EventHotKeyID(signature: 0x424C4954, id: 1)
        active = RegisterEventHotKey(UInt32(kVK_Space), UInt32(modifiers), id, GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference) == noErr
    }
}

@main
@MainActor
final class App: NSObject, NSApplicationDelegate {
    private let launcher = Launcher()
    private let updates = Updates()
    private let shortcut = Shortcut()
    private var status: NSStatusItem!
    private var preferences: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["BLOODLIGHT_SMOKE"] == "1" {
            Task {
                await launcher.smokeTest()
                NSApp.terminate(nil)
            }
            return
        }
        if let folder = ProcessInfo.processInfo.environment["BLOODLIGHT_CAPTURE_DIR"] {
            capture(URL(fileURLWithPath: folder, isDirectory: true))
            return
        }
        #endif
        launcher.settings = { [weak self] in self?.showSettings() }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let icon = NSImage(size: NSSize(width: 23, height: 18), flipped: true) { _ in
            Style.pulse(at: NSPoint(x: 11.5, y: 9), scale: 0.58, color: .black)
            return true
        }
        icon.isTemplate = true
        status.button?.image = icon
        status.button?.toolTip = "BloodLight"
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        add("Open BloodLight", #selector(openSearch))
        add("Settings…", #selector(showSettings), ",")
        if !updates.dev {
            add("Check for Updates…", #selector(check))
            let updateItem = menu.items.last
            updates.reminder = { [weak self, weak updateItem] available in
                updateItem?.title = available ? "Update Available…" : "Check for Updates…"
                self?.status.button?.title = available ? " •" : ""
                self?.status.button?.toolTip = available ? "BloodLight update available" : "BloodLight"
            }
        }
        menu.addItem(.separator())
        add("Quit BloodLight", #selector(quit), "q")
        status.menu = menu
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x424C4954, id.id == 1 else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { (NSApp.delegate as? App)?.launcher.toggle() }
            return noErr
        }, 1, &type, nil, nil)
        shortcut.register()
        let login = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if login { launcher.warmUp() }
        else if shortcut.active { openSearch() }
        else { showSettings() }
        updates.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSearch()
        return true
    }

    @objc private func openSearch() { launcher.present() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func check() { updates.check() }

    @objc private func showSettings() {
        launcher.dismiss()
        if preferences == nil {
            let view = Preferences(updates: updates, shortcut: shortcut)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.title = "BloodLight Settings"
            window.isReleasedWhenClosed = false
            window.center()
            preferences = window
        }
        updates.refresh()
        NSApp.activate()
        preferences?.makeKeyAndOrderFront(nil)
    }

    #if DEBUG
    private func capture(_ folder: URL) {
        launcher.capturing = true
        shortcut.register()
        let apps = ["Mail", "Maps", "Messages", "Music", "Calendar", "Calculator", "Contacts", "Clock"].map {
            Item(.app, URL(fileURLWithPath: "/System/Applications/\($0).app"))
        }
        let files = ["Documents/Market research.pdf", "Downloads/Map of Kyoto.png", "Documents/Marina.pages",
                     "Desktop/Calendar 2027.pdf", "Documents/Call sheet.pages"].map {
            Item(.file, FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent($0))
        }
        let folders = ["Documents/Marketing", "Documents/Calendar exports"].map {
            Item(.folder, FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent($0, isDirectory: true))
        }
        Task {
            for (name, query, theme) in [("search", "ma", NSAppearance.Name.darkAqua), ("light", "cal", .aqua),
                                         ("bar", "", .darkAqua), ("empty", "no matches", .aqua)] {
                launcher.appearance = NSAppearance(named: theme)
                launcher.present()
                launcher.sample(query, apps + files + folders)
                try? await Task.sleep(for: .milliseconds(520))
                save(launcher, folder.appendingPathComponent(name + ".png"))
            }
            launcher.dismiss()
            showSettings()
            if let preferences {
                for (name, theme) in [("settings", NSAppearance.Name.darkAqua), ("settings-light", .aqua)] {
                    preferences.appearance = NSAppearance(named: theme)
                    try? await Task.sleep(for: .milliseconds(350))
                    save(preferences, folder.appendingPathComponent(name + ".png"))
                }
            }
            NSApp.terminate(nil)
        }
    }
    private func save(_ window: NSWindow, _ destination: URL) {
        guard let view = window.contentView,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
                  pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: destination)
    }
    #endif
}
