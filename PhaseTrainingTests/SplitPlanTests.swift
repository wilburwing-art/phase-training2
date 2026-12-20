import XCTest
@testable import PhaseTraining

/// Days per week, focus and lift index to a session template.
final class SplitPlanTests: XCTestCase {

    /// The spec's week table (PLAN-workout-generator.md), written out here so
    /// a change to the chooser has to be a change to the spec.
    private static let weeks: [Int: [String]] = [
        1: ["full-body-a"],
        2: ["full-body-a", "full-body-b"],
        3: ["full-body-a", "full-body-b", "full-body-c"],
        4: ["upper-a", "lower-a", "upper-b", "lower-b"],
        5: ["upper-a", "lower-a", "upper-b", "lower-b", "full-body-c"],
        6: ["upper-a", "lower-a", "upper-b", "lower-b", "upper-a", "lower-a"],
    ]

    private func week(_ days: Int, _ focus: TrainingGoal) -> [String?] {
        (0..<days).map { SplitPlan.templateId(daysPerWeek: days, focus: focus, liftIndex: $0) }
    }

    func test_oneToSixDays_followTheSpecTable() {
        let versions: [TrainingGoal: String] = [.strength: "strength", .size: "size", .sportPerformance: "general"]
        for days in 1...6 {
            for (focus, version) in versions {
                XCTAssertEqual(week(days, focus), Self.weeks[days]?.map { "\($0)-\(version)" },
                               "\(days) days \(focus.rawValue)")
            }
        }
    }

    func test_everyChosenTemplateIsInTheCatalog() throws {
        for days in 1...6 {
            for focus in TrainingGoal.allCases where focus != .endurance {
                for id in week(days, focus) {
                    let id = try XCTUnwrap(id)
                    let template = try XCTUnwrap(CoachDatabase.shared.sessionTemplate(id: id), id)
                    XCTAssertEqual(template.objective, TemplateObjective(focus: focus), id)
                }
            }
        }
    }

    /// Endurance is served the written circuits.
    func test_enduranceHasNoTemplate() {
        for days in 1...6 {
            XCTAssertEqual(week(days, .endurance), Array(repeating: nil, count: days), "\(days) days")
        }
    }

    func test_valuesOutsideTheTable_useTheNearestWeek() {
        func id(_ days: Int, _ index: Int) -> String? {
            SplitPlan.templateId(daysPerWeek: days, focus: .size, liftIndex: index)
        }
        XCTAssertEqual(id(0, 0), "full-body-a-size")
        XCTAssertEqual(id(7, 5), "lower-a-size")
        XCTAssertEqual(id(7, 6), "upper-a-size")
        XCTAssertEqual(id(3, 3), "full-body-a-size")
        XCTAssertEqual(id(4, -1), "upper-a-size")
    }
}
