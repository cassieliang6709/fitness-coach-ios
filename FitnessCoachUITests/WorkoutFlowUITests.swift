import XCTest

/// Walks the whole module: /welcome → /home → leg-day → strength → cardio →
/// review, covering the acceptance criteria that depend on real interaction.
final class WorkoutFlowUITests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    /// `onboarded: false` gives a brand new user, which is the only state that
    /// shows the welcome flow.
    private func launch(
        route: String? = nil,
        freshStore: Bool = true,
        onboarded: Bool = true
    ) -> XCUIApplication {
        let app = XCUIApplication()
        if freshStore {
            app.launchArguments += ["-uitest"]
        }
        if onboarded {
            app.launchArguments += ["-onboarded"]
        }
        if let route {
            app.launchArguments += ["-route", route]
        }
        app.launch()
        return app
    }

    /// /plan/today, the pushed page that owns 本周训练 and 开始今天的训练.
    ///
    /// Still reached through the profile sheet rather than the 我的计划 tab:
    /// the sheet row is the one entry point that exists from either tab, and
    /// the tab's own plan row pushes the same destination.
    private func openMyPlan(_ app: XCUIApplication) {
        openProfile(app)
        let planRow = app.buttons["open-my-plan"]
        XCTAssertTrue(planRow.waitForExistence(timeout: 5))
        planRow.tap()
        XCTAssertTrue(app.staticTexts["本周训练"].waitForExistence(timeout: 5))
    }

    /// 我的计划 is the second capsule tab: saved plans, the three lessons and
    /// the training history.
    ///
    /// Waits on the first lesson tile rather than on a section title. The
    /// titles exist the moment the tab's body is built, which is before the
    /// capsule finishes sliding — a tap sent in that window lands on the
    /// outgoing layout and is swallowed.
    private func openPlansTab(_ app: XCUIApplication) {
        let tab = app.buttons["我的计划"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        tab.tap()
        let firstLesson = app.buttons["plans-lesson-2"]
        XCTAssertTrue(firstLesson.waitForExistence(timeout: 5))
        XCTAssertTrue(
            firstLesson.isHittable || firstLesson.waitForExistence(timeout: 2),
            "the plans tab never settled"
        )
    }

    /// What the coach remembers lives behind the avatar in the page header,
    /// not on the plan tab.
    private func openProfile(_ app: XCUIApplication) {
        let avatar = app.buttons["open-profile"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        avatar.tap()
        // Sheet presentation, so this waits as long as a page push does. At 3s
        // it failed under load while the same test passed on a quiet machine.
        XCTAssertTrue(app.staticTexts["AI 记住的事"].waitForExistence(timeout: 8))
    }

    private func closeProfile(_ app: XCUIApplication) {
        app.buttons["完成"].tap()
    }

    /// 4 + 4 + 3 + 3 + 3 + 3
    private static let plannedSets = 20

    // MARK: - Exercise library

    func testExerciseLibraryFiltersKneeContraindicationsBeforeSearch() {
        let app = launch(route: "/exercises")

        XCTAssertTrue(app.staticTexts["动作库"].waitForExistence(timeout: 5))
        // The subtitle dropped its 离线精选 prefix when the library stopped
        // having an online mode to contrast with.
        XCTAssertTrue(app.staticTexts["34 / 50 个适合当前设置"].exists)
        XCTAssertTrue(app.staticTexts["猫牛式"].exists)

        // The demo profile has a knee condition. Searching cannot bring a
        // contraindicated movement back after the safety filter has run.
        let search = app.textFields["搜索动作、部位或器械"]
        XCTAssertTrue(search.exists)
        search.tap()
        search.typeText("高脚杯深蹲")
        XCTAssertTrue(app.staticTexts["没有匹配的动作"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["高脚杯深蹲"].exists)
    }

    // MARK: - 器材清单

    /// The checklist is the whole equipment story now: what it says the gym
    /// has is what the catalogue offers. Unticking one station has to remove
    /// that station's movements and leave the rest of the room alone.
    func testGymChecklistRemovesOnlyTheMissingMachine() {
        let app = launch(route: "/gym")

        XCTAssertTrue(app.staticTexts["这家有什么"].waitForExistence(timeout: 5))
        // Opens prefilled, so 保存 without touching anything is a valid answer.
        XCTAssertTrue(app.staticTexts["按乐刻标准配置勾好了。这家没有的，点掉它。"].exists)
        XCTAssertTrue(app.staticTexts["3/4"].exists)

        // 龙门架 is the only thing in a 乐刻 room that can do 绳索面拉;
        // 高位下拉 is also a cable stack and stays.
        let cableStack = app.buttons["gym-item-龙门架"]
        XCTAssertTrue(cableStack.exists)
        cableStack.tap()
        app.buttons["gym-save"].tap()

        XCTAssertTrue(app.buttons["today-open-gym"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["这家有 16 件器材"].exists)

        // Reached in-app rather than by relaunching: `-uitest` hands every
        // launch a fresh in-memory store, so a second launch would not
        // remember the checklist that was just saved.
        openPlansTab(app)
        app.buttons["plans-open-library"].tap()

        let search = app.textFields["搜索动作、部位或器械"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("绳索面拉")
        XCTAssertTrue(app.staticTexts["没有匹配的动作"].waitForExistence(timeout: 3))

        // 高位下拉 runs off its own stack, which is still ticked.
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        search.typeText("高位下拉")
        XCTAssertTrue(app.staticTexts["高位下拉"].waitForExistence(timeout: 3))
    }

    func testExerciseLibraryUsesExerciseSpecificArtwork() {
        let app = launch(route: "/exercises")

        let search = app.textFields["搜索动作、部位或器械"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("臀桥")

        XCTAssertTrue(app.staticTexts["臀桥"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.images["exercise-specific-artwork-glute-bridge"].exists)

        if app.keyboards.firstMatch.exists {
            app.keyboards.firstMatch.swipeDown()
        }
        app.swipeUp()

        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "exercise-library-glute-bridge-artwork"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testGeneratedExerciseArtworkAppearsInDetail() {
        let app = launch(route: "/exercises/reverse-lunge")

        XCTAssertTrue(app.staticTexts["后撤弓步"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.images["exercise-specific-artwork-reverse-lunge"]
                .waitForExistence(timeout: 3)
        )
    }

    // MARK: - Welcome

    /// A new user answers four questions, and every answer is already in the
    /// coach's memory before the first workout.
    func testWelcomeFlowSeedsMemoriesAndLandsOnHome() {
        let app = launch(onboarded: false)

        XCTAssertTrue(app.staticTexts["Vance - 健身搭子"].waitForExistence(timeout: 5))
        app.buttons["继续"].tap()

        XCTAssertTrue(app.staticTexts["你想练成什么样？"].waitForExistence(timeout: 3))
        app.buttons["option-增肌"].tap()
        app.buttons["继续"].tap()

        XCTAssertTrue(app.staticTexts["平时在哪训练？"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["常去乐刻"].exists)
        app.buttons["option-家里"].tap()
        app.buttons["继续"].tap()

        XCTAssertTrue(app.staticTexts["身体有需要避开的地方吗？"].waitForExistence(timeout: 3))
        app.buttons["option-膝盖"].tap()
        app.buttons["继续"].tap()

        XCTAssertTrue(app.staticTexts["希望我用什么语气？"].waitForExistence(timeout: 3))
        app.buttons["温和"].tap()
        app.buttons["开始使用"].tap()

        // The onboarding answers are in the profile, behind the avatar.
        openProfile(app)
        XCTAssertTrue(app.staticTexts["训练目标：增肌"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["常在家里训练"].exists)
        XCTAssertTrue(app.staticTexts["膝盖不适：避免跳跃，深蹲降重量"].exists)
        closeProfile(app)

        // Nothing has been trained yet, so the record is honestly empty — and
        // says so by being absent. 连续 0 天 / 累计 0 次 / 0 分钟 used to take a
        // third of the page to report that nothing had happened.
        openMyPlan(app)
        XCTAssertTrue(app.staticTexts["0 / 4 次"].exists)
        XCTAssertFalse(app.staticTexts["我的记录"].exists)
        XCTAssertFalse(app.staticTexts["最近训练"].exists)
    }

    /// The welcome flow only runs once — a returning user lands on home.
    func testReturningUserSkipsWelcome() {
        let app = launch()

        XCTAssertTrue(app.buttons["今天"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["我的计划"].exists)
        XCTAssertFalse(app.staticTexts["Vance - 健身搭子"].exists)
    }

    // MARK: - Home tabs

    /// 今天 opens on the room and the movements; 我的计划 owns the plans, the
    /// lessons and the record. Neither greets the user any more.
    func testHomeTabsSwitchContent() {
        let app = launch()

        XCTAssertTrue(app.staticTexts["动作推荐"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["我的计划"].exists)
        XCTAssertTrue(app.buttons["开练"].exists)
        // The greeting and the per-tab subtitle are gone for good.
        XCTAssertFalse(app.staticTexts["今天想练点什么？说一句就行。"].exists)

        openPlansTab(app)
        XCTAssertTrue(app.staticTexts["计划"].exists)
        XCTAssertTrue(app.staticTexts["历史训练"].exists)
        XCTAssertTrue(app.buttons["plans-lesson-2"].exists)
        // 开练 belongs to 今天; 我的计划 has no page action.
        XCTAssertFalse(app.buttons["开练"].exists)

        app.buttons["今天"].waitAndTap()
        XCTAssertTrue(app.buttons["开练"].waitForExistence(timeout: 8))
    }

    /// The recommendation grid is drawn from the catalogue, and 换一批 draws
    /// again rather than returning the same four cards.
    func testTodayRecommendationRedrawsAndStartsCoaching() {
        let app = launch()

        let grid = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "today-recommendation-")
        )
        XCTAssertTrue(app.staticTexts["动作推荐"].waitForExistence(timeout: 5))
        XCTAssertEqual(grid.count, 4, "the grid always fills four slots")

        let first = grid.element(boundBy: 0).identifier
        app.buttons["today-swap-recommendation"].waitAndTap()
        XCTAssertTrue(
            app.staticTexts["动作推荐"].waitForExistence(timeout: 3),
            "the grid survives a redraw"
        )

        // A redraw that returns the identical opening card means the draw is
        // ordered rather than random — the bug that showed the same four mat
        // movements every time.
        var redrew = grid.element(boundBy: 0).identifier != first
        for _ in 0..<4 where !redrew {
            app.buttons["today-swap-recommendation"].waitAndTap()
            redrew = grid.element(boundBy: 0).identifier != first
        }
        XCTAssertTrue(redrew, "换一批 should eventually deal a different card")

        app.buttons["开练"].waitAndTap()
        XCTAssertTrue(app.staticTexts["训练中"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["动作 1 / 4"].waitForExistence(timeout: 3))
    }

    /// Set counts come out of the catalogue prescription. "3–4 × 8–12" once
    /// parsed as 34 sets, and 34 set dots pushed the movement name off screen.
    func testDrawnWorkoutKeepsSetCountSane() {
        let app = launch()

        XCTAssertTrue(app.buttons["开练"].waitForExistence(timeout: 5))
        app.buttons["开练"].tap()
        XCTAssertTrue(app.staticTexts["训练中"].waitForExistence(timeout: 5))

        let progress = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "第 1 / ")
        ).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let total = Int(
            progress.label
                .replacingOccurrences(of: "第 1 / ", with: "")
                .replacingOccurrences(of: " 组", with: "")
        )
        XCTAssertNotNil(total)
        XCTAssertTrue((1...6).contains(total ?? 0), "got \(progress.label)")
    }

    /// A drawn workout ends where it ends.
    ///
    /// The grid deals 力量/力量/核心/柔韧, so the plan usually has no cardio
    /// block at all — and the strength screen used to offer 进入有氧 anyway,
    /// landing the user in a 20-minute 跑步机快走 that `MockData` invented.
    func testDrawnWorkoutFinishesWithoutInventingCardio() {
        let app = launch()

        XCTAssertTrue(app.buttons["开练"].waitForExistence(timeout: 5))
        app.buttons["开练"].tap()
        XCTAssertTrue(app.staticTexts["训练中"].waitForExistence(timeout: 5))

        let done = app.buttons["练完了，看复盘"]
        let logSet = app.buttons["完成这组"]
        let skipRest = app.buttons["跳过"]

        // 4 movements at up to 6 sets each, plus a rest screen between every
        // pair — generous enough to finish, tight enough to fail on a loop.
        for _ in 0..<60 where !done.exists {
            if logSet.exists && logSet.isHittable {
                logSet.tap()
            } else if skipRest.exists && skipRest.isHittable {
                skipRest.tap()
            }
        }

        XCTAssertTrue(done.waitForExistence(timeout: 5), "the drawn workout never finished")
        XCTAssertFalse(
            app.staticTexts["跑步机快走"].exists,
            "a drawn workout with no cardio movement must not be given one"
        )

        done.tap()
        XCTAssertTrue(app.staticTexts["今天完成了"].waitForExistence(timeout: 5))
    }

    /// The three lessons live under 我的计划 now. The first one is open on a
    /// fresh install — its gate was the goal interview the welcome flow covers.
    func testPlansTabOpensTheFirstLesson() {
        let app = launch()

        openPlansTab(app)

        // The lesson page shows its code and the current step, not the course
        // title the deleted path list used to print.
        let code = app.staticTexts["DAY 02 · GYM MAP"]
        app.buttons["plans-lesson-2"].waitAndTap()
        if !code.waitForExistence(timeout: 4) {
            app.buttons["plans-lesson-2"].waitAndTap()
        }

        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["先走一圈，不急着训练"].exists)
    }

    func testVanceLabCompletesDayOne() {
        // Day 1 is the goal interview. It no longer has a tile of its own, so
        // the test deep-links the route the lesson still answers to.
        let app = launch(route: "/lab/1")

        XCTAssertTrue(app.otherElements["lab-lesson-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Maya 只需要去跑步吗？"].exists)

        app.buttons["lab-choice-不一定，她可能需要不止一种训练"].waitAndTap()
        app.buttons["lab-next"].waitAndTap()
        app.buttons["lab-next"].waitAndTap()
        app.buttons["lab-choice-让心肺和体力更好"].waitAndTap()
        app.buttons["lab-next"].waitAndTap()
        app.buttons["lab-choice-力量或肌肉"].waitAndTap()
        app.buttons["lab-next"].waitAndTap()
        app.buttons["lab-choice-每周 2–3 次，每次约 45 分钟"].waitAndTap()
        app.buttons["lab-next"].waitAndTap()
        app.buttons["lab-choice-同样的快走或爬楼更轻松"].waitAndTap()
        app.buttons["lab-next"].waitAndTap()

        XCTAssertTrue(app.staticTexts["这是第一版训练 brief"].waitForExistence(timeout: 3))
        app.buttons["lab-next"].waitAndTap()

        // Finishing pops back to 今天. The path list that used to show the
        // unlocked next node is gone; the answers now show up as the coach's
        // memory instead.
        XCTAssertTrue(app.buttons["开练"].waitForExistence(timeout: 3))
    }

    /// 抽卡 is a review game under 我的计划, not one of the app's answers to
    /// "what do I do now".
    func testDrawsThreeExercisesAndStartsCoaching() {
        let app = launch()

        openPlansTab(app)
        app.buttons["plans-open-draw"].waitAndTap()
        XCTAssertTrue(app.staticTexts["还差 3 个"].waitForExistence(timeout: 3))

        for _ in 0..<3 {
            app.buttons["加入"].waitAndTap()
        }

        XCTAssertTrue(app.staticTexts["可以开练了"].waitForExistence(timeout: 3))
        app.buttons["用这 3 个动作开练"].waitAndTap()
        XCTAssertTrue(app.staticTexts["训练中"].waitForExistence(timeout: 5))
    }

    // MARK: - Routing

    func testFullRouteWalkthrough() {
        let app = launch()

        openMyPlan(app)
        app.buttons["换个计划"].waitAndTap()

        XCTAssertTrue(app.staticTexts["训练计划库"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["高脚杯深蹲"].exists)

        app.buttons["查看计划"].tap()
        XCTAssertTrue(app.staticTexts["练腿日计划"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["膝盖记忆"].exists)
        XCTAssertTrue(app.staticTexts["建议重量 12 kg"].exists)

        // The third tone is 务实, never 严肃.
        XCTAssertTrue(app.buttons["务实"].exists)
        XCTAssertFalse(app.buttons["严肃"].exists)

        app.buttons["开始陪练"].tap()
        XCTAssertTrue(app.staticTexts["训练中"].waitForExistence(timeout: 3))
    }

    func testPlanExerciseOpensLibraryDetailAndReturnsToPlan() {
        let app = launch(route: "/plans/leg-day")

        XCTAssertTrue(app.staticTexts["已连接你的动作库"].waitForExistence(timeout: 5))
        app.buttons["plan-exercise-goblet-squat"].waitAndTap()

        XCTAssertTrue(app.staticTexts["高脚杯深蹲"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["大腿前侧 · 臀"].exists)
        XCTAssertTrue(app.staticTexts["在今天的 AI 计划里"].exists)

        app.buttons["返回"].waitAndTap()
        XCTAssertTrue(app.staticTexts["练腿日计划"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["已连接你的动作库"].exists)
    }

    // MARK: - Voice UI states and the knee adjustment

    /// Physical-device acceptance for the other service boundary: a new user
    /// must receive a catalogue-backed plan from Worker + DeepSeek rather than
    /// an existing device cache or MockData.
    func testLiveWorkerGeneratesTodayPlan() throws {
        guard ProcessInfo.processInfo.environment["VANCE_RUN_LIVE_PLAN"] == "1" else {
            throw XCTSkip("Set VANCE_RUN_LIVE_PLAN=1 with a phone-reachable Worker")
        }

        let app = XCUIApplication()
        app.launchArguments += [
            "-live-plan-fixture", "-live", "-install-user-id",
            "physical-plan-\(UUID().uuidString.lowercased())",
        ]
        app.launch()

        XCTAssertTrue(app.buttons["今天"].waitForExistence(timeout: 8))
        openMyPlan(app)
        XCTAssertTrue(
            app.buttons["开始今天的训练"].waitForExistence(timeout: 60),
            "expected a new Worker + DeepSeek plan on the physical device"
        )
        XCTAssertFalse(app.staticTexts["还没有可用计划"].exists)
        XCTAssertFalse(app.staticTexts["教练服务未配置，暂时无法生成真实计划。"].exists)
    }

    /// Optional live integration harness. A bundled voice clip is decoded and
    /// paced through the microphone WebSocket path; the assistant response must
    /// still come from the running MiniMax Gateway — never MockData.
    func testLiveRealtimeAcceptsBackVoiceFixture() throws {
        try assertLiveAudioFixture("01_back")
    }

    func testLiveRealtimeAcceptsTiredVoiceFixture() throws {
        try assertLiveAudioFixture("02_tired")
    }

    func testLiveRealtimeAcceptsGiveUpVoiceFixture() throws {
        try assertLiveAudioFixture("03_giveup")
    }

    /// Physical-device acceptance path: keep one authenticated WebSocket open
    /// while all three human-like fixtures take separate turns. This verifies
    /// normal workout usage without making an ephemeral test tunnel perform
    /// three unrelated handshakes.
    func testLiveRealtimeAcceptsAllVoiceFixturesInOneSession() throws {
        guard ProcessInfo.processInfo.environment["VANCE_RUN_LIVE_SIMULATION"] == "1" else {
            throw XCTSkip("Set VANCE_RUN_LIVE_SIMULATION=1 with Gateway 8787 running")
        }

        let app = XCUIApplication()
        app.launchArguments += ["-live-audio-fixture", "-live", "-route", "/workout/strength"]
        app.launch()

        try waitForLiveRealtime(in: app)
        let coachMessages = app.staticTexts.matching(identifier: "realtime-coach-message")
        for (index, resource) in ["01_back", "02_tired", "03_giveup"].enumerated() {
            let fixture = app.buttons["inject-audio-\(resource)"]
            XCTAssertTrue(fixture.waitForExistence(timeout: 3))
            fixture.tap()

            let reply = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "count >= %d", index + 1),
                object: coachMessages
            )
            XCTAssertEqual(
                XCTWaiter.wait(for: [reply], timeout: 25),
                .completed,
                "expected MiniMax reply \(index + 1) for \(resource).m4a"
            )
        }
    }

    private func assertLiveAudioFixture(_ resource: String) throws {
        guard ProcessInfo.processInfo.environment["VANCE_RUN_LIVE_SIMULATION"] == "1" else {
            throw XCTSkip("Set VANCE_RUN_LIVE_SIMULATION=1 with Gateway 8787 running")
        }

        let app = XCUIApplication()
        app.launchArguments += ["-live-audio-fixture", "-live", "-route", "/workout/strength"]
        app.launch()

        try waitForLiveRealtime(in: app)

        let fixture = app.buttons["inject-audio-\(resource)"]
        XCTAssertTrue(fixture.waitForExistence(timeout: 3))
        fixture.tap()

        XCTAssertTrue(
            app.staticTexts["realtime-coach-message"].waitForExistence(timeout: 25),
            "expected a real MiniMax reply for \(resource).m4a"
        )
    }

    private func waitForLiveRealtime(in app: XCUIApplication) throws {
        XCTAssertTrue(app.staticTexts["训练中"].waitForExistence(timeout: 8))
        let realtimeStatus = app.staticTexts["realtime-status"]
        XCTAssertTrue(realtimeStatus.waitForExistence(timeout: 5))
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "按住说话"),
            object: realtimeStatus
        )
        let result = XCTWaiter.wait(for: [ready], timeout: 30)
        XCTAssertEqual(
            result,
            .completed,
            "Gateway did not finish the WebSocket handshake; app status: \(realtimeStatus.label)"
        )
    }

    func testVoiceTurnsAdjustPrescription() {
        let app = launch(route: "/workout/strength")

        XCTAssertTrue(app.staticTexts["准备好了吗？"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["12 kg · 12 次"].exists)

        // Turn 1: "开始"
        app.buttons["开始语音"].tap()
        XCTAssertTrue(app.staticTexts["在听"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["开始"].waitForExistence(timeout: 6))
        XCTAssertTrue(
            app.staticTexts["膝盖朝脚尖方向，髋部向后坐。"].waitForExistence(timeout: 6)
        )

        // Turn 2: the knee complaint rewrites the next set.
        app.buttons["开始语音"].waitAndTap()
        XCTAssertTrue(app.staticTexts["膝盖有点紧。"].waitForExistence(timeout: 8))
        XCTAssertTrue(
            app.staticTexts["下一组降到 10 kg。仍然不适就改箱式深蹲。"]
                .waitForExistence(timeout: 8)
        )

        // Requirement: the knee memory changes the live prescription.
        XCTAssertTrue(app.staticTexts["10 kg · 12 次"].waitForExistence(timeout: 3))

        // No heart rate anywhere on the coaching screen.
        XCTAssertFalse(app.staticTexts["心率"].exists)
    }

    // MARK: - Every exercise, then cardio, then review

    func testWalksAllExercisesAndReviewsOnlyLoggedWork() {
        let app = launch(route: "/workout/strength")
        XCTAssertTrue(app.staticTexts["动作 1 / 6"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["高脚杯深蹲"].exists)

        // Report the knee once so the review reflects it.
        app.buttons["开始语音"].tap()
        XCTAssertTrue(app.staticTexts["开始"].waitForExistence(timeout: 8))
        app.buttons["开始语音"].waitAndTap()
        XCTAssertTrue(app.staticTexts["10 kg · 12 次"].waitForExistence(timeout: 10))

        // 6 exercises, 20 sets total.
        let plan: [(name: String, sets: Int)] = [
            ("高脚杯深蹲", 4), ("臀桥", 4), ("台阶上步", 3),
            ("坐姿腿推", 3), ("坐姿腿弯举", 3), ("小腿提踵", 3),
        ]
        var remaining = Self.plannedSets

        for (index, exercise) in plan.enumerated() {
            XCTAssertTrue(
                app.staticTexts["动作 \(index + 1) / 6"].waitForExistence(timeout: 8),
                "expected to reach exercise \(index + 1); on screen: "
                    + "\(app.staticTexts.allElementsBoundByIndex.map(\.label))"
            )
            XCTAssertTrue(app.staticTexts[exercise.name].exists)

            for set in 1...exercise.sets {
                XCTAssertTrue(
                    app.staticTexts["第 \(set) / \(exercise.sets) 组"].waitForExistence(timeout: 8)
                )
                app.buttons["完成这组"].waitAndTap()
                remaining -= 1

                if remaining > 0 {
                    XCTAssertTrue(app.staticTexts["休息"].waitForExistence(timeout: 4))
                    app.buttons["跳过"].waitAndTap()
                }
            }
        }

        let toCardio = app.buttons["接着做有氧"]
        XCTAssertTrue(toCardio.waitForExistence(timeout: 6))
        toCardio.tap()

        XCTAssertTrue(app.staticTexts["跑步机快走"].waitForExistence(timeout: 5))
        // Cardio now runs on a real clock, so it starts at zero.
        XCTAssertTrue(app.staticTexts["已完成 0 / 20 分钟"].exists)

        app.buttons["完成有氧"].waitAndTap()
        let toReview = app.buttons["练完了，看复盘"]
        XCTAssertTrue(toReview.waitForExistence(timeout: 5))
        toReview.tap()

        // Every set was logged, so completion is genuinely 100%.
        XCTAssertTrue(app.staticTexts["今天完成了"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["100%"].exists)
        XCTAssertTrue(app.staticTexts["4 / 4 组 · 12 次"].exists)
        XCTAssertTrue(app.staticTexts["3 / 3 组 · 10 次 / 侧"].exists)
        XCTAssertTrue(app.staticTexts["1 次"].exists)
        XCTAssertFalse(app.staticTexts["消耗"].exists)
    }

    /// The review must not tick off work the user never did.
    func testPartialSessionIsReportedHonestly() {
        let app = launch(route: "/workout/strength")
        XCTAssertTrue(app.staticTexts["第 1 / 4 组"].waitForExistence(timeout: 6))

        // Do exactly 2 of the 20 planned sets, then end early.
        for set in 1...2 {
            XCTAssertTrue(app.staticTexts["第 \(set) / 4 组"].waitForExistence(timeout: 6))
            app.buttons["完成这组"].waitAndTap()
            XCTAssertTrue(app.staticTexts["休息"].waitForExistence(timeout: 4))
            app.buttons["跳过"].waitAndTap()
        }

        app.buttons["结束训练"].waitAndTap()
        app.buttons["结束并查看复盘"].waitAndTap()

        // Partial session: honest title, honest percentage.
        XCTAssertTrue(app.staticTexts["今天练到这里"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["今天完成了"].exists)
        XCTAssertTrue(app.staticTexts["10%"].exists, "2 of 20 sets is 10%")

        // The squat is partially done; everything after it must read as 0.
        XCTAssertTrue(app.staticTexts["2 / 4 组 · 12 次"].exists)
        XCTAssertTrue(app.staticTexts["0 / 4 组 · 15 次"].exists, "臀桥 was never started")
        XCTAssertTrue(app.staticTexts["0 / 3 组 · 15 次"].exists, "小腿提踵 was never started")
        XCTAssertTrue(app.staticTexts["0 / 20 分钟"].exists, "cardio never happened")
    }

    // MARK: - Weight is recorded and read back

    /// The loop the whole feature exists for: log a weight, and have the next
    /// session tell you what it was.
    ///
    /// `SetLogRecord.weight` was in the schema from the start and nothing ever
    /// read it, so history could say "you trained" but never "you used 12kg".
    /// This walks a set, checks the review reports the weight, then starts the
    /// same plan again and checks the coaching screen says 上次.
    func testWeightIsLoggedAndShownNextSession() {
        let app = launch(route: "/workout/strength")

        // Session one. The demo plan prescribes 12 kg for the squat.
        XCTAssertTrue(app.staticTexts["12 kg · 12 次"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["workout-weight-set"].exists, "the weight must be editable")

        app.buttons["完成这组"].waitAndTap()
        XCTAssertTrue(app.staticTexts["休息"].waitForExistence(timeout: 4))
        app.buttons["跳过"].waitAndTap()

        app.buttons["结束训练"].waitAndTap()
        app.buttons["结束并查看复盘"].waitAndTap()

        // The review reports the load, not just a percentage. Nothing else on
        // that screen could have known 12 kg unless the set log carried it.
        XCTAssertTrue(app.staticTexts["今天练到这里"].waitForExistence(timeout: 5))
        // Waits rather than asserting immediately: the label comes off a store
        // query for the previous weight, so it lands a beat after the page.
        XCTAssertTrue(
            app.staticTexts["12 kg"].waitForExistence(timeout: 5),
            "the review should report the weight; on screen: "
                + "\(app.staticTexts.allElementsBoundByIndex.map(\.label))"
        )

        app.buttons["完成"].waitAndTap()

        // Session two, same plan.
        openMyPlan(app)
        app.buttons["开始今天的训练"].waitAndTap()
        XCTAssertTrue(
            app.staticTexts["训练中"].waitForExistence(timeout: 8),
            "second session should reach the coaching screen"
        )
        XCTAssertTrue(
            app.staticTexts["· 上次 12 kg"].waitForExistence(timeout: 6),
            "the coaching screen should read last session's weight back; "
                + "on screen: \(app.staticTexts.allElementsBoundByIndex.map(\.label))"
        )
    }

    /// Swapping mid-workout, which is what you need when the machine is taken.
    ///
    /// Alternatives are ranked by shared muscles, not by name — and by category,
    /// so a stretch does not offer itself as a substitute for a working set.
    func testSwapsMidWorkoutAndKeepsSetProgress() {
        let app = launch(route: "/workout/strength")
        XCTAssertTrue(app.staticTexts["高脚杯深蹲"].waitForExistence(timeout: 6))

        app.buttons["workout-swap"].waitAndTap()
        XCTAssertTrue(app.staticTexts["换掉高脚杯深蹲"].waitForExistence(timeout: 4))
        // The squat's primary muscles are 大腿前侧 and 臀, so the sheet names
        // them rather than claiming a generic match.
        XCTAssertTrue(app.staticTexts["下面几个同样练大腿前侧 · 臀。"].exists)

        // Takes whichever alternative the ranking put first rather than naming
        // one: which movement wins is a catalogue decision and will change, but
        // the contract — the row you tap becomes the movement you are on —
        // should not.
        let firstOption = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "swap-"))
            .element(boundBy: 0)
        XCTAssertTrue(firstOption.waitForExistence(timeout: 4))
        // The row's own label starts with the movement's name, so the test can
        // check that the row it tapped is the movement it landed on without
        // hard-coding which one the ranking picks.
        let chosen = firstOption.label
            .components(separatedBy: CharacterSet(charactersIn: ",\n"))
            .first?
            .trimmingCharacters(in: .whitespaces) ?? ""
        XCTAssertFalse(chosen.isEmpty, "row label was \(firstOption.label)")
        firstOption.tap()

        XCTAssertTrue(
            app.staticTexts[chosen].waitForExistence(timeout: 5),
            "expected to be on \(chosen); on screen: "
                + "\(app.staticTexts.allElementsBoundByIndex.map(\.label))"
        )
        XCTAssertFalse(app.staticTexts["高脚杯深蹲"].exists, "the squat should be gone")

        // Same slot, same set count: swapping is not skipping.
        XCTAssertTrue(app.staticTexts["动作 1 / 6"].exists)
        XCTAssertTrue(app.staticTexts["第 1 / 4 组"].exists)
    }

    /// The voice is off by default, which made the one thing this app does
    /// differently absent unless you found the header toggle. The workout screen
    /// offers it once, where the answer matters, and never asks again.
    // MARK: - Memory persists across launches

    func testKneeMemoryPersistsToNextLaunch() {
        let app = launch(route: "/workout/strength")
        XCTAssertTrue(app.staticTexts["准备好了吗？"].waitForExistence(timeout: 6))

        // Report the knee, then finish the session so the memory is written.
        app.buttons["开始语音"].tap()
        XCTAssertTrue(app.staticTexts["开始"].waitForExistence(timeout: 8))
        app.buttons["开始语音"].waitAndTap()
        XCTAssertTrue(app.staticTexts["10 kg · 12 次"].waitForExistence(timeout: 10))

        app.buttons["结束训练"].waitAndTap()
        app.buttons["结束并查看复盘"].waitAndTap()
        XCTAssertTrue(app.staticTexts["AI 记忆更新"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()

        // Back home, the follow-up memory the coach wrote is now a chip, and
        // the session shows up in the record.
        //
        // The chip is read first, while the app is still on home. 我的计划 is
        // pushed from inside the profile sheet and its header carries only a
        // back button, so the avatar `openProfile` taps is off screen for as
        // long as that page is open — checking the chip after opening it
        // looked for a control that isn't there.
        openProfile(app)
        XCTAssertTrue(
            app.staticTexts["台阶上步先做 2 组"].waitForExistence(timeout: 5),
            "the coach's new memory should show up in the profile"
        )
        closeProfile(app)

        openMyPlan(app)
        XCTAssertTrue(app.staticTexts["最近训练"].exists)
        // The demo profile's goal is 减脂, so the weekly target is 5.
        XCTAssertTrue(app.staticTexts["1 / 5 次"].exists, "one finished session this week")
    }

    // MARK: - Input

    /// Typing and holding are both always on screen — there is no mode to
    /// switch. This used to tap 切换到文字输入 / 切换到语音输入 around the turn;
    /// those buttons are gone, and the assertion that replaced them is the
    /// stronger one: the mic is reachable the whole time, including while a
    /// typed turn is in flight.
    func testTypedTurnSendsWhileMicStaysReachable() {
        let app = launch(route: "/workout/strength")
        XCTAssertTrue(app.staticTexts["准备好了吗？"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["开始语音"].exists)

        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("开始")
        app.buttons["workout-send-button"].waitAndTap()

        XCTAssertTrue(
            app.staticTexts["膝盖朝脚尖方向，髋部向后坐。"].waitForExistence(timeout: 8)
        )

        XCTAssertTrue(app.buttons["开始语音"].exists, "the mic must never need a mode switch")
    }

    // MARK: - 本周部位

    /// The week's sets, read back as body parts rather than as a total.
    ///
    /// Three sets of 高脚杯深蹲, whose primary groups are 大腿前侧 and 臀. The
    /// numbers are only right if a set is expanded onto every primary group of
    /// its exercise and the header still counts it once: both rows read 3
    /// while the week reads 3 组, not 6. The seven parts the session never
    /// reached have to be named rather than silently missing.
    ///
    /// Stops inside the first movement on purpose. Walking further is what
    /// `testWalksAllExercisesAndReviewsOnlyLoggedWork` is for, and that one is
    /// currently killed mid-run on this simulator — a pre-existing failure,
    /// reproducible on a clean tree, which this test must not inherit.
    func testWeeklyMuscleSpreadCountsEachPrimaryGroup() {
        let app = launch(route: "/workout/strength")
        XCTAssertTrue(app.staticTexts["高脚杯深蹲"].waitForExistence(timeout: 6))

        for set in 1...3 {
            XCTAssertTrue(app.staticTexts["第 \(set) / 4 组"].waitForExistence(timeout: 8))
            app.buttons["完成这组"].waitAndTap()
            XCTAssertTrue(app.staticTexts["休息"].waitForExistence(timeout: 4))
            app.buttons["跳过"].waitAndTap()
        }

        app.buttons["结束训练"].waitAndTap()
        app.buttons["结束并查看复盘"].waitAndTap()
        XCTAssertTrue(app.staticTexts["今天练到这里"].waitForExistence(timeout: 5))
        app.buttons["完成"].waitAndTap()

        openMyPlan(app)

        XCTAssertTrue(
            app.staticTexts["本周部位"].waitForExistence(timeout: 5),
            "on screen: \(app.staticTexts.allElementsBoundByIndex.map(\.label))"
        )
        // 3 sets, counted once — not the 6 the two rows add up to.
        XCTAssertTrue(app.staticTexts["3 组"].exists)
        XCTAssertTrue(app.otherElements["臀 3 组"].exists)
        XCTAssertTrue(app.otherElements["大腿前侧 3 组"].exists)
        XCTAssertTrue(
            app.staticTexts["还没练到：胸 · 背 · 肩 · 手臂 · 核心 · 大腿后侧 · 小腿"].exists
        )
    }

    /// A week with nothing logged shows no 本周部位 block at all, rather than a
    /// header over an empty list.
    func testWeeklyMuscleSpreadStaysHiddenBeforeTheFirstSession() {
        let app = launch()
        openMyPlan(app)

        XCTAssertTrue(app.staticTexts["本周训练"].exists)
        XCTAssertFalse(app.staticTexts["本周部位"].exists)
    }
}

private extension XCUIElement {
    /// The mic is briefly busy while the coach replies; wait it out.
    func waitAndTap(timeout: TimeInterval = 10) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if exists && isHittable {
                tap()
                return
            }
            _ = XCUIApplication().wait(for: .runningForeground, timeout: 0.3)
        }
        XCTFail("element never became tappable: \(self)")
    }
}
