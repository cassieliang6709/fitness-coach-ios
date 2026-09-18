import SwiftUI

/// 本周训练 — seven days, and how many of them you trained.
///
/// Was a filled card holding a title, a count, seven grey circles and a
/// progress bar: four separate drawings of the same number. The bar is gone
/// and the card is gone; an untrained day is a hairline ring rather than a
/// grey blob, so a week with two sessions reads as two marks on a line
/// instead of five absences.
struct WeekStripe: View {
    let stats: TrainingStats

    private var todayIndex: Int {
        let weekday = TrainingStats.trainingWeek.component(.weekday, from: .now)
        return (weekday + 5) % 7
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FineLabel(text: "本周训练") {
                FineDetail(
                    text: "\(stats.weeklyDone) / \(stats.weeklyTarget) 次",
                    tint: stats.weeklyDone > 0 ? Theme.primary : Theme.secondaryText
                )
            }

            HStack(spacing: 0) {
                ForEach(Array(TrainingStats.weekdayLabels.enumerated()), id: \.offset) {
                    index, day in
                    dayCell(index: index, label: day)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func dayCell(index: Int, label: String) -> some View {
        let done = stats.completedWeekdays.contains(index)
        let today = index == todayIndex

        return VStack(spacing: 6) {
            Text(label)
                .font(Theme.chipLabel)
                .foregroundStyle(today ? Theme.primary : Theme.secondaryText)

            ZStack {
                Circle()
                    .fill(done ? Theme.primary : .clear)
                    .frame(width: 24, height: 24)

                if !done {
                    Circle()
                        .strokeBorder(
                            today ? Theme.primary : Theme.hairline,
                            lineWidth: today ? 1.5 : 1
                        )
                        .frame(width: 24, height: 24)
                }

                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
    }
}
