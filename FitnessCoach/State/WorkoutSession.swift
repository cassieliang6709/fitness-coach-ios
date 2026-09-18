import Foundation
import Observation

/// Single source of truth for one training session: plan, phase machine, live
/// numbers and the two coaching threads.
///
/// Progress is tracked per exercise *and* per set — the review reports only
/// what was actually logged, never what was merely planned.
@MainActor
@Observable
final class WorkoutSession {

    // MARK: - Plan & preferences

    private(set) var plan = WorkoutPlan(id: "unavailable", title: "还没有可用计划")
    /// True for a cached or server-backed plan. When the live service is
    /// configured, the sample plan is never presented as the user's plan.
    private(set) var hasGeneratedPlan = false
    /// Fetching the stored plan is still a plain request. Generating one is a
    /// coach turn, so its progress and its failure live on the thread — these
    /// two read as one state to the pages so there is no second copy to drift.
    private(set) var isFetchingPlan = false
    private(set) var fetchError: String?

    var isPlanLoading: Bool { isFetchingPlan || daily.isGeneratingPlan }
    var planError: String? { fetchError ?? daily.planFailure }
    private(set) var exerciseCatalog: [ExerciseCatalogItem] = []
    private(set) var isCatalogLoading = false
    private(set) var catalogError: String?

    var usesLivePlanService: Bool { api != nil }
    var usesDemoData: Bool { isDemoMode }
    var canStartWorkout: Bool { hasGeneratedPlan }

    var aiStyle: AIStyle = .practical {
        didSet {
            daily.style = aiStyle
            strength.style = aiStyle
            cardio.style = aiStyle
            // Writes through so the plan tab's picker outlives the launch. The
            // store no-ops when the value is unchanged, which covers the
            // assignment in `init` that only reads the stored style back.
            store.updateStyle(aiStyle)
        }
    }

    // MARK: - Phase

    private(set) var phase: WorkoutPhase = .planning

    // MARK: - Strength progress

    var exercises: [Exercise] { plan.strengthExercises }

    private(set) var exerciseIndex = 0
    private(set) var currentSet = 1
    /// Coach-driven weight changes, keyed by exercise id.
    private(set) var weightOverrides: [String: Double] = [:]
    /// Coach-driven exercise substitutions, keyed by the original exercise id.
    private(set) var swappedExercises: [String: String] = [:]
    /// Every set the user actually finished.
    private(set) var completedSets: [CompletedSet] = []
    private(set) var restRemaining = 0
    private(set) var justCompletedSet = false

    var currentExercise: Exercise {
        exercises[min(exerciseIndex, exercises.count - 1)]
    }

    /// What the card shows — the substitution if the coach made one.
    var currentExerciseName: String {
        swappedExercises[currentExercise.id] ?? currentExercise.name
    }

    var currentWeight: Double? {
        weightOverrides[currentExercise.id] ?? currentExercise.weight
    }

    /// What the current movement weighed last time, if it was ever recorded.
    ///
    /// Stored rather than computed: this is a SwiftData fetch, and as a
    /// computed property SwiftUI re-ran it on every body evaluation — on a
    /// screen that re-renders once a second while the rest timer counts down.
    /// It only changes when the movement does, so it is refreshed there.
    private(set) var lastWeightForCurrentExercise: WeightHistory?

    private func refreshLastWeight() {
        guard !exercises.isEmpty else {
            lastWeightForCurrentExercise = nil
            return
        }
        lastWeightForCurrentExercise = store.lastWeight(
            forExerciseID: currentExercise.id,
            excluding: record?.id
        )
    }

    /// True once this session knows what the user is lifting — either the plan
    /// said so, the coach adjusted it, or the user typed it in.
    ///
    /// Until it is true every logged set carries `weight = nil`, which is what
    /// made history unable to say anything except "you trained".
    var knowsCurrentWeight: Bool { currentWeight != nil }

    /// The number the weight picker opens on: what the user is already using,
    /// else last time's, else a neutral starting point.
    var weightPickerSeed: Double {
        currentWeight ?? lastWeightForCurrentExercise?.weight ?? 10
    }

    /// Sets the working weight for the current movement.
    ///
    /// One confirmation per movement per session, not per set: every set logged
    /// afterwards carries it. Asking again each set would make the honest path
    /// the expensive one.
    func setCurrentWeight(_ kg: Double) {
        guard kg > 0, kg < 500 else { return }
        weightOverrides[currentExercise.id] = kg
    }

    func clearCurrentWeight() {
        weightOverrides[currentExercise.id] = nil
    }

    // MARK: - Swapping mid-workout

