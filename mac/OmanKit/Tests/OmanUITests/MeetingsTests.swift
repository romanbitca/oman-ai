import AppKit
import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// Turns, copied text, times and the names of calls, worked out without recording anything.
@Suite struct MeetingTextTests {
    @Test func eachSideIsCutAtItsPausesAndTheTurnsGoInTheOrderTheyBegan() {
        let you = [
            TimedWord("Hello", start: 0, end: 0.4), TimedWord("there.", start: 0.5, end: 0.9),
            TimedWord("Next", start: 5, end: 5.3),
        ]
        let others = [TimedWord("Hi", start: 1.2, end: 1.5), TimedWord("all.", start: 1.6, end: 2)]
        let turns = MeetingTurns.build(you: you, others: others)
        #expect(turns.map(\.text) == ["Hello there.", "Hi all.", "Next"])
        #expect(turns.map(\.speaker) == [.you, .others, .you])
        #expect(turns[0].start == 0)
        #expect(turns[0].end == 0.9)
    }

    @Test func aLongTurnEndsAtItsFirstFullStopAfterAMinute() {
        let words: [TimedWord] = (0..<70).map { (index: Int) -> TimedWord in
            let text = index == 10 || index == 61 ? "w\(index)." : "w\(index)"
            let start = Double(index)
            return TimedWord(text, start: start, end: start + 0.5)
        }
        let turns = MeetingTurns.build(you: words, others: [])
        #expect(turns.count == 2)
        #expect(turns[0].text.hasSuffix("w61."))
        #expect(turns[1].text.hasPrefix("w62"))
    }

    @Test func whenBothBeginTogetherThePersonComesFirst() {
        let turns = MeetingTurns.build(
            you: [TimedWord("Yes.", start: 3, end: 3.4)], others: [TimedWord("So.", start: 3, end: 3.3)]
        )
        #expect(turns.map(\.speaker) == [.you, .others])
    }

    @Test func aTranscriptCopiesWithTimesWithoutThemOrAsWordsAlone() {
        let turns = [
            MeetingTurn(start: 12, end: 15, speaker: .others, text: "Thanks for the time."),
            MeetingTurn(start: 3725, end: 3730, speaker: .you, text: "Forty seats."),
        ]
        let heading = ["Pricing review", "15 December 2026, 14:00–15:05 · Zoom"]
        #expect(
            MeetingTranscript.text(of: turns, style: .full, heading: heading)
                == "Pricing review\n15 December 2026, 14:00–15:05 · Zoom\n\n[00:12] Others: Thanks for the time.\n\n"
                + "[1:02:05] You: Forty seats."
        )
        #expect(
            MeetingTranscript.text(of: turns, style: .withoutTimes, heading: heading)
                == "Pricing review\n15 December 2026, 14:00–15:05 · Zoom\n\nOthers: Thanks for the time.\n\nYou: Forty seats."
        )
        #expect(
            MeetingTranscript.text(of: turns, style: .textOnly, heading: heading) == "Thanks for the time.\n\nForty seats."
        )
    }

    @Test func timesAndLengthsReadAsTheBoardsShowThem() {
        #expect(MeetingFormat.clock(0) == "00:00")
        #expect(MeetingFormat.clock(252.7) == "04:12")
        #expect(MeetingFormat.clock(3729) == "1:02:09")
        #expect(MeetingFormat.duration(20) == "under a minute")
        #expect(MeetingFormat.duration(42 * 60 + 10) == "42 min")
        #expect(MeetingFormat.duration(72 * 60) == "1 h 12 min")
        #expect(MeetingFormat.duration(120 * 60) == "2 h")
    }

    @Test func meetingsAreFoundInWindowTitles() throws {
        let meet = try #require(CallApps.meeting(inWindowTitle: "Meet - Weekly sync - Google Chrome"))
        #expect(meet.app == .meet)
        #expect(meet.title == "Weekly sync")
        let code = try #require(CallApps.meeting(inWindowTitle: "Meet - abc-defg-hij"))
        #expect(code.app == .meet)
        #expect(code.title == nil)
        let named = try #require(CallApps.meeting(inWindowTitle: "Design review - Google Meet"))
        #expect(named.title == "Design review")
        let teams = try #require(CallApps.meeting(inWindowTitle: "Vendor call | Microsoft Teams"))
        #expect(teams.app == .teams)
        #expect(teams.title == "Vendor call")
        let chat = try #require(CallApps.meeting(inWindowTitle: "(2) Chat | Microsoft Teams"))
        #expect(chat.title == nil)
        let edge = try #require(CallApps.meeting(inWindowTitle: "Vendor call | Microsoft Teams - Work - Microsoft\u{200B} Edge"))
        #expect(edge.app == .teams)
        #expect(edge.title == "Vendor call")
        let free = try #require(CallApps.meeting(inWindowTitle: "Calendar | Microsoft Teams (free)"))
        #expect(free.app == .teams)
        #expect(free.title == nil)
        #expect(CallApps.meeting(inWindowTitle: "Microsoft Teams (free)")?.app == .teams)
        #expect(CallApps.meeting(inWindowTitle: "Admins | Microsoft Teams admin center")?.app == nil)
        #expect(CallApps.meeting(inWindowTitle: "Inbox - Gmail - Google Chrome")?.app == nil)
    }

    @Test func callAppsAndBrowsersAreKnownByTheirBundles() {
        #expect(CallApps.callApp(forBundleID: "us.zoom.xos")?.app == .zoom)
        #expect(CallApps.callApp(forBundleID: "com.microsoft.teams2")?.app == .teams)
        #expect(CallApps.callApp(forBundleID: "com.google.Chrome")?.app == nil)
        #expect(CallApps.browser(forBundleID: "com.google.Chrome.helper") == "com.google.Chrome")
        #expect(CallApps.browser(forBundleID: "com.apple.WebKit.GPU") == "com.apple.Safari")
    }

    @Test func settingsFromBeforeMeetingsAskAtTheBottomRightAndWriteAfterTheCall() throws {
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(older.meetingCallStart == .ask)
        #expect(older.meetingCardCorner == .bottomRight)
        #expect(older.meetingText == .afterCall)

        var chosen = AppPreferences()
        chosen.meetingCallStart = .recordRightAway
        chosen.meetingCardCorner = .topRight
        chosen.meetingText = .live
        let read = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(chosen))
        #expect(read.meetingCallStart == .recordRightAway)
        #expect(read.meetingCardCorner == .topRight)
        #expect(read.meetingText == .live)
    }

    @Test func theCopiedHeadingNamesTheDayTheTimesAndTheApp() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let meeting = Meeting(title: "Pricing review", startedAt: start, endedAt: start.addingTimeInterval(2520), app: .zoom)
        let heading = MeetingText.heading(of: meeting)
        #expect(heading.count == 2)
        #expect(heading[0] == "Pricing review")
        #expect(heading[1].hasSuffix(" · Zoom"))
        let mac = Meeting(title: "Meeting", startedAt: start, endedAt: start.addingTimeInterval(60), app: .mac)
        #expect(!MeetingText.heading(of: mac)[1].contains("·"))
    }
}

