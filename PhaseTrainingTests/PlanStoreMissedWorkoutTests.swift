// PlanStoreMissedWorkoutTests.swift — PR 8 of the weekly-coach roadmap.
//
// Glue tests: the PlanStore-level integration between
// MissedWorkoutAutopilot, persistence, and the weekly reshuffle
// counter.

import XCTest
@testable import PhaseTraining

final class PlanStoreMissedWorkoutTests: XCTestCase {

    private func freshStore(today: Date = Date()) -> PlanStore {
        let suite = "missed-workout-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return PlanStore(defaults: defaults, today: today)
    }

    private func monday() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11
        return Calendar.current.date(from: c)!
    }

    private func makePlan(_ kinds: [DayKind]) -> WeekPlan {
        precondition(kinds.count == 7)
        let cal = Calendar.current
        let start = monday()
        let days = (0..<7).map { i -> DayPlan in
            let kind = kinds[i]
            let title = kind == .lift ? "Push day" : kind == .sport ? "Climb" : "Rest"
            return DayPlan(
                date: cal.date(byAdding: .day, value: i, to: start) ?? start,
                kind: kind, title: title, routineId: nil,
                generatedWorkout: kind == .lift ? GeneratedWorkout(
                    title: title, summary: "", exercises: [],
                    estimatedMinutes: 60, provenance: "") : nil
            )
        }
        return WeekPlan(days: days, generatedAt: Date(), inputsHash: "test")
    }

    // MARK: - Pending detection

    func test_pendingMissedWorkouts_emptyWithNoPlan() {
        let store = freshStore()
        XCTAssertTrue(store.pendingMissedWorkouts().isEmpty)
    }

    func test_pendingMissedWorkouts_finds_pastUnloggedLift() {
        let wed = Calendar.current.date(byAdding: .day, value: 2, to: monday())!
        let store = freshStore(today: wed)
        // Stub SessionStore — no logged sessions yet
        store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "miss-stub-\(UUID())")!)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let pending = store.pendingMissedWorkouts(now: wed)
        XCTAssertEqual(pending.count, 1)
    }

    func test_pendingMissedWorkouts_filtersAlreadyLoggedEntries() {
        let wed = Calendar.current.date(byAdding: .day, value: 2, to: monday())!
        let store = freshStore(today: wed)
        store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "miss-stub-\(UUID())")!)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        XCTAssertEqual(store.pendingMissedWorkouts(now: wed).count, 1)

        let tue = Calendar.current.date(byAdding: .day, value: 1, to: monday())!
        store.missedWorkouts = [MissedWorkoutEntry(
            date: tue, plannedKind: .lift, plannedTitle: "Push day",
            resolution: .userDismissed, loggedAt: wed)]

        XCTAssertEqual(store.pendingMissedWorkouts(now: wed).count, 0,
                       "logged misses should drop out of the pending list")
    }

    // MARK: - Reshuffle counter

    func test_reshuffleCounter_startsAtZero() {
        let store = freshStore()
        XCTAssertEqual(store.midWeekReshuffleCount, 0)
    }

    func test_applyReshuffle_bumpsCounter() {
        let wed = Calendar.current.date(byAdding: .day, value: 2, to: monday())!
        let store = freshStore(today: wed)
        store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "miss-stub-\(UUID())")!)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))

        store.autoApplyMissedReshuffles(now: wed)
        XCTAssertEqual(store.midWeekReshuffleCount, 1)
        guard store.missedWorkouts.count == 1 else {
            return XCTFail("expected one logged miss, got \(store.missedWorkouts.count)")
        }
        if case .reshuffledTo = store.missedWorkouts[0].resolution {
            // success
        } else {
            XCTFail("expected reshuffledTo resolution, got \(store.missedWorkouts[0].resolution)")
        }
    }

    func test_proposeReshuffle_returnsNilWhenBudgetExhausted() {
        let wed = Calendar.current.date(byAdding: .day, value: 2, to: monday())!
        let store = freshStore(today: wed)
        store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "miss-stub-\(UUID())")!)
        store.setPlan(makePlan([.rest, .lift, .rest, .lift, .rest, .lift, .rest]))

        // Force-set the counter to the cap
        store.midWeekReshuffleCount = PlanStore.weeklyReshuffleCap

        let tue = Calendar.current.date(byAdding: .day, value: 1, to: monday())!
        XCTAssertNil(store.proposeMissedReshuffle(missedDate: tue, now: wed),
                     "at the cap, the autopilot should return nil so the banner can drop")
    }

    // MARK: - Persistence + clear

    func test_persistsAcrossInstances() {
        let suite = "miss-persist-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let monday = monday()
        let wed = Calendar.current.date(byAdding: .day, value: 2, to: monday)!

        do {
            let store = PlanStore(defaults: defaults, today: wed)
            store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "miss-stub-\(UUID())")!)
            store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
            store.autoApplyMissedReshuffles(now: wed)
            XCTAssertEqual(store.missedWorkouts.count, 1)
        }
        let reopened = PlanStore(defaults: defaults, today: wed)
        XCTAssertEqual(reopened.missedWorkouts.count, 1,
                       "missed-workout log should survive a fresh PlanStore init")
    }

    func test_clearWipesMissedAndCounter() {
        let wed = Calendar.current.date(byAdding: .day, value: 2, to: monday())!
        let store = freshStore(today: wed)
        store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "miss-stub-\(UUID())")!)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        store.autoApplyMissedReshuffles(now: wed)
        XCTAssertEqual(store.missedWorkouts.count, 1)
        store.midWeekReshuffleCount = 2
        store.clear()
        XCTAssertEqual(store.missedWorkouts.count, 0)
        XCTAssertEqual(store.midWeekReshuffleCount, 0)
    }

    // MARK: - Missed-workout seed week and the legacy `.consolidated` resolution

    /// A lift day carrying an explicit persisted focus (makePlan leaves focus
    /// nil).
    private func focusedLiftDay(_ offset: Int, _ focus: WorkoutFocus) -> DayPlan {
        let cal = Calendar.current
        return DayPlan(
            date: cal.date(byAdding: .day, value: offset, to: monday())!,
            kind: .lift, title: focus.title, routineId: nil,
            generatedWorkout: GeneratedWorkout(
                title: focus.title, summary: "", exercises: [],
                estimatedMinutes: 60, provenance: "", focus: focus))
    }

    private func restDay(_ offset: Int) -> DayPlan {
        let cal = Calendar.current
        return DayPlan(date: cal.date(byAdding: .day, value: offset, to: monday())!,
                       kind: .rest, title: "Rest", routineId: nil, generatedWorkout: nil)
    }

    private func hypertrophyMemory() -> TrainingMemory {
        var m = TrainingMemory()
        m.experience = .intermediate
        m.equipment = [.fullGym]
        m.sessionMinutes = 60
        return m
    }

    /// Reproduces the ConsolidateFlowTests XCUITest seed at the PlanStore level
    /// (fast): 4 lifts incl a PAST missed push → the push is the only pending
    /// miss and the reshuffle drop rule finds no slot for it.
    func test_seedScenario_pendingMissHasNoReshuffleSlot() {
        let mon = monday()
        let store = freshStore(today: mon)
        store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "seed-stub-\(UUID())")!)
        let days = [focusedLiftDay(-2, .push), restDay(-1), focusedLiftDay(0, .pull),
                    restDay(1), focusedLiftDay(2, .legs), focusedLiftDay(3, .upper), restDay(4)]
        store.setPlan(WeekPlan(days: days, generatedAt: Date(), inputsHash: "seed"))

        let pending = store.pendingMissedWorkouts(now: mon)
        XCTAssertEqual(pending.count, 1, "GATE 1 — the past push is the only pending miss")
        guard let miss = pending.last else { return XCTFail("no pending miss detected") }

        XCTAssertNil(store.proposeMissedReshuffle(missedDate: miss.date, now: mon),
                     "GATE 2 — 4-lift week trips the drop rule → reshuffle [] → nil")
    }

    func test_consolidatedResolution_roundTripsThroughCoding() throws {
        let entry = MissedWorkoutEntry(date: monday(), plannedKind: .lift, plannedTitle: "Push",
                                       resolution: .consolidated)
        let back = try JSONDecoder().decode(MissedWorkoutEntry.self, from: JSONEncoder().encode(entry))
        XCTAssertEqual(back.resolution, .consolidated)
    }

    // MARK: - Typical-week prefill (PR 6 gap)

    func test_adoptLastWeekShape_copiesKindsAndFocus() {
        let mon = monday()
        let cal = Calendar.current
        let store = freshStore(today: mon)
        store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "shape-stub-\(UUID())")!)

        // Last week (Mon-7): push Mon, pull Wed, rest otherwise.
        let lw = cal.date(byAdding: .day, value: -7, to: mon)!
        func ld(_ off: Int, _ f: WorkoutFocus) -> DayPlan {
            DayPlan(date: cal.date(byAdding: .day, value: off, to: lw)!, kind: .lift,
                    title: f.title, routineId: nil,
                    generatedWorkout: GeneratedWorkout(title: f.title, summary: "",
                        exercises: [], estimatedMinutes: 60, provenance: "", focus: f))
        }
        func rd(_ off: Int) -> DayPlan {
            DayPlan(date: cal.date(byAdding: .day, value: off, to: lw)!, kind: .rest, title: "Rest")
        }
        let lastWeek = WeekPlan(days: [ld(0, .push), rd(1), ld(2, .pull), rd(3), rd(4), rd(5), rd(6)],
                                generatedAt: Date(), inputsHash: "lw")
        store.pastPlans = [WeekPlanSnapshot(weekStart: lw, plan: lastWeek,
                                            actualSessionIDs: [], capturedAt: Date())]

        XCTAssertTrue(store.hasPriorWeekShape)
        XCTAssertTrue(store.adoptLastWeekShape(memory: hypertrophyMemory(), today: mon))

        XCTAssertEqual(store.overrides.override(on: mon)?.liftFocus, .push,
                       "this week's Mon should adopt last week's push focus")
        let wed = cal.date(byAdding: .day, value: 2, to: mon)!
        XCTAssertEqual(store.overrides.override(on: wed)?.liftFocus, .pull)
        let tue = cal.date(byAdding: .day, value: 1, to: mon)!
        XCTAssertEqual(store.overrides.override(on: tue)?.asKind, .rest)
    }

    func test_adoptLastWeekShape_falseWithNoPriorWeek() {
        let store = freshStore(today: monday())
        XCTAssertFalse(store.hasPriorWeekShape)
        XCTAssertFalse(store.adoptLastWeekShape(memory: hypertrophyMemory(), today: monday()))
    }
}
