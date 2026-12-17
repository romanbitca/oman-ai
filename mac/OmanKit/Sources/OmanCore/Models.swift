import Foundation

public enum WritingModel: String, CaseIterable, Codable, Sendable, Identifiable {
    case haiku = "claude-haiku-5-5"
    case sonnet = "claude-sonnet-5-5"
    case opus = "claude-opus-5-5"
    case appleOnDevice = "apple-on-device"

    public static let `default`: WritingModel = .haiku

    public var id: String { rawValue }

    public var isLocal: Bool { self == .appleOnDevice }

    public var displayName: String {
        switch self {
        case .haiku: "Haiku 5.5"
        case .sonnet: "Sonnet 5.5"
        case .opus: "Opus 5.5"
        case .appleOnDevice: "Apple on-device"
        }
    }
}

public struct StyleSample: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

public struct WritingStyle: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var note: String
    public var samples: [StyleSample]

    public init(id: UUID = UUID(), name: String, note: String = "", samples: [StyleSample] = []) {
        self.id = id
        self.name = name
        self.note = note
        self.samples = samples
    }
}

/// One of the person's own actions: a name and an instruction, written once in Settings and run on a selection
/// from the panel or from a shortcut. It is a saved version of what is typed into the panel's Describe your change.
public struct CustomAction: Identifiable, Equatable, Sendable {
    /// What becomes of an action's result.
    public enum Output: String, Codable, CaseIterable, Sendable, Identifiable {
        /// Replace or Insert can put it in the app, as with Rewrite.
        case paste
        /// It is only shown in the panel, to read and copy, as Explain's answer is.
        case read

        public var id: String { rawValue }
    }

    public let id: UUID
    public var name: String
    public var instruction: String
    public var output: Output

    public init(id: UUID = UUID(), name: String, instruction: String = "", output: Output = .paste) {
        self.id = id
        self.name = name
        self.instruction = instruction
        self.output = output
    }
}

public struct SourceApp: Equatable, Sendable {
    public let name: String
    public let bundleID: String?
    public let processID: Int32

    public init(name: String, bundleID: String?, processID: Int32) {
        self.name = name
        self.bundleID = bundleID
        self.processID = processID
    }
}

public struct SelectionCapture: Equatable, Sendable {
    /// Nil when OmanAI itself was frontmost, so there is no other app to write into.
    public let app: SourceApp?
    /// Nil when nothing was selected or the app did not expose the selection.
    public let text: String?

    public init(app: SourceApp?, text: String?) {
        self.app = app
        self.text = text
    }
}

public enum InsertOutcome: Equatable, Sendable {
    case inserted
    case selectionChanged
    /// The cursor is somewhere else than when the panel opened. Nothing was pasted; asking again pastes there.
    case focusMoved
    case sourceUnavailable
    case permissionMissing
}

/// Whether what has the cursor in the app in front can take text, as far as Accessibility tells.
public enum TextFocus: Equatable, Sendable {
    /// A text field, a text area or an editable page has the cursor.
    case takesText
    /// The app says what has the cursor, and it is something that takes no text, such as the desktop, a list or a
    /// web page with no field. OmanAI itself in front counts too.
    case cannotTakeText
    /// The app doesn't say, as Electron apps don't, or it is an app OmanAI pastes into without asking. A password
    /// field counts here too, so that words waiting in the pill never go into one.
    case unknown
}

/// A field OmanAI pasted dictated words into, read again while it watches for fixes.
public struct WatchedField: Equatable, Sendable {
    public var text: String
    /// The field still has the cursor and its app is in front.
    public var hasFocus: Bool

    public init(text: String, hasFocus: Bool) {
        self.text = text
        self.hasFocus = hasFocus
    }
}

/// How a quick fix is going, as the menu bar icon shows it.
public enum QuickFixStatus: Equatable, Sendable {
    case idle
    /// Reading the selection, proofreading it and putting it back.
    case working
    /// The corrections went in, or there was nothing to correct.
    case done
    /// Nothing was pasted. The panel says why.
    case failed
    /// Nothing was selected, so there was nothing to fix.
    case nothingSelected
}

