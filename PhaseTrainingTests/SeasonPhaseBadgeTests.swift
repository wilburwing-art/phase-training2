import XCTest
@testable import PhaseTraining

final class SeasonPhaseBadgeTests: XCTestCase {

    func testSportPerformanceFocusIsOmitted() {
        XCTAssertEqual(SeasonPhaseBadge.label(phase: .offSeason, focus: .sportPerformance), "Off-season")
    }

    func testEveryOtherFocusIsAppended() {
        for goal in TrainingGoal.allCases where goal != .sportPerformance {
            XCTAssertEqual(SeasonPhaseBadge.label(phase: .preSeason, focus: goal),
                           "Pre-season · \(goal.label)")
        }
    }

    func testMaintenanceUsesShortLabel() {
        XCTAssertEqual(SeasonPhaseBadge.label(phase: .maintenance, focus: .sportPerformance), "Maintenance")
        XCTAssertEqual(SeasonPhaseBadge.label(phase: .maintenance, focus: .size), "Maintenance · Muscle size")
    }
}
