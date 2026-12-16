import AppKit
import CoreGraphics
import Foundation
import ImageIO
import OmanCore
import ScreenCaptureKit
import Vision

/// Takes pictures of a call's window during a meeting and reads their text with Vision, all on the Mac. A call app's
/// largest window is its call; in a browser, the window whose title shows the meeting.
public struct CallWindowLooker: CallWindowLooking {
    private static let maxLongEdgePixels = 1920
    private static let jpegQuality = 0.7

    public init() {}

    public var canLook: Bool { CGPreflightScreenCaptureAccess() }

    public func look(at call: DetectedCall) async throws -> ScreenLook? {
        guard canLook else { return nil }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        guard let windowID = Self.callWindowID(in: windows, for: call, bundleID: Self.bundleID(ofProcess:)) else {
            return nil
        }
        let content = try await SCShareableContent.current
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else { return nil }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = Double(filter.pointPixelScale)
        let size = WindowCapture.scaledSize(
            width: window.frame.width * scale, height: window.frame.height * scale, maxLongEdge: Self.maxLongEdgePixels
        )
        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        guard let jpeg = WindowCapture.jpegData(from: image, quality: Self.jpegQuality) else { return nil }
        return ScreenLook(jpeg: jpeg, text: try Self.text(in: image))
    }

    public func text(inJPEG jpeg: Data) async throws -> String {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return "" }
        return try Self.text(in: image)
    }

    /// The window to picture, front to back as `CGWindowListCopyWindowInfo` lists them: for a browser, the first
    /// whose title is the meeting; for a call app, its largest. In Zoom, only its meeting window: none while that is
    /// minimized or gone, as its home window, with the person's calendar and chats, isn't the call.
    static func callWindowID(
        in windows: [[String: Any]],
        for call: DetectedCall,
        bundleID: (pid_t) -> String?
    ) -> CGWindowID? {
        var best: (id: CGWindowID, area: Double)?
        for window in windows {
            guard window["kCGWindowLayer"] as? Int == 0,
                  let id = window["kCGWindowNumber"] as? CGWindowID,
                  let pid = window["kCGWindowOwnerPID"] as? pid_t,
                  let bundle = bundleID(pid), belongs(bundle, to: call)
            else { continue }
            let area = Self.area(of: window)
            guard area >= 200 * 150 else { continue }
            if CallApps.browser(forBundleID: bundle) != nil {
                let title = window["kCGWindowName"] as? String ?? ""
                if CallApps.meeting(inWindowTitle: title) != nil { return id }
                continue
            }
            if let titles = CallApps.callWindowTitles(of: call.app) {
                let title = (window["kCGWindowName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard titles.contains(title) else { continue }
            }
            if best == nil || area > best?.area ?? 0 { best = (id, area) }
        }
        return best?.id
    }

    /// Whether a window's app is the call's: its own, or the browser whose helpers play the call.
    static func belongs(_ bundle: String, to call: DetectedCall) -> Bool {
        if call.soundSources.contains(where: { bundle.hasPrefix($0) }) { return true }
        guard let browser = CallApps.browser(forBundleID: bundle) else { return false }
        return call.soundSources.contains { CallApps.browser(forBundleID: $0) == browser }
    }

    private static func area(of window: [String: Any]) -> Double {
        guard let bounds = window["kCGWindowBounds"] as? [String: Any],
              let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double else { return 0 }
        return width * height
    }

    private static func bundleID(ofProcess pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    /// The lines Vision reads, top to bottom.
    static func text(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
