import Foundation
import Observation
import os

/// One coaching conversation. Both the strength and cardio pages drive an
/// instance of this, so the chat UI is written once.
@MainActor
@Observable
final class CoachThread {

    private(set) var messages: [ChatMessage] = []
    private(set) var isTyping = false
    private(set) var voiceState: VoiceState = .idle
    var style: AIStyle = .practical

    /// Set when the coach is live. Nil keeps the thread on the scripted path,
    /// which is what demos and UI tests run on.
    var api: CoachAPI?
    /// Supplies the live training state sent with every request.
    var contextProvider: (@MainActor () -> CoachContext)?
    /// Active memory chips, sent so the coach knows the user's history.
    var memoryProvider: (@MainActor () -> [String])?
    /// Finished workout summaries. Kept separate from long-term memories so
    /// the model never has to invent an answer about the user's last session.
    var historyProvider: (@MainActor () -> [String])?
    /// Executes a coach action against session state and returns the tool
    /// result string the model sees next turn.
    var actionHandler: (@MainActor (CoachAction) -> String)?
    /// Receives a plan the Worker composed and stored. Unlike `actionHandler`
    /// this returns nothing — the plan was already applied server-side, so
    /// there is no tool result the model is waiting on.
    var planHandler: (@MainActor (PlanWire) -> Void)?

    /// Real dictation. Nil (simulator, UI tests, denied permission) falls back
    /// to the scripted turns so the flow is always walkable.
    var speech: SpeechRecognizer?

    /// Live partial transcript, shown under the mic while the user talks.
    var partialTranscript: String { speech?.transcript ?? "" }

    /// Short note about the last voice attempt, shown next to the mic. Every
    /// path that ends a turn without words sets one — a mic that silently does
    /// nothing reads as a broken button.
    private(set) var voiceNotice: String?

    private let opening: [CoachLine]
    private let script: [ScriptedTurn]
    private var usedTurns: Set<String> = []
    private var work: Task<Void, Never>?
    /// Identifies the most recently queued turn so a finishing one only clears
    /// `work` when nothing has lined up behind it. See `enqueue`.
    private var generation = 0
    private let onEffect: (TurnEffect) -> Void
    private let speaker = CoachSpeechPlayer()

    /// API-shaped history. Separate from `messages` because Claude needs the
    /// tool_use / tool_result blocks that never render as bubbles.
    private var wire: [WireMessage] = []

    /// What went wrong on the last turn, shown as a banner over the input.
    private(set) var lastError: String?
    /// The words to re-send when the user taps 重试. Nil when a retry would
    /// repeat something that already took effect — see `report(_:retrying:)`.
    private var retryText: String?
    /// A half-streamed reply left behind by a failed turn. Dropped on retry so
    /// the coach doesn't answer twice under a truncated first attempt.
    private var partialBubbleID: String?

    var canRetryLastTurn: Bool { retryText != nil && !isBusy && work == nil }

    var isLive: Bool { api != nil }

    init(
        opening: [CoachLine],
        script: [ScriptedTurn],
        onEffect: @escaping (TurnEffect) -> Void
    ) {
        self.opening = opening
        self.script = script
        self.onEffect = onEffect
    }

    var isBusy: Bool { voiceState != .idle || isTyping }

    /// Hint shown next to the text field so the demo stays walkable.
    var suggestedUserText: String? { nextTurn?.userText }

    /// Scripted turns the user hasn't spent yet — the home suggestion chips.
    var remainingSuggestions: [String] {
        script.filter { !usedTurns.contains($0.id) }.map(\.userText)
    }

    private var nextTurn: ScriptedTurn? {
        script.first { !usedTurns.contains($0.id) }
    }

    // MARK: - Lifecycle

    func startIfNeeded() {
        guard messages.isEmpty, work == nil else { return }
        enqueue { await self.deliver(self.opening) }
    }

    /// Coach speaks unprompted — used when the session moves to a new movement.
    func announce(_ line: CoachLine) {
        enqueue { await self.deliver([line]) }
    }