    /// Alternatives for the movement on screen, ranked by how close they are.
    ///
    /// The machine being occupied is the ordinary case in a small-format gym at
    /// peak hour, and until now the only way out of it was to end the session.
    ///
    /// Ranked by muscle overlap rather than by name: 绳索面拉 and 哑铃俯身侧平举
    /// share nothing in their names and almost everything in what they train,
    /// while 绳索下压 and 绳索面拉 share a word and no muscles.
    func alternatives(limit: Int = 3) -> [ExerciseDefinition] {
        guard let current = ExerciseCatalog.exercise(id: currentExercise.id) else { return [] }
        let target = Set(current.primaryMuscles)
        let profile = store.profile() ?? UserProfile()
        let owned = ownedEquipment

        return ExerciseCatalog.available(for: profile)
            .filter { $0.id != current.id && !target.isDisjoint(with: Set($0.primaryMuscles)) }
            .map { candidate -> (ExerciseDefinition, Int) in
                let muscles = Set(candidate.primaryMuscles)
                var score = muscles.intersection(target).count * 10

                // Covering the whole target beats covering half of it.
                if target.isSubset(of: muscles) { score += 6 }

                // A stretch is not a substitute for a working set. Without
                // this, 鸟狗式 outranked 臀桥 as a replacement for a squat
                // because they happened to share one muscle.
                if candidate.category == current.category { score += 8 }

                // A movement needing gear this gym does not have is not an
                // alternative, it is a second problem.
                if !owned.isEmpty {
                    let usable =
                        !candidate.equipment.isDisjoint(with: owned)
                        || candidate.equipment.contains(.bodyweight)
                        || candidate.equipment.contains(.mat)
                    score += usable ? 5 : -20
                }
                // Prefer different gear: the reason for swapping is usually
                // that this machine is busy.
                if candidate.equipment.isDisjoint(with: current.equipment) { score += 3 }
                if candidate.hasArtwork { score += 1 }
                return (candidate, score)
            }
            // Ties broken by id. `sorted` is not stable and several candidates
            // usually score the same, so without this the order changed between
            // two evaluations — and the row you tapped was not the row you saw.
            .sorted(by: Self.rankedBefore)
            .prefix(limit)
            .map(\.0)
    }

    private static func rankedBefore(
        _ left: (ExerciseDefinition, Int),
        _ right: (ExerciseDefinition, Int)
    ) -> Bool {
        if left.1 != right.1 { return left.1 > right.1 }
        return left.0.id < right.0.id
    }

    /// Equipment the user has confirmed for where they train.
    private var ownedEquipment: Set<ExerciseEquipment> {
        let names = store.profile()?.equipment ?? []
        return names.reduce(into: Set<ExerciseEquipment>()) { result, raw in
            let name = raw.lowercased()
            if name.contains("哑铃") || name.contains("dumbbell") { result.insert(.dumbbell) }
            if name.contains("壶铃") || name.contains("kettlebell") { result.insert(.kettlebell) }
            if name.contains("杠铃") || name.contains("barbell") { result.insert(.barbell) }
            if name.contains("龙门") || name.contains("绳索") || name.contains("cable") {
                result.insert(.cable)
            }
            if name.contains("单杠") || name.contains("pull-up") { result.insert(.pullUpBar) }
            if name.contains("训练凳") || name.contains("bench") { result.insert(.bench) }
            if name.contains("弹力带") || name.contains("band") { result.insert(.resistanceBand) }
            if name.contains("跑步机") || name.contains("单车") || name.contains("椭圆")
                || name.contains("划船机") || name.contains("cardio")
            {
                result.insert(.cardioMachine)
            }
            if name.contains("战绳") || name.contains("battle rope") { result.insert(.battleRope) }
            if name.contains("器械") || name.contains("machine") { result.insert(.machine) }
        }
    }

    /// Replaces the movement in progress, keeping the sets already logged.
    ///
    /// Swapping is not skipping: the plan changes under the same slot, so the
    /// review still reports the sets the user did before the machine was taken.
    func swapCurrentExercise(for replacement: ExerciseDefinition) {
        guard phase == .strengthActive || phase == .strengthRest else { return }
        guard let index = plan.sections.firstIndex(where: { $0.kind == .strength }),
            exerciseIndex < plan.sections[index].exercises.count
        else { return }

        let original = currentExercise
        plan.sections[index].exercises[exerciseIndex] = Exercise(
            id: replacement.id,
            name: replacement.name,
            // The prescription that was on screen is what the user is part way
            // through, so the set count carries over rather than restarting.
            sets: original.sets,
            reps: Self.reps(of: replacement) ?? original.reps,
            sideBased: replacement.prescription.contains("侧"),
            bodyPart: replacement.muscleLabel,
            equipment: replacement.equipmentLabel,
            coachingTips: replacement.coachingTips
        )

        weightOverrides[replacement.id] = nil
        swappedExercises[original.id] = replacement.name
        adjustmentCount += 1
        refreshLastWeight()

        restTask?.cancel()
        restRemaining = 0
        phase = .strengthActive
        announceCurrentExercise()
    }

