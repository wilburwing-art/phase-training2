// PlanStore+EditOverrides.swift
//
// Writes a plan edit into the week's overrides so a rebuild keeps it: the
// Week-tab drag (`swap`), the coach edits the user accepts, and the focus picked
// in the day sheet.

import Foundation

extension PlanStore {
    /// Record `edits`, replayed in order from `before`, as overrides (user
    /// model 2.16). Each edit reads the week the earlier ones left.
    func record(_ edits: [PlanEdit], on before: WeekPlan, to o: inout WeekOverrides) {
        let cal = Calendar.current
        var week = before
        var changed = false
        for edit in edits {
            func day(_ id: UUID) -> DayPlan? { week.days.first { $0.id == id } }
            switch edit {
            case .move(let id, let toDate):
                if let source = day(id),
                   let target = week.days.first(where: { cal.isDate($0.date, inSameDayAs: toDate) }),
                   source.id != target.id {
                    recordMove(source, target, in: week, to: &o)
                    changed = true
                }
            case .swapKind(let id, let kind, let title, _, let sport, let note):
                if let day = day(id) {
                    changed = recordKind(kind, title: title, sport: sport, on: day, in: week, to: &o) || changed
                    if kind == .sport { recordSport(title: title, sport: sport, note: note, on: day, to: &o) }
                }
            case .addSession(let date, let kind, let title, _, let sport, let note):
                if let day = week.days.first(where: { cal.isDate($0.date, inSameDayAs: date) }) {
                    changed = recordKind(kind, title: title, sport: sport, on: day, in: week, to: &o) || changed
                    if kind == .sport { recordSport(title: title, sport: sport, note: note, on: day, to: &o) }
                }
            case .protectDay(let id, let title):
                if let day = day(id) {
                    changed = recordKind(.event, title: title, sport: nil, on: day, in: week, to: &o) || changed
                }
            case .removeSession(let id):
                if let day = day(id) {
                    changed = recordKind(.rest, title: "Rest", sport: nil, on: day, in: week, to: &o) || changed
                }
            case .shorten(let id, let minutes):
                if let day = day(id) {
                    var kept = details(of: day, in: week, overrides: o) ?? DayDetails(kind: day.kind)
                    kept.minutes = minutes
                    o.setDetails(kept, for: day.date, calendar: cal)
                }
            }
            Self.applyEdit(edit, to: &week)
        }
        if changed { o.hold(before, calendar: cal) }
    }

    /// The day sheet's focus pick: a lift day takes the focus, a rest day
    /// becomes a lift with it. No other day changes (user model 2.20).
    func setLiftFocus(_ focus: LiftFocus, on date: Date, memory: TrainingMemory, today: Date = Date()) {
        let cal = Calendar.current
        guard let plan, let day = plan.days.first(where: { cal.isDate($0.date, inSameDayAs: date) }) else { return }
        updateOverrides(memory: memory, today: today) { o in
            recordFocus(focus, on: day, in: plan, to: &o)
            o.hold(plan)
        }
    }

    /// Put saved workout `routineId` on `date` and rebuild: Today's schedule
    /// sheet and the template editor's save.
    func scheduleSavedWorkout(_ routineId: String, on date: Date, memory: TrainingMemory, today: Date = Date()) {
        updateOverrides(memory: memory, today: today) { o in
            _ = keepMovedLifts(off: date, to: &o)
            o.customRoutineByDate[Calendar.current.startOfDay(for: date)] = routineId
        }
    }

    /// A saved workout turns its day into a lift, which stops a lift that left
    /// that day by itself from moving there again on a rebuild, and the held
    /// week has its new day at rest. Pin it there first (user model 2.27).
    /// Returns the pins it wrote, and where what each lift holds came from.
    func keepMovedLifts(off date: Date, to o: inout WeekOverrides)
        -> (pins: [MovedLiftPin], origins: [MovedLiftOrigin]) {
        let cal = Calendar.current
        guard let plan, let day = plan.days.first(where: { cal.isDate($0.date, inSameDayAs: date) })
        else { return ([], []) }
        let before = o.dayOverrides
        let origins = pinMovedLifts(off: [day], in: plan, to: &o)
        let pins = o.dayOverrides.keys.filter { before[$0] != o.dayOverrides[$0] }.sorted()
            .compactMap { o.movedLiftPin(on: $0, calendar: cal) }
        return (pins, origins)
    }

