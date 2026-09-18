import SwiftData
import SwiftUI

/// /home — the app's root after onboarding.
///
/// Two capsule tabs over one page. 今天 is the screen you open standing in
/// front of a rack: where you are, what you own, what to do now. 我的计划 is
/// the one you open sitting down: saved plans, the three lessons, history.
///
/// Neither tab carries a greeting or a subtitle any more. "早上好" and
/// "今天想练点什么？说一句就行。" cost two lines and returned no information,
/// and every tab having its own pair was most of this page's word count.
struct HomeView: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Binding var path: [Route]

    @State private var tab: HomeTab
    @State private var showsProfile = false
    @State private var opensPlanAfterProfile = false
    /// Held here rather than inside `TodayTab` because the 开练 button lives in
    /// the bottom bar, outside the tab's own view tree.
    @State private var recommendedIDs: [String] = []
    /// The movement whose peek card is open. Held at this level so the card can
    /// cover the tab bar too — a card that leaves the bar showing reads as a
    /// sheet you have to dismiss rather than a detail you glanced at.
    @State private var peekID: String?

    @Query(filter: #Predicate<MemoryRecord> { $0.active })
    private var activeMemories: [MemoryRecord]

    private var activeMemoryCount: Int { activeMemories.count }

    init(path: Binding<[Route]>) {
        _path = path

        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-home-tab"),
            arguments.indices.contains(index + 1),
            let requestedTab = HomeTab(rawValue: arguments[index + 1])
        {
            _tab = State(initialValue: requestedTab)
        } else {
            _tab = State(initialValue: .today)
        }
        #else
        _tab = State(initialValue: .today)
        #endif
    }

    var body: some View {
        MobileAppShell {
            PageHeader(title: tab.label) {
                HStack(spacing: 6) {
                    VoiceToggleButton()
                    ProfileHeaderButton(
                        memoryCount: activeMemoryCount,
                        pose: tab == .today ? .point : .idle
                    ) {
                        showsProfile = true
                    }
                }
            }

            switch tab {
            case .today:
                TodayTab(
                    recommendedIDs: $recommendedIDs,
                    peekID: $peekID,
                    path: $path
                )
            case .plans:
                PlansTab(path: $path)
            }
        } bottom: {
            HomeBottomBar(tab: $tab) {
                switch tab {
                case .today:
                    PrimaryButton(title: startTitle, enabled: canStart) {
                        startToday()
                    }
                case .plans:
                    EmptyView()
                }
            }
        }
        .overlay {
            if let peekID, let exercise = ExerciseCatalog.exercise(id: peekID) {
                ExercisePeek(
                    exercise: exercise,
                    onSwap: {
                        replaceRecommendation(peekID)
                        closePeek()
                    },
                    onClose: closePeek
                )
                .transition(.opacity)
            }
        }
        .onAppear { session.daily.startIfNeeded() }
        // The push has to wait for the sheet to be gone: navigating while it is
        // still on screen drops the destination silently.
        .sheet(isPresented: $showsProfile, onDismiss: {
            if opensPlanAfterProfile {
                opensPlanAfterProfile = false
                path.append(.myPlan)
            }
        }) {
            ProfileSheet(onOpenPlan: { opensPlanAfterProfile = true })
        }
    }

    // MARK: - Peek

    private func closePeek() {
        withAnimation(.easeOut(duration: 0.18)) { peekID = nil }
    }

    /// Swaps one card out without redrawing the other three. 换一批 rerolls
    /// everything; from inside the card the user has judged this one movement.
    private func replaceRecommendation(_ id: String) {
        guard let slot = recommendedIDs.firstIndex(of: id),
            let current = ExerciseCatalog.exercise(id: id),
            let store
        else { return }

        let taken = Set(recommendedIDs)
        let pool = ExerciseCatalog.available(for: store.profile() ?? UserProfile())
            .filter { $0.category == current.category && !taken.contains($0.id) }
        guard
            let next = pool.filter({ UIImage(named: $0.animationAssetName) != nil })
                .randomElement() ?? pool.randomElement()
        else { return }

        withAnimation(.easeInOut(duration: 0.22)) {
            recommendedIDs[slot] = next.id
        }
    }

    // MARK: - 开练

    private var recommended: [ExerciseDefinition] {
        recommendedIDs.compactMap(ExerciseCatalog.exercise)
    }

    private var canStart: Bool { recommended.count >= 3 || session.canStartWorkout }

    private var startTitle: String {
        guard canStart else { return "正在准备动作…" }
        return "开练"
    }

    /// The recommendation grid wins over the stored plan when it has enough
    /// movements: it was built from the equipment actually in the room, and the
    /// stored plan was not.
    private func startToday() {
        if recommended.count >= 3 {
            guard session.configureDrawnWorkout(recommended) else { return }
        } else if !session.canStartWorkout {
            return
        }
        session.enterStrength()
        path.append(.strength)
    }
}

