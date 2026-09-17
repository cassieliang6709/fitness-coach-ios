import Foundation
import Observation

/// Which path nodes are done, and on which day.
///
/// The date is the whole reason this exists rather than reusing
/// `LabProgress.completedDays`. A streak has to know *when*, and it has to
/// count a rest node the same as an hour of squats — that equivalence is what
/// stops the streak from pushing someone into a fourth session they cannot
/// recover from.
@MainActor
@Observable
final class PathProgress {
    private enum Key {
        static let completed = "vance.path.completed"
    }

    /// Node id → the day it was finished.
    private(set) var completed: [String: Date]

    private let defaults: UserDefaults
    private let calendar = Calendar.current

    init(defaults: UserDefaults = .standard, labProgress: LabProgress? = nil) {
        self.defaults = defaults

        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uitest") {
            defaults.removeObject(forKey: Key.completed)
        }

        let stored = defaults.dictionary(forKey: Key.completed) as? [String: Date] ?? [:]
        completed = stored

        if let labProgress {
            backfill(from: labProgress)
        }
    }

    /// Lessons finished before the path existed still have to read as done.
    ///
    /// Their date is unknowable, so they get `.distantPast` and are excluded
    /// from the streak. Inventing a plausible date would put a number on the
    /// screen that nothing in storage supports.
    private func backfill(from labProgress: LabProgress) {
        var changed = false
        for day in labProgress.completedDays {
            let id = "u0-d\(day)"
            guard completed[id] == nil else { continue }
            completed[id] = .distantPast
            changed = true
        }
        if changed { persist() }
    }

    // MARK: - Reading

    func isComplete(_ node: PathNode) -> Bool { completed[node.id] != nil }

    /// The one node the user is asked to do. First unfinished, in order.
    var current: PathNode? {
        TrainingPath.nodes.first { completed[$0.id] == nil }
    }

    func isUnlocked(_ node: PathNode) -> Bool {
        if completed[node.id] != nil { return true }
        return node.id == current?.id
    }

    var completedCount: Int { completed.count }

    /// Consecutive days ending today or yesterday on which some node was
    /// finished.
    ///
    /// Yesterday counts as still alive so the number does not read as broken
    /// for the whole of today before the user has had a chance to open the app.
    var streak: Int {
        let days = Set(
            completed.values
                .filter { $0 != .distantPast }
                .map { calendar.startOfDay(for: $0) }
        )
        guard !days.isEmpty else { return 0 }

        let today = calendar.startOfDay(for: .now)
        guard
            let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        else { return 0 }

        var cursor = days.contains(today) ? today : yesterday
        guard days.contains(cursor) else { return 0 }

        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor)
            else { break }
            cursor = previous
        }
        return count
    }

    var isStreakSafeToday: Bool {
        completed.values.contains { calendar.isDateInToday($0) }
    }

    // MARK: - Writing

    func markComplete(_ nodeID: String, on date: Date = .now) {
        guard completed[nodeID] == nil || completed[nodeID] == .distantPast else { return }
        completed[nodeID] = date
        persist()
    }

    private func persist() {
        defaults.set(completed, forKey: Key.completed)
    }
}
