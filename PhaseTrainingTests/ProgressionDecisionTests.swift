import XCTest
@testable import PhaseTraining

/// T2-9. `progressiveOverloadHint` stepped the load up 2.5% from the all-time
/// best on every call, with no branch for a missed attempt, soreness or a
/// deload. This is the decision table that now sits in front of the step.
final class ProgressionDecisionTests: XCTestCase {

    private let prior = PriorBest(weight: 200, reps: 5, date: Date())
    private func last(_ w: Double, _ reps: Int, target: Int = 5) -> LastAttempt {
        LastAttempt(weight: w, reps: reps, targetReps: target, date: Date())
    }

    func test_noHistoryStepsUp() {
        XCTAssertEqual(ProgressionDecision.decide(prior: prior, last: nil), .stepUp)
    }

    func test_hitTargetAtBestWeightStepsUp() {
        XCTAssertEqual(ProgressionDecision.decide(prior: prior, last: last(200, 5)), .stepUp)
        XCTAssertEqual(ProgressionDecision.decide(prior: prior, last: last(205, 6)), .stepUp)
    }

    func test_missedByOneHolds() {
        XCTAssertEqual(ProgressionDecision.decide(prior: prior, last: last(200, 4)), .hold)
    }

    func test_missedByTwoOrMoreStepsDown() {
        XCTAssertEqual(ProgressionDecision.decide(prior: prior, last: last(200, 3)), .stepDown)
        XCTAssertEqual(ProgressionDecision.decide(prior: prior, last: last(200, 1)), .stepDown)
    }

    func test_lighterDayIsNotEvidenceAboutTheBest() {
        // A deload, travel day or accessory-weight session at 150 for 3 says
        // nothing about whether 200 is still there.
        XCTAssertEqual(ProgressionDecision.decide(prior: prior, last: last(150, 3)), .stepUp)
    }

    func test_zeroTargetRepsIsIgnored() {
        XCTAssertEqual(ProgressionDecision.decide(prior: prior, last: last(200, 0, target: 0)), .stepUp)
    }

    func test_loadRule_appliesTheDecision() {
        // 200x5 -> e1RM 233.3 -> 184.2 for 8 reps. Up x1.025 = 188.8 -> 190,
        // hold 184.2 -> 185, down x0.95 = 175.0 -> 175 (2.5 lb isolation grid).
        func target(_ l: LastAttempt) -> LoadRule.Target? {
            LoadRule.target(prior: prior, last: l, adjustment: .neutral, targetReps: 8,
                            exerciseName: "Lateral Raise", typicalStepLb: nil, unit: "lb")
        }
        XCTAssertEqual(target(last(200, 5)), .load(value: 190, decision: .stepUp))
        XCTAssertEqual(target(last(200, 4)), .load(value: 185, decision: .hold))
        XCTAssertEqual(target(last(200, 3)), .load(value: 175, decision: .stepDown))
    }

    func test_buildLastAttempt_takesHeaviestWorkingSetOfMostRecentSession() {
        func set(_ w: String, _ r: String, warm: Bool = false) -> LoggedSet {
            LoggedSet(num: 1, weight: w, reps: r, rpe: "", done: true, setType: warm ? .warmup : .normal)
        }
        func ex(_ sets: [LoggedSet], target: Int) -> LoggedExercise {
            LoggedExercise(id: "sq", name: "Back Squat", type: "Barbell", unit: "lbs",
                           targetSets: sets.count, targetReps: target, rest: 120,
                           sets: sets, prevSets: [])
        }
        let older = SavedSession(templateId: "t", name: "n", category: "c",
                                 startTime: Date(timeIntervalSince1970: 1_000),
                                 exercises: [ex([set("225", "5")], target: 5)],
                                 feel: nil, note: nil, endTime: Date(timeIntervalSince1970: 2_000), duration: 1_000)
        let newer = SavedSession(templateId: "t", name: "n", category: "c",
                                 startTime: Date(timeIntervalSince1970: 5_000),
                                 exercises: [ex([set("135", "8", warm: true), set("230", "3"), set("230", "4")], target: 5)],
                                 feel: nil, note: nil, endTime: Date(timeIntervalSince1970: 6_000), duration: 1_000)
        let la = GeneratorContext.buildLastAttempt(sessions: [older, newer])["back squat"]
        XCTAssertEqual(la?.weight, 230)
        XCTAssertEqual(la?.reps, 4, "best reps AT the heaviest weight, warmup excluded")
        XCTAssertEqual(la?.targetReps, 5)
    }
}

/// 03 F7. The per-exercise maps were keyed by lowercased display name only, so
/// a session logged under a shorthand ("Bench Press") and a generated row
/// carrying the catalog's canonical name never matched. The fix is additive:
/// the raw key still works (every older test reads it) and an `id:` key is
/// mirrored when the catalog resolves the name.
@MainActor
final class ExerciseKeyTests: XCTestCase {

    func test_rawKeyStillWorks() {
        var map: [String: Int] = [:]
        ExerciseKey.store(1, name: "Totally Unknown Movement XYZ", into: &map)
        XCTAssertEqual(map["totally unknown movement xyz"], 1)
        XCTAssertEqual(ExerciseKey.lookup(map, name: "Totally Unknown Movement XYZ"), 1)
        XCTAssertEqual(map.count, 1, "no id key for a name the catalog cannot resolve")
    }

    func test_shorthandAndCanonicalNameShareAnEntry() throws {
        // Find a shorthand the catalog resolves to a DIFFERENT display name.
        let shorthand = "Bench Press"
        let resolved = try XCTUnwrap(ExerciseLookupCache.shared.exercise(forName: shorthand),
                                     "fixture needs a resolvable shorthand")
        var map: [String: Int] = [:]
        ExerciseKey.store(7, name: shorthand, into: &map)
        XCTAssertEqual(ExerciseKey.lookup(map, name: resolved.name), 7,
                       "'\(resolved.name)' must find the entry written as '\(shorthand)'")
        XCTAssertEqual(ExerciseKey.lookup(map, name: shorthand), 7)
    }

    func test_idKeyNeverOverwritesAnEarlierEntry() throws {
        let shorthand = "Bench Press"
        let resolved = try XCTUnwrap(ExerciseLookupCache.shared.exercise(forName: shorthand))
        var map: [String: Int] = [:]
        ExerciseKey.store(1, name: shorthand, into: &map)       // newest session, written first
        ExerciseKey.store(2, name: resolved.name, into: &map)   // older session under the canonical name
        XCTAssertEqual(map["id:\(resolved.id)"], 1, "the id key keeps the first (newest) entry")
        XCTAssertEqual(map[resolved.name.lowercased()], 2, "the raw key is per display name")
    }
}
