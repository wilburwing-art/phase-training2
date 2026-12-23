// WorkoutGenerator.swift — composes a workout exercise-by-exercise from
// coach.db, shaped by the user's DemographicProfile + a movement-pattern
// recipe. Replaces the previous "pick one bundled routine" path for lift +
// mobility days in the planner.
//
// Bundled routines are still browsable in the routine library as inspiration
// and remain the source for explicit dayOverrides + the custom-workout
// builder. The weekly plan itself is generated.
//
// Generation is deterministic: same TrainingMemory + lift index + total
// lifts always yields the same workout. The planner's inputsHash drift
// detector still works because every id derives from (hash, slot, exercise).
//
// Algorithm:
//   1. Choose a WorkoutFocus from (liftIndex, totalLifts).
//      - 0-1 lifts → fullBodyA
//      - 2        → A / B
//      - 3        → push / pull / legs
//      - 4        → upper / lower / upper / lower
//      - 5+       → push / pull / legs / upper / lower rotation
//   2. Walk the focus's pattern slot recipe. Each slot lists 1+ alternative
//      pattern slugs; the first slug with non-empty candidate set wins.
//   3. Pick deterministically from candidates using hash + slotIndex.
//   4. Assign sets / reps / rest from coach.db defaults when present,
//      adjusted by experience + age. Heavy compound at position 1 gets
//      higher sets and longer rest; isolation at the back gets shorter.
//   5. Drop optional slots that would push estimated duration past
//      `memory.sessionMinutes - warmup buffer`.

import Foundation

enum WorkoutGenerator {

    // MARK: - Public API

    /// Generate a lift day's workout.
    ///
    /// `context` carries runtime-history signals — defaults to `.empty` so
    /// every existing caller works unchanged. When populated (build 66+)
    /// the generator emits progressive-overload weight targets, biases
    /// against recently-sore body areas, prefers under-trained patterns,
    /// and swaps stagnant canonical lifts for substitutes.
    ///
    /// `strategy` is the LLM-supplied override layer (build 68+). Defaults
    /// to `.auto` (identity — generator behaves exactly as before). When
    /// the LLM coach calls `build_workout`, it produces a strategy that
    /// flows in here and shifts the focus / pattern emphasis / intensity.
    static func generateLift(
        liftIndex: Int,
        totalLifts: Int,
        memory: TrainingMemory,
        profile: DemographicProfile,
        hashSeed: String,
        recentlyPicked: Set<Int> = [],
        context: GeneratorContext = .empty,
        strategy: GeneratorStrategy = .auto,
        adjacentSportDay: Bool = false,
        date: Date? = nil,
        /// Minutes the day was shortened to (`DayPlan.durationMinutes`). Fits
        /// the session the way a check-in time chip does.
        dayMinutes: Int? = nil,
        balancePressing: Bool = true
    ) -> GeneratedWorkout {
        // A coach-set length (build_workout, a coach refinement, a busy week
        // tone) stands in for the declared one for this session, so the
        // authored ranking and the season engine both fit to it. A same-day
        // check-in time chip still wins (`recovery.timeBudget` in buildLift).
        var memory = memory
        if let minutes = strategy.durationMinutes {
            let hard = TrainingConstraints.sessionMinutesHardRange
            memory.sessionMinutes = min(hard.upperBound, max(hard.lowerBound, minutes))
        }
        var workout = buildLift(
            liftIndex: liftIndex, totalLifts: totalLifts, memory: memory, profile: profile,
            hashSeed: hashSeed, recentlyPicked: recentlyPicked, context: context,
            strategy: strategy, adjacentSportDay: adjacentSportDay, date: date,
            dayMinutes: dayMinutes, balancePressing: balancePressing)
        // The check-in's energy answer. The time chip is applied while the
        // session is built (`buildLift`), because it changes what is picked.
        guard let date, !workout.exercises.isEmpty else { return workout }
        let status = MuscleRecovery.status(on: date, exposures: context.muscleExposures,
                                           soreness: memory.soreness, feedback: memory.feedback)
        workout.timeBudgetMinutes = status.timeBudget
        // A template session eases itself, before it is checked.
        if status.lowEnergy, workout.easedForLowEnergy != true {
            easeForLowEnergy(&workout)
        }
        return workout
    }

