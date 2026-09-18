import SwiftUI

/// The app's tokens, mapped onto what iOS already defines.
///
/// This file used to hold a parallel design system: eleven hardcoded hex
/// colours and ten `Font.system(size:)` constants, none of which the platform
/// knew about. Two consequences, and together they were most of why the app
/// looked wrong rather than merely plain.
///
/// Type ran about three points small at every level. Apple's numbers for iOS
/// are explicit — 17pt default, 11pt minimum — and a list row title here was
/// 14pt with 11.5pt metadata underneath. Worse, every size was a literal, so
/// Dynamic Type did nothing at all: the app looked identical at the smallest
/// setting and at AX5, where Body is 53pt.
///
/// Colour was light-mode only. The Color guidance says to supply light and
/// dark variants even for an app that ships in a single appearance, and this
/// one was hand-tuning greys — a `0xE2E2E4` hairline standing in for
/// `separator` — that the system already defines and already adapts for
/// increased-contrast mode.
///
/// So the constants remain, because several hundred call sites use them, but
/// each one now resolves to a system text style or a semantic colour.
///
/// <https://developer.apple.com/design/human-interface-guidelines/typography>
/// <https://developer.apple.com/design/human-interface-guidelines/color>
enum Theme {

    // MARK: - Color

    /// The one accent. It marks something you can tap, and nothing else —
    /// "avoid using the same color to mean different things". It had also been
    /// the colour of section labels and decorative icons, which is why a screen
    /// with two buttons on it read as having nine.
    ///
    /// Half a step deeper than the old 0xFF5A1F in light mode; lifted in dark,
    /// where 0xF2560F goes muddy against black.
    static let primary = Color.dynamic(light: 0xF2560F, dark: 0xFF6B2C)
    static let active = Color.dynamic(light: 0xFF6B1A, dark: 0xFF8340)
    /// Tinted fill behind a selected chip or an icon. Not `primary.opacity`:
    /// a translucent accent over a grouped background picks up the grey.
    static let lightOrange = Color.dynamic(light: 0xFFF6F1, dark: 0x2E1609)

    static let mainText = Color.primary
    static let secondaryText = Color.secondary
    /// Hairline between rows, edge of a container. `separator` is translucent
    /// by design, so content behind it stays faintly visible.
    static let border = Color(uiColor: .separator)
    /// Same job, and the name the fine-scale lists use. Kept as an alias rather
    /// than renamed across forty call sites.
    static let hairline = Color(uiColor: .separator)
    /// Behind a control that is present but unavailable — a disabled button.
    /// Distinct from `separator`, which would be far too faint to read as a fill.
    static let controlFill = Color(uiColor: .systemFill)
    /// A glyph or chevron that is decoration rather than content.
    static let tertiaryText = Color(uiColor: .tertiaryLabel)

    /// The page. `systemGroupedBackground` rather than white, because every
    /// list in this app is a grouped list, and the grouped set is what gives
    /// the white rows something to sit on.
    static let background = Color(uiColor: .systemGroupedBackground)
    /// A row or card inside the page — the second level of the grouped set.
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    /// Inside a `surface` element. Third level.
    static let inset = Color(uiColor: .tertiarySystemGroupedBackground)

    static let success = Color.dynamic(light: 0x22A559, dark: 0x30D158)
    static let mascotInk = Color.dynamic(light: 0x3D1C0C, dark: 0xE8D5C8)
    // Amber rather than the brand orange: a failure has to read as different
    // from every accent on the page, and red would overstate a dropped request.
    static let warning = Color.dynamic(light: 0xB45309, dark: 0xFFB84D)
    static let warningTint = Color.dynamic(light: 0xFEF6E7, dark: 0x2E2210)
    static let labBackground = Color.dynamic(light: 0xFFFCF8, dark: 0x1A1613)

    // MARK: - Metrics

    static let pagePadding: CGFloat = 20
    /// iOS inset-grouped lists use 10. The old 22 is a web radius; at that
    /// curvature a full-width row stops reading as a row.
    static let cardRadius: CGFloat = 12
    static let buttonRadius: CGFloat = 14
    static let cardSpacing: CGFloat = 14
    /// The floor for anything tappable.
    static let tapTarget: CGFloat = 44

    // MARK: - Type
    //
    // All of these are system text styles, so they scale with the reader's
    // Dynamic Type setting and pick up the Bold Text accessibility switch.
    // Nothing here is a fixed point size any more.

    static let pageTitle = Font.largeTitle.weight(.bold)
    static let navTitle = Font.headline
    static let cardTitle = Font.headline
    static let body = Font.body
    static let bodyStrong = Font.body.weight(.medium)
    static let caption = Font.footnote

    // MARK: - List scale
    //
    // Two rules survive from the hand-drawn version, because both were right:
    // a hairline where a fill would do, and whitespace where a border would do.
    // The third — "one step down on every weight" — was the mistake. Stepping
    // down from a scale that was already three points light is how 11.5pt
    // metadata happened.

    /// Minimum, not a fixed height. A row used to be `frame(height: 44)` with
    /// `lineLimit(1)`, which at the larger accessibility sizes clipped the
    /// movement name to a couple of characters. Apple's guidance is the
    /// opposite: let the row grow, and keep truncation to a minimum.
    static let rowMinHeight: CGFloat = 44
    /// Leading glyph in a list row, matching the system's own inset.
    static let rowThumb: CGFloat = 29
    static let chipRadius: CGFloat = 8

    /// Grouped-section header. Footnote, secondary — quiet enough not to
    /// compete with the rows under it, large enough to read.
    static let sectionLabel = Font.footnote
    static let rowTitle = Font.body
    static let rowMeta = Font.footnote
    static let chipLabel = Font.caption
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

    /// A brand colour with both appearances, resolved by the system.
    ///
    /// Written here rather than as a Color Set in the asset catalogue so the
    /// whole palette stays readable in one file — and so a reviewer can see
    /// both values side by side, which is the thing that actually gets
    /// forgotten.
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(
            uiColor: UIColor { traits in
                UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
            }
        )
    }
}

// MARK: - Card

struct CardModifier: ViewModifier {
    var selected = false
    var filled: Color = Theme.surface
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
                // Only a selected card is outlined. An unselected one is
                // already separated from the page by being a lighter fill on
                // the grouped background, so the border was drawing an edge
                // that the colour had already drawn.
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(selected ? Theme.primary : .clear, lineWidth: 1.5)
            )
    }
}

extension View {
    func card(
        selected: Bool = false,
        filled: Color = Theme.surface,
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