// MARK: - Bottom

/// The page's action plus the floating tab capsule. Written here rather than
/// reusing `BottomBar` because the tab bar has to float below the action.
private struct HomeBottomBar<Action: View>: View {
    @Binding var tab: HomeTab
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 0) {
            Divider().overlay(Theme.border)

            if tab == .today {
                action
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.top, 12)
            }

            CapsuleTabBar(selection: $tab)
                .padding(.top, 12)
                .padding(.bottom, 4)
        }
        .background(Theme.background)
    }
}

// MARK: - 今天

/// Where you are, what you own, what to do now — in that order.
///
/// The camera is the first thing on the page rather than a collapsed row inside
/// a third tab. Recognising the room is what makes the movements below it
/// correct, so it cannot be the hardest thing on screen to find.
private struct TodayTab: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Binding var recommendedIDs: [String]
    @Binding var peekID: String?
    @Binding var path: [Route]

    @State private var vision = GymVision(userID: InstallIdentity.current)
    @State private var showsScanner = false

    private var profile: UserProfile { store?.profile() ?? UserProfile() }

    var body: some View {
        PageScroll(spacing: 14, bottomPadding: 12) {
            PlaceRow(
                equipment: knownEquipment,
                scannerOpen: showsScanner,
                canScan: vision != nil
            ) {
                withAnimation(.easeInOut(duration: 0.2)) { showsScanner.toggle() }
            }

            if showsScanner, let vision {
                GymPhotoScanner(vision: vision, goal: profile.goal.label)

                if vision.result != nil {
                    GhostButton(title: "按认出的器材重新推荐", symbol: "arrow.clockwise") {
                        recommend()
                    }
                }
            }

            PlanRow(plan: session.plan, hasPlan: session.canStartWorkout) {
                path.append(.myPlan)
            }

            RecommendationGrid(
                exercises: recommendedIDs.compactMap(ExerciseCatalog.exercise),
                onSwap: { recommend() },
                // Opens a card over this page rather than pushing a screen.
                // Checking what a movement is should not cost you your place.
                onOpen: { exercise in
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        peekID = exercise.id
                    }
                }
            )
        }
        .onAppear {
            if recommendedIDs.isEmpty { recommend() }
        }
    }

    /// Names the user already confirmed, from onboarding or a later scan. The
    /// scanner's own result is only authoritative until it is saved.
    private var knownEquipment: [String] {
        vision?.result == nil ? profile.equipment : (vision?.confirmedEquipment ?? [])
    }

    // MARK: Recommendation

    /// One movement per pattern, so four cards never come back as four pressing
    /// variations, and a different draw every time 换一批 is tapped.
    ///
    /// Candidates are picked at random rather than taken in catalogue order.
    /// In catalogue order the first matches are always the warm-up block, so
    /// the grid opened on four mat movements and 换一批 returned the same four.
    private func recommend() {
        let pool = ExerciseCatalog.available(for: profile).filter { fits($0) }

        var picked: [ExerciseDefinition] = []
        for category in [ExerciseCategory.strength, .strength, .core, .mobility] {
            let candidates = pool.filter { candidate in
                candidate.category == category
                    && !picked.contains(candidate)
                    && !picked.contains { $0.primaryMuscles == candidate.primaryMuscles }
            }
            // Movements with their own illustration first: a grid of four where
            // three are the generic mascot pose reads as a bug.
            let drawn = candidates.filter(hasArtwork).randomElement()
                ?? candidates.randomElement()
            if let drawn { picked.append(drawn) }
        }
        // Categories the room cannot serve leave gaps; fill them with whatever
        // is left rather than showing three cards.
        while picked.count < 4 {
            let rest = pool.filter { !picked.contains($0) }
            guard let filler = rest.filter(hasArtwork).randomElement() ?? rest.randomElement()
            else { break }
            picked.append(filler)
        }

        recommendedIDs = picked.prefix(4).map(\.id)
    }

    private func fits(_ exercise: ExerciseDefinition) -> Bool {
        let detected = detectedEquipment
        guard !detected.isEmpty else { return true }
        return !exercise.equipment.isDisjoint(with: detected)
            || exercise.equipment.contains(.bodyweight)
            || exercise.equipment.contains(.mat)
    }

    private func hasArtwork(_ exercise: ExerciseDefinition) -> Bool {
        UIImage(named: exercise.animationAssetName) != nil
    }

    private var detectedEquipment: Set<ExerciseEquipment> {
        knownEquipment.reduce(into: Set<ExerciseEquipment>()) { result, raw in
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
}

/// 地点 — the room, and the camera that reads it.
private struct PlaceRow: View {
    let equipment: [String]
    let scannerOpen: Bool
    let canScan: Bool
    let onScan: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.primary)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.lightOrange))

            VStack(alignment: .leading, spacing: 2) {
                Text(equipment.isEmpty ? "还没拍过这里" : "记住 \(equipment.count) 件器材")
                    .font(Theme.bodyStrong)
                    .foregroundStyle(Theme.mainText)
                Text(detail)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(action: onScan) {
                Image(systemName: scannerOpen ? "chevron.up" : "camera.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.primary))
            }
            .buttonStyle(.plain)
            .disabled(!canScan)
            .opacity(canScan ? 1 : 0.4)
            .accessibilityLabel("拍这里的器材")
            .accessibilityIdentifier("today-scan-place")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface)
        )
    }

    private var detail: String {
        guard !equipment.isEmpty else {
            return canScan ? "拍一张，只推荐现场能做的动作" : "识别服务未配置"
        }
        return equipment.prefix(3).joined(separator: " · ")
    }
}