public struct ScreenshotAttachment: Equatable, Sendable {
    public let jpegData: Data
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(jpegData: Data, pixelWidth: Int, pixelHeight: Int) {
        self.jpegData = jpegData
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

public struct WritingContext: Equatable, Sendable {
    public var pastedText: String
    public var screenshot: ScreenshotAttachment?

    public init(pastedText: String = "", screenshot: ScreenshotAttachment? = nil) {
        self.pastedText = pastedText
        self.screenshot = screenshot
    }
}

public enum WritingTask: Equatable, Sendable {
    case proofread(text: String)
    case rewrite(text: String, instruction: String?)
    case compose(request: String, selectedText: String?)
    /// Tells the person how a reader will understand their text. The answer is for them alone, never pasted.
    case explain(text: String)
    /// One of the person's own actions, carried out on the text. With `.paste` it is sent as the rewrite that typing
    /// its instruction into the panel sends. With `.read` the answer is for the person alone, as Explain's is.
    case custom(text: String, instruction: String, output: CustomAction.Output)
    /// Dictated words made into written text, keeping the person's wording: Tidy what I say.
    /// `writingIn` is a language the person chose for a dictation key, such as "English": the tidied words are
    /// written in it. Nil keeps the language that was said.
    case tidy(text: String, writingIn: String? = nil)
}

public struct Refinement: Equatable, Sendable {
    public var currentDraft: String
    public var adjustment: String

    public init(currentDraft: String, adjustment: String) {
        self.currentDraft = currentDraft
        self.adjustment = adjustment
    }
}

public enum AppearanceMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case system, light, dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "Match system"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// How the panel shows what a proofread changed in the person's text.
public enum ProofreadChanges: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Changed words are marked as soon as the result appears. The count of changes shows the words they replaced.
    case atOnce
    /// The result is plain until Show changes is clicked. Then the old words are struck through beside the new ones.
    case whenAsked

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .atOnce: "At once"
        case .whenAsked: "When I ask"
        }
    }
}

public enum WritingQuality: String, Codable, CaseIterable, Sendable, Identifiable {
    case fast, balanced, best

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fast: "Fast"
        case .balanced: "Balanced"
        case .best: "Best"
        }
    }

    public var detail: String {
        switch self {
        case .fast: "Replies quickest. Right for everyday messages."
        case .balanced: "Takes a little more care over wording."
        case .best: "Thinks hardest. Slower, and costs a little more."
        }
    }

    public var effort: String {
        switch self {
        case .fast: "low"
        case .balanced: "medium"
        case .best: "high"
        }
    }
}

public struct WritingRequest: Equatable, Sendable {
    public var task: WritingTask
    public var style: WritingStyle?
    public var context: WritingContext
    public var refinement: Refinement?
    public var model: WritingModel
    public var quality: WritingQuality
    public var outputLanguage: String?
    public var customInstructions: String?
    /// The person's own words, spelled their way, which the answer must never correct.
    public var spellings: [String]

    public init(
        task: WritingTask,
        style: WritingStyle? = nil,
        context: WritingContext = WritingContext(),
        refinement: Refinement? = nil,
        model: WritingModel = .default,
        quality: WritingQuality = .fast,
        outputLanguage: String? = nil,
        customInstructions: String? = nil,
        spellings: [String] = []
    ) {
        self.task = task
        self.style = style
        self.context = context
        self.refinement = refinement
        self.model = model
        self.quality = quality
        self.outputLanguage = outputLanguage
        self.customInstructions = customInstructions
        self.spellings = spellings
    }
}

public struct KeyCombo: Codable, Hashable, Sendable {
    public static let command: UInt = 1 << 20
    public static let option: UInt = 1 << 19
    public static let control: UInt = 1 << 18
    public static let shift: UInt = 1 << 17

    public let keyCode: UInt16
    public let modifiers: UInt

    public init(keyCode: UInt16, modifiers: UInt) {
        self.keyCode = keyCode
        self.modifiers = modifiers & (Self.command | Self.option | Self.control | Self.shift)
    }

    /// Without one of these the combination would swallow ordinary typing, unless it is a function key.
    public var isUsable: Bool {
        modifiers & (Self.command | Self.option | Self.control) != 0 || Self.functionKeyCodes.contains(keyCode)
    }

    /// ⌘C and ⌘V are the keys OmanAI itself presses to read and replace a selection.
    /// As a shortcut, either one would be set off by OmanAI's own key presses.
    public var isCopyOrPaste: Bool {
        modifiers == Self.command && (keyCode == 8 || keyCode == 9)
    }

