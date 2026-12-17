import Foundation
import OmanCore

/// A dictation into another app that will be tidied: how, and by which model. The pill's tag shows it.
public struct TidyOffer: Equatable, Sendable {
    public var choice: TidyChoice
    /// As said, As written, or the style's name.
    public var label: String
    /// The app's key, as the panel keys its style for an app.
    var appKey: String
    var model: WritingModel
    var style: WritingStyle?
    /// The dictation key writes in this language, as a code such as "en": the tidy writes the words in it.
    var writesIn: String?

    /// The tidy runs: always to write in another language, otherwise unless As said, for more than a few words.
    func tidies(_ text: String) -> Bool {
        writesIn != nil || (choice != .asSaid && DictationCount.words(in: text) >= DictationTidy.fewestWords)
    }
}

/// One language in the pill's list.
public struct LanguageChoice: Identifiable, Equatable, Sendable {
    public var language: DictationLanguage
    /// In the language itself, such as "Română".
    public var name: String
    /// Apple's model needs this language downloaded first, in Settings.
    public var needsDownload: Bool
    public var id: String { language.id }
}

/// The take just put in, kept in memory for a minute so another model can hear it again. Never written to disk.
struct LastTake {
    var sound: SpokenTake
    var model: DictationModel
    var language: DictationLanguage
    /// Exactly what was pasted, the space after it included.
    var pasted: String
    var app: SourceApp?
    var pressedReturn: Bool
    var offer: TidyOffer?
    /// The transcript kept of it, to be replaced by what the other model hears.
    var saved: SavedDictation?
}

/// One line of the tag's list.
public struct TidyOption: Identifiable, Equatable, Sendable {
    public var choice: TidyChoice
    public var title: String
    public var detail: String
    public var id: TidyChoice { choice }
}

/// What the pill shows for a moment after the words went in: tidied, with As said to take the tidy back, or put in
/// as said with the reason.
public struct TidyLine: Equatable, Sendable {
    public var text: String
    /// The words as heard, while As said can still put them in place of the tidy.
    public var heard: String?
    /// Exactly what was pasted, the space after it included.
    var pasted: String
    var app: SourceApp?
    /// Return was pressed after the words, so a message may have gone: As said copies instead.
    var pressedReturn: Bool
}

/// The tidied words, waiting in the pill for Put in or As said.
public struct TidyReview: Equatable, Sendable {
    public var heard: String
    public var tidied: String
    public var label: String

    var changes: TextChanges { TextChanges(from: heard, to: tidied) }
}

enum DictationTidy {
    /// Three words or fewer go in as said: there is little to tidy, and the tidy would cost a second.
    static let fewestWords = 4

    /// The model that tidies, or nil when none can: Apple's where Apple Intelligence is on, otherwise Claude when a
    /// key is saved, unless Settings names one.
    static func model(engine: TidyEngine, appleUnavailable: String?, hasAPIKey: Bool) -> WritingModel? {
        let apple: WritingModel? = appleUnavailable == nil ? .appleOnDevice : nil
        let claude: WritingModel? = hasAPIKey ? .haiku : nil
        switch engine {
        case .automatic: return apple ?? claude
        case .apple: return apple
        case .claude: return claude
        }
    }

    /// Why nothing can tidy, for Settings › Dictation › Tidy, or nil when something can.
    static func unavailableReason(engine: TidyEngine, appleUnavailable: String?, hasAPIKey: Bool) -> String? {
        guard model(engine: engine, appleUnavailable: appleUnavailable, hasAPIKey: hasAPIKey) == nil else { return nil }
        switch engine {
        case .automatic:
            return "Nothing can tidy on this Mac yet: turn on Apple Intelligence, or save a Claude key on the Writing page."
        case .apple:
            return appleUnavailable ?? "Apple's model isn't available."
        case .claude:
            return "Save a Claude key on the Writing page to tidy with Claude."
        }
    }

    /// The choice for an app: the one made in the pill there, or else As said in a terminal and the panel's style
    /// for the app everywhere else.
    static func choice(
        for app: SourceApp?, styles: [WritingStyle], preferences: AppPreferences, store: any StyleStore
    ) -> TidyChoice {
        let key = TemplateMemory.key(for: app)
        if let chosen = preferences.tidyChoices[key] {
            if case .style(let id) = chosen, !styles.contains(where: { $0.id == id }) {
                // A style deleted since falls back to how the panel starts in the app.
            } else {
                return chosen
            }
        }
        if SensitiveApps.isTerminal(bundleID: app?.bundleID) { return .asSaid }
        let styleID = TemplateMemory.preselectedStyleID(for: app, styles: styles, preferences: preferences, store: store)
        return styleID.map(TidyChoice.style) ?? .asWritten
    }

    /// "As written", or "As written, in English" for a key that writes in another language.
    static func label(of choice: TidyChoice, styles: [WritingStyle], writingIn code: String? = nil) -> String {
        let label = switch choice {
        case .asSaid: "As said"
        case .asWritten: "As written"
        case .style(let id): styles.first { $0.id == id }?.displayName ?? "As written"
        }
        guard let code else { return label }
        return "\(label), in \(DictationLanguage(id: code).displayName)"
    }

    /// As said isn't offered while a key writes in another language: the words can't stay as said.
    static func options(styles: [WritingStyle], writing: Bool = false) -> [TidyOption] {
        (writing ? [] : [TidyOption(choice: .asSaid, title: "As said", detail: "Exactly what you said")]) + [
            TidyOption(choice: .asWritten, title: "As written", detail: "Tidied, keeping how you write"),
        ] + styles.map { style in
            TidyOption(
                choice: .style(style.id), title: style.displayName,
                detail: "Tidied the way your \(style.displayName) messages are written"
            )
        }
    }

    /// Kept as said when the tidy rewrote more than half the words of a longer text, as a quick fix is.
    static func changedTooMuch(from heard: String, to tidied: String) -> Bool {
        TextChanges(from: heard, to: tidied).isRewrite
    }
}
