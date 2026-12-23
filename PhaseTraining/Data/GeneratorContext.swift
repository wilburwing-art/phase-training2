// GeneratorContext.swift — runtime-history signals the WorkoutGenerator
// can use to make context-aware picks.
//
// Until build 66 the generator was blind to logged training: it picked
// exercises off DemographicProfile + dislikes + recentlyPicked and prescribed
// sets/reps from coach.db defaults adjusted by experience + age. No idea what
// the user actually lifted, what's sore, what's been overdone or skipped.
//
// This context is the analog of `CoachContext` for the deterministic side:
// derived once from `SavedSession[]` + `SorenessEntry[]` + `FeedbackEntry[]`,
// passed into the generator, queried during slot fulfillment + prescription.
// Pure value type — no DB calls during access, so the generator stays fast.
//
// `from(...)` IS allowed to hit `CoachDatabase` (to resolve exercise names →
// patterns / muscles), since it runs once per workout-build, not once per
// slot. The signals it produces are plain Swift collections.

import Foundation

struct GeneratorContext: Equatable {

    /// Most recent completed top-set per exercise NAME (lowercased). Used by
    /// the prescription to emit a progressive-overload target weight in
    /// `GeneratedExercise.notes`.
    var priorBest: [String: PriorBest]

    /// Most recent completed attempt per exercise NAME (lowercased): what the
    /// user actually did LAST session at their working weight, against what
    /// was asked. `priorBest` answers "how strong are they"; this answers "did
    /// the last dose land". The progression step reads both (T2-9): it used
    /// to add 2.5% from the all-time best unconditionally, with no branch for
    /// missed reps, so a user grinding a stalled lift was told to add weight
    /// every week.
    var lastAttempt: [String: LastAttempt] = [:]

    /// PR 10B — per-exercise completion history, newest-first, for the
    /// autoregulation engine. Each entry records what fraction of the
    /// asked sets landed and whether target reps were reached. Built for
    /// the same 4-week window as the other history signals.
    var attemptHistory: [String: [AutoregulationEngine.Attempt]] = [:]

    /// The lifter's usual jump between working weights, in lb, per exercise
    /// (`HistoryProfile.ExerciseProfile.typicalStepLb`, `ExerciseKey`-keyed).
    /// `LoadRule` snaps the plan note's load to it.
    var loadStepLb: [String: Double] = [:]

    /// Lowercased body areas the user has reported sore or painful in the
    /// last 7 days. Slot pick excludes exercises whose primary muscle group
    /// label overlaps with this set.
    var recentSoreAreas: Set<String>

    /// Lowercased exercise names whose best estimated 1RM hasn't improved
    /// in 4+ weeks (using the StrengthStandards.epley1RM math). When the
    /// generator would otherwise pick one of these for a primary slot, it
    /// prefers a substitute from `exercise_substitutions`.
    var stagnantExercises: Set<String>

    /// Per-exercise affinity score keyed by exercise name (mirrors
    /// `TrainingMemory.exerciseAffinities`). Positive = the user has asked for /
    /// swapped toward this exercise; negative = swapped away from / "recommend
    /// less". The slot picker weights candidates by this score so preferred
    /// exercises are picked more often and strongly-demoted ones sink. Empty =
    /// no preference, no effect.
    var exerciseAffinities: [String: Int] = [:]

    /// Phase 2 readiness signal (0.0 = fully detrained → 0.5 = neutral / no
    /// data → 1.0 = high training state). Computed from native sessions +
    /// imported workouts + sport logs over a 28-day window. Drives volume,
    /// RPE cap, and recommended-days floor SILENTLY in the generator — does
    /// NOT affect movement competency (that's `ExperienceLevel`).
    var readinessScore: Double = 0.5

    /// Per-axis breakdown of `readinessScore` — surfaced only in debug
    /// builds. Generator never reads this; included so the Settings →
    /// Health & Imports screen can render it diagnostically.
    var readinessBreakdown: ReadinessBreakdown = ReadinessSignal.neutral.breakdown

