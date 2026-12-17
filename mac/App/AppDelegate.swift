import AppKit
import ClaudeAPI
import OmanCore
import OmanSpeech
import OmanStorage
import OmanSync
import OmanUI
import SystemBridge

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: MenuBarCoordinator?
    private var cloud: CloudSync?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let signpost = Signposts.begin(.launch)
        defer { Signposts.end(.launch, signpost) }
        installMainMenu()
        do {
            let database = try OmanDatabase.openDefault()
            // One copy of the settings, in memory, that every part reads and changes.
            let preferences = PreferencesStore(base: database)
            // In a build signed for iCloud, styles, actions, settings, dictations and meetings go through the sync,
            // which notes each change.
            let cloud = CloudSync.make(
                styles: database, actions: database, settings: preferences, meetings: database, dictations: database
            )
            let meetingStores: any MeetingStore & MeetingChatStore & MeetingPeopleStore = cloud?.meetingStores ?? database
            let stores: any StyleStore & CustomActionStore = cloud?.stores ?? database
            let settingsStore: any AppSettingsStore = cloud?.stores ?? preferences
            // One speech service writes dictations and meetings, so a model is loaded once for both.
            let speech = SpeechService()
            let services = AppServices(
                writing: WritingRouter(usage: database),
                styles: stores,
                settings: settingsStore,
                apiKeys: KeychainAPIKeyStore(),
                system: MacSystemBridge(),
                updates: UpdaterController.makeIfConfigured(),
                usage: database,
                speech: speech,
                dictations: cloud?.dictationStore ?? database,
                actions: database,
                customActions: stores,
                sync: cloud,
                meetings: MeetingServices(
                    store: meetingStores, recorder: MeetingRecorder(), watcher: CallWatcher(), transcriber: speech,
                    chats: meetingStores, chat: ClaudeClient(usage: database),
                    exporter: MeetingExporter(
                        store: database, people: database, pictures: database,
                        ledgerURL: OmanDatabase.meetingExportLedgerURL
                    ),
                    voices: VoiceSplitter(),
                    pictures: database,
                    looker: CallWindowLooker(),
                    names: MeetSpeechLog.standard,
                    shares: MeetShareLog.standard
                ),
                backup: database,
                // The people invited go through the sync too: they travel in their meeting's record.
                calendar: MeetingCalendarServices(
                    calendar: GoogleCalendar(secrets: KeychainSecretStore(account: "google-calendar")), people: meetingStores
                )
            )
            let coordinator = MenuBarCoordinator(services: services)
            self.coordinator = coordinator
            self.cloud = cloud
            cloud?.onRemoteChange = { [weak coordinator] in coordinator?.syncedDataChanged() }
            coordinator.onDataImported = { [weak cloud] in cloud?.offerEverything() }
            cloud?.start()
            // Once the Chrome extension is set up, its copy and the browsers' manifests follow this OmanAI.
            Task.detached(priority: .utility) { ChromeExtensionSetup.standard().refresh() }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "OmanAI couldn't open its database."
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        cloud?.syncIfStale()
    }

    /// Opening OmanAI while it runs shows its own window. Without this, macOS would bring back the Settings window, which
    /// is kept after it closes.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        coordinator?.openHome()
        return false
    }

    // Text fields in a normal window only get Cmd+V and the other editing shortcuts through an Edit menu.
    private func installMainMenu() {
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit OmanAI", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = editMenu

        let mainMenu = NSMenu()
        mainMenu.addItem(appItem)
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }
}
