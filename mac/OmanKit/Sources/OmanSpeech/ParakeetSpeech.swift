@preconcurrency import CoreML
import FluidAudio
import Foundation
import OmanCore

/// The Parakeet models that read a whole recording at once, run by FluidAudio: Moondream's Parakeet Ultra and
/// Parakeet Redux in 25 European languages, which they work out themselves, and NVIDIA's Parakeet TDT v2 in
/// English. Each reads a recording more than a hundred times faster than it was spoken, so while the person speaks
/// everything said so far is read again every second to show the words so far.
actor ParakeetEngine {
    /// The 25 European languages of Parakeet v3 and the models built on it, as ISO codes.
    static let europeanLanguages = [
        "bg", "cs", "da", "de", "el", "en", "es", "et", "fi", "fr", "hr", "hu", "it",
        "lt", "lv", "mt", "nl", "pl", "pt", "ro", "ru", "sk", "sl", "sv", "uk",
    ]

    let version: AsrModelVersion
    private let model: DictationModel
    private let root: URL
    private var manager: AsrManager?

    init(model: DictationModel, version: AsrModelVersion, root: URL) {
        self.model = model
        self.version = version
        self.root = root
    }

    var languageCodes: [String] { version == .v2 ? ["en"] : Self.europeanLanguages }

    /// FluidAudio keeps the model in a folder of its own beside this one, so `root` holds everything.
    private var directory: URL { root.appendingPathComponent("models", isDirectory: true) }

    var isDownloaded: Bool { AsrModels.modelsExist(at: directory, version: version) }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        _ = try await AsrModels.download(to: directory, version: version) { update in
            progress(update.fractionCompleted * 0.9)
        }
        try Task.checkCancellation()
        // Loading once here prepares the model for the Neural Engine, which takes a while the first time,
        // so the first dictation starts at once.
        _ = try await loaded()
        progress(1)
    }

    func remove() async throws {
        await unload()
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
    }

    func unload() async {
        manager = nil
    }

    func startSession() async throws -> any DictationSession {
        guard isDownloaded else { throw DictationError.modelNotReady(model) }
        return try RereadingDictationSession.start(
            needsLoading: manager == nil,
            load: { _ = try await self.loaded() },
            read: { samples in try await self.timedWords(in: samples) }
        )
    }

    /// Loads the model ahead of a dictation.
    func prepare() async {
        guard isDownloaded else { return }
        _ = try? await loaded()
    }

    /// The text of a whole recording.
    func transcribe(_ samples: [Float]) async throws -> String {
        let manager = try await loaded()
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return try await manager.transcribe(samples, decoderState: &state).text
    }

    /// The words of a recording on disk, with when each was said. A long recording is read a piece at a time, so
    /// memory stays small however long the meeting was.
    func timedWords(inFile url: URL) async throws -> [TimedWord] {
        let manager = try await loaded()
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return Self.words(in: try await manager.transcribe(url, decoderState: &state))
    }

    /// The words of a stretch of sound at 16 kHz, with when each was said.
    func timedWords(in samples: [Float]) async throws -> [TimedWord] {
        let manager = try await loaded()
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return Self.words(in: try await manager.transcribe(samples, decoderState: &state))
    }

    private static func words(in result: ASRResult) -> [TimedWord] {
        buildWordTimings(from: result.tokenTimings ?? []).map {
            TimedWord($0.word, start: $0.startTime, end: $0.endTime)
        }
    }

    private func loaded() async throws -> AsrManager {
        if let manager { return manager }
        let models = try await AsrModels.load(from: directory, version: version)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        self.manager = manager
        return manager
    }
}

/// One dictation through a model that reads a whole recording at once: what was said since the last settled words
/// is read again every second while the person speaks, and once more at the end. Words a while back, up to a
/// pause, are settled and not read again (see `Rereading`), so a long dictation still finishes at once. The last
/// words of each reading are shown as a guess, since the next reading may change them.
final class RereadingDictationSession: DictationSession, @unchecked Sendable {
    static let readInterval = Duration.milliseconds(900)
    /// Readings of a long stretch come less often, since each one reads more.
    static let longDictation = 45 * Int(SpeechAudio.sampleRate)
    /// Quieter than this, as a root mean square, counts as silence, so nothing is read before anything is said.
    static let silence: Float = 0.006

