// TestWeekPlannerTests.swift: user model 3.2, the opt-in test week.
//
// Resolver truth table for `.testWeek`, `TestWeek.apply` on hand-built plans
// (one test per main lift, pins and failed builds keep their workout), the
// deadlift variation pick, the served test workout (warm-up ramp, no load
// target), and the store path through the real arc signal.

import XCTest
@testable import PhaseTraining

final class TestWeekPlannerTests: XCTestCase {

    private typealias Lift = StrengthStandards.CanonicalLift

    // MARK: - Fixtures

    private var cal: Calendar { Calendar.current.mondayFirst }

    /// Monday 2026-05-11 00:00 local.
    private func monday(_ weekOffset: Int = 0) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11
        return cal.date(byAdding: .weekOfYear, value: weekOffset, to: cal.date(from: c)!)!
    }

    private func day(_ offset: Int) -> Date {
        cal.date(byAdding: .day, value: offset, to: monday(0))!
    }

    private func exercise(_ name: String, id: Int = 1) -> GeneratedExercise {
        GeneratedExercise(id: "e-\(name)", exerciseId: id, name: name, isCompound: true,
                          sets: 2, reps: "5", restSeconds: 120)
    }

    private func workout(_ title: String, _ names: [String]) -> GeneratedWorkout {
        GeneratedWorkout(title: title, summary: "", exercises: names.map { exercise($0) },
                         estimatedMinutes: 45, provenance: "deload")
    }

    private func liftDay(_ offset: Int, _ title: String, _ names: [String]) -> DayPlan {
        DayPlan(date: day(offset), kind: .lift, title: title, routineId: nil,
                generatedWorkout: workout(title, names))
    }

    private func plan(_ days: [DayPlan]) -> WeekPlan {
        WeekPlan(days: days, generatedAt: monday(0), inputsHash: "tw")
    }

    /// A build that serves a one-row workout of the routine's main lift.
    private func fakeBuild(_ routineId: Int, _ day: DayPlan) -> GeneratedWorkout? {
        let slug = TestWeek.routineIdBySlug.first { $0.value == routineId }?.key ?? "?"
        let name: String
        switch slug {
        case "test-week-squat": name = "Barbell Back Squat"
        case "test-week-bench": name = "Barbell Bench Press"
        case "test-week-overhead-press": name = "Barbell Overhead Press (Strict)"
        case "test-week-trap-bar-deadlift": name = "Trap Bar Deadlift"
        default: name = "Conventional Deadlift"
        }
        return workout("Test \(slug)", [name])
    }

    private func session(_ start: Date, _ names: [String], done: Bool = true) -> SavedSession {
        SavedSession(
            templateId: "t", name: "Lift", category: "lift", startTime: start,
            exercises: names.map { n in
                LoggedExercise(id: n, name: n, type: nil, unit: "lbs", targetSets: 3, targetReps: 5,
                               rest: 120,
                               sets: [LoggedSet(num: 1, weight: "225", reps: "5", rpe: "", done: done)],
                               prevSets: [])
            },
            feel: nil, note: nil, endTime: start.addingTimeInterval(3_600), duration: 3_600)
    }

    private func testedLift(_ d: DayPlan) -> Lift? {
        guard let id = d.routineId,
              let slug = TestWeek.routineIdBySlug.first(where: { $0.value == id })?.key else { return nil }
        switch slug {
        case "test-week-squat": return .squat
        case "test-week-bench": return .bench
        case "test-week-overhead-press": return .ohp
        case "test-week-deadlift", "test-week-trap-bar-deadlift": return .deadlift
        default: return nil
        }
    }

    // MARK: - Resolver

    func test_resolve_testWeek() {
        for tone in [nil, WeekTone.typical, .busy] {
            XCTAssertEqual(PlanArc.resolve(choice: .testWeek, tone: tone),
                           ArcWeek(deloadWeek: true, startsCooldown: true, testWeek: true),
                           String(describing: tone))
        }
        XCTAssertEqual(PlanArc.resolve(choice: .testWeek, tone: .recovery),
                       ArcWeek(deloadWeek: false, startsCooldown: true, testWeek: false))
        XCTAssertEqual(PlanArc.resolve(choice: .testWeek, tone: .build),
                       ArcWeek(deloadWeek: false, startsCooldown: false, testWeek: false))
        // An applied deload never tests.
        for tone in [nil] + WeekTone.allCases.map(Optional.some) {
            XCTAssertFalse(PlanArc.resolve(choice: .applied, tone: tone).testWeek)
            XCTAssertFalse(PlanArc.resolve(choice: .declined, tone: tone).testWeek)
            XCTAssertFalse(PlanArc.resolve(choice: nil, tone: tone).testWeek)
        }
    }

    func test_arcDeloadChoice_testWeekRawValueRoundTrips() throws {
        XCTAssertEqual(ArcDeloadChoice.testWeek.rawValue, "testWeek")
        let data = try JSONEncoder().encode(ArcDeloadChoice.testWeek)
        XCTAssertEqual(try JSONDecoder().decode(ArcDeloadChoice.self, from: data), .testWeek)
    }

    // MARK: - Routine ids

    func test_everyTestSlugResolvesToACoachDBRoutine() {
        for slug in Array(TestWeek.routineSlugs.values) + [TestWeek.deadliftSlug, TestWeek.trapBarDeadliftSlug] {
            XCTAssertNotNil(TestWeek.routineIdBySlug[slug], slug)
        }
    }

    // MARK: - apply

    func test_apply_eachMainLiftTestedOnce() {
        let week = plan([
            liftDay(0, "Lower", ["Barbell Back Squat", "Barbell Bench Press", "Plank"]),
            liftDay(1, "Pull", ["Conventional Deadlift", "Pull-Up"]),
            DayPlan(date: day(2), kind: .rest, title: "Rest", routineId: nil, generatedWorkout: nil),
            liftDay(3, "Press", ["Barbell Overhead Press (Strict)", "Barbell Bench Press"]),
            liftDay(4, "Legs again", ["Barbell Back Squat", "Walking Lunge"]),
            liftDay(5, "Hinge", ["Romanian Deadlift", "Hip Thrust"]),
        ])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true, build: fakeBuild)

        XCTAssertEqual(testedLift(out.days[0]), .squat)
        XCTAssertEqual(testedLift(out.days[1]), .deadlift)
        XCTAssertNil(out.days[2].generatedWorkout)
        // Bench was untested here, but OHP comes first in the workout.
        XCTAssertEqual(testedLift(out.days[3]), .ohp)
        // A second squat day keeps its deload workout.
        XCTAssertNil(testedLift(out.days[4]))
        XCTAssertEqual(out.days[4].generatedWorkout, week.days[4].generatedWorkout)
        // A Romanian deadlift is no main lift.
        XCTAssertNil(testedLift(out.days[5]))
        XCTAssertEqual(out.days[5].generatedWorkout, week.days[5].generatedWorkout)

        // Each lift at most once, and the served day carries the routine's title.
        let lifts = out.days.compactMap(testedLift)
        XCTAssertEqual(lifts.count, Set(lifts).count)
        for d in out.days where testedLift(d) != nil {
            XCTAssertEqual(d.kind, .lift)
            XCTAssertEqual(d.title, d.generatedWorkout?.title)
        }
    }

    func test_apply_secondDayTestsTheLiftTheFirstLeftUntested() {
        let week = plan([
            liftDay(0, "A", ["Barbell Back Squat", "Barbell Bench Press"]),
            liftDay(2, "B", ["Barbell Back Squat", "Barbell Bench Press"]),
        ])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true, build: fakeBuild)
        XCTAssertEqual(testedLift(out.days[0]), .squat)
        XCTAssertEqual(testedLift(out.days[1]), .bench)
    }

    func test_apply_walksDaysInDateOrder() {
        // Days out of order in the array: the earlier date takes the squat.
        let week = plan([
            liftDay(3, "Late", ["Barbell Back Squat"]),
            liftDay(0, "Early", ["Barbell Back Squat"]),
        ])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true, build: fakeBuild)
        XCTAssertNil(testedLift(out.days[0]))
        XCTAssertEqual(testedLift(out.days[1]), .squat)
    }

    func test_apply_pinnedDaysKeepTheirWorkout() {
        let week = plan([
            liftDay(0, "Picked", ["Barbell Back Squat"]),
            liftDay(1, "Saved", ["Barbell Bench Press"]),
            liftDay(2, "Focus only", ["Conventional Deadlift"]),
        ])
        var overrides = WeekOverrides(weekStart: monday(0))
        overrides.dayOverrides[day(0)] = .lift(routineId: 325)
        overrides.customRoutineByDate[day(1)] = "custom-1"
        // A lift override with no routine is no pin.
        overrides.dayOverrides[day(2)] = .lift(routineId: nil, focus: .lower)
        let out = TestWeek.apply(to: week, overrides: overrides, sessions: [], trapBarServable: true, build: fakeBuild)

        XCTAssertEqual(out.days[0].generatedWorkout, week.days[0].generatedWorkout)
        XCTAssertNil(testedLift(out.days[0]))
        XCTAssertEqual(out.days[1].generatedWorkout, week.days[1].generatedWorkout)
        XCTAssertNil(testedLift(out.days[1]))
        XCTAssertEqual(testedLift(out.days[2]), .deadlift)
    }

    func test_apply_nilBuildKeepsWorkoutAndLeavesLiftUntested() {
        let week = plan([
            liftDay(0, "A", ["Barbell Back Squat"]),
            liftDay(2, "B", ["Barbell Back Squat"]),
        ])
        var calls = 0
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true) { id, d in
            calls += 1
            return calls == 1 ? nil : self.fakeBuild(id, d)
        }
        XCTAssertEqual(out.days[0].generatedWorkout, week.days[0].generatedWorkout)
        XCTAssertNil(out.days[0].routineId)
        XCTAssertEqual(out.days[0].title, "A")
        // The squat stays untested, so the next squat day takes it.
        XCTAssertEqual(testedLift(out.days[1]), .squat)
    }

    func test_apply_buildWithoutTheLiftKeepsWorkout() {
        // The equipment filter swapped the test row for another movement.
        let week = plan([liftDay(0, "A", ["Barbell Back Squat"])])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true) { _, _ in self.workout("Swapped", ["Goblet Squat"]) }
        XCTAssertEqual(out.days[0].generatedWorkout, week.days[0].generatedWorkout)
        XCTAssertNil(out.days[0].routineId)
    }

    func test_apply_nonLiftDaysUntouched() {
        var sport = liftDay(0, "Climb", ["Barbell Back Squat"])
        sport.kind = .sport
        let week = plan([sport])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true, build: fakeBuild)
        XCTAssertEqual(out.days[0].generatedWorkout, week.days[0].generatedWorkout)
        XCTAssertNil(out.days[0].routineId)
    }

    func test_apply_alreadyTestedBlocksThatLift() {
        let week = plan([
            liftDay(0, "A", ["Barbell Back Squat", "Barbell Bench Press"]),
            liftDay(2, "B", ["Barbell Back Squat"]),
        ])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true, alreadyTested: [.squat], build: fakeBuild)
        XCTAssertEqual(testedLift(out.days[0]), .bench)
        XCTAssertNil(testedLift(out.days[1]))
        XCTAssertEqual(out.days[1].generatedWorkout, week.days[1].generatedWorkout)
    }

    func test_apply_fromLeavesEarlierDaysUntouched() {
        let week = plan([
            liftDay(0, "A", ["Barbell Back Squat"]),
            liftDay(2, "B", ["Barbell Back Squat"]),
        ])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true, from: day(1).addingTimeInterval(3_600), build: fakeBuild)
        XCTAssertEqual(out.days[0].generatedWorkout, week.days[0].generatedWorkout)
        XCTAssertNil(out.days[0].routineId)
        XCTAssertEqual(testedLift(out.days[1]), .squat)
    }

    func test_apply_dayServingATestKeepsIt() throws {
        let week = plan([
            liftDay(0, "A", ["Barbell Back Squat", "Barbell Bench Press"]),
            liftDay(2, "B", ["Barbell Back Squat", "Barbell Bench Press"]),
        ])
        let first = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                   sessions: [], trapBarServable: true, build: fakeBuild)
        XCTAssertEqual(testedLift(first.days[0]), .squat)
        // A second pass with nothing seeded must not retest or replace it.
        var calls = 0
        let again = TestWeek.apply(to: first, overrides: WeekOverrides(weekStart: monday(0)),
                                   sessions: [], trapBarServable: true) { id, d in calls += 1; return self.fakeBuild(id, d) }
        XCTAssertEqual(again.days[0], first.days[0])
        XCTAssertEqual(testedLift(again.days[0]), .squat)
        XCTAssertEqual(testedLift(again.days[1]), .bench)
        XCTAssertEqual(calls, 0)
    }

    // MARK: - deadliftSlug

    func test_deadliftSlug_trapBarLoggedMostRecently() {
        let sessions = [
            session(day(-14), ["Conventional Deadlift"]),
            session(day(-7), ["Trap Bar Deadlift"]),
        ]
        XCTAssertEqual(TestWeek.deadliftSlug(dayExerciseName: "Conventional Deadlift", sessions: sessions),
                       TestWeek.trapBarDeadliftSlug)
    }

    func test_deadliftSlug_conventionalLoggedMostRecently() {
        let sessions = [
            session(day(-7), ["Conventional Deadlift"]),
            session(day(-14), ["Hex Bar Deadlift"]),
        ]
        XCTAssertEqual(TestWeek.deadliftSlug(dayExerciseName: "Trap Bar Deadlift", sessions: sessions),
                       TestWeek.deadliftSlug)
    }

    func test_deadliftSlug_nothingLoggedFallsBackToTheDay() {
        let unrelated = [session(day(-7), ["Romanian Deadlift", "Barbell Back Squat"])]
        XCTAssertEqual(TestWeek.deadliftSlug(dayExerciseName: "Trap Bar Deadlift", sessions: unrelated),
                       TestWeek.trapBarDeadliftSlug)
        XCTAssertEqual(TestWeek.deadliftSlug(dayExerciseName: "Conventional Deadlift", sessions: []),
                       TestWeek.deadliftSlug)
    }

    func test_deadliftSlug_skippedDeadliftDoesNotDecide() {
        // Newest session lists a trap bar deadlift with no set done.
        let sessions = [
            session(day(-3), ["Trap Bar Deadlift"], done: false),
            session(day(-7), ["Conventional Deadlift"]),
        ]
        XCTAssertEqual(TestWeek.deadliftSlug(dayExerciseName: "Trap Bar Deadlift", sessions: sessions),
                       TestWeek.deadliftSlug)
    }

    // MARK: - The served test workout

    private func fullGymMemory() -> TrainingMemory {
        var m = TrainingMemory()
        m.primarySport = Sport.resolve(slug: "climbing")
        m.seasonsBySport = [m.primarySport!: .offSeason]
        m.equipment = [.fullGym]
        m.experience = .intermediate
        return m
    }

    func test_testWorkout_rampsAndCarriesNoLoadTarget() throws {
        let m = fullGymMemory()
        let profile = DemographicProfile.from(m)
        for slug in Array(TestWeek.routineSlugs.values) + [TestWeek.deadliftSlug, TestWeek.trapBarDeadliftSlug] {
            let id = try XCTUnwrap(TestWeek.routineIdBySlug[slug], slug)
            let rowName = try XCTUnwrap(CoachDatabase.shared.exercises(forRoutineId: id).first?.name, slug)
            var context = GeneratorContext.empty
            context.priorBest = [rowName.lowercased(): PriorBest(weight: 225, reps: 5, date: monday(-1))]

            // The marker is real: the ordinary authored build carries it.
            let ordinary = try XCTUnwrap(AuthoredRoutine.workout(
                forRoutineId: id, memory: m, context: context, focus: .fullBodyA, profile: profile), slug)
            XCTAssertTrue(ordinary.exercises.contains { $0.notes?.contains("target:") == true }, slug)

            let test = try XCTUnwrap(TestWeek.workout(routineId: id, memory: m, context: context,
                                                      focus: .fullBodyA, profile: profile), slug)
            XCTAssertEqual(test.exercises.first?.warmUpSets, WarmUpSet.standardRamp, slug)
            XCTAssertFalse(test.exercises.contains { $0.notes?.contains("target:") == true }, slug)
            XCTAssertEqual(test.authoredRoutineId, id, slug)
            XCTAssertTrue(test.exercises.contains { StrengthRateFit.mainLift(named: $0.name) != nil }, slug)
        }
    }

    // MARK: - Trap bar test without a trap bar (workout generator 1.14)

    /// One lift day through `apply` with the real coach.db build, for a
    /// lifter whose newest logged deadlift is a trap bar one.
    private func applyAfterTrapBarLog(equipment: [Equipment], experience: ExperienceLevel = .intermediate)
        -> (before: DayPlan, after: DayPlan) {
        var m = fullGymMemory()
        m.experience = experience
        m.equipment = equipment
        let profile = DemographicProfile.from(m)
        let week = plan([liftDay(0, "A", ["Conventional Deadlift"])])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [session(day(-7), ["Trap Bar Deadlift"])],
                                 trapBarServable: TestWeek.canServeTrapBar(memory: m, profile: profile)) { id, _ in
            TestWeek.workout(routineId: id, memory: m, context: .empty, focus: .fullBodyA, profile: profile)
        }
        return (week.days[0], out.days[0])
    }

    func test_apply_barbellOwnerWithATrapBarLogGetsTheBarbellTest() throws {
        for experience in [ExperienceLevel.beginner, .intermediate] {
            let label = experience.rawValue
            let served = applyAfterTrapBarLog(equipment: [.barbell], experience: experience).after
            XCTAssertEqual(served.routineId, TestWeek.routineIdBySlug[TestWeek.deadliftSlug], label)
            let workout = try XCTUnwrap(served.generatedWorkout, label)
            XCTAssertEqual(workout.exercises.first?.name, "Conventional Deadlift", label)
            XCTAssertEqual(workout.authoredRoutineId, served.routineId, label)
            XCTAssertEqual(served.title, workout.title, label)
            XCTAssertFalse(served.title.lowercased().contains("trap"), "\(label): \(served.title)")
        }
    }

    func test_apply_fullGymWithATrapBarLogKeepsTheTrapBarTest() throws {
        let served = applyAfterTrapBarLog(equipment: [.fullGym]).after
        XCTAssertEqual(served.routineId, TestWeek.routineIdBySlug[TestWeek.trapBarDeadliftSlug])
        XCTAssertEqual(served.generatedWorkout?.exercises.first?.name, "Trap Bar Deadlift")
    }

    func test_apply_neitherDeadliftTestHoldsADeadliftKeepsTheDeload() {
        let (before, after) = applyAfterTrapBarLog(equipment: [.kettlebell])
        XCTAssertEqual(after, before)
    }

    /// Quads are a primary of the trap bar deadlift and not of the conventional
    /// one. Sore quads on a deadlift day must not serve a trap bar owner the
    /// barbell test: the lift stays open and a later deadlift day tests it.
    func test_apply_blockedQuadsKeepTheTrapBarTestForALaterDay() {
        let m = fullGymMemory()
        let profile = DemographicProfile.from(m)
        let week = plan([
            liftDay(0, "Sore", ["Conventional Deadlift"]),
            liftDay(3, "Fresh", ["Conventional Deadlift"]),
        ])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [session(day(-7), ["Trap Bar Deadlift"])],
                                 trapBarServable: TestWeek.canServeTrapBar(memory: m, profile: profile)) { id, d in
            TestWeek.workout(routineId: id, memory: m, context: .empty, focus: .fullBodyA, profile: profile,
                             blockedBuckets: d.date == self.day(0) ? ["quads"] : [])
        }
        XCTAssertEqual(out.days[0], week.days[0], "sore day served \(out.days[0].title)")
        XCTAssertEqual(out.days[1].routineId, TestWeek.routineIdBySlug[TestWeek.trapBarDeadliftSlug])
        XCTAssertEqual(out.days[1].generatedWorkout?.exercises.first?.name, "Trap Bar Deadlift")
    }

    // MARK: - Store path

    private func freshDefaults(_ tag: String = #function) -> UserDefaults {
        let suite = "TestWeekPlannerTests.\(tag).\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    /// Alpine skiing off-season on a full gym: the season engine's lift days
    /// carry barbell main lifts.
    private func storeMemory(optIn: Bool, sport: String = "alpine-skiing") -> TrainingMemory {
        var m = TrainingMemory()
        m.primarySport = Sport.resolve(slug: sport)
        m.seasonsBySport = [m.primarySport!: .offSeason]
        m.equipment = [.fullGym]
        m.experience = .intermediate
        m.liftDaysPerWeek = 4
        m.sessionMinutes = 60
        m.testWeeksOptIn = optIn
        return m
    }

    private func makeSession(start: Date) -> SavedSession {
        SavedSession(
            templateId: "t", name: "Push day", category: "lift",
            startTime: start, exercises: [], feel: nil, note: nil,
            endTime: start.addingTimeInterval(3_600), duration: 3_600)
    }

    /// The ArcDeloadWeekTests fixture: three past build weeks, so the real
    /// planArcSignal returns .deload for monday(0).
    private func makeStore(tag: String = #function) -> PlanStore {
        let store = PlanStore(defaults: freshDefaults(tag), today: monday(0))
        let sessionStore = SessionStore(defaults: freshDefaults("session-\(tag)"),
                                        userDB: UserDatabase(path: ":memory:"))
        var snaps: [WeekPlanSnapshot] = []
        var sessions: [SavedSession] = []
        for w in [-3, -2, -1] {
            let weekStart = cal.date(byAdding: .weekOfYear, value: w, to: monday(0))!
            let days = (0..<7).map { i -> DayPlan in
                DayPlan(date: cal.date(byAdding: .day, value: i, to: weekStart)!,
                        kind: i < 4 ? .lift : .rest,
                        title: i < 4 ? "Push day" : "Rest",
                        routineId: nil, generatedWorkout: nil)
            }
            let ss = (0..<4).map { i in
                makeSession(start: cal.date(byAdding: .day, value: i, to: weekStart)!
                    .addingTimeInterval(18 * 3_600))
            }
            snaps.append(WeekPlanSnapshot(
                weekStart: weekStart,
                plan: WeekPlan(days: days, generatedAt: weekStart, inputsHash: "arc"),
                actualSessionIDs: ss.map(\.id),
                capturedAt: weekStart.addingTimeInterval(7 * 86_400)))
            sessions += ss
        }
        sessionStore.savedSessions = sessions
        store.sessionStore = sessionStore
        store.pastPlans = snaps
        return store
    }

    private var testRoutineIds: Set<Int> { Set(TestWeek.routineIdBySlug.values) }

    func test_store_optedIn_storesTestWeekAndServesTests() {
        let store = makeStore()
        let plan = store.generate(from: storeMemory(optIn: true), today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .testWeek)
        XCTAssertTrue(store.isArcDeloadWeek)

        let testDays = plan.days.filter { $0.routineId.map(testRoutineIds.contains) == true }
        for d in testDays {
            XCTAssertEqual(d.kind, .lift, d.title)
            XCTAssertEqual(d.generatedWorkout?.exercises.first?.warmUpSets, WarmUpSet.standardRamp, d.title)
        }
        let lifts = testDays.compactMap(testedLift)
        XCTAssertEqual(lifts.count, testDays.count)
        XCTAssertEqual(lifts.count, Set(lifts).count, "a lift tested twice: \(lifts)")

        // Compare against the same week without the opt-in: its lift days
        // carry main lifts, so at least one day here is a test.
        let plain = makeStore().generate(from: storeMemory(optIn: false), today: monday(0))
        let plainHasMainLift = plain.days.contains { d in
            d.kind == .lift && d.generatedWorkout.map { TestWeek.lift(in: $0, excluding: []) != nil } == true
        }
        XCTAssertTrue(plainHasMainLift, "fixture's deload lift days carry no main lift")
        XCTAssertFalse(testDays.isEmpty)
    }

    /// Workout generator 1.14: the store passes the lifter's own trap bar
    /// answer. The fixture week carries no deadlift for a barbell owner, so
    /// these two cases use a hand-built plan.
    private func barbellOwnerStore(tag: String = #function) -> (store: PlanStore, memory: TrainingMemory) {
        let store = makeStore(tag: tag)
        store.sessionStore?.savedSessions.append(
            session(day(-4).addingTimeInterval(18 * 3_600), ["Trap Bar Deadlift"]))
        var m = storeMemory(optIn: true)
        m.equipment = [.barbell]
        return (store, m)
    }

    func test_applyTestWeek_barbellOwnerWithATrapBarLogGetsTheBarbellTest() {
        let (store, m) = barbellOwnerStore()
        let out = store.applyTestWeek(to: plan([liftDay(0, "A", ["Conventional Deadlift"])]),
                                      overrides: WeekOverrides(weekStart: monday(0)),
                                      memory: m, context: .empty, today: monday(0))
        XCTAssertEqual(out.days[0].routineId, TestWeek.routineIdBySlug[TestWeek.deadliftSlug])
        XCTAssertEqual(out.days[0].generatedWorkout?.exercises.first?.name, "Conventional Deadlift")
    }

    /// The same answer on the check-in path, where a sore day's deadlift test
    /// moves to a later deadlift day.
    func test_applyRecovery_movedDeadliftTestStaysTheBarbellOne() throws {
        var (store, m) = barbellOwnerStore()
        _ = store.generate(from: m, today: monday(0))
        store.plan = store.applyTestWeek(
            to: plan([liftDay(0, "Sore", ["Conventional Deadlift"]), liftDay(4, "Fresh", ["Conventional Deadlift"])]),
            overrides: WeekOverrides(weekStart: monday(0)), memory: m, context: .empty, today: monday(0))
        XCTAssertEqual(store.plan?.days.map(testedLift), [.deadlift, nil])

        m.soreness = [SorenessEntry(date: monday(0).addingTimeInterval(7 * 3_600),
                                    soreness: "high", areas: ["glutes", "hamstrings"])]
        store.applyRecovery(memory: m, today: monday(0))

        let after = try XCTUnwrap(store.plan)
        XCTAssertNil(testedLift(after.days[0]), "sore day still serves a test")
        XCTAssertEqual(after.days[1].routineId, TestWeek.routineIdBySlug[TestWeek.deadliftSlug])
        XCTAssertEqual(after.days[1].generatedWorkout?.exercises.first?.name, "Conventional Deadlift")
    }

    /// User model 3.6: the test build honors blocked muscles, so the squat
    /// test loses its squat when the legs are blocked and `apply` keeps the
    /// deload workout.
    func test_testWorkout_blockedLegsDropTheSquat() throws {
        let m = fullGymMemory()
        let id = try XCTUnwrap(TestWeek.routineIdBySlug["test-week-squat"])
        let open = try XCTUnwrap(TestWeek.workout(routineId: id, memory: m, context: .empty,
                                                  focus: .fullBodyA, profile: DemographicProfile.from(m)))
        XCTAssertTrue(open.exercises.contains { StrengthRateFit.mainLift(named: $0.name) == .squat })
        let sore = TestWeek.workout(routineId: id, memory: m, context: .empty, focus: .fullBodyA,
                                    profile: DemographicProfile.from(m),
                                    blockedBuckets: ["quads", "glutes", "hamstrings"])
        XCTAssertFalse(sore?.exercises.contains { StrengthRateFit.mainLift(named: $0.name) == .squat } == true)
    }

    /// User model 3.6: sore legs checked in after the week is built take the
    /// squat test off its day and serve that day's deload workout, the one an
    /// opted-out lifter gets from the same check-in. Other test days stay.
    func test_applyRecovery_soreLegsOnTheSquatDayServesItsDeloadWorkout() throws {
        let tested = makeStore()
        let week = tested.generate(from: storeMemory(optIn: true), today: monday(0))
        let squatDate = try XCTUnwrap(week.days.first { testedLift($0) == .squat }?.date,
                                      "fixture week serves no squat test")
        let plain = makeStore()
        _ = plain.generate(from: storeMemory(optIn: false), today: monday(0))

        func sore(_ optIn: Bool) -> TrainingMemory {
            var m = storeMemory(optIn: optIn)
            m.soreness = [SorenessEntry(date: cal.startOfDay(for: squatDate).addingTimeInterval(7 * 3_600),
                                        soreness: "high", areas: ["quads", "glutes", "hamstrings"])]
            return m
        }
        tested.applyRecovery(memory: sore(true), today: monday(0))
        plain.applyRecovery(memory: sore(false), today: monday(0))

        let after = try XCTUnwrap(tested.plan)
        let day = try XCTUnwrap(after.days.first { cal.isDate($0.date, inSameDayAs: squatDate) })
        let plainDay = try XCTUnwrap(plain.plan?.days.first { cal.isDate($0.date, inSameDayAs: squatDate) })
        XCTAssertNil(day.routineId, "squat test still served on sore legs: \(day.title)")
        XCTAssertFalse(day.generatedWorkout?.exercises.contains {
            StrengthRateFit.mainLift(named: $0.name) == .squat
        } == true)
        XCTAssertEqual(day.generatedWorkout?.exercises.map(\.exerciseId),
                       plainDay.generatedWorkout?.exercises.map(\.exerciseId))
        XCTAssertEqual(day.title, plainDay.title)

        // Test days the soreness does not reach keep their test.
        let otherTests = week.days.filter { testedLift($0) != nil && testedLift($0) != .squat
            && !cal.isDate($0.date, inSameDayAs: squatDate)
            && !cal.isDate($0.date, inSameDayAs: cal.date(byAdding: .day, value: 1, to: squatDate)!) }
        for d in otherTests {
            XCTAssertEqual(after.days.first { $0.id == d.id }?.routineId, d.routineId, d.title)
        }
    }

    /// User model 3.7: the squat test dropped by sore legs moves to the next
    /// lift day whose deload workout carries a squat. The sore day serves no
    /// test and each lift is tested at most once.
    /// Alpine skiing puts its one squat on the last lift day at any lift-day
    /// count, so no later squat day exists. Cycling carries a squat on two.
    private static let moveFixtureSport = "cycling"

    func test_applyRecovery_soreLegsMoveTheSquatTestToTheNextSquatDay() throws {
        let tested = makeStore()
        let week = tested.generate(from: storeMemory(optIn: true, sport: Self.moveFixtureSport), today: monday(0))
        let squatDay = try XCTUnwrap(week.days.first { testedLift($0) == .squat },
                                     "fixture week serves no squat test")
        let plainStore = makeStore()
        let plainWeek = plainStore.generate(from: storeMemory(optIn: false, sport: Self.moveFixtureSport), today: monday(0))
        let target = try XCTUnwrap(
            plainWeek.days.filter { d in
                d.kind == .lift && d.date > squatDay.date && d.routineId == nil
                    && d.generatedWorkout?.exercises.contains { StrengthRateFit.mainLift(named: $0.name) == .squat } == true
            }.min { $0.date < $1.date },
            "fixture has no later lift day whose deload workout carries a squat: \(plainWeek.days.map { "\($0.kind) \($0.generatedWorkout?.exercises.map(\.name) ?? [])" })")
        let targetWeekDay = try XCTUnwrap(week.days.first { cal.isDate($0.date, inSameDayAs: target.date) })
        XCTAssertNil(targetWeekDay.routineId.flatMap(TestWeek.lift(forRoutineId:)).flatMap { $0 == .squat ? $0 : nil },
                     "the target day already tests the squat")

        var m = storeMemory(optIn: true, sport: Self.moveFixtureSport)
        m.soreness = [SorenessEntry(date: cal.startOfDay(for: squatDay.date).addingTimeInterval(7 * 3_600),
                                    soreness: "high", areas: ["quads", "glutes", "hamstrings"])]
        tested.applyRecovery(memory: m, today: monday(0))

        let after = try XCTUnwrap(tested.plan)
        let sore = try XCTUnwrap(after.days.first { cal.isDate($0.date, inSameDayAs: squatDay.date) })
        XCTAssertNil(sore.routineId.flatMap(TestWeek.lift(forRoutineId:)), "sore day still serves a test")
        let moved = try XCTUnwrap(after.days.first { cal.isDate($0.date, inSameDayAs: target.date) })
        XCTAssertEqual(testedLift(moved), .squat, "squat test did not move to \(moved.title)")
        let lifts = after.days.compactMap(testedLift)
        XCTAssertEqual(lifts.count, Set(lifts).count, "a lift tested twice: \(lifts)")
    }

    /// User model 3.8: sore legs on the only back squat day move the squat
    /// test to a barbell front squat day that serves no other test. Ski
    /// mountaineering at 4 lift days has such a week in some blocks: leg lifts
    /// rotate by block (workout generator 3.7), so the fixture is the first
    /// phase week that tests the squat and has a front squat day with no test.
    /// Alpine's front squat day already serves the deadlift test, so it cannot
    /// host the squat test there.
    private func frontSquatFixture(optIn: Bool, weeksIntoPhase: Int) -> TrainingMemory {
        var m = storeMemory(optIn: optIn, sport: "ski-mountaineering")
        m.phaseStartedAt = monday(-weeksIntoPhase)
        return m
    }

    func test_applyRecovery_soreLegsMoveTheSquatTestToTheFrontSquatDay() throws {
        // The front squat day is two or more days later, past the soreness.
        func fixture(_ w: Int) -> (w: Int, store: PlanStore, week: WeekPlan, squatDay: DayPlan, target: DayPlan)? {
            let store = makeStore(tag: "front-squat-\(w)")
            let week = store.generate(from: frontSquatFixture(optIn: true, weeksIntoPhase: w), today: monday(0))
            guard let squatDay = week.days.first(where: { testedLift($0) == .squat }),
                  let clear = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: squatDay.date))
            else { return nil }
            let plain = makeStore(tag: "front-squat-plain-\(w)")
                .generate(from: frontSquatFixture(optIn: false, weeksIntoPhase: w), today: monday(0))
            let target = plain.days.first { d in
                d.kind == .lift && d.date >= clear
                    && d.generatedWorkout?.exercises.contains { TestWeek.isFrontSquat($0.name) } == true
                    && week.days.first { cal.isDate($0.date, inSameDayAs: d.date) }.map { testedLift($0) == nil } == true
            }
            return target.map { (w, store, week, squatDay, $0) }
        }
        let found = try XCTUnwrap((0..<32).lazy.compactMap(fixture).first,
                                  "no phase week tests the squat and has a free front squat day after it")
        let (w, tested, week, squatDay, target) = found
        let targetWeekDay = try XCTUnwrap(week.days.first { cal.isDate($0.date, inSameDayAs: target.date) })
        XCTAssertNil(testedLift(targetWeekDay), "the front squat day already serves a test")

        var m = frontSquatFixture(optIn: true, weeksIntoPhase: w)
        m.soreness = [SorenessEntry(date: cal.startOfDay(for: squatDay.date).addingTimeInterval(7 * 3_600),
                                    soreness: "high", areas: ["quads", "glutes", "hamstrings"])]
        tested.applyRecovery(memory: m, today: monday(0))

        let after = try XCTUnwrap(tested.plan)
        let sore = try XCTUnwrap(after.days.first { cal.isDate($0.date, inSameDayAs: squatDay.date) })
        XCTAssertNil(sore.routineId.flatMap(TestWeek.lift(forRoutineId:)), "sore day still serves a test")
        let moved = try XCTUnwrap(after.days.first { cal.isDate($0.date, inSameDayAs: target.date) })
        XCTAssertEqual(testedLift(moved), .squat, "squat test did not move to \(moved.title)")
        let lifts = after.days.compactMap(testedLift)
        XCTAssertEqual(lifts.count, Set(lifts).count, "a lift tested twice: \(lifts)")
    }

    /// User model 3.8: with a back squat day in the week, the squat test
    /// stays there and an earlier front squat day keeps its deload workout.
    func test_apply_backSquatDayWinsOverAnEarlierFrontSquatDay() {
        let week = plan([
            liftDay(0, "Front", ["Front Squat (Barbell)", "Barbell Bench Press"]),
            liftDay(3, "Back", ["Barbell Back Squat"]),
        ])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true, build: fakeBuild)
        XCTAssertEqual(testedLift(out.days[0]), .bench)
        XCTAssertEqual(testedLift(out.days[1]), .squat)
    }

    /// User model 3.8: a week whose only squat is a barbell front squat tests
    /// the squat there. Smith and dumbbell front squats do not host it.
    func test_apply_frontSquatDayHostsTheSquatTestWithNoBackSquatDay() {
        let week = plan([
            liftDay(0, "Smith", ["Smith Machine Front Squat"]),
            liftDay(1, "Dumbbell", ["Dumbbell Front Squat"]),
            liftDay(3, "Front", ["Front Squat (Barbell)", "Walking Lunge"]),
        ])
        let out = TestWeek.apply(to: week, overrides: WeekOverrides(weekStart: monday(0)),
                                 sessions: [], trapBarServable: true, build: fakeBuild)
        XCTAssertNil(testedLift(out.days[0]))
        XCTAssertNil(testedLift(out.days[1]))
        XCTAssertEqual(testedLift(out.days[2]), .squat)
    }

    func test_store_notOptedIn_appliesPlainDeload() {
        let store = makeStore()
        let plan = store.generate(from: storeMemory(optIn: false), today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .applied)
        XCTAssertTrue(store.isArcDeloadWeek)
        XCTAssertFalse(plan.days.contains { $0.routineId.map(testRoutineIds.contains) == true })
        XCTAssertFalse(plan.days.contains { $0.generatedWorkout?.authoredRoutineId.map(testRoutineIds.contains) == true })
    }

    func test_refinementCandidates_leaveOutEveryTestDay() {
        let store = makeStore()
        let plan = store.generate(from: storeMemory(optIn: true), today: monday(0))
        let testIdxs = Set(plan.days.indices.filter {
            plan.days[$0].generatedWorkout?.authoredRoutineId.map(testRoutineIds.contains) == true
        })
        XCTAssertFalse(testIdxs.isEmpty, "fixture serves no test day")

        let candidates = Set(store.refinementCandidates(in: plan).map(\.index))
        XCTAssertTrue(candidates.isDisjoint(with: testIdxs),
                      "test days offered to the LLM: \(candidates.intersection(testIdxs))")
    }

    func test_store_optInAfterTheWeekIsStoredChangesNothing() {
        let store = makeStore()
        _ = store.generate(from: storeMemory(optIn: false), today: monday(0))
        let plan = store.generate(from: storeMemory(optIn: true), today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .applied)
        XCTAssertFalse(plan.days.contains { $0.routineId.map(testRoutineIds.contains) == true })
    }

    func test_chooseArcDeload_testWeekFromAppliedServesTests() {
        let store = makeStore()
        _ = store.generate(from: storeMemory(optIn: false), today: monday(0))
        XCTAssertEqual(store.overrides.arcDeload, .applied)

        let optedIn = storeMemory(optIn: true)
        store.chooseArcDeload(.testWeek, memory: optedIn, today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .testWeek)
        XCTAssertTrue(store.isArcDeloadWeek)
        let testDays = store.plan?.days.filter { $0.routineId.map(testRoutineIds.contains) == true } ?? []
        XCTAssertFalse(testDays.isEmpty, "a test-week routine should sit on a main-lift day")
        XCTAssertTrue(testDays.allSatisfy { $0.kind == .lift })
    }

    func test_chooseArcDeload_appliedFromTestWeekServesNone() {
        let store = makeStore()
        let optedIn = storeMemory(optIn: true)
        _ = store.generate(from: optedIn, today: monday(0))
        XCTAssertEqual(store.overrides.arcDeload, .testWeek)

        store.chooseArcDeload(.applied, memory: optedIn, today: monday(0))

        XCTAssertEqual(store.overrides.arcDeload, .applied)
        XCTAssertTrue(store.isArcDeloadWeek)
        let plan = store.plan
        XCTAssertNotNil(plan)
        XCTAssertFalse(plan?.days.contains { $0.routineId.map(testRoutineIds.contains) == true } ?? true)
        XCTAssertFalse(plan?.days.contains { $0.generatedWorkout?.authoredRoutineId.map(testRoutineIds.contains) == true } ?? true)
    }

    // MARK: - Hosting a logged lift (workout generator 3.10)

    private func hostDay(_ offset: Int, _ title: String, _ names: [String] = ["Goblet Squat"],
                         focus: WorkoutFocus = .fullBodyA, written: Int? = nil) -> DayPlan {
        var d = liftDay(offset, title, names)
        d.generatedWorkout?.focus = focus
        d.generatedWorkout?.authoredRoutineId = written
        return d
    }

    private func served(_ days: [DayPlan], logged: [SavedSession],
                        overrides: WeekOverrides? = nil) -> [Lift?] {
        TestWeek.apply(to: plan(days), overrides: overrides ?? WeekOverrides(weekStart: monday(0)),
                       sessions: logged, trapBarServable: true, build: fakeBuild).days.map(testedLift)
    }

    func test_liftByTestExerciseId_coversEveryTest() {
        XCTAssertEqual(TestWeek.liftByTestExerciseId.count, TestWeek.routineIdBySlug.count)
        XCTAssertEqual(Set(TestWeek.liftByTestExerciseId.values), Set(TestWeek.hostOrder))
    }

    func test_apply_dayWithNoMainLiftHostsTheLoggedLift() {
        let days = [hostDay(0, "A"), hostDay(2, "B")]
        XCTAssertEqual(served(days, logged: [session(day(-5), ["Barbell Back Squat"])]), [.squat, nil])
        // Through an alias, as older history logged it.
        XCTAssertEqual(served(days, logged: [session(day(-5), ["Squat (Barbell)"])]), [.squat, nil])
        XCTAssertEqual(served(days, logged: []), [nil, nil])
    }

    func test_apply_onlyADoneTestLiftFromTheLastBlockIsHosted() {
        let days = [hostDay(0, "A")]
        XCTAssertEqual(served(days, logged: [session(day(-21), ["Barbell Back Squat"])]), [.squat])
        XCTAssertEqual(served(days, logged: [session(day(-22), ["Barbell Back Squat"])]), [nil], "older block")
        XCTAssertEqual(served(days, logged: [session(day(-5), ["Barbell Back Squat"], done: false)]), [nil], "not done")
        XCTAssertEqual(served(days, logged: [session(day(-5), ["Cossack Squat"])]), [nil], "another squat")
    }

    func test_apply_aServedMainLiftIsNotHostedAgain() {
        let days = [hostDay(0, "Free"), hostDay(3, "Squat day", ["Barbell Back Squat"])]
        XCTAssertEqual(served(days, logged: [session(day(-5), ["Barbell Back Squat"])]), [nil, .squat])
    }

    func test_apply_hostOrder_generatedThenSuitingFocusThenDate() {
        let squats = [session(day(-5), ["Barbell Back Squat"])]
        XCTAssertEqual(served([hostDay(0, "Written", focus: .legs, written: 90),
                               hostDay(1, "Upper", focus: .upper),
                               hostDay(3, "Lower", focus: .lower)], logged: squats), [nil, nil, .squat])
        XCTAssertEqual(served([hostDay(0, "Written", focus: .legs, written: 90),
                               hostDay(1, "Upper", focus: .upper)], logged: squats), [nil, .squat])
        XCTAssertEqual(served([hostDay(0, "Written push", focus: .push, written: 90),
                               hostDay(1, "Written legs", focus: .legs, written: 90)], logged: squats), [nil, .squat])
    }

    func test_apply_atMostOneWrittenDayGivesWay() {
        let logged = [session(day(-5), ["Barbell Back Squat", "Barbell Bench Press", "Conventional Deadlift"])]
        let out = served([hostDay(0, "W1", written: 90), hostDay(2, "W2", written: 90), hostDay(4, "W3", written: 90)],
                         logged: logged)
        XCTAssertEqual(out, [.squat, nil, nil])
    }

    func test_apply_pinnedAndEmptyDaysDoNotHost() {
        var overrides = WeekOverrides(weekStart: monday(0))
        overrides.dayOverrides[day(0)] = .lift(routineId: 325)
        overrides.customRoutineByDate[day(1)] = "custom-1"
        let out = served([hostDay(0, "Picked"), hostDay(1, "Saved"), hostDay(2, "No fit", []), hostDay(4, "Free")],
                         logged: [session(day(-5), ["Barbell Back Squat"])], overrides: overrides)
        XCTAssertEqual(out, [nil, nil, nil, .squat])
    }

    private func swimmer(optIn: Bool, weeksIntoPhase w: Int) -> TrainingMemory {
        var m = storeMemory(optIn: optIn, sport: "swimming")
        m.phaseStartedAt = monday(-w)
        return m
    }

    private func swimStore(_ tag: String, squats: Bool) -> PlanStore {
        let store = makeStore(tag: tag)
        if squats {
            store.sessionStore?.savedSessions += [-18, -11, -4].map {
                session(day($0).addingTimeInterval(18 * 3_600), ["Barbell Back Squat"])
            }
        }
        return store
    }

    func test_store_swimmerWithLoggedSquatsTestsTheSquatInEveryBlock() {
        for w in 0..<32 {   // 8 blocks
            let week = swimStore("swim-\(w)", squats: true)
                .generate(from: swimmer(optIn: true, weeksIntoPhase: w), today: monday(0))
            let lifts = week.days.compactMap(testedLift)
            XCTAssertEqual(lifts.filter { $0 == .squat }.count, 1, "week \(w): \(lifts)")
            XCTAssertEqual(lifts.count, Set(lifts).count, "week \(w): \(lifts)")
        }
    }

    /// With no logged main lift, a test sits only on a day whose plain deload
    /// workout carries that lift, as before 3.10.
    func test_store_swimmerWithNoSquatHistoryIsUnchanged() {
        for w in 0..<32 {
            let week = swimStore("swim-none-\(w)", squats: false)
                .generate(from: swimmer(optIn: true, weeksIntoPhase: w), today: monday(0))
            let plain = swimStore("swim-plain-\(w)", squats: false)
                .generate(from: swimmer(optIn: false, weeksIntoPhase: w), today: monday(0))
            XCTAssertEqual(week.days.count, plain.days.count)
            for (d, p) in zip(week.days, plain.days) {
                if let lift = testedLift(d) {
                    XCTAssertTrue(p.generatedWorkout?.exercises.contains {
                        StrengthRateFit.mainLift(named: $0.name) == lift } == true, "week \(w) \(p.title)")
                } else {
                    XCTAssertEqual(d.generatedWorkout?.exercises.map(\.exerciseId),
                                   p.generatedWorkout?.exercises.map(\.exerciseId), "week \(w)")
                }
            }
        }
    }

    /// Sore legs on the host day take the test off it and bring back the
    /// workout an opted-out swimmer has there.
    func test_applyRecovery_soreLegsOnTheHostDayBringItsWorkoutBack() throws {
        let tested = swimStore("swim-sore", squats: true)
        let week = tested.generate(from: swimmer(optIn: true, weeksIntoPhase: 0), today: monday(0))
        let host = try XCTUnwrap(week.days.first { testedLift($0) == .squat })
        let plain = swimStore("swim-sore-plain", squats: true)
        _ = plain.generate(from: swimmer(optIn: false, weeksIntoPhase: 0), today: monday(0))
        func sore(_ optIn: Bool) -> TrainingMemory {
            var m = swimmer(optIn: optIn, weeksIntoPhase: 0)
            m.soreness = [SorenessEntry(date: cal.startOfDay(for: host.date).addingTimeInterval(7 * 3_600),
                                        soreness: "high", areas: ["quads", "glutes", "hamstrings"])]
            return m
        }
        tested.applyRecovery(memory: sore(true), today: monday(0))
        plain.applyRecovery(memory: sore(false), today: monday(0))
        let after = try XCTUnwrap(tested.plan?.days.first { $0.id == host.id })
        let expected = try XCTUnwrap(plain.plan?.days.first { cal.isDate($0.date, inSameDayAs: host.date) })
        XCTAssertNil(testedLift(after))
        XCTAssertEqual(after.generatedWorkout?.exercises.map(\.exerciseId),
                       expected.generatedWorkout?.exercises.map(\.exerciseId))
        let lifts = try XCTUnwrap(tested.plan).days.compactMap(testedLift)
        XCTAssertEqual(lifts.count, Set(lifts).count)
    }

    // MARK: - TrainingMemory

    func test_trainingMemory_oldPayloadDecodesOptedOut() throws {
        var m = TrainingMemory()
        m.testWeeksOptIn = true
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as? [String: Any])
        XCTAssertEqual(json["testWeeksOptIn"] as? Bool, true)
        json.removeValue(forKey: "testWeeksOptIn")
        let old = try JSONSerialization.data(withJSONObject: json)
        XCTAssertFalse(try JSONDecoder().decode(TrainingMemory.self, from: old).testWeeksOptIn)

        let roundTrip = try JSONDecoder().decode(TrainingMemory.self, from: JSONEncoder().encode(m))
        XCTAssertTrue(roundTrip.testWeeksOptIn)
    }
}
