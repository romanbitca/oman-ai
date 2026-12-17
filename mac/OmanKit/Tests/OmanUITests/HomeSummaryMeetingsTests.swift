import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// Home's meeting numbers: the Meetings card, You Spoke, Top Folder and Meetings on the year map.
@Suite struct HomeSummaryMeetingsTests {
    private func makeCalendar() throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Chisinau"))
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(_ calendar: Calendar, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
    }

    private func meeting(_ title: String, from start: Date, minutes: Double?, folder: UUID? = nil) -> Meeting {
        Meeting(
            title: title, startedAt: start, endedAt: minutes.map { start.addingTimeInterval($0 * 60) }, folderID: folder
        )
    }

    private struct Week {
        let calendar: Calendar
        let now: Date
        let clients = MeetingFolder(name: "Clients")
        let team = MeetingFolder(name: "Team")
        var meetings: [Meeting] = []
        var talk: [UUID: MeetingTalk] = [:]

        func summary(_ period: HomeSummary.Period, counts: [DictationCount] = []) -> HomeSummary {
            HomeSummary.make(
                counts: counts, actions: [], meetings: meetings, talk: talk, folders: [clients, team],
                period: period, now: now, calendar: calendar
            )
        }
    }

    /// Thursday 12 November 2026, 15:00. The week began on Monday 9 November.
    private func makeWeek() throws -> Week {
        let calendar = try makeCalendar()
        var week = Week(calendar: calendar, now: try date(calendar, 11, 12, 15))
        let pricing = meeting("Pricing review", from: try date(calendar, 11, 9, 10), minutes: 30, folder: week.clients.id)
        let planning = meeting("Planning", from: try date(calendar, 11, 11, 14), minutes: 60, folder: week.team.id)
        let standUp = meeting("Stand-up", from: try date(calendar, 11, 12, 9), minutes: 45, folder: week.team.id)
        // Still being recorded: it counts once it ends.
        let live = meeting("Live", from: try date(calendar, 11, 12, 14, 30), minutes: nil, folder: week.team.id)
        let lastWeek = meeting("Last week", from: try date(calendar, 11, 2, 11), minutes: 20)
        let october = meeting("October", from: try date(calendar, 10, 20, 16), minutes: 40)
        week.meetings = [live, standUp, planning, pricing, lastWeek, october]
        week.talk = [
            pricing.id: MeetingTalk(you: 60, all: 120),
            planning.id: MeetingTalk(you: 0, all: 300),
            lastWeek.id: MeetingTalk(you: 100, all: 100),
        ]
        return week
    }

    @Test func meetingsCountInTheStretchTheyStartedInOnceTheyEnd() throws {
        let week = try makeWeek()
        let summary = week.summary(.week)
        #expect(summary.everMet)
        #expect(summary.meetings.count == 3)
        #expect(summary.meetings.seconds == 135 * 60)
        #expect(summary.meetings.average == TimeInterval(45 * 60))
        #expect(summary.steps.map(\.meetings) == [1, 0, 1, 1, 0, 0, 0])
        #expect(summary.steps.map(\.meetingSeconds) == [1_800, 0, 3_600, 2_700, 0, 0, 0])

        let month = week.summary(.month)
        #expect(month.meetings.count == 4)
        #expect(month.meetings.seconds == 155 * 60)

        let all = week.summary(.all)
        #expect(all.meetings.count == 5)
        #expect(all.meetings.seconds == 195 * 60)
        // All time's weeks reach back to the first meeting's, here fewer than the least it shows.
        #expect(all.steps.count == HomeSummary.weekCount)
        #expect(all.steps.reduce(0) { $0 + $1.meetings } == 5)
        #expect(all.countedSince == week.calendar.startOfDay(for: try date(week.calendar, 10, 20)))
    }

