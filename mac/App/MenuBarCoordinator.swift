import AppKit
import OmanCore
import OmanUI
import SwiftUI

@MainActor
final class MenuBarCoordinator: NSObject, PanelPresenting, DictationPresenting, QuickFixPresenting,
    SpokenChangePresenting, MeetingPresenting {
    private let services: AppServices
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = FloatingPanel()
    private let backdrop = PanelBackdrop()
    private let pillWindow = DictationPillWindow()
    private let pillState = DictationPillState()
    private var dictation: DictationController?
    /// When an extra dictation key's shortcut went down, to tell a tap from a hold.
    private var dictationKeyDownAt = Date.distantPast
    private var quickFix: QuickFixController?
    private var quickFixStatus: QuickFixStatus = .idle
    private var spokenChange: SpokenChangeController?
    /// How a spoken change is going, as the icon shows it. It goes before a quick fix's.
    private var changeStatus: QuickFixStatus = .idle
    private var modifierDictation: ModifierKeyDictation?
    private var hidePillTask: Task<Void, Never>?
    private var iconTask: Task<Void, Never>?
    private var panelModel: PanelViewModel?
    private var settingsModel: SettingsViewModel?
    private var settingsWindow: NSWindow?
    private var homeModel: HomeViewModel?
    private var homeWindow: HomeWindowController?
    /// Records meetings, in builds that can.
    private var meetings: MeetingsController?
    /// Called after Import Data… added data, so that the sync offers it to iCloud.
    var onDataImported: (() -> Void)?
    private var meetingCard: MeetingCardWindow?
    /// The next call today, or how long a recording has run, beside the icon. Settings can turn it off.
    private var meetingItem: MeetingMenuBarItem?
    /// What Settings had the meeting item show when it was last drawn.
    private var shownMeetingItem = MeetingMenuBarDisplay.titleAndTime
    /// When the meeting being recorded started, for the menu bar icon's clock.
    private var meetingStartedAt: Date?
    private var outsideClickMonitor: Any?
    private var isPinned = false
    private var placedOrigin: NSPoint?
    private var contentHeight: CGFloat = 0

    init(services: AppServices) {
        self.services = services
        super.init()

        let model = PanelViewModel(services: services, presenter: self)
        panelModel = model
        let hostingView = PanelHostingView(
            rootView: PanelRootView(model: model, hasBackdrop: PanelBackdrop.isAvailable)
        )
        hostingView.sizingOptions = []
        panel.setContentSize(PanelRootView.windowSize)
        panel.contentView = hostingView
        panel.onEscape = { [weak self] in self?.dismissPanel() }
        panel.onKeyCombo = { [weak self] combo in self?.panelModel?.handlePanelShortcut(combo) ?? false }

        let dictation = DictationController(services: services, presenter: self)
        dictation.panel = model
        model.dictation = dictation
        self.dictation = dictation
        let quickFix = QuickFixController(services: services, presenter: self)
        model.quickFix = quickFix
        self.quickFix = quickFix
        OmanShortcuts.runner = ShortcutRunner(services: services, presenter: self, dictation: dictation)
        let spokenChange = SpokenChangeController(services: services, presenter: self)
        spokenChange.dictation = dictation
        dictation.spokenChange = spokenChange
        model.spokenChange = spokenChange
        self.spokenChange = spokenChange
        let pillView = PanelHostingView(
            rootView: DictationPillView(controller: dictation, state: pillState, change: spokenChange)
        )
        pillView.sizingOptions = []
        pillWindow.setContentSize(DictationPillMetrics.windowSize)
        pillWindow.contentView = pillView

        if services.meetings != nil {
            let meetings = MeetingsController(services: services)
            meetings.presenter = self
            meetings.onChange = { [weak self] in self?.homeModel?.meetingsChanged() }
            model.meetings = meetings
            self.meetings = meetings
            meetings.start()
            // Made after the icon, so that it sits to the icon's left.
            let item = MeetingMenuBarItem(services: services, meetings: meetings)
            item.openMeetings = { [weak self] in self?.openAllMeetings() }
            item.openMeeting = { [weak self] id in self?.openMeeting(id) }
            item.openSettings = { [weak self] in self?.openSettings(meetings: .names) }
            // A recording's time with no room beside the notch goes on the icon. A dictation keeps the icon, and
            // hands the time back when it ends.
            item.recordingMovedToIcon = { [weak self] in
                guard let self, self.dictation?.isActive != true else { return }
                self.showRestingIcon()
            }
            meetingItem = item
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(dataWasImported), name: HomeViewModel.dataDidImport, object: nil
        )
        shownMeetingItem = (try? services.settings.preferences().meetingMenuBar) ?? .titleAndTime
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged), name: PreferencesStore.didChange, object: nil
        )

        modifierDictation = ModifierKeyDictation(controller: dictation) { [services] in
            (try? services.settings.preferences()) ?? AppPreferences()
        }
        modifierDictation?.change = spokenChange
        services.system.onModifierKey = { [weak self] event in
            self?.modifierDictation?.handle(event) { [weak self] in self?.panelDictationField() }
        }

        services.system.onGlobalShortcut = { [weak self] action in self?.handleGlobalShortcut(action) }
        services.system.onGlobalShortcutReleased = { [weak self] action in
            if action == .dictateHold { self?.dictation?.holdReleased() }
            if action == .sayChange { self?.spokenChange?.released() }
            if case .dictateWith(let id) = action, let self, let key = self.dictationKey(id) {
                let wasTap = Date().timeIntervalSince(self.dictationKeyDownAt) < ModifierKeyDictation.tapLimit
                self.dictation?.keyReleased(key, wasTap: wasTap)
            }
        }
        // A while after launch, so starting the app stays quick, the chosen model is loaded for the first dictation.
        Task { @MainActor [services] in
            try? await Task.sleep(for: .seconds(3))
            DictationController.prepareChosenModel(services: services)
        }
        if let preferences = try? services.settings.preferences() {
            services.system.setAppearance(preferences.appearance)
            services.system.registerGlobalShortcuts(preferences.globalShortcuts)
            services.system.watchModifierKeys(preferences.dictationChords)
        }

        if let button = statusItem.button {
            button.image = NSImage(named: "MenuBarIcon")
            button.image?.isTemplate = true
            button.image?.accessibilityDescription = "OmanAI"
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showStatusMenu()
            return
        }
        // While a dictation runs, the moving icon is its stop button.
        if let dictation, dictation.isActive {
            dictation.finishNow()
            return
        }
        // A spoken change on show opens in the panel; its check mark shows the one that went in.
        if spokenChange?.iconClicked() == true {
            return
        }
        // While a quick fix works, a click hands its text to the panel's Proofread. While the icon shows how one
        // ended, a click shows it in the panel.
        switch quickFix?.iconClicked() {
        case .handOver(let capture):
            if let capture {
                openPanel(with: capture, keepPinned: isPinned && panel.isVisible, then: .proofread)
            } else {
                openPanel(then: .proofread)
            }
        case .wait:
            return
        case .showLast:
            showLastQuickFix()
        case nil:
            togglePanel()
        }
    }

    private func togglePanel() {
        // A pinned panel is a floating window: the icon loads the current selection into it instead of closing it.
        if panel.isVisible, !isPinned {
            dismissPanel()
            return
        }
        openPanel(then: nil)
    }

    private func handleGlobalShortcut(_ action: ShortcutAction) {
        if action == .proofread {
            let preferences = (try? services.settings.preferences()) ?? AppPreferences()
            let panelHasKeyboard = panel.isVisible && panel.isKeyWindow
            if QuickFixController.handles(action, preferences: preferences, panelHasKeyboard: panelHasKeyboard) {
                startQuickFix()
                return
            }
        }
        switch action {
        case .openPanel:
            togglePanel()
        case .dictateHold:
            dictation?.holdPressed(into: panelDictationField())
        case .dictateLong:
            dictation?.longPressed(into: panelDictationField())
        case .dictateWith(let id):
            guard let key = dictationKey(id) else { return }
            dictationKeyDownAt = Date()
            dictation?.keyPressed(key, into: panelDictationField())
        case .cancelDictation:
            if dictation?.isActive != true, spokenChange?.isShowing == true {
                spokenChange?.keepMine()
            } else {
                dictation?.cancel()
            }
        case .sayChange:
            // A quick fix that works has the icon, and pastes over the selection, so the two don't run together.
            if quickFixStatus == .working {
                NSSound.beep()
                return
            }
            spokenChange?.pressed()
        default:
            openPanel(then: action)
        }
    }

    /// One of the extra dictation keys, as Settings has it now.
    private func dictationKey(_ id: UUID) -> DictationKey? {
        let preferences = (try? services.settings.preferences()) ?? AppPreferences()
        return preferences.dictationKeys.first { $0.id == id }
    }

    /// With the panel open and holding the keyboard, a dictation goes into its field instead of the app behind.
    private func panelDictationField() -> PanelField? {
        guard panel.isVisible, panel.isKeyWindow else { return nil }
        return panelModel?.dictationField
    }

    /// Proofread's shortcut with Quick fix on: the selection is corrected where it is, with no panel.
    private func startQuickFix() {
        // A dictation that runs has the icon, and its words go in at the cursor, so the two don't run together.
        if dictation?.isActive == true || spokenChange?.isShowing == true {
            NSSound.beep()
            return
        }
        // Words waiting for a field are copied first, so none are lost, as when the panel opens.
        dictation?.copyHeldWords()
        quickFix?.start()
    }

    private func openPanel(then action: ShortcutAction?) {
        let keepPinned = isPinned && panel.isVisible
        // Option or Command on their own start working once Accessibility is allowed, without a restart.
        if let preferences = try? services.settings.preferences() {
            services.system.watchModifierKeys(preferences.dictationChords)
        }
        // Before the selection is read, so a quick fix can't paste while the panel is opening.
        quickFix?.interrupt()
        // The selection must be read before the panel takes keyboard focus.
        Task { @MainActor in
            let capture = await services.system.captureSelection()
            openPanel(with: capture, keepPinned: keepPinned, then: action)
        }
    }

    private func openPanel(with capture: SelectionCapture, keepPinned: Bool, then action: ShortcutAction?) {
        panelModel?.begin(with: capture, keepPinned: keepPinned)
        showPanel()
        if let action {
            panelModel?.run(action)
        }
    }

    /// The last quick fix, in the panel, with its changes marked.
    private func showLastQuickFix() {
        guard quickFix?.hasLast == true else { return }
        panelModel?.showLastQuickFix(keepPinned: isPinned && panel.isVisible)
        showPanel()
    }

    private func showStatusMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open OmanAI", action: #selector(openHomeFromMenu), keyEquivalent: "").target = self
        if let meetings, meetings.isAvailable {
            if meetings.isRecording {
                menu.addItem(withTitle: "Stop Recording", action: #selector(stopMeetingFromMenu), keyEquivalent: "")
                    .target = self
            } else {
                menu.addItem(withTitle: "Record Meeting", action: #selector(recordMeetingFromMenu), keyEquivalent: "")
                    .target = self
            }
        }
        if quickFix?.hasLast == true {
            menu.addItem(withTitle: "Show Last Quick Fix", action: #selector(showLastQuickFixFromMenu), keyEquivalent: "")
                .target = self
        }
        if spokenChange?.hasLast == true {
            menu.addItem(withTitle: "Show Last Change", action: #selector(showLastChangeFromMenu), keyEquivalent: "")
                .target = self
        }
        // For a minute after a dictation, another model can hear it again: the sound is kept in memory only.
        if let choices = dictation?.hearAgainChoices, !choices.isEmpty {
            let item = NSMenuItem(title: "Hear Last Dictation Again With", action: nil, keyEquivalent: "")
            let models = NSMenu()
            for model in choices {
                let choice = NSMenuItem(title: model.displayName, action: #selector(hearAgainFromMenu(_:)), keyEquivalent: "")
                choice.target = self
                choice.representedObject = model.rawValue
                models.addItem(choice)
            }
            item.submenu = models
            menu.addItem(item)
        }
        menu.addItem(withTitle: "OmanAI Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit OmanAI", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    @objc private func openHomeFromMenu() {
        openHome()
    }

    @objc private func recordMeetingFromMenu() {
        meetings?.record()
    }

    @objc private func stopMeetingFromMenu() {
        meetings?.stopRecording()
    }

    @objc private func showLastQuickFixFromMenu() {
        showLastQuickFix()
    }

    @objc private func showLastChangeFromMenu() {
        openSpokenChangeInPanel()
    }

    @objc private func hearAgainFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let model = DictationModel(rawValue: raw) else { return }
        dictation?.hearAgain(with: model)
    }

    /// OmanAI's own window: what it did, how the person's writing goes, and their transcripts.
    /// Changes made on another device were written here: what is open reads them again. A shortcut whose style or
    /// action was deleted there does nothing until the shortcuts are next registered.
    /// Import Data… added styles, meetings or settings: every window shows them, and new meetings are exported.
    @objc private func dataWasImported() {
        syncedDataChanged()
        meetings?.exportMeetings()
        onDataImported?()
    }

    func syncedDataChanged() {
        panelModel?.reloadChoices()
        settingsModel?.reloadSyncedData()
        // A meeting from iCloud can bring the people invited to it.
        meetings?.calendar?.peopleMayHaveChanged()
        homeModel?.savedDataChanged()
    }

    /// Settings turned the meeting item on or off, or changed what it says: while a meeting is recorded, the time
    /// moves between it and the icon. Any other change leaves both alone.
    @objc private func preferencesChanged() {
        let display = (try? services.settings.preferences().meetingMenuBar) ?? .titleAndTime
        guard display != shownMeetingItem else { return }
        shownMeetingItem = display
        meetingItem?.refresh()
        guard dictation?.isActive != true else { return }
        showRestingIcon()
    }

    /// OmanAI's window on All Meetings.
    private func openAllMeetings() {
        openHome()
        homeModel?.showAllMeetings()
    }

    func openHome() {
        dismissPanel()
        let model = homeModel ?? HomeViewModel(services: services)
        model.openSettings = { [weak self] in self?.openSettings() }
        model.openMeetingSettings = { [weak self] part in self?.openSettings(meetings: part) }
        // Before the window is made: its toolbar has Record only when meetings can be recorded.
        model.meetingsController = meetings
        homeModel = model
        if homeWindow == nil {
            homeWindow = HomeWindowController(model: model)
        }
        homeWindow?.show()
    }

    private func dismissPanel() {
        hidePanel()
        isPinned = false
        panelModel?.panelDidClose()
    }

    private func positionPanel() {
        guard let buttonRect = statusButtonScreenRect(),
              let visible = (statusItem.button?.window?.screen ?? NSScreen.main)?.visibleFrame
        else { return }

        let width = panel.frame.width
        // The window's side margins are transparent and may hang off the screen, unless the grip is showing in one.
        let inset: CGFloat = isPinned ? 0 : 8 - PanelRootView.windowSideMargin
        let x = min(max(buttonRect.midX - width / 2, visible.minX + inset), visible.maxX - width - inset)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: menuBarBottom(belowTopOf: visible)))
    }

    /// The lower edge of the menu bar. The panel used to hang from the icon's own box, which ends 6 points above
    /// that edge, so its first tile began under the bar. With a menu bar that hides itself the area for apps
    /// reaches the top of the screen, and the bar's window is what says where the bar ends.
    private func menuBarBottom(belowTopOf visible: NSRect) -> CGFloat {
        min(visible.maxY, statusItem.button?.window?.frame.minY ?? visible.maxY)
    }

    private func statusButtonScreenRect() -> NSRect? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func startWatchingOutsideClicks() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isPinned else { return }
                // The system hosts the icon's window, so its own clicks arrive here too. Closing now would make the icon's action reopen the panel.
                if self.statusButtonScreenRect()?.contains(NSEvent.mouseLocation) == true { return }
                self.dismissPanel()
            }
        }
    }

    private func stopWatchingOutsideClicks() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    // MARK: PanelPresenting

    func hidePanel() {
        stopWatchingOutsideClicks()
        backdrop.hide()
        panel.orderOut(nil)
    }


    func showPanel() {
        let wasDragged = placedOrigin.map { $0 != panel.frame.origin } ?? false
        if !(isPinned && wasDragged) {
            positionPanel()
            placedOrigin = panel.frame.origin
        }
        applyPanelAppearance()
        panel.orderFrontRegardless()
        panel.makeKey()
        startWatchingOutsideClicks()
        updateBackdrop()
    }

    func setPanelPinned(_ pinned: Bool) {
        let isNewlyPinned = pinned && !isPinned
        isPinned = pinned
        if isNewlyPinned, panel.isVisible {
            keepGripOnScreen()
        }
        updateBackdrop()
    }

    func setPanelContentHeight(_ height: CGFloat) {
        contentHeight = height
        updateBackdrop()
    }

    /// The slight blur and darkening follow the tiles while the panel hangs from the menu bar. Pinned, it is a
    /// window to work beside, so nothing behind it is touched.
    private func updateBackdrop() {
        let shows = PanelRootView.showsBackdrop(
            isAvailable: PanelBackdrop.isAvailable,
            isPinned: isPinned,
            reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        )
        guard shows, panel.isVisible, contentHeight > 0, let screen = panel.screen ?? NSScreen.main else {
            backdrop.hide()
            return
        }
        let tiles = PanelRootView.tilesFrame(inWindow: panel.frame, contentHeight: contentHeight)
        var bounds = screen.frame
        bounds.size.height = menuBarBottom(belowTopOf: screen.visibleFrame) - bounds.minY
        backdrop.show(PanelBackdropLayout(tiles: tiles, bounds: bounds), below: panel)
    }

    /// Like Control Center, the panel is dark glass with white text, unless a theme was chosen in Settings.
    private func applyPanelAppearance() {
        let theme = (try? services.settings.preferences().appearance) ?? .system
        panel.appearance = theme == .system ? NSAppearance(named: .darkAqua) : nil
    }

    private func keepGripOnScreen() {
        guard let visible = panel.screen?.visibleFrame, panel.frame.maxX > visible.maxX else { return }
        panel.setFrameOrigin(NSPoint(x: visible.maxX - panel.frame.width, y: panel.frame.minY))
        placedOrigin = panel.frame.origin
    }

    func openSettings() {
        openSettings(meetings: nil)
    }

    /// Settings, on a part of its Meetings page when one is given, or else on the page it showed last.
    private func openSettings(meetings part: MeetingSettingsPart?) {
        let signpost = Signposts.begin(.settingsOpen)
        defer { Signposts.end(.settingsOpen, signpost) }
        dismissPanel()
        let model = settingsModel ?? SettingsViewModel(services: services)
        model.meetingCalendar = meetings?.calendar
        settingsModel = model
        // Before the window is made, so that it opens at the height of what its first page holds.
        model.reload()
        if settingsWindow == nil {
            let window = SettingsWindow.make(model: model)
            window.center()
            settingsWindow = window
        }
        // Before it shows, so that it doesn't open on another page first.
        if let part, let settingsWindow {
            SettingsWindow.showMeetings(part, in: settingsWindow)
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: DictationPresenting

    func showDictationPill(at position: DictationPillPosition) {
        hidePillTask?.cancel()
        pillState.position = position
        placePill(at: position)
        let theme = (try? services.settings.preferences().appearance) ?? .system
        pillWindow.appearance = theme == .light ? nil : NSAppearance(named: .darkAqua)
        pillWindow.orderFrontRegardless()
        pillState.isShown = true
    }

    func showPanel(withDictatedText text: String, from app: SourceApp?) {
        panelModel?.begin(withDictatedText: text, from: app)
        showPanel()
    }

    func hideDictationPill() {
        pillState.isShown = false
        hidePillTask?.cancel()
        hidePillTask = Task { [weak self] in
            // Long enough for the pill to fade before its window goes.
            try? await Task.sleep(for: .milliseconds(220))
            guard let self, !Task.isCancelled, !self.pillState.isShown else { return }
            self.pillWindow.orderOut(nil)
        }
    }

    func setDictationActive(_ active: Bool) {
        iconTask?.cancel()
        iconTask = nil
        guard active else {
            showRestingIcon()
            return
        }
        // The icon is the dictation's now, and a quick fix still working stops before it pastes.
        quickFix?.interrupt()
        statusItem.length = NSStatusItem.squareLength
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        iconTask = Task { [weak self] in
            var shown: CGFloat = 1
            while !Task.isCancelled {
                guard let self, let dictation = self.dictation else { return }
                let target = dictation.phase == .listening && !reduceMotion
                    ? DictationWave.amplitude(forLevel: dictation.level) : 0.35
                // Eased toward the voice, so the wave moves smoothly instead of jumping with each reading.
                shown += (target - shown) * 0.45
                let image = Self.waveIcon(amplitude: shown)
                image.accessibilityDescription = "OmanAI, dictating"
                self.statusItem.button?.image = image
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func placePill(at position: DictationPillPosition) {
        let size = DictationPillMetrics.windowSize
        switch position {
        case .menuBar:
            guard let buttonRect = statusButtonScreenRect(),
                  let visible = (statusItem.button?.window?.screen ?? NSScreen.main)?.visibleFrame
            else { return }
            // The window's side margins are transparent, so they may hang off the screen, as the panel's do.
            let inset: CGFloat = 8 - DictationPillMetrics.sideMargin
            let x = min(max(buttonRect.midX - size.width / 2, visible.minX + inset), visible.maxX - size.width - inset)
            pillWindow.setFrameTopLeftPoint(NSPoint(x: x, y: menuBarBottom(belowTopOf: visible)))
        case .bottom:
            // The screen of the window being typed in.
            guard let visible = (NSScreen.main ?? statusItem.button?.window?.screen)?.visibleFrame else { return }
            pillWindow.setFrameOrigin(NSPoint(
                x: visible.midX - size.width / 2,
                y: visible.minY + DictationPillMetrics.bottomGap
            ))
        }
    }

    // MARK: SpokenChangePresenting

    func showChangePill(at position: DictationPillPosition) {
        showDictationPill(at: position)
    }

    func hideChangePill() {
        hideDictationPill()
    }

    func showSpokenChangeStatus(_ status: QuickFixStatus, announcement: String?) {
        changeStatus = status
        if let announcement {
            NSAccessibility.post(
                element: NSApplication.shared,
                notification: .announcementRequested,
                userInfo: [.announcement: announcement, .priority: NSAccessibilityPriorityLevel.high.rawValue]
            )
        }
        guard dictation?.isActive != true else { return }
        showRestingIcon()
    }

    /// The last spoken change, in the panel.
    func openSpokenChangeInPanel() {
        guard spokenChange?.hasLast == true else { return }
        panelModel?.showLastSpokenChange(keepPinned: isPinned && panel.isVisible)
        showPanel()
    }

    // MARK: QuickFixPresenting

    func showQuickFixStatus(_ status: QuickFixStatus, announcement: String?) {
        quickFixStatus = status
        if status == .nothingSelected {
            // As macOS answers a shortcut that has nothing to act on.
            NSSound.beep()
        }
        if let announcement {
            NSAccessibility.post(
                element: NSApplication.shared,
                notification: .announcementRequested,
                userInfo: [.announcement: announcement, .priority: NSAccessibilityPriorityLevel.high.rawValue]
            )
        }
        // A dictation that runs keeps the icon, and hands it back when it ends.
        guard dictation?.isActive != true else { return }
        showRestingIcon()
    }

    /// The icon when no dictation runs: the still wave, or how a quick fix is going. While one works the wave rocks
    /// from side to side, unlike a dictation's, which follows the voice; with Reduce Motion it stays still and faint.
    private func showRestingIcon() {
        iconTask?.cancel()
        iconTask = nil
        guard let button = statusItem.button else { return }
        statusItem.length = NSStatusItem.squareLength
        let status = changeStatus != .idle ? changeStatus : quickFixStatus
        let isChange = changeStatus != .idle
        switch status {
        case .idle:
            // While a meeting is recorded, the icon is a red clock, unless the meeting item beside it shows the time.
            if let started = meetingStartedAt, meetingItem?.showsRecording != true {
                showMeetingIcon(since: started)
                return
            }
            button.image = NSImage(named: "MenuBarIcon")
            button.image?.isTemplate = true
            button.image?.accessibilityDescription = "OmanAI"
        case .working:
            let description = isChange ? "OmanAI, writing your change" : "OmanAI, fixing your text"
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
                let image = Self.waveIcon(amplitude: 1, opacity: 0.45)
                image.accessibilityDescription = description
                button.image = image
                return
            }
            let started = Date()
            iconTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    let turn = Date().timeIntervalSince(started) / Self.workingPeriod
                    let image = Self.waveIcon(amplitude: CGFloat(cos(turn * 2 * .pi)))
                    image.accessibilityDescription = description
                    self.statusItem.button?.image = image
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        case .done:
            button.image = Self.symbolIcon(
                "checkmark", description: isChange ? "OmanAI, your change went in" : "OmanAI, quick fix done"
            )
        case .failed:
            button.image = Self.symbolIcon("exclamationmark.triangle", description: "OmanAI, quick fix pasted nothing")
        case .nothingSelected:
            button.image = Self.symbolIcon("exclamationmark.triangle", description: "OmanAI, nothing selected to fix")
        }
    }

    /// Seconds for the working wave to rock there and back.
    private static let workingPeriod = 1.4

    private static func symbolIcon(_ name: String, description: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = true
        return image
    }

    /// The menu bar icon's wave, drawn with the given height. At 1 it matches MenuBarIcon.svg, and below 0 it is
    /// turned upside down.
    private static func waveIcon(amplitude: CGFloat, opacity: CGFloat = 1) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            let path = NSBezierPath(cgPath: DictationWave.cgPath(in: rect, amplitude: amplitude))
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.black.withAlphaComponent(opacity).setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: MeetingPresenting

    func showMeetingCard() {
        guard let meetings else { return }
        let corner = (try? services.settings.preferences().meetingCardCorner) ?? .bottomRight
        let window = meetingCard ?? MeetingCardWindow()
        meetingCard = window
        window.contentView = PanelHostingView(
            rootView: MeetingCardView(controller: meetings) { [weak self] in
                // After the layout that found the new size, not inside it.
                Task { @MainActor in self?.placeMeetingCard(in: corner) }
            }
        )
        placeMeetingCard(in: corner)
        window.orderFrontRegardless()
    }

    /// Fits the window to the line, whose width changes with what it says, and keeps the line in its corner.
    private func placeMeetingCard(in corner: MeetingCardCorner) {
        guard let window = meetingCard, let view = window.contentView else { return }
        let size = view.fittingSize
        let frame = NSRect(origin: meetingCardOrigin(for: size, corner: corner), size: size)
        guard frame != window.frame else { return }
        window.setFrame(frame, display: true)
    }

    func hideMeetingCard() {
        meetingCard?.orderOut(nil)
    }

    func setMeetingRecording(_ recording: Bool) {
        meetingStartedAt = recording ? (meetings?.recording?.startedAt ?? Date()) : nil
        meetingItem?.refresh()
        // A dictation's moving icon stays; the clock comes back when it ends.
        guard dictation?.isActive != true else { return }
        showRestingIcon()
    }

    func openMeeting(_ id: UUID) {
        openHome()
        homeModel?.showMeeting(id)
    }

    /// The line's window at the bottom right of the screen with the menu bar, or hanging under the menu bar at the
    /// right, beneath the icon. The window's margin around the line may lie off the screen's edge.
    private func meetingCardOrigin(for size: NSSize, corner: MeetingCardCorner) -> NSPoint {
        let screen = statusItem.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return .zero }
        let margin = MeetingCardView.margin
        switch corner {
        case .bottomRight:
            return NSPoint(x: visible.maxX - size.width + margin - 12, y: visible.minY - margin + 12)
        case .topRight:
            let middle = statusButtonScreenRect()?.midX ?? visible.maxX - size.width / 2
            let x = min(max(middle - size.width / 2, visible.minX), visible.maxX - size.width + margin - 8)
            return NSPoint(x: x, y: menuBarBottom(belowTopOf: visible) - size.height + margin - 6)
        }
    }

    /// The icon while a meeting is recorded: the wave and how long, in white on red, ticking each second.
    private func showMeetingIcon(since started: Date) {
        statusItem.length = NSStatusItem.variableLength
        iconTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.statusItem.button?.image = Self.meetingIcon(elapsed: Date().timeIntervalSince(started))
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private static func meetingIcon(elapsed: TimeInterval) -> NSImage {
        let clock = MeetingFormat.clock(elapsed)
        let textSize = Self.clockText(clock).size()
        let height: CGFloat = 18
        let wave: CGFloat = 13
        let width = (7 + wave + 4 + textSize.width + 8).rounded(.up)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2).fill()
            let waveRect = NSRect(x: 7, y: (height - wave) / 2, width: wave, height: wave)
            let path = NSBezierPath(cgPath: DictationWave.cgPath(in: waveRect, amplitude: 1))
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.white.setStroke()
            path.stroke()
            // Made again here, as the drawing may run on another thread: only the string and the sizes cross.
            Self.clockText(clock).draw(at: NSPoint(x: 7 + wave + 4, y: (height - textSize.height) / 2))
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "OmanAI, recording a meeting, \(clock)"
        return image
    }

    nonisolated private static func clockText(_ clock: String) -> NSAttributedString {
        NSAttributedString(string: clock, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
    }
}