@MainActor
@Suite struct MeetingsControllerTests {
    static let call = DetectedCall(app: .meet, title: "Sprint review", soundSources: ["com.google.Chrome"])

    @Test func theOthersAreToldApartAsSpeakersInTheOrderTheyFirstSpoke() async throws {
        let harness = MeetingHarness()
        harness.transcriber.setWords(
            you: [TimedWord("Ready?", start: 0, end: 0.5)],
            others: [
                TimedWord("Yes.", start: 1, end: 1.4),
                TimedWord("Same", start: 1.6, end: 1.9), TimedWord("here.", start: 2, end: 2.3),
                TimedWord("Good.", start: 5, end: 5.4),
            ]
        )
        harness.voices.setVoices([
            VoiceStretch(voice: "S7", start: 0.9, end: 1.5),
            VoiceStretch(voice: "S2", start: 1.5, end: 2.4),
            VoiceStretch(voice: "S7", start: 4.9, end: 5.5),
        ])
        let controller = harness.makeController()
        controller.start()
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        await controller.stop()
        #expect(await eventually { (try? harness.store.meeting(id: id))?.state == .ready })
        let turns = try harness.store.turns(ofMeeting: id)
        #expect(turns.map(\.speaker.name) == ["You", "Speaker 1", "Speaker 2", "Speaker 1"])
        #expect(turns.map(\.text) == ["Ready?", "Yes.", "Same here.", "Good."])
        #expect(harness.voices.files == ["others.wav"], "Only the call's sound is split")
    }

    @Test func theSpeakersTakeTheNamesMeetShowed() async throws {
        let harness = MeetingHarness()
        harness.transcriber.setWords(
            you: [TimedWord("Ready?", start: 0, end: 0.5)],
            others: [TimedWord("Yes,", start: 1, end: 1.4), TimedWord("ready.", start: 1.5, end: 4), TimedWord("Me", start: 6, end: 7), TimedWord("too.", start: 7, end: 9)]
        )
        harness.voices.setVoices([VoiceStretch(voice: "a", start: 0.9, end: 4.1), VoiceStretch(voice: "b", start: 5.9, end: 9.1)])
        harness.names = FakeMeetNames(relative: [
            MeetSpeech(name: "Ana Lee", start: .init(timeIntervalSince1970: 1), end: .init(timeIntervalSince1970: 4)),
            MeetSpeech(name: "Me Myself", start: .init(timeIntervalSince1970: 0), end: .init(timeIntervalSince1970: 9), isSelf: true),
        ])
        let controller = harness.makeController()
        controller.start()
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        await controller.stop()
        #expect(await eventually { (try? harness.store.meeting(id: id))?.state == .ready })
        let turns = try harness.store.turns(ofMeeting: id)
        #expect(turns.map(\.speaker.name) == ["You", "Ana Lee", "Speaker 2"])
    }

    @Test func withoutTheSpeakerSplitTheOthersStayOneSide() async throws {
        let harness = MeetingHarness()
        harness.transcriber.setWords(you: [], others: [TimedWord("Hi.", start: 1, end: 1.3)])
        harness.voices.fails = true
        let controller = harness.makeController()
        controller.start()
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        await controller.stop()
        #expect(await eventually { (try? harness.store.meeting(id: id))?.state == .ready })
        #expect(try harness.store.turns(ofMeeting: id).map(\.speaker) == [.others])
    }

    @Test func aCallIsOfferedRecordedAndWrittenDownAfterIt() async throws {
        let harness = MeetingHarness()
        harness.transcriber.setWords(
            you: [TimedWord("Hello.", start: 1, end: 1.5)],
            others: [TimedWord("Hi", start: 3, end: 3.2), TimedWord("there.", start: 3.3, end: 3.6)]
        )
        let controller = harness.makeController()
        controller.start()
        #expect(harness.watcher.isWatching)

        harness.watcher.report(Self.call)
        #expect(controller.card == .offer(Self.call))
        #expect(harness.presenter.shown == 1)

        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        // The line in the corner shrinks to the time and Stop.
        #expect(controller.card == .recording(Self.call))
        #expect(harness.recorder.started.first?.sources == ["com.google.Chrome"])
        #expect(harness.recorder.started.first?.live == false)
        #expect(try harness.store.meeting(id: id)?.title == "Sprint review")
        #expect(try harness.store.meeting(id: id)?.state == .recording)
        #expect(harness.presenter.recordingStates == [true])

        await controller.stop()
        #expect(harness.presenter.recordingStates == [true, false])
        #expect(await eventually { (try? harness.store.meeting(id: id))?.state == .ready })
        let turns = try harness.store.turns(ofMeeting: id)
        #expect(turns.map(\.text) == ["Hello.", "Hi there."])
        #expect(turns.map(\.speaker) == [.you, .others])
        #expect(harness.recorder.deleted == [id])
        let saved = try harness.store.meeting(id: id)
        let meeting = try #require(saved)
        #expect(meeting.endedAt != nil)
        #expect(controller.card == .ready(meeting))
        #expect(controller.copyTranscript(of: meeting))
        #expect(harness.base.system.copied.last?.hasSuffix("[00:01] You: Hello.\n\n[00:03] Others: Hi there.") == true)
    }