    public var displayString: String {
        var text = ""
        if modifiers & Self.control != 0 { text += "⌃" }
        if modifiers & Self.option != 0 { text += "⌥" }
        if modifiers & Self.shift != 0 { text += "⇧" }
        if modifiers & Self.command != 0 { text += "⌘" }
        return text + (Self.keyLabels[keyCode] ?? "Key \(keyCode)")
    }

    private static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    private static let keyLabels: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q",
        13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
        24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I",
        35: "P", 36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N",
        46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋", 76: "⌅", 117: "⌦",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
        109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17",
        79: "F18", 80: "F19", 90: "F20", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
}

public enum ShortcutAction: Hashable, Sendable {
    case openPanel, proofread, rewrite, explain, compose
    case style(UUID)
    /// One of the person's own actions, run on the selection.
    case custom(UUID)
    case acceptResult, copyResult, tryAgain, toggleOriginal
    /// Held down while the person speaks. Letting go puts the words in.
    case dictateHold
    /// Pressed once to start listening and again to put the words in, for a longer dictation.
    case dictateLong
    /// Escape, taken only while a dictation runs. It is never saved, so it is in no list below.
    case cancelDictation
    /// Held over selected text while the person says what to change, or tapped to start and again to finish.
    /// With nothing selected, what is said is written at the cursor.
    case sayChange
    /// One of the extra dictation keys, each with its own language and model. Held, it dictates until let go;
    /// tapped, it starts a long dictation.
    case dictateWith(UUID)

    public static let globalActions: [ShortcutAction] = [.openPanel, .proofread, .rewrite, .explain, .compose]
    public static let panelActions: [ShortcutAction] = [.acceptResult, .copyResult, .tryAgain, .toggleOriginal]
    /// Set under Dictation in Settings rather than with the other shortcuts.
    public static let dictationActions: [ShortcutAction] = [.dictateHold, .dictateLong]
    /// Listed after the dictation rows, in the Shortcuts tab.
    public static let changeActions: [ShortcutAction] = [.sayChange]

    public var isGlobal: Bool {
        switch self {
        case .openPanel, .proofread, .rewrite, .explain, .compose, .style, .custom: true
        case .dictateHold, .dictateLong, .cancelDictation, .sayChange, .dictateWith: true
        case .acceptResult, .copyResult, .tryAgain, .toggleOriginal: false
        }
    }

    public var isDictation: Bool {
        switch self {
        case .dictateHold, .dictateLong, .cancelDictation, .dictateWith: true
        default: false
        }
    }

    public var storageKey: String {
        switch self {
        case .openPanel: "openPanel"
        case .proofread: "proofread"
        case .rewrite: "rewrite"
        case .explain: "explain"
        case .compose: "compose"
        case .style(let id): "style:\(id.uuidString)"
        case .custom(let id): "custom:\(id.uuidString)"
        case .acceptResult: "acceptResult"
        case .copyResult: "copyResult"
        case .tryAgain: "tryAgain"
        case .toggleOriginal: "toggleOriginal"
        case .dictateHold: "dictateHold"
        case .dictateLong: "dictateLong"
        case .cancelDictation: "cancelDictation"
        case .sayChange: "sayChange"
        case .dictateWith(let id): "dictateWith:\(id.uuidString)"
        }
    }

    public init?(storageKey: String) {
        for (prefix, make) in [
            ("style:", ShortcutAction.style), ("custom:", ShortcutAction.custom), ("dictateWith:", ShortcutAction.dictateWith),
        ]
        where storageKey.hasPrefix(prefix) {
            guard let id = UUID(uuidString: String(storageKey.dropFirst(prefix.count))) else { return nil }
            self = make(id)
            return
        }
        let saved = Self.globalActions + Self.panelActions + Self.dictationActions + Self.changeActions
        guard let match = saved.first(where: { $0.storageKey == storageKey }) else {
            return nil
        }
        self = match
    }
}

/// Where OmanAI's window puts its pages: in a sidebar, or as tabs in the toolbar.
public enum HomeLayout: String, Codable, CaseIterable, Sendable, Identifiable {
    case sidebar, tabs

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sidebar: "Sidebar"
        case .tabs: "Tabs"
        }
    }
}

