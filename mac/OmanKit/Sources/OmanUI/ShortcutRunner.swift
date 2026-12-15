import Foundation
import OmanCore

/// Why an action run from Shortcuts gave no text.
public enum ShortcutError: LocalizedError, Equatable, Sendable {
    case noText
    case noKey
    case unknownStyle
    case unknownAction
    case noTranscript

    public var errorDescription: String? {
        switch self {
        case .noText: "There was no text to work on."
        case .noKey: "OmanAI needs your Anthropic API key, or choose Apple's model in the action."
        case .unknownStyle: "That style is no longer in OmanAI."
        case .unknownAction: "That action is no longer in OmanAI."
        case .noTranscript: "There is no transcript yet."
        }
    }
}

/// The model an action run from Shortcuts writes with.
public enum ShortcutModel: Sendable {
    /// The one chosen in Settings.
    case asInSettings
    /// Apple's on-device model, so nothing leaves the Mac and nothing is spent.
    case apple
}

/// OmanAI's actions for Shortcuts, Siri and launchers: text in, text out, with no panel. The menu bar icon shows
/// that one works, as for a quick fix. Each request is noted for the Spending page as from Shortcuts.
@MainActor
public final class ShortcutRunner {
    struct Timing {
        var markShownFor = Duration.seconds(3)
    }

    private let services: AppServices
    private weak var presenter: (any QuickFixPresenting)?
    private weak var dictation: DictationController?
    private let now: () -> Date
    var timing = Timing()
    private var running = 0
    private var markTask: Task<Void, Never>?

    public init(
        services: AppServices,
        presenter: (any QuickFixPresenting)?,
        dictation: DictationController?,
        now: @escaping () -> Date = Date.init
    ) {
        self.services = services
        self.presenter = presenter
        self.dictation = dictation
        self.now = now
    }

    public static let appName = "Shortcuts"

    // MARK: Writing

    public func proofread(_ text: String, styleID: UUID? = nil, model: ShortcutModel = .asInSettings) async throws -> String {
        try await write(.proofread(text: text), source: text, styleID: styleID, model: model)
    }

    public func rewrite(
        _ text: String, styleID: UUID? = nil, instruction: String? = nil, model: ShortcutModel = .asInSettings
    ) async throws -> String {
        try await write(.rewrite(text: text, instruction: instruction), source: text, styleID: styleID, model: model)
    }

    public func explain(_ text: String, model: ShortcutModel = .asInSettings) async throws -> String {
        try await write(.explain(text: text), source: text, styleID: nil, model: model)
    }

    public func run(actionID: UUID, on text: String, model: ShortcutModel = .asInSettings) async throws -> String {
        let actions = (try? services.customActions?.loadCustomActions()) ?? []
        guard let action = actions.first(where: { $0.id == actionID }) else { throw ShortcutError.unknownAction }
        return try await write(
            .custom(text: text, instruction: action.instruction, output: action.output), source: text, styleID: nil, model: model
        )
    }

    /// The person's styles and actions, for the choices in Shortcuts.
    public func styles() -> [WritingStyle] { (try? services.styles.loadStyles()) ?? [] }
    public func actions() -> [CustomAction] { (try? services.customActions?.loadCustomActions()) ?? [] }

    private func write(_ task: WritingTask, source: String, styleID: UUID?, model choice: ShortcutModel) async throws -> String {
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ShortcutError.noText }
        let preferences = (try? services.settings.preferences()) ?? AppPreferences()
        let model: WritingModel = choice == .apple ? .appleOnDevice : ((try? services.settings.selectedModel()) ?? .default)
        var style: WritingStyle?
        if let styleID {
            guard let found = styles().first(where: { $0.id == styleID }) else { throw ShortcutError.unknownStyle }
            style = found
        }
        let request = WritingRequest(
            task: task,
            style: style,
            model: model,
            quality: preferences.quality,
            outputLanguage: preferences.outputLanguage,
            customInstructions: preferences.customInstructions,
            spellings: preferences.spellingsToKeep
        )
        let apiKey: String
        if model.isLocal {
            apiKey = ""
        } else {
            guard let key = try? services.apiKeys.loadAPIKey(), !key.isEmpty else { throw ShortcutError.noKey }
            apiKey = key
        }
        begin()
        do {
            var draft = ""
            for try await delta in services.writing.stream(request, apiKey: apiKey) {
                draft += delta
            }
            let cleaned = ResultCleaner.clean(draft, source: source)
            guard !cleaned.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw WritingError.noOutput }
            record(task, model: model, changes: TextChanges(from: source, to: cleaned.text).count)
            finish(.done)
            return cleaned.text
        } catch {
            finish(.failed)
            throw error
        }
    }

    // MARK: Dictation

    /// Dictates in the pill and gives back the words.
    public func dictate(model: DictationModel? = nil, language: DictationLanguage? = nil) async throws -> String {
        guard let dictation else { throw DictationError.failed("Dictation isn't available.") }
        return try await dictation.dictateForShortcut(model: model, language: language)
    }

    /// The words of the last dictation, or after a restart the newest transcript kept.
    public func lastTranscript() throws -> String {
        if let text = dictation?.lastTranscript(), !text.isEmpty { return text }
        if let newest = (try? services.dictations?.latestDictation())??.text, !newest.isEmpty { return newest }
        throw ShortcutError.noTranscript
    }

    // MARK: The menu bar icon

    private func begin() {
        running += 1
        markTask?.cancel()
        presenter?.showQuickFixStatus(.working, announcement: nil)
    }

    private func finish(_ status: QuickFixStatus) {
        running -= 1
        guard running == 0 else { return }
        presenter?.showQuickFixStatus(status, announcement: nil)
        markTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.timing.markShownFor)
            guard !Task.isCancelled, self.running == 0 else { return }
            self.presenter?.showQuickFixStatus(.idle, announcement: nil)
        }
    }

    private func record(_ task: WritingTask, model: WritingModel, changes: Int) {
        guard let store = services.actions else { return }
        let isProofread: Bool
        if case .proofread = task { isProofread = true } else { isProofread = false }
        let action = WritingAction(
            date: now(), kind: task.kind, model: model.rawValue, appName: Self.appName,
            changes: isProofread ? changes : nil
        )
        try? store.recordAction(action)
    }
}
