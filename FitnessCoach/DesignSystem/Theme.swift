import SwiftUI

enum Theme {

    // MARK: - Color

    // Half a step deeper than the old 0xFF5A1F. At small sizes — a 10pt chip
    // label, a 1pt rule — the brighter orange loses its edge against white.
    static let primary = Color(hex: 0xF2560F)
    static let active = Color(hex: 0xFF6B1A)
    static let lightOrange = Color(hex: 0xFFF6F1)
    static let mainText = Color(hex: 0x171717)
    static let secondaryText = Color(hex: 0x71717A)
    static let border = Color(hex: 0xECECEC)
    static let background = Color(hex: 0xFFFFFF)
    static let surface = Color(hex: 0xFAFAFA)
    static let success = Color(hex: 0x22A559)
    static let mascotInk = Color(hex: 0x3D1C0C)
    // Amber rather than the brand orange: a failure has to read as different
    // from every accent on the page, and red would overstate a dropped request.
    static let warning = Color(hex: 0xB45309)
    static let warningTint = Color(hex: 0xFEF6E7)
    static let labBackground = Color(hex: 0xFFFCF8)

    // MARK: - Metrics

    static let pagePadding: CGFloat = 20
    static let cardRadius: CGFloat = 22
    static let buttonRadius: CGFloat = 22
    static let cardSpacing: CGFloat = 14
    static let tapTarget: CGFloat = 44

    // MARK: - Type

    static let pageTitle = Font.system(size: 28, weight: .bold)
    static let navTitle = Font.system(size: 18, weight: .semibold)
    static let cardTitle = Font.system(size: 17, weight: .semibold)
    static let body = Font.system(size: 15)
    static let bodyStrong = Font.system(size: 15, weight: .medium)
    static let caption = Font.system(size: 13)

    // MARK: - Fine scale
    //
    // Three rules, and they are the whole difference between the old screens
    // and these:
    //
    //   1. A hairline where a fill would do. A list of filled rounded blocks
    //      reads as heavy no matter how small the type is — seven or eight
    //      grey bricks stacked is what made the old pages look coarse.
    //   2. Whitespace where a border would do.
    //   3. One step down on every weight.

    /// Lighter than `border`: this is a divider inside a list, not the edge of
    /// a container. At `border` weight a five-row list looks like a table —
    /// but at 0xF0F0F1 it disappeared on a bright screen, so it sits one step
    /// darker than the first attempt.
    static let hairline = Color(hex: 0xE2E2E4)

    static let rowHeight: CGFloat = 44
    static let rowThumb: CGFloat = 30
    static let chipRadius: CGFloat = 5

    /// Uppercase-ish section label: small, tertiary, wide-tracked. Loud section
    /// titles compete with the content under them for the same attention.
    static let sectionLabel = Font.system(size: 11, weight: .semibold)
    static let rowTitle = Font.system(size: 14, weight: .medium)
    static let rowMeta = Font.system(size: 11.5)
    static let chipLabel = Font.system(size: 11)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

// MARK: - Card

struct CardModifier: ViewModifier {
    var selected = false
    var filled: Color = Theme.background
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(filled)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(
                        selected ? Theme.primary : Theme.border,
                        lineWidth: selected ? 1.5 : 1
                    )
            )
            .shadow(color: .black.opacity(0.03), radius: 6, y: 2)
    }
}

extension View {
    func card(
        selected: Bool = false,
        filled: Color = Theme.background,
        padding: CGFloat = 16
    ) -> some View {
        modifier(CardModifier(selected: selected, filled: filled, padding: padding))
    }

    /// Page-transition fade-in.
    func fadeIn() -> some View {
        modifier(FadeInModifier())
    }
}

private struct FadeInModifier: ViewModifier {
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .animation(.easeOut(duration: 0.25), value: visible)
            .onAppear { visible = true }
    }
}
