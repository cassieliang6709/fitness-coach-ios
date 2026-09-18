import SwiftUI

/// Page scaffold: white canvas, page-level padding constant, fade-in on entry,
/// and an optional pinned bottom bar for the single primary CTA.
struct MobileAppShell<Content: View, Bottom: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var bottom: Bottom

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                // Wrapped in its own stack: a frame applied straight to the
                // ViewBuilder tuple would stretch every child, not the group.
                VStack(spacing: 0) {
                    content
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                bottom
            }
        }
        .fadeIn()
        // The navigation bar is no longer hidden. Every screen used to turn it
        // off and draw its own; `PageHeader` now configures the real one, which
        // is where the large title, the scroll edge effect and the back-swipe
        // come from.
    }
}

extension MobileAppShell where Bottom == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(content: content, bottom: { EmptyView() })
    }
}

/// Scrolling body for a page inside `MobileAppShell`.
///
/// Content shorter than the container is laid out inside the container's own
/// height, so `placement` decides where the slack goes. A list belongs under
/// the header it was introduced by, so `.top` is the default; `.center` suits a
/// page with no list to read down, such as an intro. Content taller than the
/// container exceeds `minHeight` and scrolls either way.
struct PageScroll<Content: View>: View {
    var placement: Alignment = .top
    var alignment: HorizontalAlignment = .leading
    var spacing: CGFloat = Theme.cardSpacing
    var topPadding: CGFloat = 16
    var bottomPadding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: alignment, spacing: spacing) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, topPadding)
                .padding(.bottom, bottomPadding)
                .frame(minHeight: geometry.size.height, alignment: placement)
            }
            .scrollIndicators(.hidden)
        }
    }
}

// MARK: - Fine list

/// Section label above a fine list. Tertiary and wide-tracked, with the count
/// or the action pushed to the trailing edge.
struct FineLabel<Trailing: View>: View {
    let text: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(Theme.sectionLabel)
                .tracking(0.6)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension FineLabel where Trailing == EmptyView {
    init(_ text: String) {
        self.init(text: text, trailing: { EmptyView() })
    }
}

/// Trailing detail for a `FineLabel` — a count, not a button.
struct FineDetail: View {
    let text: String
    var tint: Color = Theme.secondaryText

    var body: some View {
        Text(text)
            .font(Theme.rowMeta)
            .foregroundStyle(tint)
    }
}

/// One section of an inset-grouped list.
///
/// Draws what `List(.insetGrouped)` draws: rows on `secondarySystemGrouped`
/// over the page's `systemGrouped`, corner-rounded as a block, separators
/// inset to the text rather than run edge to edge.
///
/// Not an actual `List`, because every screen here puts its list inside a
/// `PageScroll` alongside other content, and a `List` cannot nest in a
/// `ScrollView`. The screens whose entire body is a list — the equipment
/// checklist, the exercise library — use the real thing.
struct FineList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(Theme.surface)
        // Clipped by the container rather than rounded per row: a selected
        // row's tint used to square off the group's top corner, because the
        // fill had its own smaller radius inside the card's.
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

/// One line in a fine list: optional artwork, a title, a subtitle, and a
/// trailing value. No fill, no corner radius, no border — the hairline above
/// it is the only thing separating it from its neighbour.
struct FineRow<Leading: View, Trailing: View>: View {
    var selected = false
    /// Suppressed on the first row of a list.
    var showsDivider = true
    @ViewBuilder var leading: Leading
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            if showsDivider && !selected {
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 0.5)
                    // Inset to where the text starts, the way a system list
                    // separator is. Run full width it boxes the row in; inset
                    // it reads as a break between two lines of one thing.
                    .padding(.leading, Theme.rowThumb + 10)
            }

            HStack(spacing: 10) {
                leading
                    .frame(width: Theme.rowThumb, height: Theme.rowThumb)
                    // Decoration. Combined into one element, the row otherwise
                    // read as "臀桥动作示意图, 臀桥, 瑜伽垫…" — the picture's
                    // own label ahead of the title it illustrates.
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(Theme.rowTitle)
                        .foregroundStyle(Theme.mainText)
                    if let subtitle {
                        Text(subtitle)
                            .font(Theme.rowMeta)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                // Was `lineLimit(1)` on both lines inside a `frame(height: 44)`.
                // At 17pt that already crowds a two-part subtitle, and at the
                // larger accessibility sizes it clipped 坐姿绳索划船 to three
                // characters — the exact failure the Typography guidance calls
                // out. The row grows instead.
                .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 8)

                trailing
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(minHeight: Theme.rowMinHeight)
            .background(selected ? Theme.lightOrange : .clear)
        }
        // Without this the hit area of a row inside a Button grew past the
        // row's own bounds, so tapping the first row in a list could fire the
        // second row's action.
        .contentShape(Rectangle())
        // One element per row rather than four loose fragments: VoiceOver reads
        // the row as a sentence, and the reported frame matches what is drawn —
        // which it did not before, so an automated tap on the first row landed
        // on the second.
        .accessibilityElement(children: .combine)
    }
}

extension FineRow where Trailing == EmptyView {
    init(
        selected: Bool = false,
        showsDivider: Bool = true,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder leading: () -> Leading
    ) {
        self.init(
            selected: selected,
            showsDivider: showsDivider,
            leading: leading,
            title: title,
            subtitle: subtitle,
            trailing: { EmptyView() }
        )
    }
}

/// The chevron a pushed row ends with. Tertiary and small — it marks the row
/// as tappable without being the thing you look at.
struct FineChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.tertiaryText)
    }
}

/// Hairline-outlined pill. Filled chips in a row of four read as four buttons.
struct FineChip: View {
    let text: String
    var selected = false

    var body: some View {
        Text(text)
            .font(Theme.chipLabel)
            .foregroundStyle(
                selected ? Color.dynamic(light: 0x9A4A1C, dark: 0xFFB08A) : Theme.secondaryText
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                    .fill(selected ? Theme.lightOrange : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                    .strokeBorder(selected ? Theme.lightOrange : Theme.hairline, lineWidth: 1)
            )
    }
}

/// A quiet strip for state the user should notice once: a generation failure,
/// a note about the plan. Tinted, no border, no icon chrome.
struct FineNotice: View {
    enum Kind { case info, warning, good }

    let text: String
    var kind: Kind = .info
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text)
                .font(Theme.rowMeta)
                .foregroundStyle(foreground)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 6)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(foreground)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(background)
        )
    }

    private var foreground: Color {
        switch kind {
        case .info: return Theme.secondaryText
        case .warning: return Color.dynamic(light: 0x7A5418, dark: 0xF0C479)
        case .good: return Color.dynamic(light: 0x2C6B45, dark: 0x7FD9A3)
        }
    }

    private var background: Color {
        switch kind {
        case .info: return Theme.surface
        case .warning: return Color.dynamic(light: 0xFDF8EE, dark: 0x2B2214)
        case .good: return Color.dynamic(light: 0xF1F8F3, dark: 0x142219)
        }
    }
}

/// Bottom container for the page's one strong action.
struct BottomBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Divider().overlay(Theme.border)
            content
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 12)
                .padding(.bottom, 8)
        }
        .background(Theme.background)
    }
}