    /// True when readiness came from real data (the caller had at least one
    /// session/workout/sportLog in the window). When false, the generator
    /// SKIPS readiness-based scaling entirely — explicit anti-pattern: the
    /// neutral 0.5 sentinel must not be mistaken for "low real readiness".
    var hasReadinessData: Bool = false

    /// Muscle loads of the sessions logged in the last `exposureWindowDays`,
    /// for the recovery gate (`MuscleRecovery.status`). Resolved once here so
    /// each generated day does not go back to coach.db.
    var muscleExposures: [MuscleFreshness.Exposure] = []

    /// `stableTemplateId` of every written (authored) sport day in this
    /// week's plan and the week before's. A written sport day eases, and does
    /// not block, a muscle whose only unrecovered load came from these
    /// (`MuscleRecovery.writtenDayStatus`, 11e 1.33).
    var writtenTemplateIds: Set<String> = []

    /// Longest any load can stay unrecovered (60h × 1.75) is under five days.
    static let exposureWindowDays = 7.0

    /// Exercise ids each lift session served last week, keyed by lift index.
    /// A deload week ranks its session's ids first, so it lands on the
    /// session the athlete was served after rotation (11e 1.14). Empty when
    /// no snapshot of the week before exists.
    var weekBeforeLiftIds: [Int: [Int]] = [:]
    /// The sets of those movements before any cut, by lift index and exercise
    /// id. A generated deload day is cut from these (`SlotWeek`).
    var weekBeforeLiftSets: [Int: [Int: Int]] = [:]

    /// This week's place in the planner's arc (`PlanStore.arcPosition`).
    /// The season engine's deload, ramp week and anchor seeds read it. nil
    /// when the store has no session history wired (tests, previews).
    var arcPosition: MesocycleProgression.ArcPosition? = nil

    /// Template ids of `plan`'s written sport days: lift days serving an
    /// authored routine.
    static func writtenTemplateIds(of plan: WeekPlan) -> Set<String> {
        Set(plan.days.compactMap { day -> String? in
            guard day.kind == .lift, let w = day.generatedWorkout,
                  w.authoredRoutineId != nil else { return nil }
            return w.stableTemplateId
        })
    }

    /// The lift sessions of `plan`, keyed by lift index (date order when a
    /// day carries none), each with its movements in the order served.
    static func liftIds(of plan: WeekPlan) -> [Int: [Int]] {
        lifts(of: plan).mapValues { $0.exercises.map(\.exerciseId) }
    }

    /// The same sessions, each movement with its sets before any cut.
    static func liftSets(of plan: WeekPlan) -> [Int: [Int: Int]] {
        lifts(of: plan).mapValues(uncutSets)
    }

    static func uncutSets(of workout: GeneratedWorkout) -> [Int: Int] {
        Dictionary(workout.exercises.map { ($0.exerciseId, $0.uncutSets ?? $0.sets) }, uniquingKeysWith: { first, _ in first })
    }

    private static func lifts(of plan: WeekPlan) -> [Int: GeneratedWorkout] {
        let lifts = plan.days.filter { $0.kind == .lift && $0.generatedWorkout != nil }
            .sorted { $0.date < $1.date }
        var out: [Int: GeneratedWorkout] = [:]
        for (i, d) in lifts.enumerated() { out[d.liftIndex ?? i] = d.generatedWorkout }
        return out
    }

    static let empty = GeneratorContext(
        priorBest: [:], recentSoreAreas: [],
        stagnantExercises: [],
        readinessScore: 0.5,
        readinessBreakdown: ReadinessSignal.neutral.breakdown,
        hasReadinessData: false
    )

    var isEmpty: Bool {
        priorBest.isEmpty &&
        recentSoreAreas.isEmpty && stagnantExercises.isEmpty &&
        !hasReadinessData
    }
}

