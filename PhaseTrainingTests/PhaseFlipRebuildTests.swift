import XCTest
@testable import PhaseTraining

/// Program quality 1.7: a season-month phase flip that lands mid-week takes
/// effect at the next week rollover. The current week's hash holds through
/// Sunday, so foreground, cold launch and the drift subscription give one
/// answer, and the next week is planned in the new phase.
final class PhaseFlipRebuildTests: XCTestCase {

    private let cal = Calendar.current
    private let ski = Sport.catalog.first { $0.slug == "alpine-skiing" }!

    /// Noon local, so the training-week math never straddles midnight.
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: 12))!
    }

    // 2027-12-01 is a Wednesday: pre-season to in-season for a Dec-Mar skier.
    private var monday: Date { d(2027, 11, 29) }
    private var flipWednesday: Date { d(2027, 12, 1) }
    private var sunday: Date { d(2027, 12, 5) }
    private var nextMonday: Date { d(2027, 12, 6) }

    private func skier() -> TrainingMemory {
        var m = TrainingMemory()
        m.sports = [ski]
        m.primarySport = ski
        m.seasonMonthsBySport = [ski: SeasonMonths(startMonth: 12, endMonth: 3)]
        m.equipment = [.fullGym]
        m.experience = .intermediate
        m.sessionMinutes = 60
        m.liftDaysPerWeek = 3
        m.onboardedAt = d(2027, 1, 1)
        return m
    }

    private func makeStore(today: Date, suite: String = #function) -> PlanStore {
        let name = "PhaseFlipRebuildTests.\(suite)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return PlanStore(defaults: defaults, today: today)
    }

    func test_fixture_flipIsMidWeek() {
        let m = skier()
        XCTAssertEqual(cal.component(.weekday, from: flipWednesday), 4, "fixture: Dec 1 2027 is a Wednesday")
        XCTAssertEqual(m.season(for: ski, on: d(2027, 11, 30), calendar: cal), .preSeason)
        XCTAssertEqual(m.season(for: ski, on: flipWednesday, calendar: cal), .inSeason)
    }

    func test_hash_holdsThroughTheFlipWeek_andMovesAtRollover() {
        let m = skier()
        let weekHash = m.planInputsHash(on: monday, calendar: cal)
        XCTAssertEqual(m.planInputsHash(on: flipWednesday, calendar: cal), weekHash,
                       "the flip day must not move the current week's hash")
        XCTAssertEqual(m.planInputsHash(on: sunday, calendar: cal), weekHash)
        XCTAssertNotEqual(m.planInputsHash(on: nextMonday, calendar: cal), weekHash,
                          "the next week carries the new phase")
    }

    func test_plannerSeason_isTheWeekStartPhase() {
        let m = skier()
        XCTAssertEqual(m.seasonForPlanner(weekOf: flipWednesday, calendar: cal), .preSeason)
        XCTAssertEqual(m.seasonForPlanner(weekOf: nextMonday, calendar: cal), .inSeason)
    }

    func test_flipWednesday_doesNotRebuildTheCurrentWeek() {
        let m = skier()
        let store = makeStore(today: monday)
        _ = store.generate(from: m, today: monday)
        let hash = store.plan?.inputsHash
        XCTAssertEqual(hash, m.planInputsHash(on: monday, calendar: cal))
        XCTAssertFalse(store.needsRegeneration(for: m, today: flipWednesday),
                       "launch on the flip day keeps the week")
        XCTAssertFalse(store.needsRegeneration(for: m, today: sunday))
        XCTAssertTrue(store.needsRegeneration(for: m, today: nextMonday))
    }

    func test_nextWeek_isPlannedInTheNewPhase() {
        let m = skier()
        let pre = WeeklyShape.resolve(primarySport: ski, season: .preSeason).description
        let inSeason = WeeklyShape.resolve(primarySport: ski, season: .inSeason).description
        XCTAssertNotEqual(pre, inSeason, "fixture: the two phases need distinct shapes")

        let flipWeek = Planner.generate(memory: m, routines: [], today: flipWednesday, calendar: cal)
        let next = Planner.generate(memory: m, routines: [], today: nextMonday, calendar: cal)
        let reasons: (WeekPlan) -> String = { $0.days.compactMap(\.generatedReason).joined(separator: "\n") }

        XCTAssertTrue(reasons(flipWeek).contains(pre), "a rebuild on the flip day stays in pre-season")
        XCTAssertFalse(reasons(flipWeek).contains(inSeason))
        XCTAssertTrue(reasons(next).contains(inSeason), "the next week is in-season")
        XCTAssertEqual(next.inputsHash, m.planInputsHash(on: nextMonday, calendar: cal))
        XCTAssertEqual(flipWeek.inputsHash, m.planInputsHash(on: monday, calendar: cal))
    }

    // MARK: program quality 1.11: a staged week reads its own phase

    func test_planClock_readsTheStagedWeeksPhaseAndWeek() {
        var m = skier()
        m.planClock = nextMonday
        XCTAssertEqual(m.seasonForPlanner, .inSeason)
        XCTAssertEqual(m.weeksInCurrentPhase, 1, "Dec 1 to Dec 6 is week 1 of in-season")
        m.planClock = d(2027, 11, 1)
        XCTAssertEqual(m.seasonForPlanner, .preSeason)
        XCTAssertEqual(m.weeksInCurrentPhase, 4, "pre-season runs from Oct 6; Nov 1 is week 4")
    }

    /// The lift days of a plan built for `today` serve the authored routines
    /// of that week's phase, whatever the wall clock says. Pre-season in
    /// November 2027 and in-season in December 2027 cover both sides of any
    /// real date the suite runs on.
    func test_stagedWeek_liftDaysServeThatWeeksPhase() {
        let m = skier()
        let slug = AuthoredRoutineSelector.writtenPoolSlug(sportSlug: ski.slug, discipline: m.skiDiscipline)
        func pool(_ phase: SeasonPhase) -> Set<Int> {
            Set(AuthoredRoutineSelector.candidates(sportSlug: slug, phase: phase, experience: m.experience))
                .union(AuthoredRoutineSelector.candidates(sportSlug: ski.slug, phase: phase, experience: m.experience))
        }
        let pre = pool(.preSeason), inSeason = pool(.inSeason)
        XCTAssertFalse(pre.isEmpty)
        XCTAssertFalse(inSeason.isEmpty)
        XCTAssertTrue(pre.isDisjoint(with: inSeason), "fixture: the phases need distinct routines")

        for (today, phase, expected, other) in [(d(2027, 11, 1), SeasonPhase.preSeason, pre, inSeason),
                                               (nextMonday, .inSeason, inSeason, pre)] {
            let plan = Planner.generate(memory: m, routines: [], today: today, calendar: cal)
            let served = plan.days.compactMap { $0.generatedWorkout?.authoredRoutineId }
            XCTAssertFalse(served.isEmpty, "\(phase): no authored lift day")
            XCTAssertTrue(Set(served).isSubset(of: expected), "\(phase): served \(served)")
            XCTAssertTrue(Set(served).isDisjoint(with: other), "\(phase): served the other phase's routine")
        }
    }
}
