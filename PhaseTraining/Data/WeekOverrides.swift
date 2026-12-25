// WeekOverrides.swift — per-week user inputs that shape the planner.
//
// Phase 11 moved availability + sport-day intent off TrainingMemory (which
// is long-term truth) and onto a per-week struct. The user sets these from
// the Week tab; a new week starts with a fresh empty WeekOverrides.
//
// Three pieces:
//   - unavailableDays: weekdays the user is OUT this week → forced rest
//   - events: WeekEvent[] anchored to specific dates → sport sessions, races,
//     anything that should pre-empt the planner's default kind for that day
//   - dayOverrides: per-date forced kind (rest / mobility / lift / sport).
//     Survives regeneration. Used by the Move-workout-to-another-day swap
//     and any future force-kind edits.
//
// PlanStore persists the active WeekOverrides under `pt_week_overrides`. When
// `weekStart` no longer matches the current week's Monday-anchor, PlanStore
// returns a fresh empty WeekOverrides instead.

import Foundation

// MARK: - WeekEvent

enum WeekEventKind: String, Codable, CaseIterable {
    /// Recurring sport practice that you want planned this week (e.g.
    /// "climbing Monday & Wednesday"). Renders as a `.sport` DayPlan.
    case sportSession = "sport_session"
    /// A competition / race / performance day. Renders as a `.event` DayPlan.
    /// Hard-intensity races trigger pre-event taper.
    case race
    /// PR 5 (weekly-coach roadmap) — travel / away-from-gym days. Planner
    /// renders a bodyweight-only `.lift` DayPlan so the user still has a
    /// workout to follow without needing equipment.
    case outOfTown = "out_of_town"

    var label: String {
        switch self {
        case .sportSession: return "Sport session"
        case .race:         return "Race / event"
        case .outOfTown:    return "Travel"
        }
    }
}

enum EventIntensity: String, Codable, CaseIterable {
    case light, moderate, hard
    var label: String {
        switch self {
        case .light:    return "Light"
        case .moderate: return "Moderate"
        case .hard:     return "Hard"
        }
    }
}

struct WeekEvent: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    /// Start-of-day for the event date (planner normalizes).
    var date: Date
    var title: String
    var kind: WeekEventKind
    var sport: Sport?
    var intensity: EventIntensity = .moderate
}

// MARK: - LiftFocus
//
// PR 5 (weekly-coach roadmap) — user-facing focus vocabulary for a lift day.
// The painted strip in PR 6 lets the user tap "Push" / "Pull" / "Legs" /
// "Upper" / "Lower" / "Full body" for any planned lift day; that selection
// becomes a `LiftFocus` on the corresponding `DayKindOverride.lift`.
//
// We expose a separate enum from `WorkoutFocus` (the generator's internal
// shape vocabulary) so the user's intent stays user-facing — `WorkoutFocus`
// has `fullBodyA` / `fullBodyB` split for variety rotation, which is an
// internal concern. `LiftFocus.fullBody` maps to one of those at generation
// time.

enum LiftFocus: String, Codable, Hashable, CaseIterable {
    case push, pull, legs, upper, lower, fullBody = "full_body"

    /// Display label for the painted strip chip.
    var label: String {
        switch self {
        case .push:     return "Push"
        case .pull:     return "Pull"
        case .legs:     return "Legs"
        case .upper:    return "Upper"
        case .lower:    return "Lower"
        case .fullBody: return "Full body"
        }
    }

    /// Map to the generator's internal `WorkoutFocus`. `.fullBody` resolves
    /// to `.fullBodyA` by default — variety-rotation across multiple
    /// full-body days within a week is a planner concern, not a UI one.
    var asWorkoutFocus: WorkoutFocus {
        switch self {
        case .push:     return .push
        case .pull:     return .pull
        case .legs:     return .legs
        case .upper:    return .upper
        case .lower:    return .lower
        case .fullBody: return .fullBodyA
        }
    }
}

