import Foundation
import Observation
import OmanCore

/// The window's Write page: the person's text on the left, what an action made of it on the right, and one bar to
/// describe a change. The writing is the menu bar panel's own: the page holds a panel model of its own, which keeps
/// its results on the page instead of putting them into an app.
@MainActor
@Observable
public final class WriteModel {
    /// What made the result on show, as the switch at the top of the page marks it.
    enum Action: Equatable {
        case proofread
        case rewrite
        case explain
        /// One of the person's own actions.
        case custom(UUID)
        /// A change described in the bar while there was no result to change: a rewrite of the text, or with no text,
        /// new text written from the description.
        case described(String)

        /// Whether it needs text to work on. A description with no text writes new text.
        var needsText: Bool {
            if case .described = self { return false }
            return true
        }

        /// Whether the style chosen beside the switch shapes the result. An explanation, and the answer of an action
        /// that is only read, are for the person and not written as them.
        func takesStyle(among actions: [CustomAction]) -> Bool {
            switch self {
            case .proofread, .rewrite, .described: true
            case .explain: false
            case .custom(let id): actions.first { $0.id == id }?.output == .paste
            }
        }
    }

    let panel: PanelViewModel
    /// The microphone under the person's text.
    let dictation: FieldDictation
    /// The microphone in the bar.
    let describeDictation: FieldDictation
    /// What is typed or said in the bar.
    var describe = ""
    /// The action whose result is on show or being written; nil before the first, and once a result became the text.
    private(set) var action: Action?
    /// The text the action ran on, so that picking it again runs it only when the text changed since.
    @ObservationIgnored private var ranOn: String?
    /// The panel holds what presents it weakly, so the page keeps it.
    @ObservationIgnored private let presenter: WritePresenter
    @ObservationIgnored private var hasBegun = false

    init(services: AppServices, openSettings: @escaping @MainActor () -> Void) {
        presenter = WritePresenter(openSettings: openSettings)
        panel = PanelViewModel(services: services, presenter: presenter, putsTextInApps: false)
        dictation = FieldDictation(services: services)
        describeDictation = FieldDictation(services: services)
        dictation.read = { [weak self] in self?.panel.workingText ?? "" }
        dictation.write = { [weak self] text in self?.panel.workingText = text }
        describeDictation.read = { [weak self] in self?.describe ?? "" }
        describeDictation.write = { [weak self] text in self?.describe = text }
    }

    /// The text worked on: typed, pasted or said here, or brought from a dictation or a meeting.
    var text: String {
        get { panel.workingText }
        set { panel.workingText = newValue }
    }

    var hasText: Bool { !text.trimmed.isEmpty }

    // MARK: Opening

    /// Starts afresh on `text`, with no result and nothing described.
    func begin(with text: String = "") {
        dictation.cancel()
        describeDictation.cancel()
        panel.begin(with: SelectionCapture(app: nil, text: text.isEmpty ? nil : text))
        action = nil
        ranOn = nil
        describe = ""
        hasBegun = true
    }

    /// The page opens from the toolbar: empty the first time, later as it was left, with the styles, actions and
    /// settings read again.
    func open() {
        guard hasBegun else {
            begin()
            return
        }
        panel.reloadChoices()
    }

    /// The page goes out of sight: a microphone still listening stops, and what it heard stays.
    func leave() {
        dictation.finish()
        describeDictation.finish()
    }

    // MARK: Actions

    var isWorking: Bool { panel.screen == .working }
    var hasResult: Bool { panel.screen == .result }
    var hasFailed: Bool { panel.screen == .failed }
    /// A result that is only read, such as an explanation: Copy is all it offers.
    var isOnlyToRead: Bool { panel.isOnlyToRead }
    /// A result that can become the text, or be changed by a description.
    var canChangeResult: Bool { hasResult && !isOnlyToRead }

    /// Runs an action on the text, and runs it again when another is picked. Picking the action on show runs it again
    /// only if the text changed since. While the microphone under the text listens, it runs once the last words are
    /// in.
    func run(_ action: Action) {
        if dictation.isActive {
            dictation.finish { [weak self] in self?.run(action) }
            return
        }
        guard hasText || !action.needsText else { return }
        if action == self.action, ranOn == text, isWorking || hasResult { return }
        start(action)
    }

