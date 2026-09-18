import SwiftUI

/// /workout/strength
struct StrengthCoachView: View {
    @Environment(WorkoutSession.self) private var session
    @Binding var path: [Route]

    @State private var confirmEnd = false
    @State private var realtime = RealtimeSession()
    @State private var realtimeDraft = ""
    @State private var showsWeightPicker = false
    @State private var weightDraft: Double = 10
    /// Carries the alternatives with the presentation rather than alongside it.
    ///
    /// Two separate pieces of state did not work: `isPresented` flipped and the
    /// sheet built its content before the freshly assigned array was visible,
    /// so the list came up empty. Calling `alternatives()` from inside the
    /// sheet body was worse — a catalogue scan per evaluation, with row
    /// identifiers reassigned underneath the user's finger.
    @State private var swapRequest: SwapRequest?
    @AppStorage(VoiceOutput.key) private var voiceEnabled = false

    @ViewBuilder
    var body: some View {
        if session.exercises.isEmpty {
            planLoadingView
        } else {
            workoutView
        }
    }

    /// A DEBUG deep link can render this destination before the asynchronous
    /// plan sync finishes. Keep that transient state out of `currentExercise`,
    /// whose progress APIs intentionally require a real exercise.
    private var planLoadingView: some View {
        MobileAppShell {
            PageHeader(
                title: "训练中",
                style: .navBar,
                onBack: { path.removeLast() }
            )

            Spacer()
            if session.isPlanLoading {
                ProgressView("正在加载训练计划…")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                ContentUnavailableView(
                    "还没有可用计划",
                    systemImage: "list.bullet.clipboard",
                    description: Text("先回到我的计划生成今天的训练，再开练。")
                )
            }
            Spacer()
        }
    }

    /// The transcript only earns the screen once it has something in it.
    ///
    /// Live and muted it had nothing, so the page was a small card, a status
    /// pill, one sentence, and then half a screen of white. The movement fills
    /// that space instead, and the transcript pushes it up when the coach
    /// actually says something.
    private var showsTranscript: Bool {
        session.usesDemoData
            ? !session.strength.messages.isEmpty
            : !realtime.messages.isEmpty
    }

