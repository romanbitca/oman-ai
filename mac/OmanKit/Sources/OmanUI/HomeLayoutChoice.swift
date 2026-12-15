#if os(macOS)
import OmanCore
import SwiftUI

/// The window's two layouts side by side, each drawn small, to choose from. The chosen one has a ring.
struct HomeLayoutChoice: View {
    let model: SettingsViewModel

    var body: some View {
        LabeledContent {
            HStack(alignment: .top, spacing: 16) {
                ForEach(HomeLayout.allCases) { layout in
                    let isChosen = model.preferences.homeLayout == layout
                    Button {
                        model.setHomeLayout(layout)
                    } label: {
                        VStack(spacing: 7) {
                            HomeLayoutPicture(layout: layout)
                                .frame(width: 156, height: 104)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(.quaternary, lineWidth: 1)
                                }
                                // Outside the picture, so choosing doesn't shrink it.
                                .padding(3)
                                .overlay {
                                    if isChosen {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.accentColor, lineWidth: 2.5)
                                    }
                                }
                            Text(layout.displayName)
                                .fontWeight(isChosen ? .semibold : .regular)
                                .foregroundStyle(isChosen ? .primary : .secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(layout.displayName)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        } label: {
            Text("Layout")
            Text("Where the window puts its pages. It switches at once.")
        }
    }
}

/// A small drawing of OmanAI's window in a layout: the sidebar with its pages, or the tabs in the toolbar, over a
/// page of cards. Drawn in the window's own light colours, whatever the theme, like a thumbnail of it.
private struct HomeLayoutPicture: View {
    let layout: HomeLayout

    private let page = Color(hex: 0xF5F5F7)
    private let sidebar = Color(hex: 0xE8E9EE)
    private let ink = Color(hex: 0x2A2E35)
    private let mark = Color(hex: 0xC9CDD4)
    private let accent = Color(hex: 0x1B66C9)

    var body: some View {
        HStack(spacing: 0) {
            if layout == .sidebar {
                sidebarColumn.frame(width: 40)
            }
            VStack(alignment: .leading, spacing: 6) {
                toolbar
                bar(width: 34, height: 4, color: ink)
                card { row(0x1B66C9); row(0x9DBBE8); row(0x1B66C9) }
                card { row(0x1B66C9); row(0x9DBBE8) }
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(page)
        .accessibilityHidden(true)
    }

    private var lights: some View {
        HStack(spacing: 3) {
            ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { Circle().fill(Color(hex: UInt32($0))).frame(width: 5, height: 5) }
        }
    }

    private var sidebarColumn: some View {
        VStack(alignment: .leading, spacing: 5) {
            lights.padding(.bottom, 4)
            ForEach(0..<2, id: \.self) { index in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1).fill(accent).frame(width: 4, height: 4)
                    bar(width: 18, height: 3, color: mark)
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 3).fill(index == 0 ? Color.black.opacity(0.08) : .clear))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(sidebar)
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            if layout == .tabs { lights }
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule().fill(index == 0 ? Color.white : .clear).frame(width: 14, height: 6)
                        .overlay { Capsule().fill(index == 0 ? ink : mark).frame(width: 8, height: 2) }
                }
            }
            .padding(2)
            .background(Capsule().fill(Color.black.opacity(0.06)))
            Spacer(minLength: 0)
            Circle().fill(Color.white).frame(width: 9, height: 9).overlay { Circle().strokeBorder(mark, lineWidth: 0.5) }
        }
        .frame(height: 10)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) { content() }
            .padding(5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white))
    }

    private func row(_ color: UInt32) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: color)).frame(width: 5, height: 5)
            bar(width: 40, height: 3, color: mark)
            Spacer(minLength: 0)
            bar(width: 10, height: 3, color: mark)
        }
    }

    private func bar(width: CGFloat, height: CGFloat, color: Color) -> some View {
        Capsule().fill(color).frame(width: width, height: height)
    }
}
#endif
