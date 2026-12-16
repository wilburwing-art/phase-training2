import XCTest
@testable import PhaseTraining

/// MesocycleProgression turns the planner arc's position for the week
/// (`PlanStore.arcPosition`) into the state the season engine reads. Event
/// prep is governed by the peak date first.
final class MesocycleProgressionTests: XCTestCase {

    func test_nilArc_isOffCycle() {
        for phase in SeasonPhase.allCases {
            let s = MesocycleProgression.status(phase: phase, arc: nil, daysUntilPeak: nil)
            XCTAssertEqual(s.state, .offCycle, phase.rawValue)
            XCTAssertNil(s.weekOfCycle)
        }
    }

    func test_arcDeload_isDeload() {
        let s = MesocycleProgression.status(phase: .preSeason, arc: .deload, daysUntilPeak: nil)
        XCTAssertEqual(s.state, .deload)
        XCTAssertNil(s.weekOfCycle)
    }

    func test_buildWeek_withoutDeloadNext_isBuild() {
        let s = MesocycleProgression.status(phase: .offSeason, arc: .build(week: 2, deloadNext: false),
                                            daysUntilPeak: nil)
        XCTAssertEqual(s.state, .build)
        XCTAssertEqual(s.weekOfCycle, 2)
    }

    func test_buildWeek_withDeloadNext_warns() {
        let s = MesocycleProgression.status(phase: .preSeason, arc: .build(week: 3, deloadNext: true),
                                            daysUntilPeak: nil)
        XCTAssertEqual(s.state, .deloadNextWeek)
        XCTAssertEqual(s.weekOfCycle, 3)
    }

    /// The arc answers in every phase; in-season and maintenance carry no
    /// cycle of their own any more.
    func test_everyPhaseFollowsTheArc() {
        for phase in SeasonPhase.allCases {
            XCTAssertEqual(MesocycleProgression.status(phase: phase, arc: .deload, daysUntilPeak: nil).state,
                           .deload, phase.rawValue)
            XCTAssertEqual(MesocycleProgression.status(phase: phase, arc: .build(week: 6, deloadNext: false),
                                                       daysUntilPeak: nil).weekOfCycle, 6, phase.rawValue)
        }
    }

    func test_maintenance_withArcDeload_isDeload() {
        let s = MesocycleProgression.status(phase: .maintenance, arc: .deload, daysUntilPeak: nil)
        XCTAssertEqual(s.state, .deload)
    }

    // MARK: - Event prep

    func test_eventPrepWithinSevenDaysOfPeak_isTaper() {
        let s = MesocycleProgression.status(phase: .eventPrep, arc: .build(week: 2, deloadNext: false),
                                            daysUntilPeak: 5)
        XCTAssertEqual(s.state, .taper)
    }

    func test_eventPrepBetweenSevenAndFourteenDays_warnsTaperNext() {
        let s = MesocycleProgression.status(phase: .eventPrep, arc: .build(week: 2, deloadNext: false),
                                            daysUntilPeak: 10)
        XCTAssertEqual(s.state, .deloadNextWeek)
        XCTAssertNil(s.weekOfCycle)
    }

    func test_eventPrepOnPeakDay_isPeak() {
        let s = MesocycleProgression.status(phase: .eventPrep, arc: .deload, daysUntilPeak: 0)
        XCTAssertEqual(s.state, .peak)
    }

    func test_eventPrepAfterPeak_stillFlagsPeak() {
        let s = MesocycleProgression.status(phase: .eventPrep, arc: nil, daysUntilPeak: -2)
        XCTAssertEqual(s.state, .peak)
    }

    func test_eventPrepFarFromPeak_fallsThroughToArc() {
        let s = MesocycleProgression.status(phase: .eventPrep, arc: .build(week: 2, deloadNext: false),
                                            daysUntilPeak: 21)
        XCTAssertEqual(s.state, .build)
        XCTAssertEqual(s.weekOfCycle, 2)
    }

    func test_eventPrepWithoutPeakDate_fallsThroughToArc() {
        let s = MesocycleProgression.status(phase: .eventPrep, arc: .deload, daysUntilPeak: nil)
        XCTAssertEqual(s.state, .deload)
    }

    // MARK: - Sweep helper

    func test_sweep_isThreeBuildWeeksThenADeload() {
        XCTAssertEqual((1...8).map(MesocycleProgression.ArcPosition.sweep(week:)), [
            .build(week: 1, deloadNext: false), .build(week: 2, deloadNext: false),
            .build(week: 3, deloadNext: true), .deload,
            .build(week: 1, deloadNext: false), .build(week: 2, deloadNext: false),
            .build(week: 3, deloadNext: true), .deload,
        ])
    }
}

extension MesocycleProgression.ArcPosition {
    /// The arc of a week sweep in which every week is kept: build weeks 1
    /// to 3, deloadNext on 3, then the deload (`PlanArc.buildWeeksBeforeDeload`).
    /// Tests that walk weeks of a phase set `AthleteState.arc` or
    /// `GeneratorContext.arcPosition` from it.
    static func sweep(week: Int) -> Self {
        let block = PlanArc.buildWeeksBeforeDeload + 1
        let w = (max(1, week) - 1) % block + 1
        if w == block { return .deload }
        return .build(week: w, deloadNext: w == PlanArc.buildWeeksBeforeDeload)
    }
}