// MARK: - WeekTone
//
// PR 5 — the week-level intent dial. User picks once per week from the
// painted strip: "typical" (default, no adjustment), "recovery" (-15%
// volume, deload bias), "build" (+10% volume, push bias), "busy" (trim
// sessions aggressively to respect the time budget).

enum WeekTone: String, Codable, Hashable, CaseIterable {
    case typical, recovery, build, busy

    /// Display label for the painted strip context chip.
    var label: String {
        switch self {
        case .typical:  return "Typical"
        case .recovery: return "Recovery"
        case .build:    return "Build"
        case .busy:     return "Busy"
        }
    }

    /// Map to the generator's intensity dial. `.typical` is identity
    /// (`.normal`); `.recovery` deloads; `.build` pushes; `.busy` stays
    /// at `.normal` (the time-budget effect is handled by trimming
    /// `durationMinutes`, not by changing per-set intensity).
    var asIntensityBias: GeneratorStrategy.IntensityBias {
        switch self {
        case .typical, .busy: return .normal
        case .recovery:       return .deload
        case .build:          return .push
        }
    }

    /// Multiplier applied to the session's minute budget. `.busy` is the
    /// only tone that compresses time; other tones keep the user's declared
    /// session length intact and let `intensityBias` do the work.
    var durationMultiplier: Double {
        switch self {
        case .busy: return 0.7
        default:    return 1.0
        }
    }
}

// MARK: - ArcDeloadChoice

/// What the lifter's week does with the arc deload (PlanArc).
/// Raw-string cases: never remove one without a migration.
enum ArcDeloadChoice: String, Codable, Hashable {
    case applied   // the arc fired for this week and the week is lighter
    case declined  // the lifter tapped "Train normally"
    /// The arc fired and the opted-in lifter's main-lift days serve the test
    /// routines; the rest of the week is the deload.
    case testWeek
}

// MARK: - DayKindOverride
//
// User-forced kind for a specific date. Survives plan regeneration. The
// "Move workout to another day" swap writes two of these in one shot.
//
// .lift carries an optional routineId so a moved lift keeps its picked
// routine (otherwise the planner would re-pick deterministically and might
// land on a different one).
//
// PR 5 added the optional `focus` associated value. Existing persisted
// payloads decode cleanly: Swift's synthesized enum codec uses
// `decodeIfPresent` for Optional associated values, so old JSON without
// the `focus` key resolves to `focus = nil`.

enum DayKindOverride: Codable, Hashable {
    case rest
    case lift(routineId: Int? = nil, focus: LiftFocus? = nil)
    case sport(sportSlug: String? = nil)

    var asKind: DayKind {
        switch self {
        case .rest:  return .rest
        case .lift:  return .lift
        case .sport: return .sport
        }
    }

    var routineId: Int? {
        switch self {
        case .lift(let id, _): return id
        case .rest, .sport:    return nil
        }
    }

    var sportSlug: String? {
        if case .sport(let slug) = self { return slug }
        return nil
    }

    /// PR 5 — user-selected focus for a lift day, if any. nil = let the
    /// planner pick from auto-rotation.
    var liftFocus: LiftFocus? {
        if case .lift(_, let focus) = self { return focus }
        return nil
    }

    /// Map a currently-rendered DayPlan back into the override that would
    /// reproduce it. Used by the Move / drag-and-drop swap so a moved lift
    /// keeps its picked routine id, a moved sport keeps its sport, etc.
    /// Event days fall back to rest because events are date-anchored and
    /// shouldn't be swapped.
    /// `focus` is the user's pick for a lift day, which the plan does not hold.
    static func from(plan: DayPlan, focus: LiftFocus? = nil) -> DayKindOverride {
        switch plan.kind {
        case .rest:  return .rest
        case .lift:  return .lift(routineId: plan.routineId, focus: focus)
        case .sport: return .sport(sportSlug: plan.sport?.slug)
        case .event: return .rest
        }
    }
}

// MARK: - Prescription refresh

