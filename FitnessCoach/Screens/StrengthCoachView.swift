import SwiftUI

/// /workout/strength
struct StrengthCoachView: View {
    @Environment(WorkoutSession.self) private var session
    @Binding var path: [Route]

    @State private var confirmEnd = false
    @State private var realtime = RealtimeSession()
    @State private var realtimeDraft = ""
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
                title: "力量陪练",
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
                    description: Text("先回到我的计划生成今天的训练，再进入力量陪练。")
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
                title: "力量陪练",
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
            } else if !session.usesDemoData, voiceEnabled {
                // Status only — the transcript would be an empty scroll view,
                // and `realtime-status` has to stay on screen for the live
                // handshake check. Muted needs no row: the talk button below
                // already reads 语音已静音, and two of those is one too many.
                RealtimeStatusRow(session: realtime, isMuted: false)
            }
        } bottom: {
            if session.phase == .strengthComplete {
                BottomBar {
                    PrimaryButton(title: "力量部分完成，进入有氧") {
                        session.enterCardio()
                        path.replaceLast(with: .cardio)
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

    private func configureRealtime() {
        realtime.configure(
            style: session.aiStyle,
            state: session.realtimeCoachContext,
            memories: session.realtimeMemories
        )
    }

    @ViewBuilder
    private var accessory: some View {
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
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.primary)

                Text(name)
                    .font(.system(size: compact ? 20 : 25, weight: .bold))
                    .foregroundStyle(Theme.mainText)

                HStack(spacing: 6) {
                    Text(metrics)
                        .font(Theme.bodyStrong)
                        .foregroundStyle(Theme.secondaryText)
                        .monospacedDigit()
                        .contentTransition(.numericText())

                    if let venue {
                        Text("·").foregroundStyle(Theme.border)
                        Text(venue)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
            }

            Text(setProgress)
                .font(.system(size: 15, weight: .semibold))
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
            ExerciseArtwork(exercise: definition, size: compact ? 92 : 210)
        } else {
            Mascot(pose: .dumbbell, size: compact ? 76 : 170)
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
