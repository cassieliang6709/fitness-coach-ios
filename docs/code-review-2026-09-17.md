# 代码核查与技术债 · 2026-09-17 夜

规模：Swift 15,288 行 / 39 个文件，Worker TypeScript 1,892 行 / 7 个文件，自建网关 579 行。

**这一遍没有覆盖全部 15k 行。** 我按「能造成用户可见故障」排序，深入查了状态与错误处理层、持久层、网络层、后端 prompt 层、以及最大的几个文件；UI 组件层只做了结构扫描，没逐行读。下面标了`已修`的是改完并验证过的，标`待定`的是查清了但没动手——动它们会改到界面或信息架构，属于要你先看一眼的那类。

**先做这三件**（其余都可以等）：

1. 在手机上确认两处显示变化：进 APP **不该再弹红色报错**；语音出错时**输入框不该被禁用**（第 1、4 条，测试覆盖不到）。
2. 复现一次语音失败，把手机上显示的那句话发我——第 7 条修完之后它会直接说出是「语音服务未配置」还是「语音合成服务出错了」，这是 1a 剩下的最后一块。
3. `cd backend/worker && npm run deploy`，第 3 条的语气合并还没上线。

---

## 一、已修

### 1. 语音播放失败会伪装成「计划生成失败」（你问的「连带出错」根因）

`CoachThread` 只有一个 `lastError` 字段，网络失败、空回复、TTS 播放失败全往里写。而 `requestPlan` 结尾有一句 `planFailure = self.lastError`（[CoachThread.swift:320](../FitnessCoach/State/CoachThread.swift:320)）。

链路：

```
1. 点「生成今天的计划」→ requestPlan → clearError()
2. runLiveTurn 跑通，计划生成成功，进入 speak() 朗读
3. speak() 里 TTS 失败 → report("语音播放失败") → lastError 被写上
4. 回到 requestPlan：planFailure = lastError
5. 计划页显示「语音播放失败」，像是计划没生成出来 —— 但它生成成功了
```

讽刺的是 [CoachThread.swift:287](../FitnessCoach/State/CoachThread.swift:287) 的注释写的就是「speech-playback failure 不该出现在计划页上，像是计划本身坏了」。注释写明了意图，代码违反了它。

**改法**：`speak()` 的失败改成 `report(.notice(...))`，不再是硬失败。这两个通道本来就存在且分工明确——`lastError` 走红色横幅带重试按钮，`voiceNotice` 走灰色小字。而 `speak()` 自己的注释说「话已经作为气泡落地了，没什么可重发的，丢的只是音频」，那就是 notice 的定义。

（`.notice` 这个写法来自后来做的第 10 条：两个引擎现在共用同一个 `CoachFailure` 类型，报告失败必须选一个严重程度。）

顺带解决了你报的另一个现象：**刚进 APP 时弹语音报错**。那是开场白朗读失败，以前是红色横幅配一个按了没用的重试按钮，现在是一行灰字。

> 注：TTS 到底为什么失败还没定位，需要真机复现时的上游错误码。Worker 原先不记录 MiniMax 的错误帧（原样转给手机、自己一条不留），已补日志，见下。

### 2. Worker 吞掉上游错误

`realtime.ts` 的 upstream handler 把 MiniMax 的 `error` 帧 `server.send(raw)` 转走就完事，服务端零记录。语音故障因此不可查。已加 `console.error`，含 message / code / type。用 `npx wrangler tail` 就能看到。

### 3. 语气文案有四份拷贝（其中一份是我今天加的）

| 位置 | 内容 |
| --- | --- |
| `backend/worker/src/coach.ts:74` | `STYLE_INSTRUCTIONS`（文字教练，原有） |
| `backend/worker/src/realtime.ts` | `STYLE_LINES`（语音教练，**我今天加的**） |
| `backend/gateway/coach-prompt.mjs:3` | `STYLE`（自建网关，措辞又不一样） |
| `FitnessCoach/Models/Types.swift:13` | `AIStyle.label`（界面显示用） |

用户只选一次语气，语音里听到的和文字里读到的不一致就是 bug，而这四份措辞确实各不相同。

