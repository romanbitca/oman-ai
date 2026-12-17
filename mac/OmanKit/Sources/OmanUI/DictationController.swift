import Foundation
import Observation
import OmanCore
import os

private let dictationLog = Logger(subsystem: "com.romanbitca.oman", category: "dictation")

/// A text field in the panel that a dictation can fill.
public enum PanelField: Equatable, Sendable {
    case instruction
    case composePrompt
    case adjustment
    /// The iPhone's text to work on, which takes the place of a selection there.
    case workingText
}

public enum DictationMode: Equatable, Sendable {
    /// The shortcut is held down while the person speaks, and letting go puts the words in.
    case hold
    /// Started and finished by pressing the other shortcut, or by a click.
    case long
}

/// What a dictation's words are for.
public enum DictationPurpose: Equatable, Sendable {
    /// Words to put in, as they were said.
    case words
    /// What to change in the selected text, or what to write at the cursor: Say a change.
    case change
    /// Words a shortcut asked for, handed back to it rather than put in.
    case shortcut
}

public enum DictationPhase: Equatable, Sendable {
    case idle
    /// Checking the microphone and loading the model.
    case starting
    case listening
    /// Listening has stopped, and the model is settling the last words before they go in.
    case finishing
    /// The words are ready, but nothing that takes text had the cursor. They wait in the pill until a field gets it,
    /// Paste, Copy, × or Escape is pressed, or a minute passes.
    case holding
    /// The tidied words wait in the pill for Put in or As said, as Settings asks.
    case reviewing
}

/// Runs one dictation at a time: from a shortcut, the menu bar icon or a microphone button in the panel, to the
/// words being pasted into the app in front or written into the panel's field.
@MainActor
@Observable
public final class DictationController {
    static let escape = KeyCombo(keyCode: 53, modifiers: 0)
    /// How long a sentence about a problem stays on screen.
    static let noticeDuration = Duration.seconds(4)
    /// Between the paste and Return, so an app that pastes a moment late has the words before it sends.
    static let submitDelay = Duration.milliseconds(150)
    static let copiedNotice = "There was nowhere to paste, so your words were copied."
    static let waitedNotice = "No field was chosen, so your words were copied."

    /// How long a tidy may take before the words go in as said, and how long the line after it stays.
    struct TidyTiming {
        var limit = Duration.seconds(4)
        var lineShownFor = Duration.seconds(4)
        /// After As said, how long the line saying what happened stays.
        var afterTakeBack = Duration.seconds(2)
    }

    /// While words wait for a field: how often the app in front is asked what has the cursor, and how long the words
    /// wait before they are copied instead.
    struct HoldTiming {
        var checkEvery = Duration.milliseconds(250)
        var giveUpAfter = Duration.seconds(60)
    }

    @ObservationIgnored let services: AppServices
    @ObservationIgnored weak var presenter: (any DictationPresenting)?
    @ObservationIgnored public weak var panel: PanelViewModel?
    /// Set by the app shell. Takes the words of a dictation that says a change.
    @ObservationIgnored public weak var spokenChange: SpokenChangeController?
    /// The words of a change were heard and handed on, so the pill stays for the change.
    @ObservationIgnored private var handingOverChange = false
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var session: (any DictationSession)?
    @ObservationIgnored private(set) var startTask: Task<Void, Never>?
    /// From the key going down to the microphone listening, for Instruments.
    @ObservationIgnored private var startSignpost: OSSignpostIntervalState?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private(set) var finishTask: Task<Void, Never>?
    @ObservationIgnored var noticeTask: Task<Void, Never>?
    /// The shortcut waiting for the words of a dictation it started.
    @ObservationIgnored private var shortcutWaiter: CheckedContinuation<String, any Error>?
    // Learning from fixes: the field watched after a paste, what was found, and the offer in the pill.
    @ObservationIgnored var watchTask: Task<Void, Never>?
    @ObservationIgnored var fieldWatch: FieldWatch?
    @ObservationIgnored var pendingLearn: [WordFix]?
    @ObservationIgnored var learnTask: Task<Void, Never>?
    @ObservationIgnored var learnTiming = LearnTiming()
    /// Whether a word in lower case is ordinary English, which a fix never teaches.
    @ObservationIgnored var isCommonWord: @MainActor (String) -> Bool = WordChecker.isCommonWord
    @ObservationIgnored private var heardAs: [String: [String]] = [:]
    @ObservationIgnored private var finishWhenStarted = false
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var panelBase = ""
    @ObservationIgnored private var targetApp: SourceApp?
    @ObservationIgnored private var history: DictationHistory = .all
    @ObservationIgnored var preferences = AppPreferences()
    /// The words go to the panel to be proofread or rewritten, rather than straight into the app.
    @ObservationIgnored private var improvesAfter = false
    @ObservationIgnored private var mutedOutput = false
    @ObservationIgnored private var words: [String] = []
    @ObservationIgnored private var removesFillers = true
    @ObservationIgnored private var unloadAfter: TimeInterval?
    @ObservationIgnored private var model: DictationModel = .default
    @ObservationIgnored private var language: DictationLanguage = .automatic
    @ObservationIgnored var holdTiming = HoldTiming()
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    /// The words waiting for a field, without the space Settings may add after them.
    @ObservationIgnored private var heldText: String?
    /// What the models before this one heard, when the model was switched in the middle of a dictation.
    @ObservationIgnored private var carriedText = ""
    @ObservationIgnored private var switchTask: Task<Void, Never>?
    /// Done, ✨ or the key let go while the model was being switched: the words go in once the old model has
    /// given them, and the new one never starts.
    @ObservationIgnored private var finishAfterSwitch = false
    @ObservationIgnored private var readyTask: Task<Void, Never>?
    @ObservationIgnored var tidyTiming = TidyTiming()
    /// What the pill shows once the words are pasted: set before the paste, shown after it.
    @ObservationIgnored private var pendingTidyLine: TidyLine?
    /// The tidy's entry on the Spending page, marked once the tidied words go in.
    @ObservationIgnored private var tidyActionID: UUID?
    @ObservationIgnored private var reviewDuration: TimeInterval = 0
    /// The person's languages, as macOS's Language & Region lists them, as codes.
    @ObservationIgnored var personLanguages: [String] = DictationLanguage.personCodes()
    /// How long the last take's sound is kept in memory, to be heard again by another model.
    @ObservationIgnored var lastTakeKeptFor = Duration.seconds(60)
    /// The extra dictation key this take was started with: its model and language, and the language it writes in.
    @ObservationIgnored private var keyTake: DictationKey?
    /// What the models before this one heard, when the model or language was switched during the take.
    @ObservationIgnored private var carriedSound = SpokenTake(samples: [])
    /// This take's sound, from when listening stops until the words are in.
    @ObservationIgnored private var takeSound: SpokenTake?
    @ObservationIgnored private var lastTake: LastTake?
    @ObservationIgnored private var lastTakeTask: Task<Void, Never>?
    @ObservationIgnored private var savedDictation: SavedDictation?
    @ObservationIgnored private var languagesTask: Task<Void, Never>?
    /// A key writes in a language no model can write in now: the words go in as said, and the pill says why.
    @ObservationIgnored private var writeInMissing: String?