/// Per-date "refresh prescriptions" pick for a custom-routine override day.
/// Stored as INTENT — applyCustomRoutineOverrides re-derives the refreshed
/// workout deterministically on every generate(), so the refresh survives
/// plan regeneration the same way customRoutineByDate itself does.
/// Raw-string cases per repo Codable hygiene: never remove a case without
/// migration (a decode throw resets the whole week's overrides).
enum PrescriptionRefreshMode: String, Codable, Hashable {
    case fullRefresh = "full"          // new sets, reps & weights
    case weightsOnly = "weights_only"  // recompute target notes only
}

// MARK: - Displaced plan

/// The slice of a DayPlan a custom-routine override replaces. Enough to put
/// the day back exactly as the planner left it.
struct DisplacedPlan: Codable, Hashable {
    var kind: DayKind
    var title: String
    var workout: GeneratedWorkout?
    var reason: String?
    var routineId: Int?
    /// The sport of a sport day, which a rebuild drops from a day pinned as a
    /// lift (workout generator 4.39).
    var sportSlug: String?
    /// The pins written for a lift that left this day by itself, when the day
    /// was displaced (user model 2.27). Restoring the day drops them, unless
    /// the user edited one of their days since (workout generator 4.30).
    var movedLiftPins: [MovedLiftPin]?
    /// What the days in `movedLiftPins` held before, such as a focus on a day
    /// the lift has since left. Restoring the day puts them back (workout
    /// generator 4.32).
    var replacedPins: [MovedLiftPin]?
    /// Where the saved workout and the session details of each lift in
    /// `movedLiftPins` were before. Restoring the day moves them back (workout
    /// generator 4.37).
    var movedLiftOrigins: [MovedLiftOrigin]?
    /// True while the held week counts `movedLiftPins` on top of its planned
    /// lifts: an edit held a deal made before them. Restoring the day keeps
    /// them then. A week dealt anew has them in its target, so
    /// `PlanStore.generate` clears this (workout generator 4.33).
    var heldWithPins: Bool?
    /// Set when a drag or a focus pinned the saved workout's day as a lift
    /// while this stop is a rest or sport day. True while the held week counts
    /// that pin on top of its planned lifts; false once `PlanStore.generate`
    /// dealt the week anew with the pin in its target. Restoring the day pins
    /// it as the stop's kind (workout generator 4.34 and 4.39).
    var dragPinOnTop: Bool?

    /// Note a lift pin written over this stop, unless one is noted already.
    mutating func notePinOnTop() {
        if kind == .rest || kind == .sport, dragPinOnTop == nil { dragPinOnTop = true }
    }

    /// Whether `deal` was made before `movedLiftPins`, so its lift target does
    /// not count them. A deal made after them has no kind for a pinned day, and
    /// neither has the rebuild of a held one: `heldWithPins` tells that apart.
    func pinsPostdate(_ deal: WeekDeal, calendar: Calendar) -> Bool {
        (movedLiftPins ?? []).contains {
            $0.kind.asKind == .lift && deal.kind(on: $0.date, calendar: calendar) != nil
        }
    }
}

extension DisplacedPlan {
    /// The stop `day` is before a saved workout goes on it.
    init(of day: DayPlan) {
        kind = day.kind
        title = day.title
        workout = day.generatedWorkout
        reason = day.generatedReason
        routineId = day.routineId
        sportSlug = day.kind == .sport ? day.sport?.slug : nil
    }
}

/// The pin another date held when a day was displaced: the one displacing
/// wrote there, or the one it replaced.
struct MovedLiftPin: Codable, Hashable {
    var date: Date
    var kind: DayKindOverride
    var liftIndex: Int?
    var movedReason: String?
    /// The saved workout the day held, so one put on or taken off since reads
    /// as the user's edit (workout generator 4.37).
    var savedWorkoutId: String?
}

/// What pinning a lift that moved by itself brought to its new day `to`: the
/// dates its saved workout and its session details came from. nil when it had
/// none, or `to` held them already.
struct MovedLiftOrigin: Codable, Hashable {
    var to: Date
    var savedFrom: Date?
    var detailsFrom: Date?
}