    @Test func theTranscriptWritesThePersonsWordsTheirWay() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences {
            $0.dictationWords = ["Kubernetes", "Toni"]
            $0.dictationWordNotes = ["Toni": DictationWordNote(heardAs: ["Tony"], learned: true)]
        }
        harness.transcriber.setWords(
            you: [TimedWord("Tony,", start: 1, end: 1.3), TimedWord("the", start: 1.4, end: 1.5),
                  TimedWord("Kubernets", start: 1.6, end: 2), TimedWord("plan.", start: 2.1, end: 2.4)],
            others: [TimedWord("Cubernetes?", start: 5, end: 5.6)]
        )
        let controller = harness.makeController()
        controller.start()
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        await controller.stop()
        #expect(await eventually { (try? harness.store.meeting(id: id))?.state == .ready })
        // A close spelling starting with another letter is left as it was heard.
        #expect(try harness.store.turns(ofMeeting: id).map(\.text) == ["Toni, the Kubernetes plan.", "Cubernetes?"])
    }

    @Test func withRecordRightAwayTheRecordingStopsWhenTheCallEnds() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .recordRightAway }
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.call)
        #expect(await eventually { controller.isRecording })
        #expect(controller.card == .recording(Self.call))
        let id = try #require(controller.recording?.id)

        harness.watcher.report(nil)
        #expect(await eventually { !controller.isRecording })
        #expect(await eventually { (try? harness.store.meeting(id: id))?.state == .ready })
        #expect(harness.recorder.stops == 1)
    }

    /// On 17 December 2026 the maintainer asked for a call's recording to stop by itself soon after the call, such as
    /// 10 seconds after. A recording started before OmanAI noticed the call takes it, so it stops too.
    @Test func aRecordingStartedBeforeTheCallTakesItAndStopsWhenItEnds() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .doNothing }
        let controller = harness.makeController()
        controller.start()
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        #expect(controller.recording?.call == nil)
        #expect(try harness.store.meeting(id: id)?.title == "Meeting")

        harness.watcher.report(Self.call)
        #expect(controller.recording?.call == Self.call)
        #expect(controller.recording?.app == .meet)
        #expect(try harness.store.meeting(id: id)?.app == .meet)
        #expect(try harness.store.meeting(id: id)?.title == "Sprint review")
        #expect(controller.card == nil)
        #expect(harness.recorder.started.count == 1)

        harness.watcher.report(nil)
        #expect(await eventually { !controller.isRecording })
        #expect(harness.recorder.stops == 1)
    }

    @Test func settingsSaysHowSoonTheRecordingStopsOrThatItGoesOn() async throws {
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(older.meetingAutoStop == .after10Seconds)
        #expect(MeetingAutoStop.allCases.map(\.seconds) == [10, 30, 60, 30])
        #expect(MeetingAutoStop.allCases.map(\.displayName) == ["After 10 Seconds", "After 30 Seconds", "After 1 Minute", "Never"])

        let harness = MeetingHarness()
        try harness.setPreferences {
            $0.meetingCallStart = .recordRightAway
            $0.meetingAutoStop = .never
        }
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.call)
        #expect(await eventually { controller.isRecording })
        harness.watcher.report(nil)
        #expect(await eventually { controller.call == nil })
        #expect(controller.isRecording, "With Never it goes on until it is stopped")
        #expect(harness.recorder.stops == 0)
        await controller.stop()
    }

    @Test func theLineShrinksToTheTimeAndStopThenGoes() async throws {
        let harness = MeetingHarness()
        let controller = harness.makeController()
        controller.startedCardDuration = .milliseconds(100)
        controller.start()
        harness.watcher.report(Self.call)
        #expect(controller.card == .offer(Self.call))

        controller.record()
        #expect(await eventually { controller.isRecording })
        #expect(controller.card == .recording(Self.call))
        #expect(await eventually { controller.card == nil })
        #expect(controller.isRecording)
        await controller.stop()
    }

    @Test func aRecordingStartedAnywhereElseShowsNoLine() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .doNothing }
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.call)
        controller.record()
        #expect(await eventually { controller.isRecording })
        #expect(controller.recording?.call == Self.call)
        #expect(controller.card == nil)
        #expect(harness.presenter.shown == 0)
        await controller.stop()

        let other = MeetingHarness()
        let alone = other.makeController()
        alone.record()
        #expect(await eventually { alone.isRecording })
        #expect(alone.card == nil)
        #expect(other.presenter.shown == 0)
        await alone.stop()
    }

    @Test func aCallThatComesBackSoonGoesOnBeingRecorded() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .recordRightAway }
        let controller = harness.makeController()
        controller.callEndDelay = .milliseconds(200)
        controller.start()
        harness.watcher.report(Self.call)
        #expect(await eventually { controller.isRecording })

        harness.watcher.report(nil)
        harness.watcher.report(Self.call)
        try await Task.sleep(for: .milliseconds(400))
        #expect(controller.isRecording)
        #expect(harness.recorder.stops == 0)
        #expect(harness.recorder.started.count == 1)
    }

    @Test func withDoNothingACallIsLeftAlone() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .doNothing }
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.call)
        try await Task.sleep(for: .milliseconds(50))
        #expect(controller.card == nil)
        #expect(!controller.isRecording)
        #expect(controller.call == Self.call)
    }

    @Test func aCallsNameFoundLaterNamesItsRecording() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .recordRightAway }
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(DetectedCall(app: .meet, title: nil, soundSources: ["com.google.Chrome"]))
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        #expect(try harness.store.meeting(id: id)?.title == "Google Meet call")

        harness.watcher.report(Self.call)
        #expect(try harness.store.meeting(id: id)?.title == "Sprint review")
        #expect(harness.recorder.started.count == 1)
    }

    @Test func aTranscriptThatCouldntBeWrittenKeepsItsSoundForTryAgain() async throws {
        let harness = MeetingHarness()
        harness.transcriber.fail(with: DictationError.failed("Parakeet stopped."))
        let controller = harness.makeController()
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        #expect(try harness.store.meeting(id: id)?.title == "Meeting")
        #expect(try harness.store.meeting(id: id)?.app == .mac)
        #expect(harness.recorder.started.first?.sources == [])

        await controller.stop()
        #expect(await eventually { (try? harness.store.meeting(id: id))?.state == .failed })
        #expect(try harness.store.meeting(id: id)?.problem == "Parakeet stopped.")
        #expect(harness.recorder.deleted.isEmpty)
        let saved = try harness.store.meeting(id: id)
        let failed = try #require(saved)
        #expect(controller.card == .failed(failed))

        harness.transcriber.fail(with: nil)
        harness.transcriber.setWords(you: [TimedWord("Done.", start: 0.5, end: 1)], others: [])
        controller.tryAgain(id)
        #expect(await eventually { (try? harness.store.meeting(id: id))?.state == .ready })
        #expect(try harness.store.turns(ofMeeting: id).map(\.text) == ["Done."])
        #expect(harness.recorder.deleted == [id])
    }

    @Test func meetingsLeftWhenOmanAIQuitAreWrittenAtTheNextStart() async throws {
        let harness = MeetingHarness()
        let kept = Meeting(title: "Stand-up", startedAt: Date(timeIntervalSince1970: 1_000), app: .meet, state: .recording)
        let lost = Meeting(title: "1:1", startedAt: Date(timeIntervalSince1970: 2_000), app: .zoom, state: .transcribing)
        try harness.store.saveMeeting(kept)
        try harness.store.saveMeeting(lost)
        harness.recorder.sounds[kept.id] = MeetingSound(
            you: URL(fileURLWithPath: "/tmp/oman-test-recordings/kept/you.wav"), others: nil, duration: 90
        )
        harness.transcriber.setWords(you: [TimedWord("Done.", start: 1, end: 1.4)], others: [])
        let controller = harness.makeController()
        controller.start()

        #expect(await eventually { (try? harness.store.meeting(id: kept.id))?.state == .ready })
        #expect(try harness.store.meeting(id: kept.id)?.endedAt == Date(timeIntervalSince1970: 1_090))
        #expect(try harness.store.turns(ofMeeting: kept.id).map(\.text) == ["Done."])
        #expect(try harness.store.meeting(id: lost.id)?.state == .failed)
        #expect(try harness.store.meeting(id: lost.id)?.problem == "The recording was lost when OmanAI quit.")
    }

    @Test func liveTextShowsWhatWasSaidWhileTheCallRuns() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingText = .live }
        harness.transcriber.setLiveWords([TimedWord("Hello", start: 0.2, end: 0.6), TimedWord("all.", start: 0.7, end: 1)])
        let controller = harness.makeController()
        controller.record()
        #expect(await eventually { controller.isRecording })
        #expect(harness.recorder.started.first?.live == true)

        harness.recorder.liveAudio = [.others: MeetingAudioChunk(start: 30, samples: [Float](repeating: 0.2, count: 16_000))]
        #expect(await eventually { controller.recording?.liveTurns.isEmpty == false })
        let turn = try #require(controller.recording?.liveTurns.first)
        #expect(turn.speaker == .others)
        #expect(abs(turn.start - 30.2) < 0.001)
        #expect(turn.text == "Hello all.")
        await controller.stop()
    }

    @Test func aRecordingThatCantStartSaysWhyAndKeepsNothing() async throws {
        let harness = MeetingHarness()
        harness.recorder.startError = DictationError.failed("Nothing could be recorded.")
        let controller = harness.makeController()
        controller.record()
        #expect(await eventually { controller.error != nil })
        #expect(controller.error == "Nothing could be recorded.")
        #expect(!controller.isRecording)
        #expect(try harness.store.meetings().isEmpty)
    }

    @Test func onAnOlderMacNothingIsWatchedOrRecorded() async throws {
        let harness = MeetingHarness()
        harness.recorder.canRecord = false
        let controller = harness.makeController()
        controller.start()
        #expect(!controller.isAvailable)
        #expect(!harness.watcher.isWatching)
        controller.record()
        #expect(await eventually { controller.error != nil })
        #expect(harness.recorder.started.isEmpty)
    }
}

