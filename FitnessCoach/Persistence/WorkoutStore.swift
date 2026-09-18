import Foundation
import SwiftData

/// Thin facade over SwiftData so views and `WorkoutSession` never touch
/// `ModelContext` directly — and so swapping local storage for a synced
/// backend later is one file, not fifty call sites.
@MainActor
final class WorkoutStore {

    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Container

    static let schema = Schema([
        MemoryRecord.self,
        ProfileRecord.self,
        SessionRecord.self,
        SetLogRecord.self,
    ])

    /// In-memory containers keep UI tests isolated from the user's real data.
    static func makeContainer(inMemory: Bool) -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            // Storage is unusable (corrupt store, no disk). Fall back to memory
            // rather than refusing to launch.
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: fallback)
        }
    }

    // MARK: - Profile

    /// A profile row means the welcome flow has been completed. No row means a
    /// brand new user, and the app opens on onboarding.
    var hasProfile: Bool {
        (try? context.fetchCount(FetchDescriptor<ProfileRecord>())) ?? 0 > 0
    }

    private func profileRecord() -> ProfileRecord? {
        let singletonID = ProfileRecord.singletonID
        let descriptor = FetchDescriptor<ProfileRecord>(
            predicate: #Predicate { $0.id == singletonID }
        )
        return try? context.fetch(descriptor).first
    }

    func profile() -> UserProfile? { profileRecord()?.asProfile }

    /// Read from the stored column rather than from `UserProfile`, which
    /// derives it from the goal — 减脂 means five sessions a week whatever the
    /// user said. That guess is only good until they tell us otherwise, and
    /// Day 1 of the lab asks them directly. Someone who answered 「每周 2 次」
    /// and is shown a ring counting to five has not been given a target, they
    /// have been told every week that they are behind.
    var weeklyTarget: Int { profileRecord()?.weeklyTarget ?? 4 }

    func updateWeeklyTarget(_ sessions: Int) {
        guard let existing = profileRecord(), existing.weeklyTarget != sessions else { return }
        existing.weeklyTarget = sessions
        existing.updatedAt = .now
        save()
    }

    /// Persist a tone change made after onboarding, so the picker on the plan
    /// tab survives a relaunch instead of snapping back to the welcome answer.
    func updateStyle(_ style: AIStyle) {
        guard let existing = profileRecord(), existing.aiStyleRaw != style.rawValue else { return }
        existing.aiStyleRaw = style.rawValue
        save()
    }

    /// Closes the welcome flow: stores the answers and turns each one into a
    /// memory chip, so the coach starts already knowing this user.
    func completeOnboarding(_ profile: UserProfile) {
        if let existing = profileRecord() {
            existing.apply(profile)
        } else {
            context.insert(ProfileRecord(profile: profile))
        }

        for memory in profile.seedMemories {
            upsertMemory(
                id: memory.id,
                category: memory.category,
                text: memory.text,
                sourceSessionID: nil
            )
        }
        save()
    }

    /// Change the goal, venue or body conditions after onboarding.
    ///
    /// Two things the welcome flow never has to think about:
    ///
    /// A dropped condition has to switch its memory off. Otherwise unticking
    /// 膝盖 changes the summary line and nothing else — the coach goes on
    /// avoiding squats forever, because the chip that told it to is still there.
    ///
    /// And the weekly target survives unless it was only ever the goal's guess.
    /// `UserProfile.weeklyTarget` derives from the goal, but Day 1 of the lab
    /// asks the user directly. Someone who said 「每周 2 次」 and then switches
    /// their goal to 增肌 has not agreed to train four times a week.
    func updateProfile(_ profile: UserProfile) {
        guard let existing = profileRecord() else {
            completeOnboarding(profile)
            return
        }

        let previous = existing.asProfile
        // Customised means: not equal to what the old goal would have guessed.
        let storedTarget = existing.weeklyTarget
        let targetWasCustomised = storedTarget != previous.weeklyTarget

        existing.apply(profile)
        if targetWasCustomised {
            existing.weeklyTarget = storedTarget
        }

        let dropped = Set(previous.conditions).subtracting(profile.conditions)
        for condition in dropped {
            setMemory(id: "mem-\(condition.rawValue)", active: false)
        }

        // The gym's equipment is one memory now. Retire the per-item ones an
        // older build wrote — a store already carrying twenty of them would
        // otherwise keep them all active forever, including the machines the
        // user has since unticked.
        for name in previous.equipment {
            setMemory(id: "mem-equipment-\(name)", active: false)
        }
        if profile.equipment.isEmpty {
            setMemory(id: "mem-equipment", active: false)
        }

        for memory in profile.seedMemories {
            upsertMemory(
                id: memory.id,
                category: memory.category,
                text: memory.text,
                sourceSessionID: nil
            )
        }
        save()
    }

    /// Demo / UI-test shortcut: a finished profile plus the baseline memories,
    /// so deep links can skip straight past the welcome flow.
    func seedDemoProfileIfNeeded() {
        guard !hasProfile else { return }
        completeOnboarding(
            UserProfile(goal: .fatLoss, venue: .gym, conditions: [.knee], style: .practical)
        )
        for memory in MockData.memories {
            upsertMemory(
                id: memory.id,
                category: memory.category,
                text: memory.text,
                sourceSessionID: nil
            )
        }
    }

    // MARK: - Memories

    func activeMemories() -> [MemoryRecord] {
        let descriptor = FetchDescriptor<MemoryRecord>(
            predicate: #Predicate { $0.active },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        return fetch(descriptor, describing: "activeMemories")
    }

    /// Every memory, including the ones switched off, oldest first.
    ///
    /// The profile page needs the inactive rows too: turning a memory off has
    /// to be visibly undoable, or the switch is a delete button wearing a
    /// friendlier label.
    func allMemories() -> [MemoryRecord] {
        let descriptor = FetchDescriptor<MemoryRecord>(
            sortBy: [SortDescriptor(\.createdAt)]
        )
        return fetch(descriptor, describing: "allMemories")
    }

    /// Switch a memory off without deleting it.
    ///
    /// A wrong memory costs more than a missing one — it keeps shaping every
    /// plan until something contradicts it, and the user is the only one who
    /// can tell that the coach misheard. Keeping the row means `upsertMemory`
    /// can switch it back on if the same thing is observed again.
    func setMemory(id: String, active: Bool) {
        let descriptor = FetchDescriptor<MemoryRecord>(predicate: #Predicate { $0.id == id })
        guard let existing = try? context.fetch(descriptor).first, existing.active != active
        else { return }
        existing.active = active
        existing.updatedAt = .now
        save()
    }

    /// Upserts by id so a repeated observation updates rather than piles up.
    func upsertMemory(
        id: String,
        category: MemoryCategory,
        text: String,
        sourceSessionID: String?
    ) {
        let descriptor = FetchDescriptor<MemoryRecord>(predicate: #Predicate { $0.id == id })
        if let existing = try? context.fetch(descriptor).first {
            existing.text = text
            existing.updatedAt = .now
            existing.active = true
            existing.sourceSessionID = sourceSessionID
        } else {
            context.insert(
                MemoryRecord(
                    id: id,
                    category: category,
                    text: text,
                    sourceSessionID: sourceSessionID
                )
            )
        }
        save()
    }

    // MARK: - Sessions

    func createSession(
        plan: WorkoutPlan,
        aiStyle: AIStyle,
        plannedSetCount: Int,
        cardioTargetMinutes: Int
    ) -> SessionRecord {
        let record = SessionRecord(
            planID: plan.id,
            planTitle: plan.title,
            aiStyle: aiStyle,
            plannedSetCount: plannedSetCount,
            cardioTargetMinutes: cardioTargetMinutes
        )
        context.insert(record)
        save()
        return record
    }

    /// The weight the user last logged for this movement.
    ///
    /// `SetLogRecord.weight` has existed since the first schema and nothing
    /// ever read it back, which is why history could say "you trained" but
    /// never "you used 12kg last time". A number you cannot read back is a
    /// number that was not worth typing.
    ///
    /// `excluding` skips the session in progress: mid-workout the useful
    /// comparison is the last *other* time, not the set you just logged.
    func lastWeight(forExerciseID id: String, excluding sessionID: String? = nil) -> WeightHistory? {
        var descriptor = FetchDescriptor<SetLogRecord>(
            predicate: #Predicate { $0.exerciseID == id },
            sortBy: [SortDescriptor(\.completedAt, order: .reverse)]
        )
        // Weight is optional and the session is a relationship; neither filters
        // cleanly inside #Predicate, so the narrowing happens here. The
        // exerciseID predicate already keeps this to a handful of rows.
        descriptor.fetchLimit = 60

        guard let logs = try? context.fetch(descriptor) else { return nil }
        for log in logs {
            guard let weight = log.weight, weight > 0 else { continue }
            if let sessionID, log.session?.id == sessionID { continue }
            return WeightHistory(weight: weight, reps: log.reps, at: log.completedAt)
        }
        return nil
    }

    func log(
        set setNumber: Int,
        of exercise: Exercise,
        weight: Double?,
        to session: SessionRecord
    ) {
        let log = SetLogRecord(
            exerciseID: exercise.id,
            exerciseName: exercise.name,
            setNumber: setNumber,
            reps: exercise.reps,
            weight: weight
        )
        log.session = session
        context.insert(log)
        save()
    }

    func finish(_ session: SessionRecord, adjustments: Int, cardioSeconds: Int) {
        session.endedAt = .now
        session.adjustmentCount = adjustments
        session.cardioSeconds = cardioSeconds
        save()
    }

    func recentSessions(limit: Int = 10) -> [SessionRecord] {
        var descriptor = FetchDescriptor<SessionRecord>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return fetch(descriptor, describing: "recentSessions")
    }

    /// Compact, factual context for questions such as "上次练得怎么样".
    /// The coach gets only finished sessions; an empty store stays empty.
    /// What the coach is told about previous sessions.
    ///
    /// The loads are the point. Without them the coach can only give generic
    /// advice — it cannot say "你上次面拉 12kg 做了 15 次，今天试 14"— and a
    /// training partner who does not remember what you lifted is not much
    /// better than a recording.
    func recentSessionSummaries(limit: Int = 3) -> [String] {
        recentSessions(limit: max(limit * 2, limit)).filter { !$0.isSamplePlan }.prefix(limit).map {
            session in
            let date = session.startedAt.formatted(
                .dateTime.year().month(.defaultDigits).day(.defaultDigits))
            var line =
                "\(date)：\(session.planTitle)，\(session.durationMinutes) 分钟，完成度 \(session.completionPercent)%，实际完成 \(session.setLogs.count) 组"
            let loads = Self.loadSummary(of: session)
            if !loads.isEmpty { line += "（\(loads)）" }
            return line
        }
    }

    /// "哑铃卧推 12kg、坐姿推胸 20kg" — the heaviest set logged per movement,
    /// capped so a six-movement session does not crowd out the memories that
    /// share the same prompt budget.
    private static func loadSummary(of session: SessionRecord) -> String {
        var heaviest: [String: (name: String, weight: Double)] = [:]
        for log in session.setLogs {
            guard let weight = log.weight, weight > 0 else { continue }
            if let existing = heaviest[log.exerciseID], existing.weight >= weight { continue }
            heaviest[log.exerciseID] = (log.exerciseName, weight)
        }
        return heaviest.values
            .sorted { $0.weight > $1.weight }
            .prefix(4)
            .map { "\($0.name) \(Format.kg($0.weight))" }
            .joined(separator: "、")
    }

    /// Deletes everything. Used by UI tests and the debug reset.
    func wipe() {
        try? context.delete(model: SetLogRecord.self)
        try? context.delete(model: SessionRecord.self)
        try? context.delete(model: MemoryRecord.self)
        try? context.delete(model: ProfileRecord.self)
        save()
    }

    // MARK: - Internals

    /// Reads that callers treat as "nothing stored".
    ///
    /// The empty fallback stays — a screen cannot do anything useful with a
    /// thrown error — but it no longer happens silently. The two outcomes are
    /// indistinguishable to every caller, and one of them means the coach is
    /// about to be told this user has no injuries.
    private func fetch<T>(
        _ descriptor: FetchDescriptor<T>,
        describing label: String
    ) -> [T] {
        do {
            return try context.fetch(descriptor)
        } catch {
            CoachLog.store.error("\(label) fetch failed: \(error)")
            return []
        }
    }

    private func save() {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            // Every mutation on this type funnels through here, so a swallowed
            // failure is a logged workout the user will never see again.
            CoachLog.store.error("save failed: \(error)")
        }
    }
}
