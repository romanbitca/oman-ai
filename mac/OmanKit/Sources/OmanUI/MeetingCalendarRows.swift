#if os(macOS)
import OmanCore
import SwiftUI

/// The Google Calendar rows of Settings › Meetings › Calendar & Names, board 8: Google Calendar names recordings after
/// their events, keeps who was invited and lists the calls coming up. Signing in opens Google's page.
struct MeetingCalendarRows: View {
    let model: SettingsViewModel
    let calendar: MeetingCalendarController

    var body: some View {
        LabeledContent {
            if calendar.isSignedIn {
                Button("Sign Out") { model.signOutOfCalendar() }
            } else {
                Button("Sign In with Google…") { Task { await calendar.signIn() } }
                    .disabled(calendar.isSigningIn)
            }
        } label: {
            Text("Google Calendar")
            Text(detail)
        }
        .task(id: calendar.isSignedIn) { await calendar.loadCalendars() }
        if calendar.isSignedIn {
            LabeledContent("Calendars") {
                Menu(chosenNames) {
                    ForEach(calendar.calendars) { item in
                        Toggle(item.name, isOn: chosen(item))
                    }
                }
                .fixedSize()
                .disabled(calendar.calendars.count < 2)
            }
        }
        if let problem = calendar.problem {
            SettingsError(text: problem)
        }
    }

    private var detail: String {
        if calendar.isSigningIn { return "Finish signing in on Google's page." }
        guard let account = calendar.account else {
            return "Sign in to name recordings after their events, keep who was invited, and see the calls coming up. "
                + "OmanAI only reads your calendar."
        }
        let who = account.email.map { "Signed in as \($0)." } ?? "Signed in."
        return who + " Names, guests and Coming Up come from here."
    }

    private var chosenIDs: Set<String> {
        calendar.chosen(from: model.preferences.meetingCalendars)
    }

    /// "Work, Family".
    private var chosenNames: String {
        let names = calendar.calendars.filter { chosenIDs.contains($0.id) }.map(\.name)
        return names.isEmpty ? "Your Calendar" : names.joined(separator: ", ")
    }

    private func chosen(_ item: CalendarInfo) -> Binding<Bool> {
        Binding(
            get: { chosenIDs.contains(item.id) },
            set: { isOn in
                var ids = chosenIDs
                if isOn { ids.insert(item.id) } else { ids.remove(item.id) }
                // One calendar at least: the last one stays ticked.
                guard !ids.isEmpty else { return }
                model.chooseMeetingCalendars(calendar.calendars.map(\.id).filter(ids.contains))
            }
        )
    }
}
#endif
