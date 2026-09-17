import SwiftUI

/// Routes mirror the spec's URL paths one-to-one.
/// /home is the stack root; the rest are pushed destinations.
enum Route: Hashable {
    case home
    case plans
    case myPlan
    case exerciseLibrary
    case exerciseDraw
    case exerciseDetail(String)
    case labLesson(Int)
    case finalLab
    case labLicense
    case knowledge(String)
    case restNode(String)
    case trainingNode(String)
    case weekReview
    case legDay
    case strength
    case cardio
    case review

    var path: String {
        switch self {
        case .home: return "/home"
        case .plans: return "/plans"
        case .myPlan: return "/plan/today"
        case .exerciseLibrary: return "/exercises"
        case .exerciseDraw: return "/exercises/draw"
        case .exerciseDetail(let id): return "/exercises/\(id)"
        case .labLesson(let day): return "/lab/\(day)"
        case .finalLab: return "/lab/final"
        case .labLicense: return "/lab/license"
        case .knowledge(let id): return "/path/knowledge/\(id)"
        case .restNode(let id): return "/path/rest/\(id)"
        case .trainingNode(let id): return "/path/train/\(id)"
        case .weekReview: return "/path/review"
        case .legDay: return "/plans/leg-day"
        case .strength: return "/workout/strength"
        case .cardio: return "/workout/cardio"
        case .review: return "/workout/review"
        }
    }

    init?(path: String) {
        // Ahead of the `/exercises/` prefix below, which would otherwise read
        // this as an exercise whose id is "draw".
        if path == "/exercises/draw" {
            self = .exerciseDraw
            return
        }
        if path == "/lab/final" {
            self = .finalLab
            return
        }
        if path == "/lab/license" {
            self = .labLicense
            return
        }
        if path == "/path/review" {
            self = .weekReview
            return
        }
        if path.hasPrefix("/path/knowledge/"), path.count > "/path/knowledge/".count {
            self = .knowledge(String(path.dropFirst("/path/knowledge/".count)))
            return
        }
        if path.hasPrefix("/path/rest/"), path.count > "/path/rest/".count {
            self = .restNode(String(path.dropFirst("/path/rest/".count)))
            return
        }
        if path.hasPrefix("/path/train/"), path.count > "/path/train/".count {
            self = .trainingNode(String(path.dropFirst("/path/train/".count)))
            return
        }
        if path.hasPrefix("/lab/"),
            let day = Int(path.dropFirst("/lab/".count)),
            (1...6).contains(day)
        {
            self = .labLesson(day)
            return
        }
        if path.hasPrefix("/exercises/"), path.count > "/exercises/".count {
            self = .exerciseDetail(String(path.dropFirst("/exercises/".count)))
            return
        }
        guard let match = Route.all.first(where: { $0.path == path }) else { return nil }
        self = match
    }

    static let all: [Route] = [
        .home, .plans, .myPlan, .exerciseLibrary, .exerciseDraw, .labLesson(1), .finalLab,
        .labLicense, .weekReview, .legDay, .strength, .cardio, .review,
    ]

    /// The one place that knows which screen a path node opens.
    ///
    /// The path list and the home button both need this, and when they each
    /// carried their own copy of the switch they had already drifted on Day 7.
    static func opening(_ node: PathNode) -> Route {
        switch node.kind {
        case .lesson(let day): return day == 7 ? .finalLab : .labLesson(day)
        case .training: return .trainingNode(node.id)
        case .knowledge(let id): return .knowledge(id)
        case .rest: return .restNode(node.id)
        case .review: return .weekReview
        }
    }
}

struct RootView: View {
    let session: WorkoutSession
    let store: WorkoutStore

    @State private var path: [Route] = []
    @State private var labProgress: LabProgress
    @State private var pathProgress: PathProgress
    /// A stored profile means the welcome flow is done. Held in state so
    /// finishing onboarding swaps the root without a relaunch.
    @State private var onboarded: Bool

