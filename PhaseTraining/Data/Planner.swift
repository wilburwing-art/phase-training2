// Planner.swift — pure rules-based week generator.
//
// Inputs: TrainingMemory (long-term truth) + WeekOverrides (per-week edits)
// + the routine catalog. Output: a WeekPlan whose inputsHash is the memory
// hash so PlanStore can detect drift.
//
// Algorithm (deterministic):
//   1. Resolve a WeeklyShape from (primarySport, season, focus).
//   2. Place WeekOverrides.events (sport sessions + races) — protected.
//   3. Force rest on weekdays in WeekOverrides.unavailableDays.
//   4. Fill remaining empty slots from the shape queue (skipping shape sport
//      slots already satisfied by event sport-sessions).
//   5. Apply the user's lift-days target.
//   6. For each .lift / .mobility slot, pick a coach.db routine matching
//      goal + difficulty + duration. Selection is deterministic via
//      inputsHash + slot offset.
//   7. Taper, recovery and buffer days around races and hard sport, plus
//      secondary-sport and support-sport days.
// Then, on the finished week (`generate`):
//   8. Lift days given up: the arc deload's day off, the CNS budget (no 3+
//      hard days in a row; it moves a lift first), and the rest-day reserve.
//      The week is planned again without those days.
//   9. Attendance placement: an authored session moves off a weekday the
//      user does not keep.
//  10. The arc deload's set cut.

import Foundation

enum Planner {

    /// Stamped on every WeekPlan this code builds. Bump it when a planner or
    /// generator change should reach weeks users already have saved:
    /// `PlanStore.migrateIfStale` rebuilds any plan stamped lower (or not at
    /// all) on the next launch. Leave it alone for changes that only matter
    /// from the next week on.
    static let version = 4

