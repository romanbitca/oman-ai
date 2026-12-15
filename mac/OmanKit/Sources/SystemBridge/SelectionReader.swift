import ApplicationServices
import OmanCore

enum AccessibilityReading: Equatable {
    case secure
    case selected(String)
    case noSelection
    case unavailable

    private static let secureTextField = "AXSecureTextField"

    static func isSecure(role: String?, subrole: String?) -> Bool {
        role == secureTextField || subrole == secureTextField
    }

    static func classify(selectedText: String?, selectedRangeLength: Int?) -> AccessibilityReading {
        if let selectedText, !selectedText.isEmpty {
            return .selected(selectedText)
        }
        if selectedRangeLength == 0 {
            return .noSelection
        }
        return .unavailable
    }
}

enum SelectionReader {
    // The default is six seconds, which would freeze the menu bar click on a hung app.
    private static let messagingTimeoutSeconds: Float = 0.25

    /// Nil when the app doesn't say what has keyboard focus, as Electron apps don't.
    static func focusedElement(processID: pid_t) -> AXUIElement? {
        let application = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(application, messagingTimeoutSeconds)
        guard let focused = element(of: application, attribute: "AXFocusedUIElement") else {
            return nil
        }
        AXUIElementSetMessagingTimeout(focused, messagingTimeoutSeconds)
        return focused
    }

    static func read(_ focused: AXUIElement?) -> AccessibilityReading {
        guard let focused else { return .unavailable }

        if AccessibilityReading.isSecure(
            role: string(of: focused, attribute: "AXRole"),
            subrole: string(of: focused, attribute: "AXSubrole")
        ) {
            return .secure
        }
        return AccessibilityReading.classify(
            selectedText: string(of: focused, attribute: "AXSelectedText"),
            selectedRangeLength: rangeLength(of: focused, attribute: "AXSelectedTextRange")
        )
    }

    /// Whether what has keyboard focus in the app takes text. An app that answers that nothing has focus can't be
    /// told from an Electron app, which answers the same while its own field has the cursor, so neither is sure.
    static func textFocus(processID: pid_t) -> TextFocus {
        guard let focused = focusedElement(processID: processID) else { return .unknown }
        return TextFocusRules.classify(
            role: string(of: focused, attribute: "AXRole"),
            subrole: string(of: focused, attribute: "AXSubrole"),
            valueIsSettable: isSettable(focused, attribute: "AXValue"),
            hasTextRange: rangeLength(of: focused, attribute: "AXSelectedTextRange") != nil
        )
    }

    /// The text of a field that takes text, unless it is a password field or too long to compare.
    static func fieldText(of element: AXUIElement) -> String? {
        let role = string(of: element, attribute: "AXRole")
        let subrole = string(of: element, attribute: "AXSubrole")
        guard !AccessibilityReading.isSecure(role: role, subrole: subrole),
              let text = string(of: element, attribute: "AXValue"), text.utf16.count <= 200_000
        else {
            return nil
        }
        return text
    }

    /// The switch Electron offers apps that assist the person, as screen readers do.
    private static let manualAccessibility = "AXManualAccessibility"

    /// Electron apps keep their accessibility support off until something asks for it, and say nothing of what has
    /// the cursor meanwhile. This switches it on only where it reads as off, so support that a screen reader or
    /// another tool switched on is never touched, and an app without the switch is left alone.
    static func switchOnManualAccessibility(processID: pid_t) -> Bool {
        let application = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(application, messagingTimeoutSeconds)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, manualAccessibility as CFString, &value) == .success,
              let isOn = value as? Bool, !isOn
        else {
            return false
        }
        return AXUIElementSetAttributeValue(application, manualAccessibility as CFString, kCFBooleanTrue) == .success
    }

    static func switchOffManualAccessibility(processID: pid_t) {
        let application = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(application, messagingTimeoutSeconds)
        _ = AXUIElementSetAttributeValue(application, manualAccessibility as CFString, kCFBooleanFalse)
    }

    private static func isSettable(_ element: AXUIElement, attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success else {
            return false
        }
        return settable.boolValue
    }

    private static func value(of element: AXUIElement, attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private static func string(of element: AXUIElement, attribute: String) -> String? {
        value(of: element, attribute: attribute) as? String
    }

    private static func element(of parent: AXUIElement, attribute: String) -> AXUIElement? {
        guard let value = value(of: parent, attribute: attribute),
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }
        // CoreFoundation types cannot be checked with as?; the type ID was verified above.
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    /// Selects the `text` just before the cursor, when the cursor sits right after it with nothing selected:
    /// the words OmanAI just pasted, with nothing typed since. False when the field can't say or something moved.
    static func selectTextBeforeCursor(_ text: String, in element: AXUIElement) -> Bool {
        guard let value = string(of: element, attribute: kAXValueAttribute),
              let range = range(of: element, attribute: kAXSelectedTextRangeAttribute),
              range.length == 0
        else {
            return false
        }
        // Accessibility counts in UTF-16 units, as NSString does.
        let field = value as NSString
        let length = (text as NSString).length
        let start = range.location - length
        guard start >= 0, range.location <= field.length,
              field.substring(with: NSRange(location: start, length: length)) == text
        else {
            return false
        }
        var selection = CFRange(location: start, length: length)
        guard let wanted = AXValueCreate(.cfRange, &selection) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, wanted) == .success
    }

    private static func range(of element: AXUIElement, attribute: String) -> CFRange? {
        guard let value = value(of: element, attribute: attribute),
              CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        // CoreFoundation types cannot be checked with as?; the type ID was verified above.
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range) else { return nil }
        return range
    }

    private static func rangeLength(of element: AXUIElement, attribute: String) -> Int? {
        guard let value = value(of: element, attribute: attribute),
              CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        // CoreFoundation types cannot be checked with as?; the type ID was verified above.
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range) else { return nil }
        return range.length
    }
}