    /// A low-energy day: RPE capped at 7 on every movement, and one fewer set
    /// (floor one) on every movement except the lead lift, which keeps its
    /// sets so the day still has its anchor.
    static func easeForLowEnergy(_ workout: inout GeneratedWorkout) {
        for i in workout.exercises.indices {
            if i > 0 { workout.exercises[i].sets = max(1, workout.exercises[i].sets - 1) }
            workout.exercises[i].rpe = workout.exercises[i].rpe.map { capRPE($0, to: 7.0) } ?? "7"
        }
        workout.easedForLowEnergy = true
    }

    private static func buildLift(
        liftIndex: Int,
        totalLifts: Int,
        memory: TrainingMemory,
        profile: DemographicProfile,
        hashSeed: String,
        recentlyPicked: Set<Int>,
        context: GeneratorContext,
        strategy: GeneratorStrategy,
        adjacentSportDay: Bool,
        date: Date?,
        dayMinutes: Int?,
        balancePressing: Bool,
        /// Leaves the deload and low-readiness cuts out.
        fullSets: Bool = false
    ) -> GeneratedWorkout {
        var recovery = date.map {
            MuscleRecovery.status(on: $0, exposures: context.muscleExposures,
                                  soreness: memory.soreness, feedback: memory.feedback)
        } ?? .none
        // A shortened day and a time chip both cap the session; the smaller
        // one counts.
        if let dayMinutes {
            let hard = TrainingConstraints.sessionMinutesHardRange
            let minutes = min(hard.upperBound, max(hard.lowerBound, dayMinutes))
            recovery.timeBudget = min(recovery.timeBudget ?? minutes, minutes)
        }
        func athlete() -> AthleteState {
            var m = memory
            if let budget = recovery.timeBudget { m.sessionMinutes = budget }
            var state = AthleteState.from(
                m,
                variant: memory.primaryVariant,
                weekNumber: memory.weeksInCurrentPhase ?? 1,
                recentMovementIDs: recentlyPicked,
                readiness: context.hasReadinessData && !fullSets ? context.readinessScore : nil,
                recovery: recovery)
            state.weekBeforeMovementIDs = context.weekBeforeLiftIds[liftIndex] ?? []
            state.arc = context.arcPosition
            state.keepsFullSets = fullSets
            return state
        }
        // A written day eases, and does not block, what only the program's own
        // earlier days loaded (11e 1.33).
        func writtenRecovery() -> RecoveryStatus {
            var written = recovery
            guard let date, !recovery.blocked.isEmpty else { return written }
            let w = MuscleRecovery.writtenDayStatus(
                on: date, exposures: context.muscleExposures,
                writtenTemplateIds: context.writtenTemplateIds,
                soreness: memory.soreness, feedback: memory.feedback)
            written.blocked = w.blocked
            written.eased = w.eased
            return written
        }
        /// The day from a session template, or nil where the engine builds it.
        func slotServed(_ picked: ComplementFocus? = nil) -> GeneratedWorkout? {
            guard SlotServing.isEnabled else { return nil }
            // The sport days beside it are counted before any cut, as its own
            // sets are: a cut one would leave it sets to add. The pick is this
            // day's alone.
            var beside = strategy
            beside.focus = nil
            if beside.intensityBias == .deload { beside.intensityBias = .normal }
            return SlotServing.workout(SlotServing.Request(
                liftIndex: liftIndex, totalLifts: totalLifts, memory: memory, profile: profile,
                context: context, recovery: recovery, writtenRecovery: writtenRecovery(), athlete: athlete(),
                strategy: strategy, picked: picked,
                sportDay: {
                    buildLift(liftIndex: $0, totalLifts: totalLifts, memory: memory, profile: profile,
                              hashSeed: hashSeed, recentlyPicked: recentlyPicked, context: context,
                              strategy: beside, adjacentSportDay: false, date: nil, dayMinutes: nil,
                              balancePressing: false, fullSets: true)
                }))
        }
        // A focus the user picked (a Week-tab chip, a coach request) builds a
        // session of that focus from the general-fitness pool, in place of the
        // day's place in the week's rotation (user model 2.21). Full body has
        // no complement focus and keeps the sport's own session.
        if memory.primarySport != nil, let picked = strategy.focus?.pickedComplement {
            return slotServed(picked) ?? SportSeasonGenerator.generateSession(
                athlete(), sessionIndex: 0, strategy: strategy,
                complement: ComplementSlot(focus: picked, repeatNumber: 1))
        }
        if let served = slotServed() { return served }
        // Sport session or complement session (SessionMix). Only the sport
        // sessions go to the authored routines and the sport's own engine
        // rules; they are numbered among themselves.
        let family = SessionMix.family(forSport: memory.primarySport?.slug)
        let role = SessionMix.role(liftIndex: liftIndex, totalLifts: totalLifts,
                                   phase: memory.seasonForPlanner, family: family)
        let pushFloor = SessionMix.pushFloor(liftIndex: liftIndex, totalLifts: max(1, totalLifts),
                                             phase: memory.seasonForPlanner, family: family)
        let pushSets: ClosedRange<Int>? = pushFloor > 0 ? pushFloor...Int.max : nil
        var sportIndex = liftIndex, sportSessions = max(1, totalLifts)
        switch role {
        case .complement(let slot) where memory.primarySport != nil:
            let session = SportSeasonGenerator.generateSession(
                athlete(), sessionIndex: 0, strategy: strategy, complement: slot, pushSets: pushSets)
            // A climber's pressing complement day sets its presses against
            // the rest of the week, so the week lands between 1:2 and 1:1
            // push to pull (finding 11: 6.5 to 16.5 at three days, and as
            // much as 17 to 3 for a beginner). The rest of the week is built
            // the way the planner builds it, without this balancing, so the
            // recursion stops at one level.
            // A bodyweight-only climber is skipped: the catalog holds little
            // pulling without a bar or board, and capping the presses to
            // match it only shortens the session.
            let pullKit = profile.allowedEquipmentSlugs.isEmpty
                || !profile.allowedEquipmentSlugs.isDisjoint(with: SportSeasonGenerator.loadingEquipment)
            guard balancePressing, pullKit, family == .upperDominant, totalLifts > 1,
                  (slot.focus.demandWeights[.upperPush] ?? 0) > 0 else { return session }
            let rest = (0..<totalLifts).filter { $0 != liftIndex }.map {
                generateLift(liftIndex: $0, totalLifts: totalLifts, memory: memory, profile: profile,
                             hashSeed: hashSeed, recentlyPicked: recentlyPicked, context: context,
                             strategy: strategy, date: date, balancePressing: false)
            }
            let pushElsewhere = patternSets(rest, SportSeasonGenerator.pushPatterns)
            let pullElsewhere = patternSets(rest, SessionMix.pullPatterns)
            func balanced(_ slot: ComplementSlot, _ built: GeneratedWorkout? = nil) -> GeneratedWorkout {
                let first = built ?? SportSeasonGenerator.generateSession(
                    athlete(), sessionIndex: 0, strategy: strategy, complement: slot, pushSets: pushSets)
                let pull = pullElsewhere + patternSets([first], SessionMix.pullPatterns)
                guard pull > 0 else { return first }
                let want = max(0, (pull + 1) / 2 - pushElsewhere)...max(0, pull - pushElsewhere)
                guard !want.contains(patternSets([first], SportSeasonGenerator.pushPatterns)) else { return first }
                return SportSeasonGenerator.generateSession(
                    athlete(), sessionIndex: 0, strategy: strategy, complement: slot, pushSets: want)
            }
            let pressed = balanced(slot, session)
            // A week capping cannot bring under 1:1 (a beginner's or home
            // climber's sport sessions press as much as they pull, or the
            // session's length floor gives the presses back) trains pulling
            // beside the pressing that day. Only then, and never in-season or
            // in maintenance, when the wall carries the pulling the lift sets
            // do not count: rows the day before a climbing session cost that
            // session its back and arms to the recovery gate.
            let push = pushElsewhere + patternSets([pressed], SportSeasonGenerator.pushPatterns)
            let pull = pullElsewhere + patternSets([pressed], SessionMix.pullPatterns)
            guard let upper = slot.focus.withPulling else { return pressed }
            let pulling = { balanced(ComplementSlot(focus: upper, repeatNumber: slot.repeatNumber)) }
            let pullDay = push > pull && memory.seasonForPlanner != .inSeason
                && memory.seasonForPlanner != .maintenance
            let served = pullDay ? pulling() : pressed
            // A deload week serves the session the week before served (11e
            // 1.14). In an arc deload week engine and authored sets are both
            // cut to 70% (program quality 1.4), but each set count rounds on
            // its own, so the week's push and pull can land on the other side
            // of 1:1 and switch the pulling variant on or off: a swimmer's
            // deload complement day added a Dumbbell Single-Arm Row (11e
            // 1.23), when only engine sets were cut. The rounded counts also
            // move the push range `balanced` asks for, so even the pressing
            // variant can be
            // rebuilt around other movements. With last week's session in
            // hand, serve whichever build of this day is closest to it: the
            // unbalanced session, either variant balanced, or the pulling
            // variant before balancing. Ties keep the usual pick.
            let weekBefore = context.weekBeforeLiftIds[liftIndex] ?? []
            guard !weekBefore.isEmpty, SportSeasonGenerator.cycleStatus(athlete()).state == .deload
            else { return served }
            let upperSlot = ComplementSlot(focus: upper, repeatNumber: slot.repeatNumber)
            let candidates = [served, pullDay ? pressed : pulling(), session,
                              SportSeasonGenerator.generateSession(
                                  athlete(), sessionIndex: 0, strategy: strategy,
                                  complement: upperSlot, pushSets: pushSets)]
            func distance(_ w: GeneratedWorkout) -> Int {
                SportSeasonGenerator.distance(w, from: weekBefore)
            }
            let closest = candidates.min { distance($0) < distance($1) } ?? served
            guard distance(closest) > 0, recovery.blocked.isEmpty else { return closest }
            // None of them is last week's session, so its presses held a
            // share this week's rounded counts do not ask for. The share is
            // not recorded: build the day once at each one its presses could
            // have held, one to five sets apiece, and work from the closest.
            let presses = weekBefore.filter {
                !Set(CoachDatabase.shared.patternsForExercise($0)).isDisjoint(with: SportSeasonGenerator.pushPatterns)
            }.count
            func build(_ option: ComplementSlot, _ share: Int, deals: Int) -> GeneratedWorkout {
                SportSeasonGenerator.generateSession(
                    athlete(), sessionIndex: 0, strategy: strategy, complement: option,
                    pushSets: share...share, deals: deals)
            }
            let shares = (presses...(presses * 5)).flatMap { share in [slot, upperSlot].map { (option: $0, share: share) } }
            guard let near = shares.map({ (at: $0, off: distance(build($0.option, $0.share, deals: 1))) })
                .min(by: { $0.off < $1.off })?.at else { return closest }
            let rebuilt = build(near.option, near.share, deals: SportSeasonGenerator.weekBeforeDeals)
            return distance(rebuilt) < distance(closest) ? rebuilt : closest
        case .sport(let index, let of):
            sportIndex = index
            sportSessions = of
        case .complement:
            break
        }
        // Phase 2 — authored program spines. If a curated coach.db routine
        // exists for this (sport, phase, session slot), serve it verbatim with
        // per-user weight recs instead of generating. Placed BEFORE the
        // supports gate so authored content can serve sports the season engine
        // doesn't (e.g. MTB) once they're curated. Falls through to the season
        // engine whenever no authored routine matches.
        if let sport = memory.primarySport {
            // The planner's phase: read at the week start, so a mid-week
            // month flip reaches the authored routine at the rollover (1.7).
            let season = memory.seasonForPlanner
            let written = writtenRecovery()
            if let routineId = AuthoredRoutineSelector.select(
                    sportSlug: sport.slug, phase: season, sessionIndex: sportIndex,
                    experience: memory.experience,
                    excludedExerciseIds: profile.excludedExerciseIds,
                    allowedEquipmentSlugs: profile.allowedEquipmentSlugs,
                    preferences: RoutinePreferences.from(memory),
                    sessionMinutes: recovery.timeBudget ?? memory.sessionMinutes,
                    planWeek: memory.weeksInCurrentPhase ?? 1,
                    discipline: memory.skiDiscipline,
                    focus: memory.currentFocus),
               let authored = AuthoredRoutine.workout(
                    forRoutineId: routineId, memory: memory, context: context,
                    focus: WorkoutFocus.lift(liftIndex: liftIndex, totalLifts: totalLifts),
                    profile: profile,
                    blockedBuckets: written.blocked,
                    easedBuckets: written.eased,
                    timeBudget: recovery.timeBudget,
                    planWeek: memory.weeksInCurrentPhase ?? 1) {
                return authored
            }
            // The authored session trains muscles that are still recovering
            // and the season engine has no rules for this sport: train what
            // the sport leaves out today instead.
            if !recovery.blocked.isEmpty,
               !SportSeasonGenerator.supports(sport.slug),
               AuthoredRoutineSelector.select(
                    sportSlug: sport.slug, phase: season, sessionIndex: sportIndex,
                    experience: memory.experience,
                    excludedExerciseIds: profile.excludedExerciseIds,
                    allowedEquipmentSlugs: profile.allowedEquipmentSlugs,
                    preferences: RoutinePreferences.from(memory),
                    focus: memory.currentFocus) != nil {
                let focus = SessionMix.complementRotation(
                    family: SessionMix.family(forSport: sport.slug), count: 1)[0]
                return slotServed(focus) ?? SportSeasonGenerator.generateSession(
                    athlete(), sessionIndex: 0, strategy: strategy,
                    complement: ComplementSlot(focus: focus, repeatNumber: 1))
            }
        }
        // The season-aware engine (ski / climb) is the only generator. Every
        // caller routes here; onboarding gates to a supported sport (M2b), so the
        // no-supported-sport branch is an unreachable safety net, not a real path.
        // `strategy` reaches the season engine (T1-6): intensity bias and the
        // per-exercise RPE / tempo / load overrides. Readiness reaches it too
        // (T2-10) via AthleteState.readinessScore. Soreness-area avoidance
        // (`context.recentSoreAreas`) is the remaining unconsumed signal.
        guard SportSeasonGenerator.supports(memory.primarySport?.slug) else {
            // An authored-only sport lands here when every routine fell below
            // the movement floor for this user's equipment or injuries (R2-05,
            // option C: say so, rather than serve a barbell session to someone
            // who said bodyweight only).
            if let sport = memory.primarySport,
               AuthoredRoutineSelector.shouldServeAuthored(sportSlug: sport.slug) {
                return noSessionFits(
                    sportName: sport.name, focus: WorkoutFocus.lift(liftIndex: liftIndex, totalLifts: totalLifts))
            }
            return GeneratedWorkout(
                title: "Rest",
                summary: "No supported sport set",
                exercises: [],
                estimatedMinutes: 0,
                provenance: "no-supported-sport",
                focus: WorkoutFocus.lift(liftIndex: liftIndex, totalLifts: totalLifts))
        }
        return SportSeasonGenerator.generateSession(
            athlete(), sessionIndex: sportIndex, adjacentSportDay: adjacentSportDay,
            sessionsInWeek: sportSessions, strategy: strategy, pushSets: pushSets)
    }