**改法**：语气表和 `AIStyle` 类型都搬进 `prompt.ts`（这个模块的职责本来就是「两条链路共用的规则」），新增 `renderStyle()`，`coach.ts` 和 `realtime.ts` 都改成调它。`coach.ts` 保留 `AIStyle` 的 re-export，因为 `index.ts` 按这个名字校验 query 参数。`npx tsc --noEmit` 通过。

---

### 4. 一句无害的协议抱怨会判死整个语音会话

和第 1 条是同一个 bug 类，出现在另一套实现里。[RealtimeSession.swift:494](../FitnessCoach/Realtime/RealtimeSession.swift:494) 处理上游 `error` 帧：

```swift
// Anything the upstream says about the audio buffer means this
// session is unusable; everything else is a recoverable turn error.
if message.contains("input_audio") || ... {
    reconnect(reason: message)
} else {
    status = .failed(message)   // ← 注释说「可恢复」，代码给的是终态
}
```

`.failed` 是终态：[RealtimeCoachView.swift](../FitnessCoach/Screens/RealtimeCoachView.swift) 第 156 / 222 / 234 行都用 `!status.isConnected` 禁用输入，并且第 56 行会弹出一个「重连」按钮。所以 `event type not found` 那句话不只是显示出来——它**让你没法再说话**，还给了一个重连也修不好的按钮。

这也解释了为什么这个 bug 的体感比「弹了条消息」严重得多。

**改法**：新增 `turnIssue` 字段，和已有的 `microphoneIssue` 同级。`microphoneIssue` 的注释本来就写明了这个原则——「捕获不可用时 WebSocket、文字轮次、模型音频都可能是健康的，要和连接失败区分开，让文字仍然可用」。单轮被拒沿用同样的处理：记下消息、状态回到 `.ready`、输入保持可用，并在界面上作为一行灰字显示（不是吞掉）。新一轮开始时清除。

（这一处后来也收进了第 10 条的 `report(.notice(...))`，现在 `report` 是唯一赋值 `.failed` 的地方。）

> `RealtimeSession` 其余部分的错误分层是干净的：`status = .failed` 只用于连接/网关问题（122、132、199、206），`microphoneIssue` 只用于麦克风（234、272–277、341–345），没有交叉污染。只有这一处 `error` 分支例外。

### 5. 测试的导航顺序（已验证全绿前的那个失败）

`testKneeMemoryPersistsToNextLaunch` 先 `openPlanTab` 再 `openProfile`，但前者会把 app 推进「我的计划」页，而 `open-profile` 头像只在首页 header 上。改成先在首页看档案里的记忆 chip，关掉，再进「我的计划」看 `最近训练` / `1 / 5 次`——这两个断言确实需要停在那一页（都在 `HomePlanTab` 里）。

helper 同时从 `openPlanTab` 改名为 `openMyPlan`：它已经不是 tab 了，这个过时的名字正是这次 bug 的温床。

### 6. `WorkoutStore` 的读写失败会静默变成「没有数据」

整个 `WorkoutStore.swift`（304 行）一条日志都没有，所有读写都是 `try?`：

```swift
func activeMemories() -> [MemoryRecord] {
    ...
    return (try? context.fetch(descriptor)) ?? []   // 失败 → []
}
```

`[]` 和「这个用户没报告过伤病」**完全无法区分**。而教练的安全规则建立在这份列表上——`PLAN_RULES` 里写着「记忆里的伤病决定了哪些动作不能排。膝盖有问题就不排跳跃和深蹲类」，`SAFETY_RULES` 里写着「记忆里的伤病信息优先于计划」。一次静默的读取失败 → Worker 收到「关于这个用户暂无长期记忆」→ 可能给坏膝盖排深蹲。

`save()` 同样：它是所有 mutation 的唯一出口（10 个调用点全走它），`try? context.save()` 吞掉失败就意味着一次练完的训练用户再也看不到，且无处可查。

**改法**：抽一个 `fetch(_:describing:)` helper，保留空数组兜底（界面拿到 error 也做不了什么），但记一条日志。`save()` 改成 do/catch 记录。新增 `CoachLog.store` 通道——`CoachLog` 这个文件的开头注释写的正是「为那些静默失败的路径留痕」，只是之前没覆盖持久层。