public struct AppPreferences: Codable, Equatable, Sendable {
    public var appearance: AppearanceMode = .system
    public var quality: WritingQuality = .fast
    public var outputLanguage = ""
    public var customInstructions = ""
    public var defaultStyleID: UUID?
    public var remembersStylePerApp = true
    public var includesScreenByDefault = false
    public var keepsPanelOpen = false
    public var proofreadChanges: ProofreadChanges = .atOnce
    /// Proofread's global shortcut puts the corrected text straight back over the selection, without the panel.
    public var proofreadQuickFix = false
    public var dictationModel: DictationModel = .default
    /// A chip in the pill shows the model listening, and switches to another one already downloaded. It only shows
    /// when more than one model is ready.
    public var showsModelSwitch = true
    /// The language chosen for each model, keyed by the model's identifier. The lists differ from model to model,
    /// so each keeps its own choice. A model without one listens for its default language.
    public var dictationLanguages: [String: DictationLanguage] = [:]
    public var dictationPillPosition: DictationPillPosition = .menuBar
    public var dictationPillStyle: DictationPillStyle = .card
    public var dictationHistory: DictationHistory = .all
    /// How many transcripts OmanAI's window shows at first, newest first, and how many more each Show More adds.
    public var homeTranscripts = AppPreferences.homeTranscriptChoices[0]
    public var homeLayout = HomeLayout.sidebar
    /// What happens when OmanAI notices a call.
    public var meetingCallStart = MeetingCallStart.ask
    /// The corner where the window that offers to record shows.
    public var meetingCardCorner = MeetingCardCorner.bottomRight
    /// How soon a call's recording stops once the call ends.
    public var meetingAutoStop = MeetingAutoStop.after10Seconds
    /// What the meeting item in the menu bar says about the next call, or Off for no item.
    public var meetingMenuBar = MeetingMenuBarDisplay.titleAndTime
    /// How the menu bar shows that a meeting is being recorded.
    public var meetingRecordingLook = MeetingRecordingLook.dotAndTime
    /// The Google calendars that name meetings and list the calls coming up. None chosen reads the account's own.
    public var meetingCalendars: [String] = []
    /// Whether a meeting's words are written during the call too, or only once it ends.
    public var meetingText = MeetingTextTiming.afterCall
    /// The Claude model that answers questions about a meeting.
    public var meetingChatModel = MeetingChat.defaultModel
    /// Which meetings are written as Markdown files into `meetingExportFolder`.
    public var meetingExport = MeetingExportScope.off
    /// The export folder's path on this Mac.
    public var meetingExportFolder: String?
    /// With Chosen Folders, the meeting folders that are written.
    public var meetingExportFolders: [UUID] = []
    /// Claude Code may read the meetings through OmanAI's MCP helper.
    public var meetingClaudeAccess = false
    /// A meeting in no folder shows the folder its earlier meetings suggest, to file it with one click.
    public var meetingSuggestsFolders = true
    /// How often pictures of the call's window are taken during a meeting.
    public var meetingPictures = MeetingPictureTiming.whenChanged
    /// How long those pictures are kept on this Mac; their text stays.
    public var meetingPictureKeeping = MeetingPictureKeeping.month
    /// Control, Option or Command keys on their own, one or several held together: the chord held down to dictate
    /// and the chord tapped for a long dictation. Each works beside that action's ordinary shortcut.
    public var dictationHoldKey: ModifierChord?
    public var dictationLongKey: ModifierChord?
    /// Keys held on their own to say a change, or tapped to start and again to finish.
    public var sayChangeKey: ModifierChord?
    /// A spoken change waits in the pill for Replace. Off, it goes straight in, as a quick fix does.
    public var showsChangeBeforeApplying = true
    /// With text selected, holding Hold to dictate says a change to it instead of dictating over it.
    public var holdToDictateSaysChange = false
    /// Each dictation into another app is tidied before it goes in, as a proofread made for speech.
    public var tidiesDictation = true
    public var tidyEngine: TidyEngine = .automatic
    /// The tidied words wait in the pill for Put in, beside the words as said.
    public var showsTidyBeforeInsert = false
    /// The tidy chosen in the pill for each app, keyed as the panel keys its style for an app.
    public var tidyChoices: [String: TidyChoice] = [:]
    /// Up to four more keys to dictate with, each in its own language and model.
    public var dictationKeys: [DictationKey] = []
    /// Automatic listens only for the person's own languages, where the model can be told.
    public var automaticListensForYourLanguages = true
    /// The microphone's identifier, or nil for the one chosen in System Settings.
    public var dictationMicrophone: String?
    public var playsDictationSounds = false
    public var mutesAudioWhileDictating = false
    public var dictationSubmit: DictationSubmit = .off
    public var addsSpaceAfterDictation = false
    /// Names and other words the person says often, spelled their way.
    public var dictationWords: [String] = []
    /// What models wrote for the words, and which were learned from fixes, by the word.
    public var dictationWordNotes: [String: DictationWordNote] = [:]
    public var learnsFromFixes: FixLearning = .askFirst
    /// Proofread, Rewrite, Tidy and the person's actions keep their words spelled their way.
    public var writingKeepsYourWords = true
    public var removesFillerWords = true
    public var modelUnloadDelay: ModelUnloadDelay = .fiveMinutes
    /// Global shortcuts start empty so OmanAI never takes a combination another app is using.
    public var shortcuts: [String: KeyCombo] = [
        ShortcutAction.acceptResult.storageKey: KeyCombo(keyCode: 36, modifiers: KeyCombo.command),
        ShortcutAction.copyResult.storageKey: KeyCombo(keyCode: 8, modifiers: KeyCombo.command | KeyCombo.shift),
        ShortcutAction.tryAgain.storageKey: KeyCombo(keyCode: 15, modifiers: KeyCombo.command),
        ShortcutAction.toggleOriginal.storageKey: KeyCombo(keyCode: 31, modifiers: KeyCombo.command),
    ]