    /// Take back the pins `keepMovedLifts` wrote, when Today's wheel returns
    /// to the planned stop on `restored`, and put back what they `replaced`
    /// (workout generator 4.32). A pin that changed since is the
    /// user's edit and stays (workout generator 4.30). An edit that still books
    /// its day stops the move from replaying, so the other pins stay too and
    /// `restored` rests, or a rebuild would set the lift there again. The same
    /// goes for an edit to another day that held the week with the pins in it:
    /// without them the held lift count is one too high (workout generator 4.33).
    ///
    /// A drag pins the day it puts the saved workout on as a lift, and a focus
    /// pins the day it is set on. When the stop under it is a rest or sport
    /// day, that pin gives way to the stop's kind, and the week is held without
    /// it or, when it was dealt with the pin in its target, dealt again
    /// (workout generator 4.34 and 4.39). The plan's deal loses its profile hash
    /// then, so an edit before the next rebuild cannot hold the week one lift
    /// short, and a one-day rebuild still reads the week's lift count from it.
    ///
    /// With the pins, the saved workout and session details now on each lift's
    /// day go back where they came from: the move replays only onto a day at
    /// rest. The pins stay when the saved workout's old day cannot take it back,
    /// because the user edited that day or it is about to rest (workout
    /// generator 4.37).
    func dropMovedLiftPins(of displaced: DisplacedPlan, restoring restored: Date,
                           in plan: inout WeekPlan, to o: inout WeekOverrides) {
        let cal = Calendar.current
        let pins = displaced.movedLiftPins ?? [], replaced = displaced.replacedPins ?? []
        let unchanged = pins.filter { o.movedLiftPin(on: $0.date, calendar: cal) == $0 }
        let held = displaced.heldWithPins == true
            && pins.contains { $0.kind.asKind == .lift && o.booksKind(on: $0.date, calendar: cal) }
        let rests = plan.days.first { cal.isDate($0.date, inSameDayAs: restored) }?.kind == .rest
        let pinnedLift = o.override(on: restored, calendar: cal)?.asKind == .lift
            && o.events(on: restored, calendar: cal).isEmpty
            && !o.unavailableDays.contains(Weekday.from(date: restored, calendar: cal))
        func takesBack(_ date: Date) -> Bool {
            cal.isDate(date, inSameDayAs: restored)
                ? !(rests && pinnedLift && displaced.dragPinOnTop != nil)
                : unchanged.contains { cal.isDate($0.date, inSameDayAs: date) }
        }
        let origins = displaced.movedLiftOrigins ?? []
        let stranded = origins.contains { origin in
            guard let from = origin.savedFrom, o.customRoutineId(for: origin.to, calendar: cal) != nil else { return false }
            return !takesBack(from)
        }
        if held || stranded
            || pins.contains(where: { !unchanged.contains($0) && o.booksKind(on: $0.date, calendar: cal) }) {
            // A week dealt after the pins counts them and `restored`'s lift in
            // its target. Resting that day leaves it one short.
            let short = plan.deal.map {
                displaced.heldWithPins != true && !displaced.pinsPostdate($0, calendar: cal)
                    && (pinnedLift || $0.kind(on: restored, calendar: cal) == .lift)
            } ?? false
            if rests, pinnedLift || !o.booksKind(on: restored, calendar: cal) {
                pinRest(restored, to: &o)
                if short { plan.deal?.inputsHash = "" }
            }
            if displaced.dragPinOnTop == false { plan.deal?.inputsHash = "" }
            o.hold(plan, calendar: cal)
            return
        }
        for pin in unchanged {
            o.dayOverrides = o.dayOverrides.filter { !cal.isDate($0.key, inSameDayAs: pin.date) }
            let earlier = replaced.first { cal.isDate($0.date, inSameDayAs: pin.date) }
            if let earlier { o.dayOverrides[cal.startOfDay(for: pin.date)] = earlier.kind }
            o.setKeptLiftIndex(earlier?.liftIndex, for: pin.date, movedReason: earlier?.movedReason, calendar: cal)
        }
        for origin in origins {
            // A rebuild gave the pinned day a new id. The move finds the lift,
            // and what the missed day holds for it, by the entry's id.
            if let moved = missedWorkouts.first(where: { entry in
                guard case .reshuffledTo(let to) = entry.resolution else { return false }
                return entry.auto?.undoneAt == nil && cal.isDate(to, inSameDayAs: origin.to)
            })?.auto?.movedDayId, let day = plan.days.firstIndex(where: { cal.isDate($0.date, inSameDayAs: origin.to) }) {
                plan.days[day].id = moved
            }
            if let from = origin.savedFrom, let saved = o.savedWorkout(on: origin.to, calendar: cal) {
                o.setSavedWorkout(nil, for: origin.to, calendar: cal)
                o.setSavedWorkout(saved, for: from, calendar: cal)
            }
            if let from = origin.detailsFrom, takesBack(from), let kept = o.details(on: origin.to, calendar: cal) {
                o.setDetails(nil, for: origin.to, calendar: cal)
                o.setDetails(kept, for: from, calendar: cal)
            }
        }
        // A lift pin no drag or focus wrote is the moved lift's own, on its
        // missed day. The move replays from it.
        if pinnedLift, let onTop = displaced.dragPinOnTop {
            pinRest(restored, to: &o)
            if displaced.kind == .sport {
                o.dayOverrides[cal.startOfDay(for: restored)] = .sport(sportSlug: displaced.sportSlug)
            }
            if !onTop { plan.deal?.inputsHash = "" }
            o.hold(plan, calendar: cal)
        }
    }

