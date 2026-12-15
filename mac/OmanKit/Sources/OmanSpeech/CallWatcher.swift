#if os(macOS)
import AppKit
import ApplicationServices
import Foundation
import OmanCore

/// Notices calls from which apps use the microphone: a call app such as Zoom or Teams whenever it does, and a
/// browser while one of its windows shows Google Meet or Teams. It looks every two seconds, which costs next to
/// nothing, and reads window titles through Accessibility only while a browser uses the microphone.
@MainActor
public final class CallWatcher: CallWatching {
    public var onChange: (@MainActor (DetectedCall?) -> Void)?
    private var current: DetectedCall?
    private var task: Task<Void, Never>?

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
    }

    private func look() {
        guard #available(macOS 14.4, *) else { return }
        let listening = AudioProcesses.all().filter(\.isUsingInput)
        var call: DetectedCall?
        if let current, listening.contains(where: { process in
            current.soundSources.contains { process.bundleID.hasPrefix($0) }
        }) {
            // A call goes on while its app uses the microphone, whatever its window shows now: in a browser the
            // window's title is the tab in front, which may be another page.
            call = current
            if current.title == nil, let found = Self.findCall(in: listening), found.app == current.app, found.title != nil {
                call = found
            }
        } else {
            call = Self.findCall(in: listening)
        }
        guard call != current else { return }
        current = call
        onChange?(call)
    }

    @available(macOS 14.4, *)
    private static func findCall(in listening: [AudioProcesses.Process]) -> DetectedCall? {
        // A call app is in a call whenever it uses the microphone.
        for process in listening {
            guard let match = CallApps.callApp(forBundleID: process.bundleID) else { continue }
            let named = windowTitles(ofAppsStartingWith: match.bundlePrefix).lazy
                .compactMap { CallApps.meeting(inWindowTitle: $0) }
                .first { $0.app == match.app && $0.title != nil }
            return DetectedCall(app: match.app, title: named?.title, soundSources: [match.bundlePrefix])
        }
        // A browser is, while one of its windows shows a meeting.
        for process in listening {
            guard let browser = CallApps.browser(forBundleID: process.bundleID) else { continue }
            for title in windowTitles(ofAppsStartingWith: browser) {
                guard let meeting = CallApps.meeting(inWindowTitle: title) else { continue }
                let sources = browser == "com.apple.Safari" ? [CallApps.safariSound] : [browser]
                return DetectedCall(app: meeting.app, title: meeting.title, soundSources: sources)
            }
        }
        return nil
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
            var windows: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windows) == .success,
                  let list = windows as? [AXUIElement]
            else { continue }
            for window in list {
                var title: CFTypeRef?
                if AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title) == .success,
                   let text = title as? String, !text.isEmpty {
                    titles.append(text)
                }
            }
        }
        return titles
    }
}
#endif
