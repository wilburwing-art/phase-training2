import XCTest
@testable import PhaseTraining

/// Logged effort (RIR, or 10 minus RPE) is read and saved, and no longer
/// moves the next weight: the pill takes the plan note's rule, which reads
/// completion and reps, not effort (owner decision 2026-12-13).
final class ProgressionEffortTests: XCTestCase {

    private func set(_ w: String, _ r: String, rpe: String = "", rir: String = "", num: Int = 1) -> LoggedSet {
        LoggedSet(num: num, weight: w, reps: r, rpe: rpe, done: true, rir: rir)
    }

    private func suggest(_ sets: [LoggedSet], target: Int = 5, name: String = "Back Squat",
                         unit: String = "lbs") -> ProgressionSuggestion.Result? {
        ProgressionSuggestion.suggest(prevSets: sets, targetReps: target, exerciseName: name, unit: unit,
                                      profile: nil, previous: .init(targetReps: target, date: Date()))
    }

    func test_effortReadsRIRFirst_thenTenMinusRPE() {
        XCTAssertEqual(set("225", "5", rpe: "8", rir: "3").effortRIR, 3)
        XCTAssertEqual(set("225", "5", rpe: "7").effortRIR, 3)
        XCTAssertEqual(set("225", "5", rpe: "9.5").effortRIR, 0.5)
        XCTAssertNil(set("225", "5").effortRIR)
        XCTAssertNil(set("225", "5", rpe: "12").effortRIR, "an RPE above 10 is a typo, not effort")
    }

    func test_effortDoesNotMoveTheNumber() throws {
        // 225 x 5 hit: 230.6 -> 230 whatever the logged effort.
        for logged in [set("225", "5"), set("225", "5", rir: "3"), set("225", "5", rpe: "7"),
                       set("225", "5", rpe: "10"), set("225", "5", rir: "0"), set("225", "5", rir: "2")] {
            let r = try XCTUnwrap(suggest([logged]))
            XCTAssertEqual(r.suggestedWeight, 230, "rir \(logged.rir) rpe \(logged.rpe)")
            XCTAssertEqual(r.label, "+5")
        }
    }

    func test_aMissIgnoresEffort() throws {
        // 225 x 4 of 5 holds at 225 x 4 mapped to 5 reps: 218.6 -> 220.
        XCTAssertEqual(try XCTUnwrap(suggest([set("225", "4", rir: "4")])).suggestedWeight, 220)
        XCTAssertEqual(try XCTUnwrap(suggest([set("225", "4")])).suggestedWeight, 220)
    }

    func test_rirSurvivesASaveAndReload() throws {
        let db = UserDatabase(path: ":memory:")
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        let ex = LoggedExercise(id: "e", name: "Back Squat", type: nil, unit: "lbs", targetSets: 2, targetReps: 5,
                                rest: 120, sets: [set("225", "5", rir: "3"), set("225", "5", num: 2)], prevSets: [])
        XCTAssertTrue(db.saveSession(SavedSession(templateId: "t", name: "Legs", category: "lift", startTime: start,
                                                  exercises: [ex], feel: nil, note: nil,
                                                  endTime: start.addingTimeInterval(3600), duration: 3600)))
        let back = try XCTUnwrap(db.listSavedSessions().first?.exercises.first)
        XCTAssertEqual(back.sets.map(\.rir), ["3", ""])
    }
}