    public private(set) var phase: DictationPhase = .idle
    public private(set) var mode: DictationMode?
    public private(set) var purpose: DictationPurpose = .words
    /// The panel's field the words go to, or nil for the app in front.
    public private(set) var field: PanelField?
    public private(set) var transcript = LiveTranscript()
    /// How loud the microphone is, from 0 to 1.
    public private(set) var level: Float = 0
    /// A sentence about a dictation that could not start or finish.
    public private(set) var notice: String?
    public private(set) var position: DictationPillPosition = .menuBar
    public private(set) var pillStyle: DictationPillStyle = .card
    /// When the microphone started listening, for the seconds the pill counts.
    public private(set) var listeningSince: Date?
    /// The model is still loading. The microphone already listens, and its words follow once the model is ready.
    public private(set) var isLoadingModel = false
    public private(set) var modelName = DictationModel.default.displayName
    /// The model listening now, for the pill's model switch.
    public private(set) var listeningModel: DictationModel = .default
    /// The models that can listen now, in the order Settings lists them, for the pill's model switch.
    public private(set) var readyModels: [DictationModel] = []
    /// Settings shows the model switch in the pill.
    public private(set) var showsModelSwitch = true
    /// The words of the last dictation put in, for Copy last transcript, whether or not transcripts are kept.
    public private(set) var lastText: String?
    /// This dictation will be tidied before it goes in: the pill's tag shows how.
    public private(set) var tidyOffer: TidyOffer?
    /// The ways to tidy, for the tag's list.
    public private(set) var tidyOptions: [TidyOption] = []
    /// The words are being tidied.
    public private(set) var isTidying = false
    /// After the words went in: tidied, with As said, or put in as said and why.
    public private(set) var tidyLine: TidyLine?
    /// Words fixed after a dictation, offered to be learned.
    public internal(set) var learnOffer: LearnOffer?
    /// The tidied words waiting for Put in or As said.
    public private(set) var tidyReview: TidyReview?
    /// The language the model listens for, for the pill's chip: Automatic until it hears which, where it says.
    public private(set) var listeningLanguage: DictationLanguage = .automatic
    /// Automatic and the person's languages the listening model knows, for the chip's list.
    public private(set) var languageChoices: [LanguageChoice] = []
    /// The model's other languages, under Other… in the chip's list.
    public private(set) var otherLanguages: [LanguageChoice] = []
    /// For each ready model, which of the person's languages it knows, such as "English, Română".
    public private(set) var theirLanguagesByModel: [DictationModel: String] = [:]
    /// Another model is hearing the last take again.
    public private(set) var isHearingAgain = false
    /// The models that can hear the last take again, while it is kept.
    public private(set) var hearAgainModels: [DictationModel] = []

    public init(services: AppServices, presenter: any DictationPresenting, now: @escaping () -> Date = Date.init) {
        self.services = services
        self.presenter = presenter
        self.now = now
    }

    /// Listening, or putting the words in. Words waiting for a field don't count: meanwhile the menu bar icon and the
    /// shortcuts work as usual, and copy the words before they start anything.
    public var isActive: Bool { phase != .idle && phase != .holding }

    /// The pill's tag offers the ways to tidy while the words are heard, and until the tidy starts.
    public var offersTidyChoice: Bool {
        tidyOffer != nil && field == nil && purpose == .words && !isTidying
            && (phase == .starting || phase == .listening)
    }

    /// The pill offers its model switch: turned on in Settings, with another model ready, while a dictation into an
    /// app listens. Not while it starts: a start begun again could leave two sessions on the microphone.
    public var offersModelSwitch: Bool {
        showsModelSwitch && (readyModels.count > 1 || languageChoices.count > 1) && field == nil
            && phase == .listening && purpose == .words
    }

    /// The language chosen for this take, Automatic included, for the list's lit capsule.
    public var chosenLanguage: DictationLanguage { language }

    /// The chip's words: the model and the language, such as "Whisper Turbo · RO".
    public var chipText: String { "\(listeningModel.shortName) · \(listeningLanguage.shortName)" }

    /// The line after the words went in offers to hear them again with another model.
    public var offersHearAgain: Bool { phase == .idle && tidyLine != nil && !hearAgainModels.isEmpty }

    /// Which models can hear the last take again now, for the menu bar icon's menu.
    public var hearAgainChoices: [DictationModel] {
        phase == .idle && !isHearingAgain && lastTake != nil ? hearAgainModels : []
    }

    /// The words of the last dictation: this one's since OmanAI started, or else the newest transcript kept.
    func lastTranscript() -> String? {
        if let lastText { return lastText }
        return (try? services.dictations?.latestDictation())??.text
    }

    // MARK: Starting and finishing

    /// `field` is the panel's field when the panel has the keyboard, so the words go there instead of the app.
    public func holdPressed(into field: PanelField?) {
        guard !isActive else { return }
        start(.hold, into: field)
    }

    public func holdReleased() {
        guard mode == .hold else { return }
        finish()
    }

    public func longPressed(into field: PanelField?) {
        switch phase {
        case .idle, .holding:
            start(.long, into: field)
        case .starting, .listening:
            if mode == .long { finish() }
        case .finishing, .reviewing:
            break
        }
    }

    /// One of the extra dictation keys went down: dictates with its model and language while held, or finishes the
    /// long dictation a tap on it started.
    public func keyPressed(_ key: DictationKey, into field: PanelField?) {
        switch phase {
        case .idle, .holding:
            start(.hold, into: field, key: key)
        case .starting, .listening:
            if mode == .long, keyTake?.id == key.id { finish() }
        case .finishing, .reviewing:
            break
        }
    }

    /// The extra key came up: a tap keeps listening until it is tapped again, a hold puts the words in.
    public func keyReleased(_ key: DictationKey, wasTap: Bool) {
        guard mode == .hold, keyTake?.id == key.id else { return }
        if wasTap {
            keepListening()
        } else {
            finish()
        }
    }

    /// The menu bar icon, or the pill's button: puts in what was said so far.
    public func finishNow() {
        guard phase == .starting || phase == .listening else { return }
        finish()
    }

