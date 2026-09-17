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
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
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
