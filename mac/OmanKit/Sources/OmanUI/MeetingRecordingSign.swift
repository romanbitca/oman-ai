#if os(macOS)
import AppKit
import OmanCore

/// The red sign in the menu bar while a meeting is recorded, in the look Settings has. On the meeting item it has a
/// white dot; on OmanAI's icon, which shows it when the item is off or has no room, the icon's wave takes the dot's
/// place. Settings shows the same drawing.
public enum MeetingRecordingSign {
    /// As tall as the menu bar's symbols.
    static let height: CGFloat = 18

    /// Where the parts of a sign go.
    struct Layout: Equatable {
        /// How wide the sign is: a circle when the dot is alone.
        var width: CGFloat
        /// The dot's frame, or the wave's on the icon.
        var mark: CGRect?
        /// Where the time starts.
        var clockX: CGFloat?
    }

    /// Where the parts go, for a time `clockWidth` wide.
    static func layout(_ look: MeetingRecordingLook, onIcon: Bool, clockWidth: CGFloat) -> Layout {
        let mark: CGFloat = onIcon ? 13 : 7
        let gap: CGFloat = onIcon ? 4 : 5
        func markFrame(x: CGFloat) -> CGRect {
            CGRect(x: x, y: (height - mark) / 2, width: mark, height: mark)
        }
        switch look {
        case .dotAndTime:
            let width = (7 + mark + gap + clockWidth + 8).rounded(.up)
            return Layout(width: width, mark: markFrame(x: 7), clockX: 7 + mark + gap)
        case .dotOnly:
            let width = onIcon ? 7 + mark + 7 : height
            return Layout(width: width, mark: markFrame(x: (width - mark) / 2), clockX: nil)
        case .timeOnly:
            return Layout(width: (8 + clockWidth + 8).rounded(.up), mark: nil, clockX: 8)
        case .off:
            return Layout(width: 0, mark: nil, clockX: nil)
        }
    }

    /// The sign for a recording that has run for `clock`, such as "12:48", or nil when the look is Off.
    public static func image(clock: String, look: MeetingRecordingLook, onIcon: Bool) -> NSImage? {
        guard look != .off else { return nil }
        let textSize = look.showsTime ? clockText(clock).size() : .zero
        let layout = layout(look, onIcon: onIcon, clockWidth: textSize.width)
        let height = height
        let image = NSImage(size: NSSize(width: layout.width, height: height), flipped: true) { rect in
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2).fill()
            if let mark = layout.mark, onIcon {
                let path = NSBezierPath(cgPath: DictationWave.cgPath(in: mark, amplitude: 1))
                path.lineWidth = 1.8
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                NSColor.white.setStroke()
                path.stroke()
            } else if let mark = layout.mark {
                NSColor.white.setFill()
                NSBezierPath(ovalIn: mark).fill()
            }
            if let clockX = layout.clockX {
                // Made again here, as the drawing may run on another thread: only the string and the sizes cross.
                clockText(clock).draw(at: NSPoint(x: clockX, y: (height - textSize.height) / 2))
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    static func clockText(_ clock: String) -> NSAttributedString {
        NSAttributedString(string: clock, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
    }
}
#endif