    private static func reps(of definition: ExerciseDefinition) -> String? {
        let parts = definition.prescription.components(separatedBy: "×")
        guard parts.count > 1 else { return nil }
        return parts.dropFirst().joined(separator: "×").trimmingCharacters(in: .whitespaces)
    }

    var plannedSetCount: Int {
        exercises.reduce(0) { $0 + $1.sets }
    }

    var completedSetsForCurrentExercise: Int {
        completedSets.filter { $0.exerciseID == currentExercise.id }.count
    }

    // MARK: - Cardio progress

    private(set) var cardioSeconds = 0
    var cardioTarget: Int {
        guard let duration = cardioSection?.duration,
            let value = duration.split(whereSeparator: { !$0.isNumber }).compactMap({ Int($0) })
                .first
        else { return MockData.cardioTargetMinutes }
        return min(120, max(5, value))
    }

    var cardioName: String { cardioExercise?.name ?? MockData.cardioName }

    var cardioPrescription: String {
        cardioExercise.map { "\($0.reps) · \($0.sets) 组" } ?? MockData.cardioPrescription
    }

    var trainingVenue: String {
        store.profile()?.venue.label ?? MockData.strengthVenue
    }

    private var cardioExercise: Exercise? {
        cardioSection?.exercises.first
    }

    private var cardioSection: PlanSection? {
        plan.sections.first { $0.kind == .cardio }
    }

    // MARK: - Memory outcomes

    private(set) var kneeReported = false
    private(set) var adjustmentCount = 0

    // MARK: - Threads

    /// The home tab's conversation: planning, questions, "今天时间不多". It is
    /// created once and deliberately survives `reset()` — finishing a workout
    /// shouldn't wipe the chat the user has been having with their coach.
    private(set) var daily: CoachThread!
    private(set) var strength: CoachThread!
    private(set) var cardio: CoachThread!

    // MARK: - Persistence

    private let store: WorkoutStore
    private let api: CoachAPI?
    private let isDemoMode: Bool
    private var record: SessionRecord?
    private(set) var startedAt = Date.now

    private var restTask: Task<Void, Never>?
    private var cardioTask: Task<Void, Never>?

    /// One recognizer for all three threads — only one page listens at a time,
    /// and each instance owns an audio engine.
    private let speech = WorkoutSession.makeSpeech()

    init(store: WorkoutStore) {
        self.store = store
        self.isDemoMode = Self.usesDemoData
        self.api = isDemoMode ? nil : Self.makeAPI()
        if isDemoMode || Self.usesLiveAudioFixture {
            plan = MockData.legDayPlan
            hasGeneratedPlan = true
        } else if let cached = PlanCache.loadForToday(), let cachedPlan = cached.asPlan {
            plan = cachedPlan
            hasGeneratedPlan = true
        }
        makeDailyThread()
        makeThreads()
        // After the threads exist: `aiStyle`'s observer fans out to all three.
        aiStyle = store.profile()?.style ?? .practical
    }

    /// Live coach when configured, nil in demo / UI-test mode.
    private static func makeAPI() -> CoachAPI? {
        return CoachAPI.fromBundle()
    }

