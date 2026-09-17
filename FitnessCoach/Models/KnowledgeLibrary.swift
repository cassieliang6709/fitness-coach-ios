import Foundation

/// Reading that ends in something to try.
///
/// The difference between this and a fitness article is the hook. A knowledge
/// node closes by naming one thing to check during the next session, and that
/// sentence is written into memory so the coach actually raises it — read →
/// something to test → test it → the coach asks. Without the last two steps
/// this is just content, and content is what every other app already has.
struct KnowledgeSection: Identifiable, Hashable {
    let id: String
    let heading: String
    let body: String
    var bullets: [String] = []
}

struct KnowledgeHook: Hashable {
    /// Shown to the user as "下次训练时试试".
    let prompt: String
    /// Stable so re-reading the node updates the note instead of stacking one.
    let memoryID: String
    /// How the coach reads it. Written as an instruction to the coach, because
    /// that is who the memory is for.
    let memoryText: String
}

struct KnowledgeArticle: Identifiable, Hashable {
    let id: String
    /// "S1 · 身体怎么回应训练"
    let theme: String
    let title: String
    let lead: String
    let sections: [KnowledgeSection]
    let hook: KnowledgeHook
}

enum KnowledgeLibrary {

    static func article(id: String) -> KnowledgeArticle? {
        all.first { $0.id == id }
    }

    static let all: [KnowledgeArticle] = [doms, fullBody]

    // MARK: - S1

    private static let doms = KnowledgeArticle(
        id: "s1-doms",
        theme: "S1 · 身体怎么回应训练",
        title: "昨天为什么酸",
        lead: "练完第二天的酸有个名字叫 DOMS（延迟性肌肉酸痛）。它比大多数人以为的更没有信息量。",
        sections: [
            KnowledgeSection(
                id: "what",
                heading: "酸是「新」的信号，不是「有效」的信号",
                body:
                    "让你最酸的通常是没做过的动作、以及动作里放下去的那一半（离心）。同一个动作练几次之后，同样的重量就不太酸了——这不是你退步了，是身体适应了这个动作模式。",
                bullets: [
                    "第一次做的动作特别酸，很正常",
                    "练久了不酸，不代表这次白练",
                    "酸的程度和你长了多少肌肉没有对应关系",
                ]
            ),
            KnowledgeSection(
                id: "signal",
                heading: "那用什么判断这次练得好不好",
                body:
                    "看能不能重复。同样的重量这周比上周多做两次，或者同样的次数动作更稳，这些是可以记录、可以比较的证据。酸不能。",
                bullets: [
                    "重量、次数、动作质量：三个都可以是进步",
                    "「这一组做完还剩几次」比「酸不酸」有用得多",
                ]
            ),
            KnowledgeSection(
                id: "stop",
                heading: "什么时候不是酸，是该停",
                body:
                    "肌肉的酸是一片的、两侧对称的、按下去更明显、活动开会变轻。关节里的痛、刺痛、只有一侧痛、以及影响走路和抬手的痛，都不属于这一类。",
                bullets: [
                    "关节痛、刺痛、单侧痛 → 停下来，别用「练一练就开了」解释它",
                    "持续超过一周不减轻 → 就医，不要自己加练",
                ]
            ),
        ],
        hook: KnowledgeHook(
            prompt: "下次训练开始前，回想一下上次练完第二天是什么感觉，告诉教练。",
            memoryID: "hook-s1-doms",
            memoryText: "刚读过 DOMS 那一节：下次训练开始前先问一句上次练完第二天什么感觉"
        )
    )

    // MARK: - S2

    private static let fullBody = KnowledgeArticle(
        id: "s2-fullbody",
        theme: "S2 · 为什么这么排",
        title: "一周两练为什么练全身",
        lead: "你的计划里没有「练腿日」，这不是偷懒，是算出来的。",
        sections: [
            KnowledgeSection(
                id: "math",
                heading: "分化是把每个部位摊到一周一次",
                body:
                    "「练腿日 / 练背日 / 练胸日」这套排法默认你一周来四到五次。一周只来两次却按它排，腿就变成一到两周才练一次——那个间隔基本等于没有刺激，你会觉得练了很久却没什么变化。",
                bullets: [
                    "每周 2–3 练 → 每次都全身，推、拉、腿都要有",
                    "每周 4 次以上 → 才有分化的余地",
                ]
            ),
            KnowledgeSection(
                id: "frequency",
                heading: "同样的总量，分两次比挤一次好",
                body:
                    "一个肌群一周需要的组数是可以摊开的。摊成两次，每次的质量都更高，恢复也更平均；全部挤在一天，后面几组的动作质量会明显掉下去，而掉下去的那几组几乎不产生效果。",
                bullets: [
                    "一次练到「后面几组动作变形」，多出来的那几组是白做的",
                    "两次全身之间隔两到三天，是这个频率下最舒服的排法",
                ]
            ),
            KnowledgeSection(
                id: "progress",
                heading: "进步不只是加重量",
                body:
                    "次数、组数、幅度、节奏、组间休息，五个都是可以推进的变量。这周把同样的重量多做两次，和加 2.5 公斤是同一件事的两种写法。",
                bullets: [
                    "先把可控次数加上去，再考虑加最小的一档重量",
                    "睡不好、压力大的那周保持甚至降低，都算正常记录",
                ]
            ),
        ],
        hook: KnowledgeHook(
            prompt: "打开下一份计划，自己找出哪一处比上一次进步了——重量、次数、还是动作更稳。",
            memoryID: "hook-s2-fullbody",
            memoryText: "刚读过全身 vs 分化那一节：排计划时顺口说明这次和上次比推进了哪一项"
        )
    )
}
