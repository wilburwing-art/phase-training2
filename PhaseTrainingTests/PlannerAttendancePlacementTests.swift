// PlannerAttendancePlacementTests.swift — user model 2.1: an authored lift
// session on a weekday x length slot the person does not keep moves to a free
// day they keep more often (Planner.applyAttendancePlacement).
//
// Direct WeekPlan fixtures on the week of Monday 2026-05-11, plus the pass
// through Planner.generate with a real sport memory.

import XCTest
@testable import PhaseTraining

/// Builds an AdherenceModel from chosen per-weekday samples, so a test picks
/// which weekday x length slot is weak. Sample k of a weekday falls on that
/// weekday k weeks before the fixture week.
enum AttendanceFixture {

    struct Sample {
        var minutes: Int
        var happened: Bool
    }

    static func kept(_ n: Int, minutes: Int) -> [Sample] {
        Array(repeating: Sample(minutes: minutes, happened: true), count: n)
    }
    static func missed(_ n: Int, minutes: Int) -> [Sample] {
        Array(repeating: Sample(minutes: minutes, happened: false), count: n)
    }

    static func model(_ cells: [Weekday: [Sample]], weekMonday: Date, now: Date,
                      calendar: Calendar) -> AdherenceModel {
        let h = history(cells, weekMonday: weekMonday, calendar: calendar)
        return AdherenceModel(history: SessionLikelihoodEngine.History(outcomes: h.outcomes, missed: h.misses,
                                                                       sessionStarts: []),
                              snapshots: h.snapshots, sessions: [], defaultMinutes: 60,
                              now: now, calendar: calendar)
    }

    /// The same samples as the records a PlanStore holds.
    static func history(_ cells: [Weekday: [Sample]], weekMonday: Date, calendar: Calendar)
        -> (outcomes: [DayOutcome], misses: [MissedWorkoutEntry], snapshots: [WeekPlanSnapshot]) {
        var outcomes: [DayOutcome] = []
        var misses: [MissedWorkoutEntry] = []
        for (weekday, samples) in cells {
            for (k, s) in samples.enumerated() {
                let d = calendar.date(byAdding: .day, value: -7 * (k + 1) + weekday.rawValue - 1, to: weekMonday)!
                if s.happened {
                    outcomes.append(DayOutcome(
                        sessionId: Double(outcomes.count + 1), date: d.addingTimeInterval(18 * 3_600),
                        kind: .asPlanned, plannedDayKind: .lift, plannedTitle: nil, plannedRoutineId: nil,
                        plannedExercises: [], plannedWorkingSets: 0, plannedMinutes: s.minutes,
                        targetMinutes: nil, loggedTemplateId: "", loggedTitle: "",
                        loggedExercises: [], completedWorkingSets: 0, durationMinutes: 0, swaps: [],
                        dropped: [], added: [], recordedAt: d.addingTimeInterval(20 * 3_600)))
                } else {
                    // A missed day reads its length from a snapshot or the
                    // default; a one-day snapshot carries it.
                    misses.append(MissedWorkoutEntry(date: d, plannedKind: .lift, plannedTitle: nil,
                                                     resolution: .dropped,
                                                     loggedAt: d.addingTimeInterval(30 * 3_600)))
                }
            }
        }
        // Snapshot lengths for missed days, one snapshot per training week.
        var byWeek: [Date: [DayPlan]] = [:]
        for (weekday, samples) in cells {
            for (k, s) in samples.enumerated() where !s.happened {
                let d = calendar.date(byAdding: .day, value: -7 * (k + 1) + weekday.rawValue - 1, to: weekMonday)!
                var day = DayPlan(date: d, kind: .lift, title: "Lift")
                day.durationMinutes = s.minutes
                byWeek[d.startOfTrainingWeek(calendar: calendar), default: []].append(day)
            }
        }
        let snapshots = byWeek.map { start, days in
            WeekPlanSnapshot(weekStart: start,
                             plan: WeekPlan(days: days.sorted { $0.date < $1.date },
                                            generatedAt: start, inputsHash: "adh"),
                             actualSessionIDs: [], capturedAt: start)
        }
        return (outcomes, misses, snapshots)
    }
}

final class PlannerAttendancePlacementTests: XCTestCase {

