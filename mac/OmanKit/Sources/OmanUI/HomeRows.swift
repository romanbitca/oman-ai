#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The rows of Home's Recent and of the Dictation page, one grammar for a dictation and a meeting: when, the app, the
/// words or the meeting's name, its folder, and a place kept free at the end for Copy, so that nothing moves when it
/// shows.
enum HomeRow {
    static let horizontalPadding: CGFloat = 14
    static let verticalPadding: CGFloat = 12
    static let badgeSize: CGFloat = 20
    static let timeGap: CGFloat = 12
    static let badgeGap: CGFloat = 11
    static let copySize: CGFloat = 26
    static let radius: CGFloat = 10
    /// Half the height of a capital at the rows' 14 points: a badge's middle sits this far above the line's baseline.
    static let capMiddle: CGFloat = 5

    /// Where the line between two rows starts: under the words, not under the time and the badge.
    static func lineInset(timeWidth: CGFloat) -> CGFloat {
        horizontalPadding + timeWidth + timeGap + badgeSize + badgeGap
    }
}

extension View {
    /// Centres a badge on the middle of the first line of the row's words.
    fileprivate func homeRowCentred() -> some View {
        alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + HomeRow.capMiddle }
    }

    /// The row's padding, its highlight under the pointer, the line over it, and Copy in the place kept for it.
    fileprivate func homeRow(
        timeWidth: CGFloat, isHovered: Bool, isCopied: Bool, showsLine: Bool, canCopy: Bool, copy: @escaping () -> Void
    ) -> some View {
        padding(.horizontal, HomeRow.horizontalPadding)
            .padding(.vertical, HomeRow.verticalPadding)
            .background {
                RoundedRectangle(cornerRadius: HomeRow.radius, style: .continuous).fill(isHovered ? HomePalette.hover : .clear)
            }
            .overlay(alignment: .topTrailing) {
                if canCopy, isHovered || isCopied {
                    HomeRowCopyButton(isCopied: isCopied, action: copy)
                        // Level with the badge, on the first line.
                        .padding(.top, HomeRow.verticalPadding + HomeRow.badgeSize / 2 - HomeRow.copySize / 2)
                        .padding(.trailing, HomeRow.horizontalPadding)
                }
            }
            .overlay(alignment: .top) {
                if showsLine {
                    Rectangle()
                        .fill(HomePalette.line)
                        .frame(height: 1)
                        .padding(.leading, HomeRow.lineInset(timeWidth: timeWidth))
                        .padding(.trailing, HomeRow.horizontalPadding)
                }
            }
    }
}

/// When a row's dictation or meeting was, in the column of times.
private struct HomeRowTime: View {
    let date: Date
    let width: CGFloat

    var body: some View {
        Text(date.formatted(date: .omitted, time: .shortened))
            .font(.system(size: HomeTranscripts.timeFontSize))
            .monospacedDigit()
            .foregroundStyle(HomePalette.soft)
            .frame(width: width, alignment: .leading)
            .padding(.trailing, HomeRow.timeGap)
    }
}

/// Copy at the end of a row, as a small button with its symbol; a tick for a moment once copied.
private struct HomeRowCopyButton: View {
    let isCopied: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isCopied ? HomePalette.accent : HomePalette.ink)
                .frame(width: HomeRow.copySize, height: HomeRow.copySize)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(HomePalette.chip))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isCopied ? "Copied" : "Copy")
        .accessibilityLabel(isCopied ? "Copied" : "Copy")
    }
}

/// One dictation: its words on one line, or all of them once clicked. It is drawn again only when what it shows
/// changed, not each time the pointer moves along the list.
struct HomeDictationRow: View, Equatable {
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

    /// What the row shows. Its actions are left out: they act on the same dictation.
    nonisolated static func == (lhs: HomeDictationRow, rhs: HomeDictationRow) -> Bool {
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
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            HomeRowTime(date: dictation.date, width: timeWidth)
            HomeAppIcon(url: appURL, name: dictation.appName ?? "", size: HomeRow.badgeSize)
                .opacity(dictation.appName == nil ? 0 : 1)
                .homeRowCentred()
            VStack(alignment: .leading, spacing: 5) {
                Text(dictation.text)
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .lineLimit(isExpanded ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isExpanded {
                    Text(detail).font(.system(size: 12)).foregroundStyle(HomePalette.soft)
                }
            }
            .padding(.leading, HomeRow.badgeGap)
            // The place kept for Copy.
            Color.clear.frame(width: HomeRow.copySize, height: 1).padding(.leading, 10)
        }
        .homeRow(timeWidth: timeWidth, isHovered: isHovered, isCopied: isCopied, showsLine: showsLine, canCopy: true, copy: copy)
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

/// One meeting in Home's Recent: its name, how long it ran and who was there, on one line, and its folder. A click
/// opens it. It is drawn again only when what it shows changed.
struct HomeRecentMeetingRow: View, Equatable {
    let meeting: Meeting
    /// "56 min · Dana Kim, Theo Park", or how far it got.
    let detail: String
    let folderName: String?
    let timeWidth: CGFloat
    let isRecording: Bool
    let isHovered: Bool
    let isCopied: Bool
    let showsLine: Bool
    let open: () -> Void
    let copy: () -> Void

    /// What the row shows. Its actions are left out: they act on the same meeting.
    nonisolated static func == (lhs: HomeRecentMeetingRow, rhs: HomeRecentMeetingRow) -> Bool {
        lhs.meeting == rhs.meeting && lhs.detail == rhs.detail && lhs.folderName == rhs.folderName
            && lhs.timeWidth == rhs.timeWidth && lhs.isRecording == rhs.isRecording && lhs.isHovered == rhs.isHovered
            && lhs.isCopied == rhs.isCopied && lhs.showsLine == rhs.showsLine
    }

    private var canCopy: Bool { meeting.state == .ready && !isRecording }

    var body: some View {
        let name = Text(meeting.title).fontWeight(.semibold).foregroundStyle(HomePalette.ink)
        let said = Text(detail)
            .foregroundStyle(isRecording || meeting.state == .failed ? Color.red : HomePalette.dim)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            HomeRowTime(date: meeting.startedAt, width: timeWidth)
            MeetingAppBadge(app: meeting.app, size: HomeRow.badgeSize)
                .homeRowCentred()
            Text("\(name)\u{2002}\(said)")
                .font(.system(size: 14))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, HomeRow.badgeGap)
            if let folderName {
                MeetingFolderChip(name: folderName)
                    .padding(.leading, 10)
            }
            // The place kept for Copy.
            Color.clear.frame(width: HomeRow.copySize, height: 1).padding(.leading, 10)
        }
        .homeRow(
            timeWidth: timeWidth, isHovered: isHovered, isCopied: isCopied, showsLine: showsLine, canCopy: canCopy,
            copy: copy
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .help("Click to open the transcript")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        // A tap gesture isn't a press to VoiceOver, so without this the row would read as a button that did nothing.
        .accessibilityAction(.default, open)
        .accessibilityAction(named: "Copy", copy)
    }
}
#endif