    private func recordFocus(_ focus: LiftFocus, on day: DayPlan, in plan: WeekPlan, to o: inout WeekOverrides) {
        let cal = Calendar.current
        let date = cal.startOfDay(for: day.date)
        let routineId = overrideDates(of: day, in: plan).compactMap { o.override(on: $0)?.routineId }.first
        // A lift pin already there is a moved lift's own, on its missed day.
        let hadPin = o.override(on: date, calendar: cal)?.asKind == .lift
        if day.kind == .lift {
            settle(day, editing: [], in: plan, to: &o)
        } else {
            _ = recordKind(.lift, title: "", sport: nil, on: day, in: plan, to: &o)
        }
        o.dayOverrides = o.dayOverrides.filter { !cal.isDate($0.key, inSameDayAs: date) }
        o.dayOverrides[date] = .lift(routineId: routineId, focus: focus)
        // After `settle`, which can bring the saved workout here.
        if !hadPin, o.customRoutineId(for: date, calendar: cal) != nil { o.displacedPlanByDate?[date]?.notePinOnTop() }
    }

    /// Ready `lift` for a pin on the day the plan shows it on. One that moved by
    /// itself has its saved workout and details on the missed day. They come
    /// to this one, and the days it left stay at rest, because the pin stops
    /// the move from replaying. `editing` are the days the user is booking.
    /// Returns the days the saved workout and the details came from.
    @discardableResult
    private func settle(_ lift: DayPlan, editing: [Date], in plan: WeekPlan,
                        to o: inout WeekOverrides) -> MovedLiftOrigin {
        let cal = Calendar.current
        let saved = savedDates(of: lift, in: plan, overrides: o)
        let savedWorkout = saved.first.flatMap { o.savedWorkout(on: $0, calendar: cal) }
        let keptDate = detailsDate(of: lift, in: plan, overrides: o)
        let kept = keptDate.flatMap { o.details(on: $0, calendar: cal) }
        restDaysLeft(by: [lift], dates: [lift.date] + editing, vacated: saved, in: plan, overrides: o)
            .forEach { pinRest($0, to: &o) }
        saved.forEach { o.setSavedWorkout(nil, for: $0, calendar: cal) }
        if let savedWorkout { o.setSavedWorkout(savedWorkout, for: lift.date, calendar: cal) }
        clearDetails(of: lift, in: plan, to: &o)
        o.setDetails(kept, for: lift.date, calendar: cal)
        func moved(_ date: Date?) -> Date? {
            date.flatMap { cal.isDate($0, inSameDayAs: lift.date) ? nil : $0 }
        }
        return MovedLiftOrigin(to: lift.date, savedFrom: moved(saved.first), detailsFrom: moved(keptDate))
    }

