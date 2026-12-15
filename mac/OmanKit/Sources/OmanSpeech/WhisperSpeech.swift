import AVFoundation
import CoreML
import Foundation
import OmanCore
@preconcurrency import WhisperKit

/// OpenAI's Whisper models in Argmax's compressed builds for the Neural Engine, run by WhisperKit. They know about a
/// hundred languages, and can be told one or work it out.
actor WhisperEngine {
    static let repository = "argmaxinc/whisperkit-coreml"

    /// Argmax's name for each build, from the folders of its repository.
    static func variant(of model: DictationModel) -> String {
        switch model {
        case .whisperLarge: "openai_whisper-large-v3_947MB"
        case .whisperSmall: "openai_whisper-small_216MB"
        default: "openai_whisper-large-v3-v20240930_626MB"
        }
    }

    static let languages: [DictationLanguage] = Set(Constants.languages.values)
        .map(DictationLanguage.init(id:))
        .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }

    private let model: DictationModel
    private let variant: String
    private let root: URL
    private var whisper: WhisperKit?
    /// The person's own words, given to Whisper as text it has just heard, so it expects them.
    private var promptTokens: [Int]?

    init(model: DictationModel, root: URL) {
        self.model = model
        variant = Self.variant(of: model)
        self.root = root
    }

    /// WhisperKit keeps Hugging Face's layout under the folder it is given.
    private var modelFolder: URL {
        root.appendingPathComponent("models/\(Self.repository)/\(variant)", isDirectory: true)
    }

    /// Written once the model and its tokenizer are both in place and have loaded, so a download that stopped
    /// half way never counts as one.
    private var readyMarker: URL { root.appendingPathComponent("ready") }

    var isDownloaded: Bool {
        FileManager.default.fileExists(atPath: readyMarker.path)
            && FileManager.default.fileExists(atPath: modelFolder.path)
    }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        _ = try await WhisperKit.download(variant: variant, downloadBase: root, from: Self.repository) { update in
            progress(update.fractionCompleted * 0.9)
        }
        try Task.checkCancellation()
        // Loading once fetches the tokenizer into the same folder and prepares the model for the Neural Engine,
        // so the first dictation needs no network and starts at once.
        _ = try await loaded()
        try Data().write(to: readyMarker)
        progress(1)
    }

    func remove() async throws {
        await unload()
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
    }

    func unload() async {
        await whisper?.unloadModels()
        whisper = nil
    }

    /// `among` limits Automatic to these language codes; empty leaves Whisper free to choose.
    func startSession(language: DictationLanguage, words: [String], among: [String] = []) async throws
        -> any DictationSession {
        guard isDownloaded else { throw DictationError.modelNotReady(model) }
        return try WhisperDictationSession.start(
            engine: self, language: language, among: Self.known(among), needsLoading: whisper == nil
        ) {
            let whisper = try await self.loaded()
            await self.setPrompt(words.isEmpty ? nil : whisper.tokenizer?.encode(text: " " + words.joined(separator: ", ")))
        }
    }

    private func setPrompt(_ tokens: [Int]?) {
        promptTokens = tokens
    }

    /// Loads the model ahead of a dictation.
    func prepare() async {
        guard isDownloaded else { return }
        _ = try? await loaded()
    }

    /// The codes Whisper knows, of those given. A limit to a single language is still a limit.
    static func known(_ codes: [String]) -> [String] {
        let all = Set(Constants.languages.values)
        return codes.filter { all.contains($0) }
    }

    /// Hears a kept take again, in one go: the language worked out first among `among`, when Automatic is limited.
    func transcribe(_ take: SpokenTake, language: DictationLanguage, words: [String], among: [String]) async throws -> String {
        guard isDownloaded else { throw DictationError.modelNotReady(model) }
        let whisper = try await loaded()
        setPrompt(words.isEmpty ? nil : whisper.tokenizer?.encode(text: " " + words.joined(separator: ", ")))
        var language = language
        let among = Self.known(among)
        if language.isAutomatic, !among.isEmpty, let code = try? await detectLanguage(take.samples, among: among) {
            language = DictationLanguage(id: code)
        }
        return try await transcribe(take.samples, language: language).map(\.text).joined(separator: " ")
    }

    /// The language of the first 30 seconds of sound, chosen among these codes only: Whisper's own detection
    /// with every other language's score left out.
    func detectLanguage(_ samples: [Float], among codes: [String]) async throws -> String? {
        let whisper = try await loaded()
        guard whisper.textDecoder.isModelMultilingual, let tokenizer = whisper.tokenizer else { return nil }
        var allowed: [Int: String] = [:]
        for code in codes {
            if let token = tokenizer.convertTokenToId("<|\(code)|>") { allowed[token] = code }
        }
        guard !allowed.isEmpty else { return nil }
        if allowed.count == 1 { return allowed.values.first }
        let windowSamples = whisper.featureExtractor.windowSamples ?? Constants.defaultWindowSamples
        guard let audio = whisper.audioProcessor.padOrTrim(fromArray: samples, startAt: 0, toLength: windowSamples),
              let mel = try await whisper.featureExtractor.logMelSpectrogram(fromAudio: audio),
              let encoded = try await whisper.audioEncoder.encodeFeatures(mel)
        else { return nil }
        let inputs = try whisper.textDecoder.prepareDecoderInputs(withPrompt: [tokenizer.specialTokens.startOfTranscriptToken])
        let sampler = LanguageSampler(allowed: Array(allowed.keys))
        _ = try await whisper.textDecoder.detectLanguage(
            from: encoded, using: inputs, sampler: sampler, options: DecodingOptions(), temperature: 0
        )
        return sampler.chosen.flatMap { allowed[$0] }
    }

    /// The text of each stretch of speech Whisper finds, with where it starts and ends in seconds.
    func transcribe(_ samples: [Float], language: DictationLanguage) async throws -> [WhisperSegment] {
        let whisper = try await loaded()
        let results = try await whisper.transcribe(
            audioArray: samples,
            decodeOptions: Self.options(for: language, prompt: promptTokens)
        )
        return results.flatMap(\.segments).compactMap { segment in
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !WhisperSegment.isNoise(text) else { return nil }
            return WhisperSegment(text: text, start: Double(segment.start), end: Double(segment.end))
        }
    }

    private func loaded() async throws -> WhisperKit {
        if let whisper { return whisper }
        let config = WhisperKitConfig(
            downloadBase: root,
            modelFolder: modelFolder.path,
            tokenizerFolder: root,
            verbose: false,
            logLevel: .error,
            prewarm: true,
            load: true,
            download: false
        )
        let loaded = try await WhisperKit(config)
        whisper = loaded
        return loaded
    }

    static func options(for language: DictationLanguage, prompt: [Int]? = nil) -> DecodingOptions {
        DecodingOptions(
            task: .transcribe,
            language: language.isAutomatic ? nil : language.id,
            temperature: 0,
            usePrefillPrompt: !language.isAutomatic,
            detectLanguage: language.isAutomatic,
            skipSpecialTokens: true,
            withoutTimestamps: false,
            promptTokens: prompt,
            suppressBlank: true,
            noSpeechThreshold: 0.6,
            chunkingStrategy: .vad
        )
    }
}

