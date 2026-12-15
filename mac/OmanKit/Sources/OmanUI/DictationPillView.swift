import OmanCore
import SwiftUI

/// The app's wave, the stroke of its menu bar icon, with its height following the voice.
public struct DictationWave: Shape {
    /// Near 0 the line is almost flat. At 1 it is the icon's own wave.
    public var amplitude: CGFloat

    public init(amplitude: CGFloat) {
        self.amplitude = amplitude
    }

    public var animatableData: CGFloat {
        get { amplitude }
        set { amplitude = newValue }
    }

    public func path(in rect: CGRect) -> Path {
        Path(Self.cgPath(in: rect, amplitude: amplitude))
    }

    /// The stroke from MenuBarIcon.svg, drawn on an 18-point square with y growing downwards, centred in `rect`.
    nonisolated public static func cgPath(in rect: CGRect, amplitude: CGFloat) -> CGPath {
        let scale = min(rect.width, rect.height) / 18
        let originX = rect.midX - 9 * scale
        let originY = rect.midY - 9 * scale
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: originX + x * scale, y: originY + (9 + (y - 9) * amplitude) * scale)
        }
        let path = CGMutablePath()
        path.move(to: point(2.2, 11.4))
        path.addCurve(to: point(9, 9), control1: point(4.4, 2.4), control2: point(7, 3.2))
        path.addCurve(to: point(15.8, 6.6), control1: point(11, 14.8), control2: point(13.6, 15.6))
        return path
    }

    /// How tall the wave is for a microphone level, so even silence shows a little movement.
    nonisolated public static func amplitude(forLevel level: Float) -> CGFloat {
        0.18 + 0.82 * CGFloat(min(max(level, 0), 1))
    }
}

/// Whether the pill shows, set by the window that holds it so the pill can fade before the window goes.
@MainActor
@Observable
public final class DictationPillState {
    public var isShown = false
    public var position: DictationPillPosition = .menuBar

    public init() {}
}

public enum DictationPillMetrics {
    public static let width: CGFloat = PanelMetrics.width
    public static let sideMargin: CGFloat = 24
    static let maxHeight: CGFloat = 262
    /// The window keeps one size; the pill sits at its top or bottom edge.
    public static let windowSize = CGSize(width: width + sideMargin * 2, height: PanelMetrics.menuBarGap + maxHeight)
    /// Where the window sits above the Dock when the pill is at the bottom of the screen. With `bottomRoom` inside
    /// the window, the pill is 18 points above the Dock.
    public static let bottomGap: CGFloat = 6
    /// Below the pill inside its window, so the rim of the glass isn't cut off by the window's edge.
    static let bottomRoom: CGFloat = 12
    /// The most words kept on show. Earlier ones scroll out of view anyway, past ten lines.
    static let visibleWords = 400
    /// The words grow from one line to ten, then scroll to keep the newest in view.
    static let wordsMaxHeight: CGFloat = 10 * 18.5
    static let control: CGFloat = 34
    static let gap: CGFloat = 8
    /// The faintest red, so Cancel reads as Cancel without shouting.
    static let cancelTint = Color(red: 1, green: 0.3, blue: 0.3).opacity(0.13)
    static let cancelGlyph = Color(red: 1, green: 0.74, blue: 0.74)
}

public struct DictationPillView: View {
    let controller: DictationController
    private let state: DictationPillState
    /// Say a change, which shows in the same pill.
    let change: SpokenChangeController?
    @Environment(\.floatingBackdrop) var backdrop
    /// The model chip was clicked: the list of models shows where the words are, until one is chosen.
    @State private var choosingModel = false
    /// The tidy tag was clicked: the ways to tidy show where the words are, until one is chosen.
    @State var choosingTidy = false
    /// The count of changes was clicked: the words the change replaced show struck through.
    @State var showsOldWords = false
    @Environment(\.accessibilityDifferentiateWithoutColor) var differentiateWithoutColor

    public init(controller: DictationController, state: DictationPillState, change: SpokenChangeController? = nil) {
        self.controller = controller
        self.state = state
        self.change = change
    }

    /// `choosingModel` starts with the list of models open, for drawing the pill that way.
    init(
        controller: DictationController, state: DictationPillState, change: SpokenChangeController? = nil,
        choosingModel: Bool = false, showsOldWords: Bool = false
    ) {
        self.controller = controller
        self.state = state
        self.change = change
        _choosingModel = State(initialValue: choosingModel)
        _showsOldWords = State(initialValue: showsOldWords)
    }

