import Foundation

/// How many sets landed on one body part this week.
///
/// A compound lift counts once for every group it lists as primary, so a bench
/// press adds a set to 胸, 肩 and 手臂 alike. That means the rows deliberately
/// sum to more than the week's set count — the bar is scaled against the
/// busiest group rather than the total, so nobody reads a row as a share.
struct MuscleLoad: Hashable, Identifiable {
    let group: MuscleGroup
    let sets: Int

    var id: String { group.rawValue }
}

/// Everything the plan tab reports about the user's history, derived from the
/// finished sessions in storage. Nothing here is a mock number — an empty store
/// produces an honest set of zeros.
struct TrainingStats: Hashable {
    let weeklyDone: Int
    let weeklyTarget: Int
    /// Weekday indexes (0 = Monday) that already have a finished session.
    let completedWeekdays: Set<Int>
    let streakDays: Int
    let totalSessions: Int
    let totalMinutes: Int
    let totalSets: Int
    /// This week's sets, counted once, however many groups each one touched.
    let weeklySets: Int
    /// Busiest group first. Only groups with at least one set appear.
    let muscleLoads: [MuscleLoad]
    /// Named body parts this week never reached, in head-to-toe order.
    let untrainedParts: [MuscleGroup]

    /// Monday-first, matching how the week reads in Chinese.
    static var trainingWeek: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    static let weekdayLabels = ["一", "二", "三", "四", "五", "六", "日"]

    init(sessions: [SessionRecord], weeklyTarget: Int, now: Date = .now) {
        let calendar = Self.trainingWeek
        let finished = sessions.filter { $0.endedAt != nil }
        let week = calendar.dateInterval(of: .weekOfYear, for: now)

        let thisWeek = finished.filter { week?.contains($0.startedAt) ?? false }
        self.weeklyDone = thisWeek.count
        self.weeklyTarget = weeklyTarget
        self.completedWeekdays = Set(
            thisWeek.compactMap { Self.weekdayIndex(of: $0.startedAt, calendar: calendar) }
        )

        let weekLogs = thisWeek.flatMap(\.setLogs)
        self.weeklySets = weekLogs.count
        let loads = Self.muscleLoads(of: weekLogs)
        self.muscleLoads = loads
        let reached = Set(loads.map(\.group))
        self.untrainedParts = MuscleGroup.namedBodyParts.filter { !reached.contains($0) }

        self.totalSessions = finished.count
        self.totalMinutes = finished.reduce(0) { $0 + $1.durationMinutes }
        self.totalSets = finished.reduce(0) { $0 + $1.setLogs.count }
        self.streakDays = Self.streak(
            days: Set(finished.map { calendar.startOfDay(for: $0.startedAt) }),
            calendar: calendar,
            now: now
        )
    }

    // MARK: - Derived

    var weeklyProgress: Double {
        guard weeklyTarget > 0 else { return 0 }
        return min(1, Double(weeklyDone) / Double(weeklyTarget))
    }

    var remainingThisWeek: Int { max(0, weeklyTarget - weeklyDone) }

    /// Header subtitle — praises a finished week rather than showing "还差 0 次".
    var weeklyHeadline: String {
        remainingThisWeek == 0
            ? "本周目标已经完成了"
            : "本周还差 \(remainingThisWeek) 次训练"
    }

    var tiles: [(value: String, label: String)] {
        [
            ("\(streakDays) 天", "连续打卡"),
            ("\(totalSessions) 次", "累计训练"),
            ("\(totalMinutes) 分钟", "累计时长"),
        ]
    }

    /// The longest row, used to scale every bar. Never zero when there is a
    /// row to draw, so the view can divide by it without a guard.
    var heaviestMuscleLoad: Int { muscleLoads.first?.sets ?? 0 }

    // MARK: - Internals

    /// Expands each logged set onto the primary groups of the exercise it
    /// belongs to. Secondary groups are left out — counting a triceps as half a
    /// set is a judgement the review screen has no way to explain, and the
    /// question this answers is "什么练得多", not a volume prescription.
    ///
    /// A log whose exercise is no longer in the catalogue is skipped rather
    /// than bucketed into 其他: a renamed id should read as missing data, not
    /// as a body part.
    private static func muscleLoads(of logs: [SetLogRecord]) -> [MuscleLoad] {
        var counts: [MuscleGroup: Int] = [:]
        for log in logs {
            guard let exercise = ExerciseCatalog.exercise(id: log.exerciseID) else { continue }
            for group in exercise.primaryMuscles where MuscleGroup.volumeBearing.contains(group) {
                counts[group, default: 0] += 1
            }
        }

        // Ties break head-to-toe rather than by rawValue, so 胸 and 背 with
        // four sets each always land in the order the body reads.
        let order = MuscleGroup.volumeBearing
        return counts
            .map { MuscleLoad(group: $0.key, sets: $0.value) }
            .sorted {
                $0.sets == $1.sets
                    ? (order.firstIndex(of: $0.group) ?? 0) < (order.firstIndex(of: $1.group) ?? 0)
                    : $0.sets > $1.sets
            }
    }

    /// 0 = Monday … 6 = Sunday, independent of the device's first weekday.
    private static func weekdayIndex(of date: Date, calendar: Calendar) -> Int? {
        let weekday = calendar.component(.weekday, from: date)  // 1 = Sunday
        return (weekday + 5) % 7
    }

    /// Consecutive days ending today. A rest day today does not break the
    /// streak yet — it only breaks once yesterday is also empty.
    private static func streak(days: Set<Date>, calendar: Calendar, now: Date) -> Int {
        var cursor = calendar.startOfDay(for: now)
        if !days.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else {
                return 0
            }
            cursor = yesterday
        }

        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else {
                break
            }
            cursor = previous
        }
        return count
    }
}