    /// Runs a coach turn after whatever is already speaking, rather than
    /// refusing because the thread is busy.
    ///
    /// Refusing is what broke every cold start: the opening line and the plan
    /// sync are started by two different views — `HomeView.onAppear` and
    /// `RootView.task` — so which one lands first is decided by the network.
    /// A plan request that arrived while the greeting was still typing was
    /// dropped with "教练正在回复" and never retried, leaving the plan tab on
    /// "还没有可用计划" permanently.
    ///
    /// The generation token is load-bearing. A finished turn clears `work`, and
    /// without the token it would clear the registration belonging to whatever
    /// queued up behind it — after which the `work == nil` guards would happily
    /// start a second turn on top of the one still running.
    private func enqueue(_ body: @escaping () async -> Void) {
        let previous = work
        generation &+= 1
        let mine = generation
        work = Task {
            // Awaiting a non-throwing task ignores our own cancellation, so
            // re-check before doing the work the user may have just cancelled.
            _ = await previous?.value
            if !Task.isCancelled { await body() }
            if generation == mine { work = nil }
        }
    }

    /// Voice path. Uses the microphone when dictation is available; otherwise
    /// replays the next scripted turn so demos and the simulator still work.
    func beginVoiceTurn() {
        guard !isBusy, work == nil else { return }
        voiceNotice = nil
        clearError()

        if let speech {
            work = Task {
                // Re-asked on every attempt, not just the first: the status is
                // cached by the system once decided, so this costs nothing and
                // picks up a permission the user granted in Settings after a
                // denial. Without it one refusal disabled the mic for good.
                if speech.availability != .ready { await speech.requestAccess() }
                guard case .ready = speech.availability else {
                    // No recognizer for the locale, or permission refused —
                    // degrade, don't dead-end.
                    voiceNotice = speechFailureMessage
                    finishWork()
                    await degradeVoiceTurn()
                    return
                }
                listen(with: speech)
                finishWork()
            }
            return
        }

        work = Task {
            finishWork()
            await runScriptedVoiceTurn()
        }
    }

    // MARK: - Hold to talk

    /// Press-and-hold dictation. The finger marks both ends of the turn, so
    /// nothing is inferred from silence — the user can pause mid-sentence, or
    /// think for ten seconds before speaking, and the mic stays open.
    func beginHold() {
        // Barging in mid-reply is the point of a hold button: the user has
        // something to say now. Cut the coach off rather than swallowing the
        // press, which reads as the mic being broken.
        if isBusy || work != nil {
            cancelVoiceTurn()
        }
        guard !isBusy, work == nil else { return }
        // No recognizer (simulator, UI tests): there is no audio to hold, so
        // the press itself is the whole turn and the script runs now. Waiting
        // for the release would push it past the moment the press was accepted.
        guard let speech else {
            beginVoiceTurn()
            return
        }
        voiceNotice = nil
        clearError()

        work = Task {
            if speech.availability != .ready { await speech.requestAccess() }
            guard case .ready = speech.availability else {
                voiceNotice = speechFailureMessage
                finishWork()
                return
            }
            // The press may already be over — the permission dialog can outlast
            // it on the very first hold. Don't open a mic nobody is holding.
            guard isHolding else {
                finishWork()
                return
            }
            listen(with: speech, boundary: .held)
            finishWork()
        }
    }

    /// Finger lifted inside the button: deliver what was heard. Nothing to do
    /// on the demo path — `beginHold` already ran the whole scripted turn.
    func endHold() {
        guard let speech, speech.isRecording else { return }
        speech.stop()
    }

    /// Finger slid away from the button: throw the turn away without sending.
    func cancelHold() {
        voiceNotice = nil
        speech?.cancel()
        voiceState = .idle
    }

    /// Set by the button. `isHolding` also lets an in-flight permission prompt
    /// tell whether the press it belongs to is still active.
    var isHolding = false
    var isCancelingHold = false

    private var speechFailureMessage: String {
        if case .unavailable(let reason) = speech?.availability { return reason }
        return "语音暂时不可用"
    }

