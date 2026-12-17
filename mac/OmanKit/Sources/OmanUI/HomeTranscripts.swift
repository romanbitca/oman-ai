#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import OmanCore
import SwiftUI

/// Everything dictated and kept, day by day, each a click away from the clipboard. On Home only the newest few
/// show, with Show More; the Dictation page shows them all.
struct HomeTranscripts: View {
    @Bindable var model: HomeViewModel
    let title: String
    /// The Dictation page: every matching transcript is in the list.
    let isFullPage: Bool
    @State private var hovered: UUID?

    static let timeFontSize: CGFloat = 13
    @MainActor private static var timeWidths: [String: CGFloat] = [:]

    /// Wide enough for the longest time the clock writes in `locale`, such as "12:58 PM" where it has twelve hours,
    /// and never narrower than the 44 points a 24-hour clock needs.
    static func timeWidth(locale: Locale) -> CGFloat {
        let font = PlatformFont.monospacedDigitSystemFont(ofSize: timeFontSize, weight: .regular)
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: .gmt)
        // Each hour of a day at :58 takes in the widest hours and both halves of a 12-hour clock.
        let widest = (0..<24).map { hour in
            let time = Date(timeIntervalSinceReferenceDate: Double(hour * 3600 + 58 * 60)).formatted(style)
            return NSAttributedString(string: time, attributes: [.font: font]).size().width
        }.max() ?? 0
        return max(44, (widest + 2).rounded(.up))
    }

    /// `timeWidth(locale:)` for this Mac's clock, worked out once for each region and hour cycle.
    @MainActor static func currentTimeWidth() -> CGFloat {
        let locale = Locale.current
        let key = "\(locale.identifier) \(locale.hourCycle)"
        if let width = timeWidths[key] { return width }
        let width = timeWidth(locale: locale)
        timeWidths[key] = width
        return width
    }

    /// `pointingAt` starts with the pointer on a transcript, for drawing the list with its Copy button showing.
    init(model: HomeViewModel, title: String = "Transcripts", isFullPage: Bool = false, pointingAt: UUID? = nil) {
        self.model = model
        self.title = title
        self.isFullPage = isFullPage
        _hovered = State(initialValue: pointingAt)
    }

    private var titleText: some View {
        Text(title).font(.system(size: 19, weight: .bold))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            #if os(iOS)
            // A phone is too narrow for the search beside the title and the menu: it takes a row of its own.
            HStack(alignment: .center, spacing: 10) {
                titleText
                Spacer(minLength: 8)
                keepMenu
            }
            HomeSearchField(text: $model.search, width: nil)
            #else
            HStack(alignment: .center, spacing: 10) {
                titleText
                keepMenu
                Spacer(minLength: 8)
                HomeSearchField(text: $model.search)
            }
            #endif
            sheet
            if let error = model.error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
        }
    }

    private var sheet: some View {
        let shape = RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous)
        let days = isFullPage ? model.allDays : model.days
        return Group {
            // The whole list can hold hundreds: only the rows scrolled into view are laid out.
            if isFullPage {
                LazyVStack(alignment: .leading, spacing: 0) { rows(days) }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    rows(days)
                    let hidden = model.hiddenCount
                    if hidden > 0 {
                        showMoreRow(hidden: hidden)
                    }
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HomePalette.card)
        .clipShape(shape)
        .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
        .shadow(color: HomePalette.shadow, radius: 12, x: 0, y: 8)
    }

    @ViewBuilder private func rows(_ days: [HomeViewModel.Day]) -> some View {
        if days.isEmpty {
            Text(emptyText)
                .foregroundStyle(HomePalette.dim)
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
        }
        ForEach(days) { day in
            Text(day.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(HomePalette.dim)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 2)
            let timeWidth = Self.currentTimeWidth()
            ForEach(Array(day.items.enumerated()), id: \.element.id) { index, dictation in
                let isHovered = hovered == dictation.id
                // The line between two rows goes while either is under the pointer, so the highlight stands alone.
                let above = index > 0 ? day.items[index - 1].id : nil
                // On the Mac, the same row as Home's Recent; the phone keeps its own.
                #if os(macOS)
                HomeDictationRow(
                    dictation: dictation,
                    timeWidth: timeWidth,
                    appURL: model.appURL(named: dictation.appName),
                    isHovered: isHovered,
                    isCopied: model.copiedID == dictation.id,
                    isExpanded: model.expanded.contains(dictation.id),
                    showsLine: index > 0 && !isHovered && hovered != above,
                    copy: { model.copy(dictation) },
                    toggle: { model.toggleExpanded(dictation.id) },
                    delete: { model.delete(id: dictation.id) },
                    openInWrite: { model.openWrite(with: dictation.text) }
                )
                .equatable()
                .onHover { inside in
                    if inside { hovered = dictation.id } else if hovered == dictation.id { hovered = nil }
                }
                #else
                HomeTranscriptRow(
                    dictation: dictation,
                    timeWidth: timeWidth,
                    appURL: model.appURL(named: dictation.appName),
                    isHovered: isHovered,
                    isCopied: model.copiedID == dictation.id,
                    isExpanded: model.expanded.contains(dictation.id),
                    showsLine: index > 0 && !isHovered && hovered != above,
                    copy: { model.copy(dictation) },
                    toggle: { model.toggleExpanded(dictation.id) },
                    delete: { model.delete(id: dictation.id) }
                )
                .equatable()
                .onHover { inside in
                    if inside { hovered = dictation.id } else if hovered == dictation.id { hovered = nil }
                }
                #endif
            }
        }
    }

    /// Under the last row, after a line: Show More on the left, how many of how many show on the right. Only the
    /// drawn rows are laid out, so each press adds a few more instead of drawing every transcript kept.
    private func showMoreRow(hidden: Int) -> some View {
        let count = min(model.pageSize, hidden)
        let matching = model.shownTranscripts.count
        return HStack {
            Button { model.showMore() } label: {
                HStack(spacing: 5) {
                    Text("Show More")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(HomePalette.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(count == 1 ? "Shows 1 more" : "Shows \(count.formatted()) more")
            Spacer(minLength: 8)
            Text("\((matching - hidden).formatted()) of \(matching.formatted())")
                .font(.system(size: 12.5))
                .monospacedDigit()
                .foregroundStyle(HomePalette.soft)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .overlay(alignment: .top) {
            Rectangle().fill(HomePalette.line).frame(height: 1).padding(.horizontal, 14)
        }
    }

    private var emptyText: String {
        if !model.transcripts.isEmpty { return "No transcript has those words." }
        return model.history == .off ? "Transcripts aren't kept. Choose how many to keep." : "No transcripts yet."
    }

    /// How many are kept, which is also where to choose how many to keep and to delete them all.
    private var keepMenu: some View {
        Menu {
            Picker("Keep", selection: Binding(
                get: { model.history },
                set: { history in askToKeep(history) }
            )) {
                ForEach(DictationHistory.allCases) { history in
                    Text(history.displayName).tag(history)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Delete All Transcripts…", role: .destructive) { confirmDeleteAll() }
                .disabled(model.transcripts.isEmpty)
        } label: {
            HStack(spacing: 4) {
                Text(keptText)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            #if os(macOS)
            // Quiet beside the heading, as a note on it, that opens a menu.
            .font(.system(size: 13.5))
            .foregroundStyle(HomePalette.soft)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            #else
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(HomePalette.dim)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(HomePalette.chip))
            #endif
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("How many transcripts to keep. Only the text is kept, on this Mac; the sound never is.")
    }

    private var keptText: String {
        let count = model.transcripts.count
        if count == 0 { return model.history == .off ? "None kept" : "Nothing kept yet" }
        #if os(macOS)
        return "\(count.formatted()) kept on this Mac"
        #else
        return "\(count.formatted()) kept on this iPhone"
        #endif
    }

    /// Keeping fewer transcripts deletes the older ones, so it asks first.
    private func askToKeep(_ history: DictationHistory) {
        let count = model.transcriptsDeleted(by: history)
        guard count > 0 else {
            model.setHistory(history)
            return
        }
        Platform.confirm(
            "Keep only \(history.displayName.lowercased())?",
            detail: count == 1
                ? "The oldest transcript is deleted. This can't be undone."
                : "The \(count) oldest transcripts are deleted. This can't be undone."
        ) { model.setHistory(history) }
    }

    private func confirmDeleteAll() {
        Platform.confirm(
            "Delete all transcripts?",
            detail: "This can't be undone. The numbers above stay: they are counted without the words."
        ) { model.deleteAll() }
    }
}

#if os(iOS)
/// One transcript. It is drawn again only when what it shows changed, not each time the pointer moves along the list.
private struct HomeTranscriptRow: View, Equatable {
    let dictation: SavedDictation
    let timeWidth: CGFloat
    let appURL: URL?
    let isHovered: Bool
    let isCopied: Bool
    let isExpanded: Bool
    let showsLine: Bool
    let copy: () -> Void
    let toggle: () -> Void
    let delete: () -> Void

    private static let verticalPadding: CGFloat = 11
    private static let cornerWidth: CGFloat = 84
    private static let copyHeight: CGFloat = 26
    private static let iconSize: CGFloat = 20
    /// Half the height of a line of the words, at 14 points.
    private static let firstLineMiddle: CGFloat = 9

    /// What the row shows. Its actions are left out: they act on the same transcript.
    nonisolated static func == (lhs: HomeTranscriptRow, rhs: HomeTranscriptRow) -> Bool {
        lhs.dictation == rhs.dictation && lhs.timeWidth == rhs.timeWidth && lhs.appURL == rhs.appURL
            && lhs.isHovered == rhs.isHovered && lhs.isCopied == rhs.isCopied && lhs.isExpanded == rhs.isExpanded
            && lhs.showsLine == rhs.showsLine
    }

    private var detail: String {
        var parts: [String] = []
        if let app = dictation.appName, !app.isEmpty { parts.append(app) }
        parts.append(HomeFormat.length(dictation.duration))
        let words = DictationCount.words(in: dictation.text)
        parts.append(words == 1 ? "1 word" : "\(words.formatted()) words")
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(dictation.date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: HomeTranscripts.timeFontSize))
                .monospacedDigit()
                .foregroundStyle(HomePalette.soft)
                .frame(width: timeWidth, alignment: .leading)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 5) {
                Text(dictation.text)
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .lineLimit(isExpanded ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isExpanded {
                    Text(detail).font(.system(size: 12)).foregroundStyle(HomePalette.soft)
                }
            }
            // Room for Copy or the app's icon, which lie over this corner of the row. Laid out here, the taller
            // Copy button made a row of one line taller under the pointer, and every row below it jumped.
            Color.clear.frame(width: Self.cornerWidth, height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, Self.verticalPadding)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isHovered ? HomePalette.hover : .clear)
        }
        .overlay(alignment: .topTrailing) {
            Group {
                if isHovered || isCopied {
                    Button(action: copy) {
                        HStack(spacing: 5) {
                            Image(systemName: isCopied ? "checkmark" : "doc.on.doc").font(.system(size: 10.5, weight: .semibold))
                            Text(isCopied ? "Copied" : "Copy").font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(isCopied ? HomePalette.accent : HomePalette.ink)
                        .padding(.horizontal, 10)
                        .frame(height: Self.copyHeight)
                        .background {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(HomePalette.card)
                                .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(HomePalette.edge, lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copy")
                    // Centred on the first line of the words.
                    .padding(.top, Self.verticalPadding + Self.firstLineMiddle - Self.copyHeight / 2)
                } else {
                    HomeAppIcon(url: appURL, name: dictation.appName ?? "", size: Self.iconSize)
                        .opacity(dictation.appName == nil ? 0 : 1)
                        .padding(.top, Self.verticalPadding + Self.firstLineMiddle - Self.iconSize / 2)
                }
            }
            .padding(.trailing, 14)
        }
        .overlay(alignment: .top) {
            if showsLine {
                Rectangle().fill(HomePalette.line).frame(height: 1).padding(.horizontal, 14)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .contextMenu {
            Button("Copy", action: copy)
            Button(isExpanded ? "Show Less" : "Show All of It", action: toggle)
            Divider()
            Button("Delete", role: .destructive, action: delete)
        }
        .help(dictation.appName.map { "Dictated into \($0). Click to see all of it." } ?? "Click to see all of it.")
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Copy", copy)
    }
}

#endif

/// The search field over the transcripts: a capsule in the page's own look.
struct HomeSearchField: View {
    @Binding var text: String
    /// Nil fills the width it is given.
    var width: CGFloat? = 200
    @FocusState private var isFocused: Bool

    private static let height: CGFloat = 28
    /// With plain round ends. A capsule's usual continuous corners, stroked, drew a short stray line at each end.
    private var shape: Capsule { Capsule(style: .circular) }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(HomePalette.soft)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                .focusEffectDisabled()
                #if os(macOS)
                .onExitCommand {
                    text = ""
                    isFocused = false
                }
                #endif
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(HomePalette.soft)
                }
                .buttonStyle(.plain)
                .help("Clear the search")
                .accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 10)
        .frame(width: width, height: Self.height)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .background(shape.fill(HomePalette.card))
        .overlay {
            shape.strokeBorder(isFocused ? HomePalette.accent : HomePalette.edge, lineWidth: isFocused ? 1.5 : 1)
        }
        .contentShape(shape)
        .onTapGesture { isFocused = true }
        .animation(.easeOut(duration: 0.14), value: isFocused)
        .help("Search your transcripts, by their words or the app they went into")
    }
}
