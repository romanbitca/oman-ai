import ApplicationServices
import CoreGraphics
import Foundation

/// Which of this app's menu bar items macOS shows. macOS 27 hides the items that don't fit beside a MacBook's notch,
/// behind a "«" button, and their frames can still look on screen. It leaves them out of the app's Accessibility list
/// of its menu bar items, so that list tells.
public enum MenuBarItems {
    /// Where this app's items that macOS shows lie across the screen, in points from the left. Nil when it can't be
    /// told: without Accessibility, or when none is listed, which an older macOS may do for items it shows. Call it
    /// off the main thread, as the main thread answers it.
    public static func shownSpans() -> [ClosedRange<CGFloat>]? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(getpid())
        AXUIElementSetMessagingTimeout(app, 1)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &bar) == .success, let bar,
              CFGetTypeID(bar) == AXUIElementGetTypeID()
        else { return nil }
        // CoreFoundation types cannot be checked with as?; the type ID was verified above.
        let element = unsafeDowncast(bar, to: AXUIElement.self)
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
              let items = children as? [AXUIElement]
        else { return nil }
        let spans = items.compactMap { item -> ClosedRange<CGFloat>? in
            guard let position = point(of: item, kAXPositionAttribute), let size = size(of: item), size.width > 0
            else { return nil }
            return position.x...(position.x + size.width)
        }
        return spans.isEmpty ? nil : spans
    }

    /// Whether an item whose window is `frame` is among those shown: one centred where it is, about as wide. A hidden
    /// item's window may lie across a shown one.
    public static func isShown(_ frame: CGRect, among spans: [ClosedRange<CGFloat>]) -> Bool {
        spans.contains { span in
            let middle = (span.lowerBound + span.upperBound) / 2
            let width = span.upperBound - span.lowerBound
            return abs(middle - frame.midX) <= 6 && abs(width - frame.width) <= 24
        }
    }

    private static func point(of element: AXUIElement, _ attribute: String) -> CGPoint? {
        guard let value = axValue(of: element, attribute) else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value, .cgPoint, &point) ? point : nil
    }

    private static func size(of element: AXUIElement) -> CGSize? {
        guard let value = axValue(of: element, kAXSizeAttribute) else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value, .cgSize, &size) ? size : nil
    }

    private static func axValue(of element: AXUIElement, _ attribute: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        // CoreFoundation types cannot be checked with as?; the type ID was verified above.
        return unsafeDowncast(value, to: AXValue.self)
    }
}
