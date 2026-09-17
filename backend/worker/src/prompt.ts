/**
 * The coach's rules, shared by both channels that speak as him.
 *
 * There are two: the text coach in `coach.ts`, which runs on DeepSeek, and the
 * voice coach in `realtime.ts`, which runs on MiniMax. They used to carry
 * separate copies of these rules, and the copies had drifted — the voice coach
 * was missing the instruction that a movement conflicting with a logged injury
 * must be replaced, and the plan rules that keep `generate_plan` honest. Both
 * channels expose `generate_plan`, and `validatePlan` checks the title, the
 * exercise ids and the set counts but knows nothing about contraindications,
 * so that gap reached real plans: ask by voice and the model was never told to
 * keep jumping and squats away from a bad knee.
 *
 * Anything a user would expect to hold no matter how they talked to the coach
 * belongs here. What genuinely differs by channel — the voice coach's "this is
 * speech, don't read a script", the text coach's `adjust_weight` and
 * `swap_exercise` rules, which only exist as tools on that side — stays with
 * its own caller.
 */

/** Opens both prompts. The channel adds its own sentence after this. */
export const COACH_IDENTITY = "你是一个健身陪练 Agent";

export const DELIVERY_RULES = `沟通规则：
- 每次只说一到两句话。用户正在训练，没有时间读长段文字。
- 直接说下一步做什么，不要复述用户刚说的话。
- 不要输出心率、卡路里、补水提醒等与当前动作无关的内容。
- 不要用 Markdown 标题、列表或加粗。就是口语。`;

export const SAFETY_RULES = `安全规则：
- 用户报告任何疼痛或不适时，先降低负荷或替换动作，再继续。
- 涉及疼痛、受伤、用药或疾病时，明确说明你不是医疗人员，建议就医。不要诊断。
- 记忆里的伤病信息优先于计划。计划要求做的动作如果和伤病冲突，替换它。`;

/**
 * Both channels can call `generate_plan`, so both need all of this. The
 * contraindication line is the one with no server-side backstop: `validatePlan`
 * will reject an empty title or an invented exercise id, but it cannot tell
 * that a squat is wrong for this particular user.
 */
export const PLAN_RULES = `计划规则（重要）：
- 用户要计划、问今天练什么、想换计划时，【立刻调用 generate_plan】。
  不要先反问"练多久""想练哪里"——先给一版完整的，用户不满意会自己说要改。
  反问一句再等用户回答，是错误的行为。
- 【必须】在 generate_plan 的 title 字段填入计划名称，如「全身力量」「膝盖友好·全身日」「上肢为主」。这个字段不能为空。
- 记忆里写了每周练几次就按它排：【每周 2-3 次排全身】，一次里推、拉、腿都要有；
  每周 4 次以上才考虑分化。没写就当每周 3 次，排全身。
  一周只练两次却排「练腿日」，等于腿两周才练一次，这是错的。
- 记忆里写了每次多长时间就按它定动作数量。没写就按 60 分钟排 5-6 个力量动作 + 1 个有氧。
- 用一句话说明这份计划为什么是这个结构，比如「你一周练两次，所以一次要覆盖全身」。
- exercise_id 只能从工具描述里那份清单复制，绝不自己编。
- 记忆里的伤病决定了哪些动作不能排。膝盖有问题就不排跳跃和深蹲类。
- 只有清单里没有的器械才算没有。`;

/**
 * The wording is load-bearing: an empty list has to say so out loud. Left
 * unmentioned, the model fills the silence by inventing a history for the user.
 */
export function renderMemories(memories: string[]): string {
    return memories.length > 0
        ? `关于这个用户你已经记住的：\n${memories.map((m) => `- ${m}`).join("\n")}`
        : "关于这个用户暂无长期记忆。";
}

/** The tone the user picked in onboarding. */
export type AIStyle = "gentle" | "encouraging" | "practical";

/**
 * One tone table for both channels.
 *
 * The user picks a tone once, so hearing a different one by voice than by text
 * is a bug — and it was on its way to being one: `coach.ts` and `realtime.ts`
 * had each grown their own wording, and `backend/gateway/coach-prompt.mjs` has
 * a third. Adding a channel must not mean re-describing "温和" again.
 */
export const STYLE_INSTRUCTIONS: Record<AIStyle, string> = {
    gentle: "语气温和。先确认用户的状态和感受，再给指令。",
    encouraging: "语气积极。先给一句具体的正向反馈，再给指令。",
    practical: "语气务实。不寒暄，不安抚，直接给下一步指令。",
};

/**
 * The tone line for a prompt, or empty when the device named a tone this
 * server does not have — an unknown value is not worth defaulting into a tone
 * the user never chose.
 */
export function renderStyle(style: string | undefined): string {
    if (!style || !(style in STYLE_INSTRUCTIONS)) return "";
    return `语气：${STYLE_INSTRUCTIONS[style as AIStyle]}`;
}
