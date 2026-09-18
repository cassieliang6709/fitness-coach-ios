import SwiftUI

/// /gym — 这家有什么.
///
/// The list the whole equipment story now runs through. It opens prefilled with
/// 乐刻's standard configuration, so a user in a standard store confirms it in
/// one tap; anyone else unticks the two or three machines their store is
/// missing. The photo scanner is still here, one level down, as a way to fill
/// the list in rather than as a separate answer to the same question.
struct GymEquipmentView: View {
    @Environment(\.workoutStore) private var store
    @Binding var path: [Route]

    /// The working copy. Committed on 保存 so backing out of the screen does
    /// not silently rewrite the gym.
    @State private var owned: Set<String> = []
    @State private var loaded = false
    @State private var vision = GymVision(userID: InstallIdentity.current)
    @State private var showsScanner = false

    private var profile: UserProfile { store?.profile() ?? UserProfile() }

    var body: some View {
        // A real `List`, because this screen is nothing but a list. Section
        // headers, inset-grouped grouping, separator insets and row growth at
        // larger text sizes all come from the platform rather than from
        // `FineList` imitating it.
        List {
            ForEach(GymEquipment.zones) { zone in
                Section {
                    ForEach(zone.items) { item in
                        Button {
                            toggle(item.name)
                        } label: {
                            row(for: item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("gym-item-\(item.name)")
                    }
                } header: {
                    HStack {
                        Text(zone.name)
                        Spacer()
                        Text("\(zone.items.filter { owned.contains($0.name) }.count)/\(zone.items.count)")
                            .monospacedDigit()
                    }
                } footer: {
                    if zone.id == GymEquipment.zones.first?.id {
                        Text(notice)
                    }
                }
            }

            cameraSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("这家有什么")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("恢复标准") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        owned = Set(GymEquipment.standardNames)
                    }
                }
                .accessibilityIdentifier("gym-reset-standard")
            }
        }
        // Above the list rather than under a divider on an opaque strip: the
        // list scrolls beneath it and the system supplies the edge effect.
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "保存", enabled: !owned.isEmpty) { save() }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 6)
                .accessibilityIdentifier("gym-save")
        }
        .onAppear(perform: load)
    }

    // MARK: - Rows

    private func row(for item: GymEquipmentItem) -> some View {
        let has = owned.contains(item.name)
        return HStack(spacing: 12) {
            Image(systemName: has ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(has ? Theme.primary : Theme.tertiaryText)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .foregroundStyle(has ? Theme.mainText : Theme.secondaryText)
                // What this one station is the only way to do. Unticking it
                // removes exactly these, so it is worth saying on the row.
                if has, !item.enables.isEmpty {
                    Text(
                        item.enables
                            .compactMap { ExerciseCatalog.exercise(id: $0)?.name }
                            .joined(separator: "、")
                    )
                    .font(Theme.rowMeta)
                    .foregroundStyle(Theme.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if !has {
                Text("没有")
                    .font(Theme.rowMeta)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The camera, demoted. It used to be the first thing on the home page; it
    /// needed good light, a clear shot and a service that was up, and it still
    /// missed whatever was behind you. Here it only has to add names to a list
    /// that is already mostly right.
    @ViewBuilder private var cameraSection: some View {
        if let vision {
            Section {
                if showsScanner {
                    GymPhotoScanner(vision: vision, goal: profile.goal.label)

                    if !vision.confirmedEquipment.isEmpty {
                        Button("把认出的器材勾上") { merge(vision.confirmedEquipment) }
                            .foregroundStyle(Theme.primary)
                    }
                } else {
                    Button("拍一张照片认器材") {
                        withAnimation(.easeInOut(duration: 0.2)) { showsScanner = true }
                    }
                    .foregroundStyle(Theme.primary)
                    .accessibilityIdentifier("gym-open-scanner")
                }
            } header: {
                Text("拍照补充")
            } footer: {
                Text("点掉一台机器，只会去掉这台机器才能做的动作。")
            }
        }
    }

    private var notice: String {
        guard profile.gymEquipmentEdited else {
            return "按乐刻标准配置勾好了。这家没有的，点掉它。"
        }
        return "勾了 \(owned.count) 件。只推荐这些做得到的动作。"
    }

    // MARK: - Editing

    private func load() {
        guard !loaded else { return }
        loaded = true
        let saved = profile.equipment
        // A gym nobody has described yet opens on the standard configuration,
        // not on an empty list: the fastest correct path through this screen is
        // 保存 without touching anything.
        owned = saved.isEmpty ? Set(GymEquipment.standardNames) : Set(saved)
    }

    private func toggle(_ name: String) {
        withAnimation(.easeInOut(duration: 0.14)) {
            if owned.contains(name) {
                owned.remove(name)
            } else {
                owned.insert(name)
            }
        }
    }

    /// Recognised names that match a checklist item tick it; anything else is
    /// kept verbatim, because a store with a machine the list has never heard
    /// of is exactly the case the camera is still useful for.
    private func merge(_ names: [String]) {
        withAnimation(.easeInOut(duration: 0.18)) {
            owned.formUnion(names)
        }
    }

    private func save() {
        guard let store else { return }
        var updated = profile
        // Stored in checklist order rather than tap order, so the coach and the
        // memory list read the room the way the room is laid out.
        updated.equipment = GymEquipment.allItems.map(\.name).filter { owned.contains($0) }
            + owned.subtracting(GymEquipment.allItems.map(\.name)).sorted()
        updated.gymEquipmentEdited = true
        store.updateProfile(updated)
        path.removeLast()
    }
}