    private var workoutView: some View {
        MobileAppShell {
            // Back is 结束训练: leaving mid-workout is ending it, and saying so
            // here removes the fourth stacked row the bottom bar used to carry.
            PageHeader(
                title: "训练中",
                style: .navBar,
                onBack: { confirmEnd = true }
            ) {
                VoiceToggleButton()
            }

            ExerciseFocus(
                kicker: session.exerciseProgressLabel,
                name: session.currentExerciseName,
                metrics: session.strengthMetrics,
                setProgress: session.setProgressLabel,
                venue: session.trainingVenue,
                exercise: session.currentExercise,
                tips: session.isResting ? [] : Array(session.currentExercise.libraryCoachingTips.prefix(2)),
                compact: showsTranscript
            ) {
                accessory
            }
            // Without the transcript there is nothing under this block, so it
            // takes the slack and the illustration grows into it instead of
            // leaving half a screen of white above the voice bar.
            .frame(maxHeight: showsTranscript ? nil : .infinity)

            if showsTranscript {
                if session.usesDemoData {
                    ChatThread(
                        messages: session.strength.messages,
                        isTyping: session.strength.isTyping
                    )
                    .frame(maxHeight: .infinity)
                    .layoutPriority(1)
                } else {
                    RealtimeCoachPanel(
                        session: realtime,
                        isMuted: !voiceEnabled,
                        hidesEmptyHint: true
                    )
                }
            }

            if !session.usesDemoData, voiceEnabled, !showsTranscript {
                // Status only — the transcript would be an empty scroll view,
                // and `realtime-status` has to stay on screen for the live
                // handshake check. Muted needs no row: the talk button below
                // already reads 语音已静音, and two of those is one too many.
                RealtimeStatusRow(session: realtime, isMuted: false)
            }
        } bottom: {
            // In the bottom slot rather than at the end of the content: the
            // page's scroll view sits over that space and swallowed the taps,
            // and this notice is about the microphone directly below it.
            VStack(spacing: 0) {

                // Live and muted, a failed turn or a refused microphone made no
                // sound and no message, so it read as the phone being silent.
                if let issue = voiceIssue {
                    FineNotice(text: issue, kind: .warning)
                        .padding(.horizontal, Theme.pagePadding)
                        .padding(.bottom, 4)
                        .accessibilityIdentifier("workout-voice-issue")
                }

                pageControls
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.phase)
        .onAppear {
            session.enterStrength()
            guard !session.usesDemoData else { return }
            configureRealtime()
            // Muted: no socket, no microphone, no MiniMax session. Walking into
            // the gym shouldn't start a live conversation on its own.
            if voiceEnabled { realtime.connect() }
        }
        .onChange(of: session.realtimeCoachContext) {
            guard !session.usesDemoData else { return }
            configureRealtime()
        }
        .onChange(of: voiceEnabled) {
            guard !session.usesDemoData else { return }
            if voiceEnabled {
                configureRealtime()
                realtime.connect()
            } else {
                realtime.disconnect()
            }
        }
        .onDisappear { realtime.disconnect() }
        .sheet(item: $swapRequest) { request in
            SwapPicker(
                current: request.current,
                muscleLabel: request.muscleLabel,
                alternatives: request.options,
                onPick: { replacement in
                    session.swapCurrentExercise(for: replacement)
                    swapRequest = nil
                }
            )
        }
        .sheet(isPresented: $showsWeightPicker) {
            WeightPicker(
                kg: $weightDraft,
                previous: session.lastWeightForCurrentExercise?.weight,
                onDone: { kg in
                    session.setCurrentWeight(kg)
                    showsWeightPicker = false
                },
                onClear: {
                    session.clearCurrentWeight()
                    showsWeightPicker = false
                }
            )
        }
        .confirmationDialog("结束本次训练？", isPresented: $confirmEnd, titleVisibility: .visible) {
            // Sets are already logged, so ending early goes to the review and
            // reports the partial session rather than discarding it.
            Button("结束并查看复盘") {
                session.enterReview()
                path.replaceLast(with: .review)
            }
            Button("继续训练", role: .cancel) {}
        }
    }

    /// The page's own bottom controls, under whatever notice is showing.
    @ViewBuilder
    private var pageControls: some View {
        if session.phase == .strengthComplete {
            BottomBar {
                // A workout with no cardio block goes straight to the review.
                // It used to offer 有氧 either way and then invent one.
                if session.hasCardio {
                    PrimaryButton(title: "接着做有氧") {
                        session.enterCardio()
                        path.replaceLast(with: .cardio)
                    }
                } else {
                    PrimaryButton(title: "练完了，看复盘") {
                        session.enterReview()
                        path.replaceLast(with: .review)
                    }
                }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if session.usesDemoData {
            CoachInputBar(thread: session.strength) {
                confirmEnd = true
            }
        } else {
            BottomBar {
                RealtimeCoachControls(
                    session: realtime,
                    draft: $realtimeDraft,
                    isMuted: !voiceEnabled
                )
            }
        }
    }

    /// Whatever the voice path most recently failed at, in one place.
    private var voiceIssue: String? {
        if session.usesDemoData { return session.strength.voiceNotice }
        guard voiceEnabled else { return nil }
        if let issue = realtime.turnIssue { return issue }
        if let issue = realtime.microphoneIssue { return issue }
        if case .failed(let message) = realtime.status { return message }
        return nil
    }

    private func configureRealtime() {
        realtime.configure(
            style: session.aiStyle,
            state: session.realtimeCoachContext,
            memories: session.realtimeMemories
        )
    }

    @ViewBuilder
    private var accessory: some View {
        VStack(alignment: .leading, spacing: 10) {
            weightRow

            if session.isResting {
                RestTimer(remaining: session.restRemaining) {
                    session.skipRest()
                }
                .transition(.opacity)
            } else {
                HStack(spacing: 10) {
                    SetProgressDots(
                        total: session.currentExercise.sets,
                        completed: session.completedSetsForCurrentExercise
                    )

                    Spacer(minLength: 8)

                    if session.phase == .strengthActive {
                        // The machine being taken is the ordinary case at peak
                        // hour, and the only way out of it used to be ending
                        // the session.
                        Button {
                            swapRequest = SwapRequest(
                                current: session.currentExerciseName,
                                muscleLabel: session.currentExercise.libraryMuscleLabel ?? "",
                                options: session.alternatives()
                            )
                        } label: {
                            Label("换一个", systemImage: "arrow.2.squarepath")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("workout-swap")

                        GhostButton(title: "完成这组", symbol: "checkmark") {
                            session.completeCurrentSet()
                        }
                    } else {
                        Label("力量完成", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.success)
                    }
                }
            }
        }
    }

    /// Asks for the weight once per movement, and offers last time's number as
    /// the answer.
    ///
    /// Every set used to log `weight = nil` because nothing on this screen
    /// could set one, so history could only ever say "you trained". One tap on
    /// 就用这个 fixes that for the whole movement.
    @ViewBuilder
    private var weightRow: some View {
        if let weight = session.currentWeight {
            Button {
                weightDraft = weight
                showsWeightPicker = true
            } label: {
                HStack(spacing: 6) {
                    Text(Format.kg(weight))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.mainText)
                        .monospacedDigit()
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                    if let history = session.lastWeightForCurrentExercise {
                        Text("· \(history.label)")
                            .font(Theme.rowMeta)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("workout-weight-set")
        } else if let history = session.lastWeightForCurrentExercise {
            HStack(spacing: 8) {
                Text("\(history.label) · \(history.relativeDay)")
                    .font(Theme.rowMeta)
                    .foregroundStyle(Theme.secondaryText)

                Button("就用这个") {
                    session.setCurrentWeight(history.weight)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .accessibilityIdentifier("workout-weight-reuse")

                Button("改") {
                    weightDraft = session.weightPickerSeed
                    showsWeightPicker = true
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
            }
        } else {
            Button {
                weightDraft = session.weightPickerSeed
                showsWeightPicker = true
            } label: {
                Label("填一下重量", systemImage: "scalemass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.primary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("workout-weight-add")
        }
    }
}

// MARK: - Swap picker

/// One tap's worth of swap state: who is being replaced and by what.
struct SwapRequest: Identifiable {
    let current: String
    let muscleLabel: String
    let options: [ExerciseDefinition]

    var id: String { current }
}

/// Alternatives for the movement in progress.
///
/// Ranked by which muscles they share, not by name: 绳索面拉 and 哑铃俯身侧平举
/// have nothing in common in their names and almost everything in what they
/// train. The header says which muscle is being matched so the list does not
/// look arbitrary.
struct SwapPicker: View {
    let current: String
    let muscleLabel: String
    let alternatives: [ExerciseDefinition]
    let onPick: (ExerciseDefinition) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("换掉\(current)")
                    .font(Theme.cardTitle)
                    .foregroundStyle(Theme.mainText)
                Text(
                    muscleLabel.isEmpty
                        ? "下面几个练到差不多的地方。"
                        : "下面几个同样练\(muscleLabel)。"
                )
                .font(Theme.rowMeta)
                .foregroundStyle(Theme.secondaryText)
            }

            if alternatives.isEmpty {
                Text("这个动作暂时没有合适的替代。可以先跳过，或者按住说话问教练。")
                    .font(Theme.rowMeta)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                FineList {
                    // Iterated directly rather than over `enumerated()`. With
                    // `Array(alternatives.enumerated())` and `id: \.element.id`
                    // the row identity comes from the movement while the
                    // closure captures a tuple, and SwiftUI paired a reused row
                    // with a neighbour's action: tapping 臀桥 swapped in 臀推.
                    ForEach(alternatives) { item in
                        Button {
                            onPick(item)
                        } label: {
                            FineRow(
                                showsDivider: item.id != alternatives.first?.id,
                                leading: { ExerciseArtwork(exercise: item, size: Theme.rowThumb) },
                                title: item.name,
                                subtitle: "\(item.equipmentLabel) · \(item.prescription)",
                                trailing: { FineChevron() }
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("swap-\(item.id)")
                    }
                }
            }

            // Swapping is not skipping, and the review needs to reflect that.
            Text("已经做完的组数会留在新动作上。")
                .font(Theme.rowMeta)
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.height(alternatives.isEmpty ? 220 : 330)])
    }
}

// MARK: - Weight picker

/// Two steppers and a confirm. Deliberately not a text field: typing "12.5"
/// with one hand and chalk on the other is worse than tapping + four times.
struct WeightPicker: View {
    @Binding var kg: Double
    let previous: Double?
    let onDone: (Double) -> Void
    let onClear: () -> Void

    private let step: Double = 2.5

    var body: some View {
        VStack(spacing: 18) {
            Text("这一组用多少")
                .font(Theme.cardTitle)
                .foregroundStyle(Theme.mainText)

            HStack(spacing: 22) {
                stepButton("minus") { kg = max(step, kg - step) }

                VStack(spacing: 2) {
                    Text(Format.kg(kg))
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Theme.mainText)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    if let previous, previous > 0 {
                        Text("上次 \(Format.kg(previous))")
                            .font(Theme.rowMeta)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .frame(minWidth: 120)

                stepButton("plus") { kg = min(300, kg + step) }
            }

            PrimaryButton(title: "就用这个") { onDone(kg) }
                .accessibilityIdentifier("weight-picker-done")

            Button("这个动作不记重量") {
                onClear()
            }
            .font(Theme.rowMeta)
            .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 26)
        .padding(.bottom, 18)
        .presentationDetents([.height(300)])
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Theme.lightOrange))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == "plus" ? "加 2.5 公斤" : "减 2.5 公斤")
    }
}

// MARK: - Focus

/// The movement you are on, with the illustration as the subject.
///
/// The card this replaces put a 44pt thumbnail in its top-right corner. 今天
/// had just taught that the illustrations are what you read, so shrinking one
/// to a corner badge at the moment it matters most was the break in the page.
private struct ExerciseFocus<Accessory: View>: View {
    let kicker: String
    let name: String
    let metrics: String
    let setProgress: String
    let venue: String?
    let exercise: Exercise
    let tips: [String]
    /// Hands the height back to the transcript once the coach is talking.
    let compact: Bool
    @ViewBuilder var accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            artwork
                .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity)

            VStack(alignment: .leading, spacing: 3) {
                Text(kicker)
                    .font(Theme.rowMeta.weight(.semibold))
                    .foregroundStyle(Theme.primary)

                Text(name)
                    .font(compact ? Theme.navTitle : Font.title2.weight(.bold))
                    .foregroundStyle(Theme.mainText)

                HStack(spacing: 6) {
                    Text(metrics)
                        .font(Theme.bodyStrong)
                        .foregroundStyle(Theme.secondaryText)
                        .monospacedDigit()
                        .contentTransition(.numericText())

                    if let venue {
                        Text("·").foregroundStyle(Theme.tertiaryText)
                        Text(venue)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
            }

            Text(setProgress)
                .font(Theme.body.weight(.semibold))
                .foregroundStyle(Theme.mainText)
                .monospacedDigit()
                .contentTransition(.numericText())

            if !tips.isEmpty, !compact {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(tips, id: \.self) { tip in
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(Theme.primary)
                                .frame(width: 4, height: 4)
                                .padding(.top, 7)
                            Text(tip)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.mainText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            accessory
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var artwork: some View {
        if let definition = ExerciseCatalog.exercise(id: exercise.id) {
            // 132 rather than 92 once the coach is talking. This page has no
            // scroll view, so the compact size is a hard constraint — at 210
            // the content overflowed and covered the input bar, which left the
            // send button drawn on screen and not hittable. 132 is as much as
            // fits.
            ExerciseArtwork(exercise: definition, size: compact ? 132 : 210)
        } else {
            Mascot(pose: .dumbbell, size: compact ? 110 : 170)
        }
    }
}

/// One line of live-coach state, without the transcript under it.
private struct RealtimeStatusRow: View {
    let session: RealtimeSession
    let isMuted: Bool

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isMuted ? Theme.secondaryText : Theme.success)
                .frame(width: 7, height: 7)

            Text(isMuted ? "语音已静音" : session.status.label)
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .accessibilityIdentifier("realtime-status")

            Spacer(minLength: 8)

            if case .failed = session.status, !isMuted {
                Button("重连") { session.retry() }
                    .font(Theme.caption)
                    .foregroundStyle(Theme.primary)
            }
        }
        .padding(.horizontal, Theme.pagePadding)
    }
}