/// 我的计划 — one row, not a strip.
///
/// The strip in the mock needs several stored plans to scroll through, and
/// storage keeps one. It becomes a strip when generated plans start archiving
/// themselves; until then a second card would be an empty placeholder.
private struct PlanRow: View {
    let plan: WorkoutPlan
    let hasPlan: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("我的计划")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.mainText)
                Spacer()
                Text("全部")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
            }

            Button(action: action) {
                HStack(spacing: 12) {
                    PlanThumbnail(symbol: hasPlan ? plan.symbol : "sparkles", size: 40)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasPlan ? plan.title : "还没有计划")
                            .font(Theme.bodyStrong)
                            .foregroundStyle(Theme.mainText)
                        // One tag, not all of them: the full list ran past the
                        // row and truncated mid-word.
                        Text(
                            hasPlan
                                ? "\(plan.strengthExercises.count) 个动作\(plan.tags.first.map { " · \($0)" } ?? "")"
                                : "让 AI 出一份，或者直接用下面的动作开练"
                        )
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("today-plan-row")
        }
    }
}

/// 动作推荐 — the page's one big thing.
///
/// Illustrations sit straight on the white canvas with no card behind them: the
/// character's body is white, and a tinted rounded box behind it turned every
/// picture into a sticker.
private struct RecommendationGrid: View {
    let exercises: [ExerciseDefinition]
    let onSwap: () -> Void
    let onOpen: (ExerciseDefinition) -> Void

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("动作推荐")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.mainText)
                Spacer()
                Button(action: onSwap) {
                    Label("换一批", systemImage: "arrow.2.squarepath")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.primary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("today-swap-recommendation")
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(exercises) { exercise in
                    Button {
                        onOpen(exercise)
                    } label: {
                        VStack(spacing: 2) {
                            ExerciseArtwork(exercise: exercise, size: 116)
                            Text(exercise.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.mainText)
                                .lineLimit(1)
                            Text(exercise.prescription)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("today-recommendation-\(exercise.id)")
                }
            }
        }
    }
}