    private var atTop: Bool { state.position == .menuBar }

    public var body: some View {
        VStack(spacing: 0) {
            if !atTop { Spacer(minLength: 0) }
            if state.isShown {
                pill.transition(.opacity.combined(with: .offset(y: atTop ? -6 : 6)))
            }
            if atTop { Spacer(minLength: 0) }
        }
        .padding(.top, atTop ? PanelMetrics.menuBarGap : 0)
        .padding(.bottom, atTop ? 0 : DictationPillMetrics.bottomRoom)
        .padding(.horizontal, DictationPillMetrics.sideMargin)
        .frame(width: DictationPillMetrics.windowSize.width, height: DictationPillMetrics.windowSize.height)
        .animation(.easeOut(duration: 0.16), value: state.isShown)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var pill: some View {
        Group {
            if let change, showsChange {
                changePill(change)
            } else if let line = controller.tidyLine, controller.phase == .idle {
                tidyLineRow(line)
            } else if let review = controller.tidyReview, controller.phase == .reviewing {
                tidyReviewCard(review)
            } else {
                switch controller.pillStyle {
                case .card: card
                case .floating: floating
                }
            }
        }
        .frame(width: DictationPillMetrics.width)
        .animation(.easeOut(duration: 0.16), value: change?.phase)
        .animation(.easeOut(duration: 0.16), value: controller.phase)
        .animation(.easeOut(duration: 0.16), value: controller.notice)
        .animation(.easeOut(duration: 0.16), value: choosingModel)
        .animation(.easeOut(duration: 0.16), value: choosingTidy)
        .animation(.easeOut(duration: 0.16), value: controller.tidyLine)
        .onChange(of: controller.offersModelSwitch) { _, offers in
            if !offers { choosingModel = false }
        }
        .onChange(of: controller.offersTidyChoice) { _, offers in
            if !offers { choosingTidy = false }
        }
        .onChange(of: choosingModel) { _, choosing in
            if choosing { choosingTidy = false }
        }
        .onChange(of: choosingTidy) { _, choosing in
            if choosing { choosingModel = false }
        }
    }

    private var showsModelChip: Bool { controller.offersModelSwitch && !showsWaiting }
    /// A spoken change is being written, waits for review, or failed. The dictation for it is over.
    private var showsChange: Bool { change?.isShowing == true && !controller.isActive }
    /// The dictation listens for what to change.
    var listensForChange: Bool { controller.purpose == .change && controller.isActive }
    private var showsModelList: Bool { choosingModel && controller.offersModelSwitch }
    private var showsTidyList: Bool { choosingTidy && controller.offersTidyChoice }

    // MARK: Card: the wave, the seconds and Done on top, the words below in a glass card

    private var card: some View {
        VStack(spacing: DictationPillMetrics.gap) {
            HStack(spacing: DictationPillMetrics.gap) {
                waveCircle
                if showsWaiting {
                    waitingMessage
                        .padding(.horizontal, 10)
                        .frame(height: DictationPillMetrics.control)
                        .liquidGlass(in: Capsule())
                        .transition(.opacity)
                } else if showsSeconds {
                    seconds
                        .padding(.horizontal, 12)
                        .frame(height: DictationPillMetrics.control)
                        .liquidGlass(in: Capsule())
                        .transition(.opacity)
                }
                if showsModelChip {
                    modelChip.transition(.opacity)
                }
                if listensForChange, let change, let target = change.target {
                    targetChip(target).transition(.opacity)
                }
                Spacer(minLength: 0)
                buttons
            }
            Group {
                if showsModelList {
                    modelList
                } else if showsTidyList {
                    tidyList
                } else if showsTidyTag {
                    VStack(alignment: .leading, spacing: 0) {
                        tidyTag
                            .padding(.leading, 14)
                            .padding(.top, 9)
                        wordsArea(alignment: .leading, padding: EdgeInsets(top: 4, leading: 14, bottom: 10, trailing: 14))
                    }
                } else {
                    wordsArea(alignment: .leading, padding: EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                }
            }
            .frame(width: DictationPillMetrics.width)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), reading: true)
        }
    }

