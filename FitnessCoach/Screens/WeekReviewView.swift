import SwiftData
import SwiftUI

/// The review node: what actually happened this week, then what to watch next.
///
/// Every number here is read back from storage. A review that congratulates
/// the user on a week they did not have is worse than no review — it is the
/// moment they learn the app is not paying attention.
struct WeekReviewView: View {
    @Environment(PathProgress.self) private var progress
    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Binding var path: [Route]

    @Query(
        filter: #Predicate<SessionRecord> { $0.endedAt != nil },
        sort: \SessionRecord.startedAt,
        order: .reverse
    )
    private var sessions: [SessionRecord]

    @Query(
        filter: #Predicate<MemoryRecord> { $0.active },
        sort: \MemoryRecord.createdAt,
        order: .reverse
    )
    private var memories: [MemoryRecord]

    private var node: PathNode? {
        TrainingPath.nodes.first { $0.kind == .review }
    }

    private var isDone: Bool {
        guard let node else { return false }
        return progress.isComplete(node)
    }

    private var visibleSessions: [SessionRecord] {
        session.usesDemoData ? sessions : sessions.filter { !$0.isSamplePlan }
    }

    private var stats: TrainingStats {
        TrainingStats(sessions: visibleSessions, weeklyTarget: store?.weeklyTarget ?? 4)
    }

    private var freshMemories: [MemoryRecord] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        return memories.filter { $0.createdAt >= cutoff }
    }

    private var weekNodes: [PathNode] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        return TrainingPath.nodes.filter { node in
            guard let date = progress.completed[node.id] else { return false }
            return date >= cutoff
        }
    }

    var body: some View {
        MobileAppShell {
            PageHeader(title: "这周复盘", style: .navBar, onBack: { path.removeLast() }) {
                EmptyView()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headline
                    nodeSection
                    if !freshMemories.isEmpty { memorySection }
                    nextWeek
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 18)
            }
            .scrollIndicators(.hidden)
        } bottom: {
            PrimaryButton(title: isDone ? "返回路径" : "看完了") {
                if let node, !isDone { progress.markComplete(node.id) }
                path.removeLast()
            }
        }
    }

    // MARK: Sections

    private var headline: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(summaryLine)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.mainText)
                .fixedSize(horizontal: false, vertical: true)

            MetricRow(metrics: stats.tiles)
        }
    }

    /// Says the true thing whichever way the week went. Missing the target is
    /// stated as a fact and not as a failure — the target is a guess the app
    /// made, and someone reading this on a week that fell apart is the person
    /// most likely to close the app for good.
    private var summaryLine: String {
        let done = stats.weeklyDone
        let target = stats.weeklyTarget
        if done == 0 {
            return "这周没有完成的训练。下周从一次开始就够。"
        }
        if done >= target {
            return "这周练了 \(done) 次，达到了 \(target) 次的目标。"
        }
        return "这周练了 \(done) 次，计划是 \(target) 次。"
    }

    private var nodeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("这周走过的节点")
                .font(Theme.cardTitle)
                .foregroundStyle(Theme.mainText)

            if weekNodes.isEmpty {
                Text("这周还没有完成的节点。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                VStack(spacing: 8) {
                    ForEach(weekNodes) { node in
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.primary)
                            Text(node.title)
                                .font(Theme.body)
                                .foregroundStyle(Theme.mainText)
                            Spacer(minLength: 8)
                            Text(node.takeaway)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.surface)
                        )
                    }
                }
            }
        }
    }

    private var memorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("这周教练新记住的")
                .font(Theme.cardTitle)
                .foregroundStyle(Theme.mainText)

            VStack(spacing: 8) {
                ForEach(freshMemories.prefix(4)) { record in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: record.category.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.primary)
                            .frame(width: 18, height: 20)
                        Text(record.text)
                            .font(Theme.body)
                            .foregroundStyle(Theme.mainText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.surface)
                    )
                }
            }
        }
    }

    private var nextWeek: some View {
        MemoryNoteCard(
            title: "下周盯这一个",
            message: nextWeekLine,
            showsMascot: true
        )
    }

    /// One thing, not a list. A review that hands out five focuses hands out
    /// none.
    private var nextWeekLine: String {
        if stats.weeklyDone == 0 {
            return "下周只定一件事：到店一次。到了就算完成，练多久都行。"
        }
        return "下周同样的重量，看能不能比这周多做两次。次数先涨，重量后加。"
    }
}
