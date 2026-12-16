import XCTest
@testable import PhaseTraining

/// The Log screen's "Weights are logged in lbs" line: metric lifters only, and
/// only when a weight column on screen reads lbs.
final class LogUnitNoteTests: XCTestCase {

    private func row(_ unit: String, weight: String = "") -> LoggedExercise {
        LoggedExercise(id: "x", name: "Row", type: nil, unit: unit,
                       targetSets: 1, targetReps: 8, rest: 60,
                       sets: [LoggedSet(num: 1, weight: weight, reps: "8", rpe: "", done: false)],
                       prevSets: [])
    }

    private let bw = LoggedExercise.bodyweightUnit

    func test_imperial_neverShows() {
        XCTAssertFalse(LogUnitNote.shows(exercises: [row("lbs", weight: "135"), row(bw)],
                                         weightEntry: [1], usesImperial: true))
    }

    func test_metric_withLbsRow_shows() {
        XCTAssertTrue(LogUnitNote.shows(exercises: [row("kg"), row(bw), row("lbs")], usesImperial: false))
    }

    func test_metric_withEmptyUnitRow_shows() {
        XCTAssertTrue(LogUnitNote.shows(exercises: [row("")], usesImperial: false),
                      "The column header falls back to lbs")
    }

    func test_metric_onlyKgRows_hidden() {
        XCTAssertFalse(LogUnitNote.shows(exercises: [row("kg", weight: "60"), row("kg")], usesImperial: false))
    }

    func test_metric_onlyBodyweightRows_hidden() {
        XCTAssertFalse(LogUnitNote.shows(exercises: [row(bw), row(bw)], usesImperial: false))
    }

    func test_metric_bodyweightRowWithWeight_shows() {
        XCTAssertTrue(LogUnitNote.shows(exercises: [row(bw), row(bw)], weightEntry: [1], usesImperial: false))
        XCTAssertTrue(LogUnitNote.shows(exercises: [row(bw, weight: "25")], usesImperial: false))
    }

    func test_metric_emptySession_hidden() {
        XCTAssertFalse(LogUnitNote.shows(exercises: [], usesImperial: false))
    }
}