    /// The empty day that says why nothing was served.
    static func noSessionFits(sportName: String? = nil, focus: WorkoutFocus,
                              isRecovering: Bool = false) -> GeneratedWorkout {
        // R3-4: "unlock" reads as a purchase in an app with a paywall, and the
        // control is called Equipment, not gear.
        let reason = isRecovering ? "around the muscles still recovering today"
            : "your equipment and injuries yet · update Equipment in Profile"
        return GeneratedWorkout(
            title: "Rest", summary: "No \(sportName.map { "\($0) " } ?? "")session fits \(reason)",
            exercises: [], estimatedMinutes: 0, provenance: "authored-no-fit", focus: focus)
    }

    /// Sets across `workouts` of exercises carrying any of `patterns`.
    static func patternSets(_ workouts: [GeneratedWorkout], _ patterns: Set<String>) -> Int {
        patternSets(workouts.flatMap(\.exercises), patterns)
    }

    static func patternSets(_ rows: [GeneratedExercise], _ patterns: Set<String>) -> Int {
        rows.filter { $0.exerciseId > 0 }.reduce(0) { total, e in
            Set(CoachDatabase.shared.patternsForExercise(e.exerciseId)).isDisjoint(with: patterns)
                ? total : total + e.sets
        }
    }

    /// True when the exercise's primary muscle group (resolved via
    /// CoachDatabase.musclesForExercise + MuscleBucket.bucket(forSlug:))
    /// matches any area on the user's most recent (≤36h) SorenessEntry at
    /// mild or high severity. The check-in only ever produces none|mild|high
    /// (SorenessEntry.soreness), so gating on "mild"||"high" is what makes a
    /// real user report actually fire the cap — gating on the nonexistent
    /// "moderate" left mild reports silently un-regulated. `entry.areas`
    /// carries MuscleBucket slugs post-build-107; we bucket the granular
    /// muscle slug back up to compare.
    static func isMuscleSoreForExercise(_ exercise: Exercise, memory: TrainingMemory) -> Bool {
        let cutoff = Date().addingTimeInterval(-36 * 60 * 60)
        guard let entry = memory.soreness
                .filter({ $0.date >= cutoff })
                .max(by: { $0.date < $1.date }),
              entry.soreness == "mild" || entry.soreness == "high",
              !entry.areas.isEmpty
        else { return false }

        return !primaryMuscleBuckets(exerciseId: exercise.id).isDisjoint(with: entry.areas)
    }