// MARK: - Day details

/// What an accepted coach edit set on a day besides its kind (user model 2.18).
struct DayDetails: Codable, Hashable {
    /// The kind and sport the details were written for. Any other day on the
    /// date does not show them.
    var kind: DayKind
    var sportSlug: String?
    var minutes: Int?
    /// Sport days only: the session's name and its read-and-log prescription.
    var title: String?
    var note: String?

    func fits(_ day: DayPlan) -> Bool {
        kind == day.kind && (sportSlug == nil || sportSlug == day.sport?.slug)
    }
}

// MARK: - WeekOverrides

struct WeekOverrides: Codable {
    /// Start-of-day Monday of the week this overrides applies to. PlanStore
    /// treats a stale weekStart as "no overrides" — Monday morning starts fresh.
    var weekStart: Date
    var unavailableDays: Set<Weekday> = []
    var events: [WeekEvent] = []
    var dayOverrides: [Date: DayKindOverride] = [:]
    /// Build 105: per-date CustomRoutine override. Date (startOfDay) →
    /// CustomRoutine.id. PlanStore applies these after Planner.generate()
    /// so the user's "use my saved leg workout for Thursday" pick survives
    /// regens + propagates to Today on the day-of.
    var customRoutineByDate: [Date: String] = [:]
    /// PR 5 (weekly-coach roadmap) — week-level intent dial. nil = typical
    /// (no adjustment). Optional + decoded with decodeIfPresent so existing
    /// persisted payloads decode unchanged.
    var weekTone: WeekTone?
    /// Per-date prescription refresh on a custom-routine override day.
    /// Date (startOfDay) → mode. MUST stay Optional (weekTone pattern):
    /// synthesized Codable throws keyNotFound for a non-optional field
    /// missing from an old payload, nuking the whole week's overrides via
    /// the try? decode in PlanStore.
    var prescriptionRefreshByDate: [Date: PrescriptionRefreshMode]?
    /// Build 122 — what a custom-routine override displaced, so scrolling the
    /// Today wheel back to the planned stop restores exactly what the plan
    /// had. Without it "back" re-derives the day, which is not the same
    /// workout and reads as the app rerolling your session for no reason.
    /// MUST stay Optional (weekTone / prescriptionRefresh pattern): a
    /// non-optional field missing from an old payload throws keyNotFound and
    /// nukes the whole week's overrides via the try? decode in PlanStore.
    var displacedPlanByDate: [Date: DisplacedPlan]?
    /// The lift index a moved workout keeps on its new day (Week-tab drag or
    /// "Move workout to…"). Date (startOfDay) → DayPlan.liftIndex. Stored as
    /// intent so the moved session survives every later generate(); the
    /// Planner hands the remaining indices to the other lift days.
    /// MUST stay Optional (weekTone pattern), see displacedPlanByDate.
    var keptLiftIndexByDate: [Date: Int]?
    /// The reason a kept lift shows on its day when the app moved it there
    /// (attendance placement or the missed-lift autopilot) and a pin keeps it
    /// (user model 2.28). Written and cleared with `keptLiftIndexByDate`; a
    /// kept lift with no entry is one the user moved.
    /// MUST stay Optional (weekTone pattern), see displacedPlanByDate.
    var movedReasonByDate: [Date: String]?
    /// What this week does with the arc deload. nil = the arc has not fired
    /// for this week. Week-level, so `clearDate(_:)` leaves it alone, and the
    /// week rollover replaces the whole struct, which is the reset it needs.
    /// MUST stay Optional (weekTone pattern), see displacedPlanByDate.
    var arcDeload: ArcDeloadChoice?
    /// The week's day kinds when the user last dragged a day (user model
    /// 2.14). The Planner deals them again instead of a new week, and ignores
    /// them when the profile changed or a day has no kind here.
    /// MUST stay Optional (weekTone pattern), see displacedPlanByDate.
    var heldDeal: WeekDeal?
    /// Minutes, sport titles and notes from accepted coach edits. Date
    /// (startOfDay) → DayDetails. PlanStore.generate applies them last.
    /// MUST stay Optional (weekTone pattern), see displacedPlanByDate.
    var detailsByDate: [Date: DayDetails]?