// MARK: - Peek card

/// The movement, over the page you were on.
///
/// This replaces pushing `/exercises/<id>`. Checking what 绳索面拉 is should
/// not cost you the four cards you were choosing between — and coming back
/// used to mean a header, a back button and a scroll position to restore.
private struct ExercisePeek: View {
    let exercise: ExerciseDefinition
    let onSwap: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            // Tapping anywhere off the card closes it, so the card needs no
            // close button of its own competing with 换一个.
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            card
                .padding(.horizontal, 22)
        }
        .accessibilityIdentifier("exercise-peek-\(exercise.id)")
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            ExerciseArtwork(exercise: exercise, size: 168)
                .frame(maxWidth: .infinity)
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.mainText)
                    Text(exercise.englishName)
                        .font(Theme.rowMeta)
                        .foregroundStyle(Theme.secondaryText)
                }

                HStack(spacing: 5) {
                    FineChip(text: exercise.muscleLabel, selected: true)
                    FineChip(text: exercise.equipmentLabel)
                    FineChip(text: exercise.prescription)
                }

                Rectangle().fill(Theme.hairline).frame(height: 1)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(exercise.coachingTips, id: \.self) { tip in
                        HStack(alignment: .top, spacing: 9) {
                            Circle()
                                .fill(Theme.primary)
                                .frame(width: 4, height: 4)
                                .padding(.top, 7)
                            Text(tip)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.mainText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if !exercise.contraindications.isEmpty {
                    FineNotice(text: cautionText, kind: .warning)
                }

                HStack(spacing: 8) {
                    Button(action: onSwap) {
                        Text("换一个")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .overlay(
                                RoundedRectangle(cornerRadius: 21, style: .continuous)
                                    .strokeBorder(Theme.border, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("peek-swap")

                    Button(action: onClose) {
                        Text("就练这个")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(
                                RoundedRectangle(cornerRadius: 21, style: .continuous)
                                    .fill(Theme.primary)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("peek-keep")
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
            .padding(.top, 4)
        }
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.background)
        )
        .shadow(color: .black.opacity(0.18), radius: 26, y: 10)
    }

    private var cautionText: String {
        let labels = exercise.contraindications.map(\.label).sorted().joined(separator: "、")
        return "\(labels)不适时谨慎或跳过；持续不适请咨询专业人士。"
    }
}

// MARK: - 我的计划

/// Plans, the three lessons, and what you already did. Nothing here is urgent,
/// which is exactly why none of it belongs on 今天.
private struct PlansTab: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(LabProgress.self) private var labProgress
    @Environment(\.workoutStore) private var store
    @Binding var path: [Route]

    @Query(
        filter: #Predicate<SessionRecord> { $0.endedAt != nil },
        sort: \SessionRecord.startedAt,
        order: .reverse
    )
    private var sessions: [SessionRecord]

    private var visibleSessions: [SessionRecord] {
        session.usesDemoData ? sessions : sessions.filter { !$0.isSamplePlan }
    }

    var body: some View {
        PageScroll(spacing: 18, bottomPadding: 12) {
            planSection
            lessonSection
            historySection

            // Two hairline chips rather than two filled orange pills. These are
            // side doors, and a filled pill claims the same weight as 开练.
            HStack(spacing: 7) {
                Button { path.append(.exerciseLibrary) } label: {
                    FineChip(text: "动作库")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("plans-open-library")

                Button { path.append(.exerciseDraw) } label: {
                    FineChip(text: "抽卡复习")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("plans-open-draw")

                Spacer()
            }
            .padding(.top, 2)
        }
    }

    /// 计划 — one row per stored plan, plus whatever the coach is doing.
    ///
    /// The generate button used to call `syncPlan(generateIfMissing:)`, whose
    /// generate branch only fires when no plan exists, so with a plan in hand
    /// the tap was a no-op. It calls `requestPlanFromCoach` now, which asks for
    /// a replacement instead — and the failure has somewhere to land: before
    /// this, `planError` was never rendered anywhere, so a failed generation
    /// looked exactly like a dead button.
    private var planSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FineLabel(text: "计划") {
                Button {
                    Task { await session.requestPlanFromCoach() }
                } label: {
                    Label(
                        session.canStartWorkout ? "换一份" : "让 AI 出一份",
                        systemImage: "sparkles"
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(session.isPlanLoading ? Theme.border : Theme.primary)
                }
                .buttonStyle(.plain)
                .disabled(session.isPlanLoading)
                .accessibilityIdentifier("plans-request-plan")
            }

            FineList {
                Button {
                    path.append(.myPlan)
                } label: {
                    FineRow(
                        selected: session.canStartWorkout,
                        showsDivider: false,
                        leading: {
                            if session.canStartWorkout,
                                let first = session.plan.strengthExercises.first
                            {
                                ExerciseArtwork(
                                    exerciseID: first.id,
                                    name: first.name,
                                    size: Theme.rowThumb
                                )
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.border)
                            }
                        },
                        title: session.canStartWorkout ? session.plan.title : "还没有计划",
                        subtitle: session.canStartWorkout
                            ? "在用 · \(session.plan.strengthExercises.count) 个动作"
                            : "让 AI 按你的目标出一份",
                        trailing: { FineChevron() }
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("plans-my-plan")
            }

            if session.isPlanLoading {
                FineNotice(text: "教练正在按你的目标出计划…")
                    .accessibilityIdentifier("plans-generating")
            } else if let error = session.planError {
                FineNotice(
                    text: error,
                    kind: .warning,
                    actionTitle: "重试",
                    action: { Task { await session.requestPlanFromCoach() } }
                )
                .accessibilityIdentifier("plans-plan-error")
            }
        }
    }

    /// The three lessons. Covers are mascot poses, not exercise artwork: a
    /// lesson is not a movement, and using a movement picture for one would
    /// promise a set list the lesson does not contain.
    private var lessonSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FineLabel(text: "课") {
                FineDetail(
                    text: "\(min(labProgress.masteredCount, LessonTile.all.count)) / \(LessonTile.all.count)"
                )
            }

            FineList {
                ForEach(Array(LessonTile.all.enumerated()), id: \.element.day) { index, tile in
                    Button {
                        path.append(.labLesson(tile.day))
                    } label: {
                        FineRow(
                            selected: isCurrent(tile, at: index),
                            showsDivider: index > 0,
                            leading: {
                                Mascot(pose: tile.pose, size: Theme.rowThumb)
                                    .opacity(isOpen(tile, at: index) ? 1 : 0.3)
                            },
                            title: tile.title,
                            subtitle: tile.detail,
                            trailing: {
                                if isOpen(tile, at: index) { FineChevron() }
                            }
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("plans-lesson-\(tile.day)")
                }
            }
        }
    }

    /// The first lesson is always open. `LabProgress.isUnlocked` gates each of
    /// the original seven on finishing the one before, and the first of those
    /// seven is the goal interview that the welcome flow now covers — leaving
    /// the gate alone greyed out all three tiles on a fresh install.
    private func isOpen(_ tile: LessonTile, at index: Int) -> Bool {
        index == 0 || labProgress.isUnlocked(tile.day)
    }

    private func isCurrent(_ tile: LessonTile, at index: Int) -> Bool {
        guard isOpen(tile, at: index) else { return false }
        return !labProgress.completedDays.contains(tile.day)
            && LessonTile.all.prefix(index).allSatisfy {
                labProgress.completedDays.contains($0.day)
            }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FineLabel(text: "历史训练") {
                if !visibleSessions.isEmpty {
                    FineDetail(text: "\(visibleSessions.count) 次")
                }
            }

            if visibleSessions.isEmpty {
                Text("练完一次就会出现在这里。")
                    .font(Theme.rowMeta)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                FineList {
                    ForEach(Array(visibleSessions.prefix(3).enumerated()), id: \.element.id) {
                        index, record in
                        FineRow(
                            showsDivider: index > 0,
                            leading: {
                                Image(
                                    systemName: record.completionPercent >= 100
                                        ? "checkmark.circle.fill" : "circle.lefthalf.filled"
                                )
                                .font(.system(size: 15))
                                .foregroundStyle(
                                    record.completionPercent >= 100
                                        ? Theme.success : Theme.primary
                                )
                            },
                            title: record.planTitle,
                            subtitle:
                                "\(record.startedAt.formatted(Self.dayFormat)) · \(record.durationMinutes) 分",
                            trailing: {
                                Text("\(record.completionPercent)%")
                                    .font(Theme.rowMeta)
                                    .foregroundStyle(Theme.secondaryText)
                                    .monospacedDigit()
                            }
                        )
                    }
                }
            }
        }
    }

    private static let dayFormat: Date.FormatStyle =
        .dateTime.month(.defaultDigits).day(.defaultDigits)
}

/// The three lessons as they appear on the tile row.
///
/// `day` still points into the existing seven-lesson `LabCourse`, so the tiles
/// open real content today. Which of the seven each tile should absorb is a
/// content decision, not a layout one — see the redesign doc.
private struct LessonTile: Identifiable {
    let day: Int
    let title: String
    /// How long it takes and whether it needs you to be in the gym. The
    /// three-icon grid this replaced had no room for either, and "到店做" is
    /// the thing that decides whether you can start it right now.
    let detail: String
    let pose: MascotPose

    var id: Int { day }

    static let all: [LessonTile] = [
        LessonTile(day: 2, title: "先去哪个区", detail: "12 分钟 · 到店做", pose: .point),
        LessonTile(day: 3, title: "做对了什么感觉", detail: "15 分钟 · 到店做", pose: .dumbbell),
        LessonTile(day: 6, title: "怎么排一周", detail: "10 分钟 · 在家看", pose: .stretch),
    ]
}

struct GeneratedPlanResultCard: View {
    let plan: WorkoutPlan
    let action: () -> Void

    private var focusLabel: String {
        let labels = plan.strengthExercises
            .compactMap(\.libraryMuscleLabel)
            .flatMap { label in
                label.components(separatedBy: " · ")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
        let unique = labels.reduce(into: [String]()) { result, label in
            if !result.contains(label) { result.append(label) }
        }
        return unique.prefix(3).joined(separator: " · ")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                PlanThumbnail(symbol: "sparkles", size: 52)

                VStack(alignment: .leading, spacing: 4) {
                    Text("AI 计划已生成")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.primary)
                    Text(plan.title)
                        .font(Theme.cardTitle)
                        .foregroundStyle(Theme.mainText)
                    Text(
                        focusLabel.isEmpty
                            ? "\(plan.strengthExercises.count) 个动作 · 来自动作库"
                            : "\(plan.strengthExercises.count) 个动作 · 重点 \(focusLabel)"
                    )
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                }

                Spacer(minLength: 6)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .card(selected: true, filled: Theme.lightOrange.opacity(0.35), padding: 14)
        .accessibilityLabel("查看 AI 计划：\(plan.title)")
    }
}

// MARK: - Plan tab

/// Today's plan and the user's own record. Every number is read back from
/// storage — a new account sees zeros, not a fake streak.
/// /plan/today — 我的计划, reached from the profile sheet.
///
/// The same body that used to be the fourth tab. It is a pushed screen rather
/// than a section inside the sheet because 开始今天的训练 has to push
/// `.strength` onto the root stack, and a sheet cannot push onto the stack
/// underneath it.
struct MyPlanView: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Binding var path: [Route]

    var body: some View {
        MobileAppShell {
            // .large rather than .navBar: the nav-bar style drops the subtitle,
            // and the subtitle is where the welcome answers are read back.
            PageHeader(
                title: "我的计划",
                subtitle: store?.profile()?.summary ?? "今天的安排和你的记录",
                onBack: { path.removeLast() }
            )

            HomePlanTab(path: $path)
        } bottom: {
            BottomBar {
                if session.canStartWorkout {
                    PrimaryButton(title: "开始今天的训练") {
                        session.enterStrength()
                        path.append(.strength)
                    }
                } else {
                    PrimaryButton(
                        title: session.isPlanLoading ? "正在生成计划…" : "生成今天的计划",
                        enabled: !session.isPlanLoading
                    ) {
                        Task { await session.syncPlan(generateIfMissing: true) }
                    }
                }
            }
        }
    }
}

private struct HomePlanTab: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Binding var path: [Route]

    @Query(
        filter: #Predicate<SessionRecord> { $0.endedAt != nil },
        sort: \SessionRecord.startedAt,
        order: .reverse
    )
    private var sessions: [SessionRecord]

    private var stats: TrainingStats {
        TrainingStats(sessions: visibleSessions, weeklyTarget: store?.weeklyTarget ?? 4)
    }

    private var visibleSessions: [SessionRecord] {
        session.usesDemoData ? sessions : sessions.filter { !$0.isSamplePlan }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                if session.canStartWorkout {
                    todayCard
                } else {
                    planStatusCard
                }

                WeekStripe(stats: stats)

                MetricRow(metrics: stats.tiles)

                if !visibleSessions.isEmpty {
                    historySection
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 16)
        }
    }

    // MARK: Sections

    private var planStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PlanThumbnail(
                    symbol: session.isPlanLoading ? "sparkles" : "arrow.clockwise",
                    size: 56
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(session.isPlanLoading ? "正在生成今天的计划" : "还没有可用计划")
                        .font(Theme.cardTitle)
                        .foregroundStyle(Theme.mainText)
                    Text(
                        session.planError
                            ?? "AI 会读取你的目标、场地和身体状况，动作只从真实动作库里选择。"
                    )
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !session.isPlanLoading {
                GhostButton(title: "重新生成", symbol: "arrow.clockwise") {
                    Task { await session.syncPlan(generateIfMissing: true) }
                }
            }
        }
        .card(selected: session.isPlanLoading)
    }

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                PlanThumbnail(symbol: session.plan.symbol, size: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text("今天")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.primary)
                    Text(session.plan.title)
                        .font(Theme.cardTitle)
                        .foregroundStyle(Theme.mainText)
                    Text(session.plan.tags.joined(separator: " · "))
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondaryText)
                }

                Spacer(minLength: 8)
            }

            VStack(spacing: 8) {
                ForEach(session.plan.sections) { section in
                    HStack(spacing: 8) {
                        Image(systemName: section.kind.symbol)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.primary)
                            .frame(width: 18)

                        Text(section.kind.title)
                            .font(Theme.body)
                            .foregroundStyle(Theme.mainText)

                        Spacer(minLength: 8)

                        Text(section.duration)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .monospacedDigit()
                    }
                }
            }

            HStack(spacing: 8) {
                GhostButton(title: "查看完整计划", symbol: "list.bullet") {
                    path.append(.legDay)
                }

                GhostButton(title: "换个计划", symbol: "square.grid.2x2", tint: Theme.secondaryText) {
                    path.append(.plans)
                }
            }
        }
        .card(selected: true)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "最近训练", detail: stats.weeklyHeadline)

            VStack(spacing: 8) {
                ForEach(visibleSessions.prefix(3)) { record in
                    HistoryRow(record: record)
                }
            }
        }
    }
}

/// Quiet section label used down the plan tab.
private struct SectionTitle: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Theme.cardTitle)
                .foregroundStyle(Theme.mainText)

            Spacer(minLength: 8)

            if let detail {
                Text(detail)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

private struct HistoryRow: View {
    let record: SessionRecord

    private static let dayFormat: Date.FormatStyle =
        .dateTime.month(.defaultDigits).day(.defaultDigits)

    var body: some View {
        HStack(spacing: 10) {
            Image(
                systemName: record.completionPercent >= 100
                    ? "checkmark.circle.fill" : "circle.lefthalf.filled"
            )
            .font(.system(size: 15))
            .foregroundStyle(record.completionPercent >= 100 ? Theme.success : Theme.primary)

            VStack(alignment: .leading, spacing: 2) {
                Text(record.planTitle)
                    .font(Theme.body)
                    .foregroundStyle(Theme.mainText)
                Text(record.startedAt.formatted(Self.dayFormat))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
            }

            Spacer(minLength: 8)

            Text("\(record.durationMinutes) 分钟 · \(record.completionPercent)%")
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryText)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface)
        )
    }
}