    /// MuscleBucket slugs for every primary muscle of an exercise. If no
    /// primary muscle is tagged, falls back to every muscle's bucket: better
    /// to treat an exercise as loading a sore muscle than to miss it. Shared
    /// by the RPE cap above, the season engine's sore tier and recovery gate,
    /// the authored-routine gate and the off-plan coverage check.
    ///
    /// Every primary, not the first one listed. MuscleFreshness charges a
    /// full set to each primary, so Trap Bar Deadlift (quads, hamstrings,
    /// glutes) fatigues all three; reading only the first row let it, and
    /// every RDL, squat and lunge, back into a session whose glutes or
    /// hamstrings were blocked, and let Conventional Deadlift (erectors
    /// listed first) through a full leg block as a "back" movement.
    static func primaryMuscleBuckets(exerciseId: Int) -> Set<String> {
        let muscles = CoachDatabase.shared.musclesForExercise(exerciseId)
        let primaries = muscles.filter { $0.role == "primary" }.map(\.slug)
        let candidates = primaries.isEmpty ? muscles.map(\.slug) : primaries
        return Set(candidates.compactMap { MuscleBucket.bucket(forSlug: $0)?.rawValue })
    }
}

// MARK: - Workout focuses + slot recipes

enum WorkoutFocus: String, Hashable, Codable {
    case fullBodyA, fullBodyB
    case push, pull, legs
    case upper, lower