    /// Pin each lift that left one of the `edited` days by itself on its new
    /// day (user model 2.24). Booking the old day stops the move from
    /// replaying, and the held week has the new day at rest. Call before the
    /// edit clears what the old day holds.
    @discardableResult
    private func pinMovedLifts(off edited: [DayPlan], in plan: WeekPlan,
                               to o: inout WeekOverrides) -> [MovedLiftOrigin] {
        var origins: [MovedLiftOrigin] = []
        let cal = Calendar.current
        let dates = edited.map(\.date)
        func isEdited(_ date: Date) -> Bool { dates.contains { cal.isDate($0, inSameDayAs: date) } }
        for lift in plan.days where lift.kind == .lift && !isEdited(lift.date) {
            guard !o.booksKind(on: lift.date, calendar: cal),
                  daysLeft(by: lift, in: plan).contains(where: isEdited) else { continue }
            let pins = overrideDates(of: lift, in: plan).compactMap { o.override(on: $0, calendar: cal) }
            let routineId = pins.lazy.compactMap(\.routineId).first
            let focus = pins.lazy.compactMap(\.liftFocus).first
            let reason = movedReason(of: lift, in: plan)
            origins.append(settle(lift, editing: dates, in: plan, to: &o))
            o.dayOverrides[cal.startOfDay(for: lift.date)] = .lift(routineId: routineId, focus: focus)
            // A kept index is built before a routine pick is read.
            o.setKeptLiftIndex(routineId == nil ? keptIndex(of: lift, in: plan) : nil, for: lift.date,
                               movedReason: reason, calendar: cal)
        }
        return origins
    }

    /// Why the app moved `lift` onto its day, as the plan said it (user model
    /// 2.28): the attendance placement's note, or the autopilot's missed day.
    /// Read before `settle` and the edit change the plan's moves.
    private func movedReason(of lift: DayPlan, in plan: WeekPlan) -> String? {
        let cal = Calendar.current
        if let auto = autoMoves()[lift.id] { return auto.note }
        return (plan.attendanceMoves ?? []).last { cal.isDate($0.to, inSameDayAs: lift.date) }
            .map { Planner.attendanceMoveNote(from: $0.from, reason: $0.reason, calendar: cal) }
    }

    /// Days `lift` left by itself, which the plan shows at rest: the weak day
    /// attendance placement moved it from, and the days it was missed on.
    private func daysLeft(by lift: DayPlan, in plan: WeekPlan) -> [Date] {
        let cal = Calendar.current
        let stops = overrideDates(of: lift, in: plan)
        let weak = (plan.attendanceMoves ?? []).filter { move in
            stops.contains { cal.isDate($0, inSameDayAs: move.to) }
                && plan.days.contains { cal.isDate($0.date, inSameDayAs: move.from) && $0.kind == .rest }
        }.map(\.from)
        return stops.dropFirst() + weak
    }

    /// The lift index `day` keeps on a pinned day. A plan saved without lift
    /// indices (a test seed, or any day the planner did not stamp) falls back
    /// to the day's position among the week's lifts, which is how the planner
    /// assigns indices to an unmoved week.
    private func keptIndex(of day: DayPlan, in plan: WeekPlan) -> Int? {
        guard day.kind == .lift else { return nil }
        let lifts = plan.days.filter { $0.kind == .lift }.sorted { $0.date < $1.date }
        return day.liftIndex ?? lifts.firstIndex { Calendar.current.isDate($0.date, inSameDayAs: day.date) }
    }

    /// A drag's overrides, for a move the user accepted. An event moves with
    /// its day, and a day off gives way, because either would outrank the
    /// moved kind in the rebuild.
    private func recordMove(_ source: DayPlan, _ target: DayPlan, in plan: WeekPlan, to o: inout WeekOverrides) {
        let cal = Calendar.current
        for i in o.events.indices {
            if cal.isDate(o.events[i].date, inSameDayAs: source.date) {
                o.events[i].date = cal.startOfDay(for: target.date)
            } else if cal.isDate(o.events[i].date, inSameDayAs: target.date) {
                o.events[i].date = cal.startOfDay(for: source.date)
            }
        }
        for day in [source, target] { o.unavailableDays.remove(Weekday.from(date: day.date, calendar: cal)) }
        recordSwap(source, target, in: plan, bookingsMoved: true, to: &o)
        // The event is what books its day, so removing it later frees the day.
        for day in [source, target] where !o.events(on: day.date, calendar: cal).isEmpty {
            o.dayOverrides = o.dayOverrides.filter { !cal.isDate($0.key, inSameDayAs: day.date) }
        }
    }