    private typealias F = AttendanceFixture

    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Denver")!
        c.firstWeekday = 2
        return c
    }()

    /// Monday 2026-05-11.
    private var monday: Date { cal.date(from: DateComponents(year: 2026, month: 5, day: 11))! }
    private func date(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: monday)! }
    /// Sunday 2026-05-10 08:00: every day of the fixture week is after today.
    private var sundayBefore: Date { date(-1).addingTimeInterval(8 * 3_600) }

    private enum K { case lift(Int), plain(Int), rest, reasonedRest(String), sport }

    /// Mon...Sun. `lift(m)` is an authored lift of m minutes, `plain(m)` a
    /// season-engine lift (no authored routine).
    private func week(_ kinds: [K]) -> WeekPlan {
        var liftIndex = 0
        let days = kinds.enumerated().map { i, k -> DayPlan in
            switch k {
            case .lift(let m), .plain(let m):
                var authored: Int? = nil
                if case .lift = k { authored = 100 + i }
                let w = GeneratedWorkout(title: "Session \(liftIndex + 1)", summary: "", exercises: [],
                                         estimatedMinutes: m, provenance: "authored",
                                         authoredRoutineId: authored)
                var d = DayPlan(date: date(i), kind: .lift, title: w.title, generatedWorkout: w,
                                generatedReason: "authored")
                d.liftIndex = liftIndex
                liftIndex += 1
                return d
            case .rest:
                return DayPlan(date: date(i), kind: .rest, title: "Rest")
            case .reasonedRest(let r):
                return DayPlan(date: date(i), kind: .rest, title: "Rest", generatedReason: r)
            case .sport:
                return DayPlan(date: date(i), kind: .sport, title: "Climbing session")
            }
        }
        return WeekPlan(days: days, generatedAt: monday, inputsHash: "placement")
    }

    private func place(_ plan: WeekPlan, _ adherence: AdherenceModel?, overrides: WeekOverrides? = nil,
                       today: Date? = nil, held: [AttendanceMove]? = nil) -> WeekPlan {
        Planner.applyAttendancePlacement(plan: plan, adherence: adherence, overrides: overrides,
                                         defaultMinutes: 60, today: today ?? sundayBefore,
                                         heldMoves: held ?? [], calendar: cal)
    }

    /// Long Monday lifts missed 6 of 6, long Tuesdays kept 6 of 6.
    private func weakLongMonday(extra: [Weekday: [F.Sample]] = [:]) -> AdherenceModel {
        var cells: [Weekday: [F.Sample]] = [.monday: F.missed(6, minutes: 80),
                                            .tuesday: F.kept(6, minutes: 80)]
        cells.merge(extra) { _, new in new }
        let m = F.model(cells, weekMonday: monday, now: sundayBefore, calendar: cal)
        XCTAssertEqual(m.weakSlots().map(\.slot),
                       [AdherenceModel.Slot(weekday: .monday, length: .long, kind: .lift)])
        return m
    }

    private func lifts(_ p: WeekPlan) -> [DayPlan] { p.days.filter { $0.kind == .lift } }

    private func assertDatesAscend(_ p: WeekPlan, file: StaticString = #filePath, line: UInt = #line) {
        for i in 1..<p.days.count {
            XCTAssertEqual(cal.dateComponents([.day], from: p.days[i - 1].date, to: p.days[i].date).day, 1,
                           "day \(i) out of date order", file: file, line: line)
        }
    }

    private func moved(_ p: WeekPlan) -> [DayPlan] {
        p.days.filter { $0.generatedReason?.contains("Moved from") ?? false }
    }

    // MARK: - 1. No adherence, no weak slot

    func test_nilAdherence_andNoWeakSlot_areStrictNoOps() {
        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        XCTAssertEqual(place(plan, nil), plan)
        let allKept = F.model([.monday: F.kept(6, minutes: 80), .tuesday: F.kept(6, minutes: 80)],
                              weekMonday: monday, now: sundayBefore, calendar: cal)
        XCTAssertTrue(allKept.weakSlots().isEmpty)
        XCTAssertEqual(place(plan, allKept), plan)
    }

    // MARK: - 2. The move

    func test_weakLongMonday_movesToTheFreeTuesday() {
        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        let out = place(plan, weakLongMonday())
        let source = plan.days[0]

        XCTAssertEqual(out.days[1].kind, .lift)
        XCTAssertEqual(out.days[1].id, source.id)
        XCTAssertEqual(out.days[1].liftIndex, source.liftIndex)
        XCTAssertEqual(out.days[1].generatedWorkout, source.generatedWorkout)
        XCTAssertEqual(out.days[1].title, source.title)
        XCTAssertEqual(out.days[1].date, plan.days[1].date)
        XCTAssertTrue(out.days[1].generatedReason?.hasPrefix("authored · Moved from Mon: ") ?? false,
                      out.days[1].generatedReason ?? "nil")
        // Both days say why, in a line the app shows (user model 2.8).
        XCTAssertEqual(DayReason.line(for: out.days[1]),
                       out.attendanceMoves.map { "Moved from Mon: " + $0[0].reason })
        XCTAssertNotNil(DayReason.line(for: out.days[1]))
        XCTAssertNotNil(DayReason.line(for: out.days[0]))

        XCTAssertEqual(out.days[0].kind, .rest)
        XCTAssertEqual(out.days[0].date, source.date)
        XCTAssertNil(out.days[0].generatedWorkout)
        XCTAssertEqual(out.days[0].generatedReason,
                       "Rest. Your Session 1 session moved to Tue, a day you keep more often")

        XCTAssertEqual(lifts(out).count, lifts(plan).count)
        XCTAssertEqual(lifts(out).map(\.liftIndex), lifts(plan).map(\.liftIndex), "written order kept")
        assertDatesAscend(out)
        XCTAssertFalse(CNSBudgetEngine.violates(out))
        XCTAssertEqual(Array(out.days[2...]), Array(plan.days[2...]))
    }

    // MARK: - 3. Days that never move

    func test_protected_nonAuthored_andTodaysLift_stayPut() {
        let adherence = weakLongMonday()

        var protectedPlan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        protectedPlan.days[0].protected = true
        XCTAssertEqual(place(protectedPlan, adherence), protectedPlan)

        let engine = week([.plain(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        XCTAssertEqual(place(engine, adherence), engine)

        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        XCTAssertEqual(place(plan, adherence, today: monday.addingTimeInterval(6 * 3_600)), plan)
        // Control: the same week moves with today before it.
        XCTAssertEqual(moved(place(plan, adherence)).count, 1)
    }

    // MARK: - 4. Targets refused

    func test_reasonedRest_isNoTarget() {
        let plan = week([.lift(80), .reasonedRest("Tapering before 10K"), .lift(60), .rest, .lift(60), .rest, .rest])
        XCTAssertEqual(place(plan, weakLongMonday()), plan)
        // The shape's own rest is free.
        let shape = week([.lift(80), .reasonedRest(Planner.shapeRestReasonPrefix + "4-day plan"),
                          .lift(60), .rest, .lift(60), .rest, .rest])
        XCTAssertEqual(moved(place(shape, weakLongMonday())).count, 1)
    }

    func test_unavailableWeekday_isNoTarget() {
        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        var o = WeekOverrides(weekStart: monday)
        o.unavailableDays = [.tuesday]
        XCTAssertEqual(place(plan, weakLongMonday(), overrides: o), plan)
    }

    func test_pastDay_isNoTarget() {
        // Weak long Friday; today is Wednesday, so Mon to Wed are past or
        // today and Thursday carries a reason. Nothing is free.
        let fridayWeak = F.model([.friday: F.missed(6, minutes: 80), .tuesday: F.kept(6, minutes: 80),
                                  .saturday: F.kept(6, minutes: 80)],
                                 weekMonday: monday, now: sundayBefore, calendar: cal)
        let plan = week([.rest, .rest, .rest, .reasonedRest("Recovering from 10K"), .lift(80), .lift(60), .rest])
        XCTAssertEqual(place(plan, fridayWeak, today: date(2).addingTimeInterval(8 * 3_600)), plan)
        // Control: from the Sunday before, Tuesday (the kept day) takes it.
        let out = place(plan, fridayWeak)
        XCTAssertEqual(out.days[1].id, plan.days[4].id)
    }

    func test_dayBeyondTheNextLift_isNoTarget() {
        // Monday's next lift is Tuesday, so Wednesday would reorder sessions.
        let plan = week([.lift(80), .lift(60), .rest, .rest, .lift(60), .rest, .rest])
        let adherence = weakLongMonday(extra: [.wednesday: F.kept(6, minutes: 80)])
        XCTAssertEqual(place(plan, adherence), plan)
    }

    func test_dayBeforeAHardSportSession_isNoTarget() {
        let plan = week([.lift(80), .rest, .sport, .lift(60), .rest, .rest, .rest])
        var o = WeekOverrides(weekStart: monday)
        o.events = [WeekEvent(date: date(2), title: "Climbing", kind: .sportSession, intensity: .hard)]
        XCTAssertEqual(place(plan, weakLongMonday(), overrides: o), plan)
        // Control: a moderate session leaves Tuesday free.
        o.events[0].intensity = .moderate
        XCTAssertEqual(place(plan, weakLongMonday(), overrides: o).days[1].id, plan.days[0].id)
    }

    func test_raceBuffers_refuseTheTarget() {
        let plan = week([.lift(80), .rest, .rest, .rest, .lift(60), .rest, .rest])
        let adherence = weakLongMonday()
        // A moderate race Wednesday: Tuesday is its eve. Thursday is still
        // free, so the session goes there instead of Tuesday.
        var o = WeekOverrides(weekStart: monday)
        o.events = [WeekEvent(date: date(2), title: "10K", kind: .race, intensity: .moderate)]
        var out = place(plan, adherence, overrides: o)
        XCTAssertNotEqual(out.days[1].kind, .lift)
        // A hard race Thursday: Tuesday is two days out, Wednesday is its eve.
        o.events = [WeekEvent(date: date(3), title: "10K", kind: .race, intensity: .hard)]
        out = place(plan, adherence, overrides: o)
        XCTAssertNotEqual(out.days[1].kind, .lift)
        XCTAssertNotEqual(out.days[2].kind, .lift)
        // A hard event Tuesday (Tuesday off): Wednesday follows it, so the
        // session goes to Thursday.
        o.events = [WeekEvent(date: date(1), title: "Hike", kind: .sportSession, intensity: .hard)]
        o.unavailableDays = [.tuesday]
        out = place(plan, adherence, overrides: o)
        XCTAssertNotEqual(out.days[2].kind, .lift, "Wednesday follows a hard event")
        XCTAssertEqual(out.days[3].id, plan.days[0].id)
        // Control: with no event, Wednesday (nearer) takes it.
        o.events = []
        XCTAssertEqual(place(plan, adherence, overrides: o).days[2].id, plan.days[0].id)
    }

    func test_weakTarget_isNoTarget_evenAboveTheSource() {
        // Tuesday kept 1 of 7: above Monday's 0 of 6, but weak itself.
        let cells: [Weekday: [F.Sample]] = [
            .monday: F.missed(6, minutes: 80),
            .tuesday: F.kept(1, minutes: 80) + F.missed(6, minutes: 80),
            .saturday: F.kept(10, minutes: 80),
        ]
        let m = F.model(cells, weekMonday: monday, now: sundayBefore, calendar: cal)
        let mon = AdherenceModel.Slot(weekday: .monday, length: .long, kind: .lift)
        let tue = AdherenceModel.Slot(weekday: .tuesday, length: .long, kind: .lift)
        XCTAssertGreaterThan(m.rate(for: tue), m.rate(for: mon))
        XCTAssertTrue(m.weakSlots().contains { $0.slot == tue })
        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        XCTAssertEqual(place(plan, m), plan)
    }

    // MARK: - 5. CNS budget

    func test_moveMakingThreeHighCNSDaysInARow_isRefused() {
        // Tuesday would join Wednesday and Thursday's lifts.
        let plan = week([.lift(80), .rest, .lift(60), .lift(60), .rest, .rest, .rest])
        XCTAssertFalse(CNSBudgetEngine.violates(plan))
        XCTAssertEqual(place(plan, weakLongMonday()), plan)
    }

    // MARK: - 6. Sport days

    func test_sportDays_neverMove_andAreNeverTargets() {
        let adherence = weakLongMonday()
        // Monday is a sport day on the weak weekday: not a source.
        let sportMonday = week([.sport, .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        XCTAssertEqual(place(sportMonday, adherence), sportMonday)
        // Tuesday is a sport day: not a target, and nothing else is free in order.
        let sportTuesday = week([.lift(80), .sport, .lift(60), .rest, .lift(60), .rest, .rest])
        XCTAssertEqual(place(sportTuesday, adherence), sportTuesday)
    }

    // MARK: - 7. Two sources

    func test_twoWeakSources_longestFirstTakesTheBetterTarget() {
        // Mid-length Mondays and long Thursdays missed; Wednesdays kept at
        // both lengths; Tuesdays and the weekend have no record.
        let cells: [Weekday: [F.Sample]] = [
            .monday: F.missed(6, minutes: 60),
            .thursday: F.missed(6, minutes: 80),
            .wednesday: F.kept(6, minutes: 80) + F.kept(6, minutes: 60),
        ]
        let m = F.model(cells, weekMonday: monday, now: sundayBefore, calendar: cal)
        XCTAssertEqual(Set(m.weakSlots().map(\.slot)), [
            AdherenceModel.Slot(weekday: .monday, length: .medium, kind: .lift),
            AdherenceModel.Slot(weekday: .thursday, length: .long, kind: .lift),
        ])
        let plan = week([.lift(60), .rest, .rest, .lift(80), .rest, .rest, .rest])
        let out = place(plan, m)
        XCTAssertEqual(out.days[2].id, plan.days[3].id, "the long Thursday takes Wednesday")
        XCTAssertEqual(out.days[1].id, plan.days[0].id, "Monday then takes Tuesday, before Wednesday")
        XCTAssertEqual(lifts(out).map(\.liftIndex), [0, 1])
        XCTAssertEqual(moved(out).count, 2)
        assertDatesAscend(out)
    }

    // MARK: - 8. Through Planner.generate

    /// Day content without the per-build random `id`.
    private func content(_ days: [DayPlan]) -> [DayPlan] {
        days.map { var d = $0; d.id = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!; return d }
    }

    func test_generate_movesAWeakAuthoredLift_andKeepsTheLiftCount() {
        let calendar = Calendar.current
        let today = calendar.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: 8))!
        let weekMonday = calendar.startOfDay(for: today)
        let routines = CoachDatabase.shared.listRoutines()
        var authoredSeen = 0
        var movedAny = 0
        for slug in ["alpine-skiing", "climbing", "trail-running"] {
            for season in [SeasonPhase.offSeason, .preSeason] {
                let sport = Sport.resolve(slug: slug)
                var memory = TrainingMemory()
                memory.primarySport = sport
                memory.sports = [sport]
                memory.seasonsBySport = [sport: season]
                memory.defaultSeason = season
                memory.equipment = [.fullGym]
                memory.experience = .intermediate
                memory.sessionMinutes = 60
                memory.liftDaysPerWeek = 4
                memory.onboardedAt = weekMonday
                memory.phaseStartedAt = weekMonday
                let label = "\(slug) \(season)"

                let normal = Planner.generate(memory: memory, routines: routines, today: today, calendar: calendar)
                let withNil = Planner.generate(memory: memory, routines: routines, today: today,
                                               calendar: calendar, adherence: nil)
                XCTAssertEqual(content(withNil.days), content(normal.days), label)

                let authored = normal.days.filter {
                    $0.kind == .lift && $0.generatedWorkout?.authoredRoutineId != nil
                        && calendar.startOfDay(for: $0.date) > weekMonday
                }
                authoredSeen += authored.count
                for day in authored {
                    let weekday = Weekday.from(date: day.date, calendar: calendar)
                    let minutes = day.durationMinutes ?? day.generatedWorkout?.estimatedMinutes ?? memory.sessionMinutes
                    var cells: [Weekday: [F.Sample]] = [weekday: F.missed(6, minutes: minutes)]
                    for other in Weekday.allCases where other != weekday { cells[other] = F.kept(6, minutes: minutes) }
                    let adherence = F.model(cells, weekMonday: weekMonday, now: today, calendar: calendar)
                    let plan = Planner.generate(memory: memory, routines: routines, today: today,
                                                calendar: calendar, adherence: adherence)
                    let l = "\(label) \(weekday)"
                    XCTAssertEqual(lifts(plan).count, lifts(normal).count, l)
                    XCTAssertEqual(lifts(plan).map(\.liftIndex), lifts(normal).map(\.liftIndex), l)
                    XCTAssertEqual(plan.days.map(\.date), normal.days.map(\.date), l)
                    XCTAssertFalse(CNSBudgetEngine.violates(plan), l)
                    XCTAssertEqual(plan.days.filter { $0.kind == .sport }.map(\.date),
                                   normal.days.filter { $0.kind == .sport }.map(\.date), "\(l): sport days stay")
                    guard let landed = moved(plan).first else { continue }
                    movedAny += 1
                    XCTAssertEqual(landed.liftIndex, day.liftIndex, l)
                    XCTAssertEqual(landed.generatedWorkout, day.generatedWorkout, l)
                    XCTAssertEqual(plan.days.first { calendar.isDate($0.date, inSameDayAs: day.date) }?.kind, .rest, l)
                }
            }
        }
        XCTAssertGreaterThan(authoredSeen, 0, "no authored lift after today in any week")
        XCTAssertGreaterThan(movedAny, 0, "no weak authored lift moved")
    }

    // MARK: - 9. A move holds for its week (2.7)

    func test_heldMove_standsOnLaterRebuilds() {
        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        let first = place(plan, weakLongMonday())
        XCTAssertEqual(first.attendanceMoves?.map(\.from), [date(0)])
        XCTAssertEqual(first.attendanceMoves?.map(\.to), [date(1)])
        // Monday (the source), Tuesday (the target), and after both; with the
        // slot still weak and with no adherence record at all.
        for offset in [0, 1, 2, 6] {
            for adherence in [weakLongMonday(), nil] {
                let out = place(plan, adherence, today: date(offset).addingTimeInterval(8 * 3_600),
                                held: first.attendanceMoves)
                XCTAssertEqual(out.days.map(\.kind), first.days.map(\.kind), "day \(offset)")
                XCTAssertEqual(out.days[1], first.days[1], "day \(offset)")
                XCTAssertEqual(out.days[0].generatedReason, first.days[0].generatedReason)
                XCTAssertEqual(out.attendanceMoves, first.attendanceMoves)
            }
        }
        // Control: with nothing held, Monday's rebuild leaves the lift on Monday.
        XCTAssertEqual(place(plan, weakLongMonday(), today: date(0)).days[0].kind, .lift)
    }

    func test_heldMove_twoMoves_replayInOrder() {
        let cells: [Weekday: [F.Sample]] = [
            .monday: F.missed(6, minutes: 60),
            .thursday: F.missed(6, minutes: 80),
            .wednesday: F.kept(6, minutes: 80) + F.kept(6, minutes: 60),
        ]
        let m = F.model(cells, weekMonday: monday, now: sundayBefore, calendar: cal)
        let plan = week([.lift(60), .rest, .rest, .lift(80), .rest, .rest, .rest])
        let first = place(plan, m)
        XCTAssertEqual(first.attendanceMoves?.count, 2)
        for offset in 0...6 {
            let out = place(plan, m, today: date(offset), held: first.attendanceMoves)
            XCTAssertEqual(out.days.map(\.kind), first.days.map(\.kind), "day \(offset)")
            XCTAssertEqual(out.attendanceMoves, first.attendanceMoves, "day \(offset)")
        }
    }

    func test_heldMove_yieldsToTheUser_andToAnotherWeek() {
        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        let held = place(plan, weakLongMonday()).attendanceMoves
        let tuesday = date(1).addingTimeInterval(8 * 3_600)

        var off = WeekOverrides(weekStart: monday)
        off.unavailableDays = [.tuesday]
        XCTAssertEqual(place(plan, nil, overrides: off, today: tuesday, held: held).days, plan.days)

        var pinned = plan
        pinned.days[0].protected = true
        XCTAssertEqual(place(pinned, nil, today: tuesday, held: held).days, pinned.days)

        var custom = WeekOverrides(weekStart: monday)
        custom.customRoutineByDate = [date(1): "saved"]
        XCTAssertEqual(place(plan, nil, overrides: custom, today: date(3), held: held).days, plan.days)

        let lastWeek = held!.map {
            AttendanceMove(from: cal.date(byAdding: .day, value: -7, to: $0.from)!,
                           to: cal.date(byAdding: .day, value: -7, to: $0.to)!, reason: $0.reason)
        }
        XCTAssertEqual(place(plan, nil, held: lastWeek), plan, "another week's move is dropped")
    }

    func test_heldMove_toAPastDay_ignoresALaterEvent() {
        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        let held = place(plan, weakLongMonday()).attendanceMoves
        // A hard race added for Thursday: Tuesday sits two days before it.
        var o = WeekOverrides(weekStart: monday)
        o.events = [WeekEvent(date: date(3), title: "10K", kind: .race, intensity: .hard)]
        XCTAssertEqual(place(plan, nil, overrides: o, today: date(1), held: held).days[0].kind, .lift)
        XCTAssertEqual(place(plan, nil, overrides: o, today: date(2), held: held).days[1].kind, .lift)
    }

    func test_attendanceMoves_roundTrip_andOldPlansDecode() throws {
        let plan = week([.lift(80), .rest, .lift(60), .rest, .lift(60), .rest, .rest])
        let moved = place(plan, weakLongMonday())
        XCTAssertNotNil(moved.attendanceMoves)
        XCTAssertEqual(try JSONDecoder().decode(WeekPlan.self, from: JSONEncoder().encode(moved)), moved)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(moved)) as? [String: Any])
        json.removeValue(forKey: "attendanceMoves")
        let old = try JSONDecoder().decode(WeekPlan.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.attendanceMoves)
        XCTAssertEqual(old.days, moved.days)
    }

    func test_planStore_midWeekRebuilds_keepTheMovedLift() {
        let calendar = Calendar.current
        let today = calendar.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: 8))!
        let weekMonday = calendar.startOfDay(for: today)
        func store() -> PlanStore {
            let suite = "attendance-hold-\(UUID().uuidString)"
            let store = PlanStore(defaults: UserDefaults(suiteName: suite)!, today: today)
            addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
            return store
        }
        var moves = 0
        for slug in ["alpine-skiing", "climbing", "trail-running"] {
            for season in [SeasonPhase.offSeason, .preSeason] {
                let sport = Sport.resolve(slug: slug)
                var memory = TrainingMemory()
                memory.primarySport = sport
                memory.sports = [sport]
                memory.seasonsBySport = [sport: season]
                memory.defaultSeason = season
                memory.equipment = [.fullGym]
                memory.experience = .intermediate
                memory.sessionMinutes = 60
                memory.liftDaysPerWeek = 4
                memory.onboardedAt = weekMonday
                memory.phaseStartedAt = weekMonday
                let authored = store().generate(from: memory, today: today).days.filter {
                    $0.kind == .lift && $0.generatedWorkout?.authoredRoutineId != nil
                        && calendar.startOfDay(for: $0.date) > weekMonday
                }
                for day in authored {
                    let weekday = Weekday.from(date: day.date, calendar: calendar)
                    let minutes = day.durationMinutes ?? day.generatedWorkout?.estimatedMinutes ?? memory.sessionMinutes
                    var cells: [Weekday: [F.Sample]] = [weekday: F.missed(6, minutes: minutes)]
                    for other in Weekday.allCases where other != weekday { cells[other] = F.kept(6, minutes: minutes) }
                    let h = F.history(cells, weekMonday: weekMonday, calendar: calendar)
                    let planStore = store()
                    planStore.dayOutcomes = h.outcomes
                    planStore.missedWorkouts = h.misses
                    planStore.pastPlans = h.snapshots
                    let first = planStore.generate(from: memory, today: today)
                    guard let landed = moved(first).first,
                          let landedOffset = first.days.firstIndex(where: { $0.id == landed.id }) else { continue }
                    moves += 1
                    let sourceOffset = weekday.rawValue - 1
                    for offset in [sourceOffset, landedOffset, 6] {
                        let now = calendar.date(byAdding: .day, value: offset, to: today)!
                        let rebuilt = planStore.generate(from: memory, today: now)
                        let l = "\(slug) \(season) \(weekday), rebuilt on day \(offset)"
                        XCTAssertEqual(rebuilt.days.map(\.kind), first.days.map(\.kind), l)
                        XCTAssertEqual(rebuilt.days[landedOffset].liftIndex, landed.liftIndex, l)
                        XCTAssertEqual(rebuilt.days[sourceOffset].kind, .rest, l)
                    }
                }
            }
        }
        XCTAssertGreaterThan(moves, 0, "no weak authored lift moved")
    }

    // MARK: - 10. Dragging a placed lift (2.11)

    func test_planStore_draggingOrFocusingAPlacedLift_keepsTheWeakDayAtRest() {
        let calendar = Calendar.current
        let today = calendar.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: 8))!
        let weekMonday = calendar.startOfDay(for: today)
        var drags = 0
        for slug in ["alpine-skiing", "climbing", "trail-running"] {
            for season in [SeasonPhase.offSeason, .preSeason, .inSeason] {
                for liftCount in [2, 3, 4] {
                    let sport = Sport.resolve(slug: slug)
                    var memory = TrainingMemory()
                    memory.primarySport = sport
                    memory.sports = [sport]
                    memory.seasonsBySport = [sport: season]
                    memory.defaultSeason = season
                    memory.equipment = [.fullGym]
                    memory.experience = .intermediate
                    memory.sessionMinutes = 60
                    memory.liftDaysPerWeek = liftCount
                    memory.onboardedAt = weekMonday
                    memory.phaseStartedAt = weekMonday
                    for weekday in Weekday.allCases {
                        var cells: [Weekday: [F.Sample]] = [:]
                        for minutes in [40, 60, 80] {
                            for d in Weekday.allCases {
                                cells[d, default: []] += d == weekday ? F.missed(6, minutes: minutes) : F.kept(6, minutes: minutes)
                            }
                        }
                        let h = F.history(cells, weekMonday: weekMonday, calendar: calendar)
                        func placed() -> (PlanStore, WeekPlan) {
                            let suite = "attendance-drag-\(UUID().uuidString)"
                            let store = PlanStore(defaults: UserDefaults(suiteName: suite)!, today: today)
                            addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
                            store.dayOutcomes = h.outcomes
                            store.missedWorkouts = h.misses
                            store.pastPlans = h.snapshots
                            return (store, store.generate(from: memory, today: today))
                        }
                        let (_, first) = placed()
                        guard let move = first.attendanceMoves?.first,
                              let from = first.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: move.from) }),
                              let to = first.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: move.to) })
                        else { continue }
                        // A focus on the placed lift changes no day (2.20).
                        let (focused, _) = placed()
                        focused.setLiftFocus(.push, on: first.days[to].date, memory: memory, today: today)
                        XCTAssertEqual(focused.plan?.days.map(\.kind), first.days.map(\.kind),
                                       "\(slug) \(season) \(liftCount) lifts, \(weekday) weak, focus on the placed lift")
                        for target in first.days.indices where target > to && target != from && first.days[target].kind == .rest {
                            let (store, plan) = placed()
                            store.swap(sourceDate: plan.days[to].date, targetDate: plan.days[target].date,
                                       memory: memory, today: today)
                            let after = store.plan!
                            drags += 1
                            let l = "\(slug) \(season) \(liftCount) lifts, \(from)->\(to), dragged to \(target)"
                            XCTAssertEqual(after.days[from].kind, .rest, l)
                            XCTAssertEqual(after.days[target].kind, .lift, l)
                            XCTAssertEqual(lifts(after).count, lifts(plan).count, l)
                            XCTAssertEqual(after.days.filter { $0.kind == .sport }.count,
                                           plan.days.filter { $0.kind == .sport }.count, l)
                            XCTAssertFalse(CNSBudgetEngine.violates(after), l)
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(drags, 0, "no placed lift to drag")
    }

    // MARK: - 11. Booking the weak day (2.24)

    func test_planStore_bookingTheWeakDay_keepsThePlacedLift() throws {
        let calendar = Calendar.current
        let today = calendar.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: 8))!
        let weekMonday = calendar.startOfDay(for: today)
        var weeks = 0, drags = 0, compared = 0
        for slug in ["alpine-skiing", "climbing", "trail-running"] {
            for season in [SeasonPhase.offSeason, .preSeason, .inSeason] {
                for liftCount in [2, 3, 4] {
                    let sport = Sport.resolve(slug: slug)
                    var memory = TrainingMemory()
                    memory.primarySport = sport
                    memory.sports = [sport]
                    memory.seasonsBySport = [sport: season]
                    memory.defaultSeason = season
                    memory.equipment = [.fullGym]
                    memory.experience = .intermediate
                    memory.sessionMinutes = 60
                    memory.liftDaysPerWeek = liftCount
                    memory.onboardedAt = weekMonday
                    memory.phaseStartedAt = weekMonday
                    for weekday in Weekday.allCases {
                        var cells: [Weekday: [F.Sample]] = [:]
                        for minutes in [40, 60, 80] {
                            for d in Weekday.allCases {
                                cells[d, default: []] += d == weekday ? F.missed(6, minutes: minutes) : F.kept(6, minutes: minutes)
                            }
                        }
                        let h = F.history(cells, weekMonday: weekMonday, calendar: calendar)
                        func placed() -> (PlanStore, WeekPlan) {
                            let suite = "attendance-book-\(UUID().uuidString)"
                            let store = PlanStore(defaults: UserDefaults(suiteName: suite)!, today: today)
                            addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
                            store.dayOutcomes = h.outcomes
                            store.missedWorkouts = h.misses
                            store.pastPlans = h.snapshots
                            return (store, store.generate(from: memory, today: today))
                        }
                        let (_, first) = placed()
                        guard first.attendanceMoves?.count == 1, let move = first.attendanceMoves?.first,
                              let from = first.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: move.from) }),
                              let to = first.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: move.to) })
                        else { continue }
                        weeks += 1
                        let name = "\(slug) \(season) \(liftCount) lifts, \(from)->\(to)"

                        func check(_ edit: String, _ kind: DayKind, _ act: (PlanStore, WeekPlan) throws -> Void) rethrows {
                            let (store, plan) = placed()
                            try act(store, plan)
                            store.generate(from: memory, today: today)
                            let after = store.plan!.days
                            let l = "\(name), \(edit): \(after.map(\.kind))"
                            XCTAssertEqual(after[from].kind, kind, l)
                            XCTAssertEqual(after[to].kind, .lift, l)
                            XCTAssertEqual(after[to].liftIndex, plan.days[to].liftIndex, l)
                            // 2.28: the app moved it, so it keeps the move's reason.
                            XCTAssertEqual(after[to].generatedReason, Planner.attendanceMoveNote(from: move.from, reason: move.reason), l)
                            // The CNS budget and the rest-day reserve may still
                            // give up a lift in a week the added day overfills.
                            var booked = plan
                            booked.days[from].kind = kind
                            guard !CNSBudgetEngine.violates(booked),
                                  booked.days.contains(where: { $0.kind == .rest }) else { return }
                            compared += 1
                            for i in after.indices where i != from && i != to {
                                XCTAssertEqual(after[i].kind, plan.days[i].kind, "\(l), day \(i)")
                            }
                        }
                        check("sheet lift", .lift) { store, plan in
                            store.setLiftFocus(.push, on: plan.days[from].date, memory: memory, today: today)
                        }
                        try check("coach lift", .lift) { store, plan in
                            store.applyAccepted(try XCTUnwrap(store.propose([
                                .addSession(date: plan.days[from].date, kind: .lift, title: "Lift", routineId: nil, sport: nil, note: nil)])))
                        }
                        try check("coach sport", .sport) { store, plan in
                            store.applyAccepted(try XCTUnwrap(store.propose([
                                .addSession(date: plan.days[from].date, kind: .sport, title: "Session", routineId: nil, sport: sport, note: nil)])))
                        }
                        for dragged in first.days.indices
                        where dragged != from && dragged != to && first.days[dragged].kind != .rest {
                            drags += 1
                            let (store, plan) = placed()
                            store.swap(sourceDate: plan.days[dragged].date, targetDate: plan.days[from].date,
                                       memory: memory, today: today)
                            let after = store.plan!.days
                            let l = "\(name), dragged \(dragged): \(after.map(\.kind))"
                            XCTAssertEqual(after[from].kind, plan.days[dragged].kind, l)
                            XCTAssertEqual(after[dragged].kind, .rest, l)
                            XCTAssertEqual(after[to].kind, .lift, l)
                            XCTAssertEqual(after[to].liftIndex, plan.days[to].liftIndex, l)
                            XCTAssertEqual(after[to].generatedReason, Planner.attendanceMoveNote(from: move.from, reason: move.reason), l)
                            if plan.days[dragged].kind == .lift {
                                XCTAssertEqual(after[from].generatedReason, "You moved this workout here", l)
                            }
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(weeks, 0, "no placed week")
        XCTAssertGreaterThan(drags, 0, "nothing to drag")
        XCTAssertGreaterThan(compared, 0, "every added day overfilled its week")
        print("2.24: \(weeks) placed weeks, \(drags) drags, \(compared) weeks compared day by day")
    }

    // MARK: - 12. A saved workout on the weak day (2.27)

    /// Today's schedule sheet and template editor (`scheduleSavedWorkout`) and
    /// Today's wheel (`switchWorkout`) put a saved workout on the weak day.
    /// After a rebuild the saved workout is there and the placed lift keeps its
    /// new day. The wheel's planned stop takes the pin back.
    func test_planStore_savedWorkoutOnTheWeakDay_keepsThePlacedLift() throws {
        let calendar = Calendar.current
        let today = calendar.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: 8))!
        let weekMonday = calendar.startOfDay(for: today)
        var weeks = 0, otherEdits = 0, dayResets = 0, dragged = 0
        for slug in ["alpine-skiing", "trail-running"] {
            for liftCount in [2, 3] {
                let sport = Sport.resolve(slug: slug)
                var memory = TrainingMemory()
                memory.primarySport = sport
                memory.sports = [sport]
                memory.seasonsBySport = [sport: .offSeason]
                memory.defaultSeason = .offSeason
                memory.equipment = [.fullGym]
                memory.experience = .intermediate
                memory.sessionMinutes = 60
                memory.liftDaysPerWeek = liftCount
                memory.onboardedAt = weekMonday
                memory.phaseStartedAt = weekMonday
                for weekday in Weekday.allCases {
                    var cells: [Weekday: [F.Sample]] = [:]
                    for minutes in [40, 60, 80] {
                        for d in Weekday.allCases {
                            cells[d, default: []] += d == weekday ? F.missed(6, minutes: minutes) : F.kept(6, minutes: minutes)
                        }
                    }
                    let h = F.history(cells, weekMonday: weekMonday, calendar: calendar)
                    func placed() -> (PlanStore, WeekPlan) {
                        let suite = "attendance-saved-\(UUID().uuidString)"
                        let store = PlanStore(defaults: UserDefaults(suiteName: suite)!, today: today)
                        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
                        let routines = CustomRoutineStore(defaults: UserDefaults(suiteName: "\(suite)-custom")!,
                                                          userDB: UserDatabase(path: ":memory:"))
                        routines.routines = [CustomRoutine(
                            id: "a", name: "Saved a",
                            exercises: [CustomRoutineExercise(id: "x", exerciseId: 101, name: "X", position: 0, sets: 3,
                                                              reps: "8", rest: "90s", notes: nil, supersetGroup: nil)],
                            createdAt: weekMonday)]
                        store.customStore = routines
                        store.dayOutcomes = h.outcomes
                        store.missedWorkouts = h.misses
                        store.pastPlans = h.snapshots
                        return (store, store.generate(from: memory, today: today))
                    }
                    let (_, first) = placed()
                    guard first.attendanceMoves?.count == 1, let move = first.attendanceMoves?.first,
                          let from = first.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: move.from) }),
                          let to = first.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: move.to) })
                    else { continue }
                    weeks += 1
                    let name = "\(slug) \(liftCount) lifts, \(from)->\(to)"

                    func check(_ edit: String, _ act: (PlanStore, Date) -> Void) {
                        let (store, plan) = placed()
                        act(store, plan.days[from].date)
                        store.generate(from: memory, today: today)
                        let after = store.plan!.days
                        let l = "\(name), \(edit): \(after.map(\.kind))"
                        XCTAssertEqual(after[from].kind, .lift, l)
                        XCTAssertEqual(after[from].title, "Saved a", l)
                        XCTAssertEqual(after[to].kind, .lift, l)
                        XCTAssertEqual(after[to].liftIndex, plan.days[to].liftIndex, l)
                        XCTAssertEqual(after[to].generatedReason, Planner.attendanceMoveNote(from: move.from, reason: move.reason), l)
                    }
                    check("schedule") { store, date in
                        store.scheduleSavedWorkout("a", on: date, memory: memory, today: today)
                    }
                    check("wheel") { store, date in
                        XCTAssertTrue(store.switchWorkout(on: date, to: "a"))
                    }

                    let (store, plan) = placed()
                    XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: "a"))
                    XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: nil))
                    store.generate(from: memory, today: today)
                    let l = "\(name), wheel and back: \(store.plan!.days.map(\.kind))"
                    XCTAssertNil(store.overrides.override(on: plan.days[to].date), l)
                    XCTAssertEqual(store.plan!.days.map(\.kind), plan.days.map(\.kind), l)
                    XCTAssertEqual(store.plan!.attendanceMoves, plan.attendanceMoves, l)

                    // Workout generator 4.30: an edit to the lift's new day,
                    // made while the wheel is away, outlives the return. The
                    // lift does not come back on the weak day beside it.
                    func checkReturn(_ edit: String, _ kind: DayKind, focus: LiftFocus? = nil,
                                     _ act: (PlanStore, DayPlan) throws -> Void) rethrows {
                        let (store, plan) = placed()
                        XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: "a"))
                        try act(store, store.plan!.days[to])
                        let edited = store.overrides
                        XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: nil))
                        let date = plan.days[to].date
                        let l = "\(name), \(edit), then back"
                        XCTAssertEqual(store.overrides.override(on: date), edited.override(on: date), l)
                        XCTAssertEqual(store.overrides.keptLiftIndex(on: date), edited.keptLiftIndex(on: date), l)
                        XCTAssertEqual(store.plan!.days[from].kind, .rest, l)
                        store.generate(from: memory, today: today)
                        let after = store.plan!.days
                        let k = "\(l): \(after.map(\.kind))"
                        XCTAssertEqual(after[from].kind, .rest, k)
                        XCTAssertEqual(after[to].kind, kind, k)
                        XCTAssertEqual(store.overrides.override(on: date)?.liftFocus, focus, k)
                        for i in after.indices where i != from && i != to {
                            XCTAssertEqual(after[i].kind, plan.days[i].kind, "\(k), day \(i)")
                        }
                    }
                    checkReturn("focus", .lift, focus: .push) { store, day in
                        store.setLiftFocus(.push, on: day.date, memory: memory, today: today)
                    }
                    try checkReturn("coach rest", .rest) { store, day in
                        store.applyAccepted(try XCTUnwrap(store.propose([.removeSession(dayId: day.id)])))
                    }
                    try checkReturn("coach event", .event) { store, day in
                        store.applyAccepted(try XCTUnwrap(store.propose([.protectDay(dayId: day.id, eventTitle: "Race")])))
                    }

                    // Workout generator 4.38: a focus on a rest day or a coach
                    // rest on a lift, then a reset of that day, gives the week back.
                    for i in first.days.indices where i != from && i != to {
                        let (store, plan) = placed()
                        let day = plan.days[i]
                        if day.kind == .rest {
                            store.setLiftFocus(.push, on: day.date, memory: memory, today: today)
                        } else if day.kind == .lift {
                            store.applyAccepted(try XCTUnwrap(store.propose([.removeSession(dayId: day.id)])))
                            store.generate(from: memory, today: today)
                        } else { continue }
                        store.updateOverrides(memory: memory, today: today) { $0.clearDate(day.date) }
                        XCTAssertEqual(store.plan!.days.map(\.kind), plan.days.map(\.kind),
                                       "\(name), \(day.kind) day \(i) edited and reset")
                        dayResets += 1
                    }

                    // Workout generator 4.33: edits to other days, made while
                    // the wheel is away, hold the week with the pin and the
                    // weak day's lift both counted. The return gives the week
                    // the user was looking at, and a rebuild keeps it.
                    func checkOther(_ edit: String, days edited: [Int], focus: LiftFocus? = nil,
                                    _ act: (PlanStore, DayPlan) throws -> Void) rethrows {
                        let (store, plan) = placed()
                        XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: "a"))
                        for i in edited { try act(store, store.plan!.days[i]) }
                        XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: nil))
                        let returned = store.plan!.days.map(\.kind)
                        store.generate(from: memory, today: today)
                        let after = store.plan!.days
                        let l = "\(name), \(edit) on \(edited), then back: \(after.map(\.kind))"
                        XCTAssertEqual(after.map(\.kind), returned, l)
                        for i in after.indices where !edited.contains(i) {
                            XCTAssertEqual(after[i].kind, plan.days[i].kind, "\(l), day \(i)")
                        }
                        // A week with one lift fewer numbers its lifts again.
                        if after.filter({ $0.kind == .lift }).count >= plan.days.filter({ $0.kind == .lift }).count {
                            XCTAssertEqual(after[to].liftIndex, plan.days[to].liftIndex, l)
                        }
                        for i in edited {
                            XCTAssertEqual(store.overrides.override(on: after[i].date)?.liftFocus, focus, l)
                        }
                        otherEdits += 1
                    }
                    let lifts = first.days.indices.filter { $0 != to && first.days[$0].kind == .lift }
                    let rests = first.days.indices.filter { $0 != from && first.days[$0].kind == .rest }
                    let focusEdits = lifts.map { [$0] } + [lifts + lifts]
                        + (rests.count > 1 ? rests.map { [$0] } : [])
                    for days in focusEdits {
                        checkOther("focus", days: days, focus: .push) { store, day in
                            store.setLiftFocus(.push, on: day.date, memory: memory, today: today)
                        }
                    }
                    if let lift = lifts.first {
                        try checkOther("coach rest", days: [lift]) { store, day in
                            store.applyAccepted(try XCTUnwrap(store.propose([.removeSession(dayId: day.id)])))
                        }
                    }

                    // Workout generator 4.34: the saved workout dragged to any
                    // other day takes the weak day's rest with it. The return
                    // shows that rest day, and a rebuild adds no lift there.
                    for i in first.days.indices where i != from && first.days[i].kind != .event {
                        let (store, plan) = placed()
                        XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: "a"))
                        store.swap(sourceDate: plan.days[from].date, targetDate: plan.days[i].date,
                                   memory: memory, today: today)
                        XCTAssertEqual(store.plan!.days[i].title, "Saved a", "\(name), dragged to \(i): fixture")
                        XCTAssertTrue(store.switchWorkout(on: plan.days[i].date, to: nil))
                        let returned = store.plan!.days.map(\.kind)
                        store.generate(from: memory, today: today)
                        let l = "\(name), dragged to \(i), then back"
                        XCTAssertEqual(returned[i], .rest, l)
                        XCTAssertEqual(store.plan!.days.map(\.kind), returned, l)
                        XCTAssertEqual(returned.filter { $0 == .lift }.count,
                                       plan.days.filter { $0.kind == .lift }.count, l)
                        dragged += 1
                    }

                    // Workout generator 4.39: a focus on the weak day while the
                    // wheel shows a saved workout there. The return rests it.
                    for profile in [false, true] {
                        let (store, plan) = placed()
                        var edited = memory
                        XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: "a"))
                        store.setLiftFocus(.push, on: plan.days[from].date, memory: edited, today: today)
                        if profile {
                            edited.sessionMinutes = 45
                            store.generate(from: edited, today: today)
                        }
                        XCTAssertTrue(store.switchWorkout(on: plan.days[from].date, to: nil))
                        let returned = store.plan!.days.map(\.kind)
                        store.generate(from: edited, today: today)
                        let l = "\(name), focus on the weak day, profile \(profile)"
                        XCTAssertEqual(returned[from], .rest, l)
                        XCTAssertEqual(store.plan!.days[from].kind, .rest, l)
                        if !profile { XCTAssertEqual(store.plan!.days.map(\.kind), returned, l) }
                        XCTAssertEqual(store.plan!.days.filter { $0.kind == .lift }.count,
                                       plan.days.filter { $0.kind == .lift }.count, l)
                    }
                }
            }
        }
        XCTAssertGreaterThan(weeks, 0, "no placed week")
        XCTAssertGreaterThan(otherEdits, 0, "no edit to another day")
        XCTAssertGreaterThan(dayResets, 0, "no day edited and reset")
        XCTAssertGreaterThan(dragged, 0, "nothing dragged")
        print("2.27: \(weeks) placed weeks")
    }
}