@MainActor
@Suite struct MeetingsWindowTests {
    private func meeting(_ title: String, at seconds: Double, app: MeetingApp = .zoom) -> Meeting {
        Meeting(
            title: title, startedAt: Date(timeIntervalSince1970: seconds),
            endedAt: Date(timeIntervalSince1970: seconds + 1_800), app: app
        )
    }

    @Test func foldersHoldMeetingsAndThePageListsTheChosenOne() throws {
        let harness = MeetingHarness()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000, app: .meet)
        try harness.store.saveMeeting(pricing)
        try harness.store.saveMeeting(standUp)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        #expect(home.meetings.map(\.title) == ["Pricing review", "Stand-up"])

        let clients = try #require(home.newFolder(named: "  Clients "))
        #expect(home.folders.map(\.name) == ["Clients"])
        #expect(home.newFolder(named: "   ") == nil)
        home.moveMeeting(pricing.id, to: clients)
        home.showMeetings(.folder(clients))
        #expect(home.page == .meetings)
        #expect(home.sidebarItem == .meetings(.folder(clients)))
        #expect(home.meetingsTitle == "Clients")
        #expect(home.shownMeetings.map(\.title) == ["Pricing review"])
        #expect(home.meetingCount(.folder(clients)) == 1)
        #expect(home.meetingCount(.all) == 2)
        #expect(home.meetingCount(.unfiled) == 1)

        home.renameFolder(clients, to: "Customers")
        #expect(home.meetingsTitle == "Customers")
        home.deleteFolder(clients)
        #expect(home.folders.isEmpty)
        #expect(home.meetingShelf == .all)
        #expect(home.meetings.first { $0.id == pricing.id }?.folderID == nil)
        #expect(home.meetingCount(.unfiled) == 2)

