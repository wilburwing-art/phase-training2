import XCTest
@testable import PhaseTraining

/// Program quality 4.3: the phase sheet's objective, focus list, date line
/// and the pick that writes a phase's focus.
final class PhaseSheetTests: XCTestCase {

    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Denver")!
        c.locale = Locale(identifier: "en_US")
        c.firstWeekday = 2
        return c
    }()

    private var ski: Sport { Sport.catalog.first(where: { $0.slug == "alpine-skiing" })! }
    private var runner: Sport { Sport.catalog.first(where: { $0.slug == "running" })! }

    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day))!
    }

    private func memory(sport: Sport? = nil, equipment: [Equipment] = [.fullGym]) -> TrainingMemory {
        var m = TrainingMemory()
        if let sport {
            m.sports = [sport]
            m.primarySport = sport
        }
        m.equipment = equipment
        m.experience = .beginner
        return m
    }

    // MARK: - Objective

    func test_objective_skiAthleteReadsTheSkiRuleForEveryPhase() {
        let m = memory(sport: ski)
        for phase in SeasonPhase.allCases {
            let model = PhaseSheetModel(phase: phase, memory: m, dateLine: nil)
            XCTAssertEqual(model.objective,
                           PhaseRule.resolve(sportSlug: "alpine-skiing", variant: .inbounds, season: phase).objective)
        }
        XCTAssertEqual(PhaseSheetModel(phase: .offSeason, memory: m, dateLine: nil).objective,
                       "Build max strength + muscle base, fix imbalances")
    }

    func test_objective_generalSportReadsTheGeneralRule() {
        let m = memory(sport: runner)
        let model = PhaseSheetModel(phase: .inSeason, memory: m, dateLine: nil)
        XCTAssertEqual(model.objective, "Maintain strength through the season")
        XCTAssertEqual(PhaseSheetModel(phase: .preSeason, memory: m, dateLine: nil).objective,
                       "Hold strength while the sport's volume builds")
    }

    func test_objective_noSportNeverMentionsASport() {
        let generalFitness = Sport.catalog.first(where: { $0.slug == "general-fitness" })!
        for m in [memory(), memory(sport: generalFitness)] {
            for phase in SeasonPhase.allCases {
                let objective = PhaseSheetModel(phase: phase, memory: m, dateLine: nil).objective
                XCTAssertFalse(objective.isEmpty, "\(phase)")
                XCTAssertFalse(objective.localizedCaseInsensitiveContains("sport"), "\(phase): \(objective)")
            }
        }
    }

    // MARK: - Focuses

    func test_focuses_fullGymOffersAllFour() {
        let model = PhaseSheetModel(phase: .offSeason, memory: memory(sport: ski), dateLine: nil)
        XCTAssertEqual(model.focuses, TrainingGoal.allCases)
        XCTAssertFalse(model.hidesSomeFocuses)
    }

    /// What `availableFocuses` answers when no size routine fits.
    private let withoutSize: [TrainingGoal] = [.sportPerformance, .strength, .endurance]

    func test_focuses_limitedEquipmentDropsSize() {
        let model = PhaseSheetModel(phase: .offSeason, memory: memory(sport: ski), dateLine: nil,
                                    offered: withoutSize)
        XCTAssertEqual(model.focuses, withoutSize)
        XCTAssertTrue(model.hidesSomeFocuses)
    }

    func test_focuses_storedSizeStaysListedWhenNoSizeRoutineFits() {
        var m = memory(sport: ski)
        m.setFocus(.size, for: .offSeason)
        let stored = PhaseSheetModel(phase: .offSeason, memory: m, dateLine: nil, offered: withoutSize)
        XCTAssertEqual(stored.focuses, TrainingGoal.allCases)
        let other = PhaseSheetModel(phase: .inSeason, memory: m, dateLine: nil, offered: withoutSize)
        XCTAssertEqual(other.focuses, withoutSize)
    }

    // MARK: - Date line

    func test_dateLine_currentBlockLaterBlockAndAbsentPhase() {
        var m = memory(sport: ski)
        m.seasonMonthsBySport[ski] = SeasonMonths(startMonth: 12, endMonth: 3)
        let calendar = YearCalendarModel(memory: m, arc: [], today: d(2026, 12, 15), calendar: cal)

        let current = calendar.blocks.first { $0.isCurrent }!
        XCTAssertEqual(PhaseSheetModel.dateLine(for: current.phase, in: calendar),
                       calendar.dateLine(for: current))

        let later = calendar.blocks.first { !$0.isCurrent && $0.phase != current.phase }!
        XCTAssertEqual(PhaseSheetModel.dateLine(for: later.phase, in: calendar),
                       calendar.dateLine(for: calendar.blocks.first { $0.phase == later.phase }!))

        let present = Set(calendar.blocks.map(\.phase))
        let absent = SeasonPhase.allCases.first { !present.contains($0) }!
        XCTAssertNil(PhaseSheetModel.dateLine(for: absent, in: calendar))
    }

    // MARK: - pickFocus

    func test_pickFocus_laterPhaseChangesOnlyThatPhase() {
        var m = memory(sport: ski)
        m.seasonsBySport[ski] = .inSeason
        let stated = m.statedFields
        let hash = m.planInputsHash(on: d(2026, 12, 15), calendar: cal)

        m.pickFocus(.size, for: .offSeason)

        XCTAssertEqual(m.focus(for: .offSeason), .size)
        XCTAssertEqual(m.focus(for: .inSeason), .sportPerformance)
        XCTAssertEqual(m.statedFields, stated)
        XCTAssertEqual(m.planInputsHash(on: d(2026, 12, 15), calendar: cal), hash)
    }

    func test_pickFocus_currentPhaseMarksTheGoalStated() {
        var m = memory(sport: ski)
        m.seasonsBySport[ski] = .inSeason
        XCTAssertFalse(m.isStated(.goal))
        m.pickFocus(.strength, for: m.seasonForPlanner)
        XCTAssertEqual(m.currentFocus, .strength)
        XCTAssertTrue(m.isStated(.goal))
    }
}