    /// Dictates for Shortcuts: the pill as for a long dictation, and on Done the words go back to the shortcut
    /// instead of in at the cursor. A model given is used for this take only, in its language as Settings has it
    /// unless one is given. Cancel or Esc ends it with an error.
    public func dictateForShortcut(model: DictationModel? = nil, language: DictationLanguage? = nil) async throws -> String {
        guard !isActive else { throw DictationError.failed("OmanAI is already dictating.") }
        let preferences = (try? services.settings.preferences()) ?? AppPreferences()
        let key = model.map { model in
            DictationKey(model: model, language: language ?? preferences.dictationLanguage(for: model) ?? .automatic)
        } ?? language.map { DictationKey(model: preferences.dictationModel, language: $0) }
        return try await withCheckedThrowingContinuation { continuation in
            shortcutWaiter = continuation
            start(.long, into: nil, purpose: .shortcut, key: key)
        }
    }

    /// Whether the pill offers ✨, which opens the words in the panel.
    public var offersImprove: Bool { field == nil && purpose == .words }

    /// The pill's ✨ button: finishes, and opens the panel with the words to proofread or rewrite them first.
    public func improveNow() {
        guard field == nil, purpose == .words, phase == .starting || phase == .listening else { return }
        improvesAfter = true
        finish()
    }

    /// Say a change: listens while the key is held, for what to change in the selection or to write at the cursor.
    /// The selection is read by the change itself.
    public func startChange() {
        guard !isActive else { return }
        start(.hold, into: nil, purpose: .change)
    }

    /// Hold to dictate found text selected, with Settings saying that this says a change to it.
    func becomeChange() {
        guard isActive, field == nil, purpose == .words else { return }
        purpose = .change
        tidyOffer = nil
    }

    /// A tap on a key that both holds and starts a long dictation: it keeps listening after the key comes up.
    func keepListening() {
        guard mode == .hold, phase == .starting || phase == .listening else { return }
        mode = .long
    }

    /// The microphone button beside one of the panel's fields.
    public func toggle(into field: PanelField) {
        if !isActive {
            start(.long, into: field)
        } else if self.field == field {
            finishNow()
        }
    }

    /// Escape, or the pill's close button: stops at once and puts nothing in.
    public func cancel() {
        guard phase != .idle else { return }
        let session = self.session
        startTask?.cancel()
        finishTask?.cancel()
        switchTask?.cancel()
        if let field, let panel {
            panel.setText(panelBase, in: field)
        }
        end()
        if let session {
            Task { await session.cancel() }
        }
    }

    /// The panel closed or started over, so a dictation into one of its fields has nowhere to go.
    public func panelWasReset() {
        if field != nil { cancel() }
    }

    /// The panel is opening. Words waiting for a field are copied, so they are at hand, and the pill goes: under the
    /// menu bar icon it would hang where the panel does.
    public func panelWillOpen() {
        panelWasReset()
        copyHeldWords()
    }

    /// The pill's Copy button, while the words wait for a field: copies them and closes the pill.
    public func copyHeldWords() {
        guard phase == .holding, let heldText else { return }
        services.system.copyToClipboard(heldText)
        end()
    }

    /// The pill's Paste button, while the words wait: pastes them where the cursor is now. The pill never takes the
    /// keyboard, so the field just clicked keeps it, even in an app that can't say what has the cursor. Nothing is
    /// asked first, since the person has just chosen the place.
    public func pasteHeldWords() {
        guard phase == .holding, let heldText else { return }
        holdTask?.cancel()
        phase = .finishing
        holdTask = Task { [weak self] in
            await self?.paste(heldText)
        }
    }

    private func start(
        _ mode: DictationMode, into field: PanelField?, purpose: DictationPurpose = .words, key: DictationKey? = nil
    ) {
        // A start that never got to listen ends its mark here.
        if let startSignpost { Signposts.end(.keyToListening, startSignpost) }
        startSignpost = Signposts.begin(.keyToListening)
        // Words still waiting for a field are copied, so a new dictation never loses them.
        let wasHolding = phase == .holding
        if wasHolding, let heldText {
            services.system.copyToClipboard(heldText)
        }
        services.system.switchOffFocusReporting()
        holdTask?.cancel()
        holdTask = nil
        heldText = nil
        noticeTask?.cancel()
        notice = nil
        tidyLine = nil
        tidyReview = nil
        pendingTidyLine = nil
        tidyActionID = nil
        isTidying = false
        // A new take replaces the one kept to be heard again, and ends the watch for fixes to the last.
        forgetLastTake()
        watchEndsForNewTake()
        keyTake = purpose == .words || purpose == .shortcut ? key : nil
        carriedSound = SpokenTake(samples: [])
        takeSound = nil
        savedDictation = nil
        writeInMissing = nil
        if purpose == .words {
            // A change on show in the pill gives way to the words.
            spokenChange?.wordsDictationStarting()
        }
        self.mode = mode
        self.field = field
        self.purpose = purpose
        handingOverChange = false
        transcript = LiveTranscript()
        level = 0
        finishWhenStarted = false
        improvesAfter = false
        startedAt = nil
        phase = .starting

        let preferences = (try? services.settings.preferences()) ?? AppPreferences()
        self.preferences = preferences
        position = preferences.dictationPillPosition
        pillStyle = preferences.dictationPillStyle
        model = keyTake?.model ?? preferences.dictationModel
        modelName = model.displayName
        listeningModel = model
        listeningLanguage = keyTake?.language ?? preferences.dictationLanguage(for: model) ?? .automatic
        languageChoices = []
        otherLanguages = []
        isLoadingModel = false
        carriedText = ""
        finishAfterSwitch = false
        switchTask?.cancel()
        switchTask = nil
        showsModelSwitch = preferences.showsModelSwitch
        refreshReadyModels(preferences)
        history = preferences.dictationHistory
        words = preferences.dictationWords
        heardAs = preferences.dictationHeardAs
        removesFillers = preferences.removesFillerWords
        unloadAfter = preferences.modelUnloadDelay.seconds
        targetApp = field == nil ? services.system.frontmostApp : nil
        panelBase = field.flatMap { panel?.text(in: $0) } ?? ""
        prepareTidy(preferences)

        services.system.setTemporaryShortcut(Self.escape, for: .cancelDictation)
        presenter?.setDictationActive(true)
        if field == nil {
            presenter?.showDictationPill(at: position)
        } else if wasHolding {
            presenter?.hideDictationPill()
        }
        startTask = Task { [weak self] in
            await self?.begin(preferences: preferences)
        }
        // With text selected, holding Hold to dictate may say a change to it, if Settings says so.
        if purpose == .words, mode == .hold, field == nil, preferences.holdToDictateSaysChange {
            spokenChange?.dictateKeyStarted()
        }
    }

