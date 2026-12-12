// AdherenceModel.swift — which planned days this person keeps
// (PLAN-user-model.md part 5, backlog 2026-12 user model 1.7).
//
// Attendance rates from the same history `SessionLikelihoodEngine` reads:
// DayOutcome (planned days that happened) and the missed log (planned days
// that did not), cut by weekday, planned length and day kind, and by week of
// the training block.
//
//   1. One sample per planned lift or sport day in the last 90 days, before
//      today. A day with an outcome counts as happened even if the missed log
//      also has it, exactly as the engine counts.
//   2. Planned length comes from that week's plan snapshot first (the day's
//      length override, then the generated workout's estimate), then the
//      outcome's planned and target minutes, then the default session length.
//   3. Pooled rate with the engine's Beta(8, 1.5) prior; every other rate is
//      shrunk toward the pooled rate by the engine's 12 pseudo-days, so an
//      empty cell reads exactly the pooled rate.
//   4. Week of block is PlanArc's build-week streak before the sample's week,
//      plus one, capped at 4 (the week PlanArc would deload).
//   5. A weekday x length x kind slot is weak with 6+ samples and a shrunk
//      rate 15+ points under the pooled rate (the gate in PLAN-user-model.md).
//   6. A planned day on an `.outOfTown` event is no sample at all, kept or
//      missed, and that includes the pooled rate: every rate here describes
//      home days, so a trip cannot open a weak slot. The engine prices travel
//      on its own factor (backlog 1.16). Trips come from the `travel` events
//      and from snapshot days the planner marked `travel`, since the app keeps
//      only the current week's overrides (backlog 1.17).
//   7. A day a user correction covers (`isExcluded`, backlog 4.4) drops out
//      the same way: neither happened nor missed.
// Every weak slot carries one plain-language reason.
//
// Pure and deterministic: every input, `now` and the calendar are passed in.
// `lengths` is the same cut by planned-length bucket, for the belief page.
// Read by the placement pass (2.1) and the belief page (4.2), which build it
// where they need it. Nothing persists it.

import Foundation

struct AdherenceModel: Equatable {

    enum LengthBucket: Int, CaseIterable, Hashable {
        case short, medium, long

        /// The word a reason uses for the bucket.
        var label: String {
            switch self {
            case .short:  return "Short"
            case .medium: return "Mid-length"
            case .long:   return "Long"
            }
        }
    }

    struct Slot: Hashable {
        var weekday: Weekday
        var length: LengthBucket
        var kind: DayKind
    }

    struct Rate: Equatable {
        var happened: Int
        var missed: Int
        var rate: Double
        var samples: Int { happened + missed }
    }

    struct WeakSlot: Equatable {
        var slot: Slot
        var rate: Rate
        /// Pooled rate minus the slot's shrunk rate.
        var gap: Double
        var reason: String
    }

    static let minSamples = 6
    static let weakMargin = 0.15
    static let blockWeekCap = 4
    /// Under 45 minutes is short, over 70 is long.
    static let shortBelowMinutes = 45
    static let longAboveMinutes = 70
    /// Lets a gap of exactly `weakMargin` count as weak despite float error.
    private static let epsilon = 1e-9

    /// `rate` is the Beta-prior pooled rate.
    let pooled: Rate
    /// Only cells with samples.
    let slots: [Slot: Rate]
    /// Only block weeks with samples.
    let blockWeeks: [Int: Rate]
    /// Only weekdays with samples.
    let weekdays: [Weekday: Rate]
    /// Only length buckets with samples.
    let lengths: [LengthBucket: Rate]

    static func bucket(minutes: Int) -> LengthBucket {
        if minutes < shortBelowMinutes { return .short }
        if minutes > longAboveMinutes { return .long }
        return .medium
    }

    private struct Sample {
        var date: Date
        var happened: Bool
        var kind: DayKind
        var minutes: Int
        var blockWeek: Int
    }

