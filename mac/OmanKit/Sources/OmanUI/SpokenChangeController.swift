import Foundation
import Observation
import OmanCore
import os

private let changeLog = Logger(subsystem: "com.romanbitca.oman", category: "change")

/// What a spoken change works on.
public enum SpokenChangeTarget: Equatable, Sendable {
    /// Text selected in an app, which the change replaces.
    case selection(text: String, app: SourceApp)
    /// Nothing was selected: what is said is written, and goes in at the cursor.
    case cursor(app: SourceApp)

    var app: SourceApp {
        switch self {
        case .selection(_, let app), .cursor(let app): app
        }
    }

    var selectedText: String? {
        if case .selection(let text, _) = self { return text }
        return nil
    }
}

/// A spoken change, kept in memory only, so the panel can show it afterwards. Never stored.
struct SpokenChange: Equatable, Sendable {
    enum Outcome: Equatable, Sendable {
        /// Shown for review, then kept or left: nothing went in.
        case notPutIn
        case applied
        /// Replace was pressed, or it was to go straight in, but it wasn't pasted.
        case notPasted(QuickFixProblem)
        case failed(message: String, error: WritingError?)
    }

    let date: Date
    let target: SpokenChangeTarget
    /// The words said last: the instruction, or the further change asked for.
    let instruction: String
    let result: String?
    let request: WritingRequest
    let outcome: Outcome
    /// The written text as the Spending page counts it.
    let actionID: UUID?
}

public enum SpokenChangePhase: Equatable, Sendable {
    case idle
    /// A dictation is listening for what to change.
    case listening
    /// The words were heard, and the change is being written.
    case writing
    /// The change waits in the pill for Replace, a tap of the key, a further change, or Keep mine.
    case review
    /// Going in.
    case pasting
    /// The request failed. The pill shows why, with Try again.
    case failed
}

/// Say a change: a key held over selected text while the person says what to change. The words go to the writing
/// model as if typed into Describe your change, with the style the panel would open on in that app and no context,
/// and the result waits in the pill to be put in, changed further, or left. With nothing selected the words are a
/// Compose request, put in at the cursor.
@MainActor
@Observable
public final class SpokenChangeController {
    struct Timing {
        /// How long the menu bar icon shows its check mark after a change went in.
        var doneFor = Duration.seconds(3)
        /// A press in review shorter than this is a tap, which puts the change in. Held longer, it listens for a
        /// further change.
        var tapLimit = Duration.milliseconds(350)
    }

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private weak var presenter: (any SpokenChangePresenting)?
    @ObservationIgnored private let now: () -> Date
    /// Set by the app shell. The dictation listens for what to change.
    @ObservationIgnored public weak var dictation: DictationController?
    @ObservationIgnored var timing = Timing()
    @ObservationIgnored private(set) var writeTask: Task<Void, Never>?
    @ObservationIgnored private(set) var pasteTask: Task<Void, Never>?
    @ObservationIgnored private var captureTask: Task<SelectionCapture, Never>?
    @ObservationIgnored private var furtherTask: Task<Void, Never>?
    @ObservationIgnored private var markTask: Task<Void, Never>?
    /// Counts the changes started, so one that was left never acts after its wait.
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var pressedAt = Date.distantPast
    /// The press under way started the dictation, so letting go finishes it.
    @ObservationIgnored private var pressStartedListening = false
    /// Hold to dictate started this dictation, and it becomes a change only if text turns out to be selected.
    @ObservationIgnored private var fromDictateKey = false
    @ObservationIgnored private var terminalPasteConfirmed = false
    @ObservationIgnored private var actionID: UUID?
    @ObservationIgnored private var position: DictationPillPosition = .menuBar
    /// What the review showed before a further change was asked for, to go back to if it is cancelled.
    @ObservationIgnored private var beforeFurther: (result: String, request: WritingRequest, instruction: String)?

    public private(set) var phase: SpokenChangePhase = .idle
    /// Known once the selection has been read.
    public private(set) var target: SpokenChangeTarget?
    /// The words said last.
    public private(set) var instruction = ""
    /// The text as it streams in.
    public private(set) var draft = ""
    /// The change, once written.
    public private(set) var result: String?
    public private(set) var request: WritingRequest?
    /// The style the change is written in, by name, or As written.
    public private(set) var styleName = "As written"
    /// Why nothing went in, while the pill shows it.
    private(set) var problem: QuickFixProblem?
    /// A sentence under the change, such as a terminal's second press.
    public private(set) var notice: String?
    public private(set) var errorMessage: String?
    /// The last spoken change, kept until OmanAI quits or the next one ends. Never stored.
    private(set) var last: SpokenChange?
    @ObservationIgnored private var changesCache: (original: String, result: String, changes: TextChanges)?

