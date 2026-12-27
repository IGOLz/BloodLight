import Sparkle
import SwiftUI

@MainActor @Observable
final class Updates {
    #if DEBUG
    let dev = true
    #else
    let dev = false
    #endif
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    var automatic = false {
        didSet {
            if let updater = controller?.updater, updater.automaticallyChecksForUpdates != automatic {
                updater.automaticallyChecksForUpdates = automatic
            }
        }
    }
    var installs = false {
        didSet {
            if let updater = controller?.updater, updater.automaticallyDownloadsUpdates != installs {
                updater.automaticallyDownloadsUpdates = installs
            }
        }
    }

    func start() {
        guard !dev else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        refresh()
        Task {
            try? await Task.sleep(for: .seconds(3))
            if let updater = controller?.updater, updater.automaticallyChecksForUpdates, !updater.sessionInProgress {
                updater.checkForUpdatesInBackground()
            }
        }
    }
    func refresh() {
        guard let updater = controller?.updater else { return }
        automatic = updater.automaticallyChecksForUpdates
        installs = updater.automaticallyDownloadsUpdates
    }
    func check() { controller?.checkForUpdates(nil) }
}

struct Preferences: View {
    @Bindable var updates: Updates
    @Bindable var shortcut: Shortcut
    var body: some View {
        TabView {
            Form {
                Picker("Open BloodLight", selection: $shortcut.choice) {
                    ForEach(Shortcut.options.indices, id: \.self) { i in Text(Shortcut.options[i].0).tag(i) }
                }
                if !shortcut.active {
                    Text("This shortcut is in use. Choose another or open BloodLight from the menu bar.")
                        .foregroundStyle(.orange)
                }
                LabeledContent("Open selection", value: "Return")
                LabeledContent("Show in Finder", value: "⌘ Return")
                LabeledContent("Dismiss", value: "Esc")
            }
            .tabItem { Label("General", systemImage: "gearshape") }
            Form {
                if updates.dev {
                    Text("Updates are disabled in BloodLight Dev.")
                } else {
                    Toggle("Check for updates daily", isOn: $updates.automatic)
                    Toggle("Download and install automatically", isOn: $updates.installs)
                        .disabled(!updates.automatic)
                    Button("Check for Updates…") { updates.check() }
                }
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
            .tabItem { Label("Updates", systemImage: "arrow.triangle.2.circlepath") }
        }
        .formStyle(.grouped)
        .padding(14)
        .frame(width: 440, height: 278)
        .onAppear { updates.refresh() }
    }
}
