#if os(iOS)
import OmanCore
import SwiftUI

/// The meetings recorded on a Mac, as iCloud brings them, by day: a meeting opens to its transcript, to read and copy.
struct MobileMeetingsScreen: View {
    @Bindable var model: MobileMeetingsModel

    var body: some View {
        NavigationStack {
            Group {
                if model.meetings.isEmpty {
                    ContentUnavailableView {
                        Label("No Meetings", systemImage: "person.2")
                    } description: {
                        Text("Meetings recorded on your Mac show here when Sync with iCloud is on, on the Mac and here.")
                    }
                } else {
                    list
                }
            }
            .navigationTitle("Meetings")
            .navigationDestination(for: UUID.self) { id in
                if let meeting = model.meetings.first(where: { $0.id == id }) {
                    MobileMeetingScreen(model: model, meeting: meeting)
                } else {
                    ContentUnavailableView("This meeting was deleted", systemImage: "person.2")
                }
            }
        }
        .onAppear { model.reload() }
        .onReceive(NotificationCenter.default.publisher(for: Platform.didBecomeActive)) { _ in
            model.reload()
        }
    }

    private var list: some View {
        let days = model.days()
        return List {
            ForEach(days, id: \.day) { day in
                Section(Self.title(of: day.day)) {
                    ForEach(day.meetings) { meeting in
                        NavigationLink(value: meeting.id) {
                            row(meeting)
                        }
                        .swipeActions(edge: .trailing) {
                            Button {
                                model.copy(meeting)
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                            .tint(MobilePalette.accent)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $model.search, prompt: "Titles, people and what was said")
        .overlay {
            if days.isEmpty {
                ContentUnavailableView.search(text: model.search)
            }
        }
    }

    private func row(_ meeting: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(meeting.title.isEmpty ? "Untitled meeting" : meeting.title)
                .font(.body.weight(.medium))
                .lineLimit(2)
            HStack(spacing: 6) {
                Text(MobileMeetingsModel.time(of: meeting))
                if let folder = model.folderName(of: meeting) {
                    Text("·")
                    Label(folder, systemImage: "folder").labelStyle(.titleAndIcon)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            if model.copiedID == meeting.id.uuidString {
                Label("Copied", systemImage: "checkmark")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(MobilePalette.accent)
            }
        }
        .padding(.vertical, 2)
    }

    /// "Today", "Yesterday", or the day and month, with the year when it isn't this year's.
    static func title(of day: Date, calendar: Calendar = .current, now: Date = Date()) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: now)
        return sameYear
            ? day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : day.formatted(.dateTime.day().month(.wide).year())
    }
}

/// One meeting: when it was, who was invited, and what each person said, with Copy for all of it or one turn.
struct MobileMeetingScreen: View {
    let model: MobileMeetingsModel
    let meeting: Meeting
    @State private var turns: [MeetingTurn] = []
    @State private var people: [CalendarPerson] = []

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(meeting.title.isEmpty ? "Untitled meeting" : meeting.title)
                        .font(.title2.weight(.bold))
                    Text(MeetingText.heading(of: meeting).dropFirst().joined(separator: "\n"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !people.isEmpty {
                        Text(people.map(\.displayName).joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                ForEach(Array(turns.enumerated()), id: \.offset) { index, turn in
                    turnRow(turn, at: index)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        model.copy(meeting, style: .full)
                    } label: {
                        Label("Copy Transcript", systemImage: "doc.on.doc")
                    }
                    Button {
                        model.copy(meeting, style: .withoutTimes)
                    } label: {
                        Label("Copy Without Times", systemImage: "text.alignleft")
                    }
                    Button {
                        model.copy(meeting, style: .textOnly)
                    } label: {
                        Label("Copy Words Only", systemImage: "text.quote")
                    }
                } label: {
                    Label(
                        model.copiedID == meeting.id.uuidString ? "Copied" : "Copy",
                        systemImage: model.copiedID == meeting.id.uuidString ? "checkmark" : "doc.on.doc"
                    )
                } primaryAction: {
                    model.copy(meeting, style: .full)
                }
                .disabled(turns.isEmpty)
            }
        }
        .onAppear {
            turns = model.turns(of: meeting)
            people = model.invited(to: meeting)
        }
    }

    private func turnRow(_ turn: MeetingTurn, at index: Int) -> some View {
        let isCopied = model.copiedID == MobileMeetingsModel.turnID(index, of: meeting)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(turn.speaker.name)
                    .font(.subheadline.weight(.semibold))
                Text(MeetingFormat.clock(turn.start))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if isCopied {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(MobilePalette.accent)
                        .accessibilityLabel("Copied")
                }
            }
            Text(turn.text)
                .font(.body)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button {
                model.copy(turn, at: index, of: meeting)
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
        }
    }
}
#endif
