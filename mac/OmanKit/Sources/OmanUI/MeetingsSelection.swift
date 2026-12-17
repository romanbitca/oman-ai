#if os(macOS)
import AppKit
import OmanCore
import SwiftUI
import UniformTypeIdentifiers

/// The circle on a row while rows are selected: empty, or filled with a check mark once it is selected.
struct MeetingSelectCheck: View {
    let isSelected: Bool
    /// What VoiceOver says the circle selects.
    let label: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(isSelected ? Color.clear : HomePalette.soft, lineWidth: 1.5)
                    .background(Circle().fill(isSelected ? HomePalette.accent : HomePalette.card))
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 20, height: 20)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The fill under a row: round where it stands alone, square where it meets the selected row above or below, so
/// selected rows that touch read as one block.
struct MeetingRowShape: Shape {
    var radius: CGFloat
    var joinsAbove = false
    var joinsBelow = false

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            topLeadingRadius: joinsAbove ? 0 : radius,
            bottomLeadingRadius: joinsBelow ? 0 : radius,
            bottomTrailingRadius: joinsBelow ? 0 : radius,
            topTrailingRadius: joinsAbove ? 0 : radius,
            style: .continuous
        ).path(in: rect)
    }
}

extension HomePalette {
    /// The colour of a selected row.
    static var selectedRow: Color { accentPale.opacity(0.55) }
}

/// What is dragged in the Meetings list and its folders: meetings, onto a folder or Unfiled to move them there, or a
/// folder chip of the Tabs layout, onto another to take its place.
enum MeetingsDrop: Codable, Sendable, Transferable {
    case meetings([UUID])
    case folder(UUID)

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .omanMeetingsDrop)
    }
}

extension UTType {
    /// OmanAI's own, declared in its Info.plist: no other app takes it.
    static let omanMeetingsDrop = UTType(exportedAs: "com.romanbitca.oman.meetings-drop")
}

extension HomeViewModel {
    /// Files dropped meetings on a shelf: in the folder, or in none on Unfiled. A folder dropped on a folder takes its
    /// place. Returns whether the drop was taken.
    func drop(_ items: [MeetingsDrop], on shelf: MeetingShelf) -> Bool {
        var taken = false
        for item in items {
            switch (item, shelf) {
            case (.meetings(let ids), .unfiled):
                moveMeetings(ids, to: nil)
                taken = true
            case (.meetings(let ids), .folder(let folder)):
                moveMeetings(ids, to: folder)
                taken = true
            case (.folder(let id), .folder(let target)) where id != target:
                moveFolder(id, toPlaceOf: target)
                taken = true
            default:
                break
            }
        }
        return taken
    }
}

extension View {
    /// Takes meetings dropped on a shelf of the sidebar or the folder chips, and marks the shelf while they are over
    /// it.
    func meetingsDropTarget(_ shelf: MeetingShelf, model: HomeViewModel, isTargeted: Binding<Bool>) -> some View {
        dropDestination(for: MeetingsDrop.self) { items, _ in
            model.drop(items, on: shelf)
        } isTargeted: { isTargeted.wrappedValue = $0 }
    }
}
#endif