        home.choose(.page(.dictations))
        #expect(home.page == .dictations)
        home.choose(.meetings(.all))
        #expect(home.page == .meetings)
        #expect(home.meetingsTitle == "All Meetings")
    }

    @Test func unfiledListsTheMeetingsInNoFolder() throws {
        let harness = MeetingHarness()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000, app: .meet)
        try harness.store.saveMeeting(pricing)
        try harness.store.saveMeeting(standUp)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        let clients = try #require(home.newFolder(named: "Clients"))
        home.moveMeeting(pricing.id, to: clients)

        home.choose(.meetings(.unfiled))
        #expect(home.sidebarItem == .meetings(.unfiled))
        #expect(home.meetingsTitle == "Unfiled")
        #expect(home.shownMeetings.map(\.title) == ["Stand-up"])
        #expect(home.meetingCount(.unfiled) == 1)

        // A meeting whose folder is gone, as when another Mac deleted it, is unfiled.
        var lost = standUp
        lost.folderID = UUID()
        try harness.store.saveMeeting(lost)
        home.meetingsChanged()
        #expect(home.shownMeetings.map(\.title) == ["Stand-up"])
        home.moveMeetings([pricing.id], to: nil)
        #expect(home.shownMeetings.map(\.title) == ["Pricing review", "Stand-up"])
    }

    @Test func selectedMeetingsMoveCopyAndDeleteTogether() throws {
        let harness = MeetingHarness()
        let first = meeting("Kick-off", at: 1_000)
        let second = meeting("Stand-up", at: 3_000, app: .meet)
        let third = meeting("Pricing review", at: 5_000)
        for item in [first, second, third] { try harness.store.saveMeeting(item) }
        try harness.store.setTurns([MeetingTurn(start: 1, end: 2, speaker: .you, text: "Hello.")], ofMeeting: first.id)
        try harness.store.setTurns(
            [MeetingTurn(start: 3, end: 4, speaker: .others, text: "Forty seats.")], ofMeeting: third.id
        )
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeetings(.all)
        #expect(home.shownMeetings.map(\.id) == [third.id, second.id, first.id])

        // A click selects only while selecting; Shift selects every meeting in between.
        home.toggleMeeting(third.id)
        #expect(home.selectedMeetings.isEmpty)
        home.selectMeetings()
        home.toggleMeeting(third.id)
        home.toggleMeeting(first.id, extending: true)
        #expect(home.selectedMeetings == [first.id, second.id, third.id])
        home.toggleMeeting(second.id)
        #expect(home.selectedMeetings == [first.id, third.id])
        // A drag from a selected row carries the selection, in the list's order.
        #expect(home.draggedMeetings(from: first.id) == [third.id, first.id])
        #expect(home.draggedMeetings(from: second.id) == [second.id])

        // Copy: the transcripts, oldest first, each with its heading. Selecting goes on.
        #expect(home.canCopySelectedMeetings)
        home.copySelectedMeetings()
        let copied = try #require(harness.base.system.copied.last)
        #expect(copied.hasPrefix("Kick-off\n"))
        #expect(copied.contains("[00:01] You: Hello.\n\n\nPricing review\n"))
        #expect(copied.hasSuffix("[00:03] Others: Forty seats."))
        #expect(home.copiedSelection)
        #expect(home.isSelectingMeetings)

        // Move to: they move, and selecting stops.
        let clients = try #require(home.newFolder(named: "Clients"))
        home.moveSelectedMeetings(to: clients)
        #expect(!home.isSelectingMeetings)
        #expect(home.selectedMeetings.isEmpty)
        #expect(home.meetingCount(.folder(clients)) == 2)
        #expect(home.meetings.first { $0.id == second.id }?.folderID == nil)

        // A new folder made for the selection holds it.
        home.selectMeetings()
        home.toggleMeeting(second.id)
        home.moveSelectedMeetings(toNewFolderNamed: "Team")
        let team = try #require(home.folders.first { $0.name == "Team" })
        #expect(home.meetings.first { $0.id == second.id }?.folderID == team.id)
        #expect(home.shownMeetings.count == 3)

        // Another shelf lets the selection go.
        home.selectMeetings()
        home.toggleMeeting(third.id)
        home.showMeetings(.unfiled)
        #expect(!home.isSelectingMeetings)
        home.showMeetings(.all)

        // Delete: gone with any sound kept of them, and selecting stops.
        home.selectMeetings()
        home.toggleMeeting(first.id)
        home.toggleMeeting(second.id)
        home.deleteSelectedMeetings()
        #expect(home.meetings.map(\.id) == [third.id])
        #expect(Set(harness.recorder.deleted) == [first.id, second.id])
        #expect(!home.isSelectingMeetings)
    }

    @Test func meetingsDroppedOnAFolderOrUnfiledMoveThere() throws {
        let harness = MeetingHarness()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000, app: .meet)
        try harness.store.saveMeeting(pricing)
        try harness.store.saveMeeting(standUp)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        let clients = try #require(home.newFolder(named: "Clients"))
        let team = try #require(home.newFolder(named: "Team"))

        #expect(home.drop([.meetings([pricing.id, standUp.id])], on: .folder(clients)))
        #expect(home.meetingCount(.folder(clients)) == 2)
        #expect(home.drop([.meetings([standUp.id])], on: .unfiled))
        #expect(home.meetingCount(.unfiled) == 1)
        // Nothing drops on All Meetings, and a folder drops only on another folder, taking its place.
        #expect(!home.drop([.meetings([pricing.id])], on: .all))
        #expect(!home.drop([.folder(team)], on: .unfiled))
        #expect(!home.drop([.folder(team)], on: .folder(team)))
        #expect(home.drop([.folder(team)], on: .folder(clients)))
        #expect(home.folders.map(\.name) == ["Team", "Clients"])
    }

    @Test func foldersStayInTheOrderTheyAreDraggedTo() throws {
        let harness = MeetingHarness()
        let home = HomeViewModel(services: harness.services)
        home.reload()
        let clients = try #require(home.newFolder(named: "Clients"))
        let team = try #require(home.newFolder(named: "Team"))
        let hiring = try #require(home.newFolder(named: "Hiring"))

        home.moveFolders(from: [2], to: 0)
        #expect(home.folders.map(\.id) == [hiring, clients, team])
        home.moveFolder(hiring, toPlaceOf: team)
        #expect(home.folders.map(\.id) == [clients, team, hiring])
        home.moveFolder(team, toPlaceOf: clients)
        #expect(home.folders.map(\.id) == [team, clients, hiring])
        // Renamed, a folder keeps its place; a new one comes last.
        home.renameFolder(clients, to: "Customers")
        #expect(home.folders.map(\.id) == [team, clients, hiring])
        let oneOnOnes = try #require(home.newFolder(named: "1:1s"))
        #expect(home.folders.last?.id == oneOnOnes)
    }

    @Test func aMeetingInNoFolderIsOfferedTheFolderItsNameSuggestsAndMovesWithOneClick() throws {
        let harness = MeetingHarness()
        let first = meeting("Weekly sync", at: 1_000, app: .meet)
        let second = meeting("Weekly sync", at: 3_000, app: .meet)
        let third = meeting("Weekly sync", at: 5_000, app: .meet)
        let lumen = meeting("Call with Lumen Books", at: 4_000)
        for item in [first, second, third, lumen] { try harness.store.saveMeeting(item) }
        let home = HomeViewModel(services: harness.services)
        home.reload()
        #expect(home.folderSuggestions.isEmpty)
        let team = try #require(home.newFolder(named: "Team"))
        home.moveMeetings([first.id, second.id], to: team)

        #expect(home.suggestedFolder(for: third.id)?.id == team)
        let found = try #require(home.folderSuggestions[third.id])
        #expect(found.reasonText(folderName: "Team") == "Named like 2 meetings in Team")
        #expect(home.suggestedFolder(for: lumen.id) == nil)
        #expect(home.suggestedFolder(for: first.id) == nil)

        home.fileSuggested(third.id)
        #expect(home.meetings.first { $0.id == third.id }?.folderID == team)
        #expect(home.folderSuggestions.isEmpty)

        // Settings can turn suggestions off.
        try harness.store.saveMeeting(meeting("Weekly sync", at: 7_000, app: .meet))
        home.meetingsChanged()
        #expect(home.folderSuggestions.count == 1)
        var preferences = try harness.base.settings.preferences()
        preferences.meetingSuggestsFolders = false
        try harness.base.settings.setPreferences(preferences)
        home.reload()
        #expect(!home.suggestsFolders)
        #expect(home.folderSuggestions.isEmpty)
    }

    @Test func unfiledShowsTheFolderToMoveEachMeetingToAndFilesThemTogether() throws {
        let harness = MeetingHarness()
        let syncs = [meeting("Weekly sync", at: 1_000), meeting("Weekly sync", at: 2_000)]
        let backend = meeting("Interview: backend engineer", at: 3_000)
        let weekly = meeting("Weekly sync", at: 6_000)
        let frontend = meeting("Interview: frontend engineer", at: 5_000)
        let lumen = meeting("Call with Lumen Books", at: 4_000)
        for item in syncs + [backend, weekly, frontend, lumen] { try harness.store.saveMeeting(item) }
        let home = HomeViewModel(services: harness.services)
        home.reload()
        let team = try #require(home.newFolder(named: "Team"))
        let hiring = try #require(home.newFolder(named: "Hiring"))
        home.moveMeetings(syncs.map(\.id), to: team)
        home.moveMeetings([backend.id], to: hiring)
        home.showMeetings(.unfiled)

        #expect(home.shownMeetings.map(\.title) == ["Weekly sync", "Interview: frontend engineer", "Call with Lumen Books"])
        #expect(home.filingTarget(weekly.id)?.id == team)
        // "Interview" and "engineer" are only in Hiring's meetings.
        #expect(home.filingTarget(frontend.id)?.id == hiring)
        #expect(home.folderSuggestions[frontend.id]?.reason == .name(count: 1))
        #expect(home.filingTarget(lumen.id) == nil)
        #expect(home.fileableMeetings == [weekly.id, frontend.id])

        // Choosing a folder moves nothing until Move; Choose Folder takes the suggestion's place too.
        home.chooseFiling(hiring, for: lumen.id)
        home.chooseFiling(nil, for: frontend.id)
        #expect(home.filingTarget(lumen.id)?.id == hiring)
        #expect(home.filingTarget(frontend.id) == nil)
        #expect(home.meetingCount(.unfiled) == 3)
        home.file(lumen.id)
        #expect(home.meetings.first { $0.id == lumen.id }?.folderID == hiring)
        #expect(home.filingChoices[lumen.id] == nil)

        home.fileAllShown()
        #expect(home.meetings.first { $0.id == weekly.id }?.folderID == team)
        #expect(home.shownMeetings.map(\.title) == ["Interview: frontend engineer"])
        #expect(home.fileableMeetings.isEmpty)
        // Only Unfiled files them.
        home.showMeetings(.all)
        home.chooseFiling(team, for: frontend.id)
        #expect(home.fileableMeetings.isEmpty)
    }

    /// On 18 December 2026 the maintainer asked for a folder to be proposed, with a name, when none fits: for a
    /// repeating calendar meeting such as a developer stand-up, or for a project.
    @Test func aMeetingNoFolderFitsIsOfferedANewFolderThatOneClickMakes() throws {
        let harness = MeetingHarness()
        var standUps = [meeting("Developer Stand-up", at: 1_000, app: .meet), meeting("Developer Stand-up", at: 90_000, app: .meet)]
        for index in standUps.indices { standUps[index].calendarSeries = "standup" }
        let atlas = [meeting("Project Atlas kick-off", at: 2_000), meeting("Pricing for Project Atlas", at: 3_000)]
        let lone = meeting("Dentist", at: 4_000)
        for item in standUps + atlas + [lone] { try harness.store.saveMeeting(item) }
        let home = HomeViewModel(services: harness.services)
        home.reload()
        #expect(home.folderSuggestions.isEmpty)
        let offer = try #require(home.folderOffer(for: standUps[0].id))
        #expect(offer == FolderOffer(
            folderName: "Developer Stand-up", reason: "Repeats in your calendar, 2 meetings so far", isNew: true,
            action: "Makes the folder “Developer Stand-up” and moves 2 meetings into it."
        ))
        #expect(offer.title == "New Folder “Developer Stand-up”")
        #expect(home.folderOffer(for: atlas[0].id)?.folderName == "Project Atlas")
        #expect(home.folderOffer(for: lone.id) == nil)

        home.fileSuggested(standUps[1].id)
        let folder = try #require(home.folders.first { $0.name == "Developer Stand-up" })
        #expect(home.meetings.filter { $0.folderID == folder.id }.count == 2)
        // The stand-up's next time is offered the folder now made.
        var next = meeting("Developer Stand-up", at: 180_000, app: .meet)
        next.calendarSeries = "standup"
        try harness.store.saveMeeting(next)
        home.meetingsChanged()
        #expect(home.folderOffer(for: next.id) == FolderOffer(
            folderName: "Developer Stand-up", reason: "Same calendar series as 2 meetings in Developer Stand-up", isNew: false
        ))

        // Unfiled counts the folders to make in File Suggested, which makes them.
        home.showMeetings(.unfiled)
        #expect(Set(home.fileableMeetings) == Set([next.id] + atlas.map(\.id)))
        home.fileAllShown()
        let project = try #require(home.folders.first { $0.name == "Project Atlas" })
        #expect(home.meetings.filter { $0.folderID == project.id }.count == 2)
        #expect(home.meetings.first { $0.id == next.id }?.folderID == folder.id)
        #expect(home.shownMeetings.map(\.title) == ["Dentist"])
    }

    @Test func searchShowsTheTurnWithTheWordsAndKeepsOnlyListedMeetingsSelected() async throws {
        let harness = MeetingHarness()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000, app: .meet)
        try harness.store.saveMeeting(pricing)
        try harness.store.saveMeeting(standUp)
        let invoice = MeetingTurn(start: 2, end: 4, speaker: .others, text: "The invoice went out.")
        try harness.store.setTurns(
            [MeetingTurn(start: 0, end: 1, speaker: .you, text: "Hi."), invoice], ofMeeting: standUp.id
        )
        let home = HomeViewModel(services: harness.services)
        home.searchDelay = .zero
        home.reload()
        home.showMeetings(.all)
        home.selectMeetings()
        home.toggleMeeting(pricing.id)
        home.toggleMeeting(standUp.id)

        home.search = "invoice"
        await home.searchSettled()
        #expect(home.shownMeetings.map(\.id) == [standUp.id])
        #expect(home.meetingLines == [standUp.id: invoice])
        #expect(home.selectedMeetings == [standUp.id])
        // Found by its name, a meeting shows no line.
        home.search = "pricing"
        await home.searchSettled()
        #expect(home.shownMeetings.map(\.id) == [pricing.id])
        #expect(home.meetingLines.isEmpty)
    }

    @Test func homeCountsTheMeetingsAndReadsThemAgainWhenOneMoves() async throws {
        let harness = MeetingHarness()
        let start = Date().addingTimeInterval(-3 * 3_600)
        let pricing = Meeting(title: "Pricing review", startedAt: start, endedAt: start.addingTimeInterval(1_800))
        try harness.store.saveMeeting(pricing)
        try harness.store.setTurns([
            MeetingTurn(start: 0, end: 30, speaker: .you, text: "Shall we start?"),
            MeetingTurn(start: 30, end: 120, speaker: .speaker(1), text: "Yes, the numbers first."),
        ], ofMeeting: pricing.id)
        let home = HomeViewModel(services: harness.services)
        home.period = .all
        home.reload()
        #expect(home.summary.everMet)
        #expect(home.summary.meetings.count == 1)
        #expect(home.summary.meetings.seconds == 1_800)
        #expect(home.summary.meetings.yourShare == 0.25)
        #expect(home.summary.meetings.topFolder == nil)

        // The open window reads Home's numbers again once a meeting moved into a folder.
        home.isShown = true
        let clients = try #require(home.newFolder(named: "Clients"))
        home.moveMeeting(pricing.id, to: clients)
        await home.readingSettled()
        #expect(home.summary.meetings.topFolder == HomeSummary.TopFolder(name: "Clients", seconds: 1_800))
    }

    @Test func searchFindsMeetingsByNameAppOrWhatWasSaid() async throws {
        let harness = MeetingHarness()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000, app: .meet)
        try harness.store.saveMeeting(pricing)
        try harness.store.saveMeeting(standUp)
        try harness.store.setTurns(
            [MeetingTurn(start: 2, end: 4, speaker: .others, text: "The invoice went out.")], ofMeeting: standUp.id
        )
        let home = HomeViewModel(services: harness.services)
        home.searchDelay = .zero
        home.reload()
        home.showMeetings(.all)
        home.search = "invoice"
        await home.searchSettled()
        #expect(home.shownMeetings.map(\.id) == [standUp.id])
        home.search = "zoom"
        await home.searchSettled()
        #expect(home.shownMeetings.map(\.id) == [pricing.id])
        home.search = "pricing"
        await home.searchSettled()
        #expect(home.shownMeetings.map(\.id) == [pricing.id])
        home.search = "nothing like it"
        await home.searchSettled()
        #expect(home.shownMeetings.isEmpty)
    }

    @Test func aMeetingCopiesWholeWithoutTimesOrATurnAtATime() throws {
        let harness = MeetingHarness()
        let pricing = meeting("Pricing review", at: 5_000)
        try harness.store.saveMeeting(pricing)
        try harness.store.setTurns(
            [
                MeetingTurn(start: 12, end: 15, speaker: .others, text: "Thanks for the time."),
                MeetingTurn(start: 31, end: 33, speaker: .you, text: "Forty seats."),
            ],
            ofMeeting: pricing.id
        )
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(pricing.id)
        #expect(home.page == .meetings)
        #expect(home.openMeeting?.id == pricing.id)
        #expect(home.openTurns.count == 2)

        home.copyMeeting(pricing)
        let full = try #require(harness.base.system.copied.last)
        #expect(full.hasPrefix("Pricing review\n"))
        #expect(full.hasSuffix(" · Zoom\n\n[00:12] Others: Thanks for the time.\n\n[00:31] You: Forty seats."))
        #expect(home.copiedID == pricing.id)
        home.copyMeeting(pricing, style: .withoutTimes)
        #expect(harness.base.system.copied.last?.hasSuffix("\n\nOthers: Thanks for the time.\n\nYou: Forty seats.") == true)
        home.copyMeeting(pricing, style: .textOnly)
        #expect(harness.base.system.copied.last == "Thanks for the time.\n\nForty seats.")

        home.copyTurn(home.shownTurns[1])
        #expect(harness.base.system.copied.last == "Forty seats.")
        #expect(home.copiedTurn == 1)
        #expect(home.openTalkTime.map(\.speaker.name) == ["Others", "You"])
        home.transcriptSearch = "thanks"
        #expect(home.shownTurns.map(\.id) == [0])
        #expect(home.openTalkTime.map(\.speaker.name) == ["Others", "You"], "The search hides turns, not their talk")
        home.openMeetingID = nil
        #expect(home.openTurns.isEmpty)
        #expect(home.shownTurns.isEmpty)
        #expect(home.openTalkTime.isEmpty)
    }

    /// A turn's row is drawn again only when what it shows changed, not because the page made its actions again.
    @Test func aTurnRowIsTheSameWhileWhatItShowsIs() {
        let shown = HomeViewModel.ShownTurn(id: 0, turn: Self.callTurns[0])
        let row = MeetingTurnRow(shown: shown, timeWidth: 46, isCopied: false, copy: {})
        #expect(row == MeetingTurnRow(shown: shown, timeWidth: 46, isCopied: false, toggle: { _ in }, copy: {}))
        #expect(row != MeetingTurnRow(shown: shown, timeWidth: 46, isCopied: true, copy: {}))
        #expect(row != MeetingTurnRow(shown: shown, timeWidth: 46, isCopied: false, isSelecting: true, copy: {}))
        let other = HomeViewModel.ShownTurn(id: 1, turn: Self.callTurns[1])
        #expect(row != MeetingTurnRow(shown: other, timeWidth: 46, isCopied: false, copy: {}))
    }

    @Test func aMeetingIsRenamedAndDeletedWithItsSound() throws {
        let harness = MeetingHarness()
        var failed = meeting("Meeting", at: 5_000, app: .mac)
        failed.state = .failed
        failed.problem = "Parakeet stopped."
        try harness.store.saveMeeting(failed)
        harness.recorder.sounds[failed.id] = MeetingSound(
            you: URL(fileURLWithPath: "/tmp/oman-test-recordings/failed/you.wav"), others: nil, duration: 5
        )
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(failed.id)
        #expect(home.openSoundKept)

        home.renameMeeting(failed.id, to: "   ")
        #expect(home.openMeeting?.title == "Meeting")
        home.renameMeeting(failed.id, to: " Sprint review ")
        #expect(home.openMeeting?.title == "Sprint review")

        home.deleteMeeting(failed.id)
        #expect(home.meetings.isEmpty)
        #expect(home.openMeetingID == nil)
        #expect(harness.recorder.deleted == [failed.id])
    }

    private static let callTurns = [
        MeetingTurn(start: 2, end: 5, speaker: .you, text: "Can you hear me?"),
        MeetingTurn(start: 6, end: 9, speaker: .others, text: "Yes, one moment."),
        MeetingTurn(start: 12, end: 20, speaker: .others, text: "Thanks for the time."),
        MeetingTurn(start: 31, end: 40, speaker: .you, text: "Forty seats."),
        MeetingTurn(start: 50, end: 55, speaker: .others, text: "Bye, can you send the deck?"),
    ]

    @Test func aSpeakerIsRenamedInEveryTurnOfTheMeetingAndYouStays() throws {
        let harness = MeetingHarness()
        let call = meeting("Pricing review", at: 5_000)
        let turns = [
            MeetingTurn(start: 2, end: 5, speaker: .you, text: "Can you hear me?"),
            MeetingTurn(start: 6, end: 9, speaker: .speaker(1), text: "Yes, one moment."),
            MeetingTurn(start: 12, end: 20, speaker: .speaker(2), text: "Thanks for the time."),
            MeetingTurn(start: 31, end: 40, speaker: .speaker(1), text: "Forty seats."),
        ]
        try harness.store.saveMeeting(call)
        try harness.store.setTurns(turns, ofMeeting: call.id)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(call.id)

        home.renameSpeaker(.speaker(1), to: "  Ana Lee ")
        #expect(home.openTurns.map(\.speaker.name) == ["You", "Ana Lee", "Speaker 2", "Ana Lee"])
        #expect(try harness.store.turns(ofMeeting: call.id).map(\.text) == turns.map(\.text), "Only names change")
        #expect(MeetingTalkTime.of(home.openTurns).map(\.speaker.name) == ["Ana Lee", "Speaker 2", "You"])
        #expect(home.openTalkTime == MeetingTalkTime.of(home.openTurns), "The page's talk time follows the new name")

        // Speaker 2 was Ana too, heard as another voice: one name makes them one person.
        home.renameSpeaker(.speaker(2), to: "ana lee")
        #expect(home.openTurns.map(\.speaker.name) == ["You", "Ana Lee", "ana lee", "Ana Lee"])
        home.renameSpeaker(MeetingSpeaker(rawValue: "ana lee"), to: "Ana Lee")
        #expect(Set(home.openTurns.dropFirst().map(\.speaker)) == [MeetingSpeaker(rawValue: "Ana Lee")])

        // You is the microphone's, and a name can't be You or empty.
        home.renameSpeaker(.you, to: "Roman")
        home.renameSpeaker(MeetingSpeaker(rawValue: "Ana Lee"), to: "You")
        home.renameSpeaker(MeetingSpeaker(rawValue: "Ana Lee"), to: "   ")
        #expect(home.openTurns.map(\.speaker.name) == ["You", "Ana Lee", "Ana Lee", "Ana Lee"])

        // Typing a number or Others gives the voice back its number, or makes it one of the others.
        home.renameSpeaker(MeetingSpeaker(rawValue: "Ana Lee"), to: "Speaker 3")
        #expect(home.openTurns.dropFirst().allSatisfy { $0.speaker == .speaker(3) })
        home.renameSpeaker(.speaker(3), to: "others")
        #expect(home.openTurns.dropFirst().allSatisfy { $0.speaker == .others })
    }

    @Test func aNameTypedForASpeakerReadsAsOneOfOmanAIsOwnOrAsAPerson() {
        #expect(MeetingSpeaker.typed("Olga Nistreanu") == MeetingSpeaker(rawValue: "Olga Nistreanu"))
        #expect(MeetingSpeaker.typed("  Olga  \n") == MeetingSpeaker(rawValue: "Olga"))
        #expect(MeetingSpeaker.typed("Speaker 2") == .speaker(2))
        #expect(MeetingSpeaker.typed("speaker4") == .speaker(4))
        #expect(MeetingSpeaker.typed("OTHERS") == .others)
        #expect(MeetingSpeaker.typed("you") == nil)
        #expect(MeetingSpeaker.typed("You") == nil)
        #expect(MeetingSpeaker.typed("") == nil)
        #expect(MeetingSpeaker.typed(String(repeating: "a", count: 200))?.rawValue.count == 80)
    }

    @Test func selectedTurnsAreDeletedTogetherWithThePicturesUnderThem() throws {
        let harness = MeetingHarness()
        let pictures = FakePictureStore()
        harness.pictures = pictures
        let call = meeting("Pricing review", at: 5_000)
        try harness.store.saveMeeting(call)
        try harness.store.setTurns(Self.callTurns, ofMeeting: call.id)
        let waiting = MeetingPicture(meetingID: call.id, at: 7, text: "Waiting for others to join")
        let prices = MeetingPicture(meetingID: call.id, at: 33, text: "Prices")
        try pictures.addPicture(waiting, jpeg: nil)
        try pictures.addPicture(prices, jpeg: nil)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(call.id)

        home.toggleTurn(0)
        #expect(home.selectedTurns.isEmpty, "Nothing is selected before Select")
        home.selectTurns()
        #expect(home.isSelectingTurns)
        home.toggleTurn(0)
        home.toggleTurn(1)
        home.toggleTurn(4)
        home.toggleTurn(4)
        #expect(home.selectedTurns == [0, 1])
        #expect(home.picturesOfSelectedTurns.map(\.id) == [waiting.id])

        home.deleteSelectedTurns()
        #expect(!home.isSelectingTurns)
        #expect(home.selectedTurns.isEmpty)
        #expect(try harness.store.turns(ofMeeting: call.id) == Array(Self.callTurns[2...]))
        #expect(home.openTurns.first?.start == 12, "The other turns keep their times")
        #expect(try pictures.pictures(ofMeeting: call.id).map(\.id) == [prices.id])
        #expect(home.picturesByTurn[1]?.map(\.id) == [prices.id])

        home.selectTurns()
        home.toggleTurn(0)
        home.openMeetingID = nil
        #expect(!home.isSelectingTurns, "Leaving the meeting stops selecting")
        #expect(home.selectedTurns.isEmpty)
    }

    @Test func shiftSelectsTheTurnsInBetweenAndASearchLetsGoOfWhatItHides() throws {
        let harness = MeetingHarness()
        let call = meeting("Pricing review", at: 5_000)
        try harness.store.saveMeeting(call)
        try harness.store.setTurns(Self.callTurns, ofMeeting: call.id)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(call.id)
        home.selectTurns()

        home.toggleTurn(1)
        home.toggleTurn(4, extending: true)
        #expect(home.selectedTurns == [1, 2, 3, 4])
        home.toggleTurn(2)
        #expect(home.selectedTurns == [1, 3, 4])
        home.toggleTurn(0, extending: true)
        #expect(home.selectedTurns == [0, 1, 2, 3, 4], "From the turn clicked last")

        home.transcriptSearch = "can you"
        #expect(home.shownTurns.map(\.id) == [0, 4])
        #expect(home.selectedTurns == [0, 4], "Only turns on show stay selected, so only they are deleted")
        home.toggleTurn(0)
        home.toggleTurn(4)
        home.toggleTurn(0)
        home.toggleTurn(4, extending: true)
        #expect(home.selectedTurns == [0, 4], "Shift skips the turns the search hides")

        home.stopSelectingTurns()
        #expect(!home.isSelectingTurns)
        #expect(home.selectedTurns.isEmpty)
        #expect(try harness.store.turns(ofMeeting: call.id) == Self.callTurns, "Done deletes nothing")
    }

    @Test func aTranscriptChangedMeanwhileIsNotOverwritten() throws {
        let harness = MeetingHarness()
        let call = meeting("Pricing review", at: 5_000)
        try harness.store.saveMeeting(call)
        try harness.store.setTurns(Self.callTurns, ofMeeting: call.id)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(call.id)
        home.selectTurns()
        home.toggleTurn(0)

        // As when iCloud brings the meeting from another Mac.
        let elsewhere = Array(Self.callTurns.prefix(3))
        try harness.store.setTurns(elsewhere, ofMeeting: call.id)
        home.deleteSelectedTurns()
        #expect(try harness.store.turns(ofMeeting: call.id) == elsewhere)
        #expect(home.openTurns == elsewhere)
        #expect(home.selectedTurns.isEmpty)
    }

    @Test func deleteAsksWithHowManyTurnsAndPicturesGo() {
        let one = MeetingsUI.deleteQuestion(turns: 1, pictures: 0)
        #expect(one.title == "Delete 1 turn?")
        #expect(one.detail == "What was said in it is deleted from this meeting. This can't be undone.")
        let three = MeetingsUI.deleteQuestion(turns: 3, pictures: 1)
        #expect(three.title == "Delete 3 turns?")
        #expect(three.detail.hasPrefix("What was said in them and the screen picture under them are deleted"))
        #expect(MeetingsUI.deleteQuestion(turns: 2, pictures: 4).detail.hasPrefix(
            "What was said in them and the 4 screen pictures under them are deleted"
        ))
    }

    @Test func onlyATranscriptWithTurnsCanBeSelected() throws {
        let harness = MeetingHarness()
        var writing = meeting("Stand-up", at: 1_000, app: .meet)
        writing.state = .transcribing
        try harness.store.saveMeeting(writing)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(writing.id)
        home.selectTurns()
        #expect(!home.isSelectingTurns)
    }

    @Test func recordingFromTheWindowOpensTheRecordingThenItsTranscript() async throws {
        let harness = MeetingHarness()
        let controller = harness.makeController()
        let home = HomeViewModel(services: harness.services)
        home.meetingsController = controller
        controller.onChange = { home.meetingsChanged() }
        home.reload()

        home.record()
        #expect(await eventually { home.openMeetingID != nil })
        #expect(home.page == .meetings)
        #expect(home.openRecording?.id == home.openMeetingID)
        #expect(home.openMeeting?.title == "Meeting")

        home.stopRecording()
        #expect(await eventually { home.openMeeting?.state == .ready })
        #expect(home.openRecording == nil)
    }

    @Test func theToolbarHasWriteThenRecordThenSettingsWhenMeetingsCanBeRecorded() throws {
        let harness = MeetingHarness()
        let controller = harness.makeController()
        let home = HomeViewModel(services: harness.services)
        home.meetingsController = controller
        // Made, and never shown.
        let window = HomeWindowController(model: home)
        let toolbar = try #require(window.window?.toolbar)
        if #available(macOS 26.0, *) {
            // Apart, as three pieces of glass.
            #expect(Array(toolbar.items.map(\.itemIdentifier).suffix(5)) == [
                HomeWindowController.writeItem, .space, HomeWindowController.recordItem, .space,
                HomeWindowController.settingsItem,
            ])
        } else {
            #expect(Array(toolbar.items.map(\.itemIdentifier).suffix(3)) == [
                HomeWindowController.writeItem, HomeWindowController.recordItem, HomeWindowController.settingsItem,
            ])
        }
    }
}
