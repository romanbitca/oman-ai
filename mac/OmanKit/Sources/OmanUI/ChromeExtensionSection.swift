#if os(macOS)
import AppKit
import Foundation
import OmanCore
import SwiftUI

/// Where the Chrome extension stands on this Mac, as Settings › Meetings says it.
enum ChromeExtensionState: Equatable {
    case notInstalled
    /// Set up, but the browser hasn't started OmanAI's helper yet: it still has to be loaded by hand.
    case waitingToLoad
    case installed(lastHeard: Date)

    static func of(isSetUp: Bool, lastHeard: Date?) -> ChromeExtensionState {
        if let lastHeard { return .installed(lastHeard: lastHeard) }
        return isSetUp ? .waitingToLoad : .notInstalled
    }

    func detail(now: Date = Date()) -> String {
        switch self {
        case .notInstalled: "Not installed."
        case .waitingToLoad: "Set up. The browser still has to load it."
        case .installed(let lastHeard): "Installed, last heard from \(Self.relative(lastHeard, now: now))."
        }
    }

    /// Under the row: what the extension does, or how to finish loading it.
    var footer: String {
        switch self {
        case .notInstalled, .installed:
            "Puts names on Speaker 1, 2, 3 in Google Meet and Teams on the web, and tells OmanAI when a screen is "
                + "shared. Nothing leaves this Mac."
        case .waitingToLoad:
            "To finish, open the browser's Extensions page, turn on Developer mode, click Load unpacked and choose "
                + "the Chrome Extension folder Finder shows. In Firefox, open about:debugging, This Firefox, Load "
                + "Temporary Add-on, and choose manifest.json in the Firefox Extension folder."
        }
    }

    static func relative(_ date: Date, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .full
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }

    var button: String {
        switch self {
        case .notInstalled: "Add to Chrome…"
        case .waitingToLoad: "Show Folder"
        case .installed: "Set Up Again…"
        }
    }
}

/// Settings › Meetings › Calendar & Names › Who is speaking: writes the helper's manifest for the Chromium
/// browsers on this Mac, copies the extension where it can be loaded by hand, and shows it in Finder beside the
/// browser's Extensions page.
struct ChromeExtensionSection: View {
    @State private var state = ChromeExtensionState.notInstalled
    @State private var problem: String?

    private let setup = ChromeExtensionSetup.standard()
    private let log = MeetSpeechLog.standard

    var body: some View {
        Section {
            LabeledContent {
                Button(state.button) { act() }
            } label: {
                Text("Chrome extension")
                Text(state.detail())
            }
            .task {
                // The extension says hello as soon as it's loaded, so the row turns to Installed while Settings
                // is open.
                while !Task.isCancelled {
                    state = .of(isSetUp: setup.isSetUp, lastHeard: log.lastHeard())
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            if let problem {
                SettingsError(text: problem)
            }
        } header: {
            Text("Who is speaking")
        } footer: {
            Text(state.footer)
        }
    }

    private func act() {
        problem = nil
        if state != .waitingToLoad {
            do {
                let browsers = try setup.install()
                if browsers.isEmpty {
                    problem = "No Chrome or other Chromium browser was found on this Mac. Open one once, then try again."
                    return
                }
            } catch {
                problem = "The extension couldn't be set up: \(error.localizedDescription)"
                return
            }
        }
        state = .of(isSetUp: setup.isSetUp, lastHeard: log.lastHeard())
        NSWorkspace.shared.activateFileViewerSelecting([setup.folder])
        if let browser = Self.browserApp(), let extensions = URL(string: "chrome://extensions") {
            NSWorkspace.shared.open([extensions], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    static let chromiumBundles: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "org.chromium.Chromium", "company.thebrowser.Browser", "company.thebrowser.dia", "com.ardia.browser",
        "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
        "ai.perplexity.comet", "com.pushplaylabs.sidekick",
    ]

    /// The default browser when it's a Chromium one, or else Google Chrome when it's installed.
    static func browserApp() -> URL? {
        if let web = URL(string: "https://meet.google.com"),
           let app = NSWorkspace.shared.urlForApplication(toOpen: web),
           let id = Bundle(url: app)?.bundleIdentifier, chromiumBundles.contains(id) {
            return app
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")
    }
}
#endif
