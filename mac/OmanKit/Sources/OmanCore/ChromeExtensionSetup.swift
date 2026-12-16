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
    ]
}

/// Sets up OmanAI's Chrome extension: the manifest that lets the browsers start OmanAI's helper, and a copy of the
/// extension's folder that stays put across updates, to load by hand in the browser's Extensions page.
public struct ChromeExtensionSetup: Sendable {
    /// The extension's id, fixed by the public key in its manifest.json, for a copy loaded by hand.
    public static let extensionIDs = ["eiopiopdklpnodiceiooakjabdicdiil"]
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

    /// The Chromium browsers that have been opened on this Mac.
    public func browsers() -> [ChromiumBrowser] {
        ChromiumBrowser.known.filter { browser in
            var isFolder: ObjCBool = false
            let path = support.appendingPathComponent(browser.folder).path
            return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
        }
    }

    func manifestURL(_ browser: ChromiumBrowser) -> URL {
        support.appendingPathComponent(browser.folder).appendingPathComponent("NativeMessagingHosts")
            .appendingPathComponent(Self.manifestName)
    }

    func manifest() throws -> Data {
        let object: [String: Any] = [
            "name": MeetHost.name,
            "description": "OmanAI keeps who Google Meet shows speaking, for its meeting transcripts.",
            "path": helper.path,
            "type": "stdio",
            "allowed_origins": Self.extensionIDs.map { "chrome-extension://\($0)/" },
        ]
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    /// Writes the helper's manifest for every browser found and copies the extension's folder. Returns the browsers.
    @discardableResult
    public func install() throws -> [ChromiumBrowser] {
        let found = browsers()
        let data = try manifest()
        for browser in found {
            let url = manifestURL(browser)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        try copyExtension()
        return found
    }

    /// When OmanAI starts: once set up, the copy and the manifests follow this OmanAI, which may have moved or been
    /// updated. A browser opened for the first time since gets its manifest too. Before set up, nothing is written.
    public func refresh() {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        guard let data = try? manifest() else { return }
        for browser in browsers() {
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
    }

    private func version(in folder: URL) -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object["version"] as? String
    }
}