> 顺带确认：每个 mutation 都调了 `save()`，没有漏存的路径。

### 7. 语音失败的真实原因在半路被丢掉（这条直接解开 TTS 的死结）

Worker 的 `/speech` 端点**故意**返回结构化原因：

| 情况 | 响应 |
| --- | --- |
| 没配语音密钥 | `{"error":"voice_not_configured"}` 503 |
| MiniMax 拒绝 | `{"error":"voice_upstream_failed"}` 502 |
| 认证失败 | `{"error":"unauthorized"}` 401 |

而 app 里 `CoachAPIError.upstream` + `upstreamMessage()` 正是为翻译这类原因写的。但中间这段把 body 丢了：

```swift
private func check(_ response: URLResponse) throws {
    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
        throw CoachAPIError.http(status: http.statusCode)   // ← body 没传进来
    }
}
```

`send()` 手里明明已经有 `data` 了。结果「语音服务未配置」变成「服务返回 503」——**这就是 TTS 故障一直定位不了的原因**：区分不了「密钥没配」和「上游挂了」。

**改法**：加一个 `check(_:body:)`，非 200 时先尝试解出 `{"error": ...}` 抛 `.upstream(reason)`，解不出再退回 `.http(status:)`。同时给 `upstreamMessage()` 补上语音端点那几个原因的中文。

流式那条（`stream()`）不受影响——它通过 SSE 的 `error` 事件拿原因，本来就是对的。

**效果**：明早你复现时，手机自己会说出是哪个原因，不需要挂 `wrangler tail`。

### 8. 教练在训练中写下的记忆，每次启动都会重复存一遍 ⚠️

[WorkoutSession.swift:511](../FitnessCoach/State/WorkoutSession.swift:511)：

```swift
store.upsertMemory(
    id: "mem-\(category.rawValue)-\(abs(text.hashValue))",
```

Swift **故意**把字符串哈希随机化，`hashValue` 每次进程启动用不同的种子。所以同一句话在下次启动时算出不同的 id，`upsertMemory` 找不到它本该更新的那一行，于是**插入一条新的**。

后果：你在训练中说「右肩有点疼」，教练记下来。下次启动同样的事实再被记一次 → 记忆列表里同一个伤病越攒越多 → `renderMemories` 把同一行发给模型 N 遍。练得越久，prompt 里的噪音越大。

这个坑代码库**本来就知道** ——[HomeView.swift:395](../FitnessCoach/Screens/HomeView.swift:395) 的注释写着「Swift's `hashValue` changes between processes」，还实现了一个 FNV-1a 稳定哈希。但那个 helper 是 `private static` 藏在一个 view 里，只用于动作卡片的排序；真正需要它的那个**持久化主键**没用上。

其余所有 `mem-*` id 都是稳定的（`mem-goal`、`mem-venue`、`mem-\(condition.rawValue)`、`mem-equipment-\(name)`），只有第 511 行这一处是随机的。

**改法**：把 FNV-1a 提成 `String.stableHash`（放在 `Types.swift`），第 511 行改用它，`HomeView` 那个私有 helper 也收敛过去。

> 注意：老数据里那些随机 id 的行会留下来成为孤儿。不需要迁移——它们本来就已经是重复行了；改完之后再启动一次会定型，之后就不再增长。你想清干净的话，档案页里可以手动关掉重复项。

---

### 9. 两套动作模型 → 一个协议，五个卡片 → 更少（已合并）

`ExerciseLibraryView` 里那两个卡片的 body 逐行相同，只有六处差异。抽了 `ExerciseDisplayable`（在 `ExerciseCatalog.swift`）：

```swift
protocol ExerciseDisplayable: Identifiable, Hashable {
    var id: String { get }
    var displayName: String { get }
    var englishName: String { get }        // 没有就留空
    var muscleLabel: String { get }
    var equipmentLabel: String { get }
    var coachingSteps: [String] { get }
    var fallbackPose: MascotPose { get }
    var difficulty: ExerciseLevel? { get } // 服务端没有 → nil
    var metadataLead: ExerciseMetadata { get }
    var contraindicationNote: String? { get }
}
```