    /// The choices for `homeTranscripts`. There is no "all": drawing hundreds of rows at once made the window lag.
    public static let homeTranscriptChoices = [5, 10, 20, 50]

    public init() {}

    // Missing keys keep their defaults, so settings saved by an older version still load.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppPreferences()
        appearance = (try? values.decodeIfPresent(AppearanceMode.self, forKey: .appearance)) ?? defaults.appearance
        quality = (try? values.decodeIfPresent(WritingQuality.self, forKey: .quality)) ?? defaults.quality
        outputLanguage = (try? values.decodeIfPresent(String.self, forKey: .outputLanguage)) ?? defaults.outputLanguage
        customInstructions =
            (try? values.decodeIfPresent(String.self, forKey: .customInstructions)) ?? defaults.customInstructions
        defaultStyleID = try? values.decodeIfPresent(UUID.self, forKey: .defaultStyleID)
        remembersStylePerApp =
            (try? values.decodeIfPresent(Bool.self, forKey: .remembersStylePerApp)) ?? defaults.remembersStylePerApp
        includesScreenByDefault =
            (try? values.decodeIfPresent(Bool.self, forKey: .includesScreenByDefault)) ?? defaults.includesScreenByDefault
        keepsPanelOpen = (try? values.decodeIfPresent(Bool.self, forKey: .keepsPanelOpen)) ?? defaults.keepsPanelOpen
        proofreadChanges =
            (try? values.decodeIfPresent(ProofreadChanges.self, forKey: .proofreadChanges)) ?? defaults.proofreadChanges
        proofreadQuickFix =
            (try? values.decodeIfPresent(Bool.self, forKey: .proofreadQuickFix)) ?? defaults.proofreadQuickFix
        dictationModel =
            (try? values.decodeIfPresent(DictationModel.self, forKey: .dictationModel)) ?? defaults.dictationModel
        showsModelSwitch =
            (try? values.decodeIfPresent(Bool.self, forKey: .showsModelSwitch)) ?? defaults.showsModelSwitch
        dictationLanguages =
            (try? values.decodeIfPresent([String: DictationLanguage].self, forKey: .dictationLanguages))
            ?? defaults.dictationLanguages
        dictationPillPosition =
            (try? values.decodeIfPresent(DictationPillPosition.self, forKey: .dictationPillPosition))
            ?? defaults.dictationPillPosition
        dictationPillStyle =
            (try? values.decodeIfPresent(DictationPillStyle.self, forKey: .dictationPillStyle))
            ?? defaults.dictationPillStyle
        dictationHistory =
            (try? values.decodeIfPresent(DictationHistory.self, forKey: .dictationHistory)) ?? defaults.dictationHistory
        homeTranscripts = (try? values.decodeIfPresent(Int.self, forKey: .homeTranscripts))
            .flatMap { Self.homeTranscriptChoices.contains($0) ? $0 : nil } ?? defaults.homeTranscripts
        homeLayout = (try? values.decodeIfPresent(HomeLayout.self, forKey: .homeLayout)) ?? defaults.homeLayout
        meetingCallStart =
            (try? values.decodeIfPresent(MeetingCallStart.self, forKey: .meetingCallStart)) ?? defaults.meetingCallStart
        meetingCardCorner =
            (try? values.decodeIfPresent(MeetingCardCorner.self, forKey: .meetingCardCorner)) ?? defaults.meetingCardCorner
        meetingAutoStop =
            (try? values.decodeIfPresent(MeetingAutoStop.self, forKey: .meetingAutoStop)) ?? defaults.meetingAutoStop
        meetingMenuBar =
            (try? values.decodeIfPresent(MeetingMenuBarDisplay.self, forKey: .meetingMenuBar)) ?? defaults.meetingMenuBar
        meetingRecordingLook = (try? values.decodeIfPresent(MeetingRecordingLook.self, forKey: .meetingRecordingLook))
            ?? defaults.meetingRecordingLook
        meetingCalendars =
            (try? values.decodeIfPresent([String].self, forKey: .meetingCalendars)) ?? defaults.meetingCalendars
        meetingText = (try? values.decodeIfPresent(MeetingTextTiming.self, forKey: .meetingText)) ?? defaults.meetingText
        meetingChatModel = (try? values.decodeIfPresent(WritingModel.self, forKey: .meetingChatModel))
            .flatMap { MeetingChat.models.contains($0) ? $0 : nil } ?? defaults.meetingChatModel
        meetingExport =
            (try? values.decodeIfPresent(MeetingExportScope.self, forKey: .meetingExport)) ?? defaults.meetingExport
        meetingExportFolder = try? values.decodeIfPresent(String.self, forKey: .meetingExportFolder)
        meetingExportFolders =
            (try? values.decodeIfPresent([UUID].self, forKey: .meetingExportFolders)) ?? defaults.meetingExportFolders
        meetingClaudeAccess =
            (try? values.decodeIfPresent(Bool.self, forKey: .meetingClaudeAccess)) ?? defaults.meetingClaudeAccess
        meetingSuggestsFolders =
            (try? values.decodeIfPresent(Bool.self, forKey: .meetingSuggestsFolders)) ?? defaults.meetingSuggestsFolders
        meetingPictures =
            (try? values.decodeIfPresent(MeetingPictureTiming.self, forKey: .meetingPictures)) ?? defaults.meetingPictures
        meetingPictureKeeping = (try? values.decodeIfPresent(MeetingPictureKeeping.self, forKey: .meetingPictureKeeping))
            ?? defaults.meetingPictureKeeping
        dictationHoldKey = try? values.decodeIfPresent(ModifierChord.self, forKey: .dictationHoldKey)
        dictationLongKey = try? values.decodeIfPresent(ModifierChord.self, forKey: .dictationLongKey)
        sayChangeKey = try? values.decodeIfPresent(ModifierChord.self, forKey: .sayChangeKey)
        showsChangeBeforeApplying =
            (try? values.decodeIfPresent(Bool.self, forKey: .showsChangeBeforeApplying)) ?? defaults.showsChangeBeforeApplying
        holdToDictateSaysChange =
            (try? values.decodeIfPresent(Bool.self, forKey: .holdToDictateSaysChange)) ?? defaults.holdToDictateSaysChange
        tidiesDictation = (try? values.decodeIfPresent(Bool.self, forKey: .tidiesDictation)) ?? defaults.tidiesDictation
        tidyEngine = (try? values.decodeIfPresent(TidyEngine.self, forKey: .tidyEngine)) ?? defaults.tidyEngine
        showsTidyBeforeInsert =
            (try? values.decodeIfPresent(Bool.self, forKey: .showsTidyBeforeInsert)) ?? defaults.showsTidyBeforeInsert
        tidyChoices = (try? values.decodeIfPresent([String: TidyChoice].self, forKey: .tidyChoices)) ?? defaults.tidyChoices
        dictationKeys = (try? values.decodeIfPresent([DictationKey].self, forKey: .dictationKeys)) ?? defaults.dictationKeys
        automaticListensForYourLanguages =
            (try? values.decodeIfPresent(Bool.self, forKey: .automaticListensForYourLanguages))
            ?? defaults.automaticListensForYourLanguages
        dictationMicrophone = try? values.decodeIfPresent(String.self, forKey: .dictationMicrophone)
        playsDictationSounds =
            (try? values.decodeIfPresent(Bool.self, forKey: .playsDictationSounds)) ?? defaults.playsDictationSounds
        mutesAudioWhileDictating =
            (try? values.decodeIfPresent(Bool.self, forKey: .mutesAudioWhileDictating)) ?? defaults.mutesAudioWhileDictating
        dictationSubmit = (try? values.decodeIfPresent(DictationSubmit.self, forKey: .dictationSubmit)) ?? defaults.dictationSubmit
        addsSpaceAfterDictation =
            (try? values.decodeIfPresent(Bool.self, forKey: .addsSpaceAfterDictation)) ?? defaults.addsSpaceAfterDictation
        dictationWords = (try? values.decodeIfPresent([String].self, forKey: .dictationWords)) ?? defaults.dictationWords
        dictationWordNotes = (try? values.decodeIfPresent([String: DictationWordNote].self, forKey: .dictationWordNotes))
            ?? defaults.dictationWordNotes
        learnsFromFixes = (try? values.decodeIfPresent(FixLearning.self, forKey: .learnsFromFixes)) ?? defaults.learnsFromFixes
        writingKeepsYourWords =
            (try? values.decodeIfPresent(Bool.self, forKey: .writingKeepsYourWords)) ?? defaults.writingKeepsYourWords
        removesFillerWords =
            (try? values.decodeIfPresent(Bool.self, forKey: .removesFillerWords)) ?? defaults.removesFillerWords
        modelUnloadDelay =
            (try? values.decodeIfPresent(ModelUnloadDelay.self, forKey: .modelUnloadDelay)) ?? defaults.modelUnloadDelay
        shortcuts = (try? values.decodeIfPresent([String: KeyCombo].self, forKey: .shortcuts)) ?? defaults.shortcuts
    }

    /// Option or Command keys that dictate on their own, to be watched.
    public var dictationChords: Set<ModifierChord> {
        Set(([dictationHoldKey, dictationLongKey, sayChangeKey] + dictationKeys.map(\.chord)).compactMap { $0 })
    }

    public func dictationLanguage(for model: DictationModel) -> DictationLanguage? {
        dictationLanguages[model.rawValue]
    }

    public mutating func setDictationLanguage(_ language: DictationLanguage?, for model: DictationModel) {
        dictationLanguages[model.rawValue] = language
    }

    public func combo(for action: ShortcutAction) -> KeyCombo? {
        shortcuts[action.storageKey]
    }

    public mutating func setCombo(_ combo: KeyCombo?, for action: ShortcutAction) {
        shortcuts[action.storageKey] = combo
    }

    public var globalShortcuts: [ShortcutAction: KeyCombo] {
        var result: [ShortcutAction: KeyCombo] = [:]
        for (key, combo) in shortcuts {
            if let action = ShortcutAction(storageKey: key), action.isGlobal, !combo.isCopyOrPaste {
                result[action] = combo
            }
        }
        return result
    }
}

