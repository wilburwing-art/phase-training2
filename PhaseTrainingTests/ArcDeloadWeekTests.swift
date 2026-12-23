// ArcDeloadWeekTests.swift: the arc deload as a stored, labelled, declinable
// week fact (WeekOverrides.arcDeload).
//
// Store-level: a PlanStore with its own UserDefaults suite and an isolated
// SessionStore, seeded with three past build weeks so the real
// planArcSignal returns .deload. Every test here goes through the real
// signal; none writes `applied` directly.

import XCTest
@testable import PhaseTraining

final class ArcDeloadWeekTests: XCTestCase {

    // MARK: - Fixtures

    private var cal: Calendar { Calendar.current.mondayFirst }

    /// Monday 2026-05-11 00:00 local.
    private func monday(_ weekOffset: Int = 0) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11
        return cal.date(byAdding: .weekOfYear, value: weekOffset, to: cal.date(from: c)!)!
    }

    private func freshDefaults(_ tag: String = #function) -> UserDefaults {
        let suite = "ArcDeloadWeekTests.\(tag).\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    private func memory(liftDays: Int = 4, sport: String = "climbing") -> TrainingMemory {
        var m = TrainingMemory()
        m.primarySport = Sport.resolve(slug: sport)
        m.seasonsBySport = [m.primarySport!: .offSeason]
        m.equipment = [.fullGym]
        m.liftDaysPerWeek = liftDays
        m.sessionMinutes = 60
        return m
    }

    private func makeSession(start: Date) -> SavedSession {
        SavedSession(
            templateId: "t", name: "Push day", category: "lift",
            startTime: start, exercises: [], feel: nil, note: nil,
            endTime: start.addingTimeInterval(3_600), duration: 3_600)
    }

    /// A past week's snapshot with 4 planned lift days and 4 logged sessions.
    private func buildWeek(_ weekStart: Date) -> (WeekPlanSnapshot, [SavedSession]) {
        let days = (0..<7).map { i -> DayPlan in
            DayPlan(date: cal.date(byAdding: .day, value: i, to: weekStart)!,
                    kind: i < 4 ? .lift : .rest,
                    title: i < 4 ? "Push day" : "Rest",
                    routineId: nil, generatedWorkout: nil)
        }
        let sessions = (0..<4).map { i in
            makeSession(start: cal.date(byAdding: .day, value: i, to: weekStart)!
                .addingTimeInterval(18 * 3_600))
        }
        let snap = WeekPlanSnapshot(
            weekStart: weekStart,
            plan: WeekPlan(days: days, generatedAt: weekStart, inputsHash: "arc"),
            actualSessionIDs: sessions.map(\.id),
            capturedAt: weekStart.addingTimeInterval(7 * 86_400))
        return (snap, sessions)
    }

    /// A store whose history is three build weeks before `monday(0)`, plus
    /// logged sessions for the weeks in `alsoLoggedWeeks` so a plan generated
    /// for them snapshots as a build week too.
    private func makeStore(pastWeeks: [Int] = [-3, -2, -1], alsoLoggedWeeks: [Int] = [],
                           tag: String = #function) -> PlanStore {
        let defaults = freshDefaults(tag)
        let store = PlanStore(defaults: defaults, today: monday(0))
        let sessionStore = SessionStore(defaults: freshDefaults("session-\(tag)"),
                                        userDB: UserDatabase(path: ":memory:"))
        var snaps: [WeekPlanSnapshot] = []
        var sessions: [SavedSession] = []
        for w in pastWeeks {
            let (snap, ss) = buildWeek(monday(w))
            snaps.append(snap)
            sessions += ss
        }
        for w in alsoLoggedWeeks {
            sessions += buildWeek(monday(w)).1
        }
        sessionStore.savedSessions = sessions
        store.sessionStore = sessionStore
        store.pastPlans = snaps
        return store
    }

    private func onboarded(_ m: TrainingMemory) -> TrainingMemory {
        var m = m
        m.onboardedAt = monday(0)
        return m
    }

    private func liftSets(_ plan: WeekPlan) -> Int {
        plan.days.filter { $0.kind == .lift }
            .compactMap(\.generatedWorkout)
            .flatMap(\.exercises)
            .reduce(0) { $0 + $1.sets }
    }

    private func markerDate(_ store: PlanStore) -> Date? {
        (store.defaults.object(forKey: PlanStore.lastDeloadWeekKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
    }

    private func hasRecoveryRestDay(_ plan: WeekPlan) -> Bool {
        plan.days.contains { $0.kind == .rest && $0.title == "Recovery" }
    }

    // MARK: - Tests

    func test_arcFires_marksWeekAppliedAndShowsDeload() throws {
        let store = makeStore()
        let m = memory()
        let plan = store.generate(from: m, today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .applied)
        XCTAssertTrue(store.isArcDeloadWeek)
        XCTAssertTrue(hasRecoveryRestDay(plan), "4 lift days: the arc demotes one to Recovery")
        let marker = try XCTUnwrap(markerDate(store))
        XCTAssertTrue(cal.isDate(marker, inSameDayAs: monday(0)))

        let eyebrow = TodayScreen.eyebrow(
            seasonLabel: m.seasonForPlanner.compactLabel,
            sportShortName: m.primarySport?.shortName,
            showsDeload: store.overrides.weekTone == .recovery || store.isArcDeloadWeek)
        XCTAssertTrue(eyebrow.hasSuffix("DELOAD"), eyebrow)
    }

    func test_deloadSurvivesSecondGenerateInSameWeek() {
        let m = memory()
        let store = makeStore()
        let first = store.generate(from: m, today: monday(0))
        let second = store.generate(from: m, today: monday(0))

        let declinedStore = makeStore()
        declinedStore.overrides.arcDeload = .declined
        let normal = declinedStore.generate(from: m, today: monday(0))

        XCTAssertEqual(liftSets(second), liftSets(first))
        XCTAssertLessThan(liftSets(second), liftSets(normal))
        XCTAssertTrue(store.isArcDeloadWeek)
    }

    func test_twoLiftDays_cooldownStarts() throws {
        let m = memory(liftDays: 2)
        let store = makeStore(alsoLoggedWeeks: [0])
        _ = store.generate(from: m, today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .applied)
        let marker = try XCTUnwrap(markerDate(store))
        XCTAssertTrue(cal.isDate(marker, inSameDayAs: monday(0)))

        XCTAssertEqual(store.planArcSignal(today: monday(1)), .none)
        store.refreshForCurrentWeek(memory: onboarded(m), today: monday(1))
        XCTAssertNil(store.overrides.arcDeload)
        XCTAssertFalse(store.isArcDeloadWeek)
    }

    func test_decline_regeneratesWithoutDeload() {
        let m = memory()
        let store = makeStore()
        let deload = store.generate(from: m, today: monday(0))
        store.declineArcDeload(memory: m, today: monday(0))
        let declined = store.plan!

        XCTAssertEqual(store.overrides.arcDeload, .declined)
        XCTAssertFalse(store.isArcDeloadWeek)
        XCTAssertTrue(hasRecoveryRestDay(deload))
        XCTAssertFalse(hasRecoveryRestDay(declined))
        XCTAssertGreaterThan(liftSets(declined), liftSets(deload))
    }

    func test_decline_survivesLaterRegens() {
        let m = memory()
        let store = makeStore()
        _ = store.generate(from: m, today: monday(0))
        store.declineArcDeload(memory: m, today: monday(0))
        store.updateOverrides(memory: m, today: monday(0)) { $0.weekTone = .busy }
        store.updateOverrides(memory: m, today: monday(0)) { $0.weekTone = nil }
        let plan = store.generate(from: m, today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .declined)
        XCTAssertFalse(store.isArcDeloadWeek)
        XCTAssertFalse(hasRecoveryRestDay(plan))
    }

    func test_decline_doesNotStartCooldown() {
        let m = memory()
        let store = makeStore(alsoLoggedWeeks: [0])
        _ = store.generate(from: m, today: monday(0))
        store.declineArcDeload(memory: m, today: monday(0))

        XCTAssertNil(store.defaults.object(forKey: PlanStore.lastDeloadWeekKey))
        XCTAssertEqual(store.planArcSignal(today: monday(1)), .deload)
    }

    func test_recoveryTone_doesNotStackAndStartsCooldown() throws {
        let m = memory()
        let store = makeStore()
        store.overrides.weekTone = .recovery
        let plan = store.generate(from: m, today: monday(0))

        let reference = makeStore()
        reference.overrides.weekTone = .recovery
        reference.overrides.arcDeload = .declined
        let recoveryOnly = reference.generate(from: m, today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .applied)
        XCTAssertEqual(liftSets(plan), liftSets(recoveryOnly))
        XCTAssertFalse(store.isArcDeloadWeek)
        let marker = try XCTUnwrap(markerDate(store))
        XCTAssertTrue(cal.isDate(marker, inSameDayAs: monday(0)))
    }

    func test_buildTone_suspendsArc_andTypicalBringsItBack() throws {
        let m = memory()
        let store = makeStore()
        _ = store.generate(from: m, today: monday(0))
        XCTAssertNotNil(markerDate(store))

        store.updateOverrides(memory: m, today: monday(0)) { $0.weekTone = .build }
        XCTAssertFalse(store.isArcDeloadWeek)
        XCTAssertFalse(hasRecoveryRestDay(store.plan!))
        XCTAssertNil(markerDate(store))

        store.updateOverrides(memory: m, today: monday(0)) { $0.weekTone = nil }
        XCTAssertTrue(store.isArcDeloadWeek)
        XCTAssertTrue(hasRecoveryRestDay(store.plan!))
        let marker = try XCTUnwrap(markerDate(store))
        XCTAssertTrue(cal.isDate(marker, inSameDayAs: monday(0)))
    }

    func test_rollover_doesNotCarryAppliedIntoNextWeek() {
        let m = onboarded(memory())
        let store = makeStore(alsoLoggedWeeks: [0])
        _ = store.generate(from: m, today: monday(0))
        XCTAssertEqual(store.overrides.arcDeload, .applied)

        store.refreshForCurrentWeek(memory: m, today: monday(1))

        XCTAssertTrue(cal.isDate(store.overrides.weekStart, inSameDayAs: monday(1)))
        XCTAssertNil(store.overrides.arcDeload)
        XCTAssertFalse(store.isArcDeloadWeek)
        let first = store.plan!.days.first!.date
        XCTAssertTrue(cal.isDate(first.startOfTrainingWeek(), inSameDayAs: monday(1)))
    }

    func test_rollover_doesNotCarryDeclinedIntoNextWeek() {
        let m = onboarded(memory())
        let store = makeStore(alsoLoggedWeeks: [0])
        _ = store.generate(from: m, today: monday(0))
        store.declineArcDeload(memory: m, today: monday(0))
        XCTAssertEqual(store.overrides.arcDeload, .declined)

        store.refreshForCurrentWeek(memory: m, today: monday(1))

        XCTAssertTrue(cal.isDate(store.overrides.weekStart, inSameDayAs: monday(1)))
        XCTAssertEqual(store.overrides.arcDeload, .applied)
        XCTAssertTrue(store.isArcDeloadWeek)
    }

    func test_rollover_dropsLastWeeksTone() {
        let m = onboarded(memory())
        let store = makeStore(alsoLoggedWeeks: [0])
        store.updateOverrides(memory: m, today: monday(0)) { $0.weekTone = .build }
        XCTAssertEqual(store.overrides.weekTone, .build)

        store.refreshForCurrentWeek(memory: m, today: monday(1))

        XCTAssertNil(store.overrides.weekTone)
    }

    func test_eyebrow_deloadForRecoveryToneAndForArc() {
        func eyebrow(tone: WeekTone?, arc: Bool) -> String {
            TodayScreen.eyebrow(seasonLabel: "Pre-season", sportShortName: "Skiing",
                                showsDeload: tone == .recovery || arc)
        }
        XCTAssertEqual(eyebrow(tone: nil, arc: false), "SKIING · PRE-SEASON")
        XCTAssertEqual(eyebrow(tone: .recovery, arc: false), "SKIING · PRE-SEASON · DELOAD")
        XCTAssertEqual(eyebrow(tone: nil, arc: true), "SKIING · PRE-SEASON · DELOAD")
    }

    // MARK: - One deload clock (program quality 1.4)

    /// Season-engine lift sessions: generated rows carry `ss-` ids.
    private func engineDays(_ plan: WeekPlan) -> [DayPlan] {
        plan.days.filter { d in
            guard d.kind == .lift, let g = d.generatedWorkout, !g.exercises.isEmpty else { return false }
            return g.exercises.allSatisfy { $0.id.hasPrefix("ss-") }
        }
    }

    func test_arcPosition_buildWeeksCountTheStreak() {
        let one = makeStore(pastWeeks: [-1])
        XCTAssertEqual(one.arcPosition(today: monday(0)), .build(week: 2, deloadNext: false))

        let two = makeStore(pastWeeks: [-2, -1])
        XCTAssertEqual(two.arcPosition(today: monday(0)), .build(week: 3, deloadNext: true),
                       "two kept build weeks: this is week 3 and the arc deloads next week")

        let three = makeStore()
        _ = three.generate(from: memory(), today: monday(0))
        XCTAssertEqual(three.arcPosition(today: monday(0)), .deload)
    }

    func test_arcPosition_nilWithoutSessionStore() {
        let store = PlanStore(defaults: freshDefaults(), today: monday(0))
        XCTAssertNil(store.arcPosition(today: monday(0)))
    }

    /// A kept deload week counts as a build week in the history; the build
    /// still restarts at week 1 after it.
    func test_arcPosition_restartsTheBuildAfterADeload() {
        let m = memory(liftDays: 2)
        let store = makeStore(alsoLoggedWeeks: [0])
        _ = store.generate(from: m, today: monday(0))
        XCTAssertEqual(store.arcPosition(today: monday(0)), .deload)

        store.refreshForCurrentWeek(memory: onboarded(m), today: monday(1))
        XCTAssertEqual(store.arcPosition(today: monday(1)), .build(week: 1, deloadNext: false))
    }

    /// The context every generate path builds carries the week's arc answer.
    func test_generatorContext_carriesTheArcPosition() {
        let store = makeStore()
        let m = memory()
        _ = store.generate(from: m, today: monday(0))
        XCTAssertEqual(store.makeGeneratorContext(memory: m, today: monday(0)).arcPosition, .deload)
        store.declineArcDeload(memory: m, today: monday(0))
        XCTAssertNotEqual(store.makeGeneratorContext(memory: m, today: monday(0)).arcPosition, .deload)
    }

    // MARK: - Check-in preview reads next week's arc (program quality 1.8)

    private func previewOverrides(tone: WeekTone? = nil) -> WeekOverrides {
        var o = WeekOverrides(weekStart: monday(1))
        o.weekTone = tone
        return o
    }

    /// In an arc deload week, next week is build week 1: the preview's lift
    /// days are uncut and match a week with no arc history.
    func test_checkInPreview_fromADeloadWeek_isUncut() {
        let m = memory(liftDays: 2, sport: "alpine-skiing")
        let store = makeStore(tag: "preview-from-deload")
        _ = store.generate(from: m, today: monday(0))
        XCTAssertEqual(store.arcPosition(today: monday(0)), .deload)

        let next = store.makeNextWeekGeneratorContext(memory: m, nextTone: nil, today: monday(0))
        XCTAssertEqual(next.context.arcPosition, .build(week: 1, deloadNext: false))
        XCTAssertFalse(next.deloadWeek)

        let preview = WeeklyCheckInFlow.makePreviewPlan(memory: m, overrides: previewOverrides(),
                                                        planStore: store, sportLogs: [], now: monday(0))
        let liftDays = preview.days.filter { $0.kind == .lift && $0.generatedWorkout != nil }
        XCTAssertFalse(liftDays.isEmpty, "no lift day in the preview")
        XCTAssertFalse(engineDays(preview).isEmpty, "no engine lift day in the ski preview")
        for d in liftDays {
            XCTAssertNil(d.generatedWorkout?.deloadScaled, "'\(d.title)' is cut in next week's preview")
        }

        let fresh = makeStore(pastWeeks: [], tag: "preview-fresh")
        let full = WeeklyCheckInFlow.makePreviewPlan(memory: m, overrides: previewOverrides(),
                                                     planStore: fresh, sportLogs: [], now: monday(0))
        XCTAssertGreaterThan(liftSets(preview), 0)
        XCTAssertGreaterThanOrEqual(liftSets(preview), liftSets(full),
                                    "next week's preview carries full sets")
    }

    /// In the build week before a projected deload, the preview context says
    /// deload and the planner lightens the preview.
    func test_checkInPreview_beforeAProjectedDeload_isTheDeload() {
        let m = memory(liftDays: 2, sport: "alpine-skiing")
        let store = makeStore(pastWeeks: [-2, -1], alsoLoggedWeeks: [0], tag: "preview-before-deload")
        _ = store.generate(from: m, today: monday(0))
        XCTAssertEqual(store.arcPosition(today: monday(0)), .build(week: 3, deloadNext: true))

        let next = store.makeNextWeekGeneratorContext(memory: m, nextTone: nil, today: monday(0))
        XCTAssertEqual(next.context.arcPosition, .deload)
        XCTAssertTrue(next.deloadWeek)

        let preview = WeeklyCheckInFlow.makePreviewPlan(memory: m, overrides: previewOverrides(),
                                                        planStore: store, sportLogs: [], now: monday(0))
        let liftDays = preview.days.filter { $0.kind == .lift && $0.generatedWorkout != nil }
        XCTAssertFalse(liftDays.isEmpty, "no lift day in the preview")
        for d in liftDays {
            XCTAssertEqual(d.generatedWorkout?.deloadScaled, true, "'\(d.title)' is not cut in the deload preview")
        }

        // A Recovery tone on next week is the deload itself: no arc stacking.
        let recovery = store.makeNextWeekGeneratorContext(memory: m, nextTone: .recovery, today: monday(0))
        XCTAssertFalse(recovery.deloadWeek)
        XCTAssertEqual(recovery.context.arcPosition, .build(week: 4, deloadNext: false))
    }

    /// Program quality 1.12: an opted-in lifter in the week before a projected
    /// deload previews the test week, and the main-lift days serve the test
    /// routines that `generate` serves on next week's Monday.
    func test_checkInPreview_optedInBeforeAProjectedDeload_servesTheTestWeek() throws {
        var m = memory(liftDays: 4, sport: "alpine-skiing")
        m.experience = .intermediate
        m.testWeeksOptIn = true
        let testIds = Set(TestWeek.routineIdBySlug.values)
        func tested(_ plan: WeekPlan) -> [Int] {
            plan.days.filter { $0.kind == .lift }.compactMap(\.routineId).filter(testIds.contains).sorted()
        }
        let store = makeStore(pastWeeks: [-2, -1], alsoLoggedWeeks: [0], tag: "preview-test-week")
        _ = store.generate(from: m, today: monday(0))
        XCTAssertEqual(store.arcPosition(today: monday(0)), .build(week: 3, deloadNext: true))
        XCTAssertTrue(store.makeNextWeekGeneratorContext(memory: m, nextTone: nil, today: monday(0)).testWeek)

        let preview = WeeklyCheckInFlow.makePreviewPlan(memory: m, overrides: previewOverrides(),
                                                        planStore: store, sportLogs: [], now: monday(0))
        let previewTests = tested(preview)
        XCTAssertFalse(previewTests.isEmpty, "the preview serves no test routine")

        // Monday: the week the preview staged, generated by the store.
        store.overrides = previewOverrides()
        let monday1 = store.generate(from: m, today: monday(1))
        XCTAssertEqual(store.overrides.arcDeload, .testWeek)
        XCTAssertEqual(previewTests, tested(monday1))

        // Opted out, the same week previews a plain deload.
        m.testWeeksOptIn = false
        XCTAssertFalse(store.makeNextWeekGeneratorContext(memory: m, nextTone: nil, today: monday(0)).testWeek)
        // A Recovery tone is not a test week either.
        m.testWeeksOptIn = true
        XCTAssertFalse(store.makeNextWeekGeneratorContext(memory: m, nextTone: .recovery, today: monday(0)).testWeek)
    }

    /// An arc deload on an engine sport cuts its sessions once: sets at 70%
    /// of the same week trained normally, where both cuts stacked gave 49%.
    func test_arcDeload_onEngineSport_cutsEngineSetsOnce() {
        let m = memory(liftDays: 2, sport: "alpine-skiing")
        let store = makeStore(tag: "ski-deload")
        let deload = store.generate(from: m, today: monday(0))
        XCTAssertTrue(store.isArcDeloadWeek)

        let declinedStore = makeStore(tag: "ski-declined")
        declinedStore.overrides.arcDeload = .declined
        let normal = declinedStore.generate(from: m, today: monday(0))

        let cut = engineDays(deload), full = engineDays(normal)
        XCTAssertFalse(cut.isEmpty, "no engine lift day in the ski off-season week")
        var cutSets = 0, fullSets = 0
        for d in cut {
            guard let n = full.first(where: { cal.isDate($0.date, inSameDayAs: d.date) }),
                  let dw = d.generatedWorkout, let nw = n.generatedWorkout else {
                XCTFail("engine day \(d.date) has no normal-week counterpart")
                continue
            }
            XCTAssertEqual(dw.deloadScaled, true, "'\(dw.title)' is marked cut")
            XCTAssertNil(nw.deloadScaled, "'\(nw.title)' in the declined week is not cut")
            XCTAssertEqual(dw.exercises.map(\.exerciseId), nw.exercises.map(\.exerciseId),
                           "the deload week serves the same session")
            for (a, b) in zip(dw.exercises, nw.exercises) {
                XCTAssertLessThanOrEqual(a.sets, b.sets, a.name)
                XCTAssertGreaterThanOrEqual(a.sets, 1, a.name)
            }
            cutSets += dw.exercises.reduce(0) { $0 + $1.sets }
            fullSets += nw.exercises.reduce(0) { $0 + $1.sets }
        }
        guard fullSets > 0 else { return XCTFail("no engine sets in the normal week") }
        let share = Double(cutSets) / Double(fullSets)
        print("[1.4] ski arc deload: \(fullSets) -> \(cutSets) sets = \(share)")
        XCTAssertTrue((0.6...0.8).contains(share),
                      "engine sets at \(share) of the normal week; one cut is 0.7, two stacked 0.49")
    }

    /// The phase-week counter no longer deloads: week 4 of off-season with
    /// the arc on build week 2 carries no cut.
    func test_phaseWeekFour_withArcOnBuild_hasNoCut() throws {
        var m = memory(liftDays: 2, sport: "alpine-skiing")
        m.phaseStartedAt = monday(-3)
        m.planClock = monday(0)
        XCTAssertEqual(m.weeksInCurrentPhase, 4)
        let store = makeStore(pastWeeks: [-1])
        let plan = store.generate(from: m, today: monday(0))

        let arc = try XCTUnwrap(store.arcPosition(today: monday(0)))
        XCTAssertEqual(arc, .build(week: 2, deloadNext: false))
        var athlete = AthleteState.from(m, variant: m.primaryVariant, weekNumber: m.weeksInCurrentPhase ?? 1)
        athlete.arc = arc
        XCTAssertEqual(SportSeasonGenerator.cycleStatus(athlete).state, .build)

        XCTAssertFalse(engineDays(plan).isEmpty, "no engine lift day in the ski off-season week")
        for d in plan.days where d.kind == .lift {
            XCTAssertNil(d.generatedWorkout?.deloadScaled, "'\(d.title)' was cut in a build week")
        }
    }

    /// Days to the peak count from the first day of the plan clock's training
    /// week (generator backlog 4.6 and 4.7), so the answer is the same on
    /// every weekday: with the peak 16 days after this week's Monday the arc's
    /// deload stands, and a plan staged for next week is 9 days out, where the
    /// peak overrides the arc.
    func test_cycleStatus_countsDaysToThePeakFromThePlanClocksWeek() throws {
        var m = memory()
        m.seasonsBySport = [try XCTUnwrap(m.primarySport): .eventPrep]

        func state() -> MesocycleProgression.DeloadState {
            var athlete = AthleteState.from(m, variant: m.primaryVariant)
            athlete.arc = .deload
            return SportSeasonGenerator.cycleStatus(athlete).state
        }
        // No clock: the week holding now.
        m.peakDate = cal.date(byAdding: .day, value: 16, to: Date().startOfTrainingWeek())
        XCTAssertEqual(state(), .deload)

        m.peakDate = cal.date(byAdding: .day, value: 16, to: monday(0))
        for i in 0..<7 {
            let day = try XCTUnwrap(cal.date(byAdding: .day, value: i, to: monday(0)))
            // An evening clock counts the same days as a midnight one.
            for clock in [day, day.addingTimeInterval(20 * 3_600)] {
                m.planClock = clock
                XCTAssertEqual(state(), .deload, "\(clock)")
                m.planClock = cal.date(byAdding: .day, value: 7, to: clock)
                XCTAssertEqual(state(), .deloadNextWeek, "a week after \(clock)")
            }
        }
    }

    /// Generator backlog 4.7: with the peak 18 days after Monday, the week is
    /// built on Monday's clock and a later day is rebuilt on its own. Both
    /// read one `cycleStatus`, and the rebuild serves what it serves with the
    /// peak too far out to override the arc.
    func test_deloadWeek_rebuiltDaysKeepTheWeeksPeakCountdown() throws {
        let routines = CoachDatabase.shared.listRoutines()
        var compared = 0
        for sport in ["climbing", "alpine-skiing", "swimming", "trail-running"] {
            var m = memory(liftDays: 3, sport: sport)
            let primary = try XCTUnwrap(m.primarySport, sport)
            m.seasonsBySport = [primary: .eventPrep]
            m.phaseStartedAt = monday(-3)
            m.peakDate = cal.date(byAdding: .day, value: 18, to: monday(0))

            var context = GeneratorContext.empty
            context.arcPosition = .build(week: 3, deloadNext: true)
            let before = Planner.generate(memory: m, routines: routines, today: monday(-1), context: context)
            context.weekBeforeLiftIds = GeneratorContext.liftIds(of: before)
            context.arcPosition = .deload
            let recent = context.weekBeforeLiftIds.values.reduce(into: Set<Int>()) { $0.formUnion($1) }
            let plan = Planner.generate(memory: m, routines: routines, recentlyPicked: recent,
                                        today: monday(0), context: context, deloadWeek: true)

            func state(on clock: Date) -> MesocycleProgression.DeloadState {
                var dated = m
                dated.planClock = clock
                var athlete = AthleteState.from(dated, variant: m.primaryVariant)
                athlete.arc = .deload
                return SportSeasonGenerator.cycleStatus(athlete).state
            }
            XCTAssertEqual(state(on: monday(0)), .deload, sport)
            for day in plan.days where day.kind == .lift {
                XCTAssertEqual(state(on: day.date), .deload, "\(sport) \(day.date)")
            }
            for day in engineDays(plan) {
                func rebuilt(_ m: TrainingMemory) -> [Int]? {
                    Planner.rebuildLift(day, in: plan, minutes: nil, memory: m, tone: nil, deloadWeek: true,
                                        recentlyPicked: recent, context: context)?.exercises.map(\.exerciseId)
                }
                var far = m
                far.peakDate = cal.date(byAdding: .day, value: 40, to: monday(0))
                XCTAssertNotNil(rebuilt(m))
                XCTAssertEqual(rebuilt(m), rebuilt(far), "\(sport) \(day.date): the countdown changed the session")
                compared += 1
            }
        }
        XCTAssertGreaterThan(compared, 0, "no engine lift day in any deload week")
    }

    /// Generator backlog 4.8: a phase that began on a Wednesday has one week
    /// number for the whole training week, so a day rebuilt on its own clock
    /// serves the exercises the week was built with.
    func test_midWeekPhaseStart_rebuiltDaysKeepTheirExercises() throws {
        let routines = CoachDatabase.shared.listRoutines()
        var context = GeneratorContext.empty
        context.arcPosition = .build(week: 2, deloadNext: false)
        var compared = 0
        for sport in ["climbing", "alpine-skiing", "swimming"] {
            for startWeek in [-3, -2, -1] {
                var m = memory(liftDays: 3, sport: sport)
                // Afternoon stamp, as the phase editor writes it.
                m.phaseStartedAt = cal.date(byAdding: .hour, value: 2 * 24 + 15, to: monday(startWeek))
                let plan = Planner.generate(memory: m, routines: routines, today: monday(0), context: context)

                var dated = m
                dated.planClock = monday(0)
                let week = try XCTUnwrap(dated.weeksInCurrentPhase)
                for day in plan.days {
                    dated.planClock = day.date.addingTimeInterval(20 * 3_600)
                    XCTAssertEqual(dated.weeksInCurrentPhase, week, "\(sport) \(day.date)")
                }
                for day in engineDays(plan) {
                    let rebuilt = Planner.rebuildLift(day, in: plan, minutes: nil, memory: m, tone: nil,
                                                      deloadWeek: false, recentlyPicked: [], context: context)
                    XCTAssertEqual(rebuilt?.exercises.map(\.exerciseId),
                                   day.generatedWorkout?.exercises.map(\.exerciseId),
                                   "\(sport), phase began week \(startWeek), \(day.date)")
                    compared += 1
                }
            }
        }
        XCTAssertGreaterThan(compared, 0, "no engine lift day in any week")
    }

    func test_scaleForDeload_twiceEqualsOnce() {
        let rows = (0..<4).map { i in
            GeneratedExercise(id: "r\(i)", exerciseId: 100 + i, name: "Row \(i)", isCompound: i == 0,
                              sets: 2 + i, reps: "8", restSeconds: 90)
        }
        let workout = GeneratedWorkout(title: "Lift", summary: "4 movements", exercises: rows,
                                       estimatedMinutes: 40, provenance: "test")
        var engineCut = workout
        engineCut.deloadScaled = true
        let days = [
            DayPlan(date: monday(0), kind: .lift, title: "Lift", routineId: nil, generatedWorkout: workout),
            DayPlan(date: cal.date(byAdding: .day, value: 2, to: monday(0))!, kind: .lift, title: "Engine",
                    routineId: nil, generatedWorkout: engineCut),
        ]
        let plan = WeekPlan(days: days, generatedAt: monday(0), inputsHash: "scale")
        let once = Planner.scaleForDeload(plan: plan)
        let twice = Planner.scaleForDeload(plan: once)

        XCTAssertEqual(once, twice)
        XCTAssertEqual(once.days[0].generatedWorkout?.exercises.map(\.sets), [1, 2, 3, 4],
                       "2, 3, 4, 5 sets at 0.7, rounded")
        XCTAssertEqual(once.days[0].generatedWorkout?.deloadScaled, true)
        XCTAssertEqual(once.days[1].generatedWorkout, engineCut, "a workout the engine cut is left alone")
    }

    func test_generatedWorkout_withoutDeloadScaledKey_decodes() throws {
        let old = """
        {"title":"Full body","summary":"4 movements · ~40 min","exercises":[],
         "estimatedMinutes":40,"provenance":"alpine-skiing · inbounds · build"}
        """
        let decoded = try PlanStore.decoder().decode(GeneratedWorkout.self, from: Data(old.utf8))
        XCTAssertNil(decoded.deloadScaled)
        XCTAssertEqual(decoded.title, "Full body")
    }
}