    private func begin(preferences: AppPreferences) async {
        guard let speech = services.speech else {
            fail(DictationError.unavailable("Dictation isn't part of this build of OmanAI."))
            return
        }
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
        // A start cancelled meanwhile stops here, even if another take has started since.
        guard phase == .starting, !Task.isCancelled else { return }

        let language: DictationLanguage
        if let keyTake {
            language = keyTake.language
        } else if let chosen = preferences.dictationLanguage(for: model) {
            language = chosen
        } else {
            language = await speech.defaultLanguage(for: model)
        }
        self.language = language
        listeningLanguage = language
        refreshLanguages(of: model, speech: speech)
        await speech.limitAutomatic(to: preferences.automaticListensForYourLanguages ? personLanguages : [])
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
            let session = try await speech.startSession(model: model, language: language, words: words)
            guard phase == .starting, !Task.isCancelled else {
                await session.cancel()
                return
            }
            self.session = session
            startedAt = now()
            listeningSince = startedAt
            phase = .listening
            if let startSignpost {
                Signposts.end(.keyToListening, startSignpost)
                self.startSignpost = nil
            }
            if preferences.playsDictationSounds {
                services.system.playSound(.start)
            }
            if preferences.mutesAudioWhileDictating {
                services.system.setOutputMuted(true)
                mutedOutput = true
            }
            updatesTask = Task { [weak self] in
                for await update in session.updates {
                    self?.receive(update)
                }
            }
            if finishWhenStarted {
                finish()
            }
        } catch {
            fail(error)
        }
    }

    private func finish() {
        switch phase {
        case .starting:
            // The shortcut was let go before the microphone was ready. It finishes as soon as it is.
            finishWhenStarted = true
            return
        case .listening:
            break
        case .idle, .finishing, .holding, .reviewing:
            return
        }
        guard let session else {
            if switchTask != nil { finishAfterSwitch = true }
            return
        }
        phase = .finishing
        let carried = carriedText
        finishTask = Task { [weak self] in
            do {
                let text = try await session.finish()
                if let self {
                    self.takeSound = self.carriedSound + (session.sound() ?? SpokenTake(samples: []))
                }
                await self?.deliver(LiveTranscript.join(carried, text))
            } catch {
                self?.fail(error)
            }
        }
    }

    // MARK: Switching the model

    /// The pill's model switch: another model listens from here on, and stays chosen for the next dictations. The
    /// words heard so far stay, and the new model hears what follows. During a take started with an extra key, the
    /// switch lasts for that take only, and the new model keeps the key's language if it knows it.
    public func switchModel(to newModel: DictationModel) {
        guard newModel != model, readyModels.contains(newModel), field == nil, phase == .listening,
              switchTask == nil, let previous = session else { return }
        if keyTake == nil {
            try? services.settings.updatePreferences { $0.dictationModel = newModel }
            preferences.dictationModel = newModel
        }
        model = newModel
        modelName = newModel.displayName
        listeningModel = newModel
        listenAgain(after: previous, wanting: keyTake?.language)
    }

    /// The pill's language list: the model listens for another language from here on, keeping the words heard so
    /// far. The choice stays for the model's next dictations, except during a take started with an extra key.
    public func switchLanguage(to newLanguage: DictationLanguage) {
        let known = (languageChoices + otherLanguages).first { $0.language == newLanguage }
        guard newLanguage != language, let known, !known.needsDownload, field == nil, phase == .listening,
              switchTask == nil, let previous = session else { return }
        if keyTake == nil {
            let model = model
            try? services.settings.updatePreferences { $0.setDictationLanguage(newLanguage, for: model) }
            preferences.setDictationLanguage(newLanguage, for: model)
        }
        listeningLanguage = newLanguage
        listenAgain(after: previous, wanting: newLanguage)
    }

    /// The old session settles the words it heard and lets go of the microphone; then the new one listens.
    private func listenAgain(after previous: any DictationSession, wanting wanted: DictationLanguage?) {
        session = nil
        updatesTask?.cancel()
        updatesTask = nil
        isLoadingModel = true
        switchTask = Task { [weak self] in
            let heard = (try? await previous.finish()) ?? ""
            let sound = previous.sound()
            await self?.listenAfterSwitch(heard: heard, sound: sound, wanting: wanted)
        }
    }

    private func listenAfterSwitch(heard: String, sound: SpokenTake?, wanting wanted: DictationLanguage?) async {
        guard phase == .listening, let speech = services.speech else {
            switchTask = nil
            return
        }
        carriedText = LiveTranscript.join(carriedText, heard)
        if let sound { carriedSound = carriedSound + sound }
        transcript = LiveTranscript(confirmed: tidy(carriedText))
        if finishAfterSwitch {
            finishAfterSwitch = false
            switchTask = nil
            isLoadingModel = false
            phase = .finishing
            takeSound = carriedSound
            await deliver(carriedText)
            return
        }
        let language = await self.language(for: model, wanting: wanted, speech: speech)
        self.language = language
        listeningLanguage = language
        refreshLanguages(of: model, speech: speech)
        do {
            let session = try await speech.startSession(model: model, language: language, words: words)
            guard phase == .listening, !Task.isCancelled else {
                await session.cancel()
                return
            }
            self.session = session
            isLoadingModel = false
            switchTask = nil
            updatesTask = Task { [weak self] in
                for await update in session.updates {
                    self?.receive(update)
                }
            }
            if finishAfterSwitch {
                finishAfterSwitch = false
                finish()
            }
        } catch {
            switchTask = nil
            fail(error)
        }
    }

    /// The language a model listens for: the one wanted, or one with the same code, if the model knows it;
    /// otherwise the one chosen for the model in Settings, or its own default.
    private func language(
        for model: DictationModel, wanting wanted: DictationLanguage?, speech: any SpeechRecognizing
    ) async -> DictationLanguage {
        if let wanted {
            let known = await speech.languages(for: model)
            if known.contains(wanted) { return wanted }
            if !wanted.isAutomatic, let same = known.first(where: { !$0.isAutomatic && $0.code == wanted.code }) {
                return same
            }
        }
        if let chosen = preferences.dictationLanguage(for: model) { return chosen }
        return await speech.defaultLanguage(for: model)
    }

    /// The chip's list of languages for the model listening: Automatic where it can work the language out, then the
    /// person's languages it knows, in the order macOS lists them. The rest go under Other….
    private func refreshLanguages(of model: DictationModel, speech: any SpeechRecognizing) {
        languagesTask?.cancel()
        guard showsModelSwitch, field == nil else {
            languageChoices = []
            otherLanguages = []
            return
        }
        let person = personLanguages
        let current = language
        languagesTask = Task { [weak self] in
            let known = await speech.languages(for: model)
            var theirs: [LanguageChoice] = []
            if known.contains(.automatic) {
                theirs.append(LanguageChoice(language: .automatic, name: "Automatic", needsDownload: false))
            }
            var used: Set<String> = [DictationLanguage.automatic.id]
            for code in person {
                let matches = known.filter { !$0.isAutomatic && $0.code == code }
                guard let language = matches.first(where: { $0 == current }) ?? matches.first else { continue }
                // Apple's model downloads each language once, in Settings: switching to one it lacks would stall.
                var needsDownload = false
                if model == .apple {
                    needsDownload = await speech.status(of: model, language: language) != .ready
                }
                theirs.append(LanguageChoice(language: language, name: language.nativeName, needsDownload: needsDownload))
                used.insert(language.id)
            }
            let others = known
                .filter { !used.contains($0.id) }
                .map { LanguageChoice(language: $0, name: $0.displayName, needsDownload: false) }
            guard !Task.isCancelled, let self, self.model == model else { return }
            self.languageChoices = theirs
            self.otherLanguages = others
        }
    }

    /// Which models can listen, asked of each with its language, while the dictation starts. Only for the switch.
    private func refreshReadyModels(_ preferences: AppPreferences) {
        readyTask?.cancel()
        readyModels = []
        theirLanguagesByModel = [:]
        guard preferences.showsModelSwitch, let speech = services.speech else { return }
        let person = personLanguages
        readyTask = Task { [weak self] in
            var ready: [DictationModel] = []
            var theirs: [DictationModel: String] = [:]
            for model in DictationModel.allCases {
                let language: DictationLanguage
                if let chosen = preferences.dictationLanguage(for: model) {
                    language = chosen
                } else {
                    language = await speech.defaultLanguage(for: model)
                }
                if case .ready = await speech.status(of: model, language: language) {
                    ready.append(model)
                    let codes = Set(await speech.spokenLanguages(of: model).map(DictationLanguage.code(of:)))
                    theirs[model] = person.filter(codes.contains)
                        .map { DictationLanguage(id: $0).nativeName }
                        .joined(separator: ", ")
                }
                guard !Task.isCancelled else { return }
            }
            self?.readyModels = ready
            self?.theirLanguagesByModel = theirs
        }
    }

    private func receive(_ update: DictationUpdate) {
        switch update {
        case .transcript(let heard):
            guard phase == .listening || phase == .finishing else { return }
            let live = LiveTranscript(
                confirmed: tidy(LiveTranscript.join(carriedText, heard.confirmed)),
                tentative: tidy(heard.tentative)
            )
            transcript = live
            if let field, let panel {
                panel.setText(LiveTranscript.join(panelBase, live.text), in: field)
            }
        case .level(let value):
            level = value
        case .loadingModel(let loading):
            isLoadingModel = loading
        case .heardLanguage(let heard):
            // Automatic worked the language out: the chip names it, and the transcript keeps it.
            listeningLanguage = heard
        }
    }

    /// Loads the chosen model into memory ahead of the next dictation, then lets it be unloaded after the time
    /// Settings gives. Called when the app starts and when the model or its language changes.
    public static func prepareChosenModel(services: AppServices) {
        guard let speech = services.speech else { return }
        let preferences = (try? services.settings.preferences()) ?? AppPreferences()
        guard preferences.modelUnloadDelay != .immediately else { return }
        let model = preferences.dictationModel
        Task {
            let language: DictationLanguage
            if let saved = preferences.dictationLanguage(for: model) {
                language = saved
            } else {
                language = await speech.defaultLanguage(for: model)
            }
            await speech.prepare(model, language: language)
            await speech.unloadModels(after: preferences.modelUnloadDelay.seconds)
        }
    }

    /// Hesitations taken out, if Settings says so, and the person's own words spelled their way.
    private func tidy(_ text: String) -> String {
        let kept = removesFillers ? DictationText.removingFillers(from: text) : text
        return DictationText.applying(words, heard: heardAs, to: kept)
    }

    private func deliver(_ heard: String) async {
        guard phase == .finishing else { return }
        let text = tidy(heard.trimmingCharacters(in: .whitespacesAndNewlines))
        transcript = LiveTranscript(confirmed: text)
        guard !text.isEmpty else {
            if let field, let panel {
                panel.setText(panelBase, in: field)
            }
            end()
            return
        }
        let duration = startedAt.map { now().timeIntervalSince($0) } ?? 0
        restoreOutput()
        if preferences.playsDictationSounds {
            services.system.playSound(.finish)
        }
        // Words that say a change are an instruction, not text to keep: they go to the change and no transcript is
        // kept of them.
        if purpose == .change, let spokenChange {
            handingOverChange = true
            end()
            spokenChange.heard(text)
            return
        }
        lastText = text
        if purpose == .shortcut {
            save(text, duration: duration, appName: "Shortcuts")
            let waiter = shortcutWaiter
            shortcutWaiter = nil
            end()
            waiter?.resume(returning: text)
            return
        }
        if let field, let panel {
            panel.setText(LiveTranscript.join(panelBase, text), in: field)
            save(text, duration: duration, appName: "OmanAI")
            end()
            return
        }
        if improvesAfter {
            save(text, duration: duration, appName: targetApp?.name)
            let app = targetApp
            end()
            presenter?.showPanel(withDictatedText: text, from: app)
            return
        }

        var putIn = text
        var said: String?
        if let writeInMissing {
            pendingTidyLine = TidyLine(
                text: "Put in as said: \(writeInMissing)", heard: nil, pasted: text, app: targetApp, pressedReturn: false
            )
        }
        if let offer = tidyOffer, offer.tidies(text) {
            isTidying = true
            let outcome = await tidy(text, with: offer)
            isTidying = false
            // Escape meanwhile: nothing goes in and nothing is kept.
            guard phase == .finishing else { return }
            switch outcome {
            case .tidied(let tidied) where tidied != text:
                putIn = tidied
                said = text
                pendingTidyLine = TidyLine(
                    text: Self.lineText(for: offer),
                    heard: text, pasted: tidied, app: targetApp, pressedReturn: false
                )
            case .tidied:
                break
            case .asSaid(let reason):
                pendingTidyLine = TidyLine(
                    text: "Put in as said: \(reason)", heard: nil, pasted: text, app: targetApp, pressedReturn: false
                )
            }
            if let said, preferences.showsTidyBeforeInsert {
                review(heard: said, tidied: putIn, label: offer.label, duration: duration)
                return
            }
        }
        lastText = putIn
        await putInWords(putIn, heard: said, duration: duration)
    }

    /// Pastes the words, or keeps them in the pill when nothing takes text, and keeps the transcript.
    private func putInWords(_ text: String, heard: String?, duration: TimeInterval) async {
        // Where nothing takes text, such as on the desktop or in a list, the words wait in the pill for a field
        // instead of being pasted into nowhere. An app that can't say is pasted into as before.
        let focus = await services.system.textFocus()
        // Escape meanwhile: nothing goes in and nothing is kept, as before the paste.
        guard phase == .finishing else { return }
        save(text, duration: duration, appName: targetApp?.name, heard: heard)
        if heard != nil, let tidyActionID {
            try? services.actions?.markActionApplied(id: tidyActionID)
        }
        if focus == .cannotTakeText {
            hold(text)
        } else {
            await paste(text)
        }
    }

    // MARK: Tidying

    enum TidyOutcome: Equatable {
        case tidied(String)
        /// Put in as said, with the reason the pill gives.
        case asSaid(String)
    }

    /// Works out whether this dictation will be tidied, and how, so the pill's tag can show it while it listens.
    private func prepareTidy(_ preferences: AppPreferences) {
        tidyOffer = nil
        tidyOptions = []
        let writesIn = keyTake?.writesIn
        guard field == nil, purpose == .words, preferences.tidiesDictation || writesIn != nil else { return }
        let hasKey = (try? services.apiKeys.hasAPIKey()) ?? false
        guard let model = DictationTidy.model(
            engine: preferences.tidyEngine,
            appleUnavailable: services.writing.unavailableReason(for: .appleOnDevice),
            hasAPIKey: hasKey
        ) else {
            if let writesIn {
                writeInMissing = "no model can write it in \(DictationLanguage(id: writesIn).displayName)"
            }
            return
        }
        let styles = (try? services.styles.loadStyles()) ?? []
        var choice = DictationTidy.choice(for: targetApp, styles: styles, preferences: preferences, store: services.styles)
        // Writing in another language can't be done as said, so As said becomes As written for this key.
        if writesIn != nil, choice == .asSaid { choice = .asWritten }
        tidyOptions = DictationTidy.options(styles: styles, writing: writesIn != nil)
        tidyOffer = TidyOffer(
            choice: choice,
            label: DictationTidy.label(of: choice, styles: styles, writingIn: writesIn),
            appKey: TemplateMemory.key(for: targetApp),
            model: model,
            style: styles.first { TidyChoice.style($0.id) == choice },
            writesIn: writesIn
        )
    }

    /// The line after tidied words went in.
    static func lineText(for offer: TidyOffer) -> String {
        if let writesIn = offer.writesIn { return "Written in \(DictationLanguage(id: writesIn).displayName)" }
        return offer.choice == .asWritten ? "Tidied" : "Tidied in \(offer.label)"
    }

    /// The tag's list: tidies this dictation another way, and the next ones in this app too.
    public func chooseTidy(_ choice: TidyChoice) {
        guard var offer = tidyOffer, offersTidyChoice, offer.writesIn == nil || choice != .asSaid else { return }
        let app = offer.appKey
        try? services.settings.updatePreferences { $0.tidyChoices[app] = choice }
        preferences.tidyChoices[app] = choice
        let styles = (try? services.styles.loadStyles()) ?? []
        offer.choice = choice
        offer.label = DictationTidy.label(of: choice, styles: styles, writingIn: offer.writesIn)
        offer.style = styles.first { TidyChoice.style($0.id) == choice }
        tidyOffer = offer
    }

    /// Asks the model for the tidy, within the time limit. A failure, a slow answer or a tidy that rewrote the
    /// words puts them in as said.
    private func tidy(_ text: String, with offer: TidyOffer) async -> TidyOutcome {
        let apiKey: String
        if offer.model.isLocal {
            apiKey = ""
        } else if let key = try? services.apiKeys.loadAPIKey(), !key.isEmpty {
            apiKey = key
        } else {
            return .asSaid("the Claude key couldn't be read")
        }
        // The model is told the language's English name, which every model knows.
        let writingIn = offer.writesIn.map { Locale(identifier: "en").localizedString(forLanguageCode: $0) ?? $0 }
        let request = WritingRequest(
            task: .tidy(text: text, writingIn: writingIn),
            style: offer.choice == .asWritten ? nil : offer.style,
            model: offer.model,
            quality: preferences.quality,
            spellings: preferences.spellingsToKeep
        )
        let writing = services.writing
        let limit = tidyTiming.limit
        let answer: Result<String, any Error>? = await withTaskGroup(of: Result<String, any Error>?.self) { group in
            group.addTask {
                do {
                    var draft = ""
                    for try await delta in writing.stream(request, apiKey: apiKey) {
                        draft += delta
                    }
                    return .success(draft)
                } catch {
                    return .failure(error)
                }
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let answer else {
            let seconds = max(1, Int(limit.components.seconds))
            return .asSaid("no answer in \(seconds) second\(seconds == 1 ? "" : "s")")
        }
        let draft: String
        switch answer {
        case .success(let text):
            draft = text
        case .failure(let error):
            dictationLog.error("Tidying failed: \(error.localizedDescription, privacy: .public)")
            // Apple's model refuses languages it doesn't know, and some sensitive text.
            return .asSaid(offer.model.isLocal ? "Apple's model couldn't tidy it" : "the tidy didn't work")
        }
        let tidied = ResultCleaner.clean(draft, source: text).text.trimmingCharacters(in: .whitespacesAndNewlines)
        recordTidy(model: offer.model)
        guard !tidied.isEmpty else { return .asSaid("the tidy came back empty") }
        // Written in another language, every word changes, as it should.
        guard offer.writesIn != nil || !DictationTidy.changedTooMuch(from: text, to: tidied) else {
            return .asSaid("the tidy changed too much")
        }
        return .tidied(tidied)
    }

    /// Notes the tidy for the Spending page, as text written by a model. Never the words.
    private func recordTidy(model: WritingModel) {
        tidyActionID = nil
        guard let store = services.actions else { return }
        let action = WritingAction(date: now(), kind: .tidy, model: model.rawValue, appName: targetApp?.name)
        do {
            try store.recordAction(action)
            tidyActionID = action.id
        } catch {
            dictationLog.error("Noting a tidy failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Shows the tidied words in the pill, beside the words as heard, for Put in or As said.
    private func review(heard: String, tidied: String, label: String, duration: TimeInterval) {
        pendingTidyLine = nil
        reviewDuration = duration
        tidyReview = TidyReview(heard: heard, tidied: tidied, label: label)
        phase = .reviewing
    }

    /// The pill's Put in, or As said, while the tidied words wait.
    public func putInReviewed(asSaid: Bool) {
        guard phase == .reviewing, let review = tidyReview else { return }
        let text = asSaid ? review.heard : review.tidied
        tidyReview = nil
        phase = .finishing
        lastText = text
        let duration = reviewDuration
        holdTask = Task { [weak self] in
            await self?.putInWords(text, heard: asSaid ? nil : review.heard, duration: duration)
        }
    }

    /// The pill's As said, a moment after tidied words went in: puts the words as heard in place of the tidy, if
    /// the same field still has the cursor right after them. Otherwise, or after Return, they are copied.
    public func takeBackTidy() {
        guard phase == .idle, var line = tidyLine, let heard = line.heard else { return }
        noticeTask?.cancel()
        line.heard = nil
        tidyLine = line
        let replacement = preferences.addsSpaceAfterDictation ? heard + " " : heard
        noticeTask = Task { [weak self] in
            guard let self else { return }
            var putBack = false
            if !line.pressedReturn, let app = line.app {
                putBack = await services.system.takeBack(line.pasted, with: replacement, in: app) == .inserted
            }
            guard !Task.isCancelled, phase == .idle else { return }
            if putBack {
                lastText = heard
                tidyLine?.text = "Put in as said"
                startWatchingField(pasted: replacement, app: line.app)
            } else {
                services.system.copyToClipboard(heard)
                tidyLine?.text = "Copied what you said"
            }
            try? await Task.sleep(for: tidyTiming.afterTakeBack)
            guard !Task.isCancelled, phase == .idle else { return }
            tidyLine = nil
            hidePillOrOffer()
        }
    }

    // MARK: Hearing the last take again

    /// Keeps the take's sound in memory for a minute, so another model can hear it again, when the words went
    /// into an app and another model is ready. Returns whether it was kept.
    private func keepLastTake(pasted: String, pressedReturn: Bool) -> Bool {
        guard let sound = takeSound, !sound.isEmpty, purpose == .words, field == nil, showsModelSwitch else {
            return false
        }
        let others = readyModels.filter { $0 != model }
        guard !others.isEmpty else { return false }
        lastTake = LastTake(
            sound: sound, model: model, language: language, pasted: pasted, app: targetApp,
            pressedReturn: pressedReturn, offer: tidyOffer, saved: savedDictation
        )
        hearAgainModels = others
        lastTakeTask?.cancel()
        let keptFor = lastTakeKeptFor
        lastTakeTask = Task { [weak self] in
            try? await Task.sleep(for: keptFor)
            guard !Task.isCancelled, let self, !self.isHearingAgain else { return }
            self.forgetLastTake()
        }
        return true
    }

    /// The sound is let go: after the minute, at the next take, or when OmanAI quits.
    private func forgetLastTake() {
        lastTakeTask?.cancel()
        lastTakeTask = nil
        lastTake = nil
        hearAgainModels = []
    }

    /// The list on the line after the words went in is open: the line stays until it closes.
    public func keepLineOpen(_ open: Bool) {
        guard phase == .idle, tidyLine != nil, !isHearingAgain else { return }
        noticeTask?.cancel()
        guard !open else { return }
        hideLine(after: tidyTiming.lineShownFor)
    }

    private func hideLine(after delay: Duration) {
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, self.phase == .idle else { return }
            self.tidyLine = nil
            self.hidePillOrOffer()
        }
    }

    /// Another model hears the last take again, from its kept sound. Its words take the place of the ones put in,
    /// if the same field still has the cursor right after them; otherwise, or after Return, they are copied.
    public func hearAgain(with newModel: DictationModel) {
        guard phase == .idle, !isHearingAgain, var take = lastTake, hearAgainModels.contains(newModel),
              let speech = services.speech else { return }
        noticeTask?.cancel()
        isHearingAgain = true
        var line = tidyLine ?? TidyLine(text: "", heard: nil, pasted: take.pasted, app: take.app, pressedReturn: take.pressedReturn)
        line.heard = nil
        line.text = "Hearing it with \(newModel.shortName)…"
        tidyLine = line
        presenter?.showDictationPill(at: position)
        noticeTask = Task { [weak self] in
            guard let self else { return }
            let language = await self.language(for: newModel, wanting: take.language, speech: speech)
            let heard: String
            do {
                heard = try await speech.hearAgain(take.sound, model: newModel, language: language, words: words)
            } catch {
                let message = (error as? DictationError)?.message ?? error.localizedDescription
                await self.endHearingAgain(saying: "\(newModel.shortName) couldn't hear it: \(message)")
                return
            }
            let text = tidy(heard.trimmingCharacters(in: .whitespacesAndNewlines))
            guard !text.isEmpty else {
                await self.endHearingAgain(saying: "\(newModel.shortName) heard no words")
                return
            }
            var putIn = text
            if let offer = take.offer, offer.tidies(text), case .tidied(let tidied) = await tidy(text, with: offer) {
                putIn = tidied
            }
            let replacement = preferences.addsSpaceAfterDictation ? putIn + " " : putIn
            var putBack = false
            if !take.pressedReturn, let app = take.app {
                putBack = await services.system.takeBack(take.pasted, with: replacement, in: app) == .inserted
            }
            guard !Task.isCancelled else { return }
            if putBack {
                take.pasted = replacement
                startWatchingField(pasted: replacement, app: take.app)
            } else {
                services.system.copyToClipboard(putIn)
            }
            lastText = putIn
            take.saved = replaceTranscript(take.saved, with: putIn, heard: putIn == text ? nil : text, model: newModel, language: language)
            hearAgainModels = hearAgainModels.filter { $0 != newModel } + [take.model]
            take.model = newModel
            take.language = language
            lastTake = take
            await self.endHearingAgain(
                saying: putBack ? "Heard again by \(newModel.shortName)" : "Copied what \(newModel.shortName) heard"
            )
        }
    }

    private func endHearingAgain(saying text: String) async {
        isHearingAgain = false
        tidyLine?.text = text
        hideLine(after: tidyTiming.lineShownFor)
    }

    /// The transcript kept of the take now holds what the other model heard.
    private func replaceTranscript(
        _ saved: SavedDictation?, with text: String, heard: String?, model: DictationModel, language: DictationLanguage
    ) -> SavedDictation? {
        guard let saved, let store = services.dictations else { return saved }
        let replacement = SavedDictation(
            id: saved.id, date: saved.date, text: text, duration: saved.duration, model: model.rawValue,
            language: language.isAutomatic ? saved.language : language.id, appName: saved.appName, heardText: heard
        )
        do {
            try store.deleteDictation(id: saved.id)
            try store.saveDictation(replacement)
            return replacement
        } catch {
            dictationLog.error("Replacing a transcript failed: \(error.localizedDescription, privacy: .public)")
            return saved
        }
    }

    /// Pastes the words at the cursor of the app in front, with a space after them and Return if Settings says so.
    private func paste(_ text: String) async {
        let pasted = preferences.addsSpaceAfterDictation ? text + " " : text
        let outcome = await services.system.insertAtCursor(pasted, in: nil)
        guard phase == .finishing else { return }
        switch outcome {
        case .inserted:
            if preferences.dictationSubmit != .off {
                try? await Task.sleep(for: Self.submitDelay)
                // Escape meanwhile means nothing more is pressed.
                guard phase == .finishing else { return }
                services.system.pressReturn(withCommand: preferences.dictationSubmit == .commandReturn)
            }
            if purpose == .words, field == nil, preferences.dictationSubmit == .off {
                startWatchingField(pasted: pasted, app: targetApp)
            }
            var line = pendingTidyLine
            line?.pasted = pasted
            line?.pressedReturn = preferences.dictationSubmit != .off
            if keepLastTake(pasted: pasted, pressedReturn: preferences.dictationSubmit != .off), line == nil {
                // A moment to hear the words again with another model.
                line = TidyLine(
                    text: "Put in", heard: nil, pasted: pasted, app: targetApp,
                    pressedReturn: preferences.dictationSubmit != .off
                )
            }
            end(showing: line)
        case .permissionMissing:
            services.system.copyToClipboard(text)
            end(notice: "OmanAI needs Accessibility to paste. Your words were copied instead.")
        case .selectionChanged, .focusMoved, .sourceUnavailable:
            services.system.copyToClipboard(text)
            end(notice: Self.copiedNotice)
        }
    }

    /// Keeps the words in the pill and watches for a field to take them. The dictation itself is over, so the menu
    /// bar icon is still again and opens the panel when clicked.
    private func hold(_ text: String) {
        heldText = text
        phase = .holding
        listeningSince = nil
        isLoadingModel = false
        presenter?.setDictationActive(false)
        updatesTask?.cancel()
        updatesTask = nil
        session = nil
        holdTask = Task { [weak self] in
            await self?.waitForField()
        }
    }

    /// Asks the app in front what has the cursor, a few times a second, and pastes the words as soon as a field that
    /// takes text has it, in that app or another. An app that can't say has its accessibility support switched on,
    /// which makes an Electron app say; one that still can't is never pasted into here, since nobody chose it, and
    /// Paste in the pill is for those. After a minute the words are copied instead.
    private func waitForField() async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: holdTiming.giveUpAfter)
        while clock.now < deadline {
            try? await Task.sleep(for: holdTiming.checkEvery)
            guard phase == .holding, !Task.isCancelled else { return }
            let focus = await services.system.textFocus()
            guard phase == .holding, !Task.isCancelled, let heldText else { return }
            switch focus {
            case .takesText:
                phase = .finishing
                await paste(heldText)
                return
            case .unknown:
                // An Electron app says what has the cursor once its accessibility support is on, within seconds.
                await services.system.switchOnFocusReporting()
                // The wait may have ended meanwhile, after everything was switched back off.
                if phase != .holding {
                    services.system.switchOffFocusReporting()
                }
            case .cannotTakeText:
                break
            }
        }
        guard phase == .holding, !Task.isCancelled, let heldText else { return }
        services.system.copyToClipboard(heldText)
        end(notice: Self.waitedNotice)
    }

    private func save(_ text: String, duration: TimeInterval, appName: String?, heard: String? = nil) {
        guard let store = services.dictations else { return }
        let dictation = SavedDictation(
            date: startedAt ?? now(),
            text: text,
            duration: duration,
            model: model.rawValue,
            language: language.isAutomatic ? (listeningLanguage.isAutomatic ? nil : listeningLanguage.id) : language.id,
            appName: appName,
            heardText: heard
        )
        savedDictation = nil
        do {
            // Counted whatever is kept: the numbers in OmanAI's window need no words.
            try store.recordDictationCount(DictationCount(
                id: dictation.id, date: dictation.date, words: DictationCount.words(in: text), duration: duration, appName: appName
            ))
            guard history != .off else { return }
            try store.saveDictation(dictation)
            savedDictation = dictation
            if let limit = history.limit {
                try store.trimDictations(keepingNewest: limit)
            }
        } catch {
            dictationLog.error("Saving a dictation failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func fail(_ error: any Error) {
        guard phase != .idle else { return }
        let message = (error as? DictationError)?.message ?? error.localizedDescription
        dictationLog.error("Dictation stopped: \(message, privacy: .public)")
        let session = self.session
        // Words already shown in the panel's field stay there, since they are all the person has.
        end(notice: message)
        if let session {
            Task { await session.cancel() }
        }
    }

    private func restoreOutput() {
        guard mutedOutput else { return }
        services.system.setOutputMuted(false)
        mutedOutput = false
    }

    /// Back to idle. With a notice, the sentence stays on screen for a moment.
    private func end(notice message: String? = nil, showing line: TidyLine? = nil) {
        if let waiter = shortcutWaiter {
            // Cancelled, or no words were heard: the shortcut stops with a reason.
            shortcutWaiter = nil
            waiter.resume(throwing: DictationError.failed(transcript.text.isEmpty ? "No words were heard." : "The dictation was cancelled."))
        }
        tidyReview = nil
        isTidying = false
        pendingTidyLine = nil
        holdTask?.cancel()
        holdTask = nil
        heldText = nil
        takeSound = nil
        carriedSound = SpokenTake(samples: [])
        languagesTask?.cancel()
        languagesTask = nil
        // Accessibility support switched on in apps while words waited goes back off, however the wait ended.
        services.system.switchOffFocusReporting()
        restoreOutput()
        improvesAfter = false
        services.system.setTemporaryShortcut(nil, for: .cancelDictation)
        if let speech = services.speech {
            let delay = unloadAfter
            Task { await speech.unloadModels(after: delay) }
        }
        presenter?.setDictationActive(false)
        updatesTask?.cancel()
        updatesTask = nil
        session = nil
        startTask = nil
        switchTask?.cancel()
        switchTask = nil
        readyTask?.cancel()
        readyTask = nil
        carriedText = ""
        finishAfterSwitch = false
        finishWhenStarted = false
        phase = .idle
        mode = nil
        level = 0
        listeningSince = nil
        isLoadingModel = false
        let wasChange = purpose == .change
        purpose = .words
        if wasChange {
            // The pill stays for the change: being written, or back to the one in review.
            let keepsPill = handingOverChange || (spokenChange?.listeningStopped() ?? false)
            handingOverChange = false
            if keepsPill {
                field = nil
                return
            }
        }

        if let line, message == nil {
            // A moment to take the tidy back, or to read why the words went in as said.
            field = nil
            tidyLine = line
            presenter?.showDictationPill(at: position)
            hideLine(after: tidyTiming.lineShownFor)
            return
        }
        guard let message else {
            field = nil
            hidePillOrOffer()
            return
        }
        if field != nil, let panel {
            panel.showNotice(message)
            field = nil
            return
        }
        field = nil
        notice = message
        presenter?.showDictationPill(at: position)
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeDuration)
            guard let self, !Task.isCancelled, self.phase == .idle else { return }
            self.notice = nil
            self.hidePillOrOffer()
        }
    }
}

/// The parts of the Dictation page in Settings.
enum DictationPage: String, CaseIterable, Identifiable {
    case model, look, words, sound

    var id: String { rawValue }

    var title: String {
        switch self {
        case .model: "Model"
        case .look: "Look"
        case .words: "Words"
        case .sound: "Sound"
        }
    }
}