/// One row in `priorBest` — the user's best logged top-set for an exercise.
struct PriorBest: Equatable {
    let weight: Double      // lb
    let reps: Int
    let date: Date
    /// Reps in reserve on the set this stands for, when the lifter logged
    /// RIR or RPE (native or imported). Read by `ProgressionSuggestion.fromHistory`.
    var rir: Double? = nil
}

/// Keys for the per-exercise maps (`priorBest`, `lastAttempt`).
///
/// They were keyed by lowercased DISPLAY name only (03 F7). A session logged
/// as "Bench Press" and a generated row named "Barbell Bench Press" are the
/// same movement in the catalog and never found each other, so the
/// progressive-overload hint silently did not appear, and two distinct
/// exercises sharing a display name shared a load target.
///
/// Additive fix: every entry is written under the raw lowercased name (what
/// every existing reader and test expects) AND, when the catalog resolves the
/// name through shorthand/slug/alias, under a stable `id:<exerciseId>` key.
/// Readers try the id key first. Nothing that worked before changes.
enum ExerciseKey {
    static func raw(_ name: String) -> String { name.lowercased() }
    static func id(for name: String) -> String? {
        ExerciseLookupCache.shared.exercise(forName: name).map { "id:\($0.id)" }
    }
    /// Read order: canonical id, then raw name.
    static func lookup<V>(_ map: [String: V], name: String) -> V? {
        if let k = id(for: name), let v = map[k] { return v }
        return map[raw(name)]
    }
    /// Write both keys. A later exercise with the same catalog id but a
    /// different display name must not overwrite an earlier native entry,
    /// so the id key is only set when empty (newest-session-wins is decided
    /// by the caller's raw-key guard).
    static func store<V>(_ value: V, name: String, into map: inout [String: V]) {
        map[raw(name)] = value
        if let k = id(for: name), map[k] == nil { map[k] = value }
    }
}

/// The last completed session's working sets for one exercise, reduced to
/// what progression needs: at the heaviest weight lifted, how many reps
/// landed against how many were asked, and the fewest reps in any set.
struct LastAttempt: Equatable {
    let weight: Double      // lb, heaviest completed normal or failure set
    let reps: Int           // best reps at that weight
    let targetReps: Int     // what the session asked for
    let date: Date
    /// Fewest reps over every working set at any weight. A set left undone,
    /// or done with no readable reps, counts as 0. Nil when not known.
    var lowestReps: Int? = nil
}

extension LastAttempt {
    /// One session's sets reduced the way progression reads them: the
    /// heaviest done working set (`countsForStrength`) with weight and reps
    /// above zero, the best reps at that weight, and the fewest reps in any
    /// working set. `unit` is the row's unit; the weight comes back in lb.
    /// Nil when no set qualifies. The plan note
    /// (`GeneratorContext.buildLastAttempt`) and the Log pill
    /// (`ProgressionSuggestion.suggest`) both reduce through here.
    static func from(sets: [LoggedSet], unit: String, targetReps: Int, date: Date) -> LastAttempt? {
        var bestW = 0.0, bestR = 0
        for set in sets where set.done && set.countsForStrength {
            guard let w = set.weightValue, w > 0, let r = set.repsValue, r > 0 else { continue }
            if w > bestW || (w == bestW && r > bestR) { bestW = w; bestR = r }
        }
        guard bestW > 0 else { return nil }
        let lb = LoadRule.isKg(unit) ? bestW / ImportUnitCorrection.kgPerLb : bestW
        let lowest = sets.filter(\.countsForStrength).map { $0.done ? $0.repsValue ?? 0 : 0 }.min()
        return LastAttempt(weight: lb, reps: bestR, targetReps: targetReps, date: date, lowestReps: lowest)
    }
}

/// Pure decision: step up, hold, or step down, from the best-ever set and the
/// most recent attempt. Free of DB and view state so it is testable as a
/// table. Conservative on purpose: it only HOLDS or STEPS DOWN when the last
/// attempt was at or above the best-ever weight and fell short, so a light
/// day, a travel day or a deload can never trigger a step-down from the
/// all-time best.
enum ProgressionDecision: Equatable {
    case stepUp, hold, stepDown