关键是**把差异也放进协议**，而不是在每个视图里分支。服务端那条数据没有难度、没有禁忌，就由它自己说 `nil`，于是一个卡片能渲染两种来源。`ExerciseDefinition` 和 `ExerciseCatalogItem` 各写一段 conformance，语义都写在注释里（比如服务端返回 `contraindicationNote = nil` 而不是空字符串——缺字段不等于「对所有人都安全」）。

改动：

- `ServerExerciseLibraryCard` + `ExerciseLibraryCard` → 一个泛型 `ExerciseLibraryCard<Exercise: ExerciseDisplayable>`
- `ExerciseArtwork` 的两个 init → 一个 `init(exercise: some ExerciseDisplayable, size:)`
- 列表里两个分支各自复制的 `onToggle` 闭包 → 一个 `card(for:)`
- `difficulty` 这个名字是被迫的：`ExerciseDefinition.level` 是非可选的，同一类型里没法再声明一个可选的同名属性

**顺带修掉一个真实的不一致**：同一个页面，服务端状态下配图 62pt，本地状态下 76pt。这不是设计决定，是两份代码各挑了一个数。现在统一 72pt。

`ExerciseRow` / `ExerciseLearningCard` / `DrawCandidateCard` 这三个没动——它们在不同页面有不同的信息密度需求，不是同一个卡片的两份拷贝。但它们现在都能吃这个协议了，做 4(b) 时可以逐个收。

### 10. 两套会话引擎 → 共享失败模型（已合并关键部分）

**我没有把两个类融成一个，这是有意的。** `CoachThread` 是 HTTP SSE 流 + 本地执行工具 + 剧本模式，`RealtimeSession` 是 WebSocket 双向音频流 + 音频引擎。传输层和音频处理没有共同抽象可言，硬融等于重写，而且测试覆盖不到错误显示，风险远大于收益。

真正重复的、也正是 bug 出两遍的地方，是**「严重程度决定要不要挡住用户」这条规则各写了一遍**：

| 含义 | `CoachThread` | `RealtimeSession` |
| --- | --- | --- |
| 硬失败，该挡住 | `lastError` + `retryText` | `status = .failed` |
| 软提示，不该挡 | `voiceNotice` | `turnIssue` |

两边都把可恢复的失败放到了硬失败那一侧（第 1、4 条）。所以抽的是这个：

```swift
enum CoachFailure: Equatable {
    case blocking(String)   // 这一轮没发生，值得打断用户
    case notice(String)     // 发生了，只是旁边某样东西没成功
}
```

两个引擎的 `report()` 现在都收 `CoachFailure`，各自映射到自己的显示字段。**报告一个失败现在必须选一个 case**，编译器不让你含糊过去——这是防住第三次的机制。

视图**一行没改**（现有字段变成派生的），所以没有视觉回归风险。`RealtimeSession` 里 `report` 是唯一赋值 `.failed` 的地方了。

`microphoneIssue` 故意没并进来：它描述的是**能力**而不是单轮，对应 `SpeechRecognizer.availability`——那是代码库做对了的那个模式，寿命比任何一次失败都长。

---

## 二、待定（查清了，没动）

`ExerciseLibraryView` 里这两个卡片**签名完全相同**，body 开头逐行一致：

```swift
private struct ServerExerciseLibraryCard: View {
    let exercise: ExerciseCatalogItem      // 服务端来的
    let expanded: Bool
    let onToggle: () -> Void

private struct ExerciseLibraryCard: View {
    let exercise: ExerciseDefinition       // 本地目录来的
    let expanded: Bool
    let onToggle: () -> Void
```

唯一区别是数据类型。往外看，一共有**五个**类型在渲染同一个「动作」概念：

| 类型 | 位置 |
| --- | --- |
| `ExerciseRow` | `Components/ExerciseList.swift:33` |
| `ExerciseLearningCard` | `Screens/HomeView.swift:404` |
| `DrawCandidateCard` | `Screens/ExerciseDrawTab.swift:251` |
| `ServerExerciseLibraryCard` | `Screens/ExerciseLibraryView.swift:263` |
| `ExerciseLibraryCard` | `Screens/ExerciseLibraryView.swift:346` |

