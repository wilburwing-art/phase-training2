import XCTest
@testable import PhaseTraining

/// Program quality 1.6: secondary-sport promotion reads the season timeline.
/// A secondary sport with season months is promoted when its months put it in
/// season on `today`, whatever its manual `seasonsBySport` entry says.
final class SecondarySportPromotionTests: XCTestCase {

    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private let climbing = Sport.catalog.first { $0.slug == "climbing" }!
    private let ski = Sport.catalog.first { $0.slug == "alpine-skiing" }!

    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day))!
    }

    private func slots(weekOf date: Date) -> [DayPlan?] {
        let kinds: [DayKind] = [.lift, .rest, .lift, .rest, .rest, .lift, .rest]
        return kinds.enumerated().map { i, kind in
            DayPlan(date: cal.date(byAdding: .day, value: i, to: date)!,
                    kind: kind, title: "fixture")
        }
    }

    private func memory(manual: SeasonPhase?, months: SeasonMonths?) -> TrainingMemory {
        var m = TrainingMemory()
        m.primarySport = climbing
        m.sports = [climbing, ski]
        m.seasonsBySport = [climbing: .maintenance]
        if let manual { m.seasonsBySport[ski] = manual }
        if let months { m.seasonMonthsBySport[ski] = months }
        return m
    }

    private func promotedSlugs(_ mem: TrainingMemory, today: Date) -> [String] {
        var s = slots(weekOf: today)
        Planner.applySecondarySportPromotion(&s, memory: mem, overrides: nil,
                                             today: today, calendar: cal)
        return s.compactMap { $0 }.filter { $0.kind == .sport }.compactMap { $0.sport?.slug }
    }

    private let winter = SeasonMonths(startMonth: 12, endMonth: 3)

    func test_monthsInSeason_promotesDespiteOffSeasonManualEntry() {
        let mem = memory(manual: .offSeason, months: winter)
        XCTAssertEqual(promotedSlugs(mem, today: d(2027, 1, 15)), ["alpine-skiing"])
    }

    func test_monthsOffSeason_doesNotPromoteDespiteInSeasonManualEntry() {
        let mem = memory(manual: .inSeason, months: winter)
        XCTAssertEqual(promotedSlugs(mem, today: d(2027, 7, 1)), [])
    }

    func test_monthsWithNoManualEntry_followTheTimeline() {
        let mem = memory(manual: nil, months: winter)
        XCTAssertEqual(promotedSlugs(mem, today: d(2027, 1, 15)), ["alpine-skiing"])
        XCTAssertEqual(promotedSlugs(mem, today: d(2027, 7, 1)), [])
    }

    func test_withoutMonths_manualEntryStillDecides() {
        XCTAssertEqual(promotedSlugs(memory(manual: .inSeason, months: nil), today: d(2027, 7, 1)),
                       ["alpine-skiing"])
        XCTAssertEqual(promotedSlugs(memory(manual: .offSeason, months: nil), today: d(2027, 1, 15)),
                       [])
    }

    func test_neitherMonthsNorEntry_defaultSeasonDoesNotPromote() {
        var mem = memory(manual: nil, months: nil)
        mem.defaultSeason = .inSeason
        XCTAssertEqual(promotedSlugs(mem, today: d(2027, 1, 15)), [])
    }

    func test_deselectedSportWithMonths_isNotPromoted() {
        var mem = memory(manual: .inSeason, months: winter)
        mem.sports = [climbing]
        XCTAssertEqual(promotedSlugs(mem, today: d(2027, 1, 15)), [])
    }
}