    static func generate(
        memory: TrainingMemory,
        overrides: WeekOverrides? = nil,
        routines: [BundledRoutineRow],
        previousFeedback: [FeedbackEntry] = [],
        // Build 99: hybrid-athlete signal. When the user's already loading
        // the body with hard sport (climbing, skiing) and we're about to
        // schedule a full lifting week on top, trim one lift day. Defaulted
        // so existing callers (tests, previews) don't have to thread it.
        recentSportLogs: [SportLogEntry] = [],
        // The one-tap "How did it feel" rating on each saved session. Read as
        // a difficulty vote when the session has no FeedbackEntry of its own.
        recentSessions: [SavedSession] = [],
        recentlyPicked: Set<Int> = [],
        today: Date = Date(),
        calendar: Calendar = .current,
        context: GeneratorContext = .empty,
        strategy: GeneratorStrategy = .auto,
        // PR 10A — auto-arc. When true, the plan is generated as a deload
        // week: prescriptions run at the existing .deload set multiplier
        // (×0.7) and one lift day is demoted to a recovery rest day
        // (when there are 3+ lifts, keeping ≥2). Computed by the caller
        // via PlanArc.signal — the planner stays pure and stateless.
        deloadWeek: Bool = false,
        // User model 2.1: which weekday x length slots this person keeps.
        // An authored lift session on a weak slot moves to a free day they
        // keep more often (`applyAttendancePlacement`). nil = no move.
        adherence: AdherenceModel? = nil,
        // User model 2.7: the outgoing plan's attendance moves, replayed so a
        // rebuild later in the week keeps them.
        heldMoves: [AttendanceMove] = []
    ) -> WeekPlan {
        // Every phase and week-counter read below (shape, prescriptions,
        // authored week, peak taper) is for the week being built, so a
        // plan staged for next week reads next week (program quality 1.11).
        var memory = memory
        memory.planClock = today
        let biased = applyRecentSignalBias(
            memory: memory,
            feedback: previousFeedback,
            sportLogs: recentSportLogs,
            sessions: recentSessions,
            calendar: calendar,
            now: today
        )
        // Phase 2 readiness floor — when the user is clearly detrained
        // AND we have real data to say so, cap lift days at 3/wk
        // regardless of self-reported preference. Silent: the user's
        // declared `liftDaysPerWeek` is preserved in their profile; only
        // THIS planning pass uses the floor. Independent of (and stacks
        // with) the existing feedback / sport-log trim.
        // No phase cap on lift days: SessionMix limits only the SPORT
        // sessions to the phase's dose, and the rest become complement days.
        var base = applyReadinessLiftDayFloor(memory: biased, context: context)
        // User model 2.14: after a drag the week keeps the kinds it had. The
        // held lift target is the one the earlier build ended on, and the days
        // that build gave up stay given up.
        let held = heldDeal(overrides: overrides, memory: memory, deloadWeek: deloadWeek,
                            today: today, calendar: calendar)
        if let held { base.liftDaysPerWeek = held.liftDaysPerWeek }
        let firstTarget = base.liftDaysPerWeek
        let heldGivenUp = (held?.givenUp ?? []).filter { overrides?.booksKind(on: $0.date, calendar: calendar) != true }
        func dayOff(_ days: [DayPlan]) -> WeekOverrides? {
            guard !days.isEmpty else { return overrides }
            var off = overrides ?? WeekOverrides(weekStart: days[0].date)
            off.unavailableDays.formUnion(days.map { Weekday.from(date: $0.date, calendar: calendar) })
            return off
        }
        /// The week planned with `givenUp` as rest days.
        func build(_ m: TrainingMemory, givenUp: [DayPlan]) -> WeekPlan {
            var deal = held
            deal?.liftCount -= firstTarget - m.liftDaysPerWeek
            var built = generateUnbiased(memory: m, overrides: dayOff(givenUp), routines: routines,
                                         recentlyPicked: recentlyPicked, today: today, calendar: calendar,
                                         context: context, strategy: strategy, held: deal)
            for day in givenUp {
                guard let i = built.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: day.date) }) else { continue }
                built.days[i] = day
            }
            return built
        }
        var plan = build(base, givenUp: heldGivenUp)
        var reserved: [DayPlan] = []
        // Every week keeps a rest day (finding 8). A week the lift and sport
        // days fill is planned again with one lift day fewer, so placement
        // picks the free day and every lift day's index and session count
        // (SessionMix) agree with the lift days the plan holds, which is the
        // count every later rebuild passes back (PlanStore.applyRecovery).
        // SessionMix holds the sport dose, so the day given up is a
        // complement day whenever the week has one.
        if !plan.days.contains(where: { $0.kind == .rest }), base.liftDaysPerWeek > 1 {
            var fewer = base
            fewer.liftDaysPerWeek -= 1
            var retry = build(fewer, givenUp: heldGivenUp)
            if retry.days.contains(where: { $0.kind == .rest }) {
                for i in retry.days.indices where retry.days[i].kind == .rest {
                    guard let was = plan.days.first(where: { calendar.isDate($0.date, inSameDayAs: retry.days[i].date) }),
                          was.kind == .lift else { continue }
                    retry.days[i].generatedReason = restReason(was)
                    reserved.append(retry.days[i])
                }
                plan = retry
                base = fewer
            }
        }
        // Three passes give a lift day up after placement: the arc deload
        // (PR 10A), the CNS budget (PR 10C, no 3+ consecutive high-CNS days),
        // and the rest-day guard for a week the retry above could not free
        // (sport and event days fill it at any lift count). Each one picks its day on
        // the finished week, as before. The week is then planned again with
        // those days off and that many lift days fewer, the way the rest-day
        // reserve does above, so every lift day's index and session count
        // agree with the lift days the plan holds (Phase 3b item 6: a day
        // turned into rest in place left the count one high, and a later
        // `applyRecovery` rebuilt complement days as sport sessions). The
        // passes run again on the new week; a CNS relocation, which keeps the
        // lift count, stands as it is. A day the user booked (protected) is
        // changed in place by the arc deload and left alone by the others.
        //
        // A relocated lift keeps its id, which is how the loop tells its
        // vacated day from a demotion. The CNS budget reads the same landing
        // rules as attendance placement, plus the peak-date taper.
        let opensForLift = freeDayRule(overrides: overrides, calendar: calendar)
        let inPeakTaper = peakTaperRule(memory: memory, calendar: calendar)
        func opensForRelocation(_ d: DayPlan) -> Bool { opensForLift(d) && !inPeakTaper(d.date) }
        // A held deal already gave the deload's day up.
        var arcDemotion = deloadWeek && held == nil
        var givenUp: [DayPlan] = []
        for attempt in 0...3 {
            var passed = plan
            if arcDemotion { passed = demoteForDeload(plan: passed, calendar: calendar) }
            passed = CNSBudgetEngine.balance(
                plan: passed,
                canMove: { overrides?.customRoutineId(for: $0.date, calendar: calendar) == nil },
                canLand: opensForRelocation)
            passed = reserveRestDay(plan: passed)
            let keptLifts = Set(passed.days.filter { $0.kind == .lift }.map(\.id))
            let demoted = passed.days.filter { d in
                d.kind == .rest && plan.days.contains {
                    calendar.isDate($0.date, inSameDayAs: d.date) && $0.kind == .lift && !$0.protected
                        && !keptLifts.contains($0.id)
                }
            }
            guard !demoted.isEmpty, attempt < 3 else {
                passed.deal = recordingRelocations(from: plan, to: passed, calendar: calendar)
                plan = passed
                break
            }
            givenUp += demoted
            arcDemotion = false
            var fewer = base
            fewer.liftDaysPerWeek = max(0, base.liftDaysPerWeek - givenUp.count)
            plan = build(fewer, givenUp: heldGivenUp + givenUp)
        }
        // A build in the loop can place a lift on the reserved day again.
        let stillReserved = reserved.filter { day in plan.days.contains { $0.id == day.id } }
        plan.deal?.givenUp = heldGivenUp + stillReserved + givenUp
        plan.deal?.deload = deloadWeek
        plan.deal?.inputsHash = memory.planInputsHash(on: today, calendar: calendar)
        // Attendance placement moves a lift day and keeps the lift count, so
        // it runs after the loop: inside it, the vacated day would read as a
        // demotion and the week would be planned with one lift fewer.
        plan = applyAttendancePlacement(plan: plan, adherence: adherence, overrides: overrides,
                                        defaultMinutes: memory.sessionMinutes, today: today,
                                        heldMoves: heldMoves, calendar: calendar)
        // The arc's volume cut, on the week's final lift days.
        if deloadWeek {
            plan = scaleForDeload(plan: plan)
        }
        return plan
    }

    /// The held deal, when it still fits: same profile, same deload answer, and
    /// a kind for every day the user has not booked. A day the user freed
    /// since (a reset, a removed event) goes back to its dealt kind, and the
    /// lift count with it (workout generator 4.38). One booked before the deal
    /// was made has none, so the week is dealt again.
    static func heldDeal(overrides: WeekOverrides?, memory: TrainingMemory, deloadWeek: Bool,
                         today: Date, calendar: Calendar) -> WeekDeal? {
        guard let overrides, var deal = overrides.heldDeal,
              deal.inputsHash == memory.planInputsHash(on: today, calendar: calendar),
              deal.deload == deloadWeek else { return nil }
        let start = today.startOfTrainingWeek(calendar: calendar)
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let fits = dates.allSatisfy {
            overrides.booksKind(on: $0, calendar: calendar) || deal.gaveUp($0, calendar: calendar)
                || deal.kind(on: $0, calendar: calendar) != nil
        }
        guard fits else { return nil }
        deal.liftCount = deal.liftCount(freeing: { !overrides.booksKind(on: $0, calendar: calendar) }, calendar: calendar)
        return deal
    }

    /// The deal with each lift the CNS budget moved recorded on its new day.
    private static func recordingRelocations(from plan: WeekPlan, to passed: WeekPlan,
                                             calendar: Calendar) -> WeekDeal? {
        guard var deal = passed.deal else { return nil }
        for lift in plan.days where lift.kind == .lift {
            guard let moved = passed.days.first(where: { $0.id == lift.id }),
                  !calendar.isDate(moved.date, inSameDayAs: lift.date),
                  let a = deal.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: lift.date) }),
                  let b = deal.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: moved.date) })
            else { continue }
            (deal.days[a].kind, deal.days[b].kind) = (deal.days[b].kind, deal.days[a].kind)
        }
        return deal
    }

    /// Every week keeps at least one rest day: lift plus sport days top out at
    /// six (finding 8 of the 2026-11-10 generator audit, where 504 of 720
    /// five-day and 648 of 720 six-day requests came back as seven-day
    /// weeks). `generate` plans a full week again with one lift day fewer;
    /// this is the guard for a week a later pass filled again. Runs last, on
    /// the finished week, so no placement pass can undo it.
    ///
    /// The day given up is the weakest planner-built one: a complement
    /// session before a sport session, a complement that presses nothing
    /// before one that carries the week's pressing (finding 11),
    /// and then the one with the fewest sets (then the latest), so the
    /// sport's own work and the heavier complement days stay. A protected
    /// day is the user's own booking and is never touched. The reason line
    /// says why the day is a rest day.
    static func reserveRestDay(plan: WeekPlan) -> WeekPlan {
        guard !plan.days.isEmpty, !plan.days.contains(where: { $0.kind == .rest }) else { return plan }
        func key(_ i: Int) -> (Int, Int, Int) {
            let w = plan.days[i].generatedWorkout.map { [$0] } ?? []
            let presses = WorkoutGenerator.patternSets(w, SportSeasonGenerator.pushPatterns) > 0
            return (presses ? 1 : 0, w.flatMap(\.exercises).reduce(0) { $0 + $1.sets }, -i)
        }
        let candidates = plan.days.indices.filter { !plan.days[$0].protected && plan.days[$0].kind == .lift }
        let complements = candidates.filter { plan.days[$0].isComplementSession }
        let pool = complements.isEmpty ? candidates : complements
        guard let target = pool.min(by: { key($0) < key($1) }) else { return plan }
        let dropped = plan.days[target]
        var out = plan
        out.days[target] = DayPlan(
            date: dropped.date,
            kind: .rest,
            title: "Rest",
            generatedReason: restReason(dropped)
        )
        return out
    }

    /// Why a lift day became the week's rest day.
    static func restReason(_ dropped: DayPlan) -> String {
        "Rest. Seven training days leaves no time to recover, so "
            + (dropped.title.isEmpty ? "this session" : "your \(dropped.title) session") + " became a rest day"
    }

    /// Reason on a rest day the week's shape placed.
    static let shapeRestReasonPrefix = "Rest slot from "
    /// Reason on a rest day left over when the shape queue ran out.
    static let noShapeSlotReason = "No more shape slots"

    /// User model 2.1 (PLAN-user-model.md part 6): move an authored lift
    /// session off a weekday x length slot this person does not keep
    /// (`AdherenceModel.weakSlots()`) onto a free rest day they keep more
    /// often. The lift count, the written session order and the content of
    /// the session stay; only its date changes.
    ///
    /// - Sources: unprotected authored lift days after today on a weak slot,
    ///   longest first, then earliest.
    /// - Targets: unprotected free rest days after today (no reason, or the
    ///   shape's own rest), off the week's unavailable days, strictly between
    ///   the source's neighbouring lift days, outside the race and hard-event
    ///   buffers, whose slot rate beats the source's and is not weak itself.
    /// - A move that breaks the CNS budget is refused; the next target is tried.
    ///
    /// `heldMoves` (the moves an earlier build of this week made) are replayed
    /// first, whatever `today` is, so a session does not return to its weak day
    /// once that day arrives. The moves made or held go out on
    /// `WeekPlan.attendanceMoves`.
    static func applyAttendancePlacement(plan: WeekPlan,
                                         adherence: AdherenceModel?,
                                         overrides: WeekOverrides?,
                                         defaultMinutes: Int,
                                         today: Date,
                                         heldMoves: [AttendanceMove] = [],
                                         calendar: Calendar = .current) -> WeekPlan {
        func index(of date: Date) -> Int? {
            plan.days.firstIndex { calendar.isDate($0.date, inSameDayAs: date) }
        }
        var moves = heldMoves.filter { index(of: $0.from) != nil && index(of: $0.to) != nil }
        let weak = adherence?.weakSlots() ?? []
        guard !weak.isEmpty || !moves.isEmpty else { return plan }
        let weakBySlot = Dictionary(weak.map { ($0.slot, $0) }, uniquingKeysWith: { a, _ in a })
        let todayStart = calendar.startOfDay(for: today)

        func day(_ d: Date) -> Date { calendar.startOfDay(for: d) }
        func minutes(_ d: DayPlan) -> Int {
            d.durationMinutes ?? d.generatedWorkout?.estimatedMinutes ?? defaultMinutes
        }
        func weekday(_ d: Date) -> Weekday { Weekday.from(date: d, calendar: calendar) }
        func slot(_ d: Date, _ length: AdherenceModel.LengthBucket) -> AdherenceModel.Slot {
            AdherenceModel.Slot(weekday: weekday(d), length: length, kind: .lift)
        }
        func hasCustomRoutine(_ d: Date) -> Bool { overrides?.customRoutineId(for: d, calendar: calendar) != nil }
        let opensForLift = freeDayRule(overrides: overrides, calendar: calendar)

        var out = plan
        var heldIds: Set<UUID> = []

        /// Whether a date keeps the lift at `s` between its neighbouring lifts.
        func keepsOrder(_ date: Date, movingFrom s: Int) -> Bool {
            let sourceDay = day(out.days[s].date)
            let others = out.days.indices.filter { $0 != s && out.days[$0].kind == .lift }.map { day(out.days[$0].date) }
            return (others.filter { $0 < sourceDay }.max().map { date > $0 } ?? true)
                && (others.filter { $0 > sourceDay }.min().map { date < $0 } ?? true)
        }

        /// The week with the lift at `s` on the rest day at `t`.
        func moving(_ s: Int, to t: Int, reason: String) -> WeekPlan {
            let source = out.days[s]
            var trial = out
            var moved = source
            moved.date = out.days[t].date
            let note = attendanceMoveNote(from: source.date, reason: reason, calendar: calendar)
            moved.generatedReason = source.generatedReason.map { $0 + " · " + note } ?? note
            trial.days[t] = moved
            let session = source.title.isEmpty ? "This session" : "Your \(source.title) session"
            trial.days[s] = DayPlan(
                date: source.date,
                kind: .rest,
                title: "Rest",
                generatedReason: "Rest. \(session) moved to \(weekday(moved.date).short), a day you keep more often"
            )
            return trial
        }

        // Replay the week's earlier moves. A target already past takes the
        // session back on any free rest day: refusing would leave it on an
        // earlier past day, where it reads as missed.
        for move in moves {
            guard let s = index(of: move.from), let t = index(of: move.to) else { continue }
            let source = out.days[s], target = out.days[t]
            guard source.kind == .lift, !source.protected, !hasCustomRoutine(source.date),
                  target.kind == .rest, !target.protected, !hasCustomRoutine(target.date) else { continue }
            let trial = moving(s, to: t, reason: move.reason)
            if day(target.date) >= todayStart {
                guard opensForLift(target), keepsOrder(day(target.date), movingFrom: s),
                      !CNSBudgetEngine.violates(trial) else { continue }
            }
            out = trial
            heldIds.insert(source.id)
        }

        let sources = out.days.indices.filter { i in
            let d = out.days[i]
            guard d.kind == .lift, !d.protected, !heldIds.contains(d.id), d.generatedWorkout?.authoredRoutineId != nil,
                  day(d.date) > todayStart, !hasCustomRoutine(d.date) else { return false }
            return weakBySlot[slot(d.date, AdherenceModel.bucket(minutes: minutes(d)))] != nil
        }
        .sorted { a, b in
            let ma = minutes(out.days[a]), mb = minutes(out.days[b])
            if ma != mb { return ma > mb }
            return out.days[a].date < out.days[b].date
        }

        for s in sources {
            let source = out.days[s]
            let length = AdherenceModel.bucket(minutes: minutes(source))
            let sourceSlot = slot(source.date, length)
            guard let adherence, let weakSlot = weakBySlot[sourceSlot] else { continue }
            let sourceRate = adherence.rate(for: sourceSlot)
            let sourceDay = day(source.date)

            let candidates: [(index: Int, rate: Double, distance: Double)] = out.days.indices.compactMap { t in
                let d = out.days[t]
                let date = day(d.date)
                guard opensForLift(d), date > todayStart,
                      keepsOrder(date, movingFrom: s) else { return nil }
                let targetSlot = slot(d.date, length)
                let rate = adherence.rate(for: targetSlot)
                guard rate > sourceRate, weakBySlot[targetSlot] == nil else { return nil }
                return (t, rate, abs(date.timeIntervalSince(sourceDay)))
            }
            .sorted { a, b in
                if a.rate != b.rate { return a.rate > b.rate }
                if a.distance != b.distance { return a.distance < b.distance }
                return out.days[a.index].date < out.days[b.index].date
            }

            for candidate in candidates {
                let trial = moving(s, to: candidate.index, reason: weakSlot.reason)
                guard !CNSBudgetEngine.violates(trial) else { continue }
                moves.removeAll { calendar.isDate($0.from, inSameDayAs: source.date) }
                moves.append(AttendanceMove(from: source.date, to: out.days[candidate.index].date, reason: weakSlot.reason))
                out = trial
                break
            }
        }
        out.attendanceMoves = moves.isEmpty ? nil : moves
        return out
    }

    /// The note a lift attendance placement moved carries on its new day.
    static func attendanceMoveNote(from: Date, reason: String, calendar: Calendar = .current) -> String {
        "Moved from \(Weekday.from(date: from, calendar: calendar).short): \(reason)"
    }

    /// Whether a moved lift may land on a day: an unprotected free rest day,
    /// off the week's unavailable days, holding no saved workout, and outside
    /// the race and hard-event buffers.
    static func freeDayRule(overrides: WeekOverrides?, calendar: Calendar) -> (DayPlan) -> Bool {
        let inEventBuffer = eventBufferRule(overrides: overrides, calendar: calendar)
        return { d in
            d.kind == .rest && !d.protected && isFreeRest(d)
                && overrides?.unavailableDays.contains(Weekday.from(date: d.date, calendar: calendar)) != true
                && overrides?.customRoutineId(for: d.date, calendar: calendar) == nil
                && !inEventBuffer(d.date)
        }
    }

    /// Whether a date sits in the taper or recovery around a race or a hard
    /// event.
    static func eventBufferRule(overrides: WeekOverrides?, calendar: Calendar) -> (Date) -> Bool {
        let events = overrides?.events ?? []
        func eventsOn(_ d: Date, offset: Int) -> [WeekEvent] {
            guard let other = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: d)) else { return [] }
            return events.filter { calendar.isDate($0.date, inSameDayAs: other) }
        }
        return { d in
            eventsOn(d, offset: 1).contains { $0.kind == .race && $0.intensity != .light }
                || eventsOn(d, offset: 2).contains { $0.kind == .race && $0.intensity == .hard }
                || eventsOn(d, offset: -1).contains { $0.intensity == .hard }
                || eventsOn(d, offset: 1).contains { $0.kind == .sportSession && $0.intensity == .hard }
        }
    }

    /// Whether a date is one of the two taper days before the event-prep peak.
    static func peakTaperRule(memory: TrainingMemory, calendar: Calendar) -> (Date) -> Bool {
        guard memory.seasonForPlanner == .eventPrep, let peak = memory.peakDate else { return { _ in false } }
        let peakStart = calendar.startOfDay(for: peak)
        return { d in
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: peakStart).day
            return days.map { (1...2).contains($0) } ?? false
        }
    }

    /// A rest day no rule claimed: no reason, or only the shape's own rest.
    /// Taper, recovery, unavailable and the rest-day reserve carry a reason
    /// of their own.
    static func isFreeRest(_ day: DayPlan) -> Bool {
        guard let reason = day.generatedReason else { return true }
        return reason == noShapeSlotReason
            || (reason.hasPrefix(shapeRestReasonPrefix) && !reason.contains(" · "))
    }

    /// PR 10A, the arc deload's day off: one lift day becomes a recovery
    /// rest day, the one whose loss leaves the remaining lift days most
    /// evenly spaced (largest minimum gap; the latest date on a tie). Only
    /// when the week has 3+ lifts, so 2 or more remain. `generate` then plans
    /// the week again with that day off.
    static func demoteForDeload(plan: WeekPlan,
                                calendar: Calendar = .current) -> WeekPlan {
        var out = plan
        let liftIdxs = out.days.indices.filter { out.days[$0].kind == .lift }
        guard liftIdxs.count >= 3 else { return out }
        var best: (idx: Int, score: Int)? = nil
        for drop in liftIdxs {
            let remaining = liftIdxs.filter { $0 != drop }
                .map { calendar.startOfDay(for: out.days[$0].date).timeIntervalSince1970 }
                .sorted()
            guard remaining.count >= 2 else { continue }
            var gaps: [Double] = []
            for i in 1..<remaining.count {
                gaps.append(remaining[i] - remaining[i - 1])
            }
            let minGap = Int((gaps.min() ?? 0) / 86_400)
            if best == nil || minGap > best!.score {
                best = (drop, minGap)
            }
        }
        if let drop = best?.idx {
            out.days[drop] = DayPlan(
                date: out.days[drop].date,
                kind: .rest,
                title: "Recovery",
                generatedReason: "Recovery day. You've trained hard the last few weeks"
            )
        }
        return out
    }

    /// PR 10A, the arc deload's volume: every lift day's sets at x0.7
    /// (clamped 1-8, the IntensityBias.deload factor).
    /// Scales the generated workouts in place: same exercises, same order,
    /// only the set counts shrink. Skips a workout already cut
    /// (`deloadScaled`: the season engine cuts its own sessions), and marks
    /// the ones it cuts, so a second call changes nothing.
    static func scaleForDeload(plan: WeekPlan) -> WeekPlan {
        var out = plan
        for idx in out.days.indices where out.days[idx].kind == .lift {
            guard var workout = out.days[idx].generatedWorkout,
                  workout.deloadScaled != true else { continue }
            for e in workout.exercises.indices {
                let scaled = Int((Double(workout.exercises[e].sets) * 0.7).rounded())
                workout.exercises[e].sets = max(1, min(8, scaled))
            }
            workout.deloadScaled = true
            out.days[idx].generatedWorkout = workout
        }
        return out
    }

    /// Phase 2: when readinessScore < 0.3 AND we have real data, cap
    /// liftDaysPerWeek at 3 for this planning pass. Pure / testable —
    /// no side effects, no persistence. The brief explicitly anchors
    /// this as a SILENT rule; the user's self-reported value stays
    /// untouched in TrainingMemory.
    static func applyReadinessLiftDayFloor(
        memory: TrainingMemory,
        context: GeneratorContext
    ) -> TrainingMemory {
        guard context.hasReadinessData,
              context.readinessScore < 0.3,
              memory.liftDaysPerWeek > 3 else {
            return memory
        }
        var out = memory
        out.liftDaysPerWeek = 3
        return out
    }

    /// Inspect the most recent 7-day feedback + sport-log windows and nudge
    /// the memory before planning. Conservative — at most ±1 lift day per
    /// regen so repeated "too hard" weeks (or a heavy sport week) don't
    /// collapse the schedule to zero in one shot.
    ///
    /// Signals combine into a SINGLE nudge: trim wins over expand (we
    /// always err toward recovery), and the two trim triggers (feedback
    /// "too_hard" ≥2, OR hard sport days ≥3) don't double-stack.
    static func applyRecentSignalBias(
        memory: TrainingMemory,
        feedback: [FeedbackEntry],
        sportLogs: [SportLogEntry] = [],
        sessions: [SavedSession] = [],
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> TrainingMemory {
        let cutoff = calendar.date(byAdding: .day, value: -7, to: now) ?? Date.distantPast

        let recentFb = feedback.filter { $0.date >= cutoff }
        var tooHard = Double(recentFb.filter { $0.difficulty == "too_hard" }.count)
        var tooEasy = Double(recentFb.filter { $0.difficulty == "too_easy" }.count)

        // One-tap feel ratings. A session that also has a rated FeedbackEntry
        // (same template, same day) is counted once, through the entry. An
        // abandoned session stores its stop reason in `feel`, which none of
        // these labels match, so it contributes nothing.
        let rated = recentFb.filter { $0.difficulty != nil }
        for session in sessions where session.endTime >= cutoff && session.endTime <= now {
            guard let weight = feelWeight(session.feel) else { continue }
            let alreadyCounted = rated.contains {
                $0.sessionId == session.templateId
                    && calendar.isDate($0.date, inSameDayAs: session.endTime)
            }
            if alreadyCounted { continue }
            if weight > 0 { tooHard += weight } else { tooEasy -= weight }
        }

        // Distinct calendar days with at least one HARD sport log, deduped
        // by start of day so one session split into two logs counts once.
        let hardSportDays = Set(
            sportLogs
                .filter { $0.intensity == .hard && $0.date >= cutoff }
                .map { calendar.startOfDay(for: $0.date) }
        ).count

        let feedbackTrim = tooHard >= 2 && tooHard > tooEasy
        let sportTrim    = hardSportDays >= 3
        let feedbackExpand = tooEasy >= 2 && tooEasy > tooHard

        var adjusted = memory
        if feedbackTrim || sportTrim {
            adjusted.liftDaysPerWeek = max(0, adjusted.liftDaysPerWeek - 1)
        } else if feedbackExpand {
            // Planner's per-week loop already caps against actual empty slots.
            adjusted.liftDaysPerWeek = min(6, adjusted.liftDaysPerWeek + 1)
        }
        return adjusted
    }

    /// Difficulty vote of a Complete-screen feel label: positive is too hard,
    /// negative too easy, nil neutral. "Hard" counts half, so two of them are
    /// one "Too much".
    static func feelWeight(_ feel: String?) -> Double? {
        switch feel {
        case "Too much": return 1
        case "Hard": return 0.5
        case "Too easy": return -1
        default: return nil
        }
    }

    /// PR 5 (weekly-coach roadmap) — merge a `WeekTone` into the
    /// generator strategy. Composes orthogonally with whatever the LLM
    /// supplied: tone fills in defaults but never overwrites an
    /// explicitly-set strategy field. Returns the base strategy
    /// unchanged when tone is nil or `.typical`.
    static func applyWeekTone(
        base: GeneratorStrategy,
        tone: WeekTone?,
        sessionMinutes: Int
    ) -> GeneratorStrategy {
        guard let tone, tone != .typical else { return base }
        var out = base
        // intensityBias: only override when the caller didn't already pick
        // a non-normal bias. An explicit LLM "push" beats a tone-derived
        // "deload" — the LLM saw the user's specific request.
        if out.intensityBias == .normal {
            out.intensityBias = tone.asIntensityBias
        }
        // durationMinutes: only `.busy` actively compresses sessions, and
        // only when the caller didn't already set a duration. Clamp to
        // the same hard bound the rest of the pipeline respects.
        if out.durationMinutes == nil && tone.durationMultiplier != 1.0 {
            let compressed = Int(Double(sessionMinutes) * tone.durationMultiplier)
            let hard = TrainingConstraints.sessionMinutesHardRange
            out.durationMinutes = max(hard.lowerBound, min(hard.upperBound, compressed))
        }
        return out
    }

    private static func generateUnbiased(
        memory: TrainingMemory,
        overrides: WeekOverrides?,
        routines: [BundledRoutineRow],
        recentlyPicked: Set<Int>,
        today: Date,
        calendar: Calendar,
        context: GeneratorContext = .empty,
        strategy: GeneratorStrategy = .auto,
        held: WeekDeal? = nil
    ) -> WeekPlan {
        // PR 5 (weekly-coach roadmap) — apply week-level intent dial.
        // `WeekTone` biases intensity and (for `.busy`) compresses session
        // duration. Composes with any incoming LLM strategy: LLM-set
        // fields win, tone fills in where the strategy is auto.
        let strategy = applyWeekTone(
            base: strategy,
            tone: overrides?.weekTone,
            sessionMinutes: memory.sessionMinutes
        )

        // Always Monday-of-this-week → Sunday. The Week tab shows the
        // prescription for the current calendar week, not a rolling 7-day
        // window starting today. Past days (e.g. Mon/Tue when today is Wed)
        // remain visible so the user can see what was prescribed; history of
        // what they actually did lives in HistoryScreen.
        var mondayCal = calendar
        mondayCal.firstWeekday = 2
        let start = today.startOfTrainingWeek(calendar: mondayCal)
        let dates: [Date] = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let shape = WeeklyShape.resolve(
            primarySport: memory.primarySport,
            season: memory.seasonForPlanner(weekOf: start, calendar: calendar)
        )

        var slots: [DayPlan?] = Array(repeating: nil, count: 7)

        // Step 1 — events from the per-week overrides (sport sessions + races).
        if let overrides {
            for (i, date) in dates.enumerated() {
                guard let event = overrides.events(on: date, calendar: calendar).first else { continue }
                slots[i] = makeEventSlot(date: date, event: event)
            }
        }

        // Step 2 — force rest on overridden unavailable weekdays.
        if let overrides, !overrides.unavailableDays.isEmpty {
            for (i, date) in dates.enumerated() where slots[i] == nil {
                let weekday = Weekday.from(date: date, calendar: calendar)
                if overrides.unavailableDays.contains(weekday) {
                    slots[i] = DayPlan(
                        date: date,
                        kind: .rest,
                        title: "Rest",
                        generatedReason: "You marked \(weekday.short) as off this week"
                    )
                }
            }
        }

        // Step 3 — apply per-day kind overrides (Move-to-day swaps, force-kind).
        // These are protected so subsequent rules can't undo them.
        //
        // A .lift override only reserves its slot here; its workout is built in
        // step 6, once the whole week's lift days are known, so pinned and
        // queue-filled lifts share ONE lift index in date order. The season
        // engine keys the whole session off sessionIndex (= liftIndex), so two
        // lift days with the same index get the same session. Numbering pinned
        // days on their own, from 0, made a Week-tab drag (rest becomes a pinned
        // lift, the next lift stays queue-filled) produce "Session 1" twice.
        var pinnedLifts: [(idx: Int, date: Date, override: DayKindOverride)] = []
        if let overrides {
            for (i, date) in dates.enumerated() where slots[i] == nil {
                guard let ov = overrides.override(on: date, calendar: calendar) else { continue }
                if case .lift = ov {
                    pinnedLifts.append((i, date, ov))
                    slots[i] = DayPlan(date: date, kind: .lift, title: "", protected: true)
                } else {
                    slots[i] = makeOverrideSlot(date: date, override: ov, memory: memory, routines: routines, recentlyPicked: recentlyPicked, context: context, strategy: strategy)
                }
            }
        }

        // Step 4 — build remaining shape queue, accounting for shape sport slots
        // already satisfied by sport-session events (NOT race events; races
        // express something different and shouldn't consume a sport quota).
        let placedSportSessions = slots.compactMap { $0 }
            .filter { $0.kind == .sport }
            .count
        var queue: [DayKind] = []
        var sportsToSkip = placedSportSessions
        for kind in shape.kinds {
            if kind == .sport && sportsToSkip > 0 {
                sportsToSkip -= 1
                continue
            }
            queue.append(kind)
        }

        // Step 5 — apply user's lift-days target, accounting for lifts already
        // placed via dayOverrides. Shape's lift count is a default; the user
        // override wins. Demote excess lifts from the end (preserves the
        // shape's early-week emphasis); promote rest → lift biased to maximum
        // spacing from existing lifts when adding.
        let placedLifts = slots.compactMap { $0 }.filter { $0.kind == .lift }.count
        let emptyCount = slots.filter { $0 == nil }.count
        let emptyDates = dates.indices.filter { slots[$0] == nil }.map { dates[$0] }
        let heldKinds = held.map { deal in emptyDates.compactMap { deal.kind(on: $0, calendar: calendar) } }
        let usedQueue = heldKinds ?? Array(queue.prefix(emptyCount))
        let liftTarget = held?.liftCount ?? memory.liftDaysPerWeek
        let liftBudget = max(0, min(liftTarget - placedLifts, emptyCount))
        let adjustedQueue = adjustForLiftBudget(usedQueue, target: liftBudget)

        // Step 6 — walk adjusted queue, fill empty slots.
        // First pass: lay down the kinds. Lift indexing happens in the
        // second pass so we know totalLifts before generating workouts.
        var qi = 0
        var pendingKinds: [(idx: Int, date: Date, kind: DayKind)] = []
        for (i, date) in dates.enumerated() where slots[i] == nil {
            guard qi < adjustedQueue.count else {
                slots[i] = DayPlan(
                    date: date,
                    kind: .rest,
                    title: "Rest",
                    generatedReason: noShapeSlotReason
                )
                continue
            }
            pendingKinds.append((i, date, adjustedQueue[qi]))
            qi += 1
        }

        // Generated-workout pass: compute total lifts in this regen,
        // then walk pendingKinds in date order assigning a lift index
        // so the workout generator can pick A/B/push/pull/legs/etc.
        let profile = DemographicProfile.from(memory)
        let totalLifts = pendingKinds.filter { $0.kind == .lift }.count
            + slots.compactMap { $0 }.filter { $0.kind == .lift }.count
        // One lift index for pinned and queue-filled lift days. A day the user
        // moved a workout onto keeps that workout's index; every other lift
        // day takes the remaining indices in date order, so no session repeats.
        var keptIndexBySlot: [Int: Int] = [:]
        for pinned in pinnedLifts {
            guard let kept = overrides?.keptLiftIndex(on: pinned.date, calendar: calendar),
                  kept < totalLifts, !keptIndexBySlot.values.contains(kept) else { continue }
            keptIndexBySlot[pinned.idx] = kept
        }
        let freeIndices = (0..<max(totalLifts, 1)).filter { !keptIndexBySlot.values.contains($0) }
        let unkeptSlots = (pinnedLifts.map(\.idx) + pendingKinds.filter { $0.kind == .lift }.map(\.idx))
            .filter { keptIndexBySlot[$0] == nil }
            .sorted()
        var liftIndexBySlot = keptIndexBySlot
        for (slot, index) in zip(unkeptSlots, freeIndices) { liftIndexBySlot[slot] = index }

        // A lift defers to the sport days of the finished week, as `rebuildLift`
        // reads them. The passes in steps 6.5 to 7.5 add and remove sport days
        // after the lifts are built, so run them first on a draft that holds
        // only the kinds (generator backlog 4.9, 4.15). The support pattern
        // stays out: `applySupportPattern` lightens the lifts beside its days.
        var draft = slots
        for entry in pendingKinds {
            draft[entry.idx] = DayPlan(date: entry.date, kind: entry.kind, title: "",
                                       sport: entry.kind == .sport ? memory.primarySport : nil)
        }
        applySecondarySportPromotion(&draft, memory: memory, overrides: overrides,
                                     today: today, calendar: calendar)
        applyTaperAndRecovery(&draft, dates: dates, memory: memory, overrides: overrides, calendar: calendar)
        let finalSport = Set(draft.indices.filter { draft[$0]?.kind == .sport })
        func isNextToSport(_ idx: Int) -> Bool {
            finalSport.contains(idx - 1) || finalSport.contains(idx + 1)
        }
        for pinned in pinnedLifts {
            let liftIndex = liftIndexBySlot[pinned.idx] ?? 0
            if keptIndexBySlot[pinned.idx] != nil {
                // Built exactly as the queue builds a lift (same seed), so the
                // moved day reproduces the session it had before the move. A
                // focus chip on the moved day still picks the session (2.21).
                let focus = pinned.override.liftFocus
                var liftStrategy = strategy
                if let focus { liftStrategy.focus = focus.asWorkoutFocus }
                var day = makeSlot(date: pinned.date, kind: .lift, memory: memory, profile: profile,
                                   routines: routines, recentlyPicked: recentlyPicked,
                                   shapeDescription: shape.description, slotOffset: pinned.idx,
                                   liftIndex: liftIndex, totalLifts: totalLifts,
                                   adjacentSportDay: isNextToSport(pinned.idx),
                                   context: context, strategy: liftStrategy)
                day.protected = true
                day.generatedReason = focus.map { "You set this day as \($0.label.lowercased())" }
                    ?? overrides?.movedReason(on: pinned.date, calendar: calendar)
                    ?? "You moved this workout here"
                slots[pinned.idx] = day
            } else {
                slots[pinned.idx] = makeOverrideSlot(date: pinned.date, override: pinned.override, memory: memory, routines: routines, recentlyPicked: recentlyPicked, context: context, strategy: strategy,
                                                     liftIndex: liftIndex, totalLifts: max(1, totalLifts),
                                                     adjacentSportDay: isNextToSport(pinned.idx))
            }
            slots[pinned.idx]?.liftIndex = liftIndex
        }
        for entry in pendingKinds {
            // A lift slot defers to the sport (lightens) when a sport day sits
            // immediately before or after it.
            let adjacentSport = isNextToSport(entry.idx)
            slots[entry.idx] = makeSlot(
                date: entry.date,
                kind: entry.kind,
                memory: memory,
                profile: profile,
                routines: routines,
                recentlyPicked: recentlyPicked,
                shapeDescription: shape.description,
                slotOffset: entry.idx,
                liftIndex: liftIndexBySlot[entry.idx] ?? 0,
                totalLifts: totalLifts,
                adjacentSportDay: adjacentSport,
                context: context,
                strategy: strategy
            )
            if entry.kind == .lift { slots[entry.idx]?.liftIndex = liftIndexBySlot[entry.idx] }
        }

        // Step 6.5 — secondary-sport in-season promotion. For each non-primary
        // sport whose season today is .inSeason / .eventPrep, demote one
        // rest slot to a sport slot for that sport — UNLESS the user already
        // booked a WeekEvent for it. Without this, picking "skiing pre-season"
        // alongside primary climbing was dead data: only the primary's season
        // ever moved the shape. Capped to keep multi-sport users from getting
        // all-sport weeks.
        applySecondarySportPromotion(&slots, memory: memory, overrides: overrides,
                                     today: today, calendar: calendar)

        // Step 6.6 — primary/support de-confliction (PLAN-primary-support.md).
        // When the user has declared a SUPPORT sport's weekly pattern, stamp
        // those days and reflow the primary lift week AROUND them (buffer +
        // weekly-load lightening). Supersedes the crude promotion for that
        // sport (see the skip in applySecondarySportPromotion). Runs before the
        // buffer passes so they see the stamped support days.
        applySupportPattern(&slots, memory: memory, calendar: calendar)

        // Steps 7 and 7.5 — best-practice rules and the peak-date taper.
        applyTaperAndRecovery(&slots, dates: dates, memory: memory, overrides: overrides, calendar: calendar)

        let days = slots.compactMap { $0 }
        var plan = WeekPlan(
            days: days,
            generatedAt: Date(),
            inputsHash: memory.planInputsHash(on: start, calendar: calendar)
        )
        let dealt = pendingKinds.map(\.kind)
        plan.deal = WeekDeal(
            days: emptyDates.enumerated().map { WeekDeal.Day(date: $1, kind: $0 < dealt.count ? dealt[$0] : .rest) },
            liftDaysPerWeek: memory.liftDaysPerWeek,
            liftCount: totalLifts
        )
        return plan
    }

    // MARK: - One lift day again

    /// Build the workout of one lift day in a built week again, fitted to
    /// `minutes` (nil = the usual length), with the arguments the week was built
    /// with. `base` is a strategy the caller picked (the LLM refinement's);
    /// the week's tone fills only what it leaves at the default. `hashSeed`
    /// nil = the memory's plan hash, as the week build uses. Not covered:
    /// changes a later pass made to the session itself (support-sport
    /// lightening, the travel template).
    static func rebuildLift(_ day: DayPlan,
                            in plan: WeekPlan,
                            minutes: Int?,
                            memory: TrainingMemory,
                            tone: WeekTone?,
                            deloadWeek: Bool,
                            recentlyPicked: Set<Int>,
                            context: GeneratorContext,
                            base: GeneratorStrategy = .auto,
                            hashSeed: String? = nil) -> GeneratedWorkout? {
        guard day.kind == .lift, let idx = plan.days.firstIndex(where: { $0.id == day.id }) else { return nil }
        let lifts = plan.days.filter { $0.kind == .lift }
        guard let liftIndex = day.liftIndex ?? lifts.firstIndex(where: { $0.id == day.id }) else { return nil }
        // The target the week was built on, after the feedback and readiness
        // trims.
        var memory = memory
        if let target = plan.deal?.liftDaysPerWeek { memory.liftDaysPerWeek = target }
        // The phase and week counter of the day being rebuilt, as
        // `generate` reads its week's (program quality 1.11).
        memory.planClock = day.date
        let nextToSport = [idx - 1, idx + 1].contains {
            plan.days.indices.contains($0) && plan.days[$0].kind == .sport
        }
        let workout = WorkoutGenerator.generateLift(
            liftIndex: liftIndex,
            totalLifts: max(liftIndex + 1, plan.deal?.liftCount ?? lifts.count),
            memory: memory,
            profile: DemographicProfile.from(memory),
            hashSeed: hashSeed ?? memory.planInputsHash,
            recentlyPicked: recentlyPicked,
            context: context,
            strategy: applyWeekTone(base: base, tone: tone, sessionMinutes: memory.sessionMinutes),
            adjacentSportDay: nextToSport,
            date: day.date,
            dayMinutes: minutes
        )
        guard deloadWeek else { return workout }
        var built = day
        built.generatedWorkout = workout
        var week = plan
        week.days = [built]
        return scaleForDeload(plan: week).days[0].generatedWorkout
    }

    // MARK: - Day-override slot

    private static func makeOverrideSlot(
        date: Date,
        override: DayKindOverride,
        memory: TrainingMemory,
        routines: [BundledRoutineRow],
        recentlyPicked: Set<Int>,
        context: GeneratorContext = .empty,
        strategy: GeneratorStrategy = .auto,
        /// Position of this day among the week's pinned lift days, and how many
        /// there are. Threaded so each pinned day generates a different session.
        liftIndex: Int = 0,
        totalLifts: Int = 1,
        adjacentSportDay: Bool = false
    ) -> DayPlan {
        switch override {
        case .rest:
            return DayPlan(date: date, kind: .rest, title: "Rest",
                           protected: true,
                           generatedReason: "You set this day to rest")

        case .lift(let routineId, let focus):
            if let id = routineId, let r = routines.first(where: { $0.id == id }) {
                // User-picked routine wins over focus — a routine is a
                // specific recipe; focus is a category. If the user wanted
                // both they'd pick a routine whose focus matches.
                return DayPlan(date: date, kind: .lift,
                               title: r.name,
                               routineId: r.id,
                               protected: true,
                               generatedReason: "You picked this workout for this day")
            }
            // PR 5: when the override carries a focus, fold it into the
            // strategy so the generator picks a push/pull/legs/etc. shape
            // matching the user's intent. focus overrides anything the
            // tone-merged strategy already had — the focus is a more
            // specific directive than the week-level tone.
            var liftStrategy = strategy
            if let focus { liftStrategy.focus = focus.asWorkoutFocus }
            let profile = DemographicProfile.from(memory)
            let workout = WorkoutGenerator.generateLift(
                liftIndex: liftIndex,
                totalLifts: totalLifts,
                memory: memory,
                profile: profile,
                hashSeed: memory.planInputsHash + "-lift-override-\(liftIndex)",
                recentlyPicked: recentlyPicked,
                context: context,
                strategy: liftStrategy,
                adjacentSportDay: adjacentSportDay,
                date: date
            )
            let reason = focus.map { "You set this day as \($0.label.lowercased())" }
                ?? "You set this day to lift"
            return DayPlan(date: date, kind: .lift,
                           title: workout.title,
                           generatedWorkout: workout,
                           protected: true,
                           generatedReason: reason)

        case .sport(let slug):
            let sport = (slug ?? memory.primarySport?.slug).flatMap { s in
                Sport.catalog.first(where: { $0.slug == s })
            } ?? memory.primarySport
            return DayPlan(date: date, kind: .sport,
                           title: sport.map { "\($0.name) session" } ?? "Sport day",
                           sport: sport,
                           protected: true,
                           generatedReason: "You set this day to sport")
        }
    }

    // MARK: - Event slot

    private static func makeEventSlot(date: Date, event: WeekEvent) -> DayPlan {
        switch event.kind {
        case .sportSession:
            return DayPlan(
                date: date,
                kind: .sport,
                title: event.title.isEmpty
                    ? (event.sport.map { "\($0.name) session" } ?? "Sport session")
                    : event.title,
                sport: event.sport,
                protected: true,
                generatedReason: "You scheduled this for \(weekdayShort(date))"
            )
        case .race:
            return DayPlan(
                date: date,
                kind: .event,
                title: event.title.isEmpty ? "Event" : event.title,
                sport: event.sport,
                protected: true,
                generatedReason: "Event you scheduled (\(event.intensity.label.lowercased()) intensity)"
            )
        case .outOfTown:
            // PR 5 — travel day. Generate a bodyweight `.lift` template
            // the user can run anywhere. The exercise picks are
            // hand-curated against the bundled catalog (Push-Up, Bird
            // Dog, Glute Bridge, Plank, Mountain Climber) rather than
            // routed through WorkoutGenerator because the generator
            // doesn't currently filter by equipment availability.
            // Replacing this with a generator-driven bodyweight path is
            // a planned follow-up.
            let title = event.title.isEmpty ? "Travel: bodyweight flow" : event.title
            return DayPlan(
                date: date,
                kind: .lift,
                title: title,
                generatedWorkout: bodyweightTravelWorkout(title: title, date: date),
                protected: true,
                generatedReason: "You marked this day as out of town, so here is a bodyweight flow you can do anywhere",
                travel: true
            )
        }
    }

    /// Hand-built bodyweight template for `.outOfTown` event days. Five
    /// exercises drawn from the bundled catalog by stable id, so the
    /// resulting DayPlan renders correctly in LogScreen + carries real
    /// exerciseId values for the substitution / detail flows. Sets/reps
    /// are conservative defaults — the user can modify in-workout.
    private static func bodyweightTravelWorkout(title: String, date: Date) -> GeneratedWorkout {
        // (catalog id, name, pattern hint) — IDs stable in coach.db
        let template: [(id: Int, name: String, pattern: String)] = [
            (13,   "Push-Up",          "horizontal-push"),
            (1020, "Glute Bridge",     "hip-hinge"),
            (110,  "Bird Dog",         "anti-rotation"),
            (1058, "Plank",            "anti-extension"),
            (1053, "Mountain Climber", "locomotion"),
        ]
        let dateKey = Int(date.timeIntervalSince1970)
        let exercises = template.enumerated().map { (idx, ex) -> GeneratedExercise in
            GeneratedExercise(
                id: "travel-\(dateKey)-\(idx)-\(ex.id)",
                exerciseId: ex.id,
                name: ex.name,
                pattern: ex.pattern,
                isCompound: false,
                sets: 3,
                reps: ex.id == 1058 ? "30s hold" : "10-15",
                restSeconds: 60,
                notes: nil,
                rpe: "7-8",
                tempo: nil,
                source: .recipe
            )
        }
        return GeneratedWorkout(
            title: title,
            summary: "5 movements · ~20 min · bodyweight",
            exercises: exercises,
            estimatedMinutes: 20,
            provenance: "Travel-friendly bodyweight flow"
        )
    }

    // MARK: - Slot construction

    private static func makeSlot(
        date: Date,
        kind: DayKind,
        memory: TrainingMemory,
        profile: DemographicProfile,
        routines: [BundledRoutineRow],
        recentlyPicked: Set<Int>,
        shapeDescription: String,
        slotOffset: Int,
        liftIndex: Int,
        totalLifts: Int,
        adjacentSportDay: Bool = false,
        context: GeneratorContext = .empty,
        strategy: GeneratorStrategy = .auto
    ) -> DayPlan {
        switch kind {
        case .lift:
            // generateLift dispatches to the season engine for ski/climb;
            // adjacentSportDay lets in-season days defer to the sport.
            let workout = WorkoutGenerator.generateLift(
                liftIndex: liftIndex,
                totalLifts: totalLifts,
                memory: memory,
                profile: profile,
                hashSeed: memory.planInputsHash,
                recentlyPicked: recentlyPicked,
                context: context,
                strategy: strategy,
                adjacentSportDay: adjacentSportDay,
                date: date
            )
            return DayPlan(
                date: date,
                kind: .lift,
                title: workout.title,
                generatedWorkout: workout,
                generatedReason: workout.provenance
            )
        case .sport:
            return DayPlan(
                date: date,
                kind: .sport,
                title: memory.primarySport.map { "\($0.name) session" } ?? "Sport day",
                sport: memory.primarySport,
                generatedReason: "Sport slot from \(shapeDescription)"
            )
        case .rest:
            return DayPlan(
                date: date,
                kind: .rest,
                title: "Rest",
                generatedReason: shapeRestReasonPrefix + shapeDescription
            )
        case .event:
            return DayPlan(
                date: date,
                kind: .event,
                title: "Event",
                generatedReason: "Event slot from \(shapeDescription)"
            )
        }
    }

    private static func defaultTitle(for kind: DayKind) -> String {
        switch kind {
        case .lift:  return "Strength"
        case .sport: return "Sport"
        case .rest:  return "Rest"
        case .event: return "Event"
        }
    }

    // MARK: - Best-practice rule passes
    //
    // Each pass mutates only NON-protected slots. Protected slots are: events
    // (sport_session, race) and dayOverrides — both express explicit user intent
    // and shouldn't be auto-rewritten.

    /// Steps 7 and 7.5 of the week build, run on the draft kinds and on the
    /// built week, so both end with the same sport days.
    private static func applyTaperAndRecovery(
        _ slots: inout [DayPlan?],
        dates: [Date],
        memory: TrainingMemory,
        overrides: WeekOverrides?,
        calendar: Calendar
    ) {
        if let overrides {
            applyPreEventTaper(&slots, dates: dates, overrides: overrides, calendar: calendar)
            applyPostEventRecovery(&slots, dates: dates, overrides: overrides, calendar: calendar)
            applyPreSportBuffer(&slots, dates: dates, overrides: overrides, calendar: calendar)
        }
        // If the user is in .eventPrep and their peakDate lands in this week,
        // apply the same taper as a hard race event. Without this, .eventPrep
        // was just a label that fell through to .maintenance with no actual
        // peak/taper behavior.
        applyPeakDateTaper(&slots, dates: dates, memory: memory, calendar: calendar)
    }

    /// Pre-event taper for races. Hard race → preceding day = rest, day -2 = mobility.
    /// Moderate race → preceding day = rest only. Light race → no taper.
    private static func applyPreEventTaper(
        _ slots: inout [DayPlan?],
        dates: [Date],
        overrides: WeekOverrides,
        calendar: Calendar
    ) {
        for event in overrides.events where event.kind == .race {
            guard event.intensity != .light else { continue }
            guard let eventIdx = dates.firstIndex(where: { calendar.isDate($0, inSameDayAs: event.date) }) else {
                continue
            }

            // Day -1: rest (always for moderate + hard).
            demote(
                &slots, at: eventIdx - 1,
                to: .rest, title: "Rest",
                reason: "Tapering before \(eventTitle(event))"
            )

            // Day -2: extra rest (hard only). Pre-cleanup this was a mobility
            // slot; with the mobility catalog gone, easing in just means rest.
            if event.intensity == .hard {
                demote(
                    &slots, at: eventIdx - 2,
                    to: .rest, title: "Rest",
                    reason: "Easing into \(eventTitle(event))"
                )
            }
        }
    }

    /// Post-event recovery. Day after a hard race OR hard sport session = rest
    /// (no heavy lift). Moderate / light events don't trigger recovery.
    private static func applyPostEventRecovery(
        _ slots: inout [DayPlan?],
        dates: [Date],
        overrides: WeekOverrides,
        calendar: Calendar
    ) {
        for event in overrides.events where event.intensity == .hard {
            guard let eventIdx = dates.firstIndex(where: { calendar.isDate($0, inSameDayAs: event.date) }) else {
                continue
            }
            demote(
                &slots, at: eventIdx + 1,
                to: .rest, title: "Rest",
                reason: "Recovering from \(eventTitle(event))"
            )
        }
    }

    /// Pre-sport buffer. Day before a hard SPORT SESSION (not race — races
    /// already get the pre-event taper) → no heavy lift, demoted to rest.
    /// Lets the user show up fresh for hard climbing/grappling/etc.
    private static func applyPreSportBuffer(
        _ slots: inout [DayPlan?],
        dates: [Date],
        overrides: WeekOverrides,
        calendar: Calendar
    ) {
        for event in overrides.events
        where event.kind == .sportSession && event.intensity == .hard {
            guard let eventIdx = dates.firstIndex(where: { calendar.isDate($0, inSameDayAs: event.date) }) else {
                continue
            }
            // Only demote if the preceding slot is a lift (.rest already fine).
            let priorIdx = eventIdx - 1
            guard priorIdx >= 0,
                  let prior = slots[priorIdx],
                  !prior.protected,
                  prior.kind == .lift else { continue }
            demote(
                &slots, at: priorIdx,
                to: .rest, title: "Rest",
                reason: "Going light before \(eventTitle(event))"
            )
        }
    }

    /// Peak-date taper for .eventPrep seasons. Build 78: .eventPrep used to
    /// fall through to .maintenance with no tangible behavior. When the user's
    /// peakDate lands inside this week AND their primary season is .eventPrep:
    ///   day-1 → rest, day-2 → mobility, peak day itself → light event slot.
    /// Matches the hard-race taper from applyPreEventTaper. Skipped if the user
    /// already placed a race event for that date (no double-taper).
    static func applyPeakDateTaper(
        _ slots: inout [DayPlan?],
        dates: [Date],
        memory: TrainingMemory,
        calendar: Calendar
    ) {
        guard memory.seasonForPlanner == .eventPrep,
              let peak = memory.peakDate else { return }
        guard let peakIdx = dates.firstIndex(where: { calendar.isDate($0, inSameDayAs: peak) }) else {
            return
        }
        // If the user already protected this date with an event, the
        // applyPreEventTaper pass owned the taper — don't double-write.
        if let current = slots[peakIdx], current.protected { return }

        // Convert the peak slot itself into a protected .event placeholder so
        // the user lands on a clear "this is your peak" entry.
        slots[peakIdx] = DayPlan(
            date: dates[peakIdx],
            kind: .event,
            title: "Peak day",
            protected: true,
            generatedReason: "Your event-prep peak date"
        )
        demote(&slots, at: peakIdx - 1, to: .rest, title: "Rest",
               reason: "Tapering before peak day")
        demote(&slots, at: peakIdx - 2, to: .rest, title: "Rest",
               reason: "Easing into peak day")
    }

    /// Secondary-sport promotion. Build 78: per-sport seasons used to be a
    /// no-op for non-primary sports — the picker stored data the planner
    /// ignored. This pass takes one rest slot per secondary sport whose
    /// season on `today` is .inSeason or .eventPrep and converts it into a
    /// .sport day for that sport. Skipped when the user already placed a WeekEvent for that sport
    /// this week (no double-booking). Capped at 2 promotions per week so
    /// six-sport profiles don't blow up into all-sport weeks.
    static func applySecondarySportPromotion(
        _ slots: inout [DayPlan?],
        memory: TrainingMemory,
        overrides: WeekOverrides?,
        today: Date = Date(),
        calendar: Calendar
    ) {
        let primarySlug = memory.primarySport?.slug
        // The support sport (if declared) is placed by applySupportPattern with
        // explicit weekdays + magnitude — skip it here so it isn't double-placed.
        let supportSlug = memory.supportPattern?.sportSlug
        // Only sports the user still has selected (a deselected sport's stale
        // seasonsBySport entry stays inert), ordered by slug.
        // The phase comes from memory.season(for:on:): season months win over
        // the manual entry (program quality 1.6). A sport with neither months
        // nor a manual entry is skipped, so defaultSeason never promotes one.
        var seen = Set<String>()
        var promotable: [(Sport, SeasonPhase)] = []
        for sport in memory.sports.sorted(by: { $0.slug < $1.slug }) {
            guard seen.insert(sport.slug).inserted,
                  sport.slug != primarySlug, sport.slug != supportSlug,
                  memory.seasonMonthsBySport[sport] != nil || memory.seasonsBySport[sport] != nil
            else { continue }
            let phase: SeasonPhase = memory.season(for: sport, on: today, calendar: calendar)
            if phase == .inSeason || phase == .eventPrep { promotable.append((sport, phase)) }
        }
        let candidates = promotable.prefix(2)

        // Sports the user already booked an explicit event for this week —
        // don't double-book. Compares on slug because Sport equality is slug.
        let alreadyBooked: Set<String> = Set(
            (overrides?.events ?? [])
                .compactMap { $0.sport?.slug }
        ).union(
            // A promoted day the user dragged is pinned, not an event.
            slots.compactMap { $0 }.filter { $0.protected && $0.kind == .sport }.compactMap { $0.sport?.slug }
        )

        for (sport, _) in candidates {
            if alreadyBooked.contains(sport.slug) { continue }
            // Find the first unprotected rest slot we can demote.
            guard let idx = slots.indices.first(where: { i in
                if let s = slots[i] {
                    return !s.protected && s.kind == .rest
                }
                return false
            }), let current = slots[idx] else { continue }
            slots[idx] = DayPlan(
                date: current.date,
                kind: .sport,
                title: "\(sport.name) session",
                sport: sport,
                generatedReason: "\(sport.name) is in-season, so a placeholder day was added"
            )
        }
    }

    /// Primary/support de-confliction (PLAN-primary-support.md). Two passes,
    /// both respecting protected / event / override slots:
    ///   1. Stamp each declared support day onto its weekday's slot when that
    ///      slot is an unprotected REST (the common case — the user rests from
    ///      lifting on their climb days). Lift/protected slots are left intact.
    ///   2. Reflow the primary lift week via SupportScheduler.deconflictInPlace
    ///      (fixed weekdays, lighten-only): drop volume from lift days inside a
    ///      support recovery buffer or over the combined weekly budget, and
    ///      record a human-readable reason on the day.
    static func applySupportPattern(
        _ slots: inout [DayPlan?],
        memory: TrainingMemory,
        calendar: Calendar
    ) {
        guard let pattern = memory.supportPattern, !pattern.isEmpty else { return }
        // The interference table is authored for a ski/board primary paired with
        // a support sport, and ProfileScreen only offered the editor for that
        // pairing — but this ran on ANY primary. Switch primary from ski to
        // Running and the planner kept stamping support days onto rest slots
        // and lightening lift days via the deconflict pass. ProfileScreen now
        // also keeps the row reachable whenever a pattern exists, so the user
        // can clear it; this stops it applying where it was never authored.
        guard SportProfile.of(memory.primarySport?.slug).supportFeature else { return }
        let primaryVariant = memory.primaryVariant
        let supportSport = Sport.catalog.first { $0.slug == pattern.sportSlug }
        let verb = pattern.sportSlug == "climbing" ? "climb" : "train \(supportSport?.name ?? pattern.sportSlug)"

        // 1. Stamp support days onto matching unprotected rest slots.
        for sd in pattern.days {
            guard let idx = slots.indices.first(where: { i in
                guard let s = slots[i] else { return false }
                return Weekday.from(date: s.date, calendar: calendar) == sd.weekday
            }), let cur = slots[idx] else { continue }
            // Couldn't place it — the slot is protected, or the planner already
            // put a lift there. The day used to just VANISH from the week: the
            // user declared "I climb Tuesday" and Tuesday showed only a lift,
            // with at most a lightening note and no indication their declared
            // day had been dropped. Say so on the day itself.
            guard !cur.protected, cur.kind == .rest else {
                if !cur.protected, cur.kind == .lift {
                    slots[idx] = DayPlan(
                        date: cur.date, kind: cur.kind, title: cur.title,
                        routineId: cur.routineId, generatedWorkout: cur.generatedWorkout,
                        sport: cur.sport, protected: cur.protected,
                        generatedReason: (cur.generatedReason.map { $0 + " · " } ?? "")
                            + "Couldn't fit your \(sd.weekday.short) \(supportSport?.name ?? pattern.sportSlug) day here"
                    )
                }
                continue
            }
            slots[idx] = DayPlan(
                date: cur.date,
                kind: .sport,
                // Bare sport name — the Week tab's SupportBadge carries the
                // magnitude, and the reason line keeps it for other surfaces.
                title: supportSport?.name ?? "Support day",
                sport: supportSport,
                generatedReason: "You \(verb) on \(sd.weekday.short) (\(sd.magnitude.label.lowercased()))"
            )
        }

        // 2. Lighten colliding lift days (fixed weekdays → downgrade, not move).
        let liftEntries: [(idx: Int, weekday: Weekday, workout: GeneratedWorkout)] =
            slots.indices.compactMap { i in
                guard let s = slots[i], !s.protected, s.kind == .lift,
                      let w = s.generatedWorkout else { return nil }
                return (i, Weekday.from(date: s.date, calendar: calendar), w)
            }
        guard !liftEntries.isEmpty else { return }
        let deconflicted = SupportScheduler.deconflictInPlace(
            lifts: liftEntries.map { ($0.weekday, $0.workout) },
            pattern: pattern,
            primaryVariant: primaryVariant
        )
        for (entry, result) in zip(liftEntries, deconflicted) where !result.adjustments.isEmpty {
            guard var day = slots[entry.idx] else { continue }
            day.generatedWorkout = result.workout
            let note = result.adjustments.joined(separator: "; ")
            day.generatedReason = [day.generatedReason, note]
                .compactMap { $0 }.joined(separator: " · ")
            slots[entry.idx] = day
        }
    }

    /// Convert slot at `idx` to `kind` if (a) idx is in range, (b) the slot is
    /// not protected, and (c) the existing kind isn't already at-or-below the
    /// target severity. Skips no-op cases (e.g., asking to demote a rest to a
    /// rest).
    private static func demote(
        _ slots: inout [DayPlan?],
        at idx: Int,
        to kind: DayKind,
        title: String,
        reason: String
    ) {
        guard slots.indices.contains(idx),
              let current = slots[idx],
              !current.protected else { return }
        // Demotion ranking: lift > sport > mobility > rest. Don't promote.
        guard severity(current.kind) > severity(kind) else { return }
        slots[idx] = DayPlan(
            date: current.date,
            kind: kind,
            title: title,
            generatedReason: reason
        )
    }

    private static func severity(_ kind: DayKind) -> Int {
        switch kind {
        case .lift:  return 4
        case .sport: return 3
        case .event: return 3
        case .rest:  return 1
        }
    }

    private static func eventTitle(_ event: WeekEvent) -> String {
        event.title.isEmpty ? "your event" : event.title
    }

    private static func weekdayShort(_ date: Date, calendar: Calendar = .current) -> String {
        Weekday.from(date: date, calendar: calendar).short
    }

    // MARK: - Lift budget adjustment

    /// Shape kinds → adjusted to hit `target` lifts.
    ///
    /// Demotes extras from the end (preserves the shape's early-week emphasis).
    ///
    /// When PROMOTING (current < target), picks the rest position with the
    /// MAX distance from any existing lift — so a shape like
    /// `[lift, rest, lift, rest, rest, rest, rest]` with target 4 becomes
    /// `[lift, rest, lift, rest, lift, rest, lift]` (M-W-F-Sun spacing) rather
    /// than `[lift, lift, lift, lift, rest, rest, rest]` (front-clustered).
    static func adjustForLiftBudget(_ queue: [DayKind], target: Int) -> [DayKind] {
        var result = queue
        let current = result.filter { $0 == .lift }.count

        if current > target {
            var excess = current - target
            for i in result.indices.reversed() where excess > 0 {
                if result[i] == .lift {
                    result[i] = .rest
                    excess -= 1
                }
            }
            return result
        }

        if current < target {
            var needed = target - current

            // Promote rests one at a time, picking the rest with max distance
            // to any existing lift each round so additions spread evenly.
            // PR 10C: a promotion that CREATES a 3+ consecutive high-CNS run
            // is deprioritized — the CNS budget pass (see CNSBudgetEngine)
            // would otherwise immediately demote the day right back, costing
            // the user a lift. Ties still break toward max spacing; only
            // run-creating candidates lose to run-free ones. The very last
            // promotion may still need to create a run (e.g. 6 lifts in 7
            // days is impossible run-free), so the constraint is best-effort
            // and the CNS pass remains the backstop.
            while needed > 0 {
                let liftPositions = result.indices.filter { result[$0] == .lift }
                let restPositions = result.indices.filter { result[$0] == .rest }
                guard !restPositions.isEmpty else { break }
                let ranked: [(idx: Int, distance: Int, createsRun: Bool)] = restPositions.map { idx in
                    let d = minDistance(from: idx, to: liftPositions)
                    // Would promoting here produce a 3-run of lifts?
                    var trial = result
                    trial[idx] = .lift
                    var creates = false
                    for i in 2..<trial.count where
                        trial[i] == .lift && trial[i - 1] == .lift && trial[i - 2] == .lift {
                        creates = true
                        break
                    }
                    return (idx, d, creates)
                }
                let candidate = ranked
                    .sorted { lhs, rhs in
                        if lhs.createsRun != rhs.createsRun { return !lhs.createsRun }
                        return lhs.distance < rhs.distance
                    }
                    .last!  // max distance among run-free; falls back to run-creating
                result[candidate.idx] = .lift
                needed -= 1
            }

            // We never demote sports — fixed sports are protected, and shape sports
            // express the user's intent through their primary sport.
        }
        return result
    }

    private static func minDistance(from idx: Int, to positions: [Int]) -> Int {
        if positions.isEmpty { return Int.max }
        return positions.map { abs($0 - idx) }.min() ?? Int.max
    }
}
