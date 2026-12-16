import AppKit
import OmanCore
import OmanUI

/// Holds the one line OmanAI shows by itself when a call starts, while the call is recorded, and when its transcript
/// is ready. It never takes the keyboard, so the call and whatever the person types in keep it.
final class MeetingCardWindow: NSPanel {
    init() {
        // .nonactivatingPanel must be set here: adding it after init does not update the window server.
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 160),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        // A window shadow would follow the window's edge, not the line's glass, which sits inside a margin.
        hasShadow = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Glass in a window that isn't key is drawn darker and flat, and this window is never key. See FloatingPanel.
    @objc var hasKeyAppearance: Bool { true }
}
