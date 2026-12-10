// PlanStore+MissedWorkoutAutopilot.swift
//
// Extracted from PlanStore.swift (Tier-3 god-object split). Missed-workout detection + reshuffle autopilot (PR 8).
// Lifecycle (init/reload), generation-context plumbing, PlanEdit/regeneration,
// and persistence stay in PlanStore.swift.

import Foundation

extension PlanStore {
    /// All planned-but-not-completed days in the current plan that
    /// haven't already been logged into `missedWorkouts`. The caller
    /// is the foreground autopilot (`autoApplyMissedReshuffles`), which
    /// resolves lift days and logs an entry so the date does not come
    /// back, and the check-in, which lists what is still pending.
    func pendingMissedWorkouts(now: Date = Date()) -> [DayPlan] {
        guard let plan, let sessions = sessionStore?.savedSessions else { return [] }
        let detected = MissedWorkoutAutopilot.detect(
            plan: plan,
            sessions: sessions,
            overrides: overrides,
            // sportLogStore is already wired on PlanStore (PlanStore.swift:148)
            // and used by the generation paths; the detector just never read it.
            sportLogs: sportLogStore?.entries ?? [],
            now: now
        )
        let calendar = Calendar.current
        // Skip days we've already logged a MissedWorkoutEntry for.
        let loggedDates = Set(missedWorkouts.map { calendar.startOfDay(for: $0.date) })
        return detected.filter { day in
            !loggedDates.contains(calendar.startOfDay(for: day.date))
        }
    }

    /// Propose a reshuffle for the given missed date using the
    /// autopilot rules. Returns nil when budget is exhausted, the
    /// drop-rule fires, or no valid target exists — caller in that
    /// case should call `dismissMissed(_:asDropped:)` to log the
    /// outcome.
    func proposeMissedReshuffle(missedDate: Date,
                                now: Date = Date()) -> PlanDiff? {
        guard plan != nil else { return nil }
        let remainingBudget = max(0, Self.weeklyReshuffleCap - midWeekReshuffleCount)
        let edits = MissedWorkoutAutopilot.proposeReshuffle(
            missedDate: missedDate,
            plan: plan!,
            overrides: overrides,
            remainingBudget: remainingBudget,
            now: now
        )
        guard !edits.isEmpty else { return nil }
        return propose(edits, reasoning: "Missed workout, moved to keep coverage")
    }

    /// D3 — whether the missed-workout banner should offer a CONSOLIDATE option
    /// (vs the reshuffle / drop affordance). True only when the autopilot says
    /// reshuffle found no clean slot for a non-budget reason, the 1/week
    /// consolidation cap has room, AND there are ≥2 future lift days with a
    /// recoverable focus to actually reduce (so `consolidateWeek` would apply).
    func shouldOfferConsolidation(missedDate: Date, now: Date = Date()) -> Bool {
        guard let plan else { return false }
        guard midWeekConsolidationCount < Self.weeklyConsolidationCap else { return false }
        let remainingReshuffleBudget = max(0, Self.weeklyReshuffleCap - midWeekReshuffleCount)
        guard MissedWorkoutAutopilot.shouldOfferConsolidation(
            missedDate: missedDate, plan: plan, overrides: overrides,
            remainingBudget: remainingReshuffleBudget, now: now) else { return false }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let futureLifts = plan.days.filter {
            $0.kind == .lift && cal.startOfDay(for: $0.date) >= todayStart
                && !$0.protected && $0.generatedWorkout?.focus != nil
        }
        return futureLifts.count >= 2
    }

    /// Apply the autopilot's proposed reshuffle, log the resolution,
    /// and bump the per-week counter.
    func applyMissedReshuffle(_ diff: PlanDiff,
                              missedDate: Date,
                              now: Date = Date()) {
        commitMissedReshuffle(diff, missedDate: missedDate, now: now, auto: false)
    }

