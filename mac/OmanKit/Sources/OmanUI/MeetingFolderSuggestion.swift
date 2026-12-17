#if os(macOS)
import OmanCore
import SwiftUI

/// "Move to Clients" where a meeting's folder would show, for a meeting in none: one click puts it in the folder
/// suggested for it.
struct MeetingSuggestionChip: View {
    let folderName: String
    /// Why, as the pointer's help: "Same people as 6 meetings in Clients".
    let reason: String
    let file: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: file) {
            HStack(spacing: 4) {
                Image(systemName: "folder").font(.system(size: 10.5, weight: .semibold))
                Text("Move to \(folderName)").lineLimit(1)
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(HomePalette.accent)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .frame(maxWidth: 200)
            .fixedSize()
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(HomePalette.accentPale.opacity(isHovered ? 1 : 0.6))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("\(reason). Click to move it there.")
        .accessibilityLabel("Move to \(folderName)")
        .accessibilityHint(reason)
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