    init(session: WorkoutSession, store: WorkoutStore) {
        self.session = session
        self.store = store
        _onboarded = State(initialValue: store.hasProfile)
        let lab = LabProgress()
        _labProgress = State(initialValue: lab)
        _pathProgress = State(initialValue: PathProgress(labProgress: lab))
    }

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .home:
                        HomeView(path: $path)
                    case .plans:
                        PlanLibraryView(path: $path)
                    case .myPlan:
                        MyPlanView(path: $path)
                    case .exerciseLibrary:
                        ExerciseLibraryView(path: $path)
                    case .exerciseDraw:
                        ExerciseDrawView(path: $path)
                    case .exerciseDetail(let id):
                        ExerciseDetailView(exerciseID: id, path: $path)
                    case .labLesson(let day):
                        LabLessonView(day: day, path: $path)
                    case .finalLab:
                        FinalLabView(path: $path)
                    case .labLicense:
                        LabLicenseView(path: $path)
                    case .knowledge(let id):
                        KnowledgeNodeView(articleID: id, path: $path)
                    case .restNode(let id):
                        RestNodeView(nodeID: id, path: $path)
                    case .trainingNode(let id):
                        LegDayDetailView(nodeID: id, path: $path)
                    case .weekReview:
                        WeekReviewView(path: $path)
                    case .legDay:
                        LegDayDetailView(path: $path)
                    case .strength:
                        StrengthCoachView(path: $path)
                    case .cardio:
                        CardioCoachView(path: $path)
                    case .review:
                        ReviewView(path: $path)
                    }
                }
        }
        .environment(session)
        .environment(labProgress)
        .environment(pathProgress)
        .environment(\.workoutStore, store)
        .tint(Theme.primary)
        .preferredColorScheme(.light)
        .onAppear(perform: applyLaunchRoute)
        .task(id: onboarded) {
            if onboarded {
                // Before the plan request, not after: a plan generated without
                // the lab's answers would be the one the user keeps.
                session.absorbLabAnswers(labProgress)
                async let plan: Void = session.syncPlan(generateIfMissing: true)
                async let catalogue: Void = session.syncExerciseCatalog()
                _ = await (plan, catalogue)
            }
        }
    }

    @ViewBuilder
    private var root: some View {
        if onboarded {
            HomeView(path: $path)
        } else {
            WelcomeView(onFinish: finishOnboarding)
        }
    }

    /// The welcome answers become the profile, the memory chips and the coach's
    /// tone in one step — nothing is left for the user to set up afterwards.
    private func finishOnboarding(_ profile: UserProfile) {
        store.completeOnboarding(profile)
        session.aiStyle = profile.style
        withAnimation(.easeInOut(duration: 0.3)) {
            onboarded = true
        }
    }

    /// Deep-link straight to a route for screenshotting and manual QA. This
    /// keeps the selected app mode (live or `-demo`) unchanged:
    /// `xcrun simctl launch booted <id> -route /workout/strength`
    private func applyLaunchRoute() {
        #if DEBUG
        guard path.isEmpty,
            onboarded,
            let raw = requestedLaunchRoute,
            let route = Route(path: raw),
            route != .home
        else { return }
        path = [route]
        #endif
    }

    /// Explicit launch arguments must win over any route left in defaults by a
    /// previous simulator run; UI tests rely on each launch being isolated.
    private var requestedLaunchRoute: String? {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-route"),
            arguments.indices.contains(index + 1)
        {
            return arguments[index + 1]
        }
        return UserDefaults.standard.string(forKey: "route")
    }
}

// MARK: - Navigation helpers

extension Array where Element == Route {
    /// Replace the coaching page rather than stacking them, so "back" from
    /// cardio never lands on a finished strength session.
    mutating func replaceLast(with route: Route) {
        if isEmpty {
            append(route)
        } else {
            self[count - 1] = route
        }
    }

    mutating func popToRoot() {
        removeAll()
    }
}

// MARK: - Store access

private struct WorkoutStoreKey: EnvironmentKey {
    static let defaultValue: WorkoutStore? = nil
}

extension EnvironmentValues {
    var workoutStore: WorkoutStore? {
        get { self[WorkoutStoreKey.self] }
        set { self[WorkoutStoreKey.self] = newValue }
    }
}
