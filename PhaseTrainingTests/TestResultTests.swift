// TestResultTests.swift — test-week results are kept, and the lift trend
// weights a test day's top set double (user model 3.4).

import XCTest
@testable import PhaseTraining

final class TestResultTests: XCTestCase {

    private let monday = Date(timeIntervalSince1970: 1_759_104_000) // 2025-09-29, a Monday UTC
    private let day: TimeInterval = 86_400
    private let squatTestId = 9_001
    private let benchTestId = 9_002

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }

    private func at(_ dayIndex: Int, hour: Double = 17) -> Date {
        monday.addingTimeInterval(Double(dayIndex) * day + hour * 3600)
    }

    private func liftFor(_ id: Int) -> StrengthStandards.CanonicalLift? {
        [squatTestId: .squat, benchTestId: .bench][id]
    }

    // MARK: - Fixtures

    private func gex(_ id: String, _ name: String, sets: Int) -> GeneratedExercise {
        GeneratedExercise(id: id, exerciseId: abs(id.hashValue % 10_000), name: name,
                          pattern: nil, isCompound: true, sets: sets, reps: "3", restSeconds: 180)
    }

    /// The test routine as planned: a squat with three sets and a row.
    private var testWorkout: GeneratedWorkout {
        GeneratedWorkout(title: "Squat test", summary: "test",
                         exercises: [gex("a", "Barbell Back Squat", sets: 3), gex("b", "Barbell Row", sets: 2)],
                         estimatedMinutes: 50, provenance: "test")
    }

    private func planDay(_ date: Date, routineId: Int?) -> DayPlan {
        DayPlan(date: Calendar.current.startOfDay(for: date), kind: .lift, title: "Squat test",
                routineId: routineId, generatedWorkout: testWorkout, generatedReason: "test")
    }

    private func logSet(_ weight: String, _ reps: String) -> LoggedSet {
        LoggedSet(num: 1, weight: weight, reps: reps, rpe: "", done: true)
    }

    /// Squat top sets 275x3 (e1RM 302.5) and 285x2 (e1RM 304), a heavier row
    /// that is not the tested lift, all logged against the planned rows.
    private func testSession(_ start: Date) -> SavedSession {
        let squat = LoggedExercise(id: "gex-a", name: "Barbell Back Squat", type: nil, unit: "lbs",
                                   targetSets: 3, targetReps: 3, rest: 180,
                                   sets: [logSet("225", "3"), logSet("275", "3"), logSet("285", "2")], prevSets: [])
        let row = LoggedExercise(id: "gex-b", name: "Barbell Row", type: nil, unit: "lbs",
                                 targetSets: 2, targetReps: 5, rest: 120,
                                 sets: [logSet("315", "5"), logSet("315", "5")], prevSets: [])
        return SavedSession(templateId: "gen-x", name: "Squat test", category: "Generated", startTime: start,
                            exercises: [squat, row], feel: nil, note: nil,
                            endTime: start.addingTimeInterval(3600), duration: 3600)
    }

    private func outcome(_ session: SavedSession, routineId: Int?,
                         displaced: DisplacedPlan? = nil) -> DayOutcome {
        DayOutcome.derive(session: session, plannedDay: planDay(session.startTime, routineId: routineId),
                          displaced: displaced, abandoned: false, targetMinutes: 60, now: session.startTime)
    }

    private func record(_ session: SavedSession, routineId: Int?, displaced: DisplacedPlan? = nil,
                        predictions: [FrozenLiftPrediction] = [],
                        existing: [TestResult] = []) -> [TestResult] {
        TestResults.record(session: session, outcome: outcome(session, routineId: routineId, displaced: displaced),
                           predictions: predictions, existing: existing, liftForRoutineId: liftFor)
    }

    // MARK: - Record

    func test_asPlannedTestSession_writesOneResultFromTheTopSet() throws {
        let session = testSession(at(3))
        XCTAssertEqual(outcome(session, routineId: squatTestId).kind, .asPlanned)
        let results = record(session, routineId: squatTestId)
        XCTAssertEqual(results.count, 1)
        let r = try XCTUnwrap(results.first)
        XCTAssertEqual(r.lift, .squat)
        XCTAssertEqual(r.weight, 285)
        XCTAssertEqual(r.reps, 2)
        XCTAssertEqual(r.e1RM, StrengthStandards.epley1RM(weight: 285, reps: 2), accuracy: 1e-9)
        let squatE1RMs = TwinInputs.sets(from: [session])
            .filter { StrengthRateFit.mainLift(named: $0.exercise) == .squat }.map(\.e1RM)
        XCTAssertEqual(r.e1RM, try XCTUnwrap(squatE1RMs.max()), accuracy: 1e-9, "the highest squat e1RM")
        XCTAssertEqual(r.date, session.startTime)
        XCTAssertEqual(r.sessionId, session.id)
        XCTAssertNil(r.predicted, "no prediction was frozen")
    }

    func test_modifiedTestSession_writesAResult() {
        var session = testSession(at(3))
        session.exercises.removeLast()
        XCTAssertEqual(outcome(session, routineId: squatTestId).kind, .modified)
        XCTAssertEqual(record(session, routineId: squatTestId).map(\.lift), [.squat])
    }

    func test_topSetTie_goesToTheHeavierWeight() throws {
        // Epley: 300x1 and 200x15 both read exactly 300.
        XCTAssertEqual(StrengthStandards.epley1RM(weight: 300, reps: 1),
                       StrengthStandards.epley1RM(weight: 200, reps: 15))
        for order in [[logSet("300", "1"), logSet("200", "15")], [logSet("200", "15"), logSet("300", "1")]] {
            var session = testSession(at(3))
            session.exercises[0].sets = order
            let r = try XCTUnwrap(record(session, routineId: squatTestId).first)
            XCTAssertEqual(r.weight, 300)
            XCTAssertEqual(r.reps, 1)
        }
    }

    func test_predicted_isTheLatestEarlierFrozenLineReadAtTheSessionDate() throws {
        let session = testSession(at(3))
        let older = FrozenLiftPrediction(lift: .squat, frozenAt: at(-7, hour: 8), mid: 250, low: 240,
                                         high: 260, lastValue: 245, slopePerDay: 1)
        let latest = FrozenLiftPrediction(lift: .squat, frozenAt: at(0, hour: 8), mid: 290, low: 280,
                                          high: 300, lastValue: 285, slopePerDay: 0.5)
        let later = FrozenLiftPrediction(lift: .squat, frozenAt: at(4, hour: 8), mid: 400, low: 390,
                                         high: 410, lastValue: 395, slopePerDay: 0)
        let bench = FrozenLiftPrediction(lift: .bench, frozenAt: at(2, hour: 8), mid: 200, low: 190,
                                         high: 210, lastValue: 195, slopePerDay: 0)
        let r = try XCTUnwrap(record(session, routineId: squatTestId,
                                     predictions: [bench, later, older, latest]).first)
        let days = session.startTime.timeIntervalSince(latest.frozenAt) / day
        XCTAssertEqual(try XCTUnwrap(r.predicted), 290 + 0.5 * days, accuracy: 1e-9)

        let preSlope = FrozenLiftPrediction(lift: .squat, frozenAt: at(0, hour: 8), mid: 290, low: 280,
                                            high: 300, lastValue: 285)
        let flat = try XCTUnwrap(record(session, routineId: squatTestId, predictions: [preSlope]).first)
        XCTAssertEqual(try XCTUnwrap(flat.predicted), 290, accuracy: 1e-9, "a nil slope reads 0")
    }

    func test_predicted_isNilWithOnlyLaterOrOtherLiftPredictions() throws {
        let session = testSession(at(3))
        let later = FrozenLiftPrediction(lift: .squat, frozenAt: at(4, hour: 8), mid: 400, low: 390,
                                         high: 410, lastValue: 395, slopePerDay: 0)
        let bench = FrozenLiftPrediction(lift: .bench, frozenAt: at(0, hour: 8), mid: 200, low: 190,
                                         high: 210, lastValue: 195, slopePerDay: 0)
        let r = try XCTUnwrap(record(session, routineId: squatTestId, predictions: [later, bench]).first)
        XCTAssertNil(r.predicted)
    }

    func test_switchedDay_writesNothing() {
        let session = testSession(at(3))
        let displaced = DisplacedPlan(kind: .lift, title: "Squat test", workout: testWorkout,
                                      reason: nil, routineId: squatTestId)
        let o = outcome(session, routineId: squatTestId, displaced: displaced)
        XCTAssertEqual(o.kind, .switched)
        XCTAssertEqual(o.plannedRoutineId, squatTestId, "the displaced test routine is still the planned one")
        XCTAssertTrue(record(session, routineId: squatTestId, displaced: displaced).isEmpty)
    }

    func test_nonTestRoutineAndNoRoutine_writeNothing() {
        let session = testSession(at(3))
        XCTAssertTrue(record(session, routineId: 12).isEmpty)
        XCTAssertTrue(record(session, routineId: nil).isEmpty)
    }

    func test_testWithoutALoadedSetOfItsLift_writesNothing() {
        var session = testSession(at(3))
        session.exercises[0].sets = [logSet("0", "3"), logSet("", "3")]
        XCTAssertTrue(record(session, routineId: squatTestId).isEmpty)
    }

    func test_reRecordingTheSameSession_leavesOneResult_andKeepsOthers() throws {
        let other = TestResult(lift: .bench, date: at(1), weight: 200, reps: 3, e1RM: 220, sessionId: at(1).timeIntervalSince1970)
        let legacy = TestResult(lift: .ohp, date: at(0), weight: 100, reps: 3, e1RM: 110)
        let session = testSession(at(3))
        let first = record(session, routineId: squatTestId, existing: [other, legacy])
        XCTAssertEqual(first.count, 3)
        let firstId = try XCTUnwrap(first.first { $0.sessionId == session.id }).id

        var edited = session
        edited.exercises[0].sets = [logSet("295", "2")]
        let again = record(edited, routineId: squatTestId, existing: first)
        XCTAssertEqual(again.filter { $0.sessionId == session.id }.count, 1)
        XCTAssertEqual(again.count, 3)
        let replaced = try XCTUnwrap(again.first { $0.sessionId == session.id })
        XCTAssertEqual(replaced.weight, 295)
        XCTAssertNotEqual(replaced.id, firstId)
        XCTAssertTrue(again.contains(other))
        XCTAssertTrue(again.contains(legacy))
    }

    // MARK: - Codable

    func test_payloadWithoutPredictedOrSessionId_decodes() throws {
        let suite = "TestResultTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let json = """
        [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","lift":"bench","date":1759219200,
          "weight":100,"reps":3,"e1RM":110}]
        """
        defaults.set(Data(json.utf8), forKey: UserModelStore.testResultsKey)
        let r = try XCTUnwrap(UserModelStore(defaults: defaults).testResults.first, "an old payload must decode")
        XCTAssertEqual(r.lift, .bench)
        XCTAssertEqual(r.e1RM, 110)
        XCTAssertNil(r.sessionId)
        XCTAssertNil(r.predicted)

        let full = TestResult(lift: .squat, date: at(3), weight: 285, reps: 2, e1RM: 304,
                              sessionId: at(3).timeIntervalSince1970, predicted: 301.5)
        UserModelStore(defaults: defaults).testResults = [full]
        XCTAssertEqual(UserModelStore(defaults: defaults).testResults, [full])
    }

    // MARK: - TestWeek routine lookup

    func test_liftForRoutineId_invertsTheTestRoutineSlugs() throws {
        XCTAssertFalse(TestWeek.routineIdBySlug.isEmpty, "coach.db must carry the test-week routines")
        for (slug, id) in TestWeek.routineIdBySlug {
            let lift = TestWeek.lift(forRoutineId: id)
            if slug == TestWeek.deadliftSlug || slug == TestWeek.trapBarDeadliftSlug {
                XCTAssertEqual(lift, .deadlift, slug)
            } else if let expected = TestWeek.routineSlugs.first(where: { $0.value == slug })?.key {
                XCTAssertEqual(lift, expected, slug)
            } else {
                XCTAssertNil(lift, slug)
            }
        }
        for lift in [StrengthStandards.CanonicalLift.squat, .bench, .ohp] {
            let id = try XCTUnwrap(TestWeek.routineIdBySlug[try XCTUnwrap(TestWeek.routineSlugs[lift])])
            XCTAssertEqual(TestWeek.lift(forRoutineId: id), lift)
        }
        let nonTest = try XCTUnwrap((1...10_000).first { !TestWeek.routineIdBySlug.values.contains($0) })
        XCTAssertNil(TestWeek.lift(forRoutineId: nonTest))
    }

    // MARK: - Lift trend weighting

    /// Weekly squat top sets on weeks 1...8, a rising line with week 5 off it.
    private var observations: [StrengthObservation] {
        (1...8).map { week in
            StrengthObservation(lift: .squat, date: at(7 * week),
                                e1RM: 250 + 2.5 * Double(week) + (week == 5 ? 12 : 0) + (week % 2 == 0 ? 1.5 : -1.5))
        }
    }

    func test_testDayObservation_countsTwice() throws {
        let obs = observations
        let tested = obs[4]
        let result = TestResult(lift: .squat, date: tested.date.addingTimeInterval(-3600), weight: 270, reps: 3,
                                e1RM: tested.e1RM)
        let predictAt = at(7 * 9)

        let weighted = try XCTUnwrap(LiftTrend(observations: obs, testResults: [result], calendar: utc)
            .predict(lift: .squat, at: predictAt))
        let doubled = try XCTUnwrap(LiftTrend(observations: obs + [tested], calendar: utc)
            .predict(lift: .squat, at: predictAt))
        let plain = try XCTUnwrap(LiftTrend(observations: obs, calendar: utc).predict(lift: .squat, at: predictAt))

        XCTAssertEqual(weighted.mid, doubled.mid, accuracy: 1e-9)
        XCTAssertEqual(weighted.slopePerDay, doubled.slopePerDay, accuracy: 1e-9)
        XCTAssertGreaterThan(abs(weighted.mid - plain.mid), 1e-6, "the test day moves the line")
        XCTAssertEqual(weighted.points, plain.points, "weighting adds no points")
        XCTAssertTrue(weighted.low <= weighted.mid && weighted.mid <= weighted.high)
    }

    func test_testResultOfAnotherLiftOrDay_changesNothing() throws {
        let obs = observations
        let predictAt = at(7 * 9)
        let plain = try XCTUnwrap(LiftTrend(observations: obs, calendar: utc).predict(lift: .squat, at: predictAt))
        let bench = TestResult(lift: .bench, date: obs[4].date, weight: 200, reps: 3, e1RM: 220)
        let otherDay = TestResult(lift: .squat, date: obs[4].date.addingTimeInterval(day), weight: 270, reps: 3,
                                  e1RM: 297)
        let afterPrediction = TestResult(lift: .squat, date: predictAt.addingTimeInterval(day), weight: 270,
                                         reps: 3, e1RM: 297)
        let other = try XCTUnwrap(LiftTrend(observations: obs, testResults: [bench, otherDay, afterPrediction],
                                            calendar: utc).predict(lift: .squat, at: predictAt))
        XCTAssertEqual(other.mid, plain.mid, accuracy: 1e-12)
        XCTAssertEqual(other.slopePerDay, plain.slopePerDay, accuracy: 1e-12)
    }

    func test_setsInitAndFreeze_weightTheTestDay() throws {
        let sets = observations.map {
            LoadSet(date: $0.date, exercise: "Barbell Back Squat", weight: $0.e1RM, reps: 1)
        }
        let tested = sets[4]
        let result = TestResult(lift: .squat, date: tested.date, weight: tested.weight, reps: 1, e1RM: tested.e1RM)
        let predictAt = at(7 * 9)
        let plain = try XCTUnwrap(LiftTrend(sets: sets, calendar: utc).predict(lift: .squat, at: predictAt))
        let obs = StrengthRateFit.weeklyTopSets(sets: sets, calendar: utc)
        let viaObservations = try XCTUnwrap(LiftTrend(observations: obs + [obs[4]], calendar: utc)
            .predict(lift: .squat, at: predictAt))
        let weighted = try XCTUnwrap(LiftTrend(sets: sets, calendar: utc, testResults: [result])
            .predict(lift: .squat, at: predictAt))
        XCTAssertEqual(weighted.mid, viaObservations.mid, accuracy: 1e-9)
        XCTAssertEqual(weighted.slopePerDay, viaObservations.slopePerDay, accuracy: 1e-9)
        XCTAssertGreaterThan(abs(weighted.mid - plain.mid), 1e-6)

        let never: (Date) -> Bool = { _ in false }
        let frozen = try XCTUnwrap(LiftTrendPredictions.freeze([], sets: sets, now: predictAt, isExcluded: never,
                                                               calendar: utc, testResults: [result]).first)
        XCTAssertEqual(frozen.mid, weighted.mid, accuracy: 1e-9)
        let unweighted = try XCTUnwrap(LiftTrendPredictions.freeze([], sets: sets, now: predictAt,
                                                                   isExcluded: never, calendar: utc).first)
        XCTAssertGreaterThan(abs(frozen.mid - unweighted.mid), 1e-6)
    }

    // MARK: - Wiring

    func test_recordOutcome_onATestDay_writesTheResultToTheStore() throws {
        let suite = "TestResultTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let squatSlug = try XCTUnwrap(TestWeek.routineSlugs[.squat])
        let routineId = try XCTUnwrap(TestWeek.routineIdBySlug[squatSlug])

        let now = Date()
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        let session = testSession(start.addingTimeInterval(9 * 3600))
        let store = PlanStore(defaults: defaults, today: now)
        store.importedSetsProvider = { [] }
        store.plan = WeekPlan(days: (0..<7).map { i in
            let date = cal.date(byAdding: .day, value: i, to: start) ?? start
            return i == 0 ? planDay(date, routineId: routineId)
                : DayPlan(date: date, kind: .rest, title: "Rest", routineId: nil, generatedWorkout: nil)
        }, generatedAt: start, inputsHash: "fixture")

        let frozen = FrozenLiftPrediction(lift: .squat, frozenAt: start.addingTimeInterval(-day), mid: 300,
                                          low: 290, high: 310, lastValue: 298, slopePerDay: 0.25)
        UserModelStore(defaults: defaults).predictions = [frozen]

        store.recordOutcome(for: session, abandoned: false, now: session.startTime.addingTimeInterval(3600))
        XCTAssertEqual(store.dayOutcomes.first?.kind, .asPlanned)
        let results = UserModelStore(defaults: defaults).testResults
        XCTAssertEqual(results.count, 1)
        let r = try XCTUnwrap(results.first)
        XCTAssertEqual(r.lift, .squat)
        XCTAssertEqual(r.weight, 285)
        XCTAssertEqual(r.sessionId, session.id)
        let days = session.startTime.timeIntervalSince(frozen.frozenAt) / day
        XCTAssertEqual(try XCTUnwrap(r.predicted), 300 + 0.25 * days, accuracy: 1e-9)

        store.recordOutcome(for: session, abandoned: false, now: session.startTime.addingTimeInterval(7200))
        XCTAssertEqual(UserModelStore(defaults: defaults).testResults.count, 1, "a re-record replaces")
    }
}
