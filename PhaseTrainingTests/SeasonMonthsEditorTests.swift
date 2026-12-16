import XCTest
@testable import PhaseTraining

/// Program quality 4.1: the editing seams behind the season months picker.
final class SeasonMonthsEditorTests: XCTestCase {

    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.locale = Locale(identifier: "en_US")
        return c
    }()

    private let ski = Sport.catalog.first { $0.slug == "alpine-skiing" }!
    private let climbing = Sport.catalog.first { $0.slug == "climbing" }!
    private let winter = SeasonMonths(startMonth: 12, endMonth: 3)

    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day))!
    }

    private func skier() -> TrainingMemory {
        var mem = TrainingMemory()
        mem.sports = [ski, climbing]
        mem.primarySport = ski
        mem.seasonsBySport = [ski: .eventPrep]
        mem.defaultSeason = .maintenance
        return mem
    }

    func test_setThenRead() {
        var mem = skier()
        mem.setSeasonMonths(winter, for: ski, on: d(2027, 1, 15), calendar: cal)
        XCTAssertEqual(mem.seasonMonthsBySport[ski], winter)
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 1, 15), calendar: cal), .inSeason)
    }

    func test_decToMarWraps() {
        var mem = skier()
        mem.setSeasonMonths(winter, for: ski, on: d(2027, 1, 15), calendar: cal)
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 1, 15), calendar: cal), .inSeason)
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 7, 1), calendar: cal), .offSeason)
    }

    func test_clearRestoresManualPhase() {
        var mem = skier()
        mem.setSeasonMonths(winter, for: ski, on: d(2027, 1, 15), calendar: cal)
        mem.setSeasonMonths(nil, for: ski, on: d(2027, 1, 15), calendar: cal)
        XCTAssertNil(mem.seasonMonthsBySport[ski])
        XCTAssertEqual(mem.seasonsBySport[ski], .eventPrep)
        XCTAssertEqual(mem.season(for: ski, on: d(2027, 1, 15), calendar: cal), .eventPrep)
    }

    func test_phaseStartedAt_stampedWhenPlannerPhaseChanges() {
        var mem = skier()
        let now = d(2027, 7, 1)
        mem.setSeasonMonths(winter, for: ski, on: now, calendar: cal)
        XCTAssertEqual(mem.phaseStartedAt, now, "event prep became off-season")
    }

    func test_phaseStartedAt_untouchedWhenPhaseUnchanged() {
        var mem = skier()
        mem.seasonsBySport[ski] = .inSeason
        let before = d(2020, 1, 1)
        mem.phaseStartedAt = before
        mem.setSeasonMonths(winter, for: ski, on: d(2027, 1, 15), calendar: cal)
        XCTAssertEqual(mem.phaseStartedAt, before, "in-season stays in-season")
    }

    func test_phaseStartedAt_untouchedForSecondarySport() {
        var mem = skier()
        let before = d(2020, 1, 1)
        mem.phaseStartedAt = before
        mem.setSeasonMonths(winter, for: climbing, on: d(2027, 7, 1), calendar: cal)
        XCTAssertEqual(mem.phaseStartedAt, before)
        XCTAssertEqual(mem.seasonMonthsBySport[climbing], winter)
    }

    // MARK: - Saved season opener (4.5)

    func test_firstMonths_clearSeasonOpener_inPreAndOffSeason() {
        for manual in [SeasonPhase.preSeason, .offSeason] {
            var mem = skier()
            mem.seasonsBySport[ski] = manual
            mem.peakDate = d(2026, 12, 1)
            mem.setSeasonMonths(winter, for: ski, on: d(2026, 11, 1), calendar: cal)
            XCTAssertNil(mem.peakDate, "\(manual)")
            XCTAssertEqual(mem.season(for: ski, on: d(2026, 11, 1), calendar: cal), .preSeason, "\(manual)")
        }
    }

    func test_firstMonths_keepEventPrepDate() {
        var mem = skier()
        mem.peakDate = d(2026, 12, 1)
        mem.setSeasonMonths(winter, for: ski, on: d(2026, 11, 1), calendar: cal)
        XCTAssertEqual(mem.peakDate, d(2026, 12, 1))
        XCTAssertEqual(mem.season(for: ski, on: d(2026, 11, 1), calendar: cal), .eventPrep)
    }

    func test_editingMonthsAlreadySet_keepsDate() {
        var mem = skier()
        mem.setSeasonMonths(winter, for: ski, on: d(2026, 7, 1), calendar: cal)
        mem.peakDate = d(2027, 2, 15)
        XCTAssertEqual(mem.season(for: ski, on: d(2026, 7, 1), calendar: cal), .offSeason)
        mem.setSeasonMonths(SeasonMonths(startMonth: 11, endMonth: 3), for: ski, on: d(2026, 7, 1), calendar: cal)
        XCTAssertEqual(mem.peakDate, d(2027, 2, 15))
    }

    func test_secondarySportMonths_keepDate() {
        var mem = skier()
        mem.seasonsBySport[ski] = .preSeason
        mem.peakDate = d(2026, 12, 1)
        mem.setSeasonMonths(winter, for: climbing, on: d(2026, 11, 1), calendar: cal)
        XCTAssertEqual(mem.peakDate, d(2026, 12, 1))
    }

    func test_removeSport_dropsEntriesAndRepointsPrimary() {
        var mem = skier()
        mem.seasonsBySport[climbing] = .inSeason
        mem.seasonMonthsBySport = [ski: winter, climbing: winter]
        mem.removeSport(ski)
        XCTAssertEqual(mem.sports, [climbing])
        XCTAssertEqual(mem.primarySport, climbing)
        XCTAssertNil(mem.seasonsBySport[ski])
        XCTAssertNil(mem.seasonMonthsBySport[ski])
        XCTAssertEqual(mem.seasonMonthsBySport[climbing], winter)
    }

    // MARK: - Primary sport change (4.11)

    /// No months on ski, a Dec 1 date, months on climbing as second sport.
    private func skierWithClimbingMonths(_ manual: SeasonPhase) -> TrainingMemory {
        var mem = skier()
        mem.seasonsBySport[ski] = manual
        mem.seasonMonthsBySport = [climbing: SeasonMonths(startMonth: 4, endMonth: 9)]
        mem.peakDate = d(2026, 12, 1)
        return mem
    }

    func test_switchPrimary_toSportWithMonths_clearsSeasonOpener() {
        for manual in [SeasonPhase.preSeason, .offSeason] {
            var mem = skierWithClimbingMonths(manual)
            mem.setPrimarySport(climbing)
            XCTAssertEqual(mem.primarySport, climbing)
            XCTAssertNil(mem.peakDate, "\(manual)")
            XCTAssertEqual(mem.season(for: climbing, on: d(2026, 11, 1), calendar: cal), .offSeason, "\(manual)")
        }
    }

    func test_switchPrimary_readsDefaultSeasonWhenOldPrimaryHasNoEntry() {
        var mem = skierWithClimbingMonths(.preSeason)
        mem.seasonsBySport[ski] = nil
        mem.defaultSeason = .preSeason
        mem.setPrimarySport(climbing)
        XCTAssertNil(mem.peakDate)
    }

    func test_removePrimary_leavingSportWithMonths_clearsSeasonOpener() {
        for manual in [SeasonPhase.preSeason, .offSeason] {
            var mem = skierWithClimbingMonths(manual)
            mem.removeSport(ski)
            XCTAssertEqual(mem.primarySport, climbing)
            XCTAssertNil(mem.peakDate, "\(manual)")
            XCTAssertEqual(mem.season(for: climbing, on: d(2026, 11, 1), calendar: cal), .offSeason, "\(manual)")
        }
    }

    func test_primaryChange_keepsEventPrepDate() {
        var switched = skierWithClimbingMonths(.eventPrep)
        switched.setPrimarySport(climbing)
        XCTAssertEqual(switched.peakDate, d(2026, 12, 1))
        XCTAssertEqual(switched.season(for: climbing, on: d(2026, 11, 1), calendar: cal), .eventPrep)

        var removed = skierWithClimbingMonths(.eventPrep)
        removed.removeSport(ski)
        XCTAssertEqual(removed.peakDate, d(2026, 12, 1))
    }

    func test_switchPrimary_keepsDate_whenOldHasMonthsOrNewHasNone() {
        var oldHasMonths = skierWithClimbingMonths(.preSeason)
        oldHasMonths.seasonMonthsBySport[ski] = winter
        oldHasMonths.setPrimarySport(climbing)
        XCTAssertEqual(oldHasMonths.peakDate, d(2026, 12, 1))

        var newHasNone = skierWithClimbingMonths(.preSeason)
        newHasNone.seasonMonthsBySport = [:]
        newHasNone.setPrimarySport(climbing)
        XCTAssertEqual(newHasNone.peakDate, d(2026, 12, 1))
    }

    func test_removeSecondarySport_keepsSeasonOpener() {
        var mem = skierWithClimbingMonths(.preSeason)
        mem.removeSport(climbing)
        XCTAssertEqual(mem.primarySport, ski)
        XCTAssertEqual(mem.peakDate, d(2026, 12, 1))
    }

    // MARK: - Phase week counter on a primary change (4.14)

    /// Ten weeks into manual off-season on ski; climbing has no months.
    private func offSeasonSkier(climbing phase: SeasonPhase) -> TrainingMemory {
        var mem = skier()
        mem.seasonsBySport = [ski: .offSeason, climbing: phase]
        mem.phaseStartedAt = d(2026, 6, 1)
        return mem
    }

    func test_switchPrimary_stampsPhaseStart_whenPhaseChanges() {
        var mem = offSeasonSkier(climbing: .preSeason)
        mem.setPrimarySport(climbing, on: d(2026, 8, 12), calendar: cal)
        XCTAssertEqual(mem.phaseStartedAt, d(2026, 8, 12))
        XCTAssertEqual(mem.currentPhaseStart(on: d(2026, 8, 12), calendar: cal), d(2026, 8, 12))
    }

    func test_switchPrimary_keepsPhaseStart_whenPhaseIsTheSame() {
        var mem = offSeasonSkier(climbing: .offSeason)
        mem.setPrimarySport(climbing, on: d(2026, 8, 12), calendar: cal)
        XCTAssertEqual(mem.primarySport, climbing)
        XCTAssertEqual(mem.phaseStartedAt, d(2026, 6, 1))
    }

    func test_removePrimary_stampsPhaseStart_onlyWhenPhaseChanges() {
        var changed = offSeasonSkier(climbing: .preSeason)
        changed.removeSport(ski, on: d(2026, 8, 12), calendar: cal)
        XCTAssertEqual(changed.primarySport, climbing)
        XCTAssertEqual(changed.phaseStartedAt, d(2026, 8, 12))

        var same = offSeasonSkier(climbing: .offSeason)
        same.removeSport(ski, on: d(2026, 8, 12), calendar: cal)
        XCTAssertEqual(same.phaseStartedAt, d(2026, 6, 1))
    }

    func test_removeSecondarySport_keepsPhaseStart() {
        var mem = offSeasonSkier(climbing: .preSeason)
        mem.removeSport(climbing, on: d(2026, 8, 12), calendar: cal)
        XCTAssertEqual(mem.phaseStartedAt, d(2026, 6, 1))
    }

    // MARK: - Phase week counter when the months go away (4.16)

    /// Dec to Mar months on ski, so pre-season runs from October 6, over a
    /// manual pre-season and a June 1 stamp. Climbing has no months.
    private func preSeasonSkierWithMonths() -> TrainingMemory {
        var mem = skier()
        mem.seasonsBySport = [ski: .preSeason, climbing: .preSeason]
        mem.seasonMonthsBySport = [ski: winter]
        mem.phaseStartedAt = d(2026, 6, 1)
        return mem
    }

    private func assertCountCarriedOver(_ message: String, _ edit: (inout TrainingMemory) -> Void,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let now = d(2026, 11, 11)
        var mem = preSeasonSkierWithMonths()
        XCTAssertEqual(mem.currentPhaseStart(on: now, calendar: cal), d(2026, 10, 6), message, file: file, line: line)
        edit(&mem)
        XCTAssertEqual(mem.seasonForPlanner(weekOf: now, calendar: cal), .preSeason, message, file: file, line: line)
        XCTAssertEqual(mem.phaseStartedAt, d(2026, 10, 6), message, file: file, line: line)
        XCTAssertEqual(mem.currentPhaseStart(on: now, calendar: cal), d(2026, 10, 6), message, file: file, line: line)
    }

    func test_clearMonths_samePhase_carriesPhaseStartOver() {
        assertCountCarriedOver("months cleared") {
            $0.setSeasonMonths(nil, for: ski, on: d(2026, 11, 11), calendar: cal)
        }
    }

    func test_switchPrimary_toSportWithoutMonths_samePhase_carriesPhaseStartOver() {
        assertCountCarriedOver("switched to climbing") {
            $0.setPrimarySport(climbing, on: d(2026, 11, 11), calendar: cal)
        }
    }

    func test_removePrimaryWithMonths_samePhase_carriesPhaseStartOver() {
        assertCountCarriedOver("ski removed") {
            $0.removeSport(ski, on: d(2026, 11, 11), calendar: cal)
        }
    }

    func test_clearMonths_phaseChanges_stampsTheDate() {
        var mem = preSeasonSkierWithMonths()
        mem.seasonsBySport[ski] = .offSeason
        mem.setSeasonMonths(nil, for: ski, on: d(2026, 11, 11), calendar: cal)
        XCTAssertEqual(mem.phaseStartedAt, d(2026, 11, 11))
    }

    /// October 7 is in pre-season, but its week began October 5 in
    /// off-season, so the planner still holds off-season that week.
    func test_clearMonths_inTheWeekAPhaseTurns_readsTheWeekStart() {
        var mem = preSeasonSkierWithMonths()
        mem.seasonsBySport[ski] = .offSeason
        mem.setSeasonMonths(nil, for: ski, on: d(2026, 10, 7), calendar: cal)
        XCTAssertEqual(mem.phaseStartedAt, d(2026, 4, 1))
    }

    func test_clearSecondaryMonths_keepsPhaseStart() {
        var mem = preSeasonSkierWithMonths()
        mem.seasonMonthsBySport[climbing] = SeasonMonths(startMonth: 4, endMonth: 9)
        mem.setSeasonMonths(nil, for: climbing, on: d(2026, 11, 11), calendar: cal)
        XCTAssertEqual(mem.phaseStartedAt, d(2026, 6, 1))
    }

    func test_label() {
        XCTAssertEqual(winter.label(calendar: cal), "Dec to Mar")
        XCTAssertEqual(SeasonMonths(startMonth: 7, endMonth: 7).label(calendar: cal), "Jul")
        XCTAssertEqual(SeasonMonths(startMonth: 0, endMonth: 14).label(calendar: cal), "Jan to Dec")
    }
}
