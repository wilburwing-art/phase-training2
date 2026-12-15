// PlateTargetTests.swift: the Log screen's plate calculator target carries
// the row's unit, so a metric lifter's 225 lbs row opens in lb and a kg row
// opens in kg whatever the lifter's setting.

import XCTest
@testable import PhaseTraining

final class PlateTargetTests: XCTestCase {

    private func exercise(unit: String, sets: [(String, Bool)]) -> LoggedExercise {
        LoggedExercise(
            id: "Back Squat", name: "Back Squat", type: nil, unit: unit,
            targetSets: sets.count, targetReps: 5, rest: 120,
            sets: sets.enumerated().map { i, s in
                LoggedSet(num: i + 1, weight: s.0, reps: "5", rpe: "", done: s.1)
            },
            prevSets: []
        )
    }

    func test_lbsRow_opensInPounds() {
        let target = PlateTarget(exercise: exercise(unit: "lbs", sets: [("225", true), ("235", false)]))
        XCTAssertEqual(target.weight, "235", "the next undone set's weight")
        XCTAssertEqual(target.imperial, true)
    }

    func test_kgRow_opensInKilograms() {
        let target = PlateTarget(exercise: exercise(unit: "kg", sets: [("100", true), ("102.5", true)]))
        XCTAssertEqual(target.weight, "102.5", "every set done: the last set's weight")
        XCTAssertEqual(target.imperial, false)
    }

    func test_bodyweightRow_fallsBackToLifterUnit() {
        let target = PlateTarget(exercise: exercise(unit: LoggedExercise.bodyweightUnit, sets: [("", false)]))
        XCTAssertEqual(target.weight, "")
        XCTAssertNil(target.imperial)
    }
}
