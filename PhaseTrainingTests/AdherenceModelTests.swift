// AdherenceModelTests.swift — user model 1.7: which planned days get kept.
//
// The prior with no history, sample hygiene shared with SessionLikelihood
// (window, dedupe, non-workout days), the planned-length source order, the
// length buckets, shrinkage toward the pooled rate, the weak-slot gate and its
// order, the block-week cut from PlanArc, and the weekday marginal.

import XCTest
@testable import PhaseTraining

final class AdherenceModelTests: XCTestCase {

    private typealias A = AdherenceModel
    private typealias E = SessionLikelihoodEngine

    private let denver: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Denver")!
        c.firstWeekday = 2
        return c
    }()

    /// Monday 2026-10-05, local midnight in `cal`.
    private func monday(_ cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 10, day: 5))!
    }
    /// Start of the day `offset` days from Monday 2026-10-05.
    private func day(_ offset: Int, _ cal: Calendar? = nil) -> Date {
        let c = cal ?? denver
        return c.date(byAdding: .day, value: offset, to: monday(c))!
    }
    /// `now`: Monday 2026-10-05, 05:00.
    private func now(_ cal: Calendar? = nil) -> Date { day(0, cal).addingTimeInterval(5 * 3_600) }

    private func outcome(_ offset: Int, planned: DayKind? = .lift, plannedMinutes: Int? = nil,
                         targetMinutes: Int? = nil, recordedHour: Int = 20,
                         cal: Calendar? = nil) -> DayOutcome {
        let d = day(offset, cal)
        return DayOutcome(sessionId: Double.random(in: 0...1e9), date: d.addingTimeInterval(18 * 3_600),
                          kind: .asPlanned, plannedDayKind: planned, plannedTitle: nil, plannedRoutineId: nil,
                          plannedExercises: [], plannedWorkingSets: 0, plannedMinutes: plannedMinutes,
                          targetMinutes: targetMinutes, loggedTemplateId: "", loggedTitle: "",
                          loggedExercises: [], completedWorkingSets: 0, durationMinutes: 0, swaps: [],
                          dropped: [], added: [], recordedAt: d.addingTimeInterval(Double(recordedHour) * 3_600))
    }
    private func miss(_ offset: Int, kind: DayKind = .lift, loggedHoursAfter: Int = 30,
                      cal: Calendar? = nil) -> MissedWorkoutEntry {
        let d = day(offset, cal)
        return MissedWorkoutEntry(date: d, plannedKind: kind, plannedTitle: nil, resolution: .dropped,
                                  loggedAt: d.addingTimeInterval(Double(loggedHoursAfter) * 3_600))
    }

    private func model(_ outcomes: [DayOutcome] = [], _ missed: [MissedWorkoutEntry] = [],
                       travel: [WeekEvent] = [], snapshots: [WeekPlanSnapshot] = [], sessions: [SavedSession] = [],
                       defaultMinutes: Int = 60, cal: Calendar? = nil,
                       params: E.Params = .defaults) -> AdherenceModel {
        let c = cal ?? denver
        return AdherenceModel(history: E.History(outcomes: outcomes, missed: missed, sessionStarts: []),
                              travel: travel, snapshots: snapshots, sessions: sessions, defaultMinutes: defaultMinutes,
                              now: now(c), calendar: c, params: params)
    }

    /// A one-week snapshot whose only planned day is `offset`.
    private func snapshot(dayOffset offset: Int, kind: DayKind = .lift,
                          durationMinutes: Int?, estimatedMinutes: Int?) -> WeekPlanSnapshot {
        let d = day(offset)
        var plan = DayPlan(date: d, kind: kind, title: "Lift", routineId: nil,
                           generatedWorkout: estimatedMinutes.map {
                               GeneratedWorkout(title: "Lift", summary: "", exercises: [],
                                                estimatedMinutes: $0, provenance: "test")
                           })
        plan.durationMinutes = durationMinutes
        let weekStart = d.startOfTrainingWeek(calendar: denver)
        return WeekPlanSnapshot(weekStart: weekStart,
                                plan: WeekPlan(days: [plan], generatedAt: weekStart, inputsHash: "adh"),
                                actualSessionIDs: [], capturedAt: weekStart)
    }

    /// 21 happened mid-length lift days on Mon, Tue and Wed of the last seven weeks.
    private var strongBase: [DayOutcome] {
        (1...7).flatMap { k in [0, 1, 2].map { outcome(-7 * k + $0, plannedMinutes: 60) } }
    }

    private func slot(_ w: Weekday, _ l: A.LengthBucket, _ k: DayKind = .lift) -> A.Slot {
        A.Slot(weekday: w, length: l, kind: k)
    }

    // MARK: - 1. Empty history

    func test_emptyHistory_readsThePriorEverywhere() {
        let m = model()
        let p0 = E.priorHappened / (E.priorHappened + E.priorMissed)
        XCTAssertEqual(m.pooled.rate, 8 / 9.5, accuracy: 1e-12)
        XCTAssertEqual(m.pooled.rate, p0, accuracy: 1e-12)
        XCTAssertEqual(m.pooled.samples, 0)
        XCTAssertTrue(m.slots.isEmpty)
        XCTAssertTrue(m.blockWeeks.isEmpty)
        XCTAssertTrue(m.weekdays.isEmpty)
        XCTAssertTrue(m.weakSlots().isEmpty)
        for w in Weekday.allCases {
            for l in A.LengthBucket.allCases {
                for k in [DayKind.lift, .sport] {
                    XCTAssertEqual(m.rate(for: slot(w, l, k)), p0, accuracy: 1e-12)
                }
            }
            XCTAssertEqual(m.rate(weekday: w), p0, accuracy: 1e-12)
        }
        for b in -1...6 { XCTAssertEqual(m.rate(blockWeek: b), p0, accuracy: 1e-12) }
    }

    // MARK: - 2. Window and dedupe

    func test_samples_oneperDay_inTheWindow_liftAndSportOnly() {
        let m = model([outcome(-7), outcome(-14), outcome(-14, recordedHour: 22),
                       outcome(-90), outcome(-91), outcome(0), outcome(1),
                       outcome(-6, planned: .rest), outcome(-5, planned: .event), outcome(-3, planned: nil),
                       outcome(-8, planned: .sport)],
                      [miss(-7), miss(-2, kind: .sport), miss(-1, kind: .rest), miss(-9, kind: .event),
                       miss(-100), miss(-91), miss(0), miss(-20), miss(-20, loggedHoursAfter: 50)])
        XCTAssertEqual(m.pooled.happened, 4, "-7 (once, over its miss), -14 (two outcomes, one day), -90 and the sport day -8")
        XCTAssertEqual(m.pooled.missed, 2, "sport -2 and -20 (two entries, one day); rest, event, today and old rows do not count")
        XCTAssertEqual(m.pooled.rate, (4 + E.priorHappened) / (6 + E.priorHappened + E.priorMissed), accuracy: 1e-12)
        XCTAssertEqual(m.slots.values.reduce(0) { $0 + $1.samples }, 6)
        XCTAssertEqual(m.weekdays.values.reduce(0) { $0 + $1.samples }, 6)
        XCTAssertEqual(m.blockWeeks.values.reduce(0) { $0 + $1.samples }, 6)
        XCTAssertEqual(m.slots[slot(.saturday, .medium, .sport)]?.missed, 1, "-2 is Sat")
        XCTAssertEqual(m.slots[slot(.sunday, .medium, .sport)]?.happened, 1, "-8 is Sun")
    }

    func test_twoMissedEntriesOneDay_takeTheEarliestLoggedKind() {
        let m = model([], [miss(-4, kind: .sport, loggedHoursAfter: 50), miss(-4, kind: .lift, loggedHoursAfter: 30)])
        XCTAssertEqual(Array(m.slots.keys), [slot(.thursday, .medium, .lift)])
    }

    // MARK: - 3. Length source precedence

    /// The only slot a one-sample model fills.
    private func onlySlot(_ m: AdherenceModel, file: StaticString = #filePath, line: UInt = #line) -> A.Slot? {
        XCTAssertEqual(m.slots.count, 1, file: file, line: line)
        return m.slots.keys.first
    }

    func test_lengthSource_snapshotThenOutcomeThenDefault() {
        // Thu 2026-10-01 is day -4.
        let durationBeatsEstimate = model([outcome(-4, plannedMinutes: 60, targetMinutes: 60)],
                                          snapshots: [snapshot(dayOffset: -4, durationMinutes: 30, estimatedMinutes: 90)],
                                          defaultMinutes: 90)
        XCTAssertEqual(onlySlot(durationBeatsEstimate), slot(.thursday, .short))

        let estimateBeatsPlanned = model([outcome(-4, plannedMinutes: 30, targetMinutes: 30)],
                                         snapshots: [snapshot(dayOffset: -4, durationMinutes: nil, estimatedMinutes: 90)],
                                         defaultMinutes: 30)
        XCTAssertEqual(onlySlot(estimateBeatsPlanned), slot(.thursday, .long))

        let plannedBeatsTarget = model([outcome(-4, plannedMinutes: 30, targetMinutes: 90)], defaultMinutes: 90)
        XCTAssertEqual(onlySlot(plannedBeatsTarget), slot(.thursday, .short))

        let targetBeatsDefault = model([outcome(-4, plannedMinutes: nil, targetMinutes: 90)], defaultMinutes: 30)
        XCTAssertEqual(onlySlot(targetBeatsDefault), slot(.thursday, .long))

        let defaultLast = model([outcome(-4)], defaultMinutes: 30)
        XCTAssertEqual(onlySlot(defaultLast), slot(.thursday, .short))

        // A snapshot day with neither length falls through to the outcome.
        let emptySnapshotDay = model([outcome(-4, plannedMinutes: 90)],
                                     snapshots: [snapshot(dayOffset: -4, durationMinutes: nil, estimatedMinutes: nil)],
                                     defaultMinutes: 30)
        XCTAssertEqual(onlySlot(emptySnapshotDay), slot(.thursday, .long))
    }

    func test_lengthSource_missedDay_snapshotElseDefault() {
        let noSnapshot = model([], [miss(-4)], defaultMinutes: 90)
        XCTAssertEqual(onlySlot(noSnapshot), slot(.thursday, .long))

        let withSnapshot = model([], [miss(-4)],
                                 snapshots: [snapshot(dayOffset: -4, durationMinutes: nil, estimatedMinutes: 30)],
                                 defaultMinutes: 90)
        XCTAssertEqual(onlySlot(withSnapshot), slot(.thursday, .short))
    }

    // MARK: - 4. Buckets

    func test_bucketEdges() {
        XCTAssertEqual(A.bucket(minutes: 44), .short)
        XCTAssertEqual(A.bucket(minutes: 45), .medium)
        XCTAssertEqual(A.bucket(minutes: 70), .medium)
        XCTAssertEqual(A.bucket(minutes: 71), .long)
    }

    // MARK: - 5. Shrinkage

    func test_cellRate_isShrunkTowardPooled() throws {
        // Five mid-length Monday lifts kept; Thursday long lifts 2 kept, 1 missed.
        let mondays = (1...5).map { outcome(-7 * $0, plannedMinutes: 60) }
        let thursdays = [outcome(-4, targetMinutes: 90), outcome(-11, targetMinutes: 90)]
        let m = model(mondays + thursdays, [miss(-18)], defaultMinutes: 90)
        let pooled = (7 + 8.0) / (8 + 9.5)
        XCTAssertEqual(m.pooled.rate, pooled, accuracy: 1e-12)
        let cell = try XCTUnwrap(m.slots[slot(.thursday, .long)])
        XCTAssertEqual(cell.happened, 2)
        XCTAssertEqual(cell.missed, 1)
        XCTAssertEqual(cell.rate, (2 + 12 * pooled) / (3 + 12), accuracy: 1e-12)
        XCTAssertEqual(m.rate(for: slot(.thursday, .long)), cell.rate)
        XCTAssertEqual(m.rate(for: slot(.thursday, .short)), pooled, accuracy: 1e-12, "an empty cell reads pooled")
    }

    func test_params_flowThrough() throws {
        var p = E.Params.defaults
        p.priorHappened = 4
        p.priorMissed = 4
        p.weekdayShrink = 2
        let m = model([outcome(-4)], [miss(-11)], params: p)
        XCTAssertEqual(m.pooled.rate, 5.0 / 10, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(m.slots[slot(.thursday, .medium)]).rate, (1 + 2 * 0.5) / (2 + 2), accuracy: 1e-12)
    }

    // MARK: - 6. Weak gate

    func test_weakGate_sampleFloorAndMargin() throws {
        // Thursday long lifts all missed, six times, against 21 of 21 kept elsewhere.
        let sixMissed = (0..<6).map { miss(-4 - 7 * $0) }
        let weak = model(strongBase, sixMissed, defaultMinutes: 90)
        let found = weak.weakSlots()
        XCTAssertEqual(found.count, 1)
        let w = try XCTUnwrap(found.first)
        XCTAssertEqual(w.slot, slot(.thursday, .long))
        XCTAssertEqual(w.rate.samples, 6)
        XCTAssertEqual(w.gap, weak.pooled.rate - w.rate.rate, accuracy: 1e-12)
        XCTAssertGreaterThanOrEqual(w.gap, A.weakMargin)
        XCTAssertEqual(w.reason, "Long lift days on Thu: 0 of 6 happened in the last 90 days, against 21 of 27 overall.")

        // The same cell at 0 of 5 clears the margin but not the sample floor.
        let five = model(strongBase, Array(sixMissed.prefix(5)), defaultMinutes: 90)
        let fiveCell = try XCTUnwrap(five.slots[slot(.thursday, .long)])
        XCTAssertGreaterThanOrEqual(five.pooled.rate - fiveCell.rate, A.weakMargin)
        XCTAssertTrue(five.weakSlots().isEmpty)

        // Six samples, 4 kept: under the margin.
        let mixed = model(strongBase + [-4, -11, -18, -25].map { outcome($0, targetMinutes: 90) },
                          [miss(-32), miss(-39)], defaultMinutes: 90)
        let mixedCell = try XCTUnwrap(mixed.slots[slot(.thursday, .long)])
        XCTAssertEqual(mixedCell.samples, 6)
        XCTAssertLessThan(mixed.pooled.rate - mixedCell.rate, A.weakMargin)
        XCTAssertTrue(mixed.weakSlots().isEmpty)
    }

    func test_weakGate_exactlyTheMarginCounts() throws {
        // A 1/1 prior and no shrinkage put the gap on 0.15 up to float error:
        // pooled (h + 1) / (n + 2), cell h / n.
        var p = E.Params.defaults
        p.priorHappened = 1
        p.priorMissed = 1
        p.weekdayShrink = 0
        // Thu long: 3 kept, 3 missed (0.5). Mon to Wed: 9 kept. Sat: 3 missed,
        // under the sample floor. Pooled (12 + 1) / (18 + 2) = 0.65.
        let thuKept = [-4, -11, -18].map { outcome($0, targetMinutes: 90) }
        let missed = [miss(-25), miss(-32), miss(-39), miss(-2), miss(-9), miss(-16)]
        let others = (1...3).flatMap { k in [0, 1, 2].map { outcome(-7 * k + $0, plannedMinutes: 60) } }
        let m = model(others + thuKept, missed, defaultMinutes: 90, params: p)
        XCTAssertEqual(m.pooled.rate, 0.65, accuracy: 1e-12)
        let w = try XCTUnwrap(m.weakSlots().first)
        XCTAssertEqual(w.slot, slot(.thursday, .long))
        XCTAssertEqual(w.gap, 0.15, accuracy: 1e-12)
    }

    // MARK: - 7. Block week

    /// Monday-first Gregorian in the local zone.
    private let local: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        c.firstWeekday = 2
        return c
    }()

    /// A build week at `weekOffset` weeks from Monday 2026-10-05: three lift
    /// days planned, three sessions logged.
    private func buildWeek(_ weekOffset: Int) -> (WeekPlanSnapshot, [SavedSession]) {
        let start = day(7 * weekOffset, local)
        let days = (0..<7).map { i -> DayPlan in
            DayPlan(date: local.date(byAdding: .day, value: i, to: start)!, kind: i < 3 ? .lift : .rest,
                    title: "Lift", routineId: nil, generatedWorkout: nil)
        }
        let sessions = (0..<3).map { i -> SavedSession in
            let s = local.date(byAdding: .day, value: i, to: start)!.addingTimeInterval(18 * 3_600)
            return SavedSession(templateId: "t", name: "Lift", category: "lift", startTime: s, exercises: [],
                                feel: nil, note: nil, endTime: s.addingTimeInterval(3_600), duration: 3_600)
        }
        let snap = WeekPlanSnapshot(weekStart: start,
                                    plan: WeekPlan(days: days, generatedAt: start, inputsHash: "adh"),
                                    actualSessionIDs: sessions.map(\.id),
                                    capturedAt: start.addingTimeInterval(7 * 86_400))
        return (snap, sessions)
    }

    private func buildWeeks(_ offsets: [Int]) -> ([WeekPlanSnapshot], [SavedSession]) {
        offsets.map(buildWeek).reduce(into: ([WeekPlanSnapshot](), [SavedSession]())) { $0.0.append($1.0); $0.1 += $1.1 }
    }

    func test_blockWeek_fromThePlanArcStreak_cappedAtFour() throws {
        // Week -1 (Sep 28) follows build weeks -4, -3, -2: block week 4.
        // Week -3 follows only week -4: block week 2.
        // Week -8 follows no snapshot: block week 1.
        let (snaps, sessions) = buildWeeks([-4, -3, -2])
        XCTAssertEqual(PlanArc.consecutiveBuildWeeks(snapshots: snaps, sessions: sessions,
                                                     currentWeekStart: day(-7, local), calendar: local), 3)
        let m = model([outcome(-7, cal: local), outcome(-5, cal: local), outcome(-21, cal: local),
                       outcome(-56, cal: local)],
                      [miss(-3, cal: local), miss(-55, cal: local)],
                      snapshots: snaps, sessions: sessions, cal: local)
        XCTAssertEqual(Set(m.blockWeeks.keys), [1, 2, 4])
        XCTAssertEqual(m.blockWeeks[4]?.happened, 2)
        XCTAssertEqual(m.blockWeeks[4]?.missed, 1)
        XCTAssertEqual(m.blockWeeks[2]?.samples, 1)
        XCTAssertEqual(m.blockWeeks[1]?.happened, 1)
        XCTAssertEqual(m.blockWeeks[1]?.missed, 1)
        let pooled = m.pooled.rate
        let w4 = try XCTUnwrap(m.blockWeeks[4])
        XCTAssertEqual(w4.rate, (2 + 12 * pooled) / (3 + 12), accuracy: 1e-12)
        XCTAssertEqual(m.rate(blockWeek: 4), w4.rate)
        XCTAssertEqual(m.rate(blockWeek: 9), w4.rate, "input clamps to the cap")
        XCTAssertEqual(m.rate(blockWeek: 0), m.rate(blockWeek: 1), "input clamps to 1")
        XCTAssertEqual(m.rate(blockWeek: 3), pooled, accuracy: 1e-12, "an empty block week reads pooled")

        // Five build weeks still land in week 4.
        let (long, longSessions) = buildWeeks([-6, -5, -4, -3, -2])
        let capped = model([outcome(-7, cal: local)], [miss(-3, cal: local)],
                           snapshots: long, sessions: longSessions, cal: local)
        XCTAssertEqual(Set(capped.blockWeeks.keys), [A.blockWeekCap])
        XCTAssertEqual(capped.blockWeeks[A.blockWeekCap]?.samples, 2)
        XCTAssertTrue(capped.blockWeeks.keys.allSatisfy { (1...A.blockWeekCap).contains($0) })
    }

    // MARK: - 8. Weekday marginal

    func test_weekdayRate_poolsAcrossLengthsAndKinds() throws {
        // Thursdays: a short lift kept, a mid-length lift kept, a long sport missed.
        let m = model([outcome(-4, plannedMinutes: 30), outcome(-11, plannedMinutes: 60), outcome(-6)],
                      [miss(-18, kind: .sport)], defaultMinutes: 90)
        XCTAssertEqual(m.slots[slot(.thursday, .short)]?.samples, 1)
        XCTAssertEqual(m.slots[slot(.thursday, .medium)]?.samples, 1)
        XCTAssertEqual(m.slots[slot(.thursday, .long, .sport)]?.samples, 1)
        let thu = try XCTUnwrap(m.weekdays[.thursday])
        XCTAssertEqual(thu.happened, 2)
        XCTAssertEqual(thu.missed, 1)
        XCTAssertEqual(thu.rate, (2 + 12 * m.pooled.rate) / (3 + 12), accuracy: 1e-12)
        XCTAssertEqual(m.rate(weekday: .thursday), thu.rate)
        XCTAssertEqual(m.weekdays[.tuesday]?.samples, 1, "-6 is Tue")
        XCTAssertEqual(m.rate(weekday: .friday), m.pooled.rate, accuracy: 1e-12)
    }

    func test_lengthRate_countsPerBucket_andShrinksTowardPooled() throws {
        let m = model([outcome(-4, plannedMinutes: 30), outcome(-11, plannedMinutes: 60), outcome(-6)],
                      [miss(-18, kind: .sport)], defaultMinutes: 90)
        XCTAssertEqual(Set(m.lengths.keys), [.short, .medium, .long])
        XCTAssertEqual(m.lengths[.short]?.happened, 1)
        XCTAssertEqual(m.lengths[.short]?.missed, 0)
        XCTAssertEqual(m.lengths[.medium]?.samples, 1)
        let long = try XCTUnwrap(m.lengths[.long])
        XCTAssertEqual(long.happened, 1)
        XCTAssertEqual(long.missed, 1)
        XCTAssertEqual(long.rate, (1 + 12 * m.pooled.rate) / (2 + 12), accuracy: 1e-12)
        XCTAssertEqual(m.rate(length: .long), long.rate)
        XCTAssertEqual(model().rate(length: .short), model().pooled.rate, accuracy: 1e-12)
        XCTAssertTrue(model().lengths.isEmpty)
    }

    // MARK: - 9. Ordering

    func test_weakSlots_sortedByGapThenWeekdayLengthKind() {
        let thu = (0..<8).map { miss(-4 - 7 * $0) }                    // Thu long lift 0 of 8
        let sat = (0..<6).map { miss(-2 - 7 * $0) }                    // Sat long lift 0 of 6
        let friLift = (0..<6).map { miss(-3 - 7 * $0) }                // Fri long lift 0 of 6
        let friSport = (6..<12).map { miss(-3 - 7 * $0, kind: .sport) } // Fri long sport 0 of 6
        let m = model(strongBase, sat + friSport + thu + friLift, defaultMinutes: 90)
        let weak = m.weakSlots()
        XCTAssertEqual(weak.map(\.slot), [slot(.thursday, .long), slot(.friday, .long),
                                          slot(.friday, .long, .sport), slot(.saturday, .long)])
        XCTAssertGreaterThan(weak[0].gap, weak[1].gap)
        XCTAssertEqual(weak[1].gap, weak[3].gap, accuracy: 1e-12)
        XCTAssertTrue(weak.allSatisfy { $0.rate.samples >= A.minSamples && $0.gap >= A.weakMargin })
        XCTAssertEqual(weak[2].reason, "Long sport days on Fri: 0 of 6 happened in the last 90 days, against 21 of 47 overall.")
    }

    // MARK: - 10. Trip days (1.16)

    func test_tripDays_dropOutOfEveryRate_soATripOpensNoWeakSlot() throws {
        // Six long Thursday lifts missed, each on a trip day, against the strong base.
        let offsets = (0..<6).map { -4 - 7 * $0 }
        let missed = offsets.map { miss($0) }
        // Trip events land mid-day; the model matches by start of day.
        let trips = offsets.map { WeekEvent(date: day($0).addingTimeInterval(9 * 3_600), title: "Trip", kind: .outOfTown) }

        let home = model(strongBase, missed, defaultMinutes: 90)
        XCTAssertEqual(home.weakSlots().map(\.slot), [slot(.thursday, .long)], "without travel the misses read as a weak slot")

        let away = model(strongBase, missed, travel: trips, defaultMinutes: 90)
        XCTAssertTrue(away.weakSlots().isEmpty)
        XCTAssertNil(away.slots[slot(.thursday, .long)])
        XCTAssertNil(away.weekdays[.thursday])
        XCTAssertEqual(away.pooled.happened, 21)
        XCTAssertEqual(away.pooled.missed, 0, "trip days leave the pooled rate too")
        XCTAssertEqual(away.blockWeeks.values.reduce(0) { $0 + $1.samples }, 21)

        // A kept lift on a trip day drops out as well.
        let keptAway = model(strongBase + [outcome(-4, targetMinutes: 90)], travel: [trips[0]], defaultMinutes: 90)
        XCTAssertEqual(keptAway.pooled.samples, 21)

        // Only `.outOfTown` counts: a race or sport session on the day drops nothing.
        let others = offsets.flatMap { [WeekEvent(date: day($0), title: "Race", kind: .race),
                                         WeekEvent(date: day($0), title: "Climb", kind: .sportSession)] }
        let notTravel = model(strongBase, missed, travel: others, defaultMinutes: 90)
        XCTAssertEqual(notTravel, home)
    }

    /// The app keeps only the current week's overrides, so past trips come
    /// from the planner's `travel` mark on each snapshot day (1.17).
    func test_tripDays_fromPastSnapshots_dropOutWithNoTravelEvents() throws {
        let offsets = (0..<6).map { -4 - 7 * $0 }
        let missed = offsets.map { miss($0) }
        let snapshots = try offsets.map { offset -> WeekPlanSnapshot in
            var snap = snapshot(dayOffset: offset, durationMinutes: 90, estimatedMinutes: nil)
            var plan = snap.plan
            plan.days[0].travel = true
            snap = WeekPlanSnapshot(weekStart: snap.weekStart, plan: plan,
                                    actualSessionIDs: [], capturedAt: snap.capturedAt)
            // Read back the way PlanStore stores it.
            let data = try PlanStore.encoder().encode(snap)
            return try PlanStore.decoder().decode(WeekPlanSnapshot.self, from: data)
        }

        let home = model(strongBase, missed, defaultMinutes: 90)
        XCTAssertEqual(home.weakSlots().map(\.slot), [slot(.thursday, .long)])

        let away = model(strongBase, missed, snapshots: snapshots, defaultMinutes: 90)
        XCTAssertTrue(away.weakSlots().isEmpty)
        XCTAssertNil(away.weekdays[.thursday])
        XCTAssertEqual(away.pooled.missed, 0)
        XCTAssertEqual(away.pooled.happened, 21)

        // The same snapshots without the mark keep the misses.
        let unmarked = offsets.map { snapshot(dayOffset: $0, durationMinutes: 90, estimatedMinutes: nil) }
        let atHome = model(strongBase, missed, snapshots: unmarked, defaultMinutes: 90)
        XCTAssertEqual(atHome.weakSlots().map(\.slot), [slot(.thursday, .long)])
    }
}
