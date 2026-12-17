import Foundation
import Testing
@testable import OmanCore
@testable import OmanSpeech

/// Downloads the models and runs them on sentences spoken by macOS's `say`, through the same live path the
/// microphone uses, a tenth of a second at a time. Off unless OMAN_LIVE_SPEECH=1 is set: the downloads come to
/// about 4 GB. OMAN_SPEECH_MODELS sets where they go; by default a folder in the temporary directory, kept
/// between runs. OMAN_LIVE_ONLY takes a comma-separated list of parakeetEnglish, nemotron, parakeet and whisper,
/// and of the identifiers of the other models that read again: parakeet-tdt-v2, parakeet-redux, whisper-small and
/// whisper-large-v3.
@Suite(.serialized) struct DownloadedModelTests {
    static var environment: [String: String] { ProcessInfo.processInfo.environment }
    static func isOn(_ name: String) -> Bool {
        guard environment["OMAN_LIVE_SPEECH"] == "1" else { return false }
        guard let only = environment["OMAN_LIVE_ONLY"], !only.isEmpty else { return true }
        return only.split(separator: ",").contains { $0 == name }
    }

    static var modelsDirectory: URL {
        if let path = environment["OMAN_SPEECH_MODELS"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("oman-speech-models", isDirectory: true)
    }

    private static let english = "Please send the report to Anna before Friday. Thank you."
    private static let longDictation = """
        Good morning everyone. I wanted to share a quick update on the launch plan before our meeting on Thursday. \
        The design team finished the new onboarding screens last night, and they look great on both the phone and \
        the tablet. We still need final copy for the welcome email, so please send your notes to Maria by Wednesday \
        afternoon. Engineering fixed the login bug that some customers reported last week, and the fix goes out with \
        tomorrow's release. Support asked for a short guide to the new billing page, and I think we can write it \
        together on Friday. The budget for the spring campaign is approved, but we have to cut the video project in \
        half, so let's talk about which parts matter most. Finally, remember that the office is closed on Monday for \
        the holiday. Thank you, and have a great week.
        """
    private static let french = "Bonjour, je voudrais réserver une table pour deux personnes ce soir."

    private func timed<T>(_ label: String, _ body: () async throws -> T) async rethrows -> T {
        let started = Date()
        let value = try await body()
        print("\(label) took \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        return value
    }

    /// The models already downloaded hear a kept take again, from its sound in memory. Nothing is downloaded:
    /// a model not there is skipped. OMAN_LIVE_ONLY=hearAgain runs this alone.
    @Test func keptTakesAreHeardAgain() async throws {
        guard Self.isOn("hearAgain") else { return }
        let service = SpeechService(modelsDirectory: Self.modelsDirectory)
        let url = try SpokenSample.make(Self.english)
        let take = SpokenTake(samples: try SpeechAudio.samples(ofFile: url))
        var heardBy: [DictationModel] = []
        for model in DictationModel.allCases {
            let language = await service.defaultLanguage(for: model)
            guard await service.status(of: model, language: language) == .ready else { continue }
            let text = try await timed("\(model.displayName) hearing again") {
                try await service.hearAgain(take, model: model, language: language, words: [])
            }
            print("\(model.displayName) heard again:", text)
            #expect(text.lowercased().contains("report"), "\(model.displayName)")
            heardBy.append(model)
        }
        print("Heard again by:", heardBy.map(\.displayName).joined(separator: ", "))
        #expect(!heardBy.isEmpty)
    }

    /// Automatic limited to two languages chooses between them only. Needs a Whisper model downloaded.
    @Test func whisperChoosesOnlyAmongTheLanguagesGiven() async throws {
        guard Self.isOn("hearAgain") else { return }
        let candidates: [DictationModel] = [.whisperSmall, .whisper, .whisperLarge]
        let roots: [DictationModel: String] = [
            .whisperSmall: "whisper-small", .whisper: "whisper", .whisperLarge: "whisper-large-v3",
        ]
        for model in candidates {
            guard let folder = roots[model] else { continue }
            let engine = WhisperEngine(model: model, root: Self.modelsDirectory.appendingPathComponent(folder))
            guard await engine.isDownloaded else { continue }
            let french = try SpeechAudio.samples(ofFile: SpokenSample.make(Self.french, voice: "Amélie"))
            let free = try await engine.detectLanguage(french, among: ["en", "fr"])
            let limited = try await engine.detectLanguage(french, among: ["en", "ro"])
            print("\(model.displayName): among en, fr: \(free ?? "none"); among en, ro: \(limited ?? "none")")
            #expect(free == "fr")
            #expect(limited == "en" || limited == "ro")
            return
        }
        print("No Whisper model downloaded: skipped")
    }

    @Test func parakeetUnifiedStreamsEnglish() async throws {
        guard Self.isOn("parakeetEnglish") else { return }
        let engine = StreamingEngine(kind: .parakeetEnglish, root: Self.modelsDirectory.appendingPathComponent("parakeet-unified-en"))
        if await !engine.isDownloaded {
            try await timed("Parakeet Unified download") { try await engine.download { _ in } }
        }
        let url = try SpokenSample.make(Self.english)
        let (live, text, first) = try await engine.transcribe(file: url, language: DictationLanguage(id: "en"))
        print("Parakeet Unified heard:", text)
        print("Parakeet Unified first words after \(first.map { String(format: "%.2f", $0) } ?? "never") s; live:", live)
        #expect(text.lowercased().contains("report"))
        #expect(text.lowercased().contains("friday"))
        #expect((first ?? 99) < 3)
        #expect(live.count > 2)
    }

    @Test func nemotronStreamsEnglishAndFrench() async throws {
        guard Self.isOn("nemotron") else { return }
        let engine = StreamingEngine(kind: .nemotron, root: Self.modelsDirectory.appendingPathComponent("nemotron-unified"))
        if await !engine.isDownloaded {
            try await timed("Nemotron download") { try await engine.download { _ in } }
        }
        let url = try SpokenSample.make(Self.english)
        let (live, text, first) = try await engine.transcribe(file: url, language: .automatic)
        print("Nemotron heard:", text)
        print("Nemotron first words after \(first.map { String(format: "%.2f", $0) } ?? "never") s; live:", live)
        #expect(text.lowercased().contains("report"))
        #expect((first ?? 99) < 3)

        let frenchURL = try SpokenSample.make(Self.french, voice: "Amélie")
        let (_, frenchText, _) = try await engine.transcribe(file: frenchURL, language: DictationLanguage(id: "fr"))
        print("Nemotron heard French:", frenchText)
        #expect(frenchText.lowercased().contains("table"))
    }

    @Test func parakeetUltraShowsWordsWhileSpeaking() async throws {
        guard Self.isOn("parakeet") else { return }
        let engine = ParakeetEngine(model: .parakeet, version: .ultra, root: Self.modelsDirectory.appendingPathComponent("parakeet"))
        if await !engine.isDownloaded {
            try await timed("Parakeet Ultra download") { try await engine.download { _ in } }
        }
        let url = try SpokenSample.make(Self.english + " " + Self.english)
        let (session, feeding) = try RereadingDictationSession.start(read: { samples in
            try await engine.timedWords(in: samples)
        }, file: url)
        let started = Date()
        let collector = Task {
            var first: TimeInterval?
            var seen: [String] = []
            for await update in session.updates {
                if case .transcript(let live) = update, !live.isEmpty {
                    if first == nil { first = Date().timeIntervalSince(started) }
                    seen.append(live.text)
                }
            }
            return (first, seen)
        }
        await feeding.value
        let text = try await session.finish()
        let (first, seen) = await collector.value
        print("Parakeet Ultra heard:", text)
        print("Parakeet Ultra first words after \(first.map { String(format: "%.2f", $0) } ?? "never") s; live:", seen)
        #expect(text.lowercased().contains("friday"))
        #expect((first ?? 99) < 3)
    }

    /// A long dictation with Parakeet Ultra reads only its end: its last reading is short, it finishes faster than
    /// one reading of the whole take, and its words are those of the whole take read at once.
    /// OMAN_LIVE_ONLY=parakeetLong runs this alone; it plays about a minute of speech in real time.
    @Test func parakeetUltraReadsOnlyTheEndOfALongDictation() async throws {
        guard Self.isOn("parakeetLong") else { return }
        let engine = ParakeetEngine(model: .parakeet, version: .ultra, root: Self.modelsDirectory.appendingPathComponent("parakeet"))
        if await !engine.isDownloaded {
            try await timed("Parakeet Ultra download") { try await engine.download { _ in } }
        }
        let url = try SpokenSample.make(Self.longDictation)
        let all = try SpeechAudio.samples(ofFile: url)
        let readings = ReadLengths()
        let (session, feeding) = try RereadingDictationSession.start(read: { samples in
            await readings.add(samples.count)
            return try await engine.timedWords(in: samples)
        }, file: url)
        let draining = Task { for await _ in session.updates {} }
        await feeding.value
        let finishing = Date()
        let text = try await session.finish()
        let finished = Date().timeIntervalSince(finishing)
        await draining.value

        let readingWhole = Date()
        let whole = try await engine.timedWords(in: all).map(\.text).joined(separator: " ")
        let wholeTook = Date().timeIntervalSince(readingWhole)
        let lengths = await readings.lengths
        let seconds = Double(all.count) / SpeechAudio.sampleRate
        print(String(format: "Parakeet Ultra, a %.0f s take: finished in %.2f s; one reading of it all takes %.2f s",
                     seconds, finished, wholeTook))
        print("Readings, in seconds of sound:", lengths.map { String(format: "%.1f", Double($0) / SpeechAudio.sampleRate) })
        print("Read in pieces:", text)
        print("Read whole:", whole)
        let likeness = WordLikeness.of(text, whole)
        print(String(format: "Words alike: %.1f%%", likeness * 100))
        #expect(Double(lengths.last ?? all.count) < Double(all.count) / 2, "The last reading reads only the end")
        #expect(likeness >= 0.9)
    }

    /// Times the steps after a call of about 18 minutes as they run now, one after another, and with the speaker
    /// split beside the reading, to choose between them, and works out what an hour would take. Needs Parakeet TDT
    /// v2, which it downloads; the speaker split's models download too, 30 MB. OMAN_LIVE_ONLY=meetingSteps runs
    /// this alone.
    @Test func meetingStepsOneAfterAnotherAndSideBySide() async throws {
        guard Self.isOn("meetingSteps") else { return }
        let service = SpeechService(modelsDirectory: Self.modelsDirectory)
        let english = DictationLanguage(id: "en")
        if await service.status(of: .parakeetEnglishV2, language: english) != .ready {
            try await timed("Parakeet TDT v2 download") {
                try await service.download(.parakeetEnglishV2, language: english) { _ in }
            }
        }
        let splitter = VoiceSplitter(directory: Self.modelsDirectory.appendingPathComponent("speaker-split"))
        let (you, others) = try CallSample.make(rounds: 40)
        let seconds = Double((MeetingAudioFile.fileSize(others) - MeetingAudioFile.headerSize) / 2) / SpeechAudio.sampleRate
        print(String(format: "A call of %.1f minutes", seconds / 60))
        // Each model reads once first, so neither order pays for loading it.
        _ = try await service.words(inFile: you)
        _ = try await splitter.voices(inFile: others)

        for round in 1...2 {
            var started = Date()
            let yourWords = try await service.words(inFile: you)
            let theirWords = try await service.words(inFile: others)
            let reading = Date().timeIntervalSince(started)
            started = Date()
            let voices = try await splitter.voices(inFile: others)
            let splitting = Date().timeIntervalSince(started)

            started = Date()
            async let voicesBeside = splitter.voices(inFile: others)
            let yourWordsAgain = try await service.words(inFile: you)
            let theirWordsAgain = try await service.words(inFile: others)
            let voicesAgain = try await voicesBeside
            let sideBySide = Date().timeIntervalSince(started)

            let oneAfterAnother = reading + splitting
            let hour = 3600 / seconds
            print(String(
                format: "Round %d: reading %.1f s, speaker split %.1f s; one after another %.1f s, side by side %.1f s. "
                    + "For an hour: %.0f s one after another, %.0f s side by side",
                round, reading, splitting, oneAfterAnother, sideBySide, oneAfterAnother * hour, sideBySide * hour
            ))
            print("Words, yours and theirs:", yourWords.count, theirWords.count, "voices:", Set(voices.map(\.voice)).count)
            #expect(theirWords.count > 0)
            #expect(yourWordsAgain.count == yourWords.count)
            #expect(theirWordsAgain.count == theirWords.count)
            #expect(Set(voicesAgain.map(\.voice)).count == Set(voices.map(\.voice)).count)
        }
    }

    @Test func whisperHearsEnglishAndShowsWordsOnTheWay() async throws {
        guard Self.isOn("whisper") else { return }
        let engine = WhisperEngine(model: .whisper, root: Self.modelsDirectory.appendingPathComponent("whisper"))
        if await !engine.isDownloaded {
            try await timed("Whisper download") { try await engine.download { _ in } }
        }
        let url = try SpokenSample.make(Self.english)
        let (session, feeding) = try await WhisperDictationSession.start(engine: engine, language: .automatic, file: url)
        let collector = Task {
            var seen: [String] = []
            for await update in session.updates {
                if case .transcript(let live) = update { seen.append(live.text) }
            }
            return seen
        }
        await feeding.value
        let text = try await session.finish()
        print("Whisper heard:", text, "live:", await collector.value)
        #expect(text.lowercased().contains("report"))
        #expect(text.lowercased().contains("friday"))
    }

    @Test func whisperGivesNoWordsForSilence() async throws {
        guard Self.isOn("whisper") else { return }
        let engine = WhisperEngine(model: .whisper, root: Self.modelsDirectory.appendingPathComponent("whisper"))
        guard await engine.isDownloaded else { return }
        let url = try SpokenSample.make("[[slnc 3000]]")
        let (session, feeding) = try await WhisperDictationSession.start(engine: engine, language: .automatic, file: url)
        await feeding.value
        let text = try await session.finish()
        #expect(text.isEmpty)
    }

    /// The models that read again: each must download, load and write the sentence, with its first words soon.
    @Test(arguments: [DictationModel.parakeetEnglishV2, .parakeetSmall, .whisperSmall, .whisperLarge])
    func eachAccurateModelHearsTheSentence(model: DictationModel) async throws {
        guard Self.isOn(model.rawValue) else { return }
        let macOS = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        guard macOS >= model.minimumMacOS else { return }
        let service = SpeechService(modelsDirectory: Self.modelsDirectory)
        if await service.status(of: model, language: .automatic) != .ready {
            try await timed("\(model.displayName) download") {
                try await service.download(model, language: .automatic) { _ in }
            }
        }
        let url = try SpokenSample.make(Self.english)
        let samples = try SpeechAudio.samples(ofFile: url)
        let language = await service.defaultLanguage(for: model)
        let text = try await timed("\(model.displayName) reading") {
            try await Self.read(samples, with: model, language: language, in: service)
        }
        print("\(model.displayName) heard:", text)
        #expect(text.lowercased().contains("report"))
        #expect(text.lowercased().contains("friday"))
    }

    /// Reads a whole recording through the engine behind `model`, as each reading during a dictation does.
    static func read(_ samples: [Float], with model: DictationModel, language: DictationLanguage, in service: SpeechService) async throws -> String {
        let root = modelsDirectory
        switch model {
        case .parakeetEnglishV2:
            return try await ParakeetEngine(model: model, version: .v2, root: root.appendingPathComponent("parakeet-tdt-v2")).transcribe(samples)
        case .parakeetSmall:
            return try await ParakeetEngine(model: model, version: .redux, root: root.appendingPathComponent("parakeet-redux")).transcribe(samples)
        case .whisperSmall:
            return try await WhisperEngine(model: model, root: root.appendingPathComponent("whisper-small"))
                .transcribe(samples, language: language).map(\.text).joined(separator: " ")
        case .whisperLarge:
            return try await WhisperEngine(model: model, root: root.appendingPathComponent("whisper-large-v3"))
                .transcribe(samples, language: language).map(\.text).joined(separator: " ")
        default:
            return ""
        }
    }

    @Test func unloadingFreesTheModelAndItLoadsAgain() async throws {
        guard Self.isOn("parakeet") else { return }
        let engine = ParakeetEngine(model: .parakeet, version: .ultra, root: Self.modelsDirectory.appendingPathComponent("parakeet"))
        guard await engine.isDownloaded else { return }
        let url = try SpokenSample.make(Self.english)
        let samples = try SpeechAudio.samples(ofFile: url)
        _ = try await engine.transcribe(samples)
        await engine.unload()
        let text = try await timed("Parakeet Ultra load after unloading") { try await engine.transcribe(samples) }
        #expect(text.lowercased().contains("friday"))
    }
}

/// How long a model takes to load, the first time in a process and again after unloading. Off unless
/// OMAN_LOAD_TIMES points at a folder of downloaded models; it only reads them.
@Suite(.serialized) struct ModelLoadTimeTests {
    @Test func loadTimes() async throws {
        guard let path = ProcessInfo.processInfo.environment["OMAN_LOAD_TIMES"] else { return }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        let engine = StreamingEngine(kind: .parakeetEnglish, root: root.appendingPathComponent("parakeet-unified-en"))
        guard await engine.isDownloaded else { return }
        var started = Date()
        await engine.prepare(language: DictationLanguage(id: "en"))
        print("LOAD Parakeet Unified, first in this process: \(String(format: "%.2f", Date().timeIntervalSince(started))) s")
        await engine.unload()
        started = Date()
        await engine.prepare(language: DictationLanguage(id: "en"))
        print("LOAD Parakeet Unified, after unloading: \(String(format: "%.2f", Date().timeIntervalSince(started))) s")
        started = Date()
        await engine.prepare(language: DictationLanguage(id: "en"))
        print("LOAD Parakeet Unified, already loaded: \(String(format: "%.3f", Date().timeIntervalSince(started))) s")
    }
}

/// How many samples each reading of a dictation read.
private actor ReadLengths {
    private(set) var lengths: [Int] = []

    func add(_ count: Int) {
        lengths.append(count)
    }
}

/// How alike two transcripts are, word by word: 1 when they are the same, less by each word added, dropped or
/// changed. Case and punctuation aside.
enum WordLikeness {
    static func of(_ first: String, _ second: String) -> Double {
        let one = words(in: first)
        let other = words(in: second)
        guard max(one.count, other.count) > 0 else { return 1 }
        var previous = Array(0...other.count)
        for (index, word) in one.enumerated() {
            var current = [index + 1]
            for (otherIndex, otherWord) in other.enumerated() {
                current.append(min(
                    previous[otherIndex + 1] + 1,
                    current[otherIndex] + 1,
                    previous[otherIndex] + (word == otherWord ? 0 : 1)
                ))
            }
            previous = current
        }
        return 1 - Double(previous[other.count]) / Double(max(one.count, other.count))
    }

    private static func words(in text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map(String.init)
    }
}

/// A call made of sentences spoken by macOS's voices: your side in one voice, the others' side in two, taking turns,
/// with silence where the other side speaks. Written as a meeting's two WAV files.
enum CallSample {
    private static let yours = [
        "Thanks for joining. Shall we start with the numbers from last month?",
        "That makes sense. What would you need from us to move faster?",
        "Good. I will send the summary after the call.",
    ]
    private static let theirs = [
        "Sure. Sales went up by twelve percent, mostly from the new customers in Germany.",
        "We would need the contract signed by the end of the week, and two more people on support.",
        "Perfect, and let's meet again on Tuesday to check where we are.",
    ]

    static func make(rounds: Int) throws -> (you: URL, others: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oman-call-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let you = try MeetingAudioFile(creatingAt: folder.appendingPathComponent("you.wav"))
        let others = try MeetingAudioFile(creatingAt: folder.appendingPathComponent("others.wav"))
        let gap = [Float](repeating: 0, count: Int(SpeechAudio.sampleRate / 2))
        let mine = try yours.map { try SpeechAudio.samples(ofFile: SpokenSample.make($0)) + gap }
        let byVoice = try otherVoices().map { voice in
            try theirs.map { try SpeechAudio.samples(ofFile: SpokenSample.make($0, voice: voice)) + gap }
        }
        for round in 0..<rounds {
            for index in yours.indices {
                you.append(mine[index])
                others.appendSilence(mine[index].count)
                let said = byVoice[(round + index) % byVoice.count][index]
                others.append(said)
                you.appendSilence(said.count)
            }
        }
        you.close()
        others.close()
        return (you.url, others.url)
    }

    /// Two of macOS's English voices besides the default one, for the other side.
    private static func otherVoices() throws -> [String] {
        let candidates = ["Daniel", "Karen", "Moira", "Fred", "Ralph"]
        let usable = candidates.filter { voice in (try? SpokenSample.make("Hello.", voice: voice)) != nil }
        guard usable.count >= 2 else { throw DictationError.failed("Two more English voices are needed for the call") }
        return Array(usable.prefix(2))
    }
}