    private static var usesDemoData: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-live") { return false }
        // `-onboarded` only skips the welcome flow. Treating it as demo mode
        // also removed CoachAPI, so a normal debug launch could never reach
        // the LLM or TTS even though valid backend settings were bundled.
        return arguments.contains("-uitest") || arguments.contains("-demo")
    }

    /// A deterministic exercise/context fixture that still uses live services.
    /// This stays separate from demo mode so bundled test audio can never turn
    /// into a scripted assistant reply by accident.
    private static var usesLiveAudioFixture: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-live-audio-fixture")
        #else
        return false
        #endif
    }

    private func makeDailyThread() {
        daily = CoachThread(
            opening: isDemoMode
                ? MockData.homeOpening
                : [CoachLine(core: "我会根据你的目标、场地和身体状态安排训练，记录只采用你实际完成的内容。")],
            script: isDemoMode || api != nil ? MockData.homeScript : [],
            onEffect: { [weak self] effect in self?.handle(effect) }
        )
        configure(daily, phase: "planning")
    }

    /// Nil in UI tests and on the simulator, where there's no usable mic —
    /// the scripted voice turns take over.
    private static func makeSpeech() -> SpeechRecognizer? {
        if ProcessInfo.processInfo.arguments.contains("-uitest") { return nil }
        #if targetEnvironment(simulator)
        return nil
        #else
        return SpeechRecognizer()
        #endif
    }

    private func makeThreads() {
        strength = CoachThread(
            opening: MockData.strengthOpening,
            script: isDemoMode ? MockData.strengthScript : [],
            onEffect: { [weak self] effect in self?.handle(effect) }
        )
        cardio = CoachThread(
            opening: isDemoMode
                ? MockData.cardioOpening
                : [
                    CoachLine(core: "现在进入有氧阶段。"),
                    CoachLine(core: "按计划强度开始，有不适马上告诉我。"),
                ],
            script: isDemoMode ? MockData.cardioScript : [],
            onEffect: { [weak self] effect in self?.handle(effect) }
        )
        configure(strength, phase: "strength")
        configure(cardio, phase: "cardio")
    }

    private func configure(_ thread: CoachThread, phase: String) {
        thread.style = aiStyle
        thread.api = api
        thread.speech = speech
        thread.memoryProvider = { [weak self] in
            self?.store.activeMemories().map(\.text) ?? []
        }
        thread.historyProvider = { [weak self] in
            self?.store.recentSessionSummaries() ?? []
        }
        thread.contextProvider = { [weak self] in
            self?.coachContext(phase: phase)
                ?? CoachContext(phase: phase, exercise: "-", prescription: "-")
        }
        thread.actionHandler = { [weak self] action in
            self?.perform(action) ?? "无法执行。"
        }
        thread.planHandler = { [weak self] wire in
            self?.receive(wire)
        }
    }

    // MARK: - Lab answers

    /// Folds whatever the lab has learned about this user into the coach's
    /// memories and the weekly target.
    ///
    /// Called on launch as well as when a lesson finishes, so answers given
    /// before this existed are picked up, and so re-running it is harmless —
    /// every write underneath is an upsert keyed by a stable id.
    func absorbLabAnswers(_ progress: LabProgress) {
        for memory in LabMemories.derived(from: progress) {
            store.upsertMemory(
                id: memory.id,
                category: memory.category,
                text: memory.text,
                sourceSessionID: nil
            )
        }
        if let sessions = LabMemories.weeklySessions(from: progress) {
            store.updateWeeklyTarget(sessions)
        }
    }

    // MARK: - Generated plan

    /// Pulls the active server plan. A first-time user gets one generated from
    /// the onboarding memories when D1 has no plan yet.
    func syncPlan(generateIfMissing: Bool) async {
        guard phase == .planning, !isPlanLoading else { return }
        guard let api else {
            if !hasGeneratedPlan {
                fetchError = "教练服务未配置，暂时无法生成真实计划。"
            }
            return
        }

        isFetchingPlan = true
        fetchError = nil
        var missing = false
        do {
            if let wire = try await api.activePlan(), wire.wasCreatedToday {
                guard receive(wire) else { throw PlanSyncError.invalidPlan }
            } else {
                missing = true
            }
        } catch {
            fetchError = error.localizedDescription
        }
        isFetchingPlan = false

        // Generating is a coach turn and reports its own progress, so this
        // hands off rather than waiting: the thread owns the rest.
        if missing, generateIfMissing, !hasGeneratedPlan {
            daily.requestPlan(replacingCurrent: false)
        }
    }

    /// Keeps browsing, plan labels and detail pages on the same D1 ids. The
    /// curated local 50 remain available as an honest offline fallback.
    func syncExerciseCatalog() async {
        guard let api, !isCatalogLoading else { return }
        isCatalogLoading = true
        catalogError = nil
        defer { isCatalogLoading = false }

        do {
            let items = try await api.exerciseCatalog()
            guard !items.isEmpty else { throw PlanSyncError.invalidPlan }
            exerciseCatalog = items
        } catch {
            catalogError = error.localizedDescription
            #if DEBUG
            print("Exercise catalogue sync failed: \(error)")
            #endif
        }
    }

    func catalogExercise(id: String) -> ExerciseCatalogItem? {
        exerciseCatalog.first { $0.id == id }
    }

    /// Turns the user's 3–6 accepted cards into the same plan consumed by the
    /// existing hands-free coaching flow. This keeps drawing and training as
    /// one real loop rather than a preview-only interaction.
    @discardableResult
    func configureDrawnWorkout(_ definitions: [ExerciseDefinition]) -> Bool {
        guard phase == .planning, (3...6).contains(definitions.count) else { return false }

        let strength = definitions
            .filter { $0.category != .cardio }
            .map(Self.workoutExercise)
        guard !strength.isEmpty else { return false }

        var sections = [
            PlanSection(
                id: "drawn-strength",
                kind: .strength,
                duration: "按完成速度",
                subtitle: "你刚刚抽中的动作",
                exercises: strength
            )
        ]

        if let cardio = definitions.first(where: { $0.category == .cardio }) {
            sections.append(
                PlanSection(
                    id: "drawn-cardio",
                    kind: .cardio,
                    duration: cardio.prescription,
                    subtitle: cardio.name,
                    exercises: [Self.workoutExercise(cardio)]
                )
            )
        }

        plan = WorkoutPlan(
            id: "drawn-\(UUID().uuidString)",
            title: "今日抽卡训练",
            tags: ["\(definitions.count) 个动作", "现场器械匹配"],
            symbol: "rectangle.stack.fill",
            sections: sections
        )
        hasGeneratedPlan = true
        exerciseIndex = 0
        currentSet = 1
        completedSets = []
        weightOverrides = [:]
        swappedExercises = [:]
        refreshLastWeight()
        return true
    }

    private static func workoutExercise(_ definition: ExerciseDefinition) -> Exercise {
        let parts = definition.prescription.components(separatedBy: "×")
        let sets = Self.setCount(from: parts, category: definition.category)
        let reps = parts.count > 1
            ? parts.dropFirst().joined(separator: "×").trimmingCharacters(in: .whitespaces)
            : definition.prescription

        return Exercise(
            id: definition.id,
            name: definition.name,
            sets: sets,
            reps: reps,
            sideBased: definition.prescription.contains("侧"),
            bodyPart: definition.muscleLabel,
            equipment: definition.equipmentLabel,
            coachingTips: definition.coachingTips
        )
    }

    /// Reads the set count out of a catalogue prescription.
    ///
    /// Stripping every digit turned "3–4 × 8–12" into 34 sets, and 34 set dots
    /// widened their row past the screen, which pushed the movement name and
    /// the metrics off the left edge — the whole coaching page looked broken
    /// because of this one line.
    ///
    /// Some prescriptions also read time-first: "30 秒 × 2" means two sets, not
    /// thirty. A leading number above `maxSets` is therefore a duration, and
    /// the count is on the other side of the ×.
    private static func setCount(from parts: [String], category: ExerciseCategory) -> Int {
        let maxSets = 6
        let fallback = category == .cardio ? 1 : 3

        func leadingNumber(_ text: String) -> Int? {
            Int(text.trimmingCharacters(in: .whitespaces).prefix(while: \.isNumber))
        }

        guard parts.count > 1 else { return fallback }
        if let first = leadingNumber(parts[0]), (1...maxSets).contains(first) {
            return first
        }
        if let last = leadingNumber(parts[parts.count - 1]), (1...maxSets).contains(last) {
            return last
        }
        return fallback
    }

    /// Asks the coach for a different plan; used by the plan library's explicit
    /// "换一份" action.
    func regeneratePlan() {
        guard api != nil, phase == .planning, !isPlanLoading else { return }
        fetchError = nil
        daily.requestPlan(replacingCurrent: true)
    }

    /// What the 让 AI 出一份 / 换一份 button calls.
    ///
    /// It used to call `syncPlan(generateIfMissing: true)`, whose generate
    /// branch is guarded by `!hasGeneratedPlan` — so once a plan existed the
    /// tap did nothing at all: no spinner, no error, no new plan. Asking for a
    /// plan when you already have one means "give me a different one", which
    /// is what `regeneratePlan` is for.
    func requestPlanFromCoach() async {
        guard phase == .planning, !isPlanLoading else { return }
        guard api != nil else {
            fetchError = "教练服务未配置，暂时无法生成真实计划。"
            return
        }
        if hasGeneratedPlan {
            regeneratePlan()
        } else {
            await syncPlan(generateIfMissing: true)
        }
    }

    @discardableResult
    private func receive(_ wire: PlanWire, refreshIfNeeded: Bool = true) -> Bool {
        guard let generated = wire.asPlan else {
            fetchError = PlanSyncError.invalidPlan.localizedDescription
            return false
        }

        PlanCache.save(wire)
        // Keep an in-progress session stable. The new plan becomes active on
        // reset, while the Worker and cache already treat it as the latest.
        guard phase == .planning else { return true }
        plan = generated
        hasGeneratedPlan = true
        fetchError = nil

        // The plan SSE is intentionally compact. Fetch the persisted version
        // once so body part, equipment and coaching steps arrive in the iOS
        // result widget and detail page as well.
        if refreshIfNeeded,
            wire.items.contains(where: { $0.bodyPart == nil }),
            let api
        {
            Task { [weak self] in
                guard let enriched = try? await api.activePlan() else { return }
                _ = self?.receive(enriched, refreshIfNeeded: false)
            }
        }
        return true
    }

    /// Snapshot of what the user is doing right now, sent with every turn.
    private func coachContext(phase: String) -> CoachContext {
        if phase == "planning" {
            let waitingForPlan = api != nil && !hasGeneratedPlan
            return CoachContext(
                phase: "planning",
                exercise: waitingForPlan ? "尚未生成计划" : plan.title,
                prescription: waitingForPlan
                    ? (store.profile()?.summary ?? "按用户记忆生成")
                    : plan.tags.joined(separator: " · "),
                venue: trainingVenue
            )
        }
        if phase == "cardio" {
            return CoachContext(
                phase: "cardio",
                exercise: cardioName,
                prescription: cardioPrescription,
                elapsedMinutes: cardioElapsedMinutes,
                targetMinutes: cardioTarget
            )
        }
        return CoachContext(
            phase: "strength",
            exercise: currentExerciseName,
            prescription: strengthMetrics,
            setNumber: currentSet,
            totalSets: currentExercise.sets,
            venue: trainingVenue
        )
    }

    /// A one-time snapshot for the MiniMax realtime connection. The gateway
    /// uses this to give the voice coach the same current exercise, plan and
    /// memory context as the text Coach API.
    var realtimeCoachContext: CoachContext {
        let realtimePhase: String
        switch phase {
        case .planning, .review:
            realtimePhase = "planning"
        case .strengthActive, .strengthRest, .strengthComplete:
            realtimePhase = "strength"
        case .cardioActive, .cardioComplete:
            realtimePhase = "cardio"
        }
        return coachContext(phase: realtimePhase)
    }

    /// What the live coach is told about the user.
    ///
    /// The text thread has had the training history through `historyProvider`
    /// since it existed; the realtime session only ever got the memory chips.
    /// So the voice coach knew about a knee but not that you pressed 12kg last
    /// Tuesday, and could only offer advice that would fit anyone.
    var realtimeMemories: [String] {
        let memories = store.activeMemories().map(\.text)
        let history = store.recentSessionSummaries()
        guard !history.isEmpty else { return memories }
        return memories + ["最近训练："] + history
    }

    /// Executes a coach action and returns the tool result the model reads next.
    private func perform(_ action: CoachAction) -> String {
        switch action {
        case .adjustWeight(let kg, _):
            guard kg > 0, kg < 500 else { return "重量不合理，未改动。" }
            weightOverrides[currentExercise.id] = kg
            kneeReported = true
            adjustmentCount += 1
            return "已把\(currentExercise.name)改为 \(Format.kg(kg))，下一组生效。"

        case .swapExercise(let replacement, _):
            swappedExercises[currentExercise.id] = replacement
            adjustmentCount += 1
            return "已把\(currentExercise.name)替换为\(replacement)。"

        case .remember(let category, let text):
            store.upsertMemory(
                // `hashValue` here meant the same sentence got a new id on
                // every launch, so `upsertMemory` never found the row it was
                // meant to update and inserted a copy instead — one injury
                // repeated in the coach's prompt once per launch.
                id: "mem-\(category.rawValue)-\(text.stableHash)",
                category: category,
                text: text,
                sourceSessionID: record?.id
            )
            if category == .injury { kneeReported = true }
            return "已记住：\(text)"
        }
    }

    // MARK: - Derived labels

    /// Falls back to the equipment rather than to "自重" when no weight is set.
    /// A drawn workout carries no weights, so every cable and machine movement
    /// was labelled 自重 — which is not a lighter claim, it is a wrong one.
    var strengthMetrics: String {
        let load =
            currentWeight.map(Format.kg)
            ?? currentExercise.libraryEquipmentLabel
            ?? "自重"
        // "30–45 秒" already carries its unit; appending 次 produced
        // "30–45 秒 次".
        let carriesUnit = currentExercise.reps.contains(where: { !$0.isNumber && $0 != "–" && $0 != "-" })
        let counted = carriesUnit ? currentExercise.reps : "\(currentExercise.reps) 次"
        let reps = currentExercise.sideBased ? "\(counted) / 侧" : counted
        return "\(load) · \(reps)"
    }

    var setProgressLabel: String { "第 \(currentSet) / \(currentExercise.sets) 组" }

    var exerciseProgressLabel: String {
        "动作 \(min(exerciseIndex + 1, exercises.count)) / \(exercises.count)"
    }

    var cardioElapsedMinutes: Int { cardioSeconds / 60 }

    var cardioProgressLabel: String { "已完成 \(cardioElapsedMinutes) / \(cardioTarget) 分钟" }

    var cardioProgress: Double {
        min(1, Double(cardioSeconds) / Double(cardioTarget * 60))
    }

    var isResting: Bool { phase == .strengthRest }

    /// Real elapsed time, not a constant.
    var durationMinutes: Int {
        max(1, Int(Date.now.timeIntervalSince(startedAt) / 60))
    }

    /// Real completion: logged sets over planned sets.
    var completionPercent: Int {
        guard plannedSetCount > 0 else { return 0 }
        return Int((Double(completedSets.count) / Double(plannedSetCount) * 100).rounded())
    }

    var memoryUpdateText: String {
        kneeReported ? MockData.kneeMemoryUpdate : MockData.neutralMemoryUpdate
    }

    var reviewMetrics: [(value: String, label: String)] {
        [
            ("\(durationMinutes) 分钟", "训练时长"),
            ("\(completionPercent)%", "完成度"),
            ("\(adjustmentCount) 次", "计划调整"),
        ]
    }

    /// Per-exercise outcome for the review — reports logged sets, and marks
    /// anything untouched as unfinished instead of quietly ticking it off.
    var strengthOutcomes: [ExerciseOutcome] {
        exercises.map { exercise in
            let logged = completedSets.filter { $0.exerciseID == exercise.id }
            return ExerciseOutcome(
                id: exercise.id,
                name: exercise.name,
                doneSets: logged.count,
                plannedSets: exercise.sets,
                reps: exercise.reps,
                sideBased: exercise.sideBased,
                weight: logged.last?.weight ?? weightOverrides[exercise.id] ?? exercise.weight,
                // Excludes this session, so the comparison is against the last
                // other time rather than against the set just logged.
                previousWeight: store.lastWeight(
                    forExerciseID: exercise.id,
                    excluding: record?.id
                )?.weight
            )
        }
    }

    var cardioOutcome: ExerciseOutcome {
        ExerciseOutcome(
            id: "cardio",
            name: cardioName,
            doneSets: cardioElapsedMinutes,
            plannedSets: cardioTarget,
            reps: "",
            sideBased: false,
            weight: nil,
            unit: "分钟"
        )
    }

    // MARK: - Strength flow

    func enterStrength() {
        refreshLastWeight()
        guard canStartWorkout else { return }
        if phase == .planning {
            phase = .strengthActive
            startedAt = .now
            record = store.createSession(
                plan: plan,
                aiStyle: aiStyle,
                plannedSetCount: plannedSetCount,
                cardioTargetMinutes: cardioTarget
            )
        }
        strength.startIfNeeded()
    }

    func completeCurrentSet() {
        guard phase == .strengthActive else { return }

        let exercise = currentExercise
        let weight = currentWeight
        completedSets.append(
            CompletedSet(
                exerciseID: exercise.id,
                exerciseName: exercise.name,
                setNumber: currentSet,
                weight: weight,
                completedAt: .now
            )
        )
        if let record {
            store.log(set: currentSet, of: exercise, weight: weight, to: record)
        }

        justCompletedSet = true
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            justCompletedSet = false
        }

        let wasLastSet = currentSet >= exercise.sets
        let wasLastExercise = exerciseIndex >= exercises.count - 1

        if wasLastSet && wasLastExercise {
            phase = .strengthComplete
        } else {
            phase = .strengthRest
            startRest()
        }
    }

    /// How long to rest after a set of the current movement.
    ///
    /// One fixed number for everything was wrong in both directions: a plank
    /// does not need 45 seconds of recovery, and a heavy compound wants more
    /// than that. The catalogue already knows the category, so the timer can.
    private var restSecondsForCurrentExercise: Int {
        guard let definition = ExerciseCatalog.exercise(id: currentExercise.id) else {
            return MockData.restDuration
        }
        switch definition.category {
        case .strength:
            // Heavier when the movement loads several joints at once.
            return definition.primaryMuscles.count > 1 ? 90 : 60
        case .core: return 30
        case .cardio: return 30
        // Stretching between sides is the movement, not recovery from it.
        case .mobility: return 0
        }
    }

    private func startRest() {
        restTask?.cancel()

        let seconds = restSecondsForCurrentExercise
        guard seconds > 0 else {
            // Nothing to wait for — go straight to the next set rather than
            // making the user tap 跳过 on a timer that should not exist.
            finishRest()
            return
        }

        restRemaining = seconds
        restTask = Task {
            while restRemaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                restRemaining -= 1
            }
            finishRest()
        }
    }

    func skipRest() {
        restTask?.cancel()
        restTask = nil
        finishRest()
    }

    private func finishRest() {
        guard phase == .strengthRest else { return }
        restRemaining = 0

        if currentSet >= currentExercise.sets {
            exerciseIndex += 1
            refreshLastWeight()
            currentSet = 1
            announceCurrentExercise()
        } else {
            currentSet += 1
        }
        phase = .strengthActive
    }

    /// The coach calls the next movement so the user is never guessing.
    private func announceCurrentExercise() {
        let exercise = currentExercise
        let load = weightOverrides[exercise.id] ?? exercise.weight
        let loadText = load.map { "，\(Format.kg($0))" } ?? ""
        strength.announce(
            CoachLine(
                core: "下一个：\(exercise.name)，\(exercise.volumeLabel)\(loadText)。",
                gentleLead: "慢慢来，",
                encouragingLead: "节奏很好，"
            )
        )
    }

    // MARK: - Cardio flow

    func enterCardio() {
        restTask?.cancel()
        if phase != .cardioComplete {
            phase = .cardioActive
        }
        cardio.startIfNeeded()
        startCardioTicker()
    }

    /// Wall-clock, one second at a time. The "完成有氧" control exists for
    /// demos precisely because this is now real.
    private func startCardioTicker() {
        guard cardioTask == nil else { return }
        cardioTask = Task {
            while cardioSeconds < cardioTarget * 60 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                cardioSeconds += 1
            }
            if phase == .cardioActive {
                phase = .cardioComplete
            }
        }
    }

    func completeCardio() {
        cardioTask?.cancel()
        cardioTask = nil
        cardioSeconds = cardioTarget * 60
        phase = .cardioComplete
    }

    // MARK: - Review

    func enterReview() {
        guard phase != .review else { return }
        cardioTask?.cancel()
        cardioTask = nil
        restTask?.cancel()
        restTask = nil
        phase = .review
        persistOutcome()
    }

    /// Closes the session and writes back what the coach learned.
    private func persistOutcome() {
        guard let record else { return }
        store.finish(record, adjustments: adjustmentCount, cardioSeconds: cardioSeconds)

        if kneeReported {
            store.upsertMemory(
                id: "mem-knee",
                category: .injury,
                text: "右膝不适，避免跳跃",
                sourceSessionID: record.id
            )
            store.upsertMemory(
                id: "mem-knee-followup",
                category: .injury,
                text: "台阶上步先做 2 组",
                sourceSessionID: record.id
            )
        }
    }

    // MARK: - Reset

    func reset() {
        restTask?.cancel()
        cardioTask?.cancel()
        restTask = nil
        cardioTask = nil
        phase = .planning
        exerciseIndex = 0
        currentSet = 1
        weightOverrides = [:]
        swappedExercises = [:]
        completedSets = []
        restRemaining = 0
        cardioSeconds = 0
        kneeReported = false
        adjustmentCount = 0
        record = nil
        lastWeightForCurrentExercise = nil
        startedAt = .now
        if let cached = PlanCache.loadForToday(), let cachedPlan = cached.asPlan {
            plan = cachedPlan
            hasGeneratedPlan = true
        }
        makeThreads()
    }

    // MARK: - Effects from the coach

    private func handle(_ effect: TurnEffect) {
        switch effect {
        case .reduceWeight(let value):
            // A rewritten prescription — this is what the review counts.
            weightOverrides[currentExercise.id] = value
            kneeReported = true
            adjustmentCount += 1
        case .flattenIncline:
            // A machine setting, not a plan rewrite.
            kneeReported = true
        }
    }
}

