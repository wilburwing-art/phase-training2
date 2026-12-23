// AthleteState.swift — the season-aware generator's input, assembled (not
// persisted) from the live `TrainingMemory` + the derived `DemographicProfile`.
//
// SPEC §2 defines `AthleteState` as a fresh struct; here it is an ADAPTER so we
// reuse the app's existing derivations instead of duplicating them:
//   - equipment / injury contraindication / difficulty / environment come from
//     `DemographicProfile.from(memory)` (which already bridges the Equipment
//     enum → coach.db slugs and resolves injury → contraindicated exercise ids).
//   - season comes from `memory.seasonForPlanner`; the objective date from
//     `memory.peakDate`; recent picks are threaded in by the caller
//     (`RecentPicksStore.recentlyPickedIds`) so the generator stays pure.

import Foundation

extension ExperienceLevel {
    /// Ordering for `sport_movements.min_experience` gating
    /// (SPEC `Experience{novice,intermediate,advanced}`; beginner ↔ novice).
    var seasonRank: Int {
        switch self {
        case .beginner:     return 0
        case .intermediate: return 1
        case .advanced:     return 2
        }
    }

    /// Parse a seed `min_experience` token ("novice"/"intermediate"/"advanced").
    static func seasonRank(forSeedToken token: String) -> Int {
        switch token.lowercased() {
        case "novice", "beginner": return 0
        case "intermediate":       return 1
        case "advanced":           return 2
        default:                   return 0
        }
    }
}

struct AthleteState: Equatable {
    let sportSlug: String
    let variant: SportVariant
    let experience: ExperienceLevel
    let season: SeasonPhase

    /// coach.db equipment slugs the athlete can use (any-of per movement,
    /// SPEC §5). Sourced from `DemographicProfile.allowedEquipmentSlugs`.
    let availableEquipmentSlugs: Set<String>
    let sessionsPerWeek: Int
    /// The user's declared session length (`TrainingMemory.sessionMinutes`).
    /// T2-7: `targetMovementCount` sized sessions purely from the phase rule's
    /// own band, so a user who said "30 minutes" and one who said "90" got the
    /// SAME ~63-minute off-season session. Defaulted so tests/previews that
    /// build a state by hand keep the prior behavior.
    var preferredSessionMinutes: Int? = nil

    /// Age in years from onboarding, nil when not given. Read by
    /// `SetScheme.adjusted` (rest, effort and explosive volume at 60+).
    var age: Int? = nil

    /// Readiness in [0, 1] from `GeneratorContext`, or nil when the context
    /// had no real data (`hasReadinessData == false`). The neutral 0.5
    /// sentinel must never arrive here as a number; nil is the only "no data"
    /// value, so the engine cannot mistake it for low readiness.
    ///
    /// T2-10: this scaling existed only in the custom-routine
    /// re-prescription and neither live generator read it, so the soreness
    /// check-in and the readiness signal changed nothing a user was served.
    var readinessScore: Double? = nil

    /// Set for `.eventPrep` (a trip / objective); drives the taper countdown
    /// via `MesocycleProgression.status`. nil ⇒ no peak.
    let targetObjectiveDate: Date?
    /// A date in the training week the countdown to `targetObjectiveDate` is
    /// read for (`TrainingMemory.planClock`), nil for this week.
    var planClock: Date? = nil
    /// 1-indexed week inside the current phase. Seeds only; the deload
    /// comes from `arc`.
    let weekNumber: Int
    /// This week's place in the planner's arc (`GeneratorContext.arcPosition`).
    /// nil ⇒ no deload, no ramp week.
    var arc: MesocycleProgression.ArcPosition? = nil
    /// A deload session keeps the sets it has before the cut, for counting a
    /// week the way its generated days are balanced (`SlotWeek`).
    var keepsFullSets = false

    /// Exercise ids picked in the recent window — deprioritized for rotation
    /// (SPEC `recentMovementIDs`). Threaded in by the caller; [] in eval.
    let recentMovementIDs: Set<Int>

    /// Exercise ids this session served last week, in the order served
    /// (`GeneratorContext.weekBeforeLiftIds`). A deload week ranks them
    /// first; [] skips that ranking.
    var weekBeforeMovementIDs: [Int] = []

    /// Per-movement preference from swaps and "recommend more / less"
    /// (`TrainingMemory.exerciseAffinities`), keyed by LOWERCASED exercise name.
    /// Positive breaks ties inside the recency tier; <= `affinitySinkThreshold`
    /// sinks a movement below every recent one. Defaulted empty so hand-built
    /// states (tests, eval) keep today's selection exactly. Deliberately not in
    /// `planInputsHash`: a swap biases the NEXT generation without rebuilding
    /// the current week.
    var exerciseAffinities: [String: Int] = [:]

