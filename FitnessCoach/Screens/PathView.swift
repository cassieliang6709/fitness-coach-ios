import SwiftUI

/// One column, one lit node.
///
/// This replaces the lab home page, which showed a single lesson and a seven
/// dot strip. The strip could say where you were inside the course; it could
/// not say what happens after the course ends, and the course ending with a
/// certificate is exactly why the lab was a dead end. A path does not
/// graduate.
struct PathView: View {
    @Environment(PathProgress.self) private var progress
    @Environment(LabProgress.self) private var labProgress
    @Binding var path: [Route]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                streakCard

                ForEach(TrainingPath.units) { unit in
                    unitSection(unit)
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 4)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("path-home")
    }

    // MARK: Streak

    /// The sentence under the number is doing real work. A streak that can only
    /// be kept by training is a streak that punishes rest, so the page says out
    /// loud that it is not one.
    private var streakCard: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.primary)
                    Text("连胜 \(progress.streak) 天")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.mainText)
                }
                Text(
                    progress.isStreakSafeToday
                        ? "今天的节点已完成。"
                        : "休息日完成节点也算，不用为了火苗硬练。"
                )
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Mascot(pose: progress.isStreakSafeToday ? .celebration : .point, size: 46)
        }
        .card(filled: Theme.lightOrange)
    }

    // MARK: Units

    private func unitSection(_ unit: PathUnit) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(unit.title)
                    .font(Theme.cardTitle)
                    .foregroundStyle(Theme.mainText)
                Text(unit.subtitle)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 0) {
                ForEach(Array(unit.nodes.enumerated()), id: \.element.id) { index, node in
                    PathNodeRow(
                        node: node,
                        ordinal: index + 1,
                        state: state(of: node),
                        isLast: index == unit.nodes.count - 1
                    ) {
                        open(node)
                    }
                }
            }
        }
    }

    private func state(of node: PathNode) -> PathNodeRow.State {
        if progress.isComplete(node) { return .done }
        if progress.isUnlocked(node) { return .current }
        return .locked
    }

    // MARK: Routing

    /// `Route.opening` decides everything except one case: Day 7 is where the
    /// course is assembled, and once it is done the same node should show the
    /// license rather than send the user back through the assembly.
    private func open(_ node: PathNode) {
        if node.kind == .lesson(day: 7), labProgress.isCourseComplete {
            path.append(.labLicense)
        } else {
            path.append(.opening(node))
        }
    }
}

// MARK: - Row

/// One node on the line. The connector is drawn by the row above it so the
/// line never outruns the last node.
struct PathNodeRow: View {
    enum State { case done, current, locked }

    let node: PathNode
    let ordinal: Int
    let state: State
    let isLast: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                marker
                if !isLast {
                    Rectangle()
                        .fill(state == .done ? Theme.primary.opacity(0.35) : Theme.border)
                        .frame(width: 2)
                        .frame(minHeight: 18)
                }
            }
            .frame(width: 32)

            content
                .padding(.bottom, isLast ? 0 : 12)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard state != .locked else { return }
            action()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(state == .locked ? [] : .isButton)
    }

    private var marker: some View {
        ZStack {
            Circle()
                .fill(markerFill)
                .frame(width: 32, height: 32)
            if state == .done {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            } else if state == .locked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Text("\(ordinal)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .overlay {
            if state == .current {
                Circle()
                    .strokeBorder(Theme.primary.opacity(0.28), lineWidth: 4)
                    .frame(width: 42, height: 42)
            }
        }
    }

    private var markerFill: Color {
        switch state {
        case .done: return Theme.primary.opacity(0.55)
        case .current: return Theme.primary
        case .locked: return Theme.border
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .current:
            VStack(alignment: .leading, spacing: 8) {
                Label(kindLabel, systemImage: kindSymbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.primary)

                Text(node.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.mainText)
                    .fixedSize(horizontal: false, vertical: true)

                Text(node.detail)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().padding(.vertical, 2)

                labelled("要多久", node.duration)
                labelled("会学会", node.takeaway)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(selected: true)

        case .done, .locked:
            VStack(alignment: .leading, spacing: 3) {
                Text(node.title)
                    .font(Theme.bodyStrong)
                    .foregroundStyle(state == .locked ? Theme.secondaryText : Theme.mainText)
                Text(state == .done ? "已完成 · \(node.takeaway)" : node.duration)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 5)
        }
    }

    private func labelled(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 44, alignment: .leading)
            Text(value)
                .font(Theme.body)
                .foregroundStyle(Theme.mainText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var kindLabel: String {
        switch node.kind {
        case .lesson: return "今天 · 到店学习"
        case .training: return "今天 · 训练"
        case .knowledge: return "今天 · 理解"
        case .review: return "今天 · 复盘"
        case .rest: return "今天 · 留白"
        }
    }

    private var kindSymbol: String {
        switch node.kind {
        case .lesson: return "flask.fill"
        case .training: return "figure.strengthtraining.traditional"
        case .knowledge: return "book.fill"
        case .review: return "calendar"
        case .rest: return "moon.zzz.fill"
        }
    }
}
