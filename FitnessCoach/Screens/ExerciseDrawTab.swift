import SwiftUI

/// /exercises/draw — 抽卡复习.
///
/// The card picker used to be a home tab, which made an optional review game
/// look like one of the app's three answers to "what do I do now". It is a
/// pushed screen reached from 我的计划 instead.
struct ExerciseDrawView: View {
    @Binding var path: [Route]

    var body: some View {
        ExerciseDrawTab(path: $path)
    }
}

/// Deal a movement, keep it or pass on it, hand the kept sequence to the same
/// coached workout the rest of the app runs.
///
/// The screen used to open on a camera row — 先拍一下健身房 — which is no
/// longer how the app learns what is in the room. The pool comes from the
/// equipment checklist through `ExerciseCatalog.available(for:)`, so there is
/// nothing to ask here: the cards are already ones this gym can do.
struct ExerciseDrawTab: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Binding var path: [Route]

    @State private var selectedIDs: [String] = []
    @State private var candidateID: String?
    @State private var cardOffset: CGFloat = 0

    private var selected: [ExerciseDefinition] {
        selectedIDs.compactMap(ExerciseCatalog.exercise)
    }

    private var candidate: ExerciseDefinition? {
        candidateID.flatMap(ExerciseCatalog.exercise)
    }

    private var profile: UserProfile {
        store?.profile() ?? UserProfile()
    }

    var body: some View {
        MobileAppShell {
            PageHeader(
                title: "抽卡复习",
                style: .navBar,
                onBack: { path.removeLast() }
            ) {
                FineDetail(
                    text: progressLabel,
                    tint: selected.count >= 3 ? Theme.success : Theme.secondaryText
                )
            }

            VStack(alignment: .leading, spacing: 10) {
                if !selected.isEmpty {
                    keptStrip
                }

                Spacer(minLength: 0)

                if let candidate {
                    DrawCandidateCard(exercise: candidate)
                        .offset(y: cardOffset)
                        .gesture(
                            DragGesture(minimumDistance: 18)
                                .onChanged { value in
                                    cardOffset = value.translation.height * 0.35
                                }
                                .onEnded { value in
                                    if value.translation.height < -60 {
                                        accept(candidate)
                                    } else if value.translation.height > 60 {
                                        replaceCandidate()
                                    } else {
                                        withAnimation(.spring(response: 0.25)) { cardOffset = 0 }
                                    }
                                }
                        )
                        .accessibilityIdentifier("draw-candidate-\(candidate.id)")
                } else {
                    Text("这间房里的动作抽完了")
                        .font(Theme.rowMeta)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.pagePadding)
            .frame(maxHeight: .infinity, alignment: .top)
        } bottom: {
            BottomBar {
                VStack(spacing: 8) {
                    if let candidate {
                        decisionRow(candidate)
                    }

                    if selected.count >= 3 {
                        PrimaryButton(title: "用这 \(selected.count) 个动作开练") {
                            guard session.configureDrawnWorkout(selected) else { return }
                            session.enterStrength()
                            path.append(.strength)
                        }
                        .accessibilityIdentifier("start-drawn-workout")
                    }
                }
            }
        }
        .onAppear {
            if candidateID == nil { dealNext() }
        }
    }

    /// `0 / 3–6` asked the reader to work out what was wanted. This says it.
    private var progressLabel: String {
        let short = 3 - selected.count
        if short > 0 { return "还差 \(short) 个" }
        if selected.count >= 6 { return "满了" }
        return "可以开练了"
    }

    private var keptStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(selected.enumerated()), id: \.element.id) { index, exercise in
                    Button {
                        selectedIDs.removeAll { $0 == exercise.id }
                        dealNext()
                    } label: {
                        HStack(spacing: 5) {
                            Text("\(index + 1)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.primary)
                                .monospacedDigit()
                            Text(exercise.name)
                                .font(Theme.chipLabel)
                                .foregroundStyle(Theme.mainText)
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Theme.tertiaryText)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                                .fill(Theme.lightOrange)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    /// 加入 is the decision; 换一个 is getting out of the way of it. Equal
    /// halves made them read as a genuine either/or, so the quiet one is
    /// pinned narrow and 加入 takes everything that is left.
    private func decisionRow(_ exercise: ExerciseDefinition) -> some View {
        HStack(spacing: 8) {
            Button {
                replaceCandidate()
            } label: {
                Text("换一个")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 104, height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
                            .fill(Theme.surface)
                    )
            }
            .buttonStyle(.plain)

            Button {
                accept(exercise)
            } label: {
                Text("加入")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
                            .fill(Theme.primary)
                    )
            }
            .buttonStyle(.plain)
            .disabled(selected.count >= 6)
        }
    }

    private var pool: [ExerciseDefinition] {
        ExerciseCatalog.available(for: profile)
    }

    private func accept(_ exercise: ExerciseDefinition) {
        guard selected.count < 6 else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            selectedIDs.append(exercise.id)
            cardOffset = -120
        }
        dealNext()
    }

    private func replaceCandidate() {
        withAnimation(.easeInOut(duration: 0.18)) { cardOffset = 120 }
        dealNext()
    }

    private func dealNext() {
        let desired: ExerciseCategory? = switch selected.count {
        case 0: .strength
        case 1: .core
        case 2: .cardio
        case 3: .mobility
        default: nil
        }
        let unused = pool.filter { !selectedIDs.contains($0.id) && $0.id != candidateID }
        let matching = desired.map { category in unused.filter { $0.category == category } } ?? unused
        candidateID = (matching.isEmpty ? unused : matching).randomElement()?.id
        cardOffset = 0
    }
}

/// The dealt card. Picture, name, what it trains, two cues — and nothing else.
///
/// It used to carry a 2pt orange border, a 力量 pill, a 进阶 label and two
/// black filled checkmarks, which is four kinds of emphasis competing over one
/// movement. The illustration is the card; the border was drawing a frame
/// around a frame.
private struct DrawCandidateCard: View {
    let exercise: ExerciseDefinition

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ExerciseArtwork(exercise: exercise, size: 230)
                .frame(maxWidth: .infinity)

            Text(exercise.name)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Theme.mainText)

            Text("\(exercise.muscleLabel) · \(exercise.equipmentLabel) · \(exercise.prescription)")
                .font(Theme.rowMeta)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(2)
                .padding(.top, 3)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(exercise.coachingTips.prefix(2), id: \.self) { tip in
                    HStack(alignment: .top, spacing: 8) {
                        Rectangle()
                            .fill(Theme.primary)
                            .frame(width: 7, height: 1)
                            .padding(.top, 8)
                        Text(tip)
                            .font(Theme.rowMeta)
                            .foregroundStyle(Theme.mainText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }
            }
            .padding(.top, 10)
        }
    }
}