    /// Lowercased movement names that train the lifts of the athlete's goals
    /// (`TrainingMemory.userGoals` -> `GoalTemplate.liftNames`). On a
    /// complement day one of these ranks ahead of another movement serving
    /// the same demand, just above the affinity tiebreak. Defaulted empty so
    /// hand-built states keep today's selection. Not in `planInputsHash`: a
    /// new goal biases the next generation without rebuilding the week.
    var goalLiftNames: Set<String> = []

    /// Affinity at or below which a movement is treated as rejected.
    static let affinitySinkThreshold = -2

    /// Muscle areas (MuscleBucket slugs) on this session's date, from
    /// `MuscleRecovery.status`. A movement whose primary muscle is blocked is
    /// dropped from the pool; one whose primary muscle is eased ranks below
    /// the rest of its demand and caps at RPE 7. Defaulted empty so
    /// hand-built states keep today's selection.
    var easedBuckets: Set<String> = []
    /// What the athlete trains for (`TrainingMemory.currentFocus`): re-bands
    /// strength demands in `prescribe`.
    var goal: TrainingGoal = .sportPerformance
    var blockedBuckets: Set<String> = []

    func affinity(for movementName: String) -> Int {
        exerciseAffinities[movementName.lowercased()] ?? 0
    }

    /// Lowercased name fragments from `TrainingMemory.dislikes` ("Don't
    /// recommend again" + the Profile avoid-list). A movement whose name
    /// contains any fragment is dropped from the pool outright, the same
    /// substring test `DislikesEditorSheet.matchCount` shows the user. Before
    /// this the season engine never read `dislikes` at all, so the row did
    /// nothing to the plan. Defaulted empty so hand-built states keep today's
    /// selection.
    var dislikedNameKeywords: [String] = []

    func isDisliked(_ movementName: String) -> Bool {
        guard !dislikedNameKeywords.isEmpty else { return false }
        let lower = movementName.lowercased()
        return dislikedNameKeywords.contains { lower.contains($0) }
    }

    /// Exercise ids contraindicated by the athlete's injuries (already resolved
    /// by `DemographicProfile`) — subtracted from every pool.
    var contraindicatedExerciseIDs: Set<Int>
    /// Demands a flagged injury zeroes; their weight is redistributed to
    /// antagonist/prehab (SPEC §5 `applyInjuryRedistribution`). Empty for
    /// skiing M1 (mechanism encoded; the finger-injury case is M3/climbing).
    let flaggedDemands: Set<Demand>

    /// The full derived profile, kept for the selection filters the generator
    /// shares with the legacy path (difficulties, environments, exclusions).
    let profile: DemographicProfile

    // MARK: - Adapter

    /// Build from live memory. `recentMovementIDs`/`weekNumber` are threaded
    /// by the caller so the generator is deterministic and pure.
    static func from(
        _ memory: TrainingMemory,
        variant: SportVariant = .inbounds,
        weekNumber: Int = 1,
        recentMovementIDs: Set<Int> = [],
        readiness: Double? = nil,
        recovery: RecoveryStatus = .none
    ) -> AthleteState {
        let profile = DemographicProfile.from(memory)
        var state = AthleteState(
            sportSlug: memory.primarySport?.slug ?? "general-fitness",
            variant: variant,
            experience: memory.experience,
            season: memory.seasonForPlanner,
            availableEquipmentSlugs: profile.allowedEquipmentSlugs,
            sessionsPerWeek: memory.liftDaysPerWeek,
            preferredSessionMinutes: memory.sessionMinutes,
            readinessScore: readiness,
            targetObjectiveDate: memory.peakDate,
            weekNumber: weekNumber,
            recentMovementIDs: recentMovementIDs,
            exerciseAffinities: lowercasedAffinities(memory.exerciseAffinities),
            dislikedNameKeywords: dislikedKeywords(memory.dislikes),
            contraindicatedExerciseIDs: profile.excludedExerciseIds,
            flaggedDemands: [],
            profile: profile
        )
        state.goal = memory.currentFocus
        state.goalLiftNames = memory.userGoals.reduce(into: Set<String>()) {
            $0.formUnion($1.template.liftNames)
        }
        state.age = memory.age
        state.planClock = memory.planClock
        state.easedBuckets = recovery.eased
        state.blockedBuckets = recovery.blocked
        return state
    }

    /// Fold case so "Goblet Squat" and "goblet squat" written by different
    /// surfaces count as one exercise.
    static func lowercasedAffinities(_ raw: [String: Int]) -> [String: Int] {
        var out: [String: Int] = [:]
        for (name, score) in raw where score != 0 {
            out[name.lowercased(), default: 0] += score
        }
        return out
    }

    /// Normalise the avoid-list to the fragments `isDisliked` tests: lowercased,
    /// trimmed, blanks dropped. An empty string would match every name.
    static func dislikedKeywords(_ raw: [String]) -> [String] {
        raw.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
           .filter { !$0.isEmpty }
    }
}