    static func lift(liftIndex: Int, totalLifts: Int) -> WorkoutFocus {
        switch totalLifts {
        case 0, 1:
            return .fullBodyA
        case 2:
            return liftIndex == 0 ? .fullBodyA : .fullBodyB
        case 3:
            switch liftIndex % 3 {
            case 0: return .push
            case 1: return .pull
            default: return .legs
            }
        case 4:
            return liftIndex % 2 == 0 ? .upper : .lower
        default:
            switch liftIndex % 5 {
            case 0: return .push
            case 1: return .pull
            case 2: return .legs
            case 3: return .upper
            default: return .lower
            }
        }
    }

    /// The complement session a picked focus builds (user model 2.21).
    /// Full body has none: the sport's own session already trains the whole
    /// body.
    var pickedComplement: ComplementFocus? {
        switch self {
        case .push:  return .upperPush
        case .pull:  return .upperPull
        case .legs:  return .legs
        case .upper: return .upperBody
        case .lower: return .legsCore
        case .fullBodyA, .fullBodyB: return nil
        }
    }

    var title: String {
        switch self {
        case .fullBodyA: return "Full body A"
        case .fullBodyB: return "Full body B"
        case .push:      return "Push day"
        case .pull:      return "Pull day"
        case .legs:      return "Leg day"
        case .upper:     return "Upper body"
        case .lower:     return "Lower body"
        }
    }
}

