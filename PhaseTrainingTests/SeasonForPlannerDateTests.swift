import XCTest
@testable import PhaseTraining

/// Program quality 1.2: the planner's season and the current phase start
/// derive from the season months when the primary sport has them; the
/// manual `seasonsBySport` entry stays the answer when it does not.
final class SeasonForPlannerDateTests: XCTestCase {

    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private let ski = Sport.catalog.first { $0.slug == "alpine-skiing" }!
    private let winter = SeasonMonths(startMonth: 12, endMonth: 3)

    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day))!
    }

    /// Skiing primary, manual entry off-season, no months.
    private func manualSkier() -> TrainingMemory {
        var mem = TrainingMemory()
        mem.sports = [ski]
        mem.primarySport = ski
        mem.seasonsBySport = [ski: .offSeason]
        mem.defaultSeason = .maintenance
        return mem
    }

    private func calendarSkier() -> TrainingMemory {
        var mem = manualSkier()
        mem.seasonMonthsBySport = [ski: winter]
        return mem
    }

    // MARK: - season(for:on:)

    func test_monthsWinOverManualEntry_withNoWrite() {
        let mem = calendarSkier()
        let before = mem
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 1, 15), calendar: cal), .inSeason)
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 4, 1), calendar: cal), .offSeason)
        XCTAssertEqual(mem.season(for: ski, on: d(2026, 10, 20), calendar: cal), .preSeason)
        XCTAssertEqual(mem.seasonsBySport[ski], before.seasonsBySport[ski], "reading must not write the manual entry")
        XCTAssertEqual(mem.seasonMonthsBySport, before.seasonMonthsBySport)
        XCTAssertNil(mem.phaseStartedAt)
    }

    func test_withoutMonths_returnsManualEntry() {
        let mem = manualSkier()
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 1, 15), calendar: cal), .offSeason)
        XCTAssertEqual(mem.seasonForPlanner, .offSeason)
    }

    func test_sportWithoutManualEntryOrMonths_returnsDefault() {
        var mem = manualSkier()
        mem.seasonsBySport = [:]
        mem.defaultSeason = .preSeason
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 1, 15), calendar: cal), .preSeason)
    }

    func test_noPrimarySport_returnsDefaultSeason() {
        var mem = calendarSkier()
        mem.primarySport = nil
        mem.defaultSeason = .maintenance
        XCTAssertEqual(mem.season(for: nil, on: d(2027, 1, 15), calendar: cal), .maintenance)
        XCTAssertEqual(mem.seasonForPlanner, .maintenance)
    }

    func test_peakDate_appliesToPrimarySportOnly() {
        var mem = calendarSkier()
        let climb = Sport.catalog.first { $0.slug == "climbing" }!
        mem.sports = [ski, climb]
        mem.seasonMonthsBySport[climb] = SeasonMonths(startMonth: 6, endMonth: 8)
        mem.peakDate = d(2027, 2, 20)
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 2, 1), calendar: cal), .eventPrep)
        XCTAssertEqual(mem.season(for: climb, on: d(2027, 2, 1), calendar: cal), .offSeason)
    }

    // MARK: - currentPhaseStart

    func test_currentPhaseStart_inSeasonIsSeasonStart() {
        let mem = calendarSkier()
        XCTAssertEqual(mem.currentPhaseStart(on: d(2027, 1, 15), calendar: cal), d(2026, 12, 1))
    }

    func test_currentPhaseStart_preSeasonIsEightWeeksBeforeSeason() {
        let mem = calendarSkier()
        XCTAssertEqual(mem.currentPhaseStart(on: d(2026, 10, 20), calendar: cal), d(2026, 10, 6))
    }

    func test_currentPhaseStart_onFirstDayOfPhaseIsThatDay() {
        let mem = calendarSkier()
        XCTAssertEqual(mem.currentPhaseStart(on: d(2026, 12, 1), calendar: cal), d(2026, 12, 1))
    }

    func test_currentPhaseStart_withoutMonths_returnsPhaseStartedAt() {
        var mem = manualSkier()
        mem.phaseStartedAt = d(2026, 9, 3)
        mem.onboardedAt = d(2026, 1, 1)
        XCTAssertEqual(mem.currentPhaseStart(on: d(2027, 1, 15), calendar: cal), d(2026, 9, 3))
        mem.phaseStartedAt = nil
        XCTAssertEqual(mem.currentPhaseStart(on: d(2027, 1, 15), calendar: cal), d(2026, 1, 1))
    }

    func test_currentPhaseStart_monthsIgnorePhaseStartedAt() {
        var mem = calendarSkier()
        mem.phaseStartedAt = d(2026, 9, 3)
        XCTAssertEqual(mem.currentPhaseStart(on: d(2027, 1, 15), calendar: cal), d(2026, 12, 1))
    }

    func test_weeksInCurrentPhase_readsTimelineStart() {
        // Season that covers every month: the run is capped at 366 days back,
        // so the counter is 1-indexed weeks from the cap.
        var mem = calendarSkier()
        mem.seasonMonthsBySport = [ski: SeasonMonths(startMonth: 1, endMonth: 12)]
        mem.phaseStartedAt = Date()
        let weeks = mem.weeksInCurrentPhase
        XCTAssertNotNil(weeks)
        XCTAssertGreaterThanOrEqual(weeks ?? 0, 52, "timeline start wins over a fresh phaseStartedAt stamp")
    }

    // MARK: - planInputsHash

    func test_hash_withMonths_flipsAtTheWeekAfterTheMonthBoundary() {
        // 2026-11-30 is a Monday; the Dec 1 flip lands mid-week (1.7).
        let mem = calendarSkier()
        let nov30 = mem.planInputsHash(on: d(2026, 11, 30), calendar: cal)
        let dec1 = mem.planInputsHash(on: d(2026, 12, 1), calendar: cal)
        let dec7 = mem.planInputsHash(on: d(2026, 12, 7), calendar: cal)
        let dec8 = mem.planInputsHash(on: d(2026, 12, 8), calendar: cal)
        XCTAssertEqual(nov30, dec1, "the flip waits for the week rollover")
        XCTAssertNotEqual(nov30, dec7, "pre-season to in-season rebuilds the next week")
        XCTAssertEqual(dec7, dec8, "no phase change, no rebuild")
    }

    func test_hash_withoutMonths_unchangedFromBeforeTheTimeline() {
        // Literal computed from this fixture before 1.2 joined the `cs:` term.
        let mem = manualSkier()
        XCTAssertEqual(mem.planInputsHash, "39z71yd1hy8bj")
        XCTAssertEqual(mem.planInputsHash(on: d(2026, 11, 30), calendar: cal),
                       mem.planInputsHash(on: d(2027, 6, 1), calendar: cal))
    }
}
