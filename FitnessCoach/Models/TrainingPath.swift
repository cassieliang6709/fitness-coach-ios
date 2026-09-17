import Foundation

/// The one thing the user is asked to do next, and everything queued behind it.
///
/// The app had three places answering "what should I train today" — the chat,
/// the lab and the shuffle deck — and none of them knew about the other two.
/// A path is the fix: one ordered list, one node lit at a time.
///
/// Two rules make it safe to borrow the streak idea from a language app:
///
/// A node is not always a workout. Duolingo can ask for a lesson a day because
/// a lesson is five minutes; a workout is an hour, and binding a streak to
/// "did you train today" would systematically reward overtraining — the exact
/// thing the coach spends every session warning against. So rest is a node,
/// and reading for three minutes closes the day just as well as an hour of
/// squats.
///
/// And nodes have a gradient. The first unit goes to the gym without training:
/// Day 2's own copy says 「先走一圈，不急着训练」. Flattening every node into a
/// full session would delete the most valuable thing the existing course does.
enum PathNodeKind: Hashable {
    /// One of the seven existing Vance Lab lessons, content unchanged.
    case lesson(day: Int)
    /// A real session, planned by the coach.
    case training
    /// Three to eight minutes of reading that ends in something to test.
    case knowledge(id: String)
    /// Look back at the week, then look at the next one.
    case review
    /// Deliberately not training. Completing it keeps the streak.
    case rest
}

struct PathNode: Identifiable, Hashable {
    let id: String
    let kind: PathNodeKind
    let title: String
    /// What today actually is, in one line.
    let detail: String
    /// "约 45 分钟". Shown before the user commits, because the honest reason
    /// people skip is that they do not know what they are agreeing to.
    let duration: String
    /// What they will know afterwards that they do not know now.
    let takeaway: String
}

struct PathUnit: Identifiable, Hashable {
    let id: String
    let index: Int
    let title: String
    let subtitle: String
    let nodes: [PathNode]
}

enum TrainingPath {

    static let units: [PathUnit] = [unitZero, unitOne]

    static var nodes: [PathNode] { units.flatMap(\.nodes) }

    static func node(id: String) -> PathNode? {
        nodes.first { $0.id == id }
    }

    static func unit(containing nodeID: String) -> PathUnit? {
        units.first { unit in unit.nodes.contains { $0.id == nodeID } }
    }

    // MARK: - Unit 0

    /// The seven lab lessons, unchanged, read as path nodes.
    ///
    /// Nothing about the lessons moves. `LabCourse` stays the source of the
    /// copy and `LabLessonView` still runs them; this only gives them a
    /// position and an honest time estimate, which the lab home page never
    /// showed.
    private static let unitZero = PathUnit(
        id: "u0",
        index: 0,
        title: "第 0 单元 · 先认识这里",
        subtitle: "六次到店，但先不训练。第七次排出你自己的第一份计划。",
        nodes: LabCourse.lessons.map { lesson in
            PathNode(
                id: "u0-d\(lesson.day)",
                kind: .lesson(day: lesson.day),
                title: lesson.title,
                detail: lesson.subtitle,
                duration: lessonDuration[lesson.day] ?? "约 20 分钟",
                takeaway: lessonTakeaway[lesson.day] ?? lesson.unlock
            )
        }
    )

    /// `lesson.unlock` is a badge name — "Machine Setup" — which works printed
    /// on a certificate and not at all after the words 「会学会」.
    private static let lessonTakeaway: [Int: String] = [
        1: "说得出自己要练什么",
        2: "一个人把器械调到合身",
        3: "推和拉各会一台",
        4: "腿的两台会用了",
        5: "看得懂一组该做几次",
        6: "排得出自己的一周",
        7: "有一份自己的计划",
    ]

    /// Day 1 and Day 7 happen on the sofa. Days 2 to 6 are at the gym but are
    /// five to eight light reps, not a session.
    private static let lessonDuration: [Int: String] = [
        1: "约 10 分钟 · 在家",
        2: "约 20 分钟 · 到店",
        3: "约 25 分钟 · 到店",
        4: "约 25 分钟 · 到店",
        5: "约 20 分钟 · 到店",
        6: "约 15 分钟 · 到店",
        7: "约 10 分钟 · 在家",
    ]

    // MARK: - Unit 1

    /// Train, understand, rest, train, understand, rest, look back.
    ///
    /// Two sessions a week is what the user said they could hold, so the week
    /// has two training nodes and five other ways to close a day. The third
    /// session, if they want one, goes in a rest slot — nothing is deducted
    /// for leaving it there.
    private static let unitOne = PathUnit(
        id: "u1",
        index: 1,
        title: "第 1 单元 · 开始真正训练",
        subtitle: "一周两练，其余几天用几分钟把上一次练的事情弄懂。",
        nodes: [
            PathNode(
                id: "u1-train-a",
                kind: .training,
                title: "第一次完整训练",
                detail: "教练按你的目标、场地和身体状况排一份，逐组带你做完。",
                duration: "约 45–60 分钟 · 到店",
                takeaway: "知道一次完整训练是什么节奏"
            ),
            PathNode(
                id: "u1-know-doms",
                kind: .knowledge(id: "s1-doms"),
                title: "昨天为什么酸",
                detail: "练完第二天的酸到底说明了什么，以及它不说明什么。",
                duration: "约 4 分钟 · 手机上",
                takeaway: "不再用酸不酸判断这次练得好不好"
            ),
            PathNode(
                id: "u1-rest-1",
                kind: .rest,
                title: "留白",
                detail: "让上一次的训练长出来。",
                duration: "约 1 分钟",
                takeaway: "休息也是计划的一部分"
            ),
            PathNode(
                id: "u1-train-b",
                kind: .training,
                title: "第二次完整训练",
                detail: "这周第二次。同样的流程，把上一次做过的动作再做一遍。",
                duration: "约 45–60 分钟 · 到店",
                takeaway: "第二次比第一次熟练在哪"
            ),
            PathNode(
                id: "u1-know-fullbody",
                kind: .knowledge(id: "s2-fullbody"),
                title: "一周两练为什么练全身",
                detail: "为什么这份计划没有「练腿日」，以及什么时候才该分化。",
                duration: "约 5 分钟 · 手机上",
                takeaway: "看得懂教练为什么这么排"
            ),
            PathNode(
                id: "u1-rest-2",
                kind: .rest,
                title: "留白",
                detail: "想加第三次训练就加在今天，不加也不扣。",
                duration: "约 1 分钟",
                takeaway: "第三次是可选项，不是欠账"
            ),
            PathNode(
                id: "u1-review",
                kind: .review,
                title: "这周复盘",
                detail: "看一遍这周实际发生了什么，再看下周。",
                duration: "约 3 分钟",
                takeaway: "知道下一周要盯哪一个变化"
            ),
        ]
    )
}