    /// Book `kind` on `day`, replacing the event, day off or saved workout
    /// there. Returns false when the day already has the kind, which the held
    /// week keeps. An event is stored as a light race, which brings no taper.
    private func recordKind(_ kind: DayKind, title: String, sport: Sport?, on day: DayPlan,
                            in plan: WeekPlan, to o: inout WeekOverrides) -> Bool {
        let cal = Calendar.current
        let sameKind = kind == day.kind
        if sameKind, kind == .lift || kind == .rest || (kind == .sport && (sport == nil || sport == day.sport)) {
            return false
        }
        let date = cal.startOfDay(for: day.date)
        pinMovedLifts(off: [day], in: plan, to: &o)
        if !sameKind { clearDetails(of: day, in: plan, to: &o) }
        if day.kind == .lift {
            let saved = savedDates(of: day, in: plan, overrides: o)
            restDaysLeft(by: [day], dates: [date], vacated: saved, in: plan, overrides: o)
                .forEach { pinRest($0, to: &o) }
            saved.forEach { o.setSavedWorkout(nil, for: $0, calendar: cal) }
        }
        o.events.removeAll { cal.isDate($0.date, inSameDayAs: date) }
        o.dayOverrides = o.dayOverrides.filter { !cal.isDate($0.key, inSameDayAs: date) }
        o.setKeptLiftIndex(nil, for: date, calendar: cal)
        if kind != .rest { o.unavailableDays.remove(Weekday.from(date: date, calendar: cal)) }
        switch kind {
        case .rest:  o.dayOverrides[date] = .rest
        case .lift:  o.dayOverrides[date] = .lift()
        case .sport: o.dayOverrides[date] = .sport(sportSlug: sport?.slug)
        case .event: o.events.append(WeekEvent(date: date, title: title, kind: .race, sport: nil, intensity: .light))
        }
        return true
    }

    /// Keep the title and note of a sport session the user accepted on `day`
    /// (user model 2.18). An edit without a sport keeps the one the day had.
    private func recordSport(title: String, sport: Sport?, note: String?, on day: DayPlan, to o: inout WeekOverrides) {
        let stored = o.details(on: day.date)
        var details = DayDetails(kind: .sport)
        if day.kind == .sport {
            details.sportSlug = day.sport?.slug
            if stored?.fits(day) == true { details.minutes = stored?.minutes }
        }
        if let sport { details.sportSlug = sport.slug }
        details.title = title
        details.note = note
        o.setDetails(details, for: day.date)
    }

    /// Put the stored session details back on a freshly built week.
    func applyDetails(to plan: WeekPlan) -> WeekPlan {
        guard overrides.detailsByDate != nil else { return plan }
        var out = plan
        for i in out.days.indices {
            guard let kept = details(of: plan.days[i], in: plan, overrides: overrides) else { continue }
            out.days[i].durationMinutes = kept.minutes ?? out.days[i].durationMinutes
            if kept.kind == .sport {
                out.days[i].title = kept.title ?? out.days[i].title
                out.days[i].notes = kept.note
            }
        }
        return out
    }

    /// `diff` with a workout that fits on each lift whose minutes it changes.
    /// A day whose kind changes too gets its workout in `apply`.
    func fittingShortened(_ diff: PlanDiff) -> PlanDiff {
        guard let memory = memoryStore?.memory else { return diff }
        let before = Dictionary(uniqueKeysWithValues: diff.before.days.map { ($0.id, $0) })
        var after = diff.after
        var context: GeneratorContext?
        for i in after.days.indices {
            guard let prior = before[after.days[i].id], prior.kind == after.days[i].kind,
                  after.days[i].durationMinutes != prior.durationMinutes else { continue }
            let ctx = context ?? buildGeneratorContext(memory: memory, today: Date())
            context = ctx
            after.days[i] = fit(after.days[i], in: after, from: prior.durationMinutes, memory: memory, context: ctx)
        }
        return PlanDiff(before: diff.before, after: after, edits: diff.edits, reasoning: diff.reasoning)
    }

