import SwiftUI

/// /workout/cardio
struct CardioCoachView: View {
    @Environment(WorkoutSession.self) private var session
    @Binding var path: [Route]

    @State private var confirmEnd = false
    @State private var realtime = RealtimeSession()
    @State private var realtimeDraft = ""
    @AppStorage(VoiceOutput.key) private var voiceEnabled = false

    var body: some View {
        MobileAppShell {
            PageHeader(
                title: "有氧陪练",
                style: .navBar,
                onBack: { confirmEnd = true }
            ) {
                VoiceToggleButton()
            }

            // Same sticky task card component as the strength page.
            CurrentTaskCard(
                title: session.cardioName,
                metrics: session.cardioPrescription,
                progressLabel: session.cardioProgressLabel,
                progress: session.cardioProgress,
                pose: session.phase == .cardioComplete ? .thumbsUp : .jogging
            ) {
                if session.phase != .cardioComplete {
                    HStack {
                        Spacer(minLength: 0)
                        GhostButton(title: "完成有氧", symbol: "flag.checkered") {
                            session.completeCardio()
                        }
                    }
                }
            }

            if session.usesDemoData {
                ChatThread(
                    messages: session.cardio.messages,
                    isTyping: session.cardio.isTyping
                )
                .frame(maxHeight: .infinity)
                .layoutPriority(1)
            } else {
                RealtimeCoachPanel(session: realtime, isMuted: !voiceEnabled)
            }

        } bottom: {
            // Same as the strength page: in the bottom slot, because the
            // transcript's scroll view sits over the end of the content and
            // swallowed the taps.
            VStack(spacing: 0) {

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
            session.enterCardio()
            guard !session.usesDemoData else { return }
            configureRealtime()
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

    /// The page's own bottom controls, under whatever notice is showing.
    @ViewBuilder
    private var pageControls: some View {
        Group {
            if session.phase == .cardioComplete {
                BottomBar {
                    PrimaryButton(title: "有氧完成，查看复盘") {
                        session.enterReview()
                        path.replaceLast(with: .review)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if session.usesDemoData {
                CoachInputBar(thread: session.cardio) {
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
    }

    private var voiceIssue: String? {
        if session.usesDemoData { return session.cardio.voiceNotice }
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
}