/// Picks the language token with the highest score among those allowed, for `detectLanguage(_:among:)`.
private final class LanguageSampler: TokenSampling, @unchecked Sendable {
    private let allowed: [Int]
    private(set) var chosen: Int?

    init(allowed: [Int]) {
        self.allowed = allowed
    }

    func update(tokens: [Int], logits: MLMultiArray, logProbs: [Float]) async -> SamplingResult {
        let last = logits.shape.last?.intValue ?? logits.count
        var best: (token: Int, score: Float)?
        for token in allowed where token < last {
            let index = logits.shape.count == 3 ? [0, 0, token] : logits.shape.count == 2 ? [0, token] : [token]
            let score = logits[index.map { NSNumber(value: $0) }].floatValue
            if best == nil || score > best?.score ?? -.infinity { best = (token, score) }
        }
        chosen = best?.token
        return SamplingResult(tokens: tokens + [best?.token ?? tokens.last ?? 0], logProbs: logProbs + [0], completed: true)
    }

    func finalize(tokens: [Int], logProbs: [Float]) -> SamplingResult {
        SamplingResult(tokens: tokens, logProbs: logProbs, completed: true)
    }
}

struct WhisperSegment: Equatable, Sendable {
    let text: String
    let start: Double
    let end: Double

    /// Whisper writes what it hears of silence or noise in brackets, such as "[Music]" or "(silence)".
    static func isNoise(_ text: String) -> Bool {
        let bracketed = (text.hasPrefix("[") && text.hasSuffix("]")) || (text.hasPrefix("(") && text.hasSuffix(")"))
        return bracketed || text.allSatisfy { !$0.isLetter && !$0.isNumber }
    }
}