    /// Dictation is off for this run. A demo has no microphone at all and the
    /// script is the whole point, but a live coach must never be handed a
    /// scripted line as if the user had spoken it — the reply would answer a
    /// question they never asked. Point them at the keyboard instead.
    private func degradeVoiceTurn() async {
        guard !isLive else {
            // The message field is always on screen now, so there is no mode
            // to switch them into — `voiceNotice` already says why the mic
            // gave them nothing.
            voiceState = .idle
            return
        }
        await runScriptedVoiceTurn()
    }

    /// Opens the mic and hands the final transcript to the coach.
    private func listen(
        with speech: SpeechRecognizer,
        boundary: SpeechRecognizer.TurnBoundary = .silence
    ) {
        voiceState = .listening
        speech.start(boundary: boundary) { [weak self] transcript in
            guard let self else { return }
            guard !transcript.isEmpty else {
                // Nothing heard. Say why — a mic that closes in silence looks
                // like a dead button, which is how this read in the gym.
                self.voiceNotice = self.speech?.lastFailure ?? "没听清，再说一次或者直接打字"
                self.voiceState = .idle
                return
            }
            self.voiceNotice = nil
            self.voiceState = .processing
            self.append(.init(role: .user, content: transcript))
            self.work = Task {
                self.voiceState = .speaking
                if self.isLive {
                    await self.runLiveTurn(userText: transcript)
                } else {
                    await self.deliver([CoachLine(core: "收到。按当前配置继续。")])
                }
                self.voiceState = .idle
                self.finishWork()
            }
        }
    }

    // MARK: - Plan

    /// True while a plan asked for by a button is in flight, so the plan page
    /// can show progress without keeping its own copy of the request state.
    private(set) var isGeneratingPlan = false

    /// Why the last plan request failed. Narrower than `lastError` on purpose:
    /// a speech-playback failure belongs in the chat banner, not on the plan
    /// page as though the plan itself were broken.
    private(set) var planFailure: String?

    /// A plan asked for by tapping rather than by talking.
    ///
    /// The prompt is synthetic, so it enters the model's context without
    /// becoming a user bubble — but everything the coach says back is shown
    /// like any other turn. That is the point of routing this through the same
    /// path as the chat: the button used to open its own stream and keep only
    /// the `plan` event, so a reply that asked a question instead of returning
    /// a plan disappeared, and the page just said "还没有可用计划".
    func requestPlan(replacingCurrent: Bool) {
        guard isLive else { return }
        // Only a second plan request is refused. Anything else in flight — on a
        // cold start, almost always the opening line — is something to wait for,
        // not a reason to abandon the plan.
        guard !isGeneratingPlan else { return }

        voiceNotice = nil
        clearError()
        planFailure = nil
        isGeneratingPlan = true

        let prompt =
            replacingCurrent
            ? "请根据我的目标、场地和身体状况，直接换一份不同的今日训练计划。"
            : "请根据我的目标、场地和身体状况，直接生成今天的训练计划。"

        enqueue {
            await self.runLiveTurn(userText: prompt)
            // A turn that answered with a question rather than a plan is not a
            // failure — the reply is on screen. Only a real error carries over.
            self.planFailure = self.lastError
            self.isGeneratingPlan = false
        }
    }

    /// The pre-recorded path: a 2s pause, then the next scripted user line.
    private func runScriptedVoiceTurn() async {
        voiceState = .listening
        try? await Task.sleep(for: .seconds(2))
        voiceState = .processing
        try? await Task.sleep(for: .seconds(0.6))
        guard let turn = consumeTurn() else {
            voiceState = .idle
            return
        }
        append(.init(role: .user, content: turn.userText))
        voiceState = .speaking
        if isLive {
            await runLiveTurn(userText: turn.userText)
        } else {
            apply(turn.effect)
            await deliver(turn.replies)
        }
        voiceState = .idle
    }