    /// Runs one of the person's own actions, as the Actions menu picks it.
    func run(_ custom: CustomAction) {
        run(.custom(custom.id))
    }

    private func start(_ action: Action) {
        let ranText = text
        switch action {
        case .proofread:
            panel.proofread()
        case .rewrite:
            panel.instruction = ""
            panel.rewrite()
        case .explain:
            panel.explain()
        case .custom(let id):
            guard let custom = panel.customActions.first(where: { $0.id == id }) else { return }
            panel.runCustomAction(custom)
        case .described(let change):
            if ranText.trimmed.isEmpty {
                panel.composePrompt = change
                panel.compose()
                panel.composePrompt = ""
            } else {
                panel.instruction = change
                panel.rewrite()
                panel.instruction = ""
            }
        }
        self.action = action
        ranOn = ranText
    }

    /// The person's own action picked, for the switch to name.
    var customAction: CustomAction? {
        guard case .custom(let id) = action else { return nil }
        return panel.customActions.first { $0.id == id }
    }

    // MARK: Style

    func chooseStyle(_ id: UUID?) {
        guard id != panel.selectedStyleID else { return }
        panel.selectStyle(panel.styles.first { $0.id == id })
        // A result on show is written again in the style just picked, when the style shapes it.
        guard let action, isWorking || hasResult, action.takesStyle(among: panel.customActions) else { return }
        start(action)
    }

    // MARK: Describing a change

    var canDescribe: Bool { !describe.trimmed.isEmpty }

    /// Sends what the bar holds: a change to the result on show; before there is one, the text rewritten as described;
    /// with no text yet, new text written from the description. A microphone still listening finishes first.
    func sendDescription() {
        if describeDictation.isActive {
            describeDictation.finish { [weak self] in self?.sendDescription() }
            return
        }
        if dictation.isActive {
            dictation.finish { [weak self] in self?.sendDescription() }
            return
        }
        let change = describe.trimmed
        guard !change.isEmpty else { return }
        describe = ""
        if canChangeResult {
            panel.adjustment = change
            panel.applyAdjustment()
        } else {
            start(.described(change))
        }
    }

    // MARK: The result

    /// The result becomes the text, ready for another pass.
    func replace() {
        guard canChangeResult, !panel.draft.isEmpty else { return }
        text = panel.draft
        panel.goBack()
        action = nil
        ranOn = nil
    }

    /// Another version of the result. When the text changed since, the action runs on the text as it is now.
    func tryAgain() {
        guard let action else { return }
        if text != ranOn {
            run(action)
        } else if hasFailed {
            panel.retryFailed()
        } else {
            panel.tryAgain()
        }
    }

    /// Stops the result being written, and leaves no result.
    func stop() {
        panel.stop()
        if hasResult || hasFailed { panel.goBack() }
        action = nil
        ranOn = nil
    }

    func copy() {
        panel.copyResult()
    }

    /// How many places a proofread changed, once it is in; nil for every other result.
    var changeCount: Int? { panel.proofreadChanges?.count }

    /// Whether the result can show the words a proofread replaced, or the text the result was made from.
    var offersOriginal: Bool { canChangeResult && (panel.offersChanges || panel.offersOriginal) }

    var showsOriginal: Bool { panel.offersChanges ? panel.showChanges : panel.showOriginal }

    func toggleOriginal() {
        if panel.offersChanges {
            panel.showChanges.toggle()
        } else if panel.offersOriginal {
            panel.showOriginal.toggle()
        }
    }

    // MARK: The text

    func paste() {
        dictation.cancel()
        panel.pasteWorkingText()
    }

    func clear() {
        dictation.cancel()
        text = ""
    }
}

/// The Write page in the place of the panel's window: there is nothing to hide, pin or size, and Settings opens as it
/// does from the window.
@MainActor
final class WritePresenter: PanelPresenting {
    private let opensSettings: @MainActor () -> Void

    init(openSettings: @escaping @MainActor () -> Void) {
        opensSettings = openSettings
    }

    func hidePanel() {}
    func showPanel() {}
    func setPanelPinned(_ pinned: Bool) {}
    func setPanelContentHeight(_ height: CGFloat) {}

    func openSettings() {
        opensSettings()
    }
}
