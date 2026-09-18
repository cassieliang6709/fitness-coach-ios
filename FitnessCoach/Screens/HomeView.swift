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
        // A real `TabView`, not a drawing of one. The floating capsule it
        // replaces had no Liquid Glass, no badges, no minimise-on-scroll, and
        // no reselect-to-pop — and it sat stacked directly under 开练, so the
        // bottom of the screen carried a navigation control and an action
        // wearing the same orange. The tab bar is navigation only now, and the
        // action rides above it on the 今天 tab's own safe-area inset.
        TabView(selection: $tab) {
            tabBody {
                TodayTab(
                    recommendedIDs: $recommendedIDs,
                    peekID: $peekID,
                    path: $path
                )
                .safeAreaInset(edge: .bottom) {
                    PrimaryButton(title: startTitle, enabled: canStart) {
                        startToday()
                    }
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.bottom, 6)
                }
            }
            .tabItem { Label(HomeTab.today.label, systemImage: HomeTab.today.symbol) }
            .tag(HomeTab.today)

            tabBody {
                PlansTab(path: $path)
            }
            .tabItem { Label(HomeTab.plans.label, systemImage: HomeTab.plans.symbol) }
            .tag(HomeTab.plans)
        }
        .navigationTitle(tab.label)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { VoiceToggleButton() }
            ToolbarItem(placement: .topBarTrailing) {
                ProfileHeaderButton(
                    memoryCount: activeMemoryCount,
                    pose: tab == .today ? .point : .idle
                ) {
                    showsProfile = true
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

    /// Both tabs share one navigation bar. It is configured on the `TabView`
    /// rather than inside each tab: navigation modifiers applied within a tab
    /// do not reach the enclosing stack, which showed up as a home screen with
    /// no title and no avatar.
    @ViewBuilder
    private func tabBody(@ViewBuilder content: () -> some View) -> some View {
        MobileAppShell {
            content()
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
            let next = pool.filter(\.hasArtwork).randomElement() ?? pool.randomElement()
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

// MARK: - 今天

/// Where you are, what you own, what to do now — in that order.
///
/// The room comes first because it is what makes the movements below it
/// correct. It used to come first as a camera; it is now a row that opens the
/// equipment checklist, which is both faster and right more often.
private struct TodayTab: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Binding var recommendedIDs: [String]
    @Binding var peekID: String?
    @Binding var path: [Route]

    private var profile: UserProfile { store?.profile() ?? UserProfile() }

    var body: some View {
        PageScroll(spacing: 14, bottomPadding: 12) {
            PlaceRow(equipment: profile.equipment, confirmed: profile.gymEquipmentEdited) {
                path.append(.gymEquipment)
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
        // The checklist can remove the machine a card was standing on, so the
        // grid is redrawn when the room changes rather than on next launch.
        .onChange(of: profile.equipment) { _, _ in recommend() }
    }

    // MARK: Recommendation

    /// One movement per pattern, so four cards never come back as four pressing
    /// variations, and a different draw every time 换一批 is tapped.
    ///
    /// Candidates are picked at random rather than taken in catalogue order.
    /// In catalogue order the first matches are always the warm-up block, so
    /// the grid opened on four mat movements and 换一批 returned the same four.
    private func recommend() {
        // `available(for:)` already drops what the room cannot do — the
        // equipment gate moved into the catalogue so the grid, the library and
        // the generated plan cannot disagree about what is here.
        let pool = ExerciseCatalog.available(for: profile)

        var picked: [ExerciseDefinition] = []
        for category in [ExerciseCategory.strength, .strength, .core, .mobility] {
            let candidates = pool.filter { candidate in
                candidate.category == category
                    && !picked.contains(candidate)
                    && !picked.contains { $0.primaryMuscles == candidate.primaryMuscles }
            }
            // Movements with their own illustration first: a grid of four where
            // three are the generic mascot pose reads as a bug.
            let drawn = candidates.filter(\.hasArtwork).randomElement()
                ?? candidates.randomElement()
            if let drawn { picked.append(drawn) }
        }
        // Categories the room cannot serve leave gaps; fill them with whatever
        // is left rather than showing three cards.
        while picked.count < 4 {
            let rest = pool.filter { !picked.contains($0) }
            guard let filler = rest.filter(\.hasArtwork).randomElement() ?? rest.randomElement()
            else { break }
            picked.append(filler)
        }

        recommendedIDs = picked.prefix(4).map(\.id)
    }

}

/// 地点 — what this gym has, and a way in to change it.
///
/// Was a camera button. The photo path is still available inside the checklist,
/// but it is no longer the question this row asks: what the room contains is a
/// list, and a list is faster to correct than it is to photograph.
private struct PlaceRow: View {
    let equipment: [String]
    let confirmed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.lightOrange))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.bodyStrong)
                        .foregroundStyle(Theme.mainText)
                    Text(detail)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                FineChevron()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today-open-gym")
    }

    private var title: String {
        guard confirmed else { return "这家有什么器材？" }
        return "这家有 \(equipment.count) 件器材"
    }

    private var detail: String {
        guard confirmed, !equipment.isEmpty else {
            return "勾一下，只推荐你做得到的动作"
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
                    .foregroundStyle(session.isPlanLoading ? Theme.tertiaryText : Theme.primary)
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
                                    .foregroundStyle(Theme.tertiaryText)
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
        PageScroll(spacing: 18, bottomPadding: 16) {
            if session.canStartWorkout {
                todayCard
            } else {
                planStatusCard
            }

            WeekStripe(stats: stats)

            MuscleStripe(stats: stats)

            recordLine

            if !visibleSessions.isEmpty {
                historySection
            }
        }
    }

    // MARK: Sections

    private var planStatusCard: some View {
        FineNotice(
            text: session.planError
                ?? (session.isPlanLoading ? "正在生成今天的计划…" : "还没有今天的计划。"),
            kind: session.planError == nil ? .info : .warning,
            actionTitle: session.isPlanLoading ? nil : "生成",
            action: session.isPlanLoading
                ? nil
                : { Task { await session.syncPlan(generateIfMissing: true) } }
        )
    }

    /// 今天's plan, without saying it twice.
    ///
    /// The card used to print 热身 6 分钟 · 力量 18 组 · 有氧 15 分钟 as a
    /// subtitle and then the same three facts again as three rows underneath,
    /// inside a 2pt orange border. The rows are the content; the subtitle was
    /// a summary of what you could already see.
    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 今天 above the name rather than beside it: pushed to the
            // trailing edge the plan's own title read as a footnote to the word
            // 今天, which is the least informative thing on the page.
            VStack(alignment: .leading, spacing: 1) {
                Text("今天")
                    .font(Theme.sectionLabel)
                    .tracking(0.6)
                    .foregroundStyle(Theme.primary)
                Text(session.plan.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.mainText)
            }

            FineList {
                ForEach(Array(session.plan.sections.enumerated()), id: \.element.id) {
                    index, section in
                    FineRow(
                        showsDivider: index > 0,
                        leading: {
                            Image(systemName: section.kind.symbol)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.primary)
                        },
                        title: section.kind.title,
                        subtitle: nil,
                        trailing: {
                            Text(section.duration)
                                .font(Theme.rowMeta)
                                .foregroundStyle(Theme.secondaryText)
                                .monospacedDigit()
                        }
                    )
                }
            }

            // Side doors, in the same hairline chips the 我的计划 tab uses for
            // 动作库 and 抽卡复习. Two filled pills inside a bordered card was
            // three levels of container for one tap.
            HStack(spacing: 7) {
                Button { path.append(.legDay) } label: {
                    FineChip(text: "看完整计划")
                }
                .buttonStyle(.plain)

                Button { path.append(.plans) } label: {
                    FineChip(text: "换个计划")
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.top, 2)
        }
    }

    /// 连续打卡 / 累计训练 / 累计时长 were three filled tiles, each with a big
    /// number, and on a fresh install all three of those numbers were 0 — a
    /// third of the page spent saying nothing happened yet. One line.
    @ViewBuilder private var recordLine: some View {
        if stats.totalSessions > 0 {
            FineLabel(text: "我的记录") {
                FineDetail(text: stats.tiles.map { "\($0.value)" }.joined(separator: " · "))
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            FineLabel(text: "最近训练") {
                FineDetail(text: stats.weeklyHeadline)
            }

            FineList {
                ForEach(Array(visibleSessions.prefix(3).enumerated()), id: \.element.id) {
                    index, record in
                    HistoryRow(record: record, showsDivider: index > 0)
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
    var showsDivider = true

    private static let dayFormat: Date.FormatStyle =
        .dateTime.month(.defaultDigits).day(.defaultDigits)

    var body: some View {
        FineRow(
            showsDivider: showsDivider,
            leading: {
                Image(
                    systemName: record.completionPercent >= 100
                        ? "checkmark.circle.fill" : "circle.lefthalf.filled"
                )
                .font(.system(size: 14))
                .foregroundStyle(
                    record.completionPercent >= 100 ? Theme.success : Theme.primary
                )
            },
            title: record.planTitle,
            subtitle: record.startedAt.formatted(Self.dayFormat),
            trailing: {
                Text("\(record.durationMinutes) 分钟 · \(record.completionPercent)%")
                    .font(Theme.rowMeta)
                    .foregroundStyle(Theme.secondaryText)
                    .monospacedDigit()
            }
        )
    }
}
