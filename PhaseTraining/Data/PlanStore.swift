// PlanStore.swift — @Published wrapper around the active WeekPlan + the
// per-week WeekOverrides that shape it.
//
// Persists under two UserDefaults keys (secondsSince1970 dates):
//   - pt_week_plan       → the generated WeekPlan
//   - pt_week_overrides  → the user's per-week edits (availability, events)
//
// Calls Planner.generate(memory:overrides:routines:today:) at the end of
// onboarding, on weekly check-in (Phase 12), or when overrides change.
//
// `currentOverrides()` always returns a WeekOverrides anchored to the current
// week's Monday. If the persisted overrides are stale (different weekStart),
// they're discarded and a fresh empty overrides is returned. This is the
// "fresh every week" semantics the user asked for.
//
// ── File map (Tier-3 god-object split — keep this honest when adding code) ──
//
//   PlanStore.swift (this file)            core: persisted keys, @Published
//                                          state, init/reload, memory-drift
//                                          subscription, PlanEdit pipeline
//                                          (propose / apply / applyWorkoutDiff),
//                                          drag-drop swap, drift detection,
//                                          targeted regeneration (consolidateWeek* /
//                                          migrateIfStale)
//   PlanStore+Generation.swift             weekly generate, custom-routine
//                                          composition, generator-context build
//   PlanStore+History.swift                rollover snapshots + "typical week"
//                                          shape adoption (PR 4 / PR 6)
//   PlanStore+Validation.swift             rules engine + validation-override
//                                          log / suppression (PR 7)
//   PlanStore+MissedWorkoutAutopilot.swift missed-workout detection + reshuffle
//                                          autopilot (PR 8)
//   PlanStore+LLMRefinement.swift          build-98 background LLM refinement
//   PlanStore+Persistence.swift            save* family + shared JSON coder
//                                          factories (secondsSince1970 dates)
//
// ── Load-bearing seams (2026-06-06 architecture audit §7 — do not reorder) ──
//
//   1. apply(_:) persists the edited plan to defaults BEFORE setting `plan`.
//      The @Published setter triggers the SwiftUI layout cascade; if a
//      watchdog SIGKILL lands mid-cascade (build 60 did), write-first means
//      the user's edit survives the kill. Never swap that ordering.
//   2. resubscribeToMemory + planInputsHash + migrateIfStale form the
//      memory-driven auto-regen loop: dedupe on planInputsHash, debounce
//      500 ms, skip while a session is active. Breaking any leg either kills
//      silent regen or causes regen loops.
//   3. LLMRefinement's candidate filter (refinementCandidates, in
//      +LLMRefinement) excludes days carrying a custom-routine override or a
//      refinedByLLMAt stamp. That exclusion is the anti-clobber guard:
//      removing it resurrects the "my edit silently reverts 5-10 s later"
//      bug (phase-training-llm-refinement-clobbers-edits).
//   4. consolidateWeekDetailed returns a ConsolidationDecline (nil = applied);
//      consolidateWeek wraps it to keep the original Bool contract. Both use
//      direct mutation + savePlan — the PlanEdit seam has no set-workout op,
//      so day-content replacement must go through this pattern.

import Foundation
import Combine

final class PlanStore: ObservableObject {
    // Access note (Tier-3 split): the key constants below are `internal`, not
    // `private`, because the save* family in PlanStore+Persistence.swift reads
    // them cross-file. Do NOT rename the string values — they're persisted.
    static let planKey      = "pt_week_plan"
    static let overridesKey = "pt_week_overrides"
    /// Staged NEXT-week plan + overrides, written by the Weekly Check-In and
    /// promoted into `plan` / `overrides` once that week actually begins.
    /// The check-in is titled "Next week" and its reminder fires Sunday 6 PM,
    /// so it must not overwrite the in-flight week: `plan.today()` matches by
    /// date, and installing next week's days would leave Today empty until
    /// Monday. Staging keeps one live plan while letting the user plan ahead.
    static let pendingPlanKey      = "pt_pending_week_plan"
    static let pendingOverridesKey = "pt_pending_week_overrides"
    /// PR 4 — historical plan snapshots, rolling 12-week cap.
    /// Foundation for the weekly-coach features in
    /// PLAN-weekly-coach-roadmap.md (painted strip, rules engine,
    /// missed-workout autopilot, progress visualizations).
    static let pastPlansKey = "pt_past_plans"
    /// PR 7 — log of dismissed PlanValidationIssues. Used to derive
    /// `suppressedRulePatterns`: a (rule, pattern) combination
    /// dismissed across ≥3 distinct weekStarts self-suppresses for
    /// the user.
    static let planOverridesKey = "pt_plan_overrides"
    /// PR 8 — log of missed workouts. Tracks each detection so we
    /// don't re-banner the same miss twice, and feeds CoachContext
    /// with "the user has missed 3 Tuesday lifts in a row".
    static let missedWorkoutsKey = "pt_missed_workouts"
    /// PR 8 — mid-week reshuffle counter. Resets on weekly rollover.
    /// Spec §3 rule 5: cap at 2 per week across missed + abandoned
    /// events combined (PR 9 will hit the same counter).
    static let reshuffleCountKey = "pt_reshuffle_count"
    /// PR 8 — weekStart we last computed reshuffleCount against.
    /// When the active week changes, counter resets to 0.
    static let reshuffleWeekKey = "pt_reshuffle_week"
    /// D3 — week-consolidation counter + the weekStart it's tagged against
    /// (resets on rollover, same as the reshuffle counter). Capped at 1/week.
    static let consolidationCountKey = "pt_consolidation_count"
    static let consolidationWeekKey = "pt_consolidation_week"
    /// PR 9 — log of abandoned workouts (Stop early, <70% completion).
    /// Same rolling window + dedupe semantics as missedWorkoutsKey.
    static let abandonedWorkoutsKey = "pt_abandoned_workouts"
    /// A2 — planned-vs-actual outcome per saved session (DayOutcome.swift).
    /// Same rolling window as the missed and abandoned logs.
    static let dayOutcomesKey = "pt_day_outcomes"
    /// 3c capture — one coarse point per session start (PlaceClusterer.swift).
    /// A year's window, not 90 days: places are learned from repeat visits.
    static let sessionPlacesKey = "pt_session_places"
    static let sessionPlacesRetentionDays = 365
    /// PR 10A — timestamp of the last auto-arc deload week (used as the
    /// cooldown anchor). Set when a generate() produced a deload week.
    static let lastDeloadWeekKey = "pt_last_deload_week"

    /// How many weeks of history we retain. Anything older rolls off on
    /// the next snapshot. Twelve weeks matches the coach's longest-window
    /// summaries (12-week mesocycle, 12-week strength-progress chart) and
    /// keeps the persisted blob small (worst case ~50 KB compressed).
    static let pastPlansLimit = 12

