import SwiftUI

/// 本周部位 — which body parts this week's sets actually landed on.
///
/// The obvious drawing for this is an anatomy figure with the worked muscles
/// shaded. It is also the wrong one here: the app owns twelve coarse groups,
/// not thirty-six named muscles, and a shaded body would claim a precision the
/// data does not have — on top of reading as a block of colour in a design
/// built out of hairlines.
///
/// So: one row per group, the same grammar as `WeekStripe`. A 3pt rule, filled
/// to the group's share of the busiest group. Nothing here is scaled against
/// the week's total, because a set of bench press counts for 胸, 肩 and 手臂
/// at once and those shares would add up past 100%.
struct MuscleStripe: View {
    let stats: TrainingStats

    /// Wide enough that 1 set against 8 is visibly different, narrow enough
    /// that a full bar stays a detail rather than a divider.
    private static let barWidth: CGFloat = 132

    var body: some View {
        if !stats.muscleLoads.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                FineLabel(text: "本周部位") {
                    FineDetail(text: "\(stats.weeklySets) 组", tint: Theme.primary)
                }

                VStack(spacing: 7) {
                    ForEach(stats.muscleLoads) { load in
                        row(load)
                    }
                }

                if !stats.untrainedParts.isEmpty {
                    Text(
                        "还没练到："
                            + stats.untrainedParts.map(\.label).joined(separator: " · ")
                    )
                    .font(Theme.rowMeta)
                    .foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }

    private func row(_ load: MuscleLoad) -> some View {
        // Guarded rather than trusted: `heaviestMuscleLoad` is only non-zero
        // because a row exists, and a future caller could hand over a hand-made
        // stats value where it is not.
        let peak = max(1, stats.heaviestMuscleLoad)
        let share = min(1, Double(load.sets) / Double(peak))

        return HStack(spacing: 10) {
            Text(load.group.label)
                .font(Theme.rowMeta)
                .foregroundStyle(Theme.mainText)
                .lineLimit(1)

            // The bar is a fixed column rather than the leftover width. Let it
            // stretch and the busiest group draws an orange rule the width of
            // the page — heavier than anything else on a screen made of
            // hairlines, and heavier still when two groups tie at the top and
            // it happens twice.
            Spacer(minLength: 8)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.hairline)
                Capsule()
                    .fill(Theme.primary)
                    .frame(width: max(3, Self.barWidth * share))
            }
            .frame(width: Self.barWidth, height: 3)

            Text("\(load.sets)")
                .font(Theme.rowMeta)
                .monospacedDigit()
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 20, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(load.group.label) \(load.sets) 组")
    }
}
