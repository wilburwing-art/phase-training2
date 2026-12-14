import XCTest
@testable import PhaseTraining

/// Program quality 1.1: the phase on a date derives from the months a sport
/// is in season plus an optional peak date.
final class SeasonTimelineTests: XCTestCase {

    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private let winter = SeasonMonths(startMonth: 12, endMonth: 3)
    private let summer = SeasonMonths(startMonth: 6, endMonth: 8)

    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day))!
    }

    private func phase(_ date: Date, _ months: SeasonMonths, peak: Date? = nil) -> SeasonPhase {
        SeasonTimeline.phase(on: date, months: months, peakDate: peak, calendar: cal)
    }

    // MARK: - phase(on:)

    func test_wrappingSeason_decToMar() {
        XCTAssertEqual(phase(d(2027, 1, 15), winter), .inSeason)
        XCTAssertEqual(phase(d(2027, 3, 31), winter), .inSeason)
        XCTAssertEqual(phase(d(2027, 4, 1), winter), .offSeason)
        XCTAssertEqual(phase(d(2026, 10, 6), winter), .preSeason, "Oct 6 is 56 days before Dec 1")
        XCTAssertEqual(phase(d(2026, 10, 5), winter), .offSeason, "one day past the 8-week window")
        XCTAssertEqual(phase(d(2026, 9, 15), winter), .offSeason)
        XCTAssertEqual(phase(d(2026, 11, 30), winter), .preSeason)
        XCTAssertEqual(phase(d(2026, 12, 1), winter), .inSeason)
    }

    func test_nonWrappingSeason_junToAug() {
        XCTAssertEqual(phase(d(2027, 7, 1), summer), .inSeason)
        XCTAssertEqual(phase(d(2027, 4, 10), summer), .preSeason)
        XCTAssertEqual(phase(d(2027, 10, 1), summer), .offSeason)
        XCTAssertEqual(phase(d(2027, 8, 31), summer), .inSeason)
        XCTAssertEqual(phase(d(2027, 9, 1), summer), .offSeason)
    }

    func test_singleMonthSeason() {
        let may = SeasonMonths(startMonth: 5, endMonth: 5)
        XCTAssertEqual(phase(d(2027, 5, 1), may), .inSeason)
        XCTAssertEqual(phase(d(2027, 5, 31), may), .inSeason)
        XCTAssertEqual(phase(d(2027, 6, 1), may), .offSeason)
        XCTAssertEqual(phase(d(2027, 4, 30), may), .preSeason)
        XCTAssertEqual(phase(d(2027, 3, 6), may), .preSeason, "56 days before May 1")
        XCTAssertEqual(phase(d(2027, 3, 5), may), .offSeason)
        XCTAssertEqual(phase(d(2027, 12, 1), may), .offSeason)
    }

    func test_peakDate_winsInsideItsWindow_andStopsAfterIt() {
        let peak = d(2027, 3, 1)
        XCTAssertEqual(phase(d(2027, 2, 1), winter, peak: peak), .eventPrep)
        XCTAssertEqual(phase(d(2027, 3, 1), winter, peak: peak), .eventPrep, "the peak day itself is event prep")
        XCTAssertEqual(phase(d(2027, 1, 4), winter, peak: peak), .eventPrep, "window opens 8 weeks before")
        XCTAssertEqual(phase(d(2027, 1, 3), winter, peak: peak), .inSeason)
        XCTAssertEqual(phase(d(2027, 3, 2), winter, peak: peak), .inSeason)
        XCTAssertEqual(phase(d(2027, 5, 1), winter, peak: peak), .offSeason)
    }

    func test_peakDate_overridesPreAndOffSeason() {
        let peak = d(2026, 10, 20)
        XCTAssertEqual(phase(d(2026, 10, 10), winter, peak: peak), .eventPrep, "would be pre-season")
        XCTAssertEqual(phase(d(2026, 9, 1), winter, peak: peak), .eventPrep, "would be off-season")
        XCTAssertEqual(phase(d(2026, 10, 21), winter, peak: peak), .preSeason)
    }

    // MARK: - blocks

    func test_blocks_fromSep1_decToMar() {
        let start = d(2026, 9, 1)
        let blocks = SeasonTimeline.blocks(from: start, months: winter, peakDate: nil, calendar: cal)
        XCTAssertEqual(blocks.map(\.phase), [.offSeason, .preSeason, .inSeason, .offSeason])
        XCTAssertEqual(blocks.map(\.start), [d(2026, 9, 1), d(2026, 10, 6), d(2026, 12, 1), d(2027, 4, 1)])
        XCTAssertEqual(blocks.map(\.end), [d(2026, 10, 6), d(2026, 12, 1), d(2027, 4, 1), d(2027, 9, 1)])
        assertWellFormed(blocks, from: start, months: 12)
    }

    func test_blocks_startMidDay_coversFromStartOfDay() {
        let start = d(2026, 9, 1).addingTimeInterval(15 * 3600)
        let blocks = SeasonTimeline.blocks(from: start, months: summer, peakDate: nil, calendar: cal)
        XCTAssertEqual(blocks.first?.start, d(2026, 9, 1))
        XCTAssertEqual(blocks.last?.end, d(2027, 9, 1))
        assertWellFormed(blocks, from: d(2026, 9, 1), months: 12)
    }

    func test_blocks_withPeakDate_insertEventPrep() {
        let start = d(2026, 9, 1)
        let blocks = SeasonTimeline.blocks(from: start, months: winter, peakDate: d(2027, 3, 1), calendar: cal)
        XCTAssertEqual(blocks.map(\.phase), [.offSeason, .preSeason, .inSeason, .eventPrep, .inSeason, .offSeason])
        let prep = blocks.first { $0.phase == .eventPrep }
        XCTAssertEqual(prep?.start, d(2027, 1, 4))
        XCTAssertEqual(prep?.end, d(2027, 3, 2))
        assertWellFormed(blocks, from: start, months: 12)
    }

    func test_blocks_respectCount() {
        let start = d(2026, 9, 1)
        let blocks = SeasonTimeline.blocks(from: start, months: winter, peakDate: nil, count: 4, calendar: cal)
        XCTAssertEqual(blocks.map(\.phase), [.offSeason, .preSeason, .inSeason])
        XCTAssertEqual(blocks.last?.start, d(2026, 12, 1))
        XCTAssertEqual(blocks.last?.end, d(2027, 1, 1))
        assertWellFormed(blocks, from: start, months: 4)
        XCTAssertTrue(SeasonTimeline.blocks(from: start, months: winter, peakDate: nil, count: 0, calendar: cal).isEmpty)
    }

    func test_blocks_agreeWithPhaseOnEveryDay() {
        let start = d(2026, 9, 1)
        let peak = d(2027, 3, 1)
        let blocks = SeasonTimeline.blocks(from: start, months: winter, peakDate: peak, calendar: cal)
        for block in blocks {
            var day = block.start
            while day < block.end {
                XCTAssertEqual(phase(day, winter, peak: peak), block.phase, "\(day)")
                day = cal.date(byAdding: .day, value: 1, to: day)!
            }
        }
    }

    private func assertWellFormed(_ blocks: [SeasonTimeline.PhaseBlock], from start: Date, months: Int,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(blocks.first?.start, start, file: file, line: line)
        XCTAssertEqual(blocks.last?.end, cal.date(byAdding: .month, value: months, to: start), file: file, line: line)
        for (a, b) in zip(blocks, blocks.dropFirst()) {
            XCTAssertEqual(a.end, b.start, "blocks must be contiguous", file: file, line: line)
            XCTAssertNotEqual(a.phase, b.phase, "adjacent blocks must differ", file: file, line: line)
        }
        for b in blocks {
            XCTAssertLessThan(b.start, b.end, file: file, line: line)
            XCTAssertEqual(cal.startOfDay(for: b.start), b.start, file: file, line: line)
            XCTAssertEqual(cal.startOfDay(for: b.end), b.end, file: file, line: line)
        }
    }

    // MARK: - TrainingMemory storage

    func test_decode_withoutKeys_givesEmptyMaps() throws {
        let json = #"{"schemaVersion": 7, "sports": [], "defaultSeason": "off_season"}"#
        let m = try JSONDecoder().decode(TrainingMemory.self, from: Data(json.utf8))
        XCTAssertTrue(m.seasonMonthsBySport.isEmpty)
        XCTAssertTrue(m.focusByPhase.isEmpty)
    }

    func test_roundTrip_keepsWrappingMonthsAndPhaseFocus() throws {
        let ski = Sport(slug: "skiing", name: "Skiing")
        var m = TrainingMemory()
        m.seasonMonthsBySport = [ski: winter]
        m.focusByPhase = [.offSeason: .strength]
        let data = try JSONEncoder().encode(m)
        let back = try JSONDecoder().decode(TrainingMemory.self, from: data)
        XCTAssertEqual(back.seasonMonthsBySport, [ski: SeasonMonths(startMonth: 12, endMonth: 3)])
        XCTAssertEqual(back.focusByPhase, [.offSeason: .strength])
    }

    func test_emptyMaps_leaveThePlanHashAlone_andAnEntryMovesIt() {
        var m = TrainingMemory()
        let before = m.planInputsHash

        m.seasonMonthsBySport = [Sport(slug: "skiing", name: "Skiing"): winter]
        let withMonths = m.planInputsHash
        XCTAssertNotEqual(withMonths, before)
        m.seasonMonthsBySport[Sport(slug: "skiing", name: "Skiing")] = SeasonMonths(startMonth: 11, endMonth: 3)
        XCTAssertNotEqual(m.planInputsHash, withMonths, "a different start month moves the hash")
        m.seasonMonthsBySport = [:]
        XCTAssertEqual(m.planInputsHash, before)

        // Only the week's own phase focus joins the hash (program quality 2.1).
        let current = m.seasonForPlanner
        let other = SeasonPhase.allCases.first { $0 != current }!
        m.focusByPhase = [other: .endurance]
        XCTAssertEqual(m.planInputsHash, before, "another phase's focus leaves the week alone")
        m.focusByPhase = [current: .endurance]
        XCTAssertNotEqual(m.planInputsHash, before)
        m.focusByPhase = [:]
        XCTAssertEqual(m.planInputsHash, before)
    }
}