public enum WritingError: Error, Equatable, Sendable {
    case missingAPIKey
    /// A key is saved, but macOS did not hand it over.
    case unreadableAPIKey
    case invalidAPIKey
    case accessDenied(String)
    case billing
    case modelUnavailable
    case rateLimited(retryAfterSeconds: Int?)
    case overloaded
    case requestTooLarge
    case refused
    case truncated
    case noOutput
    case network(String)
    case server(status: Int, message: String)
    case localModel(String)
}

extension WritingError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "Add your Anthropic API key in Settings."
        case .unreadableAPIKey:
            "macOS didn't let OmanAI read your saved API key. Allow it when macOS asks, or save the key again in Settings."
        case .invalidAPIKey:
            "Anthropic rejected this API key. Check it in Settings."
        case .accessDenied(let message):
            "This API key isn't allowed to do that. \(message)"
        case .billing:
            "Your Anthropic account is out of credit."
        case .modelUnavailable:
            "This model isn't available for your API key. Choose another in Settings."
        case .rateLimited(let seconds):
            seconds.map { "Rate limit reached. Try again in \($0) seconds." }
                ?? "Rate limit reached. Try again shortly."
        case .overloaded:
            "Claude is overloaded right now. Try again in a moment."
        case .requestTooLarge:
            "This request is too large. Remove some context or style samples."
        case .refused:
            "Claude declined to work on this text."
        case .truncated:
            "The response was cut off before it finished."
        case .noOutput:
            "Claude returned no text. Try again."
        case .network(let message):
            "Couldn't reach Anthropic. \(message)"
        case .server(let status, let message):
            "Anthropic returned an error (\(status)). \(message)"
        case .localModel(let message):
            message
        }
    }
}