    @Test func theShareOfTheTalkIsThePersonsTurnsOverEveryonesInMeetingsWithATranscript() throws {
        let week = try makeWeek()
        // 60 of the 420 seconds talked in the week's two meetings with turns. The stand-up has none.
        let share = try #require(week.summary(.week).meetings.yourShare)
        #expect(abs(share - 60.0 / 420.0) < 0.000_1)
        #expect(HomeFormat.percent(share) == "14%")
        #expect(HomeFormat.percent(0.38) == "38%")

        var silent = week
        silent.talk = [:]
        #expect(silent.summary(.week).meetings.yourShare == nil)
        #expect(HomeFormat.youSpokeNotes(silent.summary(.week)).first == "No transcript to count from")
        #expect(HomeFormat.youSpokeNotes(week.summary(.week)).first == "In this week's meetings")
        #expect(HomeFormat.youSpokeNotes(week.summary(.month)).first == "In this month's meetings")
        #expect(HomeFormat.youSpokeNotes(week.summary(.all)).first == "In all your meetings")
    }

    @Test func theTopFolderHeldTheMostTimeAndTwoThatHeldAsMuchGoByName() throws {
        var week = try makeWeek()
        let top = try #require(week.summary(.week).meetings.topFolder)
        #expect(top == HomeSummary.TopFolder(name: "Team", seconds: 105 * 60))
        #expect(HomeFormat.topFolderNotes(week.summary(.week)).first == "1 h 45 min of 2 h 15 min")

        // As long in Clients as in Team: Clients comes first by name.
        let calendar = week.calendar
        week.meetings.append(meeting("Kick-off", from: try date(calendar, 11, 10, 9), minutes: 75, folder: week.clients.id))
        #expect(week.summary(.week).meetings.topFolder?.name == "Clients")

        // A folder no longer there, as one deleted on another Mac, isn't named.
        week.meetings = week.meetings.map { meeting in
            var moved = meeting
            if moved.folderID == week.clients.id { moved.folderID = UUID() }
            return moved
        }
        #expect(week.summary(.week).meetings.topFolder?.name == "Team")

        week.meetings = week.meetings.map { meeting in
            var unfiled = meeting
            unfiled.folderID = nil
            return unfiled
        }
        #expect(week.summary(.week).meetings.topFolder == nil)
        #expect(HomeFormat.topFolderNotes(week.summary(.week)).first == "No meeting filed this week")
    }

    @Test func theYearMapCountsMinutesInMeetingsOnTheDayTheyStarted() throws {
        let week = try makeWeek()
        let summary = week.summary(.week)
        let days = summary.map.joined()
        let thursday = try #require(days.last)
        #expect(week.calendar.isDate(thursday.date, inSameDayAs: week.now))
        #expect(thursday.meetingSeconds == 45 * 60)
        #expect(HomeSummary.value(of: thursday, .meetings) == 45)
        #expect(summary.mapMeetingSeconds == 195 * 60)
        #expect(summary.mapPeak(.meetings) == 60)
        #expect(HomeFormat.mapTotal(summary, metric: .meetings).figure == "3 h 15 min")
        #expect(HomeFormat.mapTotal(summary, metric: .meetings).rest == "in meetings in the last 12 months")
        #expect(HomeFormat.mapDay(thursday, metric: .meetings, counted: true, calendar: week.calendar).hasPrefix("45 min in meetings · "))
        #expect(HomeSummary.MapMetric.allCases.map(\.title) == ["Words", "Fixes", "Meetings"])
    }

