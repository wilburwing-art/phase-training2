import XCTest
@testable import PhaseTraining

/// Program quality 4.2: the year calendar behind the Progress "Your year" card.
final class YearCalendarModelTests: XCTestCase {

    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Denver")!
        c.locale = Locale(identifier: "en_US")
        c.firstWeekday = 2
        return c
    }()

    private let winter = SeasonMonths(startMonth: 12, endMonth: 3)

    private var ski: Sport {
        Sport.catalog.first(where: { $0.slug == "alpine-skiing" })!
    }

    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day))!
    }

    private func memory(months: SeasonMonths? = nil, peak: Date? = nil) -> TrainingMemory {
        var m = TrainingMemory()
        m.sports = [ski]
        m.primarySport = ski
        if let months { m.seasonMonthsBySport[ski] = months }
        m.peakDate = peak
        return m
    }

    private func model(_ m: TrainingMemory, arc: [ArcWeek] = [], today: Date) -> YearCalendarModel {
        YearCalendarModel(memory: m, arc: arc, today: today, calendar: cal)
    }

    /// The arc as the planner projects it with no history: a deload every
    /// fourth week.
    private func projectedArc(from today: Date, weeks: Int = 53) -> [ArcWeek] {
        PlanArc.project(snapshots: [], sessions: [],
                        from: today.startOfTrainingWeek(calendar: cal),
                        weeks: weeks, calendar: cal)
    }

    // MARK: - Window

    func test_window_isTwelveMonthStartsFromTheFirstOfTodaysMonth() {
        let m = model(memory(months: winter), today: d(2026, 12, 15))
        XCTAssertEqual(m.monthStarts.count, 12)
        XCTAssertEqual(m.windowStart, d(2026, 12, 1))
        XCTAssertEqual(m.windowEnd, d(2027, 12, 1))
        XCTAssertEqual(m.monthStarts.first, d(2026, 12, 1))
        XCTAssertEqual(m.monthStarts.last, d(2027, 11, 1))
        XCTAssertTrue(m.monthStarts.allSatisfy { cal.component(.day, from: $0) == 1 })
    }

    // MARK: - Blocks

    func test_decToMarSeason_fromDec15() {
        let m = model(memory(months: winter), today: d(2026, 12, 15))
        XCTAssertTrue(m.hasSeasonMonths)
        XCTAssertEqual(m.blocks.map(\.phase), [.inSeason, .offSeason, .preSeason])
        XCTAssertEqual(m.blocks.map(\.start), [d(2026, 12, 1), d(2027, 4, 1), d(2027, 10, 6)])
        XCTAssertEqual(m.blocks.map(\.end), [d(2027, 4, 1), d(2027, 10, 6), d(2027, 12, 1)])
        XCTAssertEqual(m.blocks.map(\.isCurrent), [true, false, false])
    }

    func test_blockAtTheWindowEdge_hasARealEndDate() {
        let m = model(memory(months: winter), today: d(2026, 12, 15))
        let last = m.blocks.last!
        XCTAssertEqual(last.phase, .preSeason)
        XCTAssertEqual(last.end, d(2027, 12, 1), "the last day is Nov 30")
        XCTAssertFalse(last.endsAfterWindow)
        XCTAssertEqual(m.dateLine(for: last), "Oct 6 to Nov 30 · 8 weeks")
    }

    func test_decToMarSeason_fromJul1() {
        let m = model(memory(months: winter), today: d(2027, 7, 1))
        XCTAssertEqual(m.blocks.map(\.phase), [.offSeason, .preSeason, .inSeason, .offSeason])
        XCTAssertEqual(m.blocks.map(\.start),
                       [d(2027, 7, 1), d(2027, 10, 6), d(2027, 12, 1), d(2028, 4, 1)])
        XCTAssertEqual(m.blocks.map(\.end),
                       [d(2027, 10, 6), d(2027, 12, 1), d(2028, 4, 1), d(2028, 7, 1)])
        XCTAssertEqual(m.blocks.map(\.isCurrent), [true, false, false, false])
        XCTAssertEqual(m.blocks.map(\.endsAfterWindow), [false, false, false, true],
                       "off-season carries on past the window")
    }

    func test_peakDate_givesAnEventPrepBlock() {
        let m = model(memory(months: winter, peak: d(2027, 6, 1)), today: d(2026, 12, 15))
        let prep = m.blocks.first { $0.phase == .eventPrep }
        XCTAssertEqual(prep?.start, d(2027, 4, 6))
        XCTAssertEqual(prep?.end, d(2027, 6, 2), "the peak day itself is event prep")
    }

    func test_focusPerBlock_comesFromFocusByPhase() {
        var mem = memory(months: winter)
        mem.focusByPhase[.inSeason] = .strength
        mem.focusByPhase[.preSeason] = .endurance
        let m = model(mem, today: d(2026, 12, 15))
        XCTAssertEqual(m.blocks.map(\.focus), [.strength, .sportPerformance, .endurance])
    }

    func test_noMonths_oneBlockOverTheWindow() {
        var mem = memory()
        mem.seasonsBySport[ski] = .preSeason
        let m = model(mem, today: d(2026, 12, 15))
        XCTAssertFalse(m.hasSeasonMonths)
        XCTAssertEqual(m.blocks.count, 1)
        let b = m.blocks[0]
        XCTAssertEqual(b.phase, .preSeason)
        XCTAssertEqual(b.start, m.windowStart)
        XCTAssertEqual(b.end, m.windowEnd)
        XCTAssertTrue(b.isCurrent)
        XCTAssertTrue(b.endsAfterWindow)
        XCTAssertEqual(m.dateLine(for: b), "Now, no end date")
    }

    func test_noPrimarySport_usesTheDefaultSeason() {
        var mem = TrainingMemory()
        mem.defaultSeason = .maintenance
        let m = model(mem, today: d(2026, 12, 15))
        XCTAssertFalse(m.hasSeasonMonths)
        XCTAssertEqual(m.blocks.map(\.phase), [.maintenance])
        XCTAssertEqual(m.blocks[0].focus, .sportPerformance)
    }

    // MARK: - Deload marks

    func test_deloadMarks_equalTheWeeksProjectMarks() {
        let today = d(2026, 12, 15)
        let arc = projectedArc(from: today)
        let thisWeek = today.startOfTrainingWeek(calendar: cal)
        let m = model(memory(months: winter), arc: arc, today: today)

        let expected = arc.indices.filter { arc[$0].deloadWeek }.compactMap {
            cal.date(byAdding: .day, value: $0 * 7, to: thisWeek)
        }.filter { $0 < m.windowEnd }
        XCTAssertGreaterThan(expected.count, 10, "a deload every fourth week for a year")
        XCTAssertEqual(m.deloadWeekStarts, expected)
    }

    func test_deloadWeekStartingBeforeTheWindow_belongsToTheFirstBlock() {
        let today = d(2026, 12, 2)   // Wednesday; the week starts Mon Nov 30
        let arc = PlanArc.project(snapshots: [], sessions: [],
                                  from: today.startOfTrainingWeek(calendar: cal),
                                  currentChoice: .applied, weeks: 4, calendar: cal)
        XCTAssertTrue(arc[0].deloadWeek)
        let m = model(memory(months: winter), arc: arc, today: today)
        XCTAssertEqual(m.deloadWeekStarts.first, d(2026, 11, 30))
        XCTAssertLessThan(m.deloadWeekStarts[0], m.windowStart)
        XCTAssertEqual(m.blocks[0].deloadWeeks, 1)
    }

    func test_perBlockDeloadCounts_sumToTheMarks() {
        let today = d(2026, 12, 15)
        let m = model(memory(months: winter), arc: projectedArc(from: today), today: today)
        XCTAssertFalse(m.deloadWeekStarts.isEmpty)
        XCTAssertEqual(m.blocks.map(\.deloadWeeks).reduce(0, +), m.deloadWeekStarts.count)
    }

    // MARK: - Copy

    func test_dateLines() {
        let m = model(memory(months: winter), today: d(2026, 12, 15))
        XCTAssertEqual(m.dateLine(for: m.blocks[0]), "Now until Mar 31 · 15 weeks left")
        XCTAssertEqual(m.dateLine(for: m.blocks[1]), "Apr 1 to Oct 5 · 27 weeks")

        let later = model(memory(months: winter), today: d(2027, 7, 1))
        XCTAssertEqual(later.dateLine(for: later.blocks[3]), "From Apr 1")

        let allYear = model(memory(months: SeasonMonths(startMonth: 1, endMonth: 12)),
                            today: d(2026, 12, 15))
        XCTAssertEqual(allYear.blocks.count, 1)
        XCTAssertEqual(allYear.dateLine(for: allYear.blocks[0]), "Now, past Nov 2027")
    }

    func test_oneWeekLeft_isSingular() {
        let m = model(memory(months: winter), today: d(2027, 3, 28))
        XCTAssertEqual(m.dateLine(for: m.blocks[0]), "Now until Mar 31 · 1 week left")
    }

    func test_accessibilityLabel() {
        let today = d(2026, 12, 15)
        var mem = memory(months: winter)
        mem.focusByPhase[.inSeason] = .strength
        let plain = model(mem, today: today)
        XCTAssertEqual(plain.accessibilityLabel(for: plain.blocks[0]),
                       "In-season, Strength focus, Now until Mar 31, 15 weeks left")

        let withDeloads = model(mem, arc: projectedArc(from: today), today: today)
        let count = withDeloads.blocks[0].deloadWeeks
        XCTAssertGreaterThan(count, 1)
        XCTAssertEqual(withDeloads.accessibilityLabel(for: withDeloads.blocks[0]),
                       "In-season, Strength focus, Now until Mar 31, 15 weeks left, \(count) deload weeks")
    }

    // MARK: - Position

    func test_fraction_edgesAndClamping() {
        let m = model(memory(months: winter), today: d(2026, 12, 15))
        XCTAssertEqual(m.fraction(of: m.windowStart), 0)
        XCTAssertEqual(m.fraction(of: m.windowEnd), 1)
        XCTAssertEqual(m.fraction(of: d(2026, 6, 1)), 0)
        XCTAssertEqual(m.fraction(of: d(2028, 6, 1)), 1)
        XCTAssertEqual(m.todayFraction, 14.0 / 365.0, accuracy: 1e-9)
    }

    func test_fraction_countsCalendarDaysAcrossADSTChange() {
        // US clocks spring forward on Mar 14 2027, so Jan 1 to Mar 15 is 73
        // calendar days but 73 days less an hour of elapsed time.
        let m = model(memory(months: winter), today: d(2027, 1, 15))
        XCTAssertEqual(m.windowEnd, d(2028, 1, 1))
        XCTAssertEqual(m.fraction(of: d(2027, 3, 15)), 73.0 / 365.0, accuracy: 1e-9)
        XCTAssertEqual(m.fraction(of: d(2027, 3, 13)), 71.0 / 365.0, accuracy: 1e-9)
    }
}