    public init(services: AppServices, presenter: any SpokenChangePresenting, now: @escaping () -> Date = Date.init) {
        self.services = services
        self.presenter = presenter
        self.now = now
    }

    public var hasLast: Bool { last != nil }

    /// The pill shows the change: being written, for review, going in or failed.
    public var isShowing: Bool { phase != .idle && phase != .listening }

    /// An explanation, or an action whose answer is only read: Copy instead of Replace.
    public var isOnlyToRead: Bool { request?.task.isOnlyToRead ?? false }

    /// Nothing was selected, so the change goes in at the cursor.
    public var insertsAtCursor: Bool {
        if case .cursor = target { return true }
        return false
    }

    /// What the change did to the selection, word by word. Nil without a selection, or until it is written.
    var changes: TextChanges? {
        guard let original = target?.selectedText, let result, !isOnlyToRead else { return nil }
        if let cache = changesCache, cache.original == original, cache.result == result { return cache.changes }
        let changes = TextChanges(from: original, to: result)
        changesCache = (original, result, changes)
        return changes
    }

    /// The count capsule in review: changes, or the words before and after when most of them changed.
    public var countLabel: String {
        guard let result else { return "" }
        if isOnlyToRead { return "To read" }
        guard let changes, let original = target?.selectedText else {
            let words = DictationCount.words(in: result)
            return words == 1 ? "1 word" : "\(words) words"
        }
        if changes.isRewrite {
            return "\(DictationCount.words(in: original)) → \(DictationCount.words(in: result)) words"
        }
        switch changes.count {
        case 0: return "No changes"
        case 1: return "1 change"
        default: return "\(changes.count) changes"
        }
    }

    /// The new words can be marked: a change that kept most of the words.
    var marksChanges: Bool {
        guard let changes else { return false }
        return changes.count > 0 && !changes.isRewrite
    }

    // MARK: The key

    /// The Say a change key went down, or a tap of it was seen. Starts listening, or with a change in review waits
    /// to see whether this is a tap, which puts it in, or a hold, which listens for a further change.
    /// `since` is when the keys went down, when that was earlier than now, as for keys held on their own, which
    /// are told only once they are known to be held alone.
    public func pressed(since: Date? = nil) {
        guard let dictation else { return }
        pressedAt = since ?? now()
        pressStartedListening = false
        switch phase {
        case .review:
            guard furtherTask == nil else { return }
            let current = attempt
            let elapsed = now().timeIntervalSince(pressedAt)
            let wait = timing.tapLimit - .milliseconds(Int(max(elapsed, 0) * 1000))
            furtherTask = Task { [weak self] in
                try? await Task.sleep(for: wait)
                guard let self, !Task.isCancelled, self.attempt == current, self.phase == .review else { return }
                self.furtherTask = nil
                self.listenForFurtherChange()
            }
        case .failed:
            leave()
            start()
        case .writing, .pasting:
            // One thing at a time.
            return
        case .idle, .listening:
            if dictation.isActive {
                // A tap while a change started with a tap listens finishes it, as Done does.
                if dictation.purpose == .change, dictation.mode == .long {
                    dictation.finishNow()
                }
                return
            }
            start()
        }
    }

    /// The key came up. A short press in review puts the change in; a press that started listening finishes it,
    /// unless it was a tap, which keeps listening until another tap or Done.
    public func released() {
        if let furtherTask {
            furtherTask.cancel()
            self.furtherTask = nil
            apply()
            return
        }
        guard pressStartedListening, let dictation else { return }
        pressStartedListening = false
        let held = now().timeIntervalSince(pressedAt)
        if held < Self.seconds(timing.tapLimit) {
            dictation.keepListening()
        } else {
            dictation.holdReleased()
        }
    }

    /// The keys turned out to be part of another shortcut. Nothing starts, and a dictation they started is dropped.
    public func pressCancelled() {
        furtherTask?.cancel()
        furtherTask = nil
        if pressStartedListening {
            pressStartedListening = false
            dictation?.cancel()
        }
    }

    // MARK: Listening

    private func start() {
        guard let dictation, !dictation.isActive else { return }
        reset()
        fromDictateKey = false
        phase = .listening
        readSelection()
        pressStartedListening = true
        dictation.startChange()
    }

