import Foundation

/// A Chromium browser on this Mac, by where it keeps its data in Application Support.
public struct ChromiumBrowser: Equatable, Sendable {
    public let name: String
    /// Its data folder, relative to Application Support. The helper's manifest goes in NativeMessagingHosts there.
    public let folder: String

    public init(name: String, folder: String) {
        self.name = name
        self.folder = folder
    }

    public static let known: [ChromiumBrowser] = [
        ChromiumBrowser(name: "Google Chrome", folder: "Google/Chrome"),
        ChromiumBrowser(name: "Chrome Beta", folder: "Google/Chrome Beta"),
        ChromiumBrowser(name: "Chrome Dev", folder: "Google/Chrome Dev"),
        ChromiumBrowser(name: "Chrome Canary", folder: "Google/Chrome Canary"),
        ChromiumBrowser(name: "Chromium", folder: "Chromium"),
        ChromiumBrowser(name: "Arc", folder: "Arc/User Data"),
        ChromiumBrowser(name: "Dia", folder: "Dia/User Data"),
        ChromiumBrowser(name: "Ardia", folder: "com.ardia.browser/Chromium"),
        ChromiumBrowser(name: "Brave", folder: "BraveSoftware/Brave-Browser"),
        ChromiumBrowser(name: "Microsoft Edge", folder: "Microsoft Edge"),
        ChromiumBrowser(name: "Edge Beta", folder: "Microsoft Edge Beta"),
        ChromiumBrowser(name: "Edge Dev", folder: "Microsoft Edge Dev"),
        ChromiumBrowser(name: "Edge Canary", folder: "Microsoft Edge Canary"),
        ChromiumBrowser(name: "Vivaldi", folder: "Vivaldi"),
        ChromiumBrowser(name: "Opera", folder: "com.operasoftware.Opera"),
        ChromiumBrowser(name: "Opera GX", folder: "com.operasoftware.OperaGX"),
        ChromiumBrowser(name: "Comet", folder: "Comet"),
        ChromiumBrowser(name: "Sidekick", folder: "Sidekick"),
        ChromiumBrowser(name: "Thorium", folder: "Thorium"),
        ChromiumBrowser(name: "Whale", folder: "Naver/Whale"),
        ChromiumBrowser(name: "Yandex", folder: "Yandex/YandexBrowser"),
    ]

    /// Firefox and the browsers built on it, which read the helper's manifest from a folder of their own and need
    /// the extension in Firefox's form.
    public static let firefoxFamily: [ChromiumBrowser] = [
        ChromiumBrowser(name: "Firefox", folder: "Mozilla"),
        ChromiumBrowser(name: "Zen", folder: "zen"),
        ChromiumBrowser(name: "LibreWolf", folder: "LibreWolf"),
        ChromiumBrowser(name: "Waterfox", folder: "Waterfox"),
    ]
}

/// Sets up OmanAI's Chrome extension: the manifest that lets the browsers start OmanAI's helper, and a copy of the
/// extension's folder that stays put across updates, to load by hand in the browser's Extensions page.
public struct ChromeExtensionSetup: Sendable {
    /// The extension's ids: first the one fixed by the public key in its manifest.json, for a copy loaded by hand,
    /// then the one the Chrome Web Store gave its copy (docs/WEBSTORE.md).
    public static let extensionIDs = ["eiopiopdklpnodiceiooakjabdicdiil", "agijkgcmlihbfpmnjknhmkljfdjdgmam"]
    /// The extension's id in Firefox, from browser_specific_settings in its Firefox manifest.
    public static let firefoxID = "meet@oman-ai.romanbitca.com"
    static let manifestName = "\(MeetHost.name).json"

    /// ~/Library/Application Support.
    public let support: URL
    /// The helper inside OmanAI.app that Chrome starts.
    public let helper: URL
    /// The extension's folder inside OmanAI.app.
    public let bundled: URL?

    public init(support: URL, helper: URL, bundled: URL?) {
        self.support = support
        self.helper = helper
        self.bundled = bundled
    }

    /// For this copy of OmanAI.
    public static func standard(bundle: Bundle = .main) -> ChromeExtensionSetup {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return ChromeExtensionSetup(
            support: support,
            helper: bundle.bundleURL.appendingPathComponent("Contents/MacOS/omanai-chrome"),
            bundled: bundle.url(forResource: "ChromeExtension", withExtension: nil)
        )
    }

