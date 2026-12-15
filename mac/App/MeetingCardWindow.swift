import AppKit
import OmanCore
import OmanUI

/// Holds the small card OmanAI shows by itself when a call starts, while a recording it started runs, and when a
/// transcript is ready. It never takes the keyboard, so the call and whatever the person types in keep it.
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
        // The card draws its own shadow, in the margin the window leaves around it.
        hasShadow = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