    init(weekStart: Date) {
        self.weekStart = weekStart
    }
}

// MARK: - Convenience

extension WeekOverrides {
    /// True if the unavailableDays / events / dayOverrides / customRoutineByDate
    /// reference anything for `date`.
    func hasAnythingFor(date: Date, calendar: Calendar = .current) -> Bool {
        if unavailableDays.contains(Weekday.from(date: date, calendar: calendar)) {
            return true
        }
        if events.contains(where: { calendar.isDate($0.date, inSameDayAs: date) }) {
            return true
        }
        if dayOverrides.keys.contains(where: { calendar.isDate($0, inSameDayAs: date) }) {
            return true
        }
        return customRoutineByDate.keys.contains(where: { calendar.isDate($0, inSameDayAs: date) })
    }

    /// Whether an event, a day off or a day override decides `date`'s kind,
    /// so the planner's deal does not.
    func booksKind(on date: Date, calendar: Calendar = .current) -> Bool {
        unavailableDays.contains(Weekday.from(date: date, calendar: calendar))
            || !events(on: date, calendar: calendar).isEmpty
            || override(on: date, calendar: calendar) != nil
    }

    /// Lift days a week with these overrides holds when the other days keep
    /// `deal`'s kinds. Reads a day in the planner's order: event, day off,
    /// override, deal.
    func liftCount(with deal: WeekDeal, on dates: [Date], calendar: Calendar = .current) -> Int {
        dates.filter { isLift($0, with: deal, calendar: calendar) }.count
    }

    private func isLift(_ date: Date, with deal: WeekDeal, calendar: Calendar) -> Bool {
        if let event = events(on: date, calendar: calendar).first { return event.kind == .outOfTown }
        if unavailableDays.contains(Weekday.from(date: date, calendar: calendar)) { return false }
        if let override = override(on: date, calendar: calendar) { return override.asKind == .lift }
        return !deal.gaveUp(date, calendar: calendar) && deal.kind(on: date, calendar: calendar) == .lift
    }

    /// Keep `plan`'s kinds on every day these overrides do not book (user
    /// model 2.14). Call after booking the edited days.
    mutating func hold(_ plan: WeekPlan, calendar: Calendar = .current) {
        heldDeal = plan.deal.map { deal in
            var held = deal
            held.liftCount = liftCount(with: deal, on: plan.days.map(\.date), calendar: calendar)
            held.booked = plan.days.map(\.date).filter {
                booksKind(on: $0, calendar: calendar)
                    && (deal.kind(on: $0, calendar: calendar) != nil || deal.gaveUp($0, calendar: calendar))
            }.map { WeekDeal.Day(date: $0, kind: isLift($0, with: deal, calendar: calendar) ? .lift : .rest) }
            return held
        }
        guard let deal = plan.deal else { return }
        displacedPlanByDate = displacedPlanByDate?.mapValues { stash in
            var stash = stash
            if stash.pinsPostdate(deal, calendar: calendar) { stash.heldWithPins = true }
            return stash
        }
    }

    /// CustomRoutine.id selected for `date`, if any.
    func customRoutineId(for date: Date, calendar: Calendar = .current) -> String? {
        for (k, v) in customRoutineByDate where calendar.isDate(k, inSameDayAs: date) {
            return v
        }
        return nil
    }

    /// Prescription-refresh mode selected for `date`, if any.
    func prescriptionRefreshMode(for date: Date, calendar: Calendar = .current) -> PrescriptionRefreshMode? {
        for (k, v) in prescriptionRefreshByDate ?? [:] where calendar.isDate(k, inSameDayAs: date) {
            return v
        }
        return nil
    }