/// One dictation through Whisper. Whisper reads a stretch of sound at a time, so every second the words not yet
/// settled are read again with the new sound; all but the last two stretches then count as settled.
final class WhisperDictationSession: DictationSession, @unchecked Sendable {
    /// Sound quieter than this, as a root mean square, is taken for silence, which Whisper tends to fill with
    /// made-up words.
    static let silence: Float = 0.006
    static let readInterval = Duration.milliseconds(250)

    let updates: AsyncStream<DictationUpdate>
    private let updatesContinuation: AsyncStream<DictationUpdate>.Continuation
    /// Sound heard before the language is settled, when Automatic is limited: after this much, it stays.
    static let settlesLanguageAfter = 3 * Int(SpeechAudio.sampleRate)

    private let engine: WhisperEngine
    /// The language told to Whisper: Automatic, until a limited Automatic settles on one.
    private var language: DictationLanguage
    /// The codes Automatic chooses among, or empty for every language.
    private let among: [String]
    private var settledLanguage = false
    private var capture: MicrophoneCapture?
    private let lock = NSLock()
    private var samples: [Float] = []
    private var settled = ""
    private var settledSamples = 0
    private var readSamples = 0
    private var loadError: (any Error)?
    private var readTask: Task<Void, Never>?

    private init(engine: WhisperEngine, language: DictationLanguage, among: [String] = []) {
        self.engine = engine
        self.language = language
        self.among = language.isAutomatic ? among : []
        (updates, updatesContinuation) = AsyncStream.makeStream(of: DictationUpdate.self)
    }