    init(history: SessionLikelihoodEngine.History,
         travel: [WeekEvent] = [],
         isExcluded: (Date) -> Bool = { _ in false },
         snapshots: [WeekPlanSnapshot],
         sessions: [SavedSession],
         defaultMinutes: Int,
         now: Date,
         calendar: Calendar = .current,
         params: SessionLikelihoodEngine.Params = .defaults) {
        let today = calendar.startOfDay(for: now)
        let windowStart = calendar.date(byAdding: .day, value: -SessionLikelihoodEngine.windowDays, to: today) ?? today
        let weekSnapshots = PlanArc.bestByWeek(snapshots, calendar: calendar).values
        // Trip days: the caller's `.outOfTown` events plus every snapshot day
        // the planner rendered from one, so past weeks' trips count too.
        var tripDays = Set(travel.filter { $0.kind == .outOfTown }.map { calendar.startOfDay(for: $0.date) })
        for snap in weekSnapshots {
            for day in snap.plan.days where day.travel {
                tripDays.insert(calendar.startOfDay(for: day.date))
            }
        }
        func inWindow(_ d: Date) -> Bool {
            d >= windowStart && d < today && !tripDays.contains(d) && !isExcluded(d)
        }
        func isPlannedWorkout(_ k: DayKind) -> Bool { k == .lift || k == .sport }

        // Happened: the earliest-recorded lift or sport outcome per day.
        var happened: [Date: (outcome: DayOutcome, kind: DayKind)] = [:]
        for o in history.outcomes {
            guard let kind = o.plannedDayKind, isPlannedWorkout(kind) else { continue }
            let d = calendar.startOfDay(for: o.date)
            guard inWindow(d) else { continue }
            if let existing = happened[d], existing.outcome.recordedAt <= o.recordedAt { continue }
            happened[d] = (o, kind)
        }
        // Missed: the earliest-logged entry per day with no outcome.
        var missed: [Date: MissedWorkoutEntry] = [:]
        for m in history.missed where isPlannedWorkout(m.plannedKind) {
            let d = calendar.startOfDay(for: m.date)
            guard inWindow(d), happened[d] == nil else { continue }
            if let existing = missed[d], existing.loggedAt <= m.loggedAt { continue }
            missed[d] = m
        }

        // Planned length per day from the week's snapshot, if it has one.
        var snapshotMinutes: [Date: Int] = [:]
        for snap in weekSnapshots {
            let weekStart = calendar.startOfDay(for: snap.weekStart)
            let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
            for day in snap.plan.days {
                let d = calendar.startOfDay(for: day.date)
                guard d >= weekStart, d < weekEnd, snapshotMinutes[d] == nil,
                      let minutes = day.durationMinutes ?? day.generatedWorkout?.estimatedMinutes
                else { continue }
                snapshotMinutes[d] = minutes
            }
        }

        // Block week, once per distinct training week.
        var blockWeekByMonday: [Date: Int] = [:]
        func blockWeek(for d: Date) -> Int {
            let monday = d.startOfTrainingWeek(calendar: calendar)
            if let cached = blockWeekByMonday[monday] { return cached }
            let streak = PlanArc.consecutiveBuildWeeks(snapshots: snapshots, sessions: sessions,
                                                       currentWeekStart: monday, calendar: calendar)
            let week = min(streak + 1, Self.blockWeekCap)
            blockWeekByMonday[monday] = week
            return week
        }

        var samples: [Sample] = []
        for (d, (o, kind)) in happened {
            let minutes = snapshotMinutes[d] ?? o.plannedMinutes ?? o.targetMinutes ?? defaultMinutes
            samples.append(Sample(date: d, happened: true, kind: kind,
                                  minutes: minutes, blockWeek: blockWeek(for: d)))
        }
        for (d, m) in missed {
            samples.append(Sample(date: d, happened: false, kind: m.plannedKind,
                                  minutes: snapshotMinutes[d] ?? defaultMinutes,
                                  blockWeek: blockWeek(for: d)))
        }

        let hAll = samples.filter(\.happened).count
        let mAll = samples.count - hAll
        let pooledRate = (Double(hAll) + params.priorHappened)
            / (Double(hAll + mAll) + params.priorHappened + params.priorMissed)
        pooled = Rate(happened: hAll, missed: mAll, rate: pooledRate)

        func shrunk<Key: Hashable>(_ key: (Sample) -> Key) -> [Key: Rate] {
            var counts: [Key: (h: Int, m: Int)] = [:]
            for s in samples {
                var c = counts[key(s), default: (0, 0)]
                if s.happened { c.h += 1 } else { c.m += 1 }
                counts[key(s)] = c
            }
            return counts.mapValues { c in
                Rate(happened: c.h, missed: c.m,
                     rate: (Double(c.h) + params.weekdayShrink * pooledRate)
                        / (Double(c.h + c.m) + params.weekdayShrink))
            }
        }
        slots = shrunk { s in
            Slot(weekday: Weekday.from(date: s.date, calendar: calendar),
                 length: Self.bucket(minutes: s.minutes), kind: s.kind)
        }
        blockWeeks = shrunk(\.blockWeek)
        weekdays = shrunk { Weekday.from(date: $0.date, calendar: calendar) }
        lengths = shrunk { Self.bucket(minutes: $0.minutes) }
    }

    /// The slot's shrunk rate; the pooled rate when the cell is empty.
    func rate(for slot: Slot) -> Double { slots[slot]?.rate ?? pooled.rate }

    /// The block week's shrunk rate; `blockWeek` is clamped to 1...blockWeekCap.
    func rate(blockWeek: Int) -> Double {
        blockWeeks[min(max(blockWeek, 1), Self.blockWeekCap)]?.rate ?? pooled.rate
    }

    /// The weekday's shrunk rate across every length and kind.
    func rate(weekday: Weekday) -> Double { weekdays[weekday]?.rate ?? pooled.rate }

    /// The length bucket's shrunk rate across every weekday and kind.
    func rate(length: LengthBucket) -> Double { lengths[length]?.rate ?? pooled.rate }

    /// Slots with `minSamples`+ samples whose shrunk rate sits `weakMargin`+
    /// under the pooled rate. Largest gap first, then weekday, length, kind.
    func weakSlots() -> [WeakSlot] {
        let kindOrder = Dictionary(uniqueKeysWithValues: DayKind.allCases.enumerated().map { ($1, $0) })
        return slots.compactMap { slot, rate -> WeakSlot? in
            let gap = pooled.rate - rate.rate
            guard rate.samples >= Self.minSamples, gap >= Self.weakMargin - Self.epsilon else { return nil }
            return WeakSlot(slot: slot, rate: rate, gap: gap, reason: reason(slot: slot, rate: rate))
        }
        .sorted { a, b in
            if abs(a.gap - b.gap) > Self.epsilon { return a.gap > b.gap }
            if a.slot.weekday != b.slot.weekday { return a.slot.weekday.rawValue < b.slot.weekday.rawValue }
            if a.slot.length != b.slot.length { return a.slot.length.rawValue < b.slot.length.rawValue }
            return kindOrder[a.slot.kind, default: 0] < kindOrder[b.slot.kind, default: 0]
        }
    }

    private func reason(slot: Slot, rate: Rate) -> String {
        "\(slot.length.label) \(slot.kind.rawValue) days on \(slot.weekday.short): "
            + "\(rate.happened) of \(rate.samples) happened in the last \(SessionLikelihoodEngine.windowDays) days, "
            + "against \(pooled.happened) of \(pooled.samples) overall."
    }
}