    /// Set (or clear, with nil) the prescription-refresh mode for `date`.
    /// Same-day keys are removed first so time-of-day never duplicates.
    mutating func setPrescriptionRefresh(_ mode: PrescriptionRefreshMode?,
                                         for date: Date,
                                         calendar: Calendar = .current) {
        var map = prescriptionRefreshByDate ?? [:]
        for k in map.keys where calendar.isDate(k, inSameDayAs: date) {
            map.removeValue(forKey: k)
        }
        if let mode {
            map[calendar.startOfDay(for: date)] = mode
        }
        prescriptionRefreshByDate = map.isEmpty ? nil : map
    }

    /// Lift index a moved workout keeps on `date`, if any.
    func keptLiftIndex(on date: Date, calendar: Calendar = .current) -> Int? {
        for (k, v) in keptLiftIndexByDate ?? [:] where calendar.isDate(k, inSameDayAs: date) {
            return v
        }
        return nil
    }

    /// The reason the app gave for moving the kept lift on `date`, if it did.
    func movedReason(on date: Date, calendar: Calendar = .current) -> String? {
        for (k, v) in movedReasonByDate ?? [:] where calendar.isDate(k, inSameDayAs: date) {
            return v
        }
        return nil
    }

    /// Set (or clear, with nil) the kept lift index for `date`, with the
    /// reason when the app made the move. Any other write drops the reason,
    /// so a later drag or booking reads as the user's.
    /// Same-day keys are removed first so time-of-day never duplicates.
    mutating func setKeptLiftIndex(_ index: Int?, for date: Date, movedReason: String? = nil,
                                   calendar: Calendar = .current) {
        var map = keptLiftIndexByDate ?? [:]
        var reasons = movedReasonByDate ?? [:]
        for k in map.keys where calendar.isDate(k, inSameDayAs: date) {
            map.removeValue(forKey: k)
        }
        for k in reasons.keys where calendar.isDate(k, inSameDayAs: date) {
            reasons.removeValue(forKey: k)
        }
        if let index {
            map[calendar.startOfDay(for: date)] = index
            if let movedReason { reasons[calendar.startOfDay(for: date)] = movedReason }
        }
        keptLiftIndexByDate = map.isEmpty ? nil : map
        movedReasonByDate = reasons.isEmpty ? nil : reasons
    }

    /// Session details stored for `date`, if any.
    func details(on date: Date, calendar: Calendar = .current) -> DayDetails? {
        detailsByDate?.first { calendar.isDate($0.key, inSameDayAs: date) }?.value
    }

    /// Set (or clear, with nil) the session details for `date`.
    /// Same-day keys are removed first so time-of-day never duplicates.
    mutating func setDetails(_ details: DayDetails?, for date: Date, calendar: Calendar = .current) {
        var map = (detailsByDate ?? [:]).filter { !calendar.isDate($0.key, inSameDayAs: date) }
        map[calendar.startOfDay(for: date)] = details
        detailsByDate = map.isEmpty ? nil : map
    }

    /// Everything a saved workout on one date stores. Not persisted itself: a
    /// drag reads it from one day and writes it to another.
    struct SavedWorkout {
        var routineId: String
        var refresh: PrescriptionRefreshMode?
        var displaced: DisplacedPlan?
    }

    /// The saved workout on `date`, if any.
    func savedWorkout(on date: Date, calendar: Calendar = .current) -> SavedWorkout? {
        guard let routineId = customRoutineId(for: date, calendar: calendar) else { return nil }
        return SavedWorkout(
            routineId: routineId,
            refresh: prescriptionRefreshMode(for: date, calendar: calendar),
            displaced: displacedPlanByDate?.first { calendar.isDate($0.key, inSameDayAs: date) }?.value)
    }