根因和第 11 条同形：**并行的数据模型逼出并行的 UI**。`ExerciseDefinition`（本地）和 `ExerciseCatalogItem`（服务端）没有共同抽象，所以每个展示动作的地方都得写两个版本。

这条和你的 4(b)「强化动作库露出，当前展示效果不佳」是同一块代码——**要改展示效果，得改五个地方**，否则只有部分页面生效。

**建议**：给两个模型抽一个 `ExerciseDisplayable` 协议（名称、英文名、器械标签、部位、处方、图），五个卡片收敛成一到两个。这是做 4(b) 之前该先做的一步。

### 11. 全 App 有 7 种圆角，设计系统只定了 2 个

`Theme` 定义了 `cardRadius = 22` 和 `buttonRadius = 22`，但有 30 处硬编码绕过它们：

| 圆角值 | 出现次数 |
| --- | --- |
| 16 | 10 |
| 14 | 9 |
| 18 | 6 |
| 17 | 2 |
| 13 | 2 |
| 8 | 1 |
| `Theme.*Radius`(22) | 7 |

这是你说「卡片没有层级」「不高级」的**可测量成因**。13 和 17 几乎不可能是故意选的。

**建议**：定一个三级圆角标度（比如 `Theme.radiusSmall = 12` / `radiusCard = 18` / `radiusButton = 22`），把 30 处收进去。层级靠尺寸区分，而不是靠每个人随手挑一个数。

没动手的原因：这会改动全 App 的视觉，属于要你看一眼才能定的改动。改完顺便能解决剩下那三个动作卡片之间的不一致。

### 12. 两个引擎剩下的部分仍然是两份（有意保留）

失败模型已经合了（第 10 条）。剩下这些还是两份，我判断**不该合**：

| | `CoachThread`（712 行） | `RealtimeSession`（649 行） |
| --- | --- | --- |
| 消息类型 | `ChatMessage` | `RealtimeMessage` |
| 状态机 | `voiceState` | `status` |
| 传输 | Worker `/coach`（DeepSeek，SSE） | Worker `/realtime`（MiniMax，WebSocket） |
| 音频 | 分离的 `/speech` 调用 + `CoachSpeechPlayer` | `RealtimeAudioEngine` 双向 24kHz PCM |
| 工具 | 本地执行 `adjust_weight` 等 | 服务端执行 |
| 剧本模式 | 有（demo / UI 测试） | 无 |

消息类型合并是唯一还值得做的一项（两个结构体都是「谁说的 + 说了什么 + 说完了没」），但它会牵动两个页面的全部气泡渲染，而测试不覆盖气泡外观。想做的话单独排一次，我改完你过一遍视觉。

传输层和音频不该合：它们真的是两种协议。

### 13. Worker 和自建网关的 prompt 已经飘了，而且线上用的是差的那份 ⚠️

这条直接回答你的 2(a)「提示词偏生硬」。

对比 `backend/worker/src/prompt.ts`（**线上在用**）和 `backend/gateway/coach-prompt.mjs`（没在用）：

| | Worker（线上） | 自建网关（闲置） |
| --- | --- | --- |
| 人设开场 | 「你是一个健身陪练 Agent」 | 「你是 Vance，一位中文实时健身陪练教练…你热爱训练、友好有感染力，但不夸张、不施压」 |
| 计划规则 | 有，很详细 | **完全没有** |
| 伤病冲突要换动作 | 有 | **没有** |
| 禁止施压措辞（「别偷懒」「再撑一下」） | **没有** | 有 |
| 器械照片只代表可见设备、不是计划 | **没有** | 有 |
| 语气变体 | 有 | 有（措辞不同） |

你觉得生硬，很可能就是因为线上那份的人设只有「你是一个健身陪练 Agent」七个字，而写得有温度的那份（含「不夸张、不施压」和禁止施压措辞的约束）躺在没被调用的文件里。