    /// PR 7 — keep validation-override history bounded. Older entries
    /// roll off so a rule that bothered a user once a year ago doesn't
    /// stay suppressed forever. 90 days mirrors the soreness/feedback
    /// windows the coach already uses.
    static let planOverridesRetentionDays = 90

    @Published var plan: WeekPlan?
    @Published var overrides: WeekOverrides
    /// Plan the user accepted in the Weekly Check-In for the week that hasn't
    /// started yet, with the overrides (unavailable days, events) it was built
    /// against. Promoted by `promotePendingIfDue` at init and on rollover.
    /// Nil whenever nothing is staged. Read by WeekScreen to show that next
    /// week is already planned.
    @Published private(set) var pendingPlan: WeekPlan?
    @Published private(set) var pendingOverrides: WeekOverrides?
    /// Rolling history of past weeks' plans. Snapshotted on every
    /// `setPlan(_:)` call (idempotent by `weekStart` — re-snapshotting the
    /// same week replaces the prior entry, keeping the latest capture) and
    /// on weekly rollover detection in `init`. Sorted newest-first.
    @Published var pastPlans: [WeekPlanSnapshot]
    /// PR 7 — recent dismissals of PlanValidationIssues. Trimmed to
    /// the last 90 days on load + on every record. Drives the
    /// suppression set the rules engine consults so a rule the user
    /// has overridden 3 weeks in a row goes silent.
    @Published var recentPlanOverrides: [WeeklyPlanOverride]
    /// PR 8 — log of missed planned workouts. Sorted newest-first.
    /// Rolling 90-day window pruned on every detection/reshuffle so
    /// the coach doesn't get fed a year-old miss.
    @Published var missedWorkouts: [MissedWorkoutEntry]
    /// PR 9 — log of abandoned workouts, newest-first, same 90-day
    /// rolling window as missedWorkouts. Read by CoachContext and by
    /// the planner's bias-against-repeatedly-abandoned-exercise path.
    @Published var abandonedWorkouts: [AbandonedWorkoutEntry]
    /// A2 — planned-vs-actual per saved session, newest-first, 90-day window.
    /// Written by `recordOutcome`; read by `CoachTurnRunner` (coach context)
    /// and the DEBUG Signals sheet (`TwinScorecardSheet`).
    @Published var dayOutcomes: [DayOutcome] = []
    /// 3c capture — coarse session-start points, newest-first, 365-day window.
    /// Written by `recordSessionPlace`; read by the Places sheet and the DEBUG
    /// Signals sheet.
    /// Never part of the coach snapshot.
    @Published var sessionPlaces: [SessionPlacePoint] = []
    /// The last workout move (Week-tab drag or "Move workout to…"). Drives the
    /// Week tab's "Re-plan week" banner; not persisted.
    @Published var lastMove: MoveReceipt?
    /// A4 — where PatternEngine reads browse sessions from. The real database
    /// in the app; an in-memory one under XCTest and Previews
    /// (UserDatabase.defaultStore), and tests may replace it.
    var exploreSessionsSince: (Date) -> [ExploreSession] = { since in
        UserDatabase.defaultStore().listExploreSessions(since: since)
    }
    /// B1a — imported history (Fitbod, Hevy) the shadow twin reads alongside
    /// native sessions. Same default-store rule as `exploreSessionsSince`.
    var importedSetsProvider: () -> [ImportedSet] = {
        UserDatabase.defaultStore().allImportedSets()
    }
    /// 1.9: imported workouts (Apple Health) the strength fit counts as load.
    /// Same default-store rule as `exploreSessionsSince`.
    var importedWorkoutsProvider: () -> [ImportedWorkout] = {
        UserDatabase.defaultStore().recentImportedWorkouts(within: FormModel.windowDays)
    }
    /// PR 8 — count of mid-week reshuffles (missed days)
    /// applied in the current week. Resets on weekly rollover.
    /// Spec §3 rule 5 caps at 2/week.
    @Published var midWeekReshuffleCount: Int
    /// D3 — count of week consolidations applied in the current week.
    /// Resets on weekly rollover. Capped at 1/week (its own budget, separate
    /// from the 2/week reshuffle cap — consolidation is a bigger change).
    @Published var midWeekConsolidationCount: Int

    /// Variety memory. Wired up post-init by the App so PlanStore can stay
    /// instantiable with a single defaults param (tests, previews) while
    /// the production app gets the soft-filter on exercise reuse.
    var recentPicks: RecentPicksStore?

    /// Session history feed. Same post-init wiring pattern as `recentPicks`.
    /// When present, PlanStore builds a GeneratorContext from
    /// sessionStore.savedSessions + memory.soreness + memory.feedback and
    /// hands it to the planner, so generated workouts inherit history-aware
    /// signals (progressive overload targets, sore-area avoidance, etc.).
    /// When absent (tests, previews) the planner falls back to .empty
    /// context — same behavior as pre-build-66.
    var sessionStore: SessionStore?

    /// Sport-log feed. Build 99 — surfaces non-lift load (e.g. "climbed
    /// hard 3× this week") to the planner so it can trim lift volume when
    /// the user's already cooked. Optional + post-init like sessionStore
    /// so the test/preview surfaces stay no-op.
    var sportLogStore: SportLogStore?

    /// Custom-routine catalog. Build 105 — when the user picks a saved
    /// custom routine to override a future day (from WeekDayEditSheet),
    /// the override is keyed by routine id in WeekOverrides. PlanStore
    /// resolves the id against this store after each Planner.generate()
    /// and stamps the resulting workout onto the day. Optional + post-
    /// init like the other store refs; without it, override picks have
    /// no effect (graceful regression to pre-build-105 behavior).
    var customStore: CustomRoutineStore?

    /// Memory feed for the auto-regen subscription (build 69+). When set,
    /// PlanStore observes the published memory and silently regenerates the
    /// week whenever the user's profile changes enough to drift
    /// `planInputsHash`. The drift banner UI on Today / Week / Profile got
    /// removed in the same change — what used to be "tap to refresh" is
    /// now invisible.
    weak var memoryStore: MemoryStore? {
        didSet { resubscribeToMemory() }
    }

    let defaults: UserDefaults
    private var memorySubscription: AnyCancellable?

    /// Build 98: holds the in-flight LLM refinement Task so a fresh
    /// regen can cancel the previous one before kicking off a new pass.
    /// Lives here (not in the extension) because extensions can't add
    /// stored properties. Internal-by-default so the +LLMRefinement
    /// extension reads/writes it.
    var currentRefinementTask: Task<Void, Never>?