    /// Resolve every pending missed LIFT day without a tap (user model 2.2).
    /// Each miss, oldest first, is re-proposed against the plan as the
    /// previous move left it. A proposal is applied through the same path as
    /// the check-in's accept; no proposal (drop rule, the 2/week cap, no
    /// valid target) logs `.dropped`. Sport days stay pending for the
    /// check-in. Returns the entries written by this call.
    @discardableResult
    func autoApplyMissedReshuffles(now: Date = Date()) -> [MissedWorkoutEntry] {
        guard plan != nil, sessionStore?.active == nil else { return [] }
        let misses = pendingMissedWorkouts(now: now)
            .filter { $0.kind == .lift }
            .sorted { $0.date < $1.date }
        var written: [MissedWorkoutEntry] = []
        for miss in misses {
            if let diff = proposeMissedReshuffle(missedDate: miss.date, now: now) {
                if let entry = commitMissedReshuffle(diff, missedDate: miss.date, now: now, auto: true) {
                    written.append(entry)
                }
            } else if let day = plan?.days.first(where: {
                Calendar.current.isDate($0.date, inSameDayAs: miss.date)
            }) {
                written.append(recordMiss(date: day.date, kind: day.kind, title: day.title,
                                          resolution: .dropped, now: now,
                                          auto: MissedWorkoutEntry.AutoResolution(movedDayId: nil)))
            }
        }
        return written
    }

    /// An automatic move still standing in the plan (user model 2.3).
    struct AutoMove: Equatable {
        let entryId: UUID
        let movedDayId: UUID
        /// The missed date (entry.date).
        let from: Date
        /// Where the day sits now.
        let to: Date
        /// `canUndoAutoReshuffle(entryId:now:)`.
        let canUndo: Bool
    }

    /// Keyed by the moved DayPlan's id. Only entries with `auto.movedDayId`,
    /// `auto.undoneAt == nil`, resolution `.reshuffledTo(to)`, and a plan day
    /// with that id on the same day as `to`.
    func autoMoves(now: Date = Date()) -> [UUID: AutoMove] {
        guard let plan else { return [:] }
        let cal = Calendar.current
        var moves: [UUID: AutoMove] = [:]
        for entry in missedWorkouts {
            guard let auto = entry.auto, let movedDayId = auto.movedDayId, auto.undoneAt == nil,
                  case .reshuffledTo(let to) = entry.resolution,
                  plan.days.contains(where: { $0.id == movedDayId && cal.isDate($0.date, inSameDayAs: to) })
            else { continue }
            moves[movedDayId] = AutoMove(
                entryId: entry.id, movedDayId: movedDayId, from: entry.date, to: to,
                canUndo: canUndoAutoReshuffle(entryId: entry.id, now: now))
        }
        return moves
    }

    /// The guard half of `undoAutoReshuffle`, shared so the Week button and
    /// the action cannot disagree: the entry exists as an un-undone auto
    /// move, no session is active, the moved day still sits on `to`, and `to`
    /// is today or later.
    func canUndoAutoReshuffle(entryId: UUID, now: Date = Date()) -> Bool {
        let cal = Calendar.current
        guard let entry = missedWorkouts.first(where: { $0.id == entryId }),
              let auto = entry.auto, let movedDayId = auto.movedDayId, auto.undoneAt == nil,
              case .reshuffledTo(let to) = entry.resolution else { return false }
        guard sessionStore?.active == nil else { return false }
        guard let plan,
              plan.days.contains(where: { $0.id == movedDayId && cal.isDate($0.date, inSameDayAs: to) }),
              cal.startOfDay(for: to) >= cal.startOfDay(for: now) else { return false }
        return true
    }

    /// What the check-in's missed step lists (user model 2.3).
    struct CheckInMisses {
        /// Entries the autopilot wrote (`auto != nil`, moved, dropped or undone)
        /// whose date falls inside the current plan's first..last day, oldest first.
        var resolved: [MissedWorkoutEntry]
        /// `pendingMissedWorkouts(now:)`: sport days, plus a lift day the
        /// autopilot has not reached (active session).
        var pending: [DayPlan]
        var isEmpty: Bool { resolved.isEmpty && pending.isEmpty }
    }

    func checkInMisses(now: Date = Date()) -> CheckInMisses {
        let cal = Calendar.current
        var resolved: [MissedWorkoutEntry] = []
        if let first = plan?.days.map(\.date).min(), let last = plan?.days.map(\.date).max() {
            let lo = cal.startOfDay(for: first), hi = cal.startOfDay(for: last)
            resolved = missedWorkouts
                .filter { $0.auto != nil && cal.startOfDay(for: $0.date) >= lo && cal.startOfDay(for: $0.date) <= hi }
                .sorted { $0.date < $1.date }
        }
        return CheckInMisses(resolved: resolved, pending: pendingMissedWorkouts(now: now))
    }