**建议**：把网关那份的人设段、禁施压措辞、器械照片规则合进 `prompt.ts`，保留 Worker 已有的计划规则和伤病规则。这是两份都取优点，不是二选一。

没直接动手的原因：改 prompt 会改变教练的每一句话，属于你要听一遍效果才能判断的改动，我不该趁你睡觉换掉。等你一句话我就合。

### 14. `HomeView.swift` 1024 行，装了 15 个类型

```
HomeView              ExerciseHubTab        HomeChatTab         MyPlanView
HomeBottomBar         ExerciseLearningTab   GeneratedPlanResultCard   HomePlanTab
LearningBadge         ExerciseLearningCard  SuggestionRow       SectionTitle
LearningMetadata      HomeInputBar          HistoryRow
```

其中 `MyPlanView`（第 786 行）是一个**独立的 push 页面**，不是 HomeView 的一部分。这正是那个失败测试的土壤：独立页面藏在别人的文件里，所以没人注意到它的 header 和首页不一样（首页有 `ProfileHeaderButton`，它只有返回箭头），测试就去找了一个不在那儿的头像。

**建议拆分**：`MyPlanView` + `HomePlanTab` + `SectionTitle` + `HistoryRow` → `PlanTabView.swift`；四个 Exercise* 类型 → `ExerciseHubView.swift`。纯搬移，不改逻辑。

没动手的原因：要改 `project.pbxproj`，而你工作区里已经有大量未提交改动，我不想在这上面再叠一层文件增删。

### 15. `HomeInputBar` 和 `WorkoutInputBar` 是同一个组件的两份实现

[HomeView.swift:683](../FitnessCoach/Screens/HomeView.swift:683) 和 [WorkoutInputBar.swift](../FitnessCoach/Components/WorkoutInputBar.swift) 都在做：渲染 `CoachErrorBanner` → 渲染 `voiceNotice` → 渲染输入行 → 语音/文字模式切换。布局细节不同，职责完全相同。

这和你的 1(b)（把整个底部对话框区域都设成「按住说话」触发区，参考豆包）是同一块代码——**两处都要改**，否则只有一个页面生效。建议做 1(b) 时顺手合并成一个组件，一次改对两个页面。

---

## 三、下一步

你醒了之后需要你拍板的，按我建议的顺序：

1. **TTS 为什么失败**（1a 剩下的部分）——**只需要你复现一次**。第 7 条修完之后，手机会直接显示是「语音服务未配置」还是「语音合成服务出错了」，把那句话发我就够了。
2. **prompt 合并**（第 13 条 / 你的 2a）——我合，你听效果。
3. **动作模型抽象 + 五个卡片收敛**（第 9 条）——这是做你的 4(b)「强化动作库露出」之前该先做的一步，否则要改五个地方。
4. **圆角标度**（第 11 条）——和你的 4(c)「动效平滑度」、以及那个「每屏空一半」是同一类视觉问题，建议一起定。
5. **1(b) 扩大按住说话触发区** + 顺手合并两个 input bar（第 15 条）。

另外：第 1 / 4 条改的是错误显示方式，测试覆盖不到（没有断言横幅文案的用例）。这两条要你在手机上确认——**进 APP 时不该再弹红色报错**，语音出错时**输入框不该被禁用**。

## 四、查过，没问题

记下来免得重复排查：

