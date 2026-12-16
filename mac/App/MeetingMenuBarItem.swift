import AppKit
import Observation
import OmanCore
import OmanUI

/// The second item in the menu bar, beside OmanAI's icon: when the next call today starts, or how long a recording
/// has run. A click lists today's calls, which join on a click, with Record or Stop.
@MainActor
final class MeetingMenuBarItem: NSObject, NSMenuDelegate {
    private let services: AppServices
    private let meetings: MeetingsController
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var tickTask: Task<Void, Never>?
    private var wakeObserver: (any NSObjectProtocol)?
    /// What the item shows now.
    private(set) var label = MeetingMenuBar.Label.hidden
    /// Opens OmanAI's window on All Meetings, OmanAI's window on one meeting, and Settings on its Meetings page.
    var openMeetings: @MainActor () -> Void = {}
    var openMeeting: @MainActor (UUID) -> Void = { _ in }
    var openSettings: @MainActor () -> Void = {}

    /// Made after OmanAI's icon, so that it sits to the icon's left.
    init(services: AppServices, meetings: MeetingsController) {
        self.services = services
        self.meetings = meetings
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        // Where the person drags it with ⌘ is kept under this name.
        statusItem.autosaveName = "OmanAIMeetings"
        statusItem.isVisible = false
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
                self?.readCalendar()
            }
        }
        followCalendar()
        refresh()
        readCalendar()
    }

    /// Whether the item shows how long a recording has run, so that OmanAI's icon doesn't show it too.
    var showsRecording: Bool {
        if case .recording = label { return true }
        return false
    }

    /// Shows what is true now, and comes back each second while recording, else at the next minute.
    func refresh() {
        let preferences = (try? services.settings.preferences()) ?? AppPreferences()
        let calendar = meetings.calendar
        label = MeetingMenuBar.label(
            display: preferences.meetingMenuBar,
            canRecord: meetings.isAvailable,
            calendarSignedIn: calendar.map { $0.isSignedIn },
            upcoming: calendar.flatMap { $0.hasReadUpcoming ? $0.upcoming : nil },
            recordingSince: meetings.recording?.startedAt,
            now: Date()
        )
        show(label)
        scheduleTick()
    }

    private func scheduleTick() {
        tickTask?.cancel()
        tickTask = nil
        let delay: Duration
        switch label {
        case .hidden:
            return
        case .recording:
            delay = .seconds(1)
        default:
            // Just after the minute turns, when "in 25 min" becomes "in 24 min".
            let intoMinute = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
            delay = .milliseconds(Int((60 - intoMinute) * 1000) + 50)
        }
        tickTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            if !self.showsRecording { self.readCalendar() }
            self.refresh()
        }
    }

    /// The calls coming up, read again when they are a few minutes old, as Coming Up reads them.
    private func readCalendar() {
        guard label != .hidden, let calendar = meetings.calendar, calendar.isSignedIn else { return }
        Task { await calendar.readComingUp() }
    }

    /// Changes at once when the calendar is signed in or out, or its calls are read.
    private func followCalendar() {
        guard let calendar = meetings.calendar else { return }
        withObservationTracking {
            _ = calendar.account
            _ = calendar.upcoming
            _ = calendar.hasReadUpcoming
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.refresh()
                self?.followCalendar()
            }
        }
    }

    // MARK: Drawing

    private func show(_ label: MeetingMenuBar.Label) {
        guard label != .hidden, let button = statusItem.button else {
            statusItem.isVisible = false
            return
        }
        if case .recording(let clock) = label {
            button.image = Self.recordingImage(clock: clock)
            button.title = ""
            button.imagePosition = .imageOnly
        } else {
            button.image = Self.calendarSymbol
            button.font = Self.textFont()
            if let text = MeetingMenuBar.text(of: label, measure: Self.width(of:)) {
                button.title = text
                button.imagePosition = .imageLeading
            } else {
                button.title = ""
                button.imagePosition = .imageOnly
            }
        }
        button.toolTip = MeetingMenuBar.help(of: label)
        button.setAccessibilityLabel(MeetingMenuBar.spoken(label))
        statusItem.isVisible = true
    }

    /// The menu bar's font, with figures of one width so that the time doesn't jitter.
    nonisolated private static func textFont() -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    }

    nonisolated private static func width(of text: String) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: textFont()]).size().width
    }

    private static let calendarSymbol: NSImage? = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(systemSymbolName: "calendar", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = true
        return image
    }()

    /// A red capsule with a white dot and how long, as OmanAI's icon showed it before this item.
    private static func recordingImage(clock: String) -> NSImage {
        let textSize = clockText(clock).size()
        let height: CGFloat = 18
        let dot: CGFloat = 7
        let width = (7 + dot + 5 + textSize.width + 8).rounded(.up)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: 7, y: (height - dot) / 2, width: dot, height: dot)).fill()
            // Made again here, as the drawing may run on another thread: only the string and the sizes cross.
            Self.clockText(clock).draw(at: NSPoint(x: 7 + dot + 5, y: (height - textSize.height) / 2))
            return true
        }
        image.isTemplate = false
        return image
    }

    nonisolated private static func clockText(_ clock: String) -> NSAttributedString {
        NSAttributedString(string: clock, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
    }

    // MARK: Menu

    /// Made each time it opens: Record or Stop, today's calls, and the ways into OmanAI's window and Settings.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let recording = meetings.recording {
            menu.addItem(action("Stop Recording", #selector(stopRecording)))
            let open = action("Open Meeting", #selector(openRecordingMeeting(_:)))
            open.representedObject = recording.id
            menu.addItem(open)
            menu.addItem(.separator())
        } else if meetings.isAvailable {
            menu.addItem(action("Record Meeting", #selector(record)))
            menu.addItem(.separator())
        }
        if let calendar = meetings.calendar {
            if calendar.isSignedIn {
                menu.addItem(.sectionHeader(title: "Today"))
                let rows = MeetingMenuBar.rows(calendar.upcoming, now: Date())
                if rows.isEmpty {
                    let none = NSMenuItem(title: emptyToday(calendar), action: nil, keyEquivalent: "")
                    none.isEnabled = false
                    menu.addItem(none)
                }
                for row in rows {
                    menu.addItem(callItem(for: row))
                }
            } else {
                menu.addItem(action("Sign In to Google Calendar…", #selector(openMeetingSettings)))
            }
            menu.addItem(.separator())
        }
        if meetings.recording == nil {
            menu.addItem(action("Open Meetings", #selector(showMeetings)))
        }
        menu.addItem(action("Meeting Settings…", #selector(openMeetingSettings)))
    }

    func menuWillOpen(_ menu: NSMenu) {
        readCalendar()
    }

    private func emptyToday(_ calendar: MeetingCalendarController) -> String {
        if calendar.hasReadUpcoming { return "No more meetings today" }
        return calendar.problem == nil ? "Reading your calendar…" : "Your calendar couldn't be read"
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    /// A call: its name, and under it its times, its app and how soon it starts. A click joins it.
    private func callItem(for row: MeetingMenuBar.Row) -> NSMenuItem {
        let item = NSMenuItem(title: row.title, action: #selector(join(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = row.link
        item.toolTip = row.help
        item.isEnabled = row.link != nil
        if #available(macOS 14.4, *) {
            item.subtitle = row.detail
        } else {
            item.title = row.title + " · " + row.detail
        }
        return item
    }

    @objc private func record() {
        meetings.record()
    }

    @objc private func stopRecording() {
        meetings.stopRecording()
    }

    @objc private func openRecordingMeeting(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        openMeeting(id)
    }

    @objc private func showMeetings() {
        openMeetings()
    }

    @objc private func openMeetingSettings() {
        openSettings()
    }

    @objc private func join(_ sender: NSMenuItem) {
        guard let link = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(link)
    }
}