    /// Put an auto-moved day back on its missed date and the rest day back on
    /// the target (user model 2.2). Refused, with nothing changed, unless the
    /// entry is an un-undone auto move, no session is active, the moved day
    /// still sits on its target, and the target is today or later. The entry
    /// stays logged as `.userDismissed`, so the date is not offered or moved
    /// again; the reshuffle it used is refunded.
    @discardableResult
    func undoAutoReshuffle(entryId: UUID, now: Date = Date()) -> Bool {
        guard canUndoAutoReshuffle(entryId: entryId, now: now),
              let idx = missedWorkouts.firstIndex(where: { $0.id == entryId }),
              let movedDayId = missedWorkouts[idx].auto?.movedDayId else { return false }
        let entry = missedWorkouts[idx]
        guard let diff = propose([.move(dayId: movedDayId, toDate: entry.date)],
                                 reasoning: "Undo automatic move") else { return false }
        apply(diff)

        var undone = entry
        undone.resolution = .userDismissed
        undone.auto?.undoneAt = now
        missedWorkouts[idx] = undone
        saveMissedWorkouts()

        midWeekReshuffleCount = max(0, midWeekReshuffleCount - 1)
        saveReshuffleCount(now: now)
        return true
    }

    /// The one apply path for a missed-day reshuffle, shared by the check-in
    /// accept and the foreground autopilot: apply, log, count. `auto` stamps
    /// the entry with the moved day's id so the move can be undone.
    @discardableResult
    private func commitMissedReshuffle(_ diff: PlanDiff,
                                       missedDate: Date,
                                       now: Date,
                                       auto: Bool) -> MissedWorkoutEntry? {
        guard let day = plan?.days.first(where: {
            Calendar.current.isDate($0.date, inSameDayAs: missedDate)
        }) else { return nil }
        // The move targets the date that day-id now lives at, which is
        // the "to" date of the .move edit in the diff. Pull it out so
        // we can record the resolution.
        let move: (id: UUID, toDate: Date)? = diff.edits.compactMap { edit -> (id: UUID, toDate: Date)? in
            if case .move(let id, let toDate) = edit { return (id, toDate) }
            return nil
        }.first

        apply(diff)
        let resolution: MissResolution = move.map { .reshuffledTo($0.toDate) } ?? .dropped
        let entry = recordMiss(date: day.date, kind: day.kind, title: day.title,
                               resolution: resolution, now: now,
                               auto: auto ? MissedWorkoutEntry.AutoResolution(movedDayId: move?.id, movedTo: move?.toDate) : nil)
        midWeekReshuffleCount += 1
        saveReshuffleCount(now: now)
        return entry
    }

    /// Log a miss without applying any plan changes. Used for the
    /// drop-rule fire and the user-dismissed paths. `asDropped`
    /// distinguishes the two — autopilot-dropped vs user-dismissed —
    /// so the coach can tell the difference.
    func dismissMissed(date: Date, asDropped: Bool, now: Date = Date()) {
        guard let day = plan?.days.first(where: {
            Calendar.current.isDate($0.date, inSameDayAs: date)
        }) else { return }
        recordMiss(date: day.date, kind: day.kind, title: day.title,
                   resolution: asDropped ? .dropped : .userDismissed, now: now)
    }

    /// Consolidate the week around a missed day and log the miss by what
    /// actually happened: `.consolidated` when the fold succeeded, `.dropped`
    /// when it declined. Returns the decline reason, nil on success.
    @discardableResult
    func consolidateMissed(date: Date, memory: TrainingMemory,
                           now: Date = Date()) -> ConsolidationDecline? {
        guard let day = plan?.days.first(where: {
            Calendar.current.isDate($0.date, inSameDayAs: date)
        }) else { return nil }
        let (kind, title, dayDate) = (day.kind, day.title, day.date)
        let decline = consolidateWeekDetailed(memory: memory, today: now)
        recordMiss(date: dayDate, kind: kind, title: title,
                   resolution: decline == nil ? .consolidated : .dropped, now: now)
        return decline
    }