- **`ExerciseCatalog.isAvailable`**（伤病过滤，安全关键）逻辑正确：`supportedVenues.contains(venue) && contraindications.isDisjoint(with: conditions)`。`isDisjoint` 是这里该用的运算。
- **拍照识别的器械不是死数据**。链路是通的：`profile.equipment` → `Profile.swift:168` 转成 `mem-equipment-*` 记忆 → Worker 的 `equipmentFromMemories()` → `shortlist()` → 计划工具里的动作清单。本地 `isAvailable` 不看器械是有意的分工：本地按场地+伤病筛浏览，服务端按器械筛计划。
- **`LabCourse`（625 行）和 `ExerciseCatalog`（518 行）** 的体积几乎全是静态内容数据，不是技术债。逻辑部分只有三个函数，都正确。
- **`WorkoutStore` 没有漏存**：10 个 mutation 全部走 `save()`。
- **`RealtimeSession` 的错误分层**除第 4 条那一处外是干净的。
- **`SpeechRecognizer` 反而是做对了的范本**：`availability`（持久能力）和 `lastFailure`（单次尝试）分开，第 20 行注释写明了理由——「否则一次失败的录音会永久杀死听写」。这正是第 4 条违反的原则；三处实现里两处是对的。
- **`CoachAPI` 的网络层结构不错**：统一的 `authorized()` 请求构造器，显式超时（流式 60s / 语音 30s / 计划和目录 20s），没有裸的 `URLSession` 调用。
- **`Speech/` 和 `RealtimeAudioEngine` 里剩下的 `try?`** 都是 `AVAudioSession.setActive` / `setVoiceProcessingEnabled` 这类尽力而为的音频会话调整，失败确实无害，不算债。
- **Worker 不回显上游错误体**是有意的（`index.ts:245` 注释：可能含服务商或账号信息），只写日志。这个决定是对的，第 7 条补的是「结构化原因」这一层，不是原始上游报文。
- **`GymVision`（对应你的 4a）管道是完整且扎实的**：`Phase` 状态机（idle/uploading/ready/saving/saved/failed），上传前把图缩到 1280px 长边 + JPEG 0.8，而且 `message(for:status:body:)` **本来就在读错误体并映射成中文**——正是第 7 条里 `CoachAPI` 缺的那套。整条链路（识别 → 你确认 → 保存 → 变成 `mem-equipment-*` 记忆 → Worker 筛动作清单）是通的。所以 4a「完善拍照识别」大概率不是管道问题，而是**识别质量**（Worker `vision.ts` 里给 Kimi 的 prompt）或交互问题。要往下做得先说清楚你觉得它现在错在哪——漏识别、认错、还是确认步骤太麻烦。
- **`WorkoutSession.perform(_:)`** 只有 24 行，三个 case 各自很短，不是复杂函数。
- **`WorkoutSession` 里 `daily`/`strength`/`cardio` 是 `CoachThread!`**（隐式解包）。在 `makeThreads()` 之前访问会崩，但初始化路径上它们确实先被赋值。目前不是 bug，只是脆；真要动的话属于第 12 条那次合并的一部分。
- **新增的那批未提交文件质量不错**。`PathProgress`（118 行）的 streak 逻辑正确：今天/昨天都算活着、回填的 `.distantPast` 从连胜里排除、`markComplete` 允许用真实日期覆盖回填值。`LabMemories`（166 行）用的是稳定字面量 id（`lab-goal-lead` 等），注释还专门写明「re-answering a lesson updates the chip instead of stacking a new one」——这块做对了，反而让第 8 条那个 `hashValue` 更像是漏网的一处。
- **`ProfileSheet`（497 行，5 个类型）和 `FinalLabView`（426 行，1 个类型）** 组织尚可，不像第 13 条的 `HomeView` 那样一个文件塞 15 个类型。

一处脆但没修的：`PathProgress.swift:32` 用 `as? [String: Date]` 整体转换 `UserDefaults` 里的字典——只要有一个 value 不是 `Date`，整个转换失败，`?? [:]` 会让全部路径进度静默清零。正常使用触发不到（写入方只写 `Date`），和第 6 条同类。要收的话，改成逐键转换并对丢弃的键记一条日志。

## 验证状态

- `xcodebuild test`：16 个用例全过，`TEST SUCCEEDED`。改完第 8 条（持久化主键）之后重跑过一次，仍然全绿。
- `npx tsc --noEmit`（Worker）：通过。
- 真机 build：通过。
- **手机已装上最新版并启动**。中途试了六次都失败（手机整夜离网，`CoreDeviceError 4016`），最后一次成功。第 1、4、6、7、8 条全部在手机上了。
- **Worker 尚未部署**：第 3 条的语气合并改了 `prompt.ts` / `coach.ts` / `realtime.ts`，需要 `cd backend/worker && npm run deploy` 才生效。第 2 条的错误日志已经在线上（Version `3b8afc2f`）。

`docs/backlog-2026-09-17.md` 里那 13 项的状态我会跟着更新。
