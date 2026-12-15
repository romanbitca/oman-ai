import AppKit
import ApplicationServices
import AVFoundation
import OmanCore
import ServiceManagement

@MainActor
public final class MacSystemBridge: SystemBridging {
    private static let pollInterval = Duration.milliseconds(10)
    private static let activationTimeout = Duration.milliseconds(400)
    private static let keyWindowSettle = Duration.milliseconds(120)

    private let clipboard = ClipboardRoute(
        pasteboard: .general,
        postCopy: KeyEvents.postCopy,
        postPaste: KeyEvents.postPaste
    )
    private let hotKeys = GlobalHotKeys()
    private let modifierKeys = ModifierKeyMonitor()
    private let outputMute = OutputMute()
    // CoreFoundation's equality is how two Accessibility references are compared.
    private var insertionTarget = InsertionTarget<AXUIElement> { CFEqual($0, $1) }
    /// Apps asked to report what has the cursor while words wait, each once, and those whose support OmanAI switched
    /// on, to switch back off.
    private var focusReportingAsked: Set<pid_t> = []
    /// The field a dictation just went into, read again while OmanAI watches for fixes.
    private var watched: (element: AXUIElement, processID: pid_t)?
    private var focusReportingSwitchedOn: Set<pid_t> = []

    public init() {}

    // MARK: Appearance and shortcuts