    /// `day` with its workout fitted to its minutes (user model 2.22). `from`
    /// is the length the workout it holds was built for. When the generator
    /// gives that workout again, the day is built at the new length. When it
    /// does not, something else shaped the session (an edit, a travel day, a
    /// support sport), so trailing rows give way and the rest stays. A saved
    /// workout or a picked routine is left alone.
    func fit(_ day: DayPlan, in plan: WeekPlan, from: Int?,
             memory: TrainingMemory, context: GeneratorContext) -> DayPlan {
        guard day.kind == .lift, day.routineId == nil, let workout = day.generatedWorkout,
              !workout.exercises.isEmpty,
              savedDates(of: day, in: plan, overrides: overrides).isEmpty else { return day }
        func rebuilt(_ minutes: Int?) -> GeneratedWorkout? {
            Planner.rebuildLift(day, in: plan, minutes: minutes, memory: memory,
                                tone: overrides.weekTone, deloadWeek: isArcDeloadWeek,
                                recentlyPicked: recentPicks?.recentlyPickedIds() ?? [], context: context,
                                base: chipStrategy(on: day.date))
        }
        func rows(_ w: GeneratedWorkout?) -> [String]? {
            w?.exercises.map { "\($0.exerciseId) \($0.sets) \($0.reps)" }
        }
        var out = day
        if !day.travel, rows(rebuilt(from)) == rows(workout) {
            guard let fitted = rebuilt(day.durationMinutes), !fitted.exercises.isEmpty else { return day }
            out.generatedWorkout = fitted
            out.title = fitted.title
        } else if let minutes = day.durationMinutes {
            out.generatedWorkout = AuthoredRoutine.trimmed(workout, toMinutes: minutes)
        }
        return out
    }

    /// The session details that apply to what `day` shows.
    private func details(of day: DayPlan, in plan: WeekPlan, overrides o: WeekOverrides) -> DayDetails? {
        detailsDate(of: day, in: plan, overrides: o).flatMap { o.details(on: $0) }
    }

    /// The date that holds those details.
    private func detailsDate(of day: DayPlan, in plan: WeekPlan, overrides o: WeekOverrides) -> Date? {
        detailDates(of: day, in: plan).first { o.details(on: $0)?.fits(day) == true }
    }

    private func clearDetails(of day: DayPlan, in plan: WeekPlan, to o: inout WeekOverrides) {
        for date in detailDates(of: day, in: plan) { o.setDetails(nil, for: date) }
    }

    private func detailDates(of day: DayPlan, in plan: WeekPlan) -> [Date] {
        day.kind == .lift ? overrideDates(of: day, in: plan) : [day.date]
    }