    /// The microphone starts at once, and the model loads meanwhile, so nothing said while it loads is lost.
    static func start(
        engine: WhisperEngine,
        language: DictationLanguage,
        among: [String] = [],
        needsLoading: Bool = false,
        load: @escaping @Sendable () async throws -> Void = {}
    ) throws -> WhisperDictationSession {
        let session = WhisperDictationSession(engine: engine, language: language, among: among)
        let capture = MicrophoneCapture(
            targetFormat: SpeechAudio.format16k,
            onAudio: { [weak session] buffer in session?.append(SpeechAudio.samples(of: buffer)) },
            onLevel: { [weak session] level in session?.updatesContinuation.yield(.level(level)) }
        )
        session.capture = capture
        try capture.start()
        if needsLoading {
            session.updatesContinuation.yield(.loadingModel(true))
        }
        session.readTask = Task { [weak session] in
            do {
                try await load()
            } catch {
                session?.lock.withLock { session?.loadError = error }
            }
            if needsLoading {
                session?.updatesContinuation.yield(.loadingModel(false))
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: readInterval)
                guard !Task.isCancelled, let session else { return }
                await session.readNewSound()
            }
        }
        return session
    }

    /// For the tests: plays a recording in, a tenth of a second at a time, as the microphone would.
    static func start(engine: WhisperEngine, language: DictationLanguage, file url: URL) async throws
        -> (session: WhisperDictationSession, feeding: Task<Void, Never>) {
        let session = WhisperDictationSession(engine: engine, language: language)
        let all = try SpeechAudio.samples(ofFile: url)
        let feeding = Task {
            let step = Int(SpeechAudio.sampleRate / 10)
            for start in stride(from: 0, to: all.count, by: step) {
                session.append(Array(all[start..<min(start + step, all.count)]))
                try? await Task.sleep(for: .milliseconds(100))
                await session.readNewSound()
            }
        }
        return (session, feeding)
    }

    private func append(_ chunk: [Float]) {
        lock.withLock { samples.append(contentsOf: chunk) }
    }

    private func readNewSound() async {
        let (window, offset, total, fresh) = lock.withLock {
            (Array(samples[settledSamples...]), settledSamples, samples.count, samples[readSamples...])
        }
        guard total - readSamples >= Int(SpeechAudio.sampleRate) else { return }
        lock.withLock { readSamples = total }
        // Silence after nothing said is skipped, so Whisper doesn't invent words for it.
        let hasWords = lock.withLock { !settled.isEmpty }
        guard hasWords || SpeechAudio.energy(of: fresh) > Self.silence else { return }
        let language = await languageToUse(total: total)
        guard let segments = try? await engine.transcribe(window, language: language) else { return }

        var tentative = segments.map(\.text).joined(separator: " ")
        let live = lock.withLock {
            if segments.count > 2, let last = segments.dropLast(2).last {
                settled = LiveTranscript.join(settled, segments.dropLast(2).map(\.text).joined(separator: " "))
                settledSamples = min(offset + Int(last.end * SpeechAudio.sampleRate), samples.count)
                tentative = segments.suffix(2).map(\.text).joined(separator: " ")
            }
            return LiveTranscript(confirmed: settled, tentative: tentative)
        }
        updatesContinuation.yield(.transcript(live))
    }

    /// With Automatic limited to the person's languages, Whisper's detection is asked among them until a few
    /// seconds have been heard, and the language then stays for the take. Otherwise Whisper chooses as before.
    private func languageToUse(total: Int) async -> DictationLanguage {
        let (current, settledAlready) = lock.withLock { (language, settledLanguage) }
        guard !among.isEmpty, !settledAlready else { return current }
        let all = lock.withLock { samples }
        guard let code = try? await engine.detectLanguage(all, among: among) else { return current }
        let heard = DictationLanguage(id: code)
        let changed = lock.withLock {
            defer {
                language = heard
                settledLanguage = total >= Self.settlesLanguageAfter
            }
            return language != heard
        }
        if changed { updatesContinuation.yield(.heardLanguage(heard)) }
        return heard
    }

    func sound() -> SpokenTake? {
        SpokenTake(samples: lock.withLock { samples })
    }

    func finish() async throws -> String {
        capture?.stop()
        readTask?.cancel()
        await readTask?.value
        if let loadError = lock.withLock({ self.loadError }) {
            updatesContinuation.finish()
            throw loadError
        }
        let (window, quietSoFar) = lock.withLock {
            (Array(samples[settledSamples...]), settled.isEmpty)
        }
        var rest = ""
        if !window.isEmpty, !(quietSoFar && SpeechAudio.energy(of: window[...]) <= Self.silence) {
            let language = await languageToUse(total: lock.withLock { samples.count })
            rest = try await engine.transcribe(window, language: language).map(\.text).joined(separator: " ")
        }
        updatesContinuation.finish()
        return lock.withLock { LiveTranscript.join(settled, rest) }
    }

    func cancel() async {
        capture?.stop()
        readTask?.cancel()
        updatesContinuation.finish()
    }
}