    /// User model 1.13: the in-flight weekly strength fit (see
    /// `PlanStore+StrengthFit.swift`). Cancelled by `clear()` and
    /// `reloadFromDefaults()` so a fit started before an erase or a restore
    /// cannot write its result afterwards.
    var strengthFitTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, today: Date = Date()) {
        self.defaults = defaults

        if let data = defaults.data(forKey: Self.planKey),
           let p = try? Self.decoder().decode(WeekPlan.self, from: data) {
            self.plan = p
        } else {
            self.plan = nil
        }

        // Resolve overrides: stale (different week) → fresh.
        let thisWeek = today.startOfTrainingWeek()
        if let data = defaults.data(forKey: Self.overridesKey),
           let o = try? Self.decoder().decode(WeekOverrides.self, from: data),
           Calendar.current.isDate(o.weekStart, inSameDayAs: thisWeek) {
            self.overrides = o
        } else {
            self.overrides = WeekOverrides(weekStart: thisWeek)
        }

        // PR 4: load past-plan history. Decoded list is already trimmed +
        // sorted on save, but defensively re-trim on load in case the
        // persisted blob predates the cap rule (forward-compat with
        // future cap increases too).
        self.pastPlans = Self.loadPastPlans(defaults)

        // PR 7: load validation-override log. Trim to the 90-day window
        // on load so an old blob from a fresh install doesn't carry
        // stale entries forward indefinitely.
        self.recentPlanOverrides = Self.loadPlanOverrides(defaults, today: today)

        // PR 8: load missed-workout log + reshuffle counter. The counter
        // gets reset whenever the persisted weekStart no longer matches
        // the current training-week Monday.
        let thisWeekStart = today.startOfTrainingWeek()
        self.missedWorkouts = Self.loadMissedWorkouts(defaults, today: today)
        if let savedWeek = defaults.object(forKey: Self.reshuffleWeekKey) as? Date,
           Calendar.current.isDate(savedWeek, inSameDayAs: thisWeekStart) {
            self.midWeekReshuffleCount = defaults.integer(forKey: Self.reshuffleCountKey)
        } else {
            self.midWeekReshuffleCount = 0
        }
        if let savedWeek = defaults.object(forKey: Self.consolidationWeekKey) as? Date,
           Calendar.current.isDate(savedWeek, inSameDayAs: thisWeekStart) {
            self.midWeekConsolidationCount = defaults.integer(forKey: Self.consolidationCountKey)
        } else {
            self.midWeekConsolidationCount = 0
        }
        // PR 9: load the abandonment log. Same 90-day window as misses.
        self.abandonedWorkouts = Self.loadAbandonedWorkouts(defaults, today: today)
        self.dayOutcomes = Self.loadDayOutcomes(defaults, today: today)
        self.sessionPlaces = Self.loadSessionPlaces(defaults, today: today)

        // Weekly-rollover detection: if we have an active plan that
        // belongs to a prior week and we haven't snapshotted it yet,
        // capture it now. This catches the case where the user opens
        // the app on a Monday after a quiet week — `setPlan` won't fire
        // until the planner regenerates, but the prior week deserves a
        // snapshot before that overwrite.
        captureRolloverIfNeeded(today: today)

        // Load anything the Weekly Check-In staged for a future week, then
        // promote it if that week has since begun. Order matters: promotion
        // must run AFTER captureRolloverIfNeeded so the outgoing week is
        // snapshotted into pastPlans before the staged plan replaces it.
        self.pendingPlan = Self.decode(WeekPlan.self, defaults, Self.pendingPlanKey)
        self.pendingOverrides = Self.decode(WeekOverrides.self, defaults, Self.pendingOverridesKey)
        promotePendingIfDue(today: today)
    }

    /// Install the staged next-week plan once its week has arrived, and drop a
    /// stale one (its week came and went while the app was closed) so it can
    /// never overwrite a later week. Safe to call repeatedly.
    func promotePendingIfDue(today: Date = Date()) {
        guard let staged = pendingPlan,
              let firstDate = staged.days.first?.date else { return }
        let stagedWeek = firstDate.startOfTrainingWeek()
        let nowWeek = today.startOfTrainingWeek()
        guard stagedWeek <= nowWeek else { return }   // still in the future — leave staged

        if Calendar.current.isDate(stagedWeek, inSameDayAs: nowWeek) {
            plan = staged
            savePlan()
            snapshotCurrentPlan(now: today)
            if let stagedOverrides = pendingOverrides,
               Calendar.current.isDate(stagedOverrides.weekStart, inSameDayAs: nowWeek) {
                overrides = stagedOverrides
                saveOverrides()
            }
        }
        // Promoted or expired, the slot is consumed either way.
        clearPending()
    }

    /// Stage a plan for a week that hasn't started yet. Used by the Weekly
    /// Check-In, whose whole premise is "plan next week" — writing straight to
    /// `plan` would blank out Today for the rest of the current week.
    func stagePlan(_ p: WeekPlan, overrides o: WeekOverrides) {
        pendingPlan = p
        pendingOverrides = o
        if let data = try? Self.encoder().encode(p) {
            defaults.set(data, forKey: Self.pendingPlanKey)
        }
        if let data = try? Self.encoder().encode(o) {
            defaults.set(data, forKey: Self.pendingOverridesKey)
        }
    }

    func clearPending() {
        pendingPlan = nil
        pendingOverrides = nil
        defaults.removeObject(forKey: Self.pendingPlanKey)
        defaults.removeObject(forKey: Self.pendingOverridesKey)
    }

    /// Snapshot the currently-loaded plan if it belongs to a past week
    /// and isn't already in `pastPlans`. Called at init and from external
    /// rollover triggers (e.g. app foregrounding on a new week).
    func captureRolloverIfNeeded(today: Date = Date()) {
        guard let plan, let firstDate = plan.days.first?.date else { return }
        let planWeekStart = firstDate.startOfTrainingWeek()
        let nowWeekStart = today.startOfTrainingWeek()
        // Only snapshot if the active plan belongs to a PAST week. The
        // current week gets snapshotted from setPlan instead so we don't
        // capture an empty-Monday view of the in-flight week.
        guard planWeekStart < nowWeekStart else { return }
        // Idempotent: skip if we already have a snapshot of this week.
        if pastPlans.contains(where: { Calendar.current.isDate($0.weekStart, inSameDayAs: planWeekStart) }) {
            return
        }
        snapshotCurrentPlan(now: today)
    }

    /// Re-read plan + overrides from UserDefaults after an external write
    /// (e.g. a destructive backup-restore) so this already-instantiated store
    /// reflects the imported data without an app relaunch. Mirrors the decode
    /// path in init for these two keys (history/missed logs aren't part of the
    /// backup envelope, so they're left untouched).
    func reloadFromDefaults(today: Date = Date()) {
        cancelStrengthFit()
        if let data = defaults.data(forKey: Self.planKey),
           let p = try? Self.decoder().decode(WeekPlan.self, from: data) {
            plan = p
        } else {
            plan = nil
        }
        let thisWeek = today.startOfTrainingWeek()
        if let data = defaults.data(forKey: Self.overridesKey),
           let o = try? Self.decoder().decode(WeekOverrides.self, from: data),
           Calendar.current.isDate(o.weekStart, inSameDayAs: thisWeek) {
            overrides = o
        } else {
            overrides = WeekOverrides(weekStart: thisWeek)
        }
        // The logs are re-read too. BackupCoordinator calls this after a
        // restore; a log left out keeps its stale in-memory copy, and the next
        // recordMiss / recordAbandonment / recordOutcome writes that copy back
        // over the restored data.
        missedWorkouts = Self.loadMissedWorkouts(defaults, today: today)
        abandonedWorkouts = Self.loadAbandonedWorkouts(defaults, today: today)
        dayOutcomes = Self.loadDayOutcomes(defaults, today: today)
        sessionPlaces = Self.loadSessionPlaces(defaults, today: today)
        pastPlans = Self.loadPastPlans(defaults)
        recentPlanOverrides = Self.loadPlanOverrides(defaults, today: today)
        pendingPlan = Self.decode(WeekPlan.self, defaults, Self.pendingPlanKey)
        pendingOverrides = Self.decode(WeekOverrides.self, defaults, Self.pendingOverridesKey)
        // A restored staged week may already have begun; promote it exactly as
        // launch does.
        promotePendingIfDue(today: today)
    }

    // MARK: - Log loading (shared by init and reloadFromDefaults)

    /// Decode a rolling log, keep the retention window by `stamp`, newest
    /// `date` first. A missing or undecodable key reads as empty.
    private static func loadLog<T: Decodable>(_ type: T.Type, key: String,
                                              defaults: UserDefaults, today: Date,
                                              stamp: (T) -> Date,
                                              date: (T) -> Date) -> [T] {
        guard let data = defaults.data(forKey: key),
              let list = try? decoder().decode([T].self, from: data) else { return [] }
        let cutoff = today.addingTimeInterval(-Double(planOverridesRetentionDays) * 86_400)
        return list.filter { stamp($0) >= cutoff }.sorted { date($0) > date($1) }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ defaults: UserDefaults, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder().decode(T.self, from: data)
    }

    /// Re-trimmed on load in case the blob predates the cap rule.
    static func loadPastPlans(_ defaults: UserDefaults) -> [WeekPlanSnapshot] {
        WeekPlanSnapshot.trim(decode([WeekPlanSnapshot].self, defaults, pastPlansKey) ?? [], limit: pastPlansLimit)
    }

    /// Trimmed to the 90-day window so an old blob carries no stale entries.
    static func loadPlanOverrides(_ defaults: UserDefaults, today: Date) -> [WeeklyPlanOverride] {
        let cutoff = today.addingTimeInterval(-Double(planOverridesRetentionDays) * 86_400)
        return (decode([WeeklyPlanOverride].self, defaults, planOverridesKey) ?? []).filter { $0.loggedAt >= cutoff }
    }

    static func loadMissedWorkouts(_ defaults: UserDefaults, today: Date) -> [MissedWorkoutEntry] {
        loadLog(MissedWorkoutEntry.self, key: missedWorkoutsKey, defaults: defaults, today: today,
                stamp: \.loggedAt, date: \.date)
    }

    static func loadAbandonedWorkouts(_ defaults: UserDefaults, today: Date) -> [AbandonedWorkoutEntry] {
        loadLog(AbandonedWorkoutEntry.self, key: abandonedWorkoutsKey, defaults: defaults, today: today,
                stamp: \.loggedAt, date: \.date)
    }

    static func loadDayOutcomes(_ defaults: UserDefaults, today: Date) -> [DayOutcome] {
        loadLog(DayOutcome.self, key: dayOutcomesKey, defaults: defaults, today: today,
                stamp: \.recordedAt, date: \.date)
    }

    // MARK: - Memory-drift auto-regen

    /// Subscribe to memoryStore.$memory and silently regenerate the plan
    /// whenever the user's profile changes enough to drift `planInputsHash`.
    ///
    /// Replaces the build-26-era drift banners (Today / Week / Profile) that
    /// required a user tap to apply profile changes to the plan. The hash
    /// check is cheap; debouncing prevents cascade regens while the user
    /// edits multiple fields in a row (e.g. age + lift-days + duration).
    /// We skip when a session is active so a mid-workout profile poke
    /// doesn't reroll the active template under the user.
    private func resubscribeToMemory() {
        memorySubscription?.cancel()
        memorySubscription = nil
        guard let memoryStore else { return }
        memorySubscription = memoryStore.$memory
            .removeDuplicates { $0.planInputsHash == $1.planInputsHash }
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] memory in
                guard let self else { return }
                guard memory.onboardedAt != nil else { return }
                guard self.sessionStore?.active == nil else { return }
                guard self.needsRegeneration(for: memory) else { return }
                self.generate(from: memory)
            }
    }

    // MARK: - PR 8 — Missed-workout autopilot

    /// Spec §3 rule 5: cap mid-week reshuffles at 2 per week across
    /// missed + abandoned events combined.
    static let weeklyReshuffleCap = 2

    /// D3 — cap week consolidations at 1/week. Own budget, separate from the
    /// reshuffle cap, since collapsing the week is a bigger structural change.
    static let weeklyConsolidationCap = 1

    /// Wipe everything — dev / "Start over" flows.
    func clear() {
        cancelStrengthFit()
        plan = nil
        overrides = WeekOverrides(weekStart: Date().startOfTrainingWeek())
        pastPlans = []
        recentPlanOverrides = []
        missedWorkouts = []
        abandonedWorkouts = []
        dayOutcomes = []
        sessionPlaces = []
        midWeekReshuffleCount = 0
        midWeekConsolidationCount = 0
        // A staged next week from before the erase would otherwise be
        // promoted into the fresh install on the next foreground.
        pendingPlan = nil
        pendingOverrides = nil
        defaults.removeObject(forKey: Self.planKey)
        defaults.removeObject(forKey: Self.pendingPlanKey)
        defaults.removeObject(forKey: Self.pendingOverridesKey)
        defaults.removeObject(forKey: Self.overridesKey)
        defaults.removeObject(forKey: Self.pastPlansKey)
        defaults.removeObject(forKey: Self.planOverridesKey)
        defaults.removeObject(forKey: Self.missedWorkoutsKey)
        defaults.removeObject(forKey: Self.abandonedWorkoutsKey)
        defaults.removeObject(forKey: Self.dayOutcomesKey)
        defaults.removeObject(forKey: Self.sessionPlacesKey)
        defaults.removeObject(forKey: Self.lastDeloadWeekKey)
        defaults.removeObject(forKey: Self.reshuffleCountKey)
        defaults.removeObject(forKey: Self.reshuffleWeekKey)
        defaults.removeObject(forKey: Self.consolidationCountKey)
        defaults.removeObject(forKey: Self.consolidationWeekKey)
    }

    // MARK: - PlanEdit pipeline (Wilbur's phase 11)
    //
    // Preview-then-apply edits via PlanDiff. Used by the long-press context
    // menu on the Week tab. Mutates the WeekPlan directly (does NOT round-trip
    // through overrides / Planner) so the diff is an exact before→after.

    /// Build a PlanDiff by replaying edits against the current plan. Pure —
    /// does not mutate. Returns nil if there's no current plan.
    func propose(_ edits: [PlanEdit], reasoning: String? = nil) -> PlanDiff? {
        guard let before = plan else { return nil }
        var after = before
        for edit in edits {
            Self.applyEdit(edit, to: &after)
        }
        return PlanDiff(before: before, after: after, edits: edits, reasoning: reasoning)
    }

    /// Commit a previously proposed diff. The only public mutation point for
    /// user-driven plan edits.
    ///
    /// Persistence ordering matters: encode + write to disk BEFORE setting
    /// `plan`. The `@Published` setter triggers the SwiftUI layout cascade
    /// (TodayScreen, WeekScreen, CoachDrawer's MiniPlanDiffCard chain) on the
    /// main thread, and if that cascade exceeds the iOS watchdog's 5-second
    /// budget (build 60 hit this from the coach drawer), SIGKILL lands before
    /// the encode completes. Write-first means the new plan survives a
    /// watchdog kill — relaunch reads the user's intended change.
    func apply(_ diff: PlanDiff) {
        guard !diff.isNoop else { return }

        // Sync `generatedWorkout` for any day whose kind changed. PlanEdit
        // handlers update kind/title/routineId only — manual Week-tab edits
        // round-trip through Planner.generate() which rebuilds workouts, but
        // the coach path skips that. Without this sync, Today shows the old
        // workout's exercises under a new kind (lift→mobility leaves lift
        // exercises) or an empty hero with no Start CTA (rest→lift never gets
        // a workout populated).
        var after = diff.after
        if let memory = memoryStore?.memory {
            let beforeById = Dictionary(uniqueKeysWithValues: diff.before.days.map { ($0.id, $0) })
            for idx in after.days.indices {
                let day = after.days[idx]
                guard let prior = beforeById[day.id], prior.kind != day.kind else { continue }
                switch day.kind {
                case .lift:
                    if let workout = composeWorkout(for: day, in: after, memory: memory) {
                        after.days[idx].generatedWorkout = workout
                        after.days[idx].title = workout.title
                        after.days[idx].routineId = nil
                        after.days[idx].generatedReason = workout.provenance
                    }
                case .rest, .sport, .event:
                    after.days[idx].generatedWorkout = nil
                }
            }
        }

        if let data = try? Self.encoder().encode(after) {
            defaults.set(data, forKey: Self.planKey)
        }
        plan = after
        // Build 99: structural edits (move/swap_kind/add/remove a day)
        // can produce freshly-composed workouts via composeWorkout above,
        // which are NOT yet LLM-personalized. Re-fire refinement so the
        // user sees the same "coach polished this" treatment they'd have
        // gotten from a full regen. No-op without consent or when there
        // are no candidate days.
        if let memory = memoryStore?.memory {
            kickOffLLMRefinementIfConsented(memory: memory)
        }
    }

    /// Phase 13d: swap in a new generated workout on the day matching
    /// `date`. Returns false if no plan or the day isn't found. Caller must
    /// pre-check SessionStore.active to avoid trampling logged sets.
    @discardableResult
    func applyWorkoutDiff(_ diff: WorkoutDiff, on date: Date) -> Bool {
        guard var current = plan, !diff.isNoop else { return false }
        let cal = Calendar.current
        guard let idx = current.days.firstIndex(where: { cal.isDate($0.date, inSameDayAs: date) }) else {
            return false
        }
        // An applied workout diff is the user's final word for this day — it
        // arrives from a coach proposal (MiniWorkoutDiffCard "Apply") or a
        // manual swap. Stamp refinedByLLMAt so the background refinement
        // candidate filter skips this day.
        //
        // The previous build-99 code cleared the flag and re-fired refinement
        // "to re-personalize from the edited baseline" — but refineSingleDay
        // regenerates the day from scratch (it never reads the edited
        // exercises), so the refire silently rerolled the edit away ~5-10s
        // after the user applied it. Re-personalization belongs to the next
        // full regen (profile drift), which rebuilds the whole day anyway.
        var edited = diff.after
        edited.refinedByLLMAt = Date()
        current.days[idx].generatedWorkout = edited
        plan = current
        savePlan()
        return true
    }

    /// Apply a single edit to a WeekPlan in place. Defined as a static helper
    /// so PlannerTests can drive it without an instance.
    static func applyEdit(_ edit: PlanEdit, to plan: inout WeekPlan) {
        let cal = Calendar.current
        switch edit {
        case .move(let id, let toDate):
            guard let srcIdx = plan.days.firstIndex(where: { $0.id == id }) else { return }
            let target = cal.startOfDay(for: toDate)
            if let dstIdx = plan.days.firstIndex(where: { cal.isDate($0.date, inSameDayAs: target) }) {
                if srcIdx != dstIdx {
                    let srcDate = plan.days[srcIdx].date
                    plan.days[srcIdx].date = plan.days[dstIdx].date
                    plan.days[dstIdx].date = srcDate
                    plan.days.sort { $0.date < $1.date }
                }
            } else {
                plan.days[srcIdx].date = target
                plan.days.sort { $0.date < $1.date }
            }

        case .swapKind(let id, let to, let title, let routineId, let sport, let note):
            guard let idx = plan.days.firstIndex(where: { $0.id == id }) else { return }
            plan.days[idx].kind = to
            plan.days[idx].title = title
            plan.days[idx].routineId = (to == .lift) ? routineId : nil
            if to == .sport {
                plan.days[idx].sport = sport
                plan.days[idx].notes = note
            } else {
                plan.days[idx].sport = nil
                plan.days[idx].notes = nil
            }

        case .protectDay(let id, let eventTitle):
            guard let idx = plan.days.firstIndex(where: { $0.id == id }) else { return }
            plan.days[idx].kind = .event
            plan.days[idx].title = eventTitle
            plan.days[idx].protected = true
            plan.days[idx].routineId = nil
            plan.days[idx].sport = nil

        case .shorten(let id, let toMinutes):
            guard let idx = plan.days.firstIndex(where: { $0.id == id }) else { return }
            plan.days[idx].durationMinutes = toMinutes

        case .addSession(let date, let kind, let title, let routineId, let sport, let note):
            let target = cal.startOfDay(for: date)
            if let idx = plan.days.firstIndex(where: { cal.isDate($0.date, inSameDayAs: target) }) {
                plan.days[idx].kind = kind
                plan.days[idx].title = title
                plan.days[idx].routineId = (kind == .lift) ? routineId : nil
                if kind == .sport {
                    plan.days[idx].sport = sport
                    plan.days[idx].notes = note
                } else {
                    plan.days[idx].sport = nil
                    plan.days[idx].notes = nil
                }
            }

        case .removeSession(let id):
            guard let idx = plan.days.firstIndex(where: { $0.id == id }) else { return }
            plan.days[idx].kind = .rest
            plan.days[idx].title = "Rest"
            plan.days[idx].routineId = nil
            plan.days[idx].sport = nil
            plan.days[idx].durationMinutes = nil
        }
    }

    // MARK: - Drag-and-drop swap (my phase 11c)
    //
    // Direct (no preview) swap via paired dayOverrides. Used by drag-and-drop
    // on the Week tab and by the WeekDayEditSheet "Move workout to…" picker.
    // Goes through the planner regeneration path so taper/buffer/recovery
    // rules re-apply against the new arrangement.

    /// Swap two days' kinds (and routine ids / sports) via paired dayOverrides.
    /// No-op when source == target or when either date isn't in the current plan.
    func swap(sourceDate: Date,
              targetDate: Date,
              memory: TrainingMemory,
              today: Date = Date()) {
        let cal = Calendar.current
        guard !cal.isDate(sourceDate, inSameDayAs: targetDate) else { return }
        guard let plan,
              let sourcePlan = plan.days.first(where: { cal.isDate($0.date, inSameDayAs: sourceDate) }),
              let targetPlan = plan.days.first(where: { cal.isDate($0.date, inSameDayAs: targetDate) })
        else { return }

        let sourceOverride = DayKindOverride.from(plan: sourcePlan)
        let targetOverride = DayKindOverride.from(plan: targetPlan)
        // A plan saved without lift indices (a test seed, or any day the
        // planner did not stamp) falls back to the day's position among the
        // week's lifts, which is how the planner assigns indices to an
        // unmoved week.
        let liftDays = plan.days.filter { $0.kind == .lift }.sorted { $0.date < $1.date }
        func keptIndex(_ day: DayPlan) -> Int? {
            guard day.kind == .lift else { return nil }
            return day.liftIndex ?? liftDays.firstIndex { cal.isDate($0.date, inSameDayAs: day.date) }
        }

        // A lift attendance placement moved leaves its weak day at rest. The
        // pins below stop that move from replaying, so the weak day is pinned
        // too, or the rebuild can set a lift on it again (user model 2.11).
        func day(on date: Date) -> DayPlan? {
            plan.days.first { cal.isDate($0.date, inSameDayAs: date) }
        }
        let dragged = [sourceDate, targetDate]

        // A saved workout goes with its day (user model 2.15). One that moved
        // by itself still has its entry on the missed day, which the plan
        // shows at rest, so look there too.
        func savedDates(of day: DayPlan) -> [Date] {
            guard day.kind == .lift else { return [] }
            let missed = missedWorkouts.filter { entry in
                guard let auto = entry.auto, auto.movedDayId == day.id, auto.undoneAt == nil,
                      case .reshuffledTo = entry.resolution else { return false }
                return plan.days.contains { cal.isDate($0.date, inSameDayAs: entry.date) && $0.kind == .rest }
            }.map(\.date)
            return ([day.date] + missed).filter { overrides.customRoutineId(for: $0, calendar: cal) != nil }
        }
        // It turns the day it lands on into a lift, so it stays off events and
        // days off.
        func takesSaved(_ day: DayPlan) -> Bool {
            day.kind == .lift
                || (overrides.events(on: day.date, calendar: cal).isEmpty
                    && !overrides.unavailableDays.contains(Weekday.from(date: day.date, calendar: cal)))
        }
        let savedToTarget = takesSaved(targetPlan) ? savedDates(of: sourcePlan) : []
        let savedToSource = takesSaved(sourcePlan) ? savedDates(of: targetPlan) : []
        let vacated = savedToTarget + savedToSource

        // A missed lift that moved by itself leaves its missed day at rest the
        // same way (user model 2.12). A lift moved twice keeps one id, so both
        // missed days match. A lift the user pinned on the missed day is the
        // one that moved, so its pin gives way to rest.
        let missedDays = missedWorkouts.filter { entry in
            guard let auto = entry.auto, let movedDayId = auto.movedDayId, auto.undoneAt == nil,
                  case .reshuffledTo = entry.resolution,
                  [sourcePlan, targetPlan].contains(where: { $0.id == movedDayId && $0.kind == .lift }),
                  !dragged.contains(where: { cal.isDate($0, inSameDayAs: entry.date) }),
                  day(on: entry.date)?.kind == .rest else { return false }
            var others = overrides
            if others.override(on: entry.date, calendar: cal)?.asKind == .lift {
                others.dayOverrides = others.dayOverrides.filter { !cal.isDate($0.key, inSameDayAs: entry.date) }
            }
            if vacated.contains(where: { cal.isDate($0, inSameDayAs: entry.date) }) {
                others.setSavedWorkout(nil, for: entry.date, calendar: cal)
            }
            return !others.hasAnythingFor(date: entry.date, calendar: cal)
        }.map(\.date)
        let weakDays = (plan.attendanceMoves ?? []).filter { move in
            let leftByDrag = dragged.contains { cal.isDate($0, inSameDayAs: move.to) }
                && day(on: move.to)?.kind == .lift
            let leftByMiss = missedDays.contains { cal.isDate($0, inSameDayAs: move.to) }
            return (leftByDrag || leftByMiss)
                && !dragged.contains { cal.isDate($0, inSameDayAs: move.from) }
                && day(on: move.from)?.kind == .rest
                && !overrides.hasAnythingFor(date: move.from, calendar: cal)
        }.map(\.from)

        updateOverrides(memory: memory, today: today) { o in
            for date in weakDays + missedDays {
                o.dayOverrides[cal.startOfDay(for: date)] = .rest
                o.setKeptLiftIndex(nil, for: date, calendar: cal)
            }
            o.dayOverrides[cal.startOfDay(for: sourceDate)] = targetOverride
            o.dayOverrides[cal.startOfDay(for: targetDate)] = sourceOverride
            // Each side keeps the session it carried; a day that is no longer
            // a lift drops any index it held.
            o.setKeptLiftIndex(keptIndex(targetPlan), for: sourceDate, calendar: cal)
            o.setKeptLiftIndex(keptIndex(sourcePlan), for: targetDate, calendar: cal)
            let forTarget = savedToTarget.first.flatMap { o.savedWorkout(on: $0, calendar: cal) }
            let forSource = savedToSource.first.flatMap { o.savedWorkout(on: $0, calendar: cal) }
            for date in vacated { o.setSavedWorkout(nil, for: date, calendar: cal) }
            if let forTarget { o.setSavedWorkout(forTarget, for: targetDate, calendar: cal) }
            if let forSource { o.setSavedWorkout(forSource, for: sourceDate, calendar: cal) }
            // Every day nobody dragged keeps its kind (user model 2.14).
            o.heldDeal = plan.deal.map { deal in
                var held = deal
                held.liftCount = o.liftCount(with: deal, on: plan.days.map(\.date), calendar: cal)
                return held
            }
        }
        lastMove = MoveReceipt(title: sourcePlan.title, from: sourceDate, to: targetDate)
    }

    /// "Re-plan week" from the move banner: keep the moved days' kinds but let
    /// the planner choose their sessions, and the other days, again.
    func replanAfterMove(memory: TrainingMemory, today: Date = Date()) {
        guard let move = lastMove else { return }
        lastMove = nil
        updateOverrides(memory: memory, today: today) { o in
            o.setKeptLiftIndex(nil, for: move.from)
            o.setKeptLiftIndex(nil, for: move.to)
            o.heldDeal = nil
        }
    }

    // MARK: - Drift detection

    /// True when the persisted plan was generated from inputs that no longer
    /// match the current memory — phase 12 weekly check-in will read this.
    func needsRegeneration(for memory: TrainingMemory, today: Date = Date()) -> Bool {
        guard let plan else { return true }
        if !planCoversCurrentWeek(today: today) { return true }
        return plan.inputsHash != memory.planInputsHash
    }

    /// Whether the active plan belongs to the training week `today` falls in.
    ///
    /// This had no date term at all, which is the whole of T1-1: nothing in the
    /// app regenerated on a date change. The three callers of `generate` are
    /// the Week tab's empty-state button, the end of onboarding, and the
    /// memory-drift subscription, and an unchanged profile means the drift
    /// subscription never fires. `captureRolloverIfNeeded` snapshots the
    /// outgoing week without replacing it, so on the Monday after a quiet week
    /// `plan` still held last week's dates, `WeekPlan.today()` returned nil,
    /// the upper-1 fallback is gated on `plan == nil`, and TodayScreen's Start
    /// button sat disabled with nothing on screen explaining why.
    func planCoversCurrentWeek(today: Date = Date()) -> Bool {
        guard let first = plan?.days.first?.date else { return false }
        return Calendar.current.isDate(first.startOfTrainingWeek(),
                                       inSameDayAs: today.startOfTrainingWeek())
    }

    /// Foreground hook: install a staged week if one is due, and regenerate
    /// when the active plan has aged out of the current week.
    ///
    /// Ordering matters and mirrors `init`: snapshot the outgoing week, then
    /// prefer a plan the Weekly Check-In already staged (it carries the user's
    /// answers), and only fall back to generating a fresh one. Nothing is lost
    /// when it does — `captureRolloverIfNeeded` has already written the old
    /// week into `pastPlans`.
    ///
    /// Skipped mid-session so a day rollover during a workout cannot reroll the
    /// template under the user.
    func refreshForCurrentWeek(memory: TrainingMemory, today: Date = Date()) {
        guard memory.onboardedAt != nil else { return }
        guard sessionStore?.active == nil else { return }
        captureRolloverIfNeeded(today: today)
        refreshLiftTrendPredictions(now: today, freeze: true)
        refreshStrengthFit(now: today)
        promotePendingIfDue(today: today)
        // A store that lived through the rollover still holds last week's
        // overrides. Start the new week clean, as init does on a relaunch.
        let thisWeek = today.startOfTrainingWeek()
        if !Calendar.current.isDate(overrides.weekStart, inSameDayAs: thisWeek) {
            overrides = WeekOverrides(weekStart: thisWeek)
            saveOverrides()
        }
        guard !planCoversCurrentWeek(today: today) else { return }
        _ = generate(from: memory, today: today)
    }

    // MARK: - Targeted regeneration (Phase 15c)
    //

    /// Which constraint blocked `consolidateWeek` from applying. Threaded to
    /// the Today no-op alert so the user sees why the week couldn't absorb
    /// the missed work.
    enum ConsolidationDecline {
        /// The 1/week consolidation budget is already spent.
        case weeklyCapMet
        /// Fewer than 2 future unprotected lift days — nothing to merge down.
        case notEnoughLiftDays
        /// A remaining day's focus couldn't be recovered, so merging would
        /// risk dropping coverage.
        case unrecoverableFocus
    }

    /// D3 — consolidate the remaining week onto fewer lift days after a missed
    /// workout the reshuffle engine couldn't place (gated upstream by
    /// `MissedWorkoutAutopilot.shouldOfferConsolidation`). Returns true when
    /// it applied. Thin wrapper over `consolidateWeekDetailed` for callers
    /// that don't need the no-op reason.
    @discardableResult
    func consolidateWeek(memory: TrainingMemory,
                         today: Date = Date(),
                         calendar: Calendar = .current) -> Bool {
        consolidateWeekDetailed(memory: memory, today: today, calendar: calendar) == nil
    }

    /// Drops one future lift day and grafts its focus onto a survivor: the
    /// today-onward lift days are re-planned to N-1 via `WeekConsolidator`,
    /// each survivor is regenerated as a (possibly merged) workout via
    /// `WorkoutGenerator.generateConsolidated`, and the surplus day drops to
    /// rest. Direct-mutation + savePlan, mirroring `consolidateWeek` (the
    /// `PlanEdit` seam has no set-workout op). Gated by the 1/week cap.
    /// Returns nil when it applied, else the constraint that blocked it.
    func consolidateWeekDetailed(memory: TrainingMemory,
                                 today: Date = Date(),
                                 calendar: Calendar = .current) -> ConsolidationDecline? {
        guard midWeekConsolidationCount < Self.weeklyConsolidationCap else { return .weeklyCapMet }
        guard var plan = plan else { return .notEnoughLiftDays }
        let todayStart = calendar.startOfDay(for: today)

        // Future lift days (today onward, unprotected), in date order.
        let futureLiftIdx = plan.days.indices
            .filter { plan.days[$0].kind == .lift
                && calendar.startOfDay(for: plan.days[$0].date) >= todayStart
                && !plan.days[$0].protected }
            .sorted { plan.days[$0].date < plan.days[$1].date }
        guard futureLiftIdx.count >= 2 else { return .notEnoughLiftDays }   // need ≥2 to drop one

        // Recover each day's actual focus (persisted on the workout). Bail if
        // any is missing — re-deriving would risk era-splitPreference drift.
        let focuses = futureLiftIdx.compactMap { plan.days[$0].generatedWorkout?.focus }
        guard focuses.count == futureLiftIdx.count else { return .unrecoverableFocus }

        let target = futureLiftIdx.count - 1
        let consolidated = WeekConsolidator.consolidate(focuses, to: target)
        guard consolidated.count == target else { return .unrecoverableFocus }

        let profile = DemographicProfile.from(memory)
        let recentIds = recentPicks?.recentlyPickedIds() ?? []
        let context = buildGeneratorContext(memory: memory, today: today)

        // First `target` future lift days take the (merged) consolidated workouts.
        for (i, cday) in consolidated.enumerated() {
            let dayIdx = futureLiftIdx[i]
            let seed = "\(memory.planInputsHash)-consolidate-\(i)"
            let workout = WorkoutGenerator.generateConsolidated(
                cday, liftIndex: i, totalLifts: target, memory: memory,
                profile: profile, hashSeed: seed, recentlyPicked: recentIds,
                context: context, date: plan.days[dayIdx].date)
            plan.days[dayIdx].generatedWorkout = workout
            plan.days[dayIdx].title = workout.title
            plan.days[dayIdx].routineId = nil
            plan.days[dayIdx].generatedReason = workout.provenance
        }
        // Surplus future lift day(s) → rest.
        for j in target..<futureLiftIdx.count {
            let dayIdx = futureLiftIdx[j]
            plan.days[dayIdx].kind = .rest
            plan.days[dayIdx].generatedWorkout = nil
            plan.days[dayIdx].title = "Rest"
            plan.days[dayIdx].routineId = nil
            plan.days[dayIdx].generatedReason = nil
        }

        self.plan = plan
        savePlan()
        midWeekConsolidationCount += 1
        saveConsolidationCount(now: today)
        return nil
    }

    /// One-shot schema migration for users upgrading from build ≤35 whose
    /// saved plan was composed by the old routine-picker (DayPlan has
    /// `routineId` set but no `generatedWorkout`). The new planner generates
    /// workouts exercise-by-exercise; without this migration, those users
    /// would keep seeing the bundled routine that was picked under the old
    /// schema (often a sport-themed routine like "Basketball Vertical Jump
    /// Development" that has nothing to do with their actual sport
    /// selection — the old picker matched by goal only).
    ///
    /// Also rebuilds a plan whose `plannerVersion` is below `Planner.version`,
    /// so a planner fix reaches weeks that were saved before the update.
    ///
    /// Triggers when ANY lift day in the current plan lacks a
    /// generatedWorkout. No-op for fresh installs, post-migration plans,
    /// and rest-only weeks. User-pinned routines via dayOverrides survive
    /// because overrides live in WeekOverrides, not the WeekPlan.
    func migrateIfStale(memory: TrainingMemory, today: Date = Date()) {
        guard let plan = plan else { return }
        let needsLegacyRegen = plan.days.contains { day in
            day.kind == .lift && day.generatedWorkout == nil
        }
        // Plans built before build 78 used a rolling 7-days-starting-today
        // window. Detect those by checking whether day[0] is the Monday of
        // its own week, and regen to a Mon→Sun calendar week.
        let firstDate = plan.days.first?.date
        let needsCalendarWeekRegen: Bool = {
            guard let firstDate else { return false }
            var cal = Calendar.current
            cal.firstWeekday = 2
            let monday = firstDate.startOfTrainingWeek(calendar: cal)
            return !cal.isDate(firstDate, inSameDayAs: monday)
        }()
        // A plan built by an older planner (or before the stamp existed)
        // still shows whatever that code produced. Overrides live outside the
        // plan, so moves and tone survive the rebuild. Never under an active
        // session, same rule as the memory-drift regen.
        let needsPlannerRegen = (plan.plannerVersion.map { $0 < Planner.version } ?? true)
            && sessionStore?.active == nil
        guard needsLegacyRegen || needsCalendarWeekRegen || needsPlannerRegen else { return }
        generate(from: memory, today: today)
    }

    /// Rebuild today's and later lift days whose recovery stamp
    /// (`GeneratedWorkout.soreAreas` + `blockedAreas`) no longer matches what
    /// their date calls for (`MuscleRecovery.status`): a session just saved,
    /// a check-in just saved, or a muscle that has since recovered. One day at
    /// a time by direct mutation, never a full `generate`, which would rotate
    /// every day through `recentPicks`. Each day keeps its lift index, so it
    /// stays the same session. Skips past days, saved-workout days and any
    /// active session.
    func applyRecovery(memory: TrainingMemory, today: Date = Date()) {
        guard var plan = plan, sessionStore?.active == nil else { return }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: today)
        let liftIdx = plan.days.indices.filter { plan.days[$0].kind == .lift }
        let profile = DemographicProfile.from(memory)
        let recentIds = recentPicks?.recentlyPickedIds() ?? []
        var context: GeneratorContext?
        var changed = false
        for (n, idx) in liftIdx.enumerated() {
            let day = plan.days[idx]
            guard cal.startOfDay(for: day.date) >= todayStart,
                  let existing = day.generatedWorkout,
                  day.routineId == nil,
                  overrides.customRoutineId(for: day.date) == nil
            else { continue }
            if context == nil { context = buildGeneratorContext(memory: memory, today: today) }
            let ctx = context ?? .empty
            let wanted = MuscleRecovery.status(on: day.date, exposures: ctx.muscleExposures,
                                               soreness: memory.soreness,
                                               feedback: memory.feedback, now: today)
            guard Set(existing.soreAreas ?? []) != wanted.eased
                    || Set(existing.blockedAreas ?? []) != wanted.blocked
                    || (existing.easedForLowEnergy ?? false) != wanted.lowEnergy
                    || existing.timeBudgetMinutes != wanted.timeBudget else { continue }
            // The day's own picks are not "recent" to itself, so only the
            // unrecovered movements give way.
            let workout = WorkoutGenerator.generateLift(
                liftIndex: day.liftIndex ?? n,
                totalLifts: liftIdx.count,
                memory: memory,
                profile: profile,
                hashSeed: memory.planInputsHash,
                recentlyPicked: recentIds.subtracting(existing.exercises.map(\.exerciseId)),
                context: ctx,
                date: day.date
            )
            plan.days[idx].generatedWorkout = workout
            plan.days[idx].title = workout.title
            changed = true
        }
        guard changed else { return }
        self.plan = plan
        savePlan()
    }
}

/// One workout move, kept just long enough for the Week tab to offer
/// "Re-plan week" instead.
struct MoveReceipt: Equatable {
    var title: String
    var from: Date
    var to: Date
    /// Set when the move came from an off-plan session that covered the
    /// `to` day's workout (`takeOverCoveredDay`): that workout's title.
    var coveredTitle: String? = nil
}