    /// Tapping the mic while listening ends the sentence early; tapping during
    /// processing or playback aborts the turn.
    func cancelVoiceTurn() {
        if let speech, speech.isRecording {
            speech.stop()
            return
        }
        voiceNotice = nil
        speech?.cancel()
        speaker.stop()
        work?.cancel()
        work = nil
        voiceState = .idle
        isTyping = false
        // A plan turn still waiting its place in the queue will never run now.
        // Leaving this set would spin the plan tab forever and, because
        // `syncPlan` skips while `isPlanLoading`, block every later attempt.
        isGeneratingPlan = false
    }

    /// Text path: the user's own words, then the next scripted coach reply.
    func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy, work == nil else { return }
        voiceNotice = nil
        // Moving on drops the offer to retry the turn before it.
        clearError()
        append(.init(role: .user, content: trimmed))

        if isLive {
            work = Task {
                await runLiveTurn(userText: trimmed)
                finishWork()
            }
            return
        }

        let turn = consumeTurn(matching: trimmed)
        apply(turn?.effect)
        let replies =
            turn?.replies
            ?? [
                CoachLine(
                    core: script.isEmpty
                        ? "教练服务尚未配置，暂时不能生成真实回复。"
                        : "收到。按当前配置继续。"
                )
            ]
        work = Task {
            await deliver(replies)
            finishWork()
        }
    }

    // MARK: - Live turn

    /// One round trip to the Worker. Streams text into a single growing bubble,
    /// executes any tool calls, and — if tools ran — sends their results back so
    /// the coach can close the turn.
    private func runLiveTurn(userText: String, depth: Int = 0) async {
        guard let api, let context = contextProvider?() else { return }

        wire.append(.user(userText))
        clearError()
        isTyping = true

        var streamed = ""
        var bubbleID: String?
        var toolUses: [WireBlock] = []
        var toolResults: [WireBlock] = []
        var refused = false
        var generatedPlanTitle: String?

        let request = CoachTurnRequest(
            style: style.rawValue,
            state: context,
            memories: memoryProvider?() ?? [],
            history: historyProvider?() ?? [],
            messages: wire
        )

        do {
            for try await event in api.stream(request) {
                switch event {
                case .text(let delta):
                    isTyping = false
                    streamed += delta
                    if let bubbleID {
                        update(id: bubbleID, content: streamed)
                    } else {
                        let message = ChatMessage(role: .assistant, content: streamed)
                        bubbleID = message.id
                        append(message)
                    }

                case .action(let id, let name, let input, let action):
                    toolUses.append(.toolUse(id: id, name: name, input: input))
                    let outcome = action.flatMap { actionHandler?($0) } ?? "已忽略：无法识别的操作。"
                    toolResults.append(.toolResult(id: id, content: outcome))

                case .refusal:
                    refused = true

                case .plan(let wire):
                    // Executed server-side, so there is no tool result to send
                    // back — the Worker already validated and stored it.
                    planHandler?(wire)
                    generatedPlanTitle = wire.title

                case .planError(let reason):
                    append(.init(role: .assistant, content: "这份计划没排成：\(reason)"))

                case .done:
                    break
                }
            }
        } catch {
            isTyping = false
            // Re-sending is only safe while nothing has taken effect yet. A
            // stream that died after a tool call or a stored plan has already
            // changed state, and running the turn again would change it twice.
            let untouched = toolResults.isEmpty && generatedPlanTitle == nil
            report(
                .blocking((error as? LocalizedError)?.errorDescription ?? "连接教练失败"),
                retrying: untouched ? userText : nil,
                discarding: untouched ? bubbleID : nil
            )
            // Drop the unanswered user turn so the next attempt isn't malformed.
            if wire.last?.role == "user" { wire.removeLast() }
            return
        }

        isTyping = false

        if refused {
            let fallback = "这个问题我不方便回答。如果有伤病顾虑,请咨询医生。"
            append(.init(role: .assistant, content: fallback))
            if wire.last?.role == "user" { wire.removeLast() }
            await speak(fallback)
            return
        }

        // A plan-only tool turn may contain no text blocks at all. Without a
        // local confirmation, the plan is applied successfully but the user
        // sees a silent conversation and has no route into the result.
        if let generatedPlanTitle {
            let confirmation =
                "计划已生成：\(generatedPlanTitle)。可以直接查看动作、训练部位和安排原因。"
            append(.init(role: .assistant, content: confirmation))
            append(.init(role: .assistant, kind: .generatedPlan, content: generatedPlanTitle))
            streamed = [streamed, confirmation].filter { !$0.isEmpty }.joined(separator: " ")
        }

        // Record what the assistant actually said, including tool calls.
        var assistantBlocks: [WireBlock] = []
        if !streamed.isEmpty { assistantBlocks.append(.text(streamed)) }
        assistantBlocks.append(contentsOf: toolUses)
        // No text, no tool call, no plan, and no error either. This used to
        // return quietly, which put the user's own bubble on screen next to
        // nothing at all — no reply, no spinner, no way to try again. The
        // Worker now reports the truncated turns that caused it, but a coach
        // who answers with silence has to be visible whatever the cause.
        guard !assistantBlocks.isEmpty else {
            CoachLog.thread.error("turn produced nothing")
            report(.blocking("教练这轮没有回复。再试一次。"), retrying: userText)
            if wire.last?.role == "user" { wire.removeLast() }
            return
        }
        wire.append(WireMessage(role: "assistant", content: assistantBlocks))

        // Every tool_use must be answered before the next user turn, so close
        // the loop immediately. One hop only — the coach shouldn't chain tools.
        guard !toolResults.isEmpty, depth == 0 else {
            await speak(streamed)
            return
        }
        wire.append(WireMessage(role: "user", content: toolResults))
        // Reuse the pre-tool snapshot: re-reading state here would show the
        // change the tools just made, and the coach would contradict itself
        // ("changed it to 10 kg" → "no need, you're already at 10 kg").
        let followup = await continueAfterTools(context: context)
        // The tools already ran, so something did change — but a turn where
        // neither leg produced a word leaves that change behind a conversation
        // that looks stalled. `continueAfterTools` only reports when it throws;
        // coming back empty is just as silent to the user. Say so, and offer no
        // retry: re-sending would run the tools a second time.
        if streamed.isEmpty, followup.isEmpty, lastError == nil {
            CoachLog.thread.error("tool turn produced no reply")
            report(.blocking("这轮的调整已经生效，但教练没说话。"))
        }
        await speak([streamed, followup].filter { !$0.isEmpty }.joined(separator: " "))
    }

    /// Second leg of a tool turn: the tool results are already queued in `wire`.
    private func continueAfterTools(context: CoachContext) async -> String {
        guard let api else { return "" }
        isTyping = true

        var streamed = ""
        var bubbleID: String?

        let request = CoachTurnRequest(
            style: style.rawValue,
            state: context,
            memories: memoryProvider?() ?? [],
            history: historyProvider?() ?? [],
            messages: wire
        )

        do {
            for try await event in api.stream(request) {
                if case .text(let delta) = event {
                    isTyping = false
                    streamed += delta
                    if let bubbleID {
                        update(id: bubbleID, content: streamed)
                    } else {
                        let message = ChatMessage(role: .assistant, content: streamed)
                        bubbleID = message.id
                        append(message)
                    }
                }
            }
        } catch {
            // No retry offered: the tools for this turn have already run, so
            // re-sending would apply them a second time.
            report(.blocking((error as? LocalizedError)?.errorDescription ?? "连接教练失败"))
        }

        isTyping = false
        if !streamed.isEmpty {
            wire.append(WireMessage(role: "assistant", content: [.text(streamed)]))
        }
        return streamed
    }

    private func update(id: String, content: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].content = content
    }

    // MARK: - Failures

    /// Records a failure at the severity it deserves.
    ///
    /// Taking a `CoachFailure` rather than a string is the point: a blocking
    /// failure raises the banner and may offer a retry, a notice never does,
    /// and every caller now has to say which it is. Both engines classify
    /// through the same type — see `CoachFailure`.
    ///
    /// `retrying` carries the user's words only when re-sending them is
    /// side-effect free; `discarding` names a half-streamed reply to drop if
    /// that retry happens. Neither applies to a notice.
    private func report(
        _ failure: CoachFailure,
        retrying userText: String? = nil,
        discarding bubbleID: String? = nil
    ) {
        switch failure {
        case .blocking(let message):
            lastError = message
            retryText = userText
            partialBubbleID = bubbleID
        case .notice(let message):
            voiceNotice = message
        }
    }

    /// Re-sends the turn that failed. The user's own bubble is still on screen
    /// from the first attempt, so this goes straight to the wire rather than
    /// through `send(text:)`, which would post it twice.
    func retryLastTurn() {
        guard let text = retryText, !isBusy, work == nil else { return }
        if let partialBubbleID {
            messages.removeAll { $0.id == partialBubbleID }
        }
        clearError()
        work = Task {
            await runLiveTurn(userText: text)
            finishWork()
        }
    }

    func dismissError() {
        clearError()
    }

    private func clearError() {
        lastError = nil
        retryText = nil
        partialBubbleID = nil
    }

    // MARK: - Internals

    private func finishWork() {
        work = nil
    }

    /// Typed or tapped text wins when it names a scripted turn — otherwise the
    /// suggestion chips would answer in the order they were written rather than
    /// the order they were tapped. Voice turns pass nothing and stay in order.
    private func consumeTurn(matching text: String? = nil) -> ScriptedTurn? {
        let match =
            text.flatMap { wanted in
                script.first { $0.userText == wanted && !usedTurns.contains($0.id) }
            } ?? nextTurn

        guard let match else { return nil }
        usedTurns.insert(match.id)
        return match
    }

    private func apply(_ effect: TurnEffect?) {
        guard let effect else { return }
        onEffect(effect)
    }

    private func deliver(_ lines: [CoachLine]) async {
        for line in lines {
            isTyping = true
            try? await Task.sleep(for: .seconds(0.9))
            if Task.isCancelled {
                isTyping = false
                return
            }
            isTyping = false
            let rendered = line.rendered(for: style)
            append(.init(role: .assistant, content: rendered))
            CoachLog.thread.info("deliver: \(rendered)")
            await speak(rendered)
            try? await Task.sleep(for: .seconds(0.25))
        }
    }

    /// TTS is best-effort: a speech outage must never erase or fail a text
    /// reply the user already received. Cancelling the turn stops playback.
    private func speak(_ text: String) async {
        // Checked here rather than at the call sites so no reply can slip past:
        // the opening line, refusals and post-tool summaries all funnel through
        // this one method. Muted means the request is never made, not that the
        // audio is fetched and thrown away.
        guard VoiceOutput.isEnabled else { return CoachLog.voice.info("skip: muted") }
        guard api != nil else { return CoachLog.voice.info("skip: no api") }
        guard !text.isEmpty else { return CoachLog.voice.info("skip: empty text") }
        guard !Task.isCancelled else { return CoachLog.voice.info("skip: cancelled before") }
        guard let api else { return }

        voiceState = .processing
        defer { voiceState = .idle }
        do {
            CoachLog.voice.info("synthesize: \(text.count) chars")
            let audio = try await api.synthesizeSpeech(text)
            CoachLog.voice.info("synthesized: \(audio.count) bytes")
            guard !Task.isCancelled else {
                return CoachLog.voice.info("skip: cancelled after synthesis")
            }
            voiceState = .speaking
            try await speaker.play(audio)
            CoachLog.voice.info("played")
        } catch is CancellationError {
            CoachLog.voice.info("cancelled during playback")
            speaker.stop()
        } catch {
            CoachLog.voice.error("failed: \(String(describing: error))")
            // The words already landed as a bubble, so there is nothing to
            // re-send — only the audio was lost. That makes this a notice, not
            // an error: `report` raises the banner with a retry button this
            // failure has no use for, and `requestPlan` copies `lastError`
            // into `planFailure`, so silent audio was being shown on the plan
            // page as though the plan itself had failed to generate.
            report(.notice((error as? LocalizedError)?.errorDescription ?? "语音播放失败"))
        }
    }

    private func append(_ message: ChatMessage) {
        messages.append(message)
    }
}
