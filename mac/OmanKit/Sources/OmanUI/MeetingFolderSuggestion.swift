#if os(macOS)
import OmanCore
import SwiftUI

/// The folder offered to a meeting in no folder: one suggested from the meetings in folders, or one to make.
struct FolderOffer: Equatable {
    let folderName: String
    /// Why: "Same people as 6 meetings in Clients", "Repeats in your calendar".
    let reason: String
    /// The folder isn't made yet: a click makes it.
    let isNew: Bool
    /// What a click on a folder to make does: "Makes the folder “Stand-up” and moves 3 meetings into it."
    var action: String?

    /// "Move to Clients", or "New Folder “Stand-up”".
    var title: String {
        isNew ? "New Folder “\(folderName)”" : "Move to \(folderName)"
    }

    /// The title where a row has little room: "New Folder" without its name. A folder to move to keeps its name.
    var shortTitle: String {
        isNew ? "New Folder" : title
    }

    /// The pointer's help.
    var help: String {
        isNew ? "\(reason). \(action ?? "Click to make it.")" : "\(reason). Click to move it there."
    }
}

/// "Move to Clients" where a meeting's folder would show, for a meeting in none: one click puts it in the folder
/// suggested for it. Or "New Folder “Stand-up”", which makes the folder proposed for it and moves it in.
struct MeetingSuggestionChip: View {
    let offer: FolderOffer
    let file: () -> Void
    @State private var isHovered = false

    /// The widest the chip gets: a longer name ends in "…".
    static let widest: CGFloat = 260

    var body: some View {
        Button(action: file) {
            // In a narrow row the chip says less rather than squeeze the meeting's name or details: "New Folder"
            // without the name, then its symbol alone. The pointer's help always says it all.
            ViewThatFits(in: .horizontal) {
                label(offer.title, upTo: Self.widest)
                label(offer.shortTitle, upTo: 140)
                label(nil, upTo: 0)
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(offer.help)
        .accessibilityLabel(offer.title)
        .accessibilityHint(offer.isNew ? offer.help : offer.reason)
    }

    private func label(_ text: String?, upTo width: CGFloat) -> some View {
        HStack(spacing: 4) {
            Image(systemName: offer.isNew ? "folder.badge.plus" : "folder")
                .font(.system(size: 10.5, weight: .semibold))
            if let text {
                CappedWidth(maxWidth: width) {
                    Text(text).lineLimit(1)
                }
            }
        }
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(HomePalette.accent)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .fixedSize()
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(HomePalette.accentPale.opacity(isHovered ? 1 : 0.6))
        )
        .contentShape(Rectangle())
    }
}

/// On Unfiled, the folder to move a meeting to: the one suggested, else Choose Folder. Nothing moves until Move.
struct MeetingFilingPicker: View {
    let target: UUID?
    let folders: [MeetingFolder]
    let choose: (UUID?) -> Void

    static let width: CGFloat = 150

    var body: some View {
        Picker("Folder", selection: Binding(get: { target }, set: { choose($0) })) {
            Label("Choose Folder", systemImage: "folder").tag(UUID?.none)
            ForEach(folders) { folder in
                Label(folder.name, systemImage: "folder").tag(UUID?.some(folder.id))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .frame(width: Self.width)
        .help("The folder Move puts the meeting in")
    }
}

/// Move, beside the folder Unfiled shows for a meeting, in a place kept for it so the pop-ups line up.
struct MeetingFilingMove: View {
    let folderName: String?
    let move: () -> Void

    static let width: CGFloat = 64

    var body: some View {
        ZStack(alignment: .trailing) {
            if let folderName {
                Button(action: move) {
                    Text("Move").foregroundStyle(HomePalette.accent)
                }
                .buttonStyle(.bordered)
                .fixedSize()
                .help("Moves the meeting to \(folderName)")
            }
        }
        .frame(width: Self.width, alignment: .trailing)
    }
}

/// Why a folder is suggested, at a row's end on Unfiled, while the row has room for all of it; else nothing, and the
/// pop-up beside it still names the folder.
struct MeetingFilingReason: View {
    let text: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(HomePalette.dim)
                .lineLimit(1)
                .fixedSize()
            Color.clear.frame(width: 0, height: 0)
        }
    }
}
#endif