    /// Where the extension is copied, to be loaded by hand.
    public var folder: URL {
        support.appendingPathComponent("oman/Chrome Extension", isDirectory: true)
    }

    /// Where the extension is copied in Firefox's form, to be loaded in Firefox.
    public var firefoxFolder: URL {
        support.appendingPathComponent("oman/Firefox Extension", isDirectory: true)
    }

    /// The Chromium browsers that have been opened on this Mac.
    public func browsers() -> [ChromiumBrowser] {
        ChromiumBrowser.known.filter(exists)
    }

    /// Firefox and its kin that have been opened on this Mac.
    public func firefoxBrowsers() -> [ChromiumBrowser] {
        ChromiumBrowser.firefoxFamily.filter(exists)
    }

    private func exists(_ browser: ChromiumBrowser) -> Bool {
        var isFolder: ObjCBool = false
        let path = support.appendingPathComponent(browser.folder).path
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
    }

    func manifestURL(_ browser: ChromiumBrowser) -> URL {
        support.appendingPathComponent(browser.folder).appendingPathComponent("NativeMessagingHosts")
            .appendingPathComponent(Self.manifestName)
    }

    func manifest(firefox: Bool = false) throws -> Data {
        var object: [String: Any] = [
            "name": MeetHost.name,
            "description": "OmanAI keeps who Google Meet and Teams show speaking, and screen shares, for its "
                + "meeting transcripts.",
            "path": helper.path,
            "type": "stdio",
        ]
        if firefox {
            object["allowed_extensions"] = [Self.firefoxID]
        } else {
            object["allowed_origins"] = Self.extensionIDs.map { "chrome-extension://\($0)/" }
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    /// Every browser found, with its manifest.
    private func manifests() throws -> [(ChromiumBrowser, Data)] {
        let chromium = try manifest()
        let firefox = try manifest(firefox: true)
        return browsers().map { ($0, chromium) } + firefoxBrowsers().map { ($0, firefox) }
    }

    /// Writes the helper's manifest for every browser found and copies the extension's folder. Returns the browsers.
    @discardableResult
    public func install() throws -> [ChromiumBrowser] {
        let found = try manifests()
        for (browser, data) in found {
            let url = manifestURL(browser)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        try copyExtension()
        return found.map(\.0)
    }

    /// When OmanAI starts: once set up, the copy and the manifests follow this OmanAI, which may have moved or been
    /// updated. A browser opened for the first time since gets its manifest too. Before set up, nothing is written.
    public func refresh() {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        guard let found = try? manifests() else { return }
        for (browser, data) in found {
            let url = manifestURL(browser)
            if (try? Data(contentsOf: url)) == data { continue }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        if version(in: folder) != bundled.flatMap(version(in:)) {
            try? copyExtension()
        }
    }

    /// Whether the extension was set up on this Mac.
    public var isSetUp: Bool { FileManager.default.fileExists(atPath: folder.path) }

    private func copyExtension() throws {
        guard let bundled else { return }
        let manager = FileManager.default
        try manager.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        if manager.fileExists(atPath: folder.path) { try manager.removeItem(at: folder) }
        try manager.copyItem(at: bundled, to: folder)
        if manager.fileExists(atPath: firefoxFolder.path) { try manager.removeItem(at: firefoxFolder) }
        try manager.copyItem(at: bundled, to: firefoxFolder)
        let manifestURL = firefoxFolder.appendingPathComponent("manifest.json")
        try Self.firefoxManifest(from: Data(contentsOf: manifestURL)).write(to: manifestURL, options: .atomic)
    }

    /// The extension's manifest in Firefox's form: a background script instead of a service worker, Firefox's id,
    /// and none of Chrome's own keys.
    static func firefoxManifest(from chrome: Data) throws -> Data {
        guard var object = try JSONSerialization.jsonObject(with: chrome) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        object["key"] = nil
        object["minimum_chrome_version"] = nil
        if let worker = (object["background"] as? [String: Any])?["service_worker"] as? String {
            object["background"] = ["scripts": [worker]]
        }
        object["browser_specific_settings"] = ["gecko": ["id": firefoxID, "strict_min_version": "128.0"]]
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    private func version(in folder: URL) -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object["version"] as? String
    }
}
