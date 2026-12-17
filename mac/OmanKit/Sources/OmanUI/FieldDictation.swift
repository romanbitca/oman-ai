import Foundation
import Observation
import OmanCore

/// The microphone beside a field of OmanAI's own window, such as the meeting chat's Ask bar. What is said goes into
/// the field as it is heard, after what was already typed, with the model, language, microphone and words chosen for
/// dictation, and the hesitations taken out as Settings says. Nothing is sent and no transcript is kept: the person
/// reads the words, then sends them.
@MainActor
@Observable
public final class FieldDictation {
    public enum Phase: Equatable, Sendable {
        case idle
        case starting
        case listening
        case finishing
    }

    public private(set) var phase: Phase = .idle
    /// How loud the microphone is, from 0 to 1.
    public private(set) var level: Float = 0
    /// Why the microphone stopped or didn't start, as a sentence for the person, until the next start.
    public private(set) var problem: String?
    /// When the microphone began to listen, for a field that shows how long it has.
    public private(set) var listeningSince: Date?

    /// The field's text, read when listening starts.
    @ObservationIgnored public var read: @MainActor () -> String = { "" }
    /// Puts text in the field.
    @ObservationIgnored public var write: @MainActor (String) -> Void = { _ in }

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private var preferences = AppPreferences()
    @ObservationIgnored private var base = ""
    @ObservationIgnored private var session: (any DictationSession)?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var finishTask: Task<Void, Never>?
    @ObservationIgnored private var afterFinish: (@MainActor () -> Void)?

    public init(services: AppServices) {
        self.services = services
    }

    /// Whether this build can dictate.
    public var isAvailable: Bool { services.speech != nil }
    public var isActive: Bool { phase != .idle }

    /// The microphone button: starts listening, or finishes and leaves the words in the field.
    public func toggle() {
        switch phase {
        case .idle: start()
        case .starting: cancel()
        case .listening: finish()
        case .finishing: break
        }
    }

    /// Finishes listening, puts the last words in the field and then calls `done`. Without a dictation, calls it at
    /// once.
    public func finish(then done: (@MainActor () -> Void)? = nil) {
        switch phase {
        case .idle:
            done?()
        case .starting:
            cancel()
            done?()
        case .finishing:
            afterFinish = done
        case .listening:
            guard let session else { return }
            phase = .finishing
            afterFinish = done
            updatesTask?.cancel()
            finishTask = Task { [weak self] in
                do {
                    let heard = try await session.finish()
                    self?.deliver(heard)
                } catch {
                    self?.fail(error)
                }
            }
        }
    }

    /// Stops at once and leaves the field as it was before listening.
    public func cancel() {
        guard phase != .idle else { return }
        let session = self.session
        let wasHeard = phase == .listening || phase == .finishing
        startTask?.cancel()
        finishTask?.cancel()
        if wasHeard { write(base) }
        end()
        if let session {
            Task { await session.cancel() }
        }
    }

    private func start() {
        guard services.speech != nil else { return }
        problem = nil
        preferences = (try? services.settings.preferences()) ?? AppPreferences()
        base = read()
        level = 0
        phase = .starting
        startTask = Task { [weak self] in
            await self?.begin()
        }
    }

    private func begin() async {
        guard let speech = services.speech else { return }
        switch services.system.microphoneAccess {
        case .granted:
            break
        case .notDetermined:
            guard await services.system.requestMicrophoneAccess() else {
                fail(DictationError.microphoneDenied)
                return
            }
        case .denied:
            fail(DictationError.microphoneDenied)
            return
        }
        guard phase == .starting, !Task.isCancelled else { return }
        let model = preferences.dictationModel
        let language: DictationLanguage
        if let chosen = preferences.dictationLanguage(for: model) {
            language = chosen
        } else {
            language = await speech.defaultLanguage(for: model)
        }
        switch await speech.status(of: model, language: language) {
        case .ready:
            break
        case .needsDownload:
            fail(DictationError.modelNotReady(model))
            return
        case .unavailable(let reason):
            fail(DictationError.unavailable(reason))
            return
        }
        guard phase == .starting, !Task.isCancelled else { return }
        do {
            await speech.useMicrophone(preferences.dictationMicrophone)
            let session = try await speech.startSession(
                model: model, language: language, words: preferences.dictationWords
            )
            guard phase == .starting, !Task.isCancelled else {
                await session.cancel()
                return
            }
            self.session = session
            phase = .listening
            listeningSince = Date()
            if preferences.playsDictationSounds { services.system.playSound(.start) }
            updatesTask = Task { [weak self] in
                for await update in session.updates {
                    self?.receive(update)
                }
            }
        } catch {
            fail(error)
        }
    }

    private func receive(_ update: DictationUpdate) {
        switch update {
        case .transcript(let heard):
            guard phase == .listening else { return }
            write(LiveTranscript.join(base, tidy(heard.text)))
        case .level(let value):
            level = value
        case .loadingModel, .heardLanguage:
            break
        }
    }

    private func deliver(_ heard: String) {
        guard phase == .finishing else { return }
        let text = tidy(heard.trimmingCharacters(in: .whitespacesAndNewlines))
        write(text.isEmpty ? base : LiveTranscript.join(base, text))
        if preferences.playsDictationSounds { services.system.playSound(.finish) }
        let done = afterFinish
        end()
        done?()
    }

    private func fail(_ error: any Error) {
        guard phase != .idle else { return }
        let session = self.session
        // Words already in the field stay there, since they are all the person has.
        let message = (error as? DictationError)?.message ?? error.localizedDescription
        end()
        problem = message
        if let session {
            Task { await session.cancel() }
        }
    }

    private func end() {
        phase = .idle
        level = 0
        listeningSince = nil
        session = nil
        updatesTask?.cancel()
        updatesTask = nil
        startTask = nil
        finishTask = nil
        afterFinish = nil
        if let speech = services.speech {
            let delay = preferences.modelUnloadDelay.seconds
            Task { await speech.unloadModels(after: delay) }
        }
    }

    /// Hesitations taken out, if Settings says so, and the person's own words spelled their way.
    private func tidy(_ text: String) -> String {
        let kept = preferences.removesFillerWords ? DictationText.removingFillers(from: text) : text
        return DictationText.applying(preferences.dictationWords, heard: preferences.dictationHeardAs, to: kept)
    }
}