    public func setAppearance(_ mode: AppearanceMode) {
        switch mode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    public var onGlobalShortcut: (@MainActor (ShortcutAction) -> Void)? {
        get { hotKeys.onTrigger }
        set { hotKeys.onTrigger = newValue }
    }

    public var onGlobalShortcutReleased: (@MainActor (ShortcutAction) -> Void)? {
        get { hotKeys.onRelease }
        set { hotKeys.onRelease = newValue }
    }

    @discardableResult
    public func registerGlobalShortcuts(_ shortcuts: [ShortcutAction: KeyCombo]) -> Set<ShortcutAction> {
        hotKeys.register(shortcuts)
    }

    public func suspendGlobalShortcuts() {
        hotKeys.unregisterAll()
    }

    @discardableResult
    public func setTemporaryShortcut(_ combo: KeyCombo?, for action: ShortcutAction) -> Bool {
        hotKeys.setTemporary(combo, for: action)
    }

    public var onModifierKey: (@MainActor (ModifierKeyEvent) -> Void)? {
        get { modifierKeys.onEvent }
        set { modifierKeys.onEvent = newValue }
    }

    public func watchModifierKeys(_ chords: Set<ModifierChord>) {
        modifierKeys.watch(chords)
    }

    // MARK: Dictation

    public func playSound(_ sound: DictationSound) {
        let name = switch sound {
        case .start: "Tink"
        case .finish: "Pop"
        }
        NSSound(named: NSSound.Name(name))?.play()
    }

    public func setOutputMuted(_ muted: Bool) {
        outputMute.setMuted(muted)
    }

    public func pressReturn(withCommand: Bool) {
        KeyEvents.postReturn(command: withCommand)
    }

    // MARK: Permissions

    public var isAccessibilityGranted: Bool { AXIsProcessTrusted() }

    public func requestAccessibility() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public var isScreenCaptureGranted: Bool { CGPreflightScreenCaptureAccess() }

    public func requestScreenCapture() {
        CGRequestScreenCaptureAccess()
    }

    public var microphoneAccess: MicrophoneAccess {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    public func requestMicrophoneAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    public func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    public var frontmostApp: SourceApp? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        return SourceApp(
            name: front.localizedName ?? front.bundleIdentifier ?? "App",
            bundleID: front.bundleIdentifier,
            processID: front.processIdentifier
        )
    }

    public var isLaunchAtLoginEnabled: Bool { SMAppService.mainApp.status == .enabled }

    public func setLaunchAtLogin(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    // MARK: Selection

    public func rememberFocus(in app: SourceApp) {
        guard AXIsProcessTrusted() else { return }
        insertionTarget.remember(SelectionReader.focusedElement(processID: app.processID), processID: app.processID)
    }

    public func captureSelection() async -> SelectionCapture {
        // Whatever was remembered belongs to an earlier panel.
        insertionTarget.remember(nil, processID: 0)
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            return SelectionCapture(app: nil, text: nil)
        }
        let app = SourceApp(
            name: front.localizedName ?? "App",
            bundleID: front.bundleIdentifier,
            processID: front.processIdentifier
        )
        guard AXIsProcessTrusted() else {
            return SelectionCapture(app: app, text: nil)
        }
        let focused = SelectionReader.focusedElement(processID: front.processIdentifier)
        insertionTarget.remember(focused, processID: front.processIdentifier)
        let text = await readSelection(focused: focused, bundleID: front.bundleIdentifier)
        return SelectionCapture(app: app, text: SelectionComparison.nonBlank(text))
    }

    public func replaceSelection(expected: String, with text: String, in app: SourceApp) async -> InsertOutcome {
        guard AXIsProcessTrusted() else { return .permissionMissing }
        guard await ensureFrontmost(app) else { return .sourceUnavailable }
        await Waiting.pause(Self.keyWindowSettle)

        let focused = SelectionReader.focusedElement(processID: app.processID)
        guard let current = await readSelection(focused: focused, bundleID: app.bundleID),
              SelectionComparison.matches(current, expected)
        else {
            return .selectionChanged
        }
        await clipboard.paste(text)
        return .inserted
    }

    public func takeBack(_ pasted: String, with text: String, in app: SourceApp) async -> InsertOutcome {
        guard AXIsProcessTrusted() else { return .permissionMissing }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processID else { return .focusMoved }
        guard let focused = SelectionReader.focusedElement(processID: app.processID),
              SelectionReader.selectTextBeforeCursor(pasted, in: focused)
        else {
            return .selectionChanged
        }
        await Waiting.pause(Self.keyWindowSettle)
        await clipboard.paste(text)
        return .inserted
    }

    public func watchField(in app: SourceApp) async -> String? {
        watched = nil
        guard AXIsProcessTrusted(),
              !SensitiveApps.isTerminal(bundleID: app.bundleID), !SensitiveApps.forwardsKeys(bundleID: app.bundleID)
        else {
            return nil
        }
        let processID = app.processID
        let reading = await Task.detached { () -> FieldReading? in
            guard let focused = SelectionReader.focusedElement(processID: processID),
                  let text = SelectionReader.fieldText(of: focused)
            else {
                return nil
            }
            return FieldReading(element: focused, text: text)
        }.value
        guard let reading else { return nil }
        watched = (reading.element, processID)
        return reading.text
    }

    public func watchedField() async -> WatchedField? {
        guard let (element, processID) = watched, AXIsProcessTrusted() else { return nil }
        let isFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == processID
        let field = FieldReading(element: element, text: "")
        let reading = await Task.detached { () -> WatchedField? in
            let element = field.element
            guard let text = SelectionReader.fieldText(of: element) else { return nil }
            let focused = isFront ? SelectionReader.focusedElement(processID: processID) : nil
            return WatchedField(text: text, hasFocus: focused.map { CFEqual($0, element) } ?? false)
        }.value
        if reading == nil { watched = nil }
        return reading
    }

    public func stopWatchingField() {
        watched = nil
    }

    public func insertAtCursor(_ text: String, in app: SourceApp?) async -> InsertOutcome {
        guard AXIsProcessTrusted() else { return .permissionMissing }
        if let app {
            guard await ensureFrontmost(app) else { return .sourceUnavailable }
        } else {
            guard let front = NSWorkspace.shared.frontmostApplication,
                  front.processIdentifier != ProcessInfo.processInfo.processIdentifier
            else {
                return .sourceUnavailable
            }
        }
        await Waiting.pause(Self.keyWindowSettle)
        if let app {
            let focused = SelectionReader.focusedElement(processID: app.processID)
            guard insertionTarget.confirm(focused, processID: app.processID) else { return .focusMoved }
        }
        await clipboard.paste(text)
        return .inserted
    }

    public func textFocus() async -> TextFocus {
        // OmanAI's own windows take no dictation, so with one of them in front there is nowhere to paste.
        guard let app = frontmostApp else { return .cannotTakeText }
        // Without the permission nothing can be read, and the paste then says what is missing.
        guard AXIsProcessTrusted() else { return .unknown }
        // Terminals, remote desktops and virtual machines take a paste whatever their focus looks like from here.
        if SensitiveApps.isTerminal(bundleID: app.bundleID) || SensitiveApps.forwardsKeys(bundleID: app.bundleID) {
            return .unknown
        }
        let processID = app.processID
        // Away from the main thread, so an app that is slow to answer never holds up the pill or the menu bar.
        return await Task.detached { SelectionReader.textFocus(processID: processID) }.value
    }

    @discardableResult
    public func switchOnFocusReporting() async -> Bool {
        guard let app = frontmostApp, AXIsProcessTrusted(), !focusReportingAsked.contains(app.processID) else {
            return false
        }
        focusReportingAsked.insert(app.processID)
        // Never asked anything, as in `textFocus()`.
        if SensitiveApps.isTerminal(bundleID: app.bundleID) || SensitiveApps.forwardsKeys(bundleID: app.bundleID) {
            return false
        }
        let processID = app.processID
        let switchedOn = await Task.detached {
            SelectionReader.switchOnManualAccessibility(processID: processID)
        }.value
        if switchedOn {
            focusReportingSwitchedOn.insert(processID)
        }
        return switchedOn
    }

    public func switchOffFocusReporting() {
        let apps = focusReportingSwitchedOn
        focusReportingAsked.removeAll()
        focusReportingSwitchedOn.removeAll()
        guard !apps.isEmpty else { return }
        Task.detached {
            for processID in apps {
                SelectionReader.switchOffManualAccessibility(processID: processID)
            }
        }
    }

    // MARK: Clipboard

    public func copyToClipboard(_ text: String) {
        clipboard.copy(text)
    }

    /// A running app with that name first, since it is the one that was dictated into, then the usual folders.
    public func applicationURL(named name: String) -> URL? {
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == name })?.bundleURL {
            return running
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = [
            "/Applications", "/System/Applications", "\(home)/Applications", "/System/Applications/Utilities",
            "/Applications/Utilities", "/System/Library/CoreServices", "/System/Library/CoreServices/Applications",
        ]
        for folder in folders {
            let path = "\(folder)/\(name).app"
            if FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    public var hasClipboardText: Bool { clipboard.offersText }

    public func clipboardText() -> String? {
        SelectionComparison.nonBlank(clipboard.text())
    }

    // MARK: Screen

    public func captureWindow(of app: SourceApp) async throws -> ScreenshotAttachment {
        try await WindowCapture.captureFrontWindow(ofProcess: app.processID)
    }

    // MARK: Private

    private func readSelection(focused: AXUIElement?, bundleID: String?) async -> String? {
        switch SelectionReader.read(focused) {
        case .selected(let text):
            return text
        case .secure, .noSelection:
            return nil
        case .unavailable:
            // A synthetic ⌘C is not sent to apps where it can do more than copy.
            guard !SensitiveApps.skipsSyntheticCopy(bundleID: bundleID) else { return nil }
            return await clipboard.copySelection()
        }
    }

    private func ensureFrontmost(_ app: SourceApp) async -> Bool {
        if isFrontmost(app) { return true }
        guard let running = NSRunningApplication(processIdentifier: app.processID) else { return false }
        running.activate(options: [])
        return await Waiting.poll(every: Self.pollInterval, for: Self.activationTimeout) { isFrontmost(app) }
    }

    private func isFrontmost(_ app: SourceApp) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processID
    }
}

/// A field and its text, read away from the main thread. An AXUIElement may be used from any thread.
private struct FieldReading: @unchecked Sendable {
    let element: AXUIElement
    let text: String
}