    let updates: AsyncStream<DictationUpdate>
    private let updatesContinuation: AsyncStream<DictationUpdate>.Continuation
    private let read: @Sendable ([Float]) async throws -> [TimedWord]
    private var capture: MicrophoneCapture?
    private let lock = NSLock()
    private var samples: [Float] = []
    private var rereading = Rereading(sampleRate: SpeechAudio.sampleRate)
    private var readSamples = 0
    private var heardSpeech = false
    private var loadError: (any Error)?
    private var readTask: Task<Void, Never>?

    private init(read: @escaping @Sendable ([Float]) async throws -> [TimedWord]) {
        self.read = read
        (updates, updatesContinuation) = AsyncStream.makeStream(of: DictationUpdate.self)
    }

    /// The microphone starts at once, and the model loads meanwhile, so nothing said while it loads is lost.
    static func start(
        needsLoading: Bool = false,
        load: @escaping @Sendable () async throws -> Void = {},
        read: @escaping @Sendable ([Float]) async throws -> [TimedWord]
    ) throws -> RereadingDictationSession {
        let session = RereadingDictationSession(read: read)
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
                guard let session else { return }
                await session.readAgain()
                try? await Task.sleep(for: readInterval)
            }
        }
        return session
    }

    /// For the tests: plays a recording in, a tenth of a second at a time, as the microphone would, reading again
    /// as it goes.
    static func start(read: @escaping @Sendable ([Float]) async throws -> [TimedWord], file url: URL) throws
        -> (session: RereadingDictationSession, feeding: Task<Void, Never>) {
        let session = RereadingDictationSession(read: read)
        let all = try SpeechAudio.samples(ofFile: url)
        let feeding = Task {
            let step = Int(SpeechAudio.sampleRate / 10)
            var sinceRead = 0
            for start in stride(from: 0, to: all.count, by: step) {
                session.append(Array(all[start..<min(start + step, all.count)]))
                try? await Task.sleep(for: .milliseconds(100))
                sinceRead += 100
                if sinceRead >= 900 {
                    sinceRead = 0
                    await session.readAgain()
                }
            }
        }
        return (session, feeding)
    }

    private func append(_ chunk: [Float]) {
        lock.withLock {
            samples.append(contentsOf: chunk)
            if !heardSpeech, SpeechAudio.energy(of: chunk[...]) > Self.silence {
                heardSpeech = true
            }
        }
    }

    private func readAgain() async {
        let (unsettled, offset, fresh, speech) = lock.withLock {
            (Array(samples[rereading.start...]), rereading.start, samples.count - readSamples, heardSpeech)
        }
        let needed = unsettled.count > Self.longDictation
            ? Int(SpeechAudio.sampleRate) * 2 : Int(SpeechAudio.sampleRate) / 2
        guard speech, fresh >= needed else { return }
        lock.withLock { readSamples = offset + unsettled.count }
        guard let words = try? await read(unsettled), !Task.isCancelled else { return }
        let live = lock.withLock { rereading.read(words, from: offset, length: unsettled.count) }
        updatesContinuation.yield(.transcript(live))
    }

    func finish() async throws -> String {
        capture?.stop()
        readTask?.cancel()
        await readTask?.value
        let (unsettled, rereading, speech, loadError) = lock.withLock {
            (Array(samples[self.rereading.start...]), self.rereading, heardSpeech, self.loadError)
        }
        updatesContinuation.finish()
        if let loadError { throw loadError }
        guard speech else { return "" }
        let words = unsettled.isEmpty ? [] : try await read(unsettled)
        return rereading.text(endingWith: words)
    }

    func cancel() async {
        capture?.stop()
        readTask?.cancel()
        updatesContinuation.finish()
    }

    func sound() -> SpokenTake? {
        SpokenTake(samples: lock.withLock { samples })
    }
}
