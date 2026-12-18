#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// The colours of OmanAI's own window, each in a light and a dark form: white cards on a quiet grey page, with one
/// accent, blue, for everything that is drawn in colour.
enum HomePalette {
    static let page = dynamic(light: 0xF5F5F7, dark: 0x17181B)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x232428)
    static let ink = dynamic(light: 0x0E1116, dark: 0xF3F4F6)
    static let dim = dynamic(light: 0x56606E, dark: 0xA3ACB9)
    static let soft = dynamic(light: 0x7F8896, dark: 0x7D8693)
    /// A dot or a bar with nothing in it.
    static let off = dynamic(light: 0xE9ECF1, dark: 0x34363C)
    static let chipOn = dynamic(light: 0xFFFFFF, dark: 0x3A3C42)
    static let line = dynamic(light: 0x0E1116, dark: 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.08)
    static let edge = dynamic(light: 0x0E1116, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.07)
    static let chip = dynamic(light: 0x0E1116, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.07)
    static let track = dynamic(light: 0x0E1116, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.08)
    static let hover = dynamic(light: 0x0E1116, dark: 0xFFFFFF, lightAlpha: 0.045, darkAlpha: 0.06)
    static let shadow = dynamic(light: 0x10224A, dark: 0x000000, lightAlpha: 0.04, darkAlpha: 0.30)
    /// The window's one colour.
    static let accent = dynamic(light: 0x1B66C9, dark: 0x4C93F0)
    /// The accent made light, for a second part beside the accent, such as rewritten beside proofread.
    static let accentSoft = dynamic(light: 0x9DBBE8, dark: 0x2F5E9E)
    static let accentPale = dynamic(light: 0xCFDDF3, dark: 0x1E3354)

    /// The year map's four shades, light into the accent, for words and for fixes alike.
    static let map1 = accentPale
    static let map2 = accentSoft
    static let map3 = dynamic(light: 0x5E8FD6, dark: 0x3A78CC)
    static let map4 = accent
    static let fix1 = map1
    static let fix2 = map2
    static let fix3 = map3
    static let fix4 = map4
    /// The talk time's colours, one per side: the accent for the person, then hues anyone can tell apart, colour
    /// blind too, in this order, each checked against the card in both modes. Voices that couldn't be told apart
    /// are `soft` grey.
    static let voices: [Color] = [
        accent,
        dynamic(light: 0xF47230, dark: 0xE76624),
        dynamic(light: 0x00B894, dark: 0x00A888),
        dynamic(light: 0xF2A600, dark: 0xD28E05),
        dynamic(light: 0xEE7FAC, dark: 0xE24D8B),
        dynamic(light: 0x008A17, dark: 0x0AAC23),
        dynamic(light: 0x6A4CE2, dark: 0x9887EF),
        dynamic(light: 0xEC4647, dark: 0xEB6263),
    ]

    #if os(macOS)
    static var pageNSColor: NSColor { nsDynamic(light: 0xF5F5F7, dark: 0x17181B) }
    #endif

    static let barFill = accent

    #if os(macOS)
    private static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: nsDynamic(light: light, dark: dark, lightAlpha: lightAlpha, darkAlpha: darkAlpha))
    }

    private static func nsDynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: isDark ? darkAlpha : lightAlpha
            )
        }
    }
    #else
    private static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: isDark ? darkAlpha : lightAlpha
            )
        })
    }
    #endif
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255
        )
    }
}

enum HomeMetrics {
    /// As wide as the page's content gets, so Home's two cards and row of four tiles show as drawn.
    static let windowSize = CGSize(width: 900, height: 880)
    static let minWindowSize = CGSize(width: 700, height: 520)
    static let maxContentWidth: CGFloat = 900
    static let sideMargin: CGFloat = 24
    static let gap: CGFloat = 12
    static let tileRadius: CGFloat = 22
    static let heroHeight: CGFloat = 262
    static let smallHeight: CGFloat = 125
    static let wideHeight: CGFloat = 160
    /// A tile in a row of four on the Mac.
    static let smallTileHeight: CGFloat = 108
}

/// One row on a grid of equal columns with gaps: each subview takes the number of columns it is given, and all are
/// as tall as the tallest.
struct HomeColumns: Layout {
    var spans: [Int]
    var columns = 6
    var spacing = HomeMetrics.gap

    private func width(of index: Int, in total: CGFloat) -> CGFloat {
        let column = (total - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let span = CGFloat(index < spans.count ? spans[index] : 1)
        return column * span + spacing * (span - 1)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? HomeMetrics.windowSize.width
        let height = subviews.enumerated().map { index, subview in
            subview.sizeThatFits(ProposedViewSize(width: width(of: index, in: total), height: nil)).height
        }.max() ?? 0
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() {
            let width = width(of: index, in: bounds.width)
            subview.place(
                at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
            x += width + spacing
        }
    }
}

/// A tile: a white rounded card.
struct HomeTile<Fill: View, Content: View>: View {
    var height: CGFloat
    var glow: Color = HomePalette.shadow
    @ViewBuilder var fill: Fill
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous)
        content
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
            .background { fill }
            .clipShape(shape)
            .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
            .shadow(color: glow, radius: 10, x: 0, y: 6)
    }
}

extension HomeTile where Fill == Color {
    init(height: CGFloat, @ViewBuilder content: () -> Content) {
        self.init(height: height, fill: { HomePalette.card }, content: content)
    }
}

/// What a tile is about: a small symbol and a word, in the tile's own colour.
struct HomeLabel: View {
    var symbol: String?
    let title: String
    var color = HomePalette.dim

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 12, weight: .bold))
            }
            Text(title).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(color)
    }
}

/// A large figure with its unit beside it.
struct HomeFigure: View {
    let value: String
    var unit: String?
    var size: CGFloat = 32
    var unitColor = HomePalette.dim

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value)
                .font(.system(size: size, weight: .bold))
                .tracking(-size / 32)
                .contentTransition(.numericText())
            if let unit {
                Text(unit).font(.system(size: max(14, size * 0.42), weight: .semibold)).foregroundStyle(unitColor)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// The small note beside whatever the pointer is on, in the line of the first tile and in the year map.
struct HomeTip: View {
    /// A line over the text, such as the day the text is about.
    var title: String?
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let title {
                Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(HomePalette.soft)
            }
            Text(text).font(.system(size: 11.5, weight: title == nil ? .medium : .semibold)).foregroundStyle(HomePalette.ink)
        }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(HomePalette.card)
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
            }
            .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HomePalette.edge, lineWidth: 1) }
            .fixedSize()
    }
}
