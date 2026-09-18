import SwiftUI

/// The page's navigation bar — now the system's, not a drawing of one.
///
/// This used to render a title, an optional subtitle and a chevron in a grey
/// circle as ordinary content at the top of the page, with every screen calling
/// `.toolbar(.hidden, for: .navigationBar)` to get the real navigation bar out
/// of the way. Everything that came free was given up in the process: the large
/// title collapsing as you scroll, the Liquid Glass scroll edge effect, the
/// back-swipe, long-pressing back to see the stack, and VoiceOver's navigation
/// rotor.
///
/// So the type is still a view and every call site is unchanged, but it draws
/// nothing. It carries `navigationTitle` and `toolbar` instead, which SwiftUI
/// propagates up to the enclosing `NavigationStack` from anywhere inside the
/// destination.
///
/// <https://developer.apple.com/design/human-interface-guidelines/layout>
struct PageHeader<Trailing: View>: View {
    enum Style {
        /// Root of a stack: large title that shrinks into the bar on scroll.
        case large
        /// A pushed screen: inline title beside the back button.
        case navBar
    }

    let title: String
    /// Read back under the title. Rendered as content rather than as a
    /// navigation subtitle because `navigationSubtitle` is iOS 26 and this app
    /// still supports 17, and one layout on every version beats two.
    var subtitle: String?
    var style: Style = .large
    var onBack: (() -> Void)?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        // Anchored on a real (if empty) view rather than a bare `Group`: with
        // no subtitle the group renders nothing, and SwiftUI drops the
        // navigation modifiers attached to a view that produces no content —
        // which showed up as a screen with a back button and no title at all.
        VStack(spacing: 0) {
            Color.clear.frame(height: 0)

            if let subtitle {
                Text(subtitle)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.bottom, 6)
                    .transition(.opacity)
                    .id(subtitle)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(style == .large ? .large : .inline)
        // The system back button would do the right thing on most of these
        // screens, but not all: leaving a workout has to ask first. Rather than
        // have two kinds of back button, every screen that passes `onBack` gets
        // its own leading item, which still renders as the platform chevron.
        .navigationBarBackButtonHidden(onBack != nil)
        .toolbar {
            if let onBack {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.backward")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("返回")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                trailing
            }
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        style: Style = .large,
        onBack: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            style: style,
            onBack: onBack,
            trailing: { EmptyView() }
        )
    }
}

/// 44pt tap target with a light-surface backing.
///
/// Only used inside content now. In the navigation bar the toolbar supplies the
/// hit area and the material, so a button there needs neither the circle nor
/// the fixed frame.
struct IconButton: View {
    let symbol: String
    var tint: Color = Theme.mainText
    var background: Color = Theme.surface
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: Theme.tapTarget, height: Theme.tapTarget)
                .background(Circle().fill(background))
        }
        .buttonStyle(.plain)
    }
}
