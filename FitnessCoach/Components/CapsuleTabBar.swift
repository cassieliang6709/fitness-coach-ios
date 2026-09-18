import SwiftUI

/// The app's two homes, split by time rather than by feature.
///
/// 今天 is what you open standing in front of a rack; 我的计划 is what you open
/// sitting down. The previous three tabs (对话 / 路径 / 抽动作) were three
/// features, and two of them answered the same question — "what do I do now" —
/// which is why the bar never told you where to go. 对话 became the voice bar
/// inside a workout, 抽动作 became the recommendation grid on 今天, and 路径
/// became three lessons filed under 我的计划.
enum HomeTab: String, CaseIterable, Identifiable, Hashable {
    case today
    case plans

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return "今天"
        case .plans: return "我的计划"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "flame.fill"
        case .plans: return "list.bullet.rectangle.fill"
        }
    }
}

/// Floating pill navigation. Two capsules inside one capsule — the selected
/// one slides rather than cross-fades, so the switch reads as one control.
struct CapsuleTabBar: View {
    @Binding var selection: HomeTab

    @Namespace private var indicator

    var body: some View {
        HStack(spacing: 4) {
            ForEach(HomeTab.allCases) { tab in
                Button {
                    guard selection != tab else { return }
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        selection = tab
                    }
                } label: {
                    segment(for: tab)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(selection == tab ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(3)
        .background(
            Capsule(style: .continuous)
                .fill(Theme.background)
                .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        )
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
    }

    /// `minWidth` rather than `maxWidth: .infinity`: the bar stays a compact
    /// floating pill instead of stretching edge to edge, but both halves are
    /// the same width. Sized by their own labels the pill changed width as it
    /// slid, which read as two controls rather than one.
    @ViewBuilder
    private func segment(for tab: HomeTab) -> some View {
        let active: Bool = selection == tab
        let tint: Color = active ? .white : Theme.secondaryText

        HStack(spacing: 5) {
            Image(systemName: tab.symbol)
                .font(.system(size: 12.5, weight: .medium))
            Text(tab.label)
                .font(.system(size: 14, weight: active ? .semibold : .medium))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 12)
        .frame(minWidth: 104)
        .frame(height: 40)
        .background {
            if active {
                Capsule(style: .continuous)
                    .fill(Theme.primary)
                    .matchedGeometryEffect(id: "tab-pill", in: indicator)
            }
        }
        .contentShape(Capsule(style: .continuous))
    }
}

#Preview {
    @Previewable @State var tab = HomeTab.today
    return CapsuleTabBar(selection: $tab).padding()
}