// MARK: - Phase 2 readiness helpers

/// Linear interpolation between `lo` and `hi` at `t` in [0, 1]. Clamps t.
func lerp(_ lo: Double, _ hi: Double, _ t: Double) -> Double {
    let clamped = min(max(t, 0.0), 1.0)
    return lo + (hi - lo) * clamped
}

/// Cap an RPE string ("7", "8-9", "RPE 7-8") so its max value ≤ `capValue`.
/// Parser failures pass through unchanged — the cap is a safety floor, not a
/// coercion. Shared by the sore and low-energy caps and the build_workout
/// decoder's RPE plausibility clamp.
func capRPE(_ rpeRaw: String, to capValue: Double) -> String {
    let trimmed = rpeRaw.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return rpeRaw }

    // Try simple integer first ("8").
    if let single = Double(trimmed) {
        let capped = min(single, capValue)
        return formatRPE(capped)
    }
    // Range form: "7-8" or "RPE 7-8".
    let stripped = trimmed.replacingOccurrences(of: "RPE", with: "",
                                                 options: .caseInsensitive)
        .replacingOccurrences(of: " ", with: "")
    if stripped.contains("-") {
        let parts = stripped.split(separator: "-")
        if parts.count == 2,
           let lo = Double(parts[0]),
           let hi = Double(parts[1]) {
            let cappedHi = min(hi, capValue)
            if cappedHi <= lo {
                return formatRPE(cappedHi)
            } else {
                return "\(formatRPE(lo))-\(formatRPE(cappedHi))"
            }
        }
    }
    // Single number with RPE prefix.
    if let single = Double(stripped) {
        let capped = min(single, capValue)
        return formatRPE(capped)
    }
    // Couldn't parse — leave unchanged. Safer than mangling.
    return rpeRaw
}

/// Format an RPE number — drop trailing ".0" for whole values, otherwise
/// one decimal. Keeps the output looking like the existing RPE strings.
private func formatRPE(_ value: Double) -> String {
    let rounded = (value * 10).rounded() / 10
    if abs(rounded - rounded.rounded()) < 0.05 {
        return String(format: "%.0f", rounded)
    }
    return String(format: "%.1f", rounded)
}
