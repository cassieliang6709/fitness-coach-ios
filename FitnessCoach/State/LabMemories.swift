import Foundation

/// Hands the lab's answers to the coach.
///
/// The lessons already ask, carefully, exactly what the coach needs to know —
/// the goal worth four weeks, the honest weekly availability, what "it worked"
/// would look like, how to cut a week that falls apart. All of it was written
/// to `UserDefaults`, where the only reader was the certificate page. The
/// coach, meanwhile, planned as though none of it had been said.
///
/// The mapping lives here rather than in `LabProgress` so the lesson store
/// stays a store, and so the whole set of things the lab teaches the coach can
/// be read in one place.
@MainActor
enum LabMemories {

    struct Derived {
        let id: String
        let category: MemoryCategory
        let text: String
    }

    /// Which answers are worth remembering, and how each one reads once the
    /// coach sees it out of the context of the lesson that asked it.
    ///
    /// Everything here is `.preference`: these are the user's stated intent
    /// and constraints, not injuries or equipment. Ids are stable, so
    /// re-answering a lesson updates the chip instead of stacking a new one.
    private static let answers: [(day: Int, step: String, id: String, lead: String)] = [
        (1, "lead-goal", "lab-goal-lead", "主要目标"),
        (1, "support-goal", "lab-goal-support", "次要目标，照顾但不该抢走主要目标的时间"),
        (1, "availability", "lab-availability", "现实中能训练的频率和时长"),
        (1, "evidence", "lab-evidence", "用来判断计划有没有用的标准"),
        (6, "weekly-template", "lab-week-shape", "这一周的结构起点"),
        (6, "order", "lab-week-order", "同一天力量和有氧的先后"),
        (6, "busy-week", "lab-week-busy", "忙碌周的处理方式"),
    ]

    /// Answers where only some of the options say anything worth keeping.
    ///
    /// Day 1 and Day 6 ask questions whose every answer is a fact about the
    /// user, so those can be recorded wholesale. The gym-floor lessons are the
    /// opposite: 「胸和手臂一起用力」 is what a first light set is supposed to
    /// feel like and means nothing later, while 「肩部不舒服」 changes what the
    /// coach is allowed to program. Recording both in the same voice would bury
    /// the one that matters.
    ///
    /// Entries sharing an `id` are alternatives — re-answering the lesson
    /// replaces the chip rather than leaving both readings on file.
    private struct Conditional {
        let day: Int
        let step: String
        /// A `LabChoice` id, which `LabChoice.init(_:)` sets to the title.
        let choice: String
        let id: String
        let category: MemoryCategory
        let text: String
    }

    /// Two things constrain the wording.
    ///
    /// It keeps the provenance, because one light set is an observation and not
    /// a diagnosis — `PLAN_RULES` tells the coach that remembered injuries
    /// decide which movements are off the table, and a chip reading as a
    /// standing condition would retire an exercise on the strength of five
    /// reps. Naming the lesson is enough; what to do about it is the coach's
    /// job, not the memory's.
    ///
    /// And it stays short, because `MemoryChip` is one line that shrinks to
    /// 85% and then runs off the row.
    private static let conditionals: [Conditional] = [
        // Which pull station this gym actually has. 「两台都没有空」 describes
        // one busy afternoon, not the equipment list, so it records nothing.
        .init(day: 3, step: "pull-machine", choice: "高位下拉",
              id: "lab-pull-machine", category: .equipment,
              text: "拉类用高位下拉，第 3 课练过"),
        .init(day: 3, step: "pull-machine", choice: "坐姿划船",
              id: "lab-pull-machine", category: .equipment,
              text: "拉类用坐姿划船，第 3 课练过"),

        .init(day: 3, step: "push-try", choice: "肩部不舒服",
              id: "lab-push-discomfort", category: .injury,
              text: "第 3 课轻重量推胸时肩部不适"),
        .init(day: 3, step: "pull-try", choice: "有不舒服或疼痛",
              id: "lab-pull-discomfort", category: .injury,
              text: "第 3 课轻重量拉类时有不适"),

        .init(day: 4, step: "stance", choice: "自然站距更舒服",
              id: "lab-stance", category: .preference,
              text: "坐站和蹲类用自然站距更稳"),
        .init(day: 4, step: "stance", choice: "稍宽一点更舒服",
              id: "lab-stance", category: .preference,
              text: "坐站和蹲类用稍宽站距更稳"),
        .init(day: 4, step: "stance", choice: "两种都不舒服",
              id: "lab-stance", category: .injury,
              text: "第 4 课两种站距坐站都不适"),

        .init(day: 4, step: "leg-press-try", choice: "膝盖或腰背不舒服",
              id: "lab-leg-press-discomfort", category: .injury,
              text: "第 4 课腿举时膝盖或腰背不适"),
        .init(day: 4, step: "leg-press-try", choice: "座椅太近，感觉很挤",
              id: "lab-leg-press-seat", category: .equipment,
              text: "腿举座椅要比默认往后调"),
        .init(day: 4, step: "leg-press-try", choice: "座椅太远，动作范围很小",
              id: "lab-leg-press-seat", category: .equipment,
              text: "腿举座椅要比默认往前调一档"),
    ]

    /// Only answered steps produce a memory.
    ///
    /// `LabProgress.leadGoal` and its siblings substitute a default so the
    /// lesson copy always reads as a sentence, but seeding a memory from one
    /// would tell the coach something this user never said — and it would say
    /// it in the same voice as the things they did.
    static func derived(from progress: LabProgress) -> [Derived] {
        assertMappedChoicesExist()
        let wholesale = answers.compactMap { entry -> Derived? in
            guard
                let answer = progress.answer(lessonDay: entry.day, stepID: entry.step),
                !answer.isEmpty
            else { return nil }
            return Derived(id: entry.id, category: .preference, text: "\(entry.lead)：\(answer)")
        }
        let selective = conditionals.compactMap { entry -> Derived? in
            guard progress.answer(lessonDay: entry.day, stepID: entry.step) == entry.choice
            else { return nil }
            return Derived(id: entry.id, category: entry.category, text: entry.text)
        }
        return wholesale + selective
    }

    /// The conditionals match on lesson copy, which is edited far more often
    /// than this file. A renamed option would not break anything — it would
    /// just stop teaching the coach, silently. Say so during development.
    private static func assertMappedChoicesExist() {
        #if DEBUG
        for entry in conditionals {
            let exists = LabCourse.lessons
                .first { $0.day == entry.day }?
                .steps.first { $0.id == entry.step }?
                .choices.contains { $0.id == entry.choice } ?? false
            assert(
                exists,
                "LabMemories maps \(entry.day).\(entry.step) → 「\(entry.choice)」, "
                    + "which no longer exists in LabCourse"
            )
        }
        #endif
    }

    /// Sessions per week, read off the Day 1 availability answer.
    ///
    /// The choices name a range — 「每周 2–3 次，每次约 45 分钟」 — and this
    /// takes the low end. The number drives the ring on the plan tab, and a
    /// ring that can actually be closed is the entire point of having one.
    static func weeklySessions(from progress: LabProgress) -> Int? {
        guard let answer = progress.answer(lessonDay: 1, stepID: "availability") else {
            return nil
        }
        let digits = answer.drop { !$0.isNumber }.prefix { $0.isNumber }
        // 「时间经常变化」 and 「还不知道，先从最小版本开始」 name no number.
        // Both describe someone asking for the smallest version that still
        // counts, which is the smallest number the other choices offer.
        return Int(digits) ?? 2
    }
}
