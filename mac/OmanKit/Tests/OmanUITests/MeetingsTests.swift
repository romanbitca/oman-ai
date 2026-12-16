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
        home.showMeetings(in: clients)
        #expect(home.page == .meetings)
        #expect(home.sidebarItem == .meetings(folder: clients))
        #expect(home.meetingsTitle == "Clients")
        #expect(home.shownMeetings.map(\.title) == ["Pricing review"])
        #expect(home.meetingCount(in: clients) == 1)
        #expect(home.meetingCount(in: nil) == 2)

        home.renameFolder(clients, to: "Customers")
        #expect(home.meetingsTitle == "Customers")
        home.deleteFolder(clients)
        #expect(home.folders.isEmpty)
        #expect(home.meetingFolder == nil)
        #expect(home.meetings.first { $0.id == pricing.id }?.folderID == nil)

        home.choose(.page(.dictations))
        #expect(home.page == .dictations)
        home.choose(.meetings(folder: nil))
        #expect(home.page == .meetings)
        #expect(home.meetingsTitle == "All Meetings")
    }

    @Test func searchFindsMeetingsByNameAppOrWhatWasSaid() throws {
        let harness = MeetingHarness()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000, app: .meet)
        try harness.store.saveMeeting(pricing)
        try harness.store.saveMeeting(standUp)
        try harness.store.setTurns(
            [MeetingTurn(start: 2, end: 4, speaker: .others, text: "The invoice went out.")], ofMeeting: standUp.id
        )
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeetings(in: nil)
        home.search = "invoice"
        #expect(home.shownMeetings.map(\.id) == [standUp.id])
        home.search = "zoom"
        #expect(home.shownMeetings.map(\.id) == [pricing.id])
        home.search = "pricing"
        #expect(home.shownMeetings.map(\.id) == [pricing.id])
        home.search = "nothing like it"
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
        home.transcriptSearch = "thanks"
        #expect(home.shownTurns.map(\.id) == [0])
        home.openMeetingID = nil
        #expect(home.openTurns.isEmpty)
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

    @Test func theToolbarHasRecordBeforeSettingsWhenMeetingsCanBeRecorded() throws {
        let harness = MeetingHarness()
        let controller = harness.makeController()
        let home = HomeViewModel(services: harness.services)
        home.meetingsController = controller
        // Made, and never shown.
        let window = HomeWindowController(model: home)
        let toolbar = try #require(window.window?.toolbar)
        #expect(Array(toolbar.items.map(\.itemIdentifier).suffix(2)) == [
            HomeWindowController.recordItem, HomeWindowController.settingsItem,
        ])
    }
}
