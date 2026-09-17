import SwiftData
import SwiftUI

/// Everything the coach believes about this user, in one place they can audit.
///
/// This used to be a row of one-line chips two thirds of the way down the plan
/// tab. That location made two promises the app could not keep: that a memory
/// fits on one line — the lab writes sentences, and `MemoryChip` clips at 85%
/// scale — and that a plan page is where you go to correct what the AI thinks.
/// The plan tab is for today's training. What the coach knows is a profile, so
/// it lives behind the avatar, where a profile is.
///
/// The switch is the point of the page. A memory the user never said, or said
/// once and no longer means, keeps shaping every generated plan until something
/// contradicts it, and only the user can tell.
struct ProfileSheet: View {
    /// Flagged by the 我的计划 row, acted on by the presenter after this sheet
    /// is gone — the plan is a pushed screen on the stack behind us.
    var onOpenPlan: (() -> Void)?

    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \MemoryRecord.createdAt) private var memories: [MemoryRecord]

    @State private var editing = false
    @State private var composing = false
    @State private var draftText = ""
    @State private var draftCategory: MemoryCategory = .preference

    private var active: [MemoryRecord] { memories.filter(\.active) }
    private var muted: [MemoryRecord] { memories.filter { !$0.active } }

    var body: some View {
        @Bindable var session = session

        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    profileCard
                    if onOpenPlan != nil { planRow }
                    memoryList
                    if !muted.isEmpty { mutedList }
                    AIStyleSelector(selection: $session.aiStyle)
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.vertical, 16)
            }
            .background(Theme.background)
            .navigationTitle("我的档案")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $editing) {
                ProfileEditor()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(Theme.bodyStrong)
                        .tint(Theme.primary)
                }
            }
        }
    }

    // MARK: Sections

    /// 我的计划, which used to be a tab. It sits directly under the profile
    /// card because both answer "what does the app have on file for me" —
    /// today's plan is just the part with a date on it.
    private var planRow: some View {
        Button {
            onOpenPlan?()
            dismiss()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "checklist")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.lightOrange))

                VStack(alignment: .leading, spacing: 4) {
                    Text("我的计划")
                        .font(Theme.cardTitle)
                        .foregroundStyle(Theme.mainText)
                    Text(
                        session.canStartWorkout
                            ? session.plan.title
                            : "还没有可用计划"
                    )
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.primary)
            }
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("open-my-plan")
    }

    /// The welcome answers, restated as the coach reads them. Tapping opens the
    /// same questions again — the goal, the venue and the bad knee are the one
    /// part of the profile the user chose from a list, so a list is how they
    /// change it. Everything else on this page is free text.
    @ViewBuilder
    private var profileCard: some View {
        if let profile = store?.profile() {
            Button {
                editing = true
            } label: {
                HStack(spacing: 14) {
                    Mascot(pose: .idle, size: 52)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.summary)
                            .font(Theme.cardTitle)
                            .foregroundStyle(Theme.mainText)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        Text(
                            "每周 \(store?.weeklyTarget ?? profile.weeklyTarget) 次 · "
                                + profile.style.label
                        )
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondaryText)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.primary)
                }
                .card(filled: Theme.lightOrange)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("edit-profile")
        }
    }

    private var memoryList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("AI 记住的事")
                    .font(Theme.cardTitle)
                    .foregroundStyle(Theme.mainText)
                Spacer(minLength: 8)
                Text("\(active.count) 条")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { composing.toggle() }
                } label: {
                    Image(systemName: composing ? "xmark" : "plus")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Theme.lightOrange))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("add-memory")
                .accessibilityLabel(composing ? "取消" : "自己加一条")
            }

            if composing {
                composer
            }

            if active.isEmpty {
                Text("还没有记录。训练时说一句，我就记住了。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Text("这些会进入每一次计划和对话。记错了就关掉它。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)

                VStack(spacing: 8) {
                    ForEach(active) { record in
                        MemoryRow(record: record, muted: false) {
                            store?.setMemory(id: record.id, active: false)
                        }
                    }
                }
            }
        }
    }

    /// Writing a memory by hand.
    ///
    /// The coach only learns things the user happens to say mid-set, which
    /// leaves out everything they know about themselves before they arrive.
    /// The category picker is here because the same sentence is read
    /// differently depending on it — an injury constrains the plan, a
    /// preference only shapes it.
    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("比如：晚上练完睡不着，别排太晚的高强度", text: $draftText, axis: .vertical)
                .font(Theme.body)
                .lineLimit(1...3)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("memory-text")

            HStack(spacing: 6) {
                ForEach(MemoryCategory.pickable, id: \.self) { category in
                    Button {
                        draftCategory = category
                    } label: {
                        Text(category.label)
                            .font(Theme.caption)
                            .foregroundStyle(
                                draftCategory == category ? .white : Theme.secondaryText
                            )
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(
                                        draftCategory == category
                                            ? Theme.primary : Theme.surface
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 8)

                Button("记住") { saveDraft() }
                    .font(Theme.bodyStrong)
                    .foregroundStyle(canSaveDraft ? Theme.primary : Theme.secondaryText)
                    .disabled(!canSaveDraft)
                    .accessibilityIdentifier("save-memory")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface)
        )
    }

    private var canSaveDraft: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func saveDraft() {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // A user-written memory gets its own id space: `upsertMemory` matches on
        // id, and reusing one of the seeded ids would overwrite an answer the
        // welcome flow or the lab still owns.
        store?.upsertMemory(
            id: "user-\(UUID().uuidString)",
            category: draftCategory,
            text: text,
            sourceSessionID: nil
        )
        draftText = ""
        draftCategory = .preference
        withAnimation(.easeInOut(duration: 0.2)) { composing = false }
    }

    private var mutedList: some View {
        VStack(alignment: .leading, spacing: 10) {
            SheetSectionTitle(title: "已关闭", detail: "\(muted.count) 条")

            VStack(spacing: 8) {
                ForEach(muted) { record in
                    MemoryRow(record: record, muted: true) {
                        store?.setMemory(id: record.id, active: true)
                    }
                }
            }
        }
    }
}