    /// Persist a MissedWorkoutEntry. Removes any existing entry for
    /// the same date (idempotent on re-detection).
    @discardableResult
    private func recordMiss(date: Date,
                            kind: DayKind,
                            title: String,
                            resolution: MissResolution,
                            now: Date = Date(),
                            auto: MissedWorkoutEntry.AutoResolution? = nil) -> MissedWorkoutEntry {
        var next = missedWorkouts.filter {
            !Calendar.current.isDate($0.date, inSameDayAs: date)
        }
        let entry = MissedWorkoutEntry(
            date: Calendar.current.startOfDay(for: date),
            plannedKind: kind,
            plannedTitle: title,
            resolution: resolution,
            loggedAt: now,
            auto: auto
        )
        next.append(entry)
        // Trim 90-day window
        let cutoff = now.addingTimeInterval(-Double(Self.planOverridesRetentionDays) * 86_400)
        missedWorkouts = next
            .filter { $0.loggedAt >= cutoff }
            .sorted { $0.date > $1.date }
        saveMissedWorkouts()
        return entry
    }
}

// MARK: - PR 9 — Abandoned workout handling

extension PlanStore {
    /// Record an abandonment that SessionStore.saveAbandoned surfaced
    /// through `onAbandonRecorded`. Idempotent per calendar day (a
    /// re-record replaces the same day's entry), same 90-day window as
    /// misses. Does NOT touch the reshuffle counter — the reactive
    /// adjust is a separate, user-visible action.
    func recordAbandonment(_ entry: AbandonedWorkoutEntry) {
        var next = abandonedWorkouts.filter {
            !Calendar.current.isDate($0.date, inSameDayAs: entry.date)
        }
        next.append(entry)
        let cutoff = entry.loggedAt.addingTimeInterval(
            -Double(Self.planOverridesRetentionDays) * 86_400
        )
        abandonedWorkouts = next
            .filter { $0.loggedAt >= cutoff }
            .sorted { $0.date > $1.date }
        saveAbandonedWorkouts()
    }

    /// Persist the abandonment log (mirrors saveMissedWorkouts).
    func saveAbandonedWorkouts() {
        if let data = try? Self.encoder().encode(abandonedWorkouts) {
            defaults.set(data, forKey: Self.abandonedWorkoutsKey)
        }
    }

    /// PR 9 — reactive adjust for an abandonment. Same autopilot rules
    /// as a miss (drop rule, no-stacking, user-locked days) with the
    /// abandonment's own date as the day to relocate, sharing the
    /// 2/week reshuffle budget (spec §3 rule 5). Returns the proposed
    /// diff, or nil when the autopilot declines (drop rule, budget, or
    /// no valid target) — the caller then just informs.
    ///
    /// Abandonments differ from misses in one respect: the session
    /// happened, so `detect()` would never find this date on its own;
    /// we drive from the entry instead of pending detection.
    func proposeAbandonReshuffle(entry: AbandonedWorkoutEntry,
                                 now: Date = Date()) -> PlanDiff? {
        guard let plan else { return nil }
        let remainingBudget = max(0, Self.weeklyReshuffleCap - midWeekReshuffleCount)
        let edits = MissedWorkoutAutopilot.proposeReshuffle(
            missedDate: entry.date,
            plan: plan,
            overrides: overrides,
            remainingBudget: remainingBudget,
            now: now
        )
        guard !edits.isEmpty else { return nil }
        return propose(edits, reasoning: "Stopped early, moved to keep coverage")
    }

    /// Apply an abandonment reshuffle: applies the diff, bumps the
    /// shared mid-week reshuffle counter, and stamps the entry's
    /// resolution onto the log via a follow-up entry note. The
    /// abandonment entry itself keeps its reason; the reshuffle is
    /// recorded by the counter, matching the missed-workout path.
    func applyAbandonReshuffle(_ diff: PlanDiff,
                               entry: AbandonedWorkoutEntry,
                               now: Date = Date()) {
        apply(diff)
        midWeekReshuffleCount += 1
        saveReshuffleCount(now: now)
    }
}