private enum PlanSyncError: LocalizedError {
    case invalidPlan

    var errorDescription: String? {
        switch self {
        case .invalidPlan: return "计划缺少可执行的力量动作"
        }
    }
}

// MARK: - Value types

struct CompletedSet: Identifiable, Hashable {
    let id = UUID()
    let exerciseID: String
    let exerciseName: String
    let setNumber: Int
    let weight: Double?
    let completedAt: Date
}

/// Row model for the review — knows the difference between done and planned.
struct ExerciseOutcome: Identifiable, Hashable {
    let id: String
    let name: String
    let doneSets: Int
    let plannedSets: Int
    let reps: String
    let sideBased: Bool
    let weight: Double?
    /// What this movement weighed the last other time it was logged. The review
    /// exists to say "you added 2kg", and it cannot without this.
    var previousWeight: Double?
    var unit = "组"

    var isComplete: Bool { doneSets >= plannedSets }
    var isUntouched: Bool { doneSets == 0 }

    /// "12kg ↑2" — nil when there is no weight, or nothing to compare against.
    var weightLabel: String? {
        guard let weight, weight > 0 else { return nil }
        let load = Format.kg(weight)
        guard let previousWeight, previousWeight > 0 else { return load }
        let delta = weight - previousWeight
        if abs(delta) < 0.5 { return "\(load) —" }
        let arrow = delta > 0 ? "↑" : "↓"
        return "\(load) \(arrow)\(Format.kg(abs(delta)))"
    }

    var addedWeight: Bool {
        guard let weight, let previousWeight else { return false }
        return weight - previousWeight >= 0.5
    }

    var detail: String {
        if unit == "分钟" {
            return "\(doneSets) / \(plannedSets) 分钟"
        }
        let suffix = sideBased ? " / 侧" : ""
        return "\(doneSets) / \(plannedSets) 组 · \(reps) 次\(suffix)"
    }
}