    /// Trade two days' kinds, sessions, saved workouts and session details. The caller holds
    /// the rest of the week (`WeekOverrides.hold`). `bookingsMoved` when the
    /// events went with their days.
    ///
    /// An event or a day off that stays behind outranks the kind its day gets
    /// in a trade. Dragging a saved workout off that day then moves only the
    /// saved workout (workout generator 4.39).
    func recordSwap(_ source: DayPlan, _ target: DayPlan, in plan: WeekPlan, bookingsMoved: Bool = false,
                    to o: inout WeekOverrides) {
        let cal = Calendar.current
        if !bookingsMoved, moveSavedOffABookedDay(source, target, in: plan, to: &o) { return }
        pinMovedLifts(off: [source, target], in: plan, to: &o)
        // A saved workout goes with its day (user model 2.15). It turns the
        // day it lands on into a lift, so it stays off events and days off.
        func takesSaved(_ day: DayPlan) -> Bool {
            day.kind == .lift
                || (o.events(on: day.date, calendar: cal).isEmpty
                    && !o.unavailableDays.contains(Weekday.from(date: day.date, calendar: cal)))
        }
        let savedToTarget = takesSaved(target) ? savedDates(of: source, in: plan, overrides: o) : []
        let savedToSource = takesSaved(source) ? savedDates(of: target, in: plan, overrides: o) : []
        let vacated = savedToTarget + savedToSource
        // So does the focus the user set (2.17). Read both before either pin
        // is written.
        let pinForSource = DayKindOverride.from(plan: target, focus: focus(of: target, in: plan, overrides: o))
        let pinForTarget = DayKindOverride.from(plan: source, focus: focus(of: source, in: plan, overrides: o))

        // And the coach's session details (2.18).
        let detailsForSource = details(of: target, in: plan, overrides: o)
        let detailsForTarget = details(of: source, in: plan, overrides: o)
        for day in [source, target] { clearDetails(of: day, in: plan, to: &o) }
        o.setDetails(detailsForSource, for: source.date, calendar: cal)
        o.setDetails(detailsForTarget, for: target.date, calendar: cal)

        restDaysLeft(by: [source, target], dates: [source.date, target.date], vacated: vacated,
                     in: plan, overrides: o).forEach { pinRest($0, to: &o) }
        o.dayOverrides[cal.startOfDay(for: source.date)] = pinForSource
        o.dayOverrides[cal.startOfDay(for: target.date)] = pinForTarget
        // Each side keeps the session it carried; a day that is no longer
        // a lift drops any index it held.
        o.setKeptLiftIndex(keptIndex(of: target, in: plan), for: source.date, calendar: cal)
        o.setKeptLiftIndex(keptIndex(of: source, in: plan), for: target.date, calendar: cal)
        // Both land on a day just pinned as a lift.
        func dragged(_ saved: WeekOverrides.SavedWorkout?) -> WeekOverrides.SavedWorkout? {
            var saved = saved
            saved?.displaced?.notePinOnTop()
            return saved
        }
        let forTarget = dragged(savedToTarget.first.flatMap { o.savedWorkout(on: $0, calendar: cal) })
        let forSource = dragged(savedToSource.first.flatMap { o.savedWorkout(on: $0, calendar: cal) })
        for date in vacated { o.setSavedWorkout(nil, for: date, calendar: cal) }
        if let forTarget { o.setSavedWorkout(forTarget, for: target.date, calendar: cal) }
        if let forSource { o.setSavedWorkout(forSource, for: source.date, calendar: cal) }
    }

    /// Trade only the saved workouts of `source` and `target` when one leaves a
    /// day an event or a day off books. Each day keeps its kind, focus, lift
    /// index, details and planned stop, as if the wheel had put the workout
    /// there. Returns false when no saved workout leaves a booked day.
    private func moveSavedOffABookedDay(_ source: DayPlan, _ target: DayPlan, in plan: WeekPlan,
                                        to o: inout WeekOverrides) -> Bool {
        let cal = Calendar.current
        func isBooked(_ day: DayPlan) -> Bool {
            !o.events(on: day.date, calendar: cal).isEmpty
                || o.unavailableDays.contains(Weekday.from(date: day.date, calendar: cal))
        }
        let pair = [source, target]
        guard pair.contains(where: { isBooked($0) && !savedDates(of: $0, in: plan, overrides: o).isEmpty }),
              pair.allSatisfy({ $0.kind == .lift || !isBooked($0) }) else { return false }
        // A lift that moved by itself has its saved workout on the missed day.
        for day in pair where overrideDates(of: day, in: plan).count > 1 {
            let pins = overrideDates(of: day, in: plan).compactMap { o.override(on: $0, calendar: cal) }
            let reason = movedReason(of: day, in: plan)
            settle(day, editing: pair.map(\.date), in: plan, to: &o)
            let routineId = pins.lazy.compactMap(\.routineId).first
            o.dayOverrides[cal.startOfDay(for: day.date)] = .lift(routineId: routineId,
                                                                  focus: pins.lazy.compactMap(\.liftFocus).first)
            o.setKeptLiftIndex(routineId == nil ? keptIndex(of: day, in: plan) : nil, for: day.date,
                               movedReason: reason, calendar: cal)
        }
        let saved = pair.map { o.savedWorkout(on: $0.date, calendar: cal) }
        for day in pair { o.setSavedWorkout(nil, for: day.date, calendar: cal) }
        for (day, there, coming) in [(source, saved[0], saved[1]), (target, saved[1], saved[0])] {
            guard var coming else { continue }
            if there == nil { displace(day, key: cal.startOfDay(for: day.date), to: &o) }
            coming.displaced = there == nil ? o.displacedPlanByDate?[cal.startOfDay(for: day.date)] : there?.displaced
            o.setSavedWorkout(coming, for: day.date, calendar: cal)
        }
        return true
    }

