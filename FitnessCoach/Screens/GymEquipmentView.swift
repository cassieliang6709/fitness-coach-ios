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
        MobileAppShell {
            PageHeader(title: "这家有什么", onBack: { path.removeLast() }) {
                Button("恢复标准") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        owned = Set(GymEquipment.standardNames)
                    }
                }
                .font(Theme.rowMeta)
                .foregroundStyle(Theme.primary)
                .accessibilityIdentifier("gym-reset-standard")
            }

            PageScroll(spacing: 16, bottomPadding: 12) {
                FineNotice(text: notice, kind: .info)

                ForEach(GymEquipment.zones) { zone in
                    zoneSection(zone)
                }

                cameraSection
            }
        } bottom: {
            BottomBar {
                PrimaryButton(title: "保存", enabled: !owned.isEmpty) { save() }
                    .accessibilityIdentifier("gym-save")
            }
        }
        .onAppear(perform: load)
    }

    // MARK: - Sections

    private func zoneSection(_ zone: GymEquipmentZone) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FineLabel(text: zone.name) {
                FineDetail(text: "\(zone.items.filter { owned.contains($0.name) }.count)/\(zone.items.count)")
            }

            FineList {
                ForEach(Array(zone.items.enumerated()), id: \.element.id) { index, item in
                    Button {
                        toggle(item.name)
                    } label: {
                        FineRow(
                            showsDivider: index > 0,
                            leading: { mark(for: item.name) },
                            title: item.name,
                            subtitle: nil,
                            trailing: {
                                if !owned.contains(item.name) {
                                    Text("没有")
                                        .font(Theme.rowMeta)
                                        .foregroundStyle(Theme.secondaryText)
                                }
                            }
                        )
                        .opacity(owned.contains(item.name) ? 1 : 0.55)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("gym-item-\(item.name)")
                }
            }
        }
    }

    private func mark(for name: String) -> some View {
        Image(systemName: owned.contains(name) ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(owned.contains(name) ? Theme.primary : Theme.border)
    }

    /// The camera, demoted. It used to be the first thing on the home page; it
    /// needed good light, a clear shot and a service that was up, and it still
    /// missed whatever was behind you. Here it only has to add names to a list
    /// that is already mostly right.
    @ViewBuilder private var cameraSection: some View {
        if let vision {
            VStack(alignment: .leading, spacing: 10) {
                FineLabel("拍照补充")

                if showsScanner {
                    GymPhotoScanner(vision: vision, goal: profile.goal.label)

                    if !vision.confirmedEquipment.isEmpty {
                        GhostButton(title: "把认出的器材勾上", symbol: "checkmark.circle") {
                            merge(vision.confirmedEquipment)
                        }
                    }
                } else {
                    GhostButton(title: "拍一张照片认器材", symbol: "camera") {
                        withAnimation(.easeInOut(duration: 0.2)) { showsScanner = true }
                    }
                    .accessibilityIdentifier("gym-open-scanner")
                }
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