    static func decide(prior: PriorBest, last: LastAttempt?) -> ProgressionDecision {
        guard let last, last.targetReps > 0 else { return .stepUp }
        guard last.weight >= prior.weight - 0.01 else { return .stepUp }
        if last.reps >= last.targetReps { return .stepUp }
        if last.reps >= last.targetReps - 1 { return .hold }
        return .stepDown
    }

    /// Multiplier on the rep-mapped load before the 2.5-lb rounding.
    var loadMultiplier: Double {
        switch self {
        case .stepUp:   return 1.025
        case .hold:     return 1.0
        case .stepDown: return 0.95
        }
    }
}

// MARK: - Builder

extension GeneratorContext {

    /// Build a context from raw stores. Pass `SessionStore.savedSessions`,
    /// `memory.soreness`, `memory.feedback`. Honors a 4-week window for
    /// pattern + volume signals, 7 days for soreness, 4 weeks since last PR
    /// for stagnation. `now` is injectable for tests.
    ///
    /// Phase 2 additions:
    /// - `importedWorkouts` — HK + (Phase 3) CSV history, unioned with
    ///   native sessions for readiness density/recency/trend.
    static func from(
        sessions: [SavedSession],
        soreness: [SorenessEntry],
        feedback: [FeedbackEntry],
        // Defaulted so the test/preview surfaces that already call .from
        // don't have to thread sport logs through. Production callers
        // (PlanStore.buildGeneratorContext) pass the real list.
        sportLogs: [SportLogEntry] = [],
        // Phase 2 — HK / CSV imports. Defaulted so existing test surfaces
        // and the LLM-refinement path (which builds its own context) don't
        // need to thread them. PlanStore.buildGeneratorContext does pass
        // the real list once HK auth is granted.
        importedWorkouts: [ImportedWorkout] = [],
        // Imported strength sets (kg), pooled with native sessions by
        // ProvenStrength. PlanStore sources this from
        // UserDatabase.allImportedSets(); rows without a catalog id are
        // ignored.
        importedSets: [ImportedSet] = [],
        // Per-exercise affinity from TrainingMemory. Defaulted so the
        // test/preview + LLM-refinement surfaces that build their own context
        // don't have to thread it; PlanStore.buildGeneratorContext passes the
        // real map so swap-derived preferences reach the slot picker.
        exerciseAffinities: [String: Int] = [:],
        now: Date = Date(),
        /// Compute the PARKED adaptive signals (recentSoreAreas,
        /// stagnantExercises, exerciseAffinities)? Defaults OFF because nothing
        /// reads them and they're the expensive half of building a context.
        /// Tests pass `true` to keep exercising the builders, which stay
        /// correct and ready for the day the engine consumes them.
        includeParkedSignals: Bool = false
    ) -> GeneratorContext {
        let cal = Calendar.current
        let weekSoreCutoff = cal.date(byAdding: .day, value: -7, to: now) ?? now

        // Readiness inputs — union native sessions + imports + hard sport
        // days. All three count equally toward density/recency/trend (the
        // signal layer doesn't distinguish strength from cardio from sport;
        // the unionized "did the user move this week" is what matters).
        let readinessEvents = buildReadinessEvents(
            sessions: sessions,
            importedWorkouts: importedWorkouts,
            sportLogs: sportLogs,
            now: now
        )
        let signal = ReadinessSignal.compute(
            events: readinessEvents,
            now: now
        )
        let hasData = !readinessEvents.isEmpty

        // T2-11 — PARKED ADAPTIVE LAYER, do not delete.
        //
        // `recentSoreAreas`, `stagnantExercises` and `exerciseAffinities` have
        // NO reader: verified by grep for `context.<field>` / `ctx.<field>`
        // across the app — zero hits, against 9 for the live
        // readinessScore / priorBest / hasReadinessData. (Careful: grepping the
        // bare field name is misleading, because TrainingMemory has its OWN
        // `exerciseAffinities` that MemoryStore.recordSwap writes and
        // PlanStore+Generation passes IN here. The memory side is live; the
        // context side is what nothing reads.)
        //
        // They belong to the adaptive layer that is built but deliberately not
        // consumed by the season engine (see the repo's direction note), so the
        // fix is to stop PAYING for them on every regen, NOT to remove them —
        // buildStagnantExercises walks 4 weeks of sessions computing Epley 1RMs
        // per exercise, and buildRecentSoreAreas resolves names through
        // CoachDatabase. `computeParkedSignals` is the single switch to flip
        // when the engine starts consuming them.
        let history = HistoryProfile.build(sessions: sessions, imported: importedSets, now: now)
        return GeneratorContext(
            priorBest: buildPriorBest(history: history, sessions: sessions),
            lastAttempt: buildLastAttempt(sessions: sessions),
            attemptHistory: buildAttemptHistory(sessions: sessions, now: now),
            loadStepLb: history.exercises.compactMapValues(\.typicalStepLb),
            recentSoreAreas: includeParkedSignals
                ? buildRecentSoreAreas(soreness: soreness, feedback: feedback, cutoff: weekSoreCutoff)
                : [],
            stagnantExercises: includeParkedSignals
                ? buildStagnantExercises(sessions: sessions, now: now)
                : [],
            exerciseAffinities: includeParkedSignals ? exerciseAffinities : [:],
            readinessScore: signal.score,
            readinessBreakdown: signal.breakdown,
            hasReadinessData: hasData,
            muscleExposures: MuscleFreshness.exposures(
                from: sessions.filter { $0.startTime >= now.addingTimeInterval(-exposureWindowDays * 86_400) })
        )
    }