    private func pinRest(_ date: Date, to o: inout WeekOverrides) {
        o.dayOverrides[Calendar.current.startOfDay(for: date)] = .rest
        o.setKeptLiftIndex(nil, for: date)
    }

    /// Dates holding the saved workout `day` shows.
    private func savedDates(of day: DayPlan, in plan: WeekPlan, overrides o: WeekOverrides) -> [Date] {
        overrideDates(of: day, in: plan).filter { o.customRoutineId(for: $0) != nil }
    }

    /// The focus the user set for the lift `day` shows.
    private func focus(of day: DayPlan, in plan: WeekPlan, overrides o: WeekOverrides) -> LiftFocus? {
        overrideDates(of: day, in: plan).lazy.compactMap { o.override(on: $0)?.liftFocus }.first
    }

    /// Dates whose overrides apply to the lift `day` shows. One that moved by
    /// itself still has them on the missed day, which the plan shows at rest.
    private func overrideDates(of day: DayPlan, in plan: WeekPlan) -> [Date] {
        let cal = Calendar.current
        guard day.kind == .lift else { return [] }
        let missed = missedWorkouts.filter { entry in
            guard let auto = entry.auto, auto.movedDayId == day.id, auto.undoneAt == nil,
                  case .reshuffledTo = entry.resolution else { return false }
            return plan.days.contains { cal.isDate($0.date, inSameDayAs: entry.date) && $0.kind == .rest }
        }.map(\.date)
        return [day.date] + missed
    }

    /// Days the lifts among `edited` already left, which a rebuild would set a
    /// lift on again once `dates` are booked: the weak day attendance placement
    /// moved one from (user model 2.11) and the missed day one moved from by
    /// itself (2.12). `vacated` are the dates whose saved workout the edit takes.
    private func restDaysLeft(by edited: [DayPlan], dates: [Date], vacated: [Date],
                              in plan: WeekPlan, overrides o: WeekOverrides) -> [Date] {
        let cal = Calendar.current
        let lifts = edited.filter { $0.kind == .lift }
        func isEdited(_ date: Date) -> Bool { dates.contains { cal.isDate($0, inSameDayAs: date) } }
        func rests(_ date: Date) -> Bool {
            plan.days.first { cal.isDate($0.date, inSameDayAs: date) }?.kind == .rest
        }
        // A lift moved twice keeps one id, so both missed days match. A lift
        // the user pinned on the missed day is the one that moved, so its pin
        // gives way to rest.
        let missedDays = missedWorkouts.filter { entry in
            guard let auto = entry.auto, let movedDayId = auto.movedDayId, auto.undoneAt == nil,
                  case .reshuffledTo = entry.resolution,
                  lifts.contains(where: { $0.id == movedDayId }),
                  !isEdited(entry.date), rests(entry.date) else { return false }
            var others = o
            if others.override(on: entry.date, calendar: cal)?.asKind == .lift {
                others.dayOverrides = others.dayOverrides.filter { !cal.isDate($0.key, inSameDayAs: entry.date) }
            }
            if vacated.contains(where: { cal.isDate($0, inSameDayAs: entry.date) }) {
                others.setSavedWorkout(nil, for: entry.date, calendar: cal)
            }
            return !others.hasAnythingFor(date: entry.date, calendar: cal)
        }.map(\.date)
        let weakDays = (plan.attendanceMoves ?? []).filter { move in
            (lifts.map(\.date) + missedDays).contains { cal.isDate($0, inSameDayAs: move.to) }
                && !isEdited(move.from) && rests(move.from)
                && !o.hasAnythingFor(date: move.from, calendar: cal)
        }.map(\.from)
        return weakDays + missedDays
    }
}
