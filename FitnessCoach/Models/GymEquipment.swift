import Foundation

/// What a 乐刻 room actually contains, as a list the user can correct.
///
/// The camera was the original answer to "what can I do here", and it is the
/// wrong one to lead with: it needs good light, a clear line of sight, a
/// recognition service that is up, and it still misses the machine behind you.
/// A 乐刻 store is standardised enough that a prefilled checklist is right most
/// of the time, and where it is wrong the user fixes it in one tap instead of
/// walking the floor taking photos.
///
/// Prefilled, not assumed: 乐刻 publishes no per-store equipment list, and
/// stores differ — older ones have no 动感单车, newer ones added a 蝴蝶机. So
/// `isStandard` marks what is in essentially every store and starts ticked,
/// and everything else starts unticked for the user to add.
struct GymEquipmentItem: Identifiable, Hashable {
    let name: String
    /// In essentially every 乐刻 store, so it starts ticked.
    let isStandard: Bool
    let equipment: Set<ExerciseEquipment>
    /// Catalogue movements this one station is the only way to do.
    ///
    /// `ExerciseEquipment.machine` lumps six distinct 乐刻 machines into one
    /// value, so the equipment set alone cannot tell 坐姿推胸 from 坐姿腿推:
    /// owning either would satisfy both. This list is the fine distinction —
    /// unticking 坐姿腿弯举 drops 坐姿腿弯举 and nothing else.
    ///
    /// Only single-source movements belong here. 帕洛夫抗旋推 runs off a band
    /// as well as the cable stack, so unticking 龙门架 must not remove it.
    let enables: [String]

    var id: String { name }

    init(
        _ name: String,
        standard: Bool = true,
        _ equipment: Set<ExerciseEquipment>,
        enables: [String] = []
    ) {
        self.name = name
        self.isStandard = standard
        self.equipment = equipment
        self.enables = enables
    }
}

/// One area of the store. Grouping matters more than it looks: the user is
/// standing in the room reading down the list, and the room is laid out this
/// way too.
struct GymEquipmentZone: Identifiable, Hashable {
    let name: String
    let items: [GymEquipmentItem]

    var id: String { name }
}

enum GymEquipment {
    /// 乐刻's standard layout: a cardio bank by the window, free weights along
    /// the mirror, a row of fixed machines, and a separate group-class studio —
    /// the only place in the store with guaranteed floor space and mats.
    static let zones: [GymEquipmentZone] = [
        GymEquipmentZone(
            name: "有氧区",
            items: [
                GymEquipmentItem("跑步机", [.cardioMachine]),
                GymEquipmentItem("椭圆机", [.cardioMachine]),
                GymEquipmentItem("划船机", [.cardioMachine]),
                GymEquipmentItem("动感单车", standard: false, [.cardioMachine]),
            ]
        ),
        GymEquipmentZone(
            name: "自由重量区",
            items: [
                GymEquipmentItem("哑铃", [.dumbbell]),
                GymEquipmentItem("杠铃", [.barbell]),
                GymEquipmentItem("史密斯架", [.barbell]),
                GymEquipmentItem("深蹲架", [.barbell]),
                GymEquipmentItem("可调训练凳", [.bench]),
                GymEquipmentItem("壶铃", standard: false, [.kettlebell]),
            ]
        ),
        GymEquipmentZone(
            name: "固定器械区",
            items: [
                GymEquipmentItem(
                    "龙门架",
                    [.cable],
                    enables: ["face-pull", "triceps-pressdown"]
                ),
                GymEquipmentItem("高位下拉", [.cable], enables: ["lat-pulldown"]),
                GymEquipmentItem("坐姿划船", [.cable], enables: ["seated-cable-row"]),
                GymEquipmentItem("坐姿推胸", [.machine], enables: ["machine-chest-press"]),
                GymEquipmentItem("坐姿腿推", [.machine], enables: ["leg-press"]),
                GymEquipmentItem("坐姿腿弯举", [.machine], enables: ["leg-curl"]),
                GymEquipmentItem(
                    "助力引体架",
                    standard: false,
                    [.machine, .pullUpBar],
                    enables: ["assisted-pull-up"]
                ),
                GymEquipmentItem("蝴蝶机夹胸", standard: false, [.machine]),
            ]
        ),
        GymEquipmentZone(
            name: "团课房",
            items: [
                GymEquipmentItem("瑜伽垫", [.mat]),
                GymEquipmentItem("弹力带", [.resistanceBand]),
                GymEquipmentItem("泡沫轴", [.bodyweight]),
                GymEquipmentItem("踏板", standard: false, [.step]),
                GymEquipmentItem("战绳", standard: false, [.battleRope]),
            ]
        ),
    ]

    static let allItems: [GymEquipmentItem] = zones.flatMap(\.items)

    /// What the checklist opens with before the user has touched it.
    static let standardNames: [String] = allItems.filter(\.isStandard).map(\.name)

    static func item(named name: String) -> GymEquipmentItem? {
        allItems.first { $0.name == name }
    }

    /// Movements the room cannot do, because the one station they need is
    /// marked absent.
    ///
    /// Derived from what is *missing* rather than what is present, so a name
    /// the checklist has never heard of — a scanner result, a gym that is not
    /// 乐刻 — blocks nothing.
    static func blockedExerciseIDs(owned: [String]) -> Set<String> {
        let ownedNames = Set(owned)
        return allItems
            .filter { !ownedNames.contains($0.name) }
            .reduce(into: Set<String>()) { $0.formUnion($1.enables) }
    }

    /// Equipment classes a list of names implies.
    ///
    /// Checklist items resolve by exact name. Anything else falls back to
    /// substring matching, which is what the photo scanner and the onboarding
    /// free-text field produce.
    static func equipment(for names: [String]) -> Set<ExerciseEquipment> {
        names.reduce(into: Set<ExerciseEquipment>()) { result, raw in
            if let item = item(named: raw) {
                result.formUnion(item.equipment)
                return
            }
            result.formUnion(inferred(from: raw))
        }
    }

    private static func inferred(from raw: String) -> Set<ExerciseEquipment> {
        let name = raw.lowercased()
        var found: Set<ExerciseEquipment> = []
        if name.contains("哑铃") || name.contains("dumbbell") { found.insert(.dumbbell) }
        if name.contains("壶铃") || name.contains("kettlebell") { found.insert(.kettlebell) }
        if name.contains("杠铃") || name.contains("barbell") { found.insert(.barbell) }
        if name.contains("龙门") || name.contains("绳索") || name.contains("cable") {
            found.insert(.cable)
        }
        if name.contains("单杠") || name.contains("pull-up") { found.insert(.pullUpBar) }
        if name.contains("训练凳") || name.contains("bench") { found.insert(.bench) }
        if name.contains("弹力带") || name.contains("band") { found.insert(.resistanceBand) }
        if name.contains("瑜伽垫") || name.contains("mat") { found.insert(.mat) }
        if name.contains("跑步机") || name.contains("单车") || name.contains("椭圆")
            || name.contains("划船机") || name.contains("cardio")
        {
            found.insert(.cardioMachine)
        }
        if name.contains("战绳") || name.contains("battle rope") { found.insert(.battleRope) }
        if name.contains("器械") || name.contains("machine") { found.insert(.machine) }
        return found
    }
}
