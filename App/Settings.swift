import ServiceManagement
import Sparkle
import SwiftUI

@MainActor @Observable
final class Updates: NSObject, @MainActor SPUStandardUserDriverDelegate {
    var reminder: ((Bool) -> Void)?
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        if !state.userInitiated { reminder?(true) }
    }
    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { reminder?(false) }
    func standardUserDriverWillFinishUpdateSession() { reminder?(false) }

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
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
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
    func check() {
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }
}

struct Preferences: View {
    @Bindable var updates: Updates
    @Bindable var shortcut: Shortcut
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @Environment(\.scenePhase) private var phase

    private func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        loginStatus = SMAppService.mainApp.status
    }

    var body: some View {
        TabView {
            Form {
                Picker("Open BloodLight", selection: $shortcut.choice) {
                    ForEach(Shortcut.options.indices, id: \.self) { i in Text(Shortcut.options[i].0).tag(i) }
                }
                if !shortcut.active {
                    Text("Couldn’t register this shortcut. Choose another or use the menu bar.")
                        .foregroundStyle(.orange)
                }
                Toggle("Open at login", isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval }, set: setLogin))
                if loginStatus == .requiresApproval {
                    Button("Allow in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let loginError { Text(loginError).foregroundStyle(.secondary) }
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
        .frame(width: 440, height: 324)
        .onAppear { updates.refresh() }
        .onChange(of: phase) { _, _ in loginStatus = SMAppService.mainApp.status }
    }
}