    /// Set (or clear, with nil) the saved workout on `date`.
    /// Same-day keys are removed first so time-of-day never duplicates.
    mutating func setSavedWorkout(_ saved: SavedWorkout?, for date: Date, calendar: Calendar = .current) {
        customRoutineByDate = customRoutineByDate.filter { !calendar.isDate($0.key, inSameDayAs: date) }
        setPrescriptionRefresh(saved?.refresh, for: date, calendar: calendar)
        var stash = (displacedPlanByDate ?? [:]).filter { !calendar.isDate($0.key, inSameDayAs: date) }
        if let saved {
            let key = calendar.startOfDay(for: date)
            customRoutineByDate[key] = saved.routineId
            stash[key] = saved.displaced
        }
        displacedPlanByDate = stash.isEmpty ? nil : stash
    }

    /// All events landing on `date`. Usually 0 or 1; planner defends against >1
    /// by taking the first.
    func events(on date: Date, calendar: Calendar = .current) -> [WeekEvent] {
        events.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    /// Day-kind override that lands on `date`, if any.
    func override(on date: Date, calendar: Calendar = .current) -> DayKindOverride? {
        for (k, v) in dayOverrides where calendar.isDate(k, inSameDayAs: date) {
            return v
        }
        return nil
    }

    /// The pin `date` holds now, to compare with one written earlier.
    func movedLiftPin(on date: Date, calendar: Calendar = .current) -> MovedLiftPin? {
        override(on: date, calendar: calendar).map {
            MovedLiftPin(date: date, kind: $0, liftIndex: keptLiftIndex(on: date, calendar: calendar),
                         movedReason: movedReason(on: date, calendar: calendar),
                         savedWorkoutId: customRoutineId(for: date, calendar: calendar))
        }
    }

    /// Mutate to clear every per-date trace for `date`.
    /// unavailableDays is keyed by weekday so we don't touch it here — the
    /// caller decides whether to also clear that.
    mutating func clearDate(_ date: Date, calendar: Calendar = .current) {
        events.removeAll { calendar.isDate($0.date, inSameDayAs: date) }
        let stale = dayOverrides.keys.filter { calendar.isDate($0, inSameDayAs: date) }
        for k in stale { dayOverrides.removeValue(forKey: k) }
        let staleCustom = customRoutineByDate.keys.filter { calendar.isDate($0, inSameDayAs: date) }
        for k in staleCustom { customRoutineByDate.removeValue(forKey: k) }
        // A prescription refresh is meaningless without its custom override —
        // it clears with the day.
        setPrescriptionRefresh(nil, for: date, calendar: calendar)
        setKeptLiftIndex(nil, for: date, calendar: calendar)
        setDetails(nil, for: date, calendar: calendar)
    }
}

// MARK: - Week anchoring

/// The app's single `yyyy-MM-dd` day-key formatter.
///
/// Six separate copies existed (WeekScreen, CheckInEventsScreen, CoachTools,
/// CoachDrawer, CoachConversationStore, MiniWorkoutDiffCard) and NONE of them
/// pinned a locale. `yyyy` is the *calendar-relative* year, so on a device set
/// to a Japanese, Buddhist or ROC calendar `df.date(from: "2026-08-25")`
/// resolves to a different era-year: the coach's plan-edit matching found no
/// day and every proposal degraded to "Couldn't match the proposed ops to your
/// current plan", and the conversation store's day bucket keyed wrong so the
/// midnight rollover misfired.
///
/// `en_US_POSIX` + an explicit Gregorian calendar makes the format mean what
/// the string says regardless of device settings. Machine-readable day keys
/// must never use a user-locale formatter.
enum DayKeyFormatter {
    static let iso: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f
    }()

    static func string(from date: Date) -> String { iso.string(from: date) }
    static func date(from key: String) -> Date? { iso.date(from: key) }
}

extension Date {
    /// Monday of the ISO week containing this date, at start-of-day. Stable
    /// across timezones using the current Calendar's firstWeekday convention.
    func startOfTrainingWeek(calendar: Calendar = .current) -> Date {
        var cal = calendar
        cal.firstWeekday = 2   // Monday — matches Weekday.monday convention
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: self)
        return cal.date(from: comps) ?? cal.startOfDay(for: self)
    }
}
