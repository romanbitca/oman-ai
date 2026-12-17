import ClaudeAPI
import OmanCore
import OmanSpeech
import OmanStorage
import OmanSync
import OmanUI
import SwiftUI
import UIKit

@main
struct OmanMobileApp: App {
    @State private var app = MobileApp()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            if let shell = app.shell {
                MobileRootView(
                    router: shell.router, panel: shell.panel, dictation: shell.dictation, meetings: shell.meetings,
                    home: shell.home, settings: shell.settings
                )
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { app.becameActive() }
                }
            } else {
                ContentUnavailableView(
                    "OmanAI couldn't start",
                    systemImage: "exclamationmark.triangle",
                    description: Text(app.failure ?? "")
                )
            }
        }
    }
}

/// The same services and models as the Mac's, with the iPhone's own way to reach the system.
@MainActor
@Observable
final class MobileApp {
    struct Shell {
        let router: MobileRouter
        let panel: PanelViewModel
        let dictation: DictationController
        let meetings: MobileMeetingsModel
        let home: HomeViewModel
        let settings: SettingsViewModel
    }

    private(set) var shell: Shell?
    private(set) var failure: String?
    /// Syncing through iCloud, in a build signed for it.
    private(set) var cloud: CloudSync?
    /// Dictate was opened from a control or a shortcut, so the microphone starts once the app is in front.
    private var listensWhenActive = false

    init() {
        do {
            let database = try OmanDatabase.openDefault()
            // One copy of the settings, in memory, that every part reads and changes.
            let preferences = PreferencesStore(base: database)
            // Meetings come from the Mac through iCloud, to read and copy here.
            let cloud = CloudSync.make(
                styles: database, actions: database, settings: preferences, meetings: database, dictations: database
            )
            let stores: any StyleStore & CustomActionStore = cloud?.stores ?? database
            let settingsStore: any AppSettingsStore = cloud?.stores ?? preferences
            let services = AppServices(
                writing: WritingRouter(usage: database),
                styles: stores,
                settings: settingsStore,
                apiKeys: KeychainAPIKeyStore(),
                system: MobileSystemBridge(),
                usage: database,
                speech: SpeechService(),
                dictations: cloud?.dictationStore ?? database,
                actions: database,
                customActions: stores,
                sync: cloud
            )
            let router = MobileRouter()
            let panel = PanelViewModel(services: services, presenter: router)
            let dictation = DictationController(services: services, presenter: router)
            panel.dictation = dictation
            dictation.panel = panel
            router.panel = panel
            let home = HomeViewModel(services: services)
            // Read before Home first shows, off the main thread, so that it doesn't open empty.
            home.isShown = true
            home.refresh()
            let settings = SettingsViewModel(services: services)
            let meetings = MobileMeetingsModel(store: database, people: database, system: services.system)
            shell = Shell(
                router: router, panel: panel, dictation: dictation, meetings: meetings, home: home, settings: settings
            )
            cloud?.onRemoteChange = {
                panel.reloadChoices()
                settings.reloadSyncedData()
                meetings.reload()
                home.savedDataChanged()
            }
            cloud?.start()
            self.cloud = cloud
            // Shortcuts' writing actions, and the screens a control or a shortcut opens.
            OmanShortcuts.runner = ShortcutRunner(services: services, presenter: nil, dictation: dictation)
            OmanScreenOpener.open = { [weak self] screen in self?.open(screen) }
        } catch {
            failure = "Its database couldn't be opened: \(error.localizedDescription)"
        }
    }

    func becameActive() {
        cloud?.syncIfStale()
        listenIfActive()
    }

    private func open(_ screen: OmanScreen) {
        guard let shell else { return }
        switch screen {
        case .write: shell.router.tab = .write
        case .meetings: shell.router.tab = .meetings
        case .dictate:
            shell.router.tab = .dictate
            listensWhenActive = true
            listenIfActive()
        }
    }

    /// The microphone can only start with the app in front, which an app just opened from a control may not be yet.
    private func listenIfActive() {
        guard listensWhenActive, UIApplication.shared.applicationState == .active, let dictation = shell?.dictation
        else { return }
        listensWhenActive = false
        if !dictation.isActive { dictation.longPressed(into: nil) }
    }
}