    // MARK: - readiness events (Phase 2)

    /// Union native sessions + imported workouts + sport logs within the
    /// 28-day readiness window. Each contributes ONE ReadinessEvent per
    /// distinct calendar day so the same date hit by both a native session
    /// AND an HK record (the user logged in-app AND HK detected it from
    /// the watch) doesn't double-count.
    ///
    /// Internal (not private) since 2a: `Counterfactual` projects planned days
    /// on top of exactly these events, so its baseline matches the live score.
    static func buildReadinessEvents(
        sessions: [SavedSession],
        importedWorkouts: [ImportedWorkout],
        sportLogs: [SportLogEntry],
        now: Date
    ) -> [ReadinessEvent] {
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        let cal = Calendar.current

        // Native sessions: use startTime as-is.
        var byDay: [Date: ReadinessEvent] = [:]
        for s in sessions where s.startTime >= cutoff {
            let day = cal.startOfDay(for: s.startTime)
            // Prefer the earliest event on that day so trend math sees the
            // session start consistently — the within-day choice doesn't
            // matter for density/recency/trend which are at day granularity.
            if byDay[day] == nil || byDay[day]!.startTime > s.startTime {
                byDay[day] = ReadinessEvent(startTime: s.startTime)
            }
        }
        // Imported workouts.
        for w in importedWorkouts where w.startTime >= cutoff {
            let day = cal.startOfDay(for: w.startTime)
            if byDay[day] == nil || byDay[day]!.startTime > w.startTime {
                byDay[day] = ReadinessEvent(startTime: w.startTime)
            }
        }
        // Sport logs feed readiness as "you've been active" — EXCEPT hard
        // sport days. The planner's recent-signal bias already treats >=3 hard
        // sport days as fatigue (it trims a lift day), so counting them here
        // too would let one hard sport week BOTH cut a day AND inflate
        // readiness (keeping per-session volume high). Sport = fatigue: hard
        // days don't raise the readiness/training signal. Light/moderate sport
        // still counts as general activity.
        for log in sportLogs where log.date >= cutoff && log.intensity != .hard {
            let day = cal.startOfDay(for: log.date)
            if byDay[day] == nil || byDay[day]!.startTime > log.date {
                byDay[day] = ReadinessEvent(startTime: log.date)
            }
        }
        return Array(byDay.values)
    }