    /// Hold to dictate began with "With text selected, Hold to dictate says a change" on: the selection is read,
    /// and the dictation becomes a change only if some text is selected.
    func dictateKeyStarted() {
        reset()
        fromDictateKey = true
        readSelection()
    }

    private func readSelection() {
        let current = attempt
        let services = services
        captureTask = Task { [weak self] in
            let capture = await services.system.captureSelection()
            self?.selectionRead(capture, current)
            return capture
        }
    }

    private func selectionRead(_ capture: SelectionCapture, _ current: Int) {
        guard current == attempt else { return }
        if let app = capture.app {
            if let text = capture.text {
                target = .selection(text: text, app: app)
            } else {
                target = .cursor(app: app)
            }
        }
        // Hold to dictate over a selection: the words become the change to it.
        if fromDictateKey, case .selection = target, let dictation, dictation.isActive, dictation.purpose == .words {
            phase = .listening
            dictation.becomeChange()
        }
    }

    /// The key held again with a change in review: what is said now changes the result further.
    private func listenForFurtherChange() {
        guard phase == .review, let result, let request, let dictation, !dictation.isActive else { return }
        beforeFurther = (result, request, instruction)
        phase = .listening
        pressStartedListening = true
        dictation.startChange()
    }

    /// A change dictation stopped without words, was cancelled or failed. With a change already written, the review
    /// comes back, and the pill stays; otherwise all is over. Returns whether the pill stays.
    func listeningStopped() -> Bool {
        pressStartedListening = false
        guard phase == .listening else { return false }
        if let before = beforeFurther {
            beforeFurther = nil
            result = before.result
            request = before.request
            instruction = before.instruction
            phase = .review
            setEscape(true)
            return true
        }
        // The dictation hides the pill, or shows why it stopped.
        finish(hidingPill: false)
        return false
    }

    /// The words were heard. They are written into a change now.
    func heard(_ words: String) {
        guard phase == .listening else { return }
        pressStartedListening = false
        instruction = words
        attempt += 1
        let current = attempt
        let further = beforeFurther
        beforeFurther = nil
        position = dictation?.position ?? position
        phase = .writing
        draft = ""
        problem = nil
        notice = nil
        errorMessage = nil
        setEscape(true)
        presenter?.showSpokenChangeStatus(.working, announcement: nil)
        writeTask = Task { [weak self] in
            await self?.write(words, further: further, current)
        }
    }

    // MARK: Writing

    private func write(
        _ words: String,
        further: (result: String, request: WritingRequest, instruction: String)?,
        _ current: Int
    ) async {
        let capture = await captureTask?.value ?? SelectionCapture(app: nil, text: nil)
        guard current == attempt else { return }
        guard services.system.isAccessibilityGranted else {
            fail(current, WritingError.localModel("Say a change needs Accessibility permission. Click OmanAI's menu bar icon."))
            return
        }
        guard let app = capture.app ?? target?.app else {
            fail(current, WritingError.localModel("Click into the app to change, then try again."))
            return
        }
        if target == nil {
            target = capture.text.map { .selection(text: $0, app: app) } ?? .cursor(app: app)
        }

        let preferences = (try? services.settings.preferences()) ?? AppPreferences()
        let model = (try? services.settings.selectedModel()) ?? .default
        var request: WritingRequest
        if var previous = further?.request, let draft = further?.result {
            // As Make a change does in the panel: the result so far, changed as asked.
            previous.refinement = Refinement(currentDraft: draft, adjustment: words)
            request = previous
        } else {
            let styles = (try? services.styles.loadStyles()) ?? []
            let actions = (try? services.customActions?.loadCustomActions()) ?? []
            let styleID = TemplateMemory.preselectedStyleID(
                for: app, styles: styles, preferences: preferences, store: services.styles
            )
            let style = styles.first { $0.id == styleID }
            styleName = style?.displayName ?? "As written"
            let (task, usesStyle) = Self.task(for: words, selection: target?.selectedText, actions: actions)
            request = WritingRequest(
                task: task,
                style: usesStyle ? style : nil,
                // No context: the pill can't show a screenshot before sending it, as the panel does.
                context: WritingContext(),
                model: model,
                quality: preferences.quality,
                outputLanguage: preferences.outputLanguage,
                customInstructions: preferences.customInstructions,
                spellings: preferences.spellingsToKeep
            )
        }
        self.request = request
        guard let apiKey = model.isLocal || request.model.isLocal ? "" : loadAPIKey() else {
            let isSaved = (try? services.apiKeys.hasAPIKey()) ?? false
            fail(current, isSaved ? WritingError.unreadableAPIKey : WritingError.missingAPIKey)
            return
        }

        do {
            for try await delta in services.writing.stream(request, apiKey: apiKey) {
                guard current == attempt, !Task.isCancelled else { return }
                draft += delta
            }
        } catch {
            guard current == attempt, !Task.isCancelled else { return }
            // A cut-off answer ends here too, so it is never put in.
            fail(current, error)
            return
        }
        guard current == attempt, !Task.isCancelled else { return }

        // Exactly what the panel would show and paste.
        let cleaned = ResultCleaner.clean(draft, source: target?.selectedText)
        guard !cleaned.text.trimmed.isEmpty else {
            fail(current, WritingError.noOutput)
            return
        }
        result = cleaned.text
        notice = cleaned.removedHiddenCharacters ? "Hidden characters were removed from this result." : nil
        recordAction(request: request, app: app)
        keepLast(.notPutIn)

        let goesStraightIn = !preferences.showsChangeBeforeApplying && !isOnlyToRead
            && !SensitiveApps.isTerminal(bundleID: app.bundleID)
        if goesStraightIn {
            putIn(current)
        } else {
            phase = .review
            presenter?.showSpokenChangeStatus(.idle, announcement: reviewAnnouncement)
        }
    }

