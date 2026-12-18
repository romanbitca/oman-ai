#if os(macOS)
import AppKit
import ApplicationServices
import Foundation
import OmanCore
import os

private let callLog = Logger(subsystem: "com.romanbitca.oman", category: "meetings")

/// Notices calls from which apps use the microphone: a call app such as Zoom or Teams whenever it does, and a
/// browser while one of its windows shows Google Meet or Teams, or else while OmanAI's extension, the calendar or
/// a long enough use of the microphone says it is in a call. It looks every two seconds, which costs next to
/// nothing, and reads window titles through Accessibility only while a browser uses the microphone.
@MainActor
public final class CallWatcher: CallWatching {
    public var onChange: (@MainActor (DetectedCall?) -> Void)?
    public var clues: (@MainActor () -> BrowserCallClues)?
    private var current: DetectedCall?
    private var task: Task<Void, Never>?
    /// When each browser using the microphone began to, without a break.
    private var listeningSince: [String: Date] = [:]

    public init() {}

    public func start() {
        guard task == nil, #available(macOS 14.4, *) else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.look()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
        current = nil
        listeningSince = [:]
    }

    private func look() {
        guard #available(macOS 14.4, *) else { return }
        let now = Date()
        let listening = AudioProcesses.all().filter(\.isUsingInput)
        let browsers = Set(listening.compactMap { CallApps.browser(forBundleID: $0.bundleID) })
        listeningSince = listeningSince.filter { browsers.contains($0.key) }
        for browser in browsers where listeningSince[browser] == nil { listeningSince[browser] = now }

        var call: DetectedCall?
        if let current, listening.contains(where: { process in
            current.soundSources.contains { process.bundleID.hasPrefix($0) }
        }) {
            // A call goes on while its app uses the microphone, whatever its window shows now: in a browser the
            // window's title is the tab in front, which may be another page. A surer word on it, or its name, is
            // taken when one comes.
            call = current
            let settled = current.title != nil && (current.evidence == .app || current.evidence == .window)
            if !settled, let found = findCall(in: listening, now: now), found.saysMore(than: current) {
                call = found
            }
        } else {
            call = findCall(in: listening, now: now)
        }
        guard call != current else { return }
        if let call {
            callLog.notice("Call in \(call.app.id, privacy: .public), by \(call.evidence.rawValue, privacy: .public)")
        } else {
            callLog.notice("The call ended")
        }
        current = call
        onChange?(call)
    }

    @available(macOS 14.4, *)
    private func findCall(in listening: [AudioProcesses.Process], now: Date) -> DetectedCall? {
        // A call app is in a call whenever it uses the microphone.
        for process in listening {
            guard let match = CallApps.callApp(forBundleID: process.bundleID) else { continue }
            let named = Self.windowTitles(ofAppsStartingWith: match.bundlePrefix).lazy
                .compactMap { CallApps.meeting(inWindowTitle: $0) }
                .first { $0.app == match.app && $0.title != nil }
            return DetectedCall(app: match.app, title: named?.title, soundSources: [match.bundlePrefix], evidence: .app)
        }
        // A browser is, while one of its windows shows a meeting, or something else says it is in one.
        var browsers: [String] = []
        for process in listening {
            guard let browser = CallApps.browser(forBundleID: process.bundleID), !browsers.contains(browser) else {
                continue
            }
            browsers.append(browser)
        }
        for browser in browsers {
            let sources = browser == "com.apple.Safari" ? [CallApps.safariSound] : [browser]
            for title in Self.windowTitles(ofAppsStartingWith: browser) {
                guard let meeting = CallApps.meeting(inWindowTitle: title) else { continue }
                return DetectedCall(app: meeting.app, title: meeting.title, soundSources: sources, evidence: .window)
            }
        }
        guard let browser = browsers.first else { return nil }
        let sources = browser == "com.apple.Safari" ? [CallApps.safariSound] : [browser]
        return BrowserCalls.call(
            in: .browser(named: Self.name(ofAppStartingWith: browser)),
            soundSources: sources,
            listeningFor: now.timeIntervalSince(listeningSince[browser] ?? now),
            now: now,
            clues: clues?() ?? BrowserCallClues()
        )
    }

    /// The name of the app whose bundle identifier begins with `prefix`, as the Dock shows it: "Safari".
    private static func name(ofAppStartingWith prefix: String) -> String {
        let app = NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && $0.bundleIdentifier?.hasPrefix(prefix) == true
        }
        return app?.localizedName ?? "Browser"
    }

    /// The titles of the windows of the apps whose bundle identifiers begin with `prefix`, through Accessibility.
    /// Empty when OmanAI isn't allowed to read them.
    private static func windowTitles(ofAppsStartingWith prefix: String) -> [String] {
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier?.hasPrefix(prefix) == true
        }
        var titles: [String] = []
        for app in apps {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            // A busy app doesn't hold OmanAI up.
            AXUIElementSetMessagingTimeout(element, 0.25)
            var windows: [AXUIElement] = []
            var list: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &list) == .success,
               let all = list as? [AXUIElement] {
                windows = all
            }
            // Some browsers list no windows while theirs is on another desktop, yet still say which is in front.
            if windows.isEmpty {
                for attribute in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
                    var value: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
                          let found = value, CFGetTypeID(found) == AXUIElementGetTypeID()
                    else { continue }
                    windows.append(unsafeDowncast(found, to: AXUIElement.self))
                }
            }
            for window in windows {
                var title: CFTypeRef?
                if AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title) == .success,
                   let text = title as? String, !text.isEmpty, !titles.contains(text) {
                    titles.append(text)
                }
            }
        }
        return titles
    }
}
#endif