    /// Training load for `FormModel`: one event per day carrying that day's
    /// minutes, over `FormModel.windowDays`. Unlike `buildReadinessEvents`,
    /// duration is the point here, and hard sport days count (they are the
    /// fatigue the model exists to see). A workout logged in-app and also
    /// recorded to Health, or a sport log with its watch workout, is one
    /// workout seen twice, so each day takes the largest of the three
    /// sources' totals rather than their sum.
    static func buildLoadEvents(
        sessions: [SavedSession],
        importedWorkouts: [ImportedWorkout],
        sportLogs: [SportLogEntry],
        now: Date,
        calendar: Calendar = .current
    ) -> [ReadinessEvent] {
        let today = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: -FormModel.windowDays, to: today) else {
            return []
        }
        func totals(_ items: [(Date, TimeInterval)]) -> [Date: TimeInterval] {
            var out: [Date: TimeInterval] = [:]
            for (start, seconds) in items where start >= cutoff && start < now {
                out[calendar.startOfDay(for: start), default: 0] += max(seconds, 0)
            }
            return out
        }
        let sources = [
            totals(sessions.map { ($0.startTime, TimeInterval($0.duration)) }),
            totals(importedWorkouts.map { ($0.startTime, $0.duration) }),
            totals(sportLogs.map { ($0.date, TimeInterval($0.durationMinutes * 60)) }),
        ]
        var byDay: [Date: TimeInterval] = [:]
        for source in sources {
            for (day, seconds) in source { byDay[day] = max(byDay[day] ?? 0, seconds) }
        }
        return byDay.map { ReadinessEvent(startTime: $0.key, duration: $0.value) }
    }

    // MARK: - priorBest

    /// PR 10B — per-exercise completion history for autoregulation.
    /// Newest-first. One Attempt per SESSION containing the exercise:
    /// completion = done working sets / target sets for that exercise in
    /// that session; reps = best reps at the heaviest completed weight.
    /// Warmup and drop sets excluded (matching the other history builders).
    /// Window: 4 weeks, matching the other history signals.
    static func buildAttemptHistory(sessions: [SavedSession],
                                    now: Date = Date()) -> [String: [AutoregulationEngine.Attempt]] {
        let cutoff = Calendar.current.date(byAdding: .weekOfYear, value: -4, to: now) ?? now
        var perEx: [String: [(date: Date, attempt: AutoregulationEngine.Attempt)]] = [:]
        for session in sessions where session.startTime >= cutoff {
            for ex in session.exercises {
                let targetSets = max(1, ex.targetSets)
                var doneSets = 0
                var bestW = 0.0
                var bestR = 0
                for set in ex.sets where set.done && set.countsForStrength {
                    doneSets += 1
                    let w = set.weightValue ?? 0
                    let r = set.repsValue ?? 0
                    if w > bestW || (w == bestW && r > bestR) {
                        bestW = w; bestR = r
                    }
                }
                guard doneSets > 0 else { continue }
                let attempt = AutoregulationEngine.Attempt(
                    completion: min(1.0, Double(doneSets) / Double(targetSets)),
                    reps: bestR,
                    targetReps: ex.targetReps
                )
                perEx[ex.name.lowercased(), default: []]
                    .append((session.startTime, attempt))
            }
        }
        return perEx.mapValues { list in
            list.sorted { $0.date > $1.date }.map(\.attempt)
        }
    }

    static func buildLastAttempt(sessions: [SavedSession]) -> [String: LastAttempt] {
        var out: [String: LastAttempt] = [:]
        for session in sessions.sorted(by: { $0.startTime > $1.startTime }) {
            for ex in session.exercises {
                let key = ex.name.lowercased()
                guard out[key] == nil,
                      let last = LastAttempt.from(sets: ex.sets, unit: ex.unit, targetReps: ex.targetReps,
                                                  date: session.startTime) else { continue }
                ExerciseKey.store(last, name: ex.name, into: &out)
            }
        }
        return out
    }

    /// Loaded exercises: `HistoryProfile` estimates over native sessions plus
    /// imported sets, cleaned of typos and duplicates (median of the 3 most
    /// recent workouts, discounted for age).
    /// Bodyweight movements with no loaded evidence keep the reps path: the
    /// best reps of the most recent session, weight 0, which
    /// `progressiveOverloadHint` reads as "beat it by one rep".
    private static func buildPriorBest(
        history: HistoryProfile,
        sessions: [SavedSession]
    ) -> [String: PriorBest] {
        var out = history.priorBest
        for session in sessions.sorted(by: { $0.startTime > $1.startTime }) {
            for ex in session.exercises where ex.isBodyweight {
                guard ExerciseKey.lookup(out, name: ex.name) == nil else { continue }
                // Only a true bodyweight movement (unit == "bw") reads a
                // loadless set as a rep-progression signal. A 0 logged on a
                // loaded lift is missing data, not a bodyweight PR.
                let bestReps = ex.sets
                    .filter { $0.done && $0.countsForStrength && ($0.weightValue ?? 0) == 0 }
                    .compactMap(\.repsValue).max() ?? 0
                guard bestReps > 0 else { continue }
                ExerciseKey.store(PriorBest(weight: 0, reps: bestReps, date: session.startTime),
                                  name: ex.name, into: &out)
            }
        }
        return out
    }

    // MARK: - recentSoreAreas

    /// Lower-cased body-area strings the user has tagged in pre-workout
    /// soreness check-ins OR post-workout hurt-area reports within the
    /// window. Lower-case so callers can intersect with muscle-group labels
    /// case-insensitively.
    private static func buildRecentSoreAreas(
        soreness: [SorenessEntry],
        feedback: [FeedbackEntry],
        cutoff: Date
    ) -> Set<String> {
        var out: Set<String> = []
        for entry in soreness where entry.date >= cutoff {
            for area in entry.areas where MuscleBucket.sorenessPrimarySlugs.contains(area) {
                out.insert(area.lowercased())
            }
        }
        for entry in feedback where entry.date >= cutoff {
            for area in entry.hurtAreas { out.insert(area.lowercased()) }
        }
        return out
    }

    // MARK: - stagnantExercises

    /// Walk completed sets newest-first, computing the best Epley 1RM (in lb,
    /// so a kg row converts first) per exercise per session. If the best 1RM hasn't improved by ≥5 lb in 4
    /// weeks (the strength-velocity noise floor), the exercise is stagnant.
    /// We only flag exercises with ≥3 sessions in window — flagging based
    /// on a single data point is noise.
    private static func buildStagnantExercises(
        sessions: [SavedSession],
        now: Date
    ) -> Set<String> {
        let cutoff = Calendar.current.date(byAdding: .weekOfYear, value: -4, to: now) ?? now
        // For each exercise name → ordered list of (date, epley1RM).
        var perEx: [String: [(date: Date, epley: Double)]] = [:]
        for session in sessions where session.startTime >= cutoff {
            for ex in session.exercises {
                let key = ex.name.lowercased()
                var bestEpley = 0.0
                // Warmup and drop sets excluded — stagnation detection compares working
                // 1RM-equivalents over time.
                for set in ex.sets where set.done && set.countsForStrength {
                    let w = set.weightValue ?? 0
                    let r = set.repsValue ?? 0
                    guard w > 0, r > 0 else { continue }
                    let e = StrengthStandards.epley1RM(weight: w * ex.lbPerUnit, reps: r)
                    if e > bestEpley { bestEpley = e }
                }
                if bestEpley > 0 {
                    perEx[key, default: []].append((session.startTime, bestEpley))
                }
            }
        }
        var out: Set<String> = []
        for (name, points) in perEx where points.count >= 3 {
            let ordered = points.sorted { $0.date < $1.date }
            // Stagnant if max 1RM in window improved by < 5 lb from start to end.
            let first = ordered.first!.epley
            let max = ordered.map(\.epley).max() ?? first
            if max - first < 5.0 { out.insert(name) }
        }
        return out
    }

}