    @Test func aBarSaysWhenItWasAndItsMeetings() throws {
        let week = try makeWeek()
        let summary = week.summary(.week)
        #expect(HomeFormat.meetingStep(summary, at: 2, calendar: week.calendar).what == "1 meeting · 1 h")
        #expect(HomeFormat.meetingStep(summary, at: 1, calendar: week.calendar).what == "No meetings")
        #expect(HomeFormat.meetingStep(summary, at: 4, calendar: week.calendar).what == "Still to come")
        #expect(HomeFormat.meetingStep(summary, at: 99, calendar: week.calendar).what.isEmpty)
        #expect(HomeFormat.meetingStep(summary, at: 2, calendar: week.calendar).when
            == HomeFormat.lineStep(summary, at: 2, calendar: week.calendar).when)
    }

    @Test func theMeetingsCardSaysItsTimeInHoursAndMinutes() throws {
        #expect(HomeFormat.durationParts(20_640).map(\.value) == ["5", "44"])
        #expect(HomeFormat.durationParts(20_640).map(\.unit) == ["h", "min"])
        #expect(HomeFormat.durationParts(2_640).map(\.unit) == ["min"])
        #expect(HomeFormat.durationParts(7_200).map(\.value) == ["2"])
        #expect(HomeFormat.durationParts(0).map(\.value) == ["0"])

        let week = try makeWeek()
        #expect(HomeFormat.meetingsDetail(week.summary(.week)) == "3 meetings · 45 min on average")
        var one = week
        one.meetings = [meeting("Only", from: try date(week.calendar, 11, 10), minutes: 30)]
        #expect(HomeFormat.meetingsDetail(one.summary(.week)) == "1 meeting")
        one.meetings = [meeting("Old", from: try date(week.calendar, 10, 10), minutes: 30)]
        #expect(HomeFormat.meetingsDetail(one.summary(.week)) == "No meetings this week")
        #expect(HomeFormat.meetingsDetail(one.summary(.all)) == "1 meeting")
        one.meetings = []
        #expect(HomeFormat.meetingsDetail(one.summary(.week)) == "No meetings recorded yet")
        #expect(HomeFormat.youSpokeNotes(one.summary(.week)).first == "No meetings this week")
    }

    @Test func theStreakKnowsTheDayItBegan() throws {
        let week = try makeWeek()
        let calendar = week.calendar
        let counts = [
            DictationCount(date: try date(calendar, 11, 6), words: 5, duration: 3, appName: nil),
            DictationCount(date: try date(calendar, 11, 10), words: 5, duration: 3, appName: nil),
            DictationCount(date: try date(calendar, 11, 11), words: 5, duration: 3, appName: nil),
            DictationCount(date: try date(calendar, 11, 12, 9), words: 5, duration: 3, appName: nil),
        ]
        let streak = week.summary(.week, counts: counts).streak
        #expect(streak.days == 3)
        #expect(streak.since == calendar.startOfDay(for: try date(calendar, 11, 10)))
        #expect(HomeFormat.streakNotes(streak, calendar: calendar).first?.hasPrefix("Every day since ") == true)
        #expect(HomeFormat.streakNotes(HomeSummary.Streak(), calendar: calendar).first == "Dictate or write today to start one")
        // Meetings don't keep a streak: it counts dictating and writing.
        #expect(week.summary(.week).streak.days == 0)
    }

    @Test func theDictationCardSaysWhatWasDictatedAndFixed() throws {
        let week = try makeWeek()
        let calendar = week.calendar
        let counts = [
            DictationCount(date: try date(calendar, 11, 10), words: 40, duration: 60, appName: nil),
            DictationCount(date: try date(calendar, 11, 11), words: 60, duration: 600, appName: nil),
        ]
        let summary = week.summary(.week, counts: counts)
        #expect(HomeFormat.dictationDetail(summary) == "2 dictations · 11 min of speaking")
        #expect(HomeFormat.dictationDetail(week.summary(.week)) == "Nothing dictated this week")
        #expect(HomeFormat.dictationDetail(week.summary(.month)) == "Nothing dictated this month")
        #expect(HomeFormat.fixesDetail(HomeSummary.Fixes(proofread: 4, rewritten: 3), period: .week) == "4 proofread · 3 rewritten")
        #expect(HomeFormat.fixesDetail(HomeSummary.Fixes(), period: .all) == "None put back yet")
        // A narrow tile has a shorter form when more than one kind was put back.
        #expect(HomeFormat.fixesNotes(HomeSummary.Fixes(proofread: 1, rewritten: 1), period: .week)
            == ["1 proofread · 1 rewritten", "1 proofread, 1 more", "2 put back"])
        #expect(HomeFormat.fixesNotes(HomeSummary.Fixes(rewritten: 2, composed: 3), period: .week)
            == ["2 rewritten · 3 composed", "2 rewritten, 3 more", "5 put back"])
        #expect(HomeFormat.fixesNotes(HomeSummary.Fixes(proofread: 2), period: .week) == ["2 proofread"])
        #expect(HomeSummary.Period.allCases.map(\.pageTitle) == ["This Week", "This Month", "All Time"])
    }
}
