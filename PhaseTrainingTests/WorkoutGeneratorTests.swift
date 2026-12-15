import XCTest
@testable import PhaseTraining

/// Hits CoachDatabase.shared which loads the bundled coach.db (789 exercises,
/// 1730 substitution pairs, full movement_patterns table). Test bundle ships
/// the same coach.db as the app, so these are end-to-end.
final class WorkoutGeneratorTests: XCTestCase {

    // MARK: - Day-type rotation

    func test_oneLiftPerWeek_isFullBodyA() {
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 0, totalLifts: 1), .fullBodyA)
    }

    func test_twoLiftsPerWeek_alternatesFullBody() {
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 0, totalLifts: 2), .fullBodyA)
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 1, totalLifts: 2), .fullBodyB)
    }

    func test_threeLiftsPerWeek_isPushPullLegs() {
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 0, totalLifts: 3), .push)
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 1, totalLifts: 3), .pull)
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 2, totalLifts: 3), .legs)
    }

    func test_fourLiftsPerWeek_isUpperLowerSplit() {
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 0, totalLifts: 4), .upper)
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 1, totalLifts: 4), .lower)
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 2, totalLifts: 4), .upper)
        XCTAssertEqual(WorkoutFocus.lift(liftIndex: 3, totalLifts: 4), .lower)
    }

    // MARK: - Generated content

    // MARK: - Superset structure (D4)

    func test_supersetGroup_propagatesToTemplate() {
        let gex = GeneratedExercise(
            id: "t-1", exerciseId: 1, name: "Test", isCompound: false,
            sets: 3, reps: "8-12", restSeconds: 60, supersetGroup: 7)
        let workout = GeneratedWorkout(
            title: "T", summary: "", exercises: [gex],
            estimatedMinutes: 10, provenance: "")
        let template = workout.toWorkoutTemplate(id: "t")
        XCTAssertEqual(template.exercises.first?.supersetGroup, 7,
                       "supersetGroup must survive the GeneratedWorkout → WorkoutTemplate bridge")
    }

    // MARK: - Rest differentiation (eval-rig Q7)

    // MARK: - Profile-driven prescription

    /// T2.2 — 70+ programming is differentiated from 55+: lower max session
    /// minutes and more recovery days between lifts. Pre-fix both age bands
    /// resolved to the same magazineBodybuilding era with identical volume caps.
    func test_age70_differentiatesFrom55() {
        func profile(age: Int) -> DemographicProfile {
            var m = TrainingMemory()
            m.experience = .intermediate
            m.equipment = [.fullGym]
            m.age = age
            return DemographicProfile.from(m)
        }
        let p55 = profile(age: 55)
        let p70 = profile(age: 70)

        XCTAssertLessThan(p70.recommendedSessionMinutes.upperBound,
                          p55.recommendedSessionMinutes.upperBound,
            "70+ max session minutes (\(p70.recommendedSessionMinutes.upperBound)) should be below 55+ (\(p55.recommendedSessionMinutes.upperBound))")
        XCTAssertGreaterThan(p70.minRecoveryDaysBetweenLifts,
                             p55.minRecoveryDaysBetweenLifts,
            "70+ recovery days (\(p70.minRecoveryDaysBetweenLifts)) should exceed 55+ (\(p55.minRecoveryDaysBetweenLifts))")
    }

    // MARK: - Equipment + constraint filters

    // MARK: - Determinism

    // MARK: - T1.2 time/distance prescriptions survive a refresh

    /// Wall Sit is stored as "30-60 sec" in coach.db. A refreshed custom day
    /// must keep the duration: an isometric prescribed in reps is the global
    /// "isometrics in reps" smell.
    func test_prescribeRefresh_preservesTimeBasedReps() throws {
        let wallSit = CoachDatabase.shared.listExercises(search: "Wall Sit").first { $0.name == "Wall Sit" }
        try XCTSkipIf(wallSit == nil, "Wall Sit not in coach.db")
        var m = TrainingMemory()
        m.experience = .intermediate
        let rx = SportSeasonGenerator.prescribeRefresh(
            wallSit!, slotIdx: 2, focus: .legs, athlete: .from(m), strategy: .auto)
        XCTAssertTrue(rx.reps.lowercased().contains("sec"),
            "Time-based Wall Sit should keep its duration prescription; got reps='\(rx.reps)'")
    }

    // MARK: - T1.5 beginner intensity guardrail

    /// A beginner's refreshed lead compound is RPE-capped (<= 7) and rep-
    /// floored (>= 6); an intermediate keeps RPE 8 work.
    func test_prescribeRefresh_beginnerCapsRpeAndFloorsReps() throws {
        let bench = CoachDatabase.shared.listExercises(search: "Bench Press").first { $0.isCompound }
        try XCTSkipIf(bench == nil, "No compound Bench Press in coach.db")
        func rx(_ level: ExperienceLevel) -> GeneratedExercise {
            var m = TrainingMemory()
            m.experience = level
            m.defaultSeason = .offSeason
            return SportSeasonGenerator.prescribeRefresh(
                bench!, slotIdx: 0, focus: .push, athlete: .from(m), strategy: .auto)
        }
        let beginner = rx(.beginner)
        let lowReps = beginner.reps.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.first
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(lowReps, "numeric reps expected"), 6,
            "beginner lead reps should floor at 6; got '\(beginner.reps)'")
        let rpeBeg = beginner.rpe ?? ""
        XCTAssertFalse(rpeBeg.contains("8") || rpeBeg.contains("9"),
            "beginner RPE should cap <= 7; got '\(rpeBeg)'")
        XCTAssertTrue((rx(.intermediate).rpe ?? "").contains("8"),
            "intermediate RPE should retain 8 work; got '\(rx(.intermediate).rpe ?? "nil")'")
    }

    // MARK: - T1.7 dislike by equipment tag, not just name

    // MARK: - T1.1 bodyweight degradation floor

    // MARK: - Stagnation swap

    /// Find a catalog exercise with NO same-pattern curated substitute (the
    /// ~70% uncovered case) whose pattern pool still contains another
    /// exercise sharing a primary muscle — the fixture for the fallback
    /// tests. Scans for data presence per the test-by-coverage skill.
    private func fallbackFixture() throws -> (orig: Exercise, pattern: String, pool: [Exercise]) {
        for p in ["horizontal-push", "squat", "horizontal-pull", "hip-hinge", "vertical-push", "vertical-pull", "elbow-flexion", "elbow-extension"] {
            let pool = CoachDatabase.shared.exercises(matchingPattern: p)
            for e in pool {
                let hasSamePatternSub = CoachDatabase.shared.substitutes(forExerciseId: e.id).contains { s in
                    s.exercise.id != e.id
                        && Set(CoachDatabase.shared.patternsForExercise(s.exercise.id)).contains(p)
                }
                if hasSamePatternSub { continue }
                let primaries = Set(CoachDatabase.shared.musclesForExercise(e.id)
                    .filter { $0.role == "primary" }.map(\.slug))
                guard !primaries.isEmpty else { continue }
                let hasOverlapPeer = pool.contains { c in
                    c.id != e.id && !Set(CoachDatabase.shared.musclesForExercise(c.id)
                        .filter { $0.role == "primary" }.map(\.slug)).isDisjoint(with: primaries)
                }
                if hasOverlapPeer { return (e, p, pool) }
            }
        }
        throw XCTSkip("no catalog exercise without a curated same-pattern substitute has a muscle-overlap peer")
    }

    // MARK: - Duration budget

    // MARK: - Progressive overload step-up

    /// The step-up with no rep mapping (non-numeric band): prior x1.025 on
    /// the 2.5 lb isolation grid, never below the prior. Light loads still
    /// progress (95 -> 97.5); under ~50 lb the step rounds away (30 -> 30).
    func test_loadRule_stepUpProgressesMidLoadsNotMicroLoads() {
        func up(_ w: Double) -> LoadRule.Target? {
            LoadRule.target(prior: PriorBest(weight: w, reps: 5, date: Date()), last: nil,
                            adjustment: .neutral, targetReps: nil, exerciseName: "Lateral Raise",
                            typicalStepLb: nil, unit: "lb")
        }
        XCTAssertEqual(up(65), .load(value: 67.5, decision: .stepUp))    // 66.6
        XCTAssertEqual(up(95), .load(value: 97.5, decision: .stepUp))    // 97.4
        XCTAssertEqual(up(135), .load(value: 137.5, decision: .stepUp))  // 138.4
        XCTAssertEqual(up(225), .load(value: 230, decision: .stepUp))    // 230.6
        XCTAssertEqual(up(30), .load(value: 30, decision: .stepUp))      // 30.75
    }

    /// T2.1 — bodyweight movements (priorBest.weight == 0) progress by REPS, not
    /// load: the hint reads "target: N+1 reps", never a pound figure. (Pre-fix
    /// the load path ran off a 0 prior weight and produced no useful target.)
    func test_progressiveOverloadHint_bodyweightProgressesByReps() throws {
        let ex = try XCTUnwrap(
            CoachDatabase.shared.exercises(matchingPattern: "horizontal-push").first,
            "need any catalog exercise to key the hint")
        var ctx = GeneratorContext.empty
        ctx.priorBest[ex.name.lowercased()] = PriorBest(weight: 0, reps: 12, date: Date())
        let hint = WorkoutGenerator.progressiveOverloadHint(
            for: ex, context: ctx, memory: TrainingMemory(), prescribedReps: "8-12")
        XCTAssertEqual(hint, "target: 13 reps",
            "bodyweight prior (0 lb × 12) should target one more rep, got \(String(describing: hint))")
    }

    // MARK: - Sore-area exclusion

    // MARK: - Build 97: deload reduces sets, not exercise count

    // MARK: - Progressive-overload load is rep-range-aware (e1RM)

    /// priorBest is the heaviest set at ANY rep count, so the target load must
    /// be mapped to the prescribed rep band — otherwise a 3-rep max is shown as
    /// the target for a 12-rep set (the old rep-blind bug, "target 230" for 6-12).
    func test_loadRule_mapsPriorBestToTargetReps() {
        func up(_ w: Double, _ r: Int, _ target: Int?) -> LoadRule.Target? {
            LoadRule.target(prior: PriorBest(weight: w, reps: r, date: Date()), last: nil,
                            adjustment: .neutral, targetReps: target, exerciseName: "Lateral Raise",
                            typicalStepLb: nil, unit: "lb")
        }
        // 225x3 -> e1RM 247.5 -> 190.4 for 9 reps (6-12) -> x1.025 = 195.1 -> 195.
        XCTAssertEqual(up(225, 3, WorkoutGenerator.repBandMidpoint("6-12")), .load(value: 195, decision: .stepUp))
        // 100x10 -> e1RM 133.3 -> 114.3 for 5 -> x1.025 = 117.1 -> 117.5.
        XCTAssertEqual(up(100, 10, 5), .load(value: 117.5, decision: .stepUp))
        // No numeric band: the prior weight itself, stepped (225 -> 230).
        XCTAssertEqual(up(225, 3, WorkoutGenerator.repBandMidpoint("AMRAP")), .load(value: 230, decision: .stepUp))
    }

    func test_repBandMidpoint_parsesBands() {
        XCTAssertEqual(WorkoutGenerator.repBandMidpoint("5"), 5)
        XCTAssertEqual(WorkoutGenerator.repBandMidpoint("6-12"), 9)
        XCTAssertEqual(WorkoutGenerator.repBandMidpoint("8-15"), 12)
        XCTAssertNil(WorkoutGenerator.repBandMidpoint("AMRAP"))
        XCTAssertNil(WorkoutGenerator.repBandMidpoint("30s hold"))
    }

}