    private var waveCircle: some View {
        leadingSymbol
            .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
            .pillCircle(interactive: false)
    }

    // MARK: Floating: the words on a soft blur with no box, the wave, the seconds and Done below

    private var floating: some View {
        VStack(spacing: 6) {
            if showsModelList || showsTidyList {
                Group {
                    if showsModelList { modelList } else { tidyList }
                }
                .frame(width: DictationPillMetrics.width)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), reading: true)
            } else {
                if showsTidyTag {
                    tidyTag
                }
                floatingWords
            }
            HStack(spacing: DictationPillMetrics.gap) {
                HStack(spacing: 8) {
                    leadingSymbol
                    if showsWaiting {
                        waitingMessage
                    } else if showsSeconds {
                        seconds
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: DictationPillMetrics.control)
                .liquidGlass(in: Capsule())
                if showsModelChip {
                    modelChip
                }
                if listensForChange, let change, let target = change.target {
                    targetChip(target)
                }
                buttons
            }
        }
    }

    private var floatingWords: some View {
        wordsArea(alignment: .center, padding: EdgeInsets(top: 14, leading: 28, bottom: 14, trailing: 28))
            .shadow(color: .black.opacity(backdrop.shadowOpacity), radius: backdrop.shadowRadius, y: 0.5)
            .frame(width: DictationPillMetrics.width)
            .background {
                // Wider than the words, so the blur has faded away before its edge, with no rim to see.
                SoftBlur(look: backdrop)
                    .padding(.horizontal, -30)
                    .padding(.vertical, -16)
                    .id(backdrop)
            }
    }

    // MARK: The model switch

    /// The model listening, after the seconds. A click shows the models that are ready in place of the words.
    private var modelChip: some View {
        Button {
            choosingModel.toggle()
        } label: {
            HStack(spacing: 4) {
                // With ten minutes on the clock and Cancel, ✨ and Done beside it, the longest names are up to seven
                // points too wide for the card's row, so they shrink a little then.
                Text(controller.listeningModel.shortName)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(choosingModel ? 180 : 0))
            }
            .padding(.horizontal, 10)
            .frame(height: DictationPillMetrics.control)
            .contentShape(Capsule())
        }
        .buttonStyle(LiquidPressStyle())
        .liquidGlass(in: Capsule(), interactive: true)
        .help("The model listening. Click to listen with another one you have downloaded.")
        .accessibilityLabel("Model, \(controller.listeningModel.displayName)")
        .accessibilityHint("Shows the other models you can listen with")
    }

    /// The models that are ready, the one listening ticked. Choosing one switches at once: the words heard so far
    /// stay, and the new model hears what follows.
    private var modelList: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(controller.readyModels) { model in
                    Button {
                        choosingModel = false
                        controller.switchModel(to: model)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(model.displayName)
                                    .font(.system(size: 13, weight: .medium))
                                Text(model.pace)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if model == controller.listeningModel {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(LiquidPressStyle())
                    .accessibilityLabel("\(model.displayName), \(model.pace)")
                    .accessibilityAddTraits(model == controller.listeningModel ? .isSelected : [])
                }
            }
            .padding(6)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: DictationPillMetrics.wordsMaxHeight + 20)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Pieces

    private var showsNotice: Bool { controller.notice != nil && controller.phase == .idle }
    /// Nothing that takes text had the cursor, so the words wait for a click into a field.
    private var showsWaiting: Bool { controller.phase == .holding }
    private var showsSeconds: Bool { controller.listeningSince != nil && !showsNotice && !showsWaiting }
    private var showsDone: Bool { controller.mode == .long && controller.phase == .listening }

    /// Cancel, ✨ and Done during a long dictation, or ×, Copy and Paste while the words wait for a field.
    @ViewBuilder
    private var buttons: some View {
        if listensForChange, controller.phase == .starting || controller.phase == .listening {
            // A change started with a tap also gets Done.
            Group {
                cancelButton
                if controller.mode == .long { doneButton }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
        } else if showsDone {
            Group {
                cancelButton
                if controller.field == nil { improveButton }
                doneButton
            }
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
        } else if showsWaiting {
            Group {
                cancelButton
                copyButton
                pasteButton
            }
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
        }
    }

    @ViewBuilder
    private var leadingSymbol: some View {
        if controller.isLoadingModel {
            ProgressView()
                .controlSize(.small)
                .frame(width: 20, height: 20)
        } else if showsNotice {
            Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 14))
                .frame(width: 20, height: 20)
        } else if showsWaiting {
            Image(systemName: "cursorarrow.click")
                .font(.system(size: 14, weight: .medium))
                .frame(width: 20, height: 20)
        } else {
            DictationWave(amplitude: controller.phase == .listening
                ? DictationWave.amplitude(forLevel: controller.level) : 0.12)
                .stroke(.primary, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                .frame(width: 20, height: 20)
                .opacity(controller.phase == .listening ? 1 : 0.55)
                .animation(.easeOut(duration: 0.1), value: controller.level)
        }
    }

    /// How long the microphone has been listening, as minutes and seconds.
    private var seconds: some View {
        TimelineView(.periodic(from: controller.listeningSince ?? .now, by: 1)) { context in
            Text(Self.elapsed(from: controller.listeningSince, to: context.date))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel("Time listening")
    }

    /// 150 points wide at this size. In the card's top row, with the symbol, ×, Copy and Paste beside it, 14 points
    /// are left.
    private var waitingMessage: some View {
        Text("Click in a field, then Paste")
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.9)
    }

    nonisolated static func elapsed(from start: Date?, to now: Date) -> String {
        guard let start else { return "0:00" }
        let total = max(Int(now.timeIntervalSince(start)), 0)
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    var cancelButton: some View {
        Button {
            controller.cancel()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DictationPillMetrics.cancelGlyph)
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle(tint: DictationPillMetrics.cancelTint)
        .help("Throw the words away")
        .accessibilityLabel("Cancel")
    }

    private var improveButton: some View {
        Button {
            controller.improveNow()
        } label: {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle()
        .help("Open the words in OmanAI, to proofread or rewrite them before they go in")
        .accessibilityLabel("Proofread or rewrite first")
    }

    private var copyButton: some View {
        Button {
            controller.copyHeldWords()
        } label: {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle()
        .help("Copy the words")
        .accessibilityLabel("Copy")
    }

    /// Pastes where the cursor is. Clicking it doesn't move the keyboard, so the field clicked just before keeps it.
    private var pasteButton: some View {
        Button {
            controller.pasteHeldWords()
        } label: {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle()
        .help("Paste the words where the cursor is")
        .accessibilityLabel("Paste")
    }

    var doneButton: some View {
        Button {
            controller.finishNow()
        } label: {
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle()
        .help("Put the words in")
        .accessibilityLabel("Done")
    }

    /// The words, in an area that grows with them up to ten lines and then scrolls to keep the newest in view.
    private func wordsArea(alignment: HorizontalAlignment, padding: EdgeInsets) -> some View {
        ScrollView(.vertical) {
            words(alignment: alignment)
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
        }
        .defaultScrollAnchor(.bottom)
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .frame(minHeight: 40, maxHeight: DictationPillMetrics.wordsMaxHeight + padding.top + padding.bottom)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeOut(duration: 0.22), value: controller.transcript)
    }

    @ViewBuilder
    private func words(alignment: HorizontalAlignment) -> some View {
        Group {
            if let notice = controller.notice, showsNotice {
                Text(notice)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            } else if controller.isLoadingModel, controller.transcript.isEmpty {
                Text("Getting \(controller.modelName) ready…")
                    .foregroundStyle(.secondary)
            } else if listensForChange, controller.transcript.isEmpty, controller.phase != .finishing {
                Text(change?.insertsAtCursor == true ? "Say what to write" : "Say what to change")
                    .foregroundStyle(.secondary)
            } else if listensForChange {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Liquid.accent)
                        .accessibilityHidden(true)
                    LiveWords(transcript: controller.transcript, alignment: alignment)
                }
            } else if controller.transcript.isEmpty {
                Text(controller.phase == .finishing ? "Finishing…" : "Listening…")
                    .foregroundStyle(.secondary)
            } else {
                LiveWords(transcript: controller.transcript, alignment: alignment)
            }
        }
        .font(.system(size: 13))
        .multilineTextAlignment(alignment == .center ? .center : .leading)
    }
}

/// The live words, laid out as text. Each new word fades in from a slight blur as it arrives, rather than appearing
/// all at once, and the model's guess at the newest words stays dimmer until it settles.
struct LiveWords: View {
    let transcript: LiveTranscript
    let alignment: HorizontalAlignment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Word: Identifiable, Equatable {
        /// The word's place in the whole dictation, so a word keeps its identity while others arrive after it.
        let id: Int
        let text: String
        let isGuess: Bool
    }

    nonisolated static func words(of transcript: LiveTranscript, limit: Int = DictationPillMetrics.visibleWords) -> [Word] {
        let settled = transcript.confirmed.split(separator: " ").map(String.init)
        let guess = transcript.tentative.split(separator: " ").map(String.init)
        let all = settled.enumerated().map { Word(id: $0.offset, text: $0.element, isGuess: false) }
            + guess.enumerated().map { Word(id: settled.count + $0.offset, text: $0.element, isGuess: true) }
        return Array(all.suffix(limit))
    }

    var body: some View {
        let words = Self.words(of: transcript)
        FlowLayout(spacing: 3.6, lineSpacing: 3, alignment: alignment) {
            ForEach(words) { word in
                Text(word.text)
                    .foregroundStyle(word.isGuess ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .contentTransition(.opacity)
                    .transition(WordArrival(reduceMotion: reduceMotion))
            }
        }
        .animation(.easeOut(duration: 0.3), value: words)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(transcript.text)
    }
}

/// How a word arrives: from transparent, slightly blurred and a little low, to clear and in place. With Reduce
/// Motion on it only fades.
struct WordArrival: Transition {
    var reduceMotion = false

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: phase.isIdentity || reduceMotion ? 0 : 3)
            .offset(y: phase.isIdentity || reduceMotion ? 0 : 3)
    }
}