    /// What the words ask for: an action named on its own, or an instruction. With nothing selected, a Compose
    /// request. The second value says whether the app's style applies, as it does in the panel.
    static func task(for words: String, selection: String?, actions: [CustomAction]) -> (WritingTask, Bool) {
        guard let text = selection else {
            return (.compose(request: words, selectedText: nil), true)
        }
        switch SpokenCommand.match(words, actions: actions) {
        case .proofread:
            return (.proofread(text: text), true)
        case .rewrite:
            return (.rewrite(text: text, instruction: nil), true)
        case .explain:
            return (.explain(text: text), false)
        case .custom(let action):
            let task = WritingTask.custom(text: text, instruction: action.instruction.trimmed, output: action.output)
            return (task, action.output == .paste)
        case .instruction(let instruction):
            return (.rewrite(text: text, instruction: instruction), true)
        }
    }

    private var reviewAnnouncement: String {
        isOnlyToRead
            ? "Your answer is ready to read in the pill. Press Escape to close it."
            : "Your change is ready: \(countLabel). Press the key again or click Replace to put it in, or Escape to keep yours."
    }

    private func loadAPIKey() -> String? {
        guard let key = try? services.apiKeys.loadAPIKey(), !key.isEmpty else { return nil }
        return key
    }

    /// Notes the text written for the Spending page and OmanAI's window, as one from the panel is. Never the text.
    private func recordAction(request: WritingRequest, app: SourceApp) {
        actionID = nil
        guard let store = services.actions, let result else { return }
        var changes: Int?
        if case .proofread(let original) = request.task {
            changes = TextChanges(from: original, to: result).count
        }
        let action = WritingAction(date: now(), kind: request.task.kind, model: request.model.rawValue, appName: app.name,
                                   changes: changes)
        do {
            try store.recordAction(action)
            actionID = action.id
        } catch {
            changeLog.error("Noting a spoken change failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func fail(_ current: Int, _ error: any Error) {
        guard current == attempt else { return }
        errorMessage = error.localizedDescription
        if let request, let target {
            last = SpokenChange(
                date: now(), target: target, instruction: instruction, result: nil, request: request,
                outcome: .failed(message: error.localizedDescription, error: error as? WritingError), actionID: nil
            )
        }
        phase = .failed
        presenter?.showSpokenChangeStatus(.idle, announcement: "Say a change didn't work. \(error.localizedDescription)")
    }

    // MARK: The pill's buttons

    /// Replace or Insert, or a tap of the key: the change goes in where the selection or the cursor was.
    public func apply() {
        guard phase == .review, result != nil, !isOnlyToRead, problem == nil else { return }
        if let app = target?.app, SensitiveApps.isTerminal(bundleID: app.bundleID), !terminalPasteConfirmed {
            terminalPasteConfirmed = true
            notice = "Pasted text can run as a command in \(app.name). Press Replace again to paste it, or use Copy."
            return
        }
        putIn(attempt)
    }

    private func putIn(_ current: Int) {
        guard let result, let target else { return }
        phase = .pasting
        presenter?.showSpokenChangeStatus(.working, announcement: nil)
        pasteTask = Task { [weak self] in
            await self?.paste(result, into: target, current)
        }
    }

    private func paste(_ text: String, into target: SpokenChangeTarget, _ current: Int) async {
        // Someone who moved on to another app meanwhile isn't pulled back to this one.
        guard services.system.frontmostApp?.processID == target.app.processID else {
            notPasted(.movedAway, current)
            return
        }
        // As Replace does: the selection is read again first and nothing is pasted if it changed, and the paste is
        // a ⌘V, so ⌘Z in the app brings back what was there.
        let outcome = switch target {
        case .selection(let original, let app):
            await services.system.replaceSelection(expected: original, with: text, in: app)
        case .cursor(let app):
            await services.system.insertAtCursor(text, in: app)
        }
        guard current == attempt else { return }
        switch outcome {
        case .inserted:
            if let actionID {
                try? services.actions?.markActionApplied(id: actionID)
            }
            keepLast(.applied)
            let app = target.app.name
            end()
            presenter?.showSpokenChangeStatus(.done, announcement: "Your change went into \(app).")
            markTask?.cancel()
            let wait = timing.doneFor
            markTask = Task { [weak self] in
                try? await Task.sleep(for: wait)
                guard let self, !Task.isCancelled, self.phase == .idle else { return }
                self.presenter?.showSpokenChangeStatus(.idle, announcement: nil)
            }
        case .selectionChanged, .focusMoved:
            notPasted(.selectionChanged, current)
        case .sourceUnavailable:
            notPasted(.appGone, current)
        case .permissionMissing:
            notPasted(.permissionMissing, current)
        }
    }

    /// The pill stays, saying why, with Copy and Cancel.
    private func notPasted(_ reason: QuickFixProblem, _ current: Int) {
        guard current == attempt else { return }
        problem = reason
        keepLast(.notPasted(reason))
        if !presenterShowsPill {
            presenter?.showChangePill(at: position)
        }
        phase = .review
        setEscape(true)
        presenter?.showSpokenChangeStatus(.idle, announcement: "Nothing went in. \(reason.spoken)")
    }

    /// The pill is on screen from the dictation until the change ends.
    private var presenterShowsPill: Bool { phase != .idle }

    /// Esc, or Keep mine: nothing goes in.
    public func keepMine() {
        guard phase != .idle else { return }
        if phase == .listening {
            dictation?.cancel()
            return
        }
        leave()
    }

    /// Copies the change, for one only to read or one that couldn't go in.
    public func copy() {
        guard let result else { return }
        services.system.copyToClipboard(result)
        leave()
    }

    /// Stop while the change is written: nothing goes in. A further change that is stopped goes back to the one
    /// before it.
    public func stop() {
        guard phase == .writing else { return }
        writeTask?.cancel()
        writeTask = nil
        attempt += 1
        presenter?.showSpokenChangeStatus(.idle, announcement: nil)
        if result != nil {
            draft = ""
            phase = .review
            return
        }
        leave()
    }

    /// Try again after a failed request: the same request again.
    public func tryAgain() {
        guard phase == .failed, let request, target != nil else { return }
        attempt += 1
        let current = attempt
        errorMessage = nil
        draft = ""
        phase = .writing
        presenter?.showSpokenChangeStatus(.working, announcement: nil)
        let instruction = instruction
        // As a further change would, with nothing before it: the words go to the request that failed.
        writeTask = Task { [weak self] in
            guard let self else { return }
            await self.rerun(request, instruction: instruction, current)
        }
    }

    private func rerun(_ request: WritingRequest, instruction: String, _ current: Int) async {
        captureTask = nil
        guard let app = target?.app else { return }
        guard let apiKey = request.model.isLocal ? "" : loadAPIKey() else {
            fail(current, WritingError.missingAPIKey)
            return
        }
        do {
            for try await delta in services.writing.stream(request, apiKey: apiKey) {
                guard current == attempt, !Task.isCancelled else { return }
                draft += delta
            }
        } catch {
            guard current == attempt, !Task.isCancelled else { return }
            fail(current, error)
            return
        }
        guard current == attempt else { return }
        let cleaned = ResultCleaner.clean(draft, source: target?.selectedText)
        guard !cleaned.text.trimmed.isEmpty else {
            fail(current, WritingError.noOutput)
            return
        }
        result = cleaned.text
        recordAction(request: request, app: app)
        keepLast(.notPutIn)
        phase = .review
        presenter?.showSpokenChangeStatus(.idle, announcement: reviewAnnouncement)
    }

    /// Open in panel: the change moves to the panel's result screen, with Replace, Copy, Try again and Make a change.
    public func openInPanel() {
        guard phase == .review || phase == .failed else { return }
        if result != nil { keepLast(problem.map { .notPasted($0) } ?? .notPutIn) }
        end()
        presenter?.openSpokenChangeInPanel()
    }

    /// A click on the menu bar icon. True when it was about a spoken change: one waiting opens in the panel, and
    /// the check mark after one went in shows it there.
    public func iconClicked() -> Bool {
        switch phase {
        case .review, .failed:
            openInPanel()
            return true
        case .writing, .pasting:
            return true
        case .idle, .listening:
            guard markTask != nil, last != nil else { return false }
            markTask?.cancel()
            markTask = nil
            presenter?.showSpokenChangeStatus(.idle, announcement: nil)
            presenter?.openSpokenChangeInPanel()
            return true
        }
    }

    // MARK: Other things starting

    /// A dictation of words is starting, which takes the pill: a change on show is left as it is.
    func wordsDictationStarting() {
        guard phase != .idle, phase != .listening else { return }
        attempt += 1
        writeTask?.cancel()
        if result != nil { keepLast(problem.map { .notPasted($0) } ?? .notPutIn) }
        finish(hidingPill: false)
    }

    /// The panel is opening. A change listening stops, and one on show is left for Show Last Change.
    public func panelWillOpen() {
        clearMark()
        switch phase {
        case .idle:
            return
        case .listening:
            dictation?.cancel()
        case .writing, .review, .pasting, .failed:
            if phase == .pasting { return }
            leave()
        }
    }

    // MARK: Ending

    /// Nothing goes in. What was written stays for Show Last Change.
    private func leave() {
        attempt += 1
        writeTask?.cancel()
        furtherTask?.cancel()
        furtherTask = nil
        if result != nil { keepLast(problem.map { .notPasted($0) } ?? .notPutIn) }
        end()
        presenter?.showSpokenChangeStatus(.idle, announcement: nil)
    }

    private func end() {
        finish(hidingPill: true)
    }

    private func finish(hidingPill: Bool) {
        let wasShowing = phase != .idle
        writeTask = nil
        pasteTask = nil
        captureTask = nil
        furtherTask?.cancel()
        furtherTask = nil
        beforeFurther = nil
        pressStartedListening = false
        fromDictateKey = false
        phase = .idle
        setEscape(false)
        if hidingPill, wasShowing {
            presenter?.hideChangePill()
        }
    }

    private func reset() {
        attempt += 1
        clearMark()
        writeTask?.cancel()
        target = nil
        instruction = ""
        draft = ""
        result = nil
        request = nil
        styleName = "As written"
        problem = nil
        notice = nil
        errorMessage = nil
        terminalPasteConfirmed = false
        actionID = nil
        beforeFurther = nil
        changesCache = nil
    }

    private func clearMark() {
        guard markTask != nil else { return }
        markTask?.cancel()
        markTask = nil
        presenter?.showSpokenChangeStatus(.idle, announcement: nil)
    }

    private func keepLast(_ outcome: SpokenChange.Outcome) {
        guard let target, let request else { return }
        last = SpokenChange(
            date: now(), target: target, instruction: instruction, result: result, request: request, outcome: outcome,
            actionID: outcome == .applied ? nil : actionID
        )
    }

    /// Esc leaves the change while the pill shows it, as it cancels a dictation.
    private func setEscape(_ on: Bool) {
        services.system.setTemporaryShortcut(on ? DictationController.escape : nil, for: .cancelDictation)
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}

extension SpokenChange {
    /// The line under the text when the panel shows this change.
    var panelNotice: String {
        let app = target.app.name
        let time = date.formatted(date: .omitted, time: .shortened)
        switch outcome {
        case .applied:
            return "Your spoken change went into \(app) at \(time). Press ⌘Z in \(app) to bring back what was there."
        case .notPutIn:
            return target.selectedText == nil
                ? "This didn't go in. Click where it should go in \(app) and press Insert, or use Copy."
                : "This didn't go in. Select the text again in \(app) and press Replace, or use Copy."
        case .notPasted(let problem):
            return problem.panelNotice(app: app)
        case .failed(let message, _):
            return message
        }
    }
}