/// One remembered fact, on as many lines as it takes.
private struct MemoryRow: View {
    let record: MemoryRecord
    let muted: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: record.category.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(muted ? Theme.secondaryText : Theme.primary)
                .frame(width: 18, height: 20)

            Text(record.text)
                .font(Theme.body)
                .foregroundStyle(muted ? Theme.secondaryText : Theme.mainText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: toggle) {
                Text(muted ? "恢复" : "关闭")
                    .font(Theme.caption)
                    .foregroundStyle(muted ? Theme.primary : Theme.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(Theme.surface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(muted ? "恢复这条记忆" : "关闭这条记忆")
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(muted ? Theme.surface : Theme.background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }
}

private struct SheetSectionTitle: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Theme.cardTitle)
                .foregroundStyle(Theme.mainText)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// The avatar in the page header, doing a job.
///
/// It was decoration before. Making it the way in keeps the header at two
/// controls instead of three, and the count badge is what tells the user
/// there is something behind it.
struct ProfileHeaderButton: View {
    let memoryCount: Int
    let pose: MascotPose
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Mascot(pose: pose, size: 42)
                .overlay(alignment: .topTrailing) {
                    if memoryCount > 0 {
                        Text("\(memoryCount)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Capsule(style: .continuous).fill(Theme.primary))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Theme.background, lineWidth: 1.5)
                            )
                            .offset(x: 4, y: -2)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("open-profile")
        .accessibilityLabel("我的档案")
    }
}

/// The welcome flow's three list questions, asked again.
///
/// Deliberately not the tone picker or the memory list — those are already
/// editable on the page this pushes from, and a fact you can change in two
/// places is a fact that will eventually disagree with itself.
private struct ProfileEditor: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.workoutStore) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft = UserProfile()
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                group("训练目标") {
                    ForEach(TrainingGoal.allCases) { goal in
                        OptionCard(
                            symbol: goal.symbol,
                            title: goal.label,
                            detail: goal.detail,
                            selected: draft.goal == goal
                        ) {
                            draft.goal = goal
                        }
                    }
                }

                group("常去哪训练") {
                    ForEach(TrainingVenue.allCases) { venue in
                        OptionCard(
                            symbol: venue.symbol,
                            title: venue.label,
                            detail: venue.detail,
                            selected: draft.venue == venue
                        ) {
                            draft.venue = venue
                        }
                    }
                }

                group("需要避开的地方") {
                    ForEach(BodyCondition.allCases) { condition in
                        OptionCard(
                            symbol: condition.symbol,
                            title: condition.label,
                            detail: condition.detail,
                            selected: draft.conditions.contains(condition),
                            multiple: true
                        ) {
                            toggle(condition)
                        }
                    }

                    OptionCard(
                        symbol: "checkmark.seal",
                        title: "都没有",
                        detail: "取消勾选后，对应的那条记忆会被关掉。",
                        selected: draft.conditions.isEmpty,
                        multiple: true
                    ) {
                        draft.conditions = []
                    }
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.vertical, 16)
        }
        .background(Theme.background)
        .navigationTitle("改档案")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") { save() }
                    .font(Theme.bodyStrong)
                    .tint(Theme.primary)
                    .accessibilityIdentifier("save-profile")
            }
        }
        .task {
            // Only on first appearance: reloading after a save would throw away
            // edits made while the write is still settling.
            guard !loaded, let profile = store?.profile() else { return }
            draft = profile
            loaded = true
        }
    }

    @ViewBuilder
    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Theme.cardTitle)
                .foregroundStyle(Theme.mainText)
            VStack(spacing: 8) { content() }
        }
    }

    private func toggle(_ condition: BodyCondition) {
        if let index = draft.conditions.firstIndex(of: condition) {
            draft.conditions.remove(at: index)
        } else {
            draft.conditions.append(condition)
        }
    }

    private func save() {
        // The tone lives on the profile page, so carry the current one through
        // rather than writing back the value this draft was loaded with.
        var updated = draft
        updated.style = session.aiStyle
        store?.updateProfile(updated)
        dismiss()
    }
}