/// The microphone beside a field in the panel: a round button, on glass where it stands on its own and on a flat
/// patch inside a field, which is glass already. While a dictation fills that field, it shows the moving wave and
/// finishes the dictation when clicked.
struct DictationMicButton: View {
    let controller: DictationController
    let field: PanelField
    /// At the end of a field, where it is smaller and sits on the field's own glass.
    var isInField = false
    @Environment(\.isEnabled) private var isEnabled

    private var isDictatingHere: Bool { controller.isActive && controller.field == field }
    private var side: CGFloat { isInField ? 28 : 36 }

    var body: some View {
        Button {
            controller.toggle(into: field)
        } label: {
            ZStack {
                if isDictatingHere {
                    DictationWave(amplitude: controller.phase == .listening
                        ? DictationWave.amplitude(forLevel: controller.level) : 0.12)
                        .stroke(Liquid.accent, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                        .frame(width: 18, height: 18)
                        .animation(.easeOut(duration: 0.1), value: controller.level)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: isInField ? 12 : 14, weight: .medium))
                        .foregroundStyle(.primary)
                }
            }
            // Only the symbol dims, as the panel's other buttons do.
            .opacity(isEnabled ? 1 : 0.55)
            .frame(width: side, height: side)
            .contentShape(Circle())
            .modifier(MicSurface(isInField: isInField))
        }
        .buttonStyle(isInField ? AnyButtonStyle(LiquidPressStyle()) : AnyButtonStyle(GlassPressStyle()))
        .disabled(controller.isActive && !isDictatingHere)
        .help(isDictatingHere ? "Stop dictating" : "Dictate")
        .accessibilityLabel(isDictatingHere ? "Stop dictating" : "Dictate")
    }
}

/// Glass with an even ring on its own, as the pill's round buttons have, or a flat patch on a field's glass.
private struct MicSurface: ViewModifier {
    let isInField: Bool

    func body(content: Content) -> some View {
        if isInField {
            content.background(Circle().fill(Color.primary.opacity(0.12)))
        } else {
            content.pillCircle()
        }
    }
}

/// One of the panel's two ways of showing a press, chosen while the view is built.
private struct AnyButtonStyle: ButtonStyle {
    private let body: (Configuration) -> AnyView

    init<Style: ButtonStyle>(_ style: Style) {
        body = { AnyView(style.makeBody(configuration: $0)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        body(configuration)
    }
}

extension View {
    /// A round glass control. The glass alone is lit from above, so its sides look darker than its top and bottom
    /// and the circle reads a little wide; an even ring around it keeps it round.
    func pillCircle(tint: Color? = nil, interactive: Bool = true) -> some View {
        liquidGlass(in: Circle(), tint: tint, interactive: interactive)
            .overlay {
                Circle()
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
