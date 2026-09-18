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

// The floating capsule that used to live here is gone. It was two capsules
// inside a capsule with a sliding matched-geometry pill, and it cost the app
// everything the real tab bar provides: the Liquid Glass material, the badge
// API, the minimise-on-scroll behaviour, the selected-tab accessibility trait
// the system sets for you, and the reselect-to-pop-to-root gesture people
// already know. `HomeView` uses a `TabView` now.
//
// <https://developer.apple.com/design/human-interface-guidelines/tab-bars>
