// SetLedger.swift: weekly hard sets per muscle bucket and per pattern group,
// for a planned week or for logged sessions.
//
// A hard set is a working set of a strength or power movement at RPE 7 or
// above. It adds 1 to each bucket the movement trains as a primary and 0.5 to
// each it trains as a secondary. A bucket takes its highest role once, so an
// overhead press tagged both `shoulders` and `delt-anterior` adds one set.

import Foundation

struct SetLedger: Equatable {

    enum PatternGroup: String, CaseIterable {
        case knee, hinge, push, pull, coreAndCarry

        /// movement_patterns.slug values in the group. Push and pull are the
        /// sets the week's push to pull balance is measured with.
        var patterns: Set<String> {
            switch self {
            case .knee:         return ["squat", "single-leg-squat", "step-up", "terminal-knee-extension"]
            case .hinge:        return ["hip-hinge"]
            case .push:         return SportSeasonGenerator.pushPatterns
            case .pull:         return SessionMix.pullPatterns
            case .coreAndCarry: return Set(MovementCategory.core.memberPatternSlugs)
            }
        }
    }

    /// What the ledger needs to know about an exercise.
    struct Movement {
        var muscles: [(slug: String, role: String)]
        var patterns: Set<String> = []
        /// exercises.modality. Nil counts as resistance work.
        var modality: String? = "strength"
    }

    private(set) var muscleSets: [MuscleBucket: Double] = [:]
    private(set) var patternSets: [PatternGroup: Int] = [:]

    func sets(_ bucket: MuscleBucket) -> Double { muscleSets[bucket] ?? 0 }
    func sets(_ group: PatternGroup) -> Int { patternSets[group] ?? 0 }

    static let minimumRPE: Double = 7
    static let secondaryCredit: Double = 0.5
    /// Other modalities (endurance, mobility, drills, plyometrics) carry
    /// muscle tags too, but their rows are not hard sets.
    static let countedModalities: Set<String> = ["strength", "power"]

    // MARK: - Building

    /// Hard sets a week plan prescribes. Lift days only. A day pinned to a
    /// routine has no generated workout, so its rows come from `routineRows`.
    static func planned(_ plan: WeekPlan,
                        movement: (Int) -> Movement? = Self.movement(id:),
                        routineRows: (Int) -> [RoutineExercise] = CoachDatabase.shared.exercises(forRoutineId:)
    ) -> SetLedger {
        var ledger = SetLedger()
        for day in plan.days where day.kind == .lift {
            if let workout = day.generatedWorkout {
                ledger.add(workout.exercises, movement: movement)
            } else if let routineId = day.routineId {
                for row in routineRows(routineId) where isHard(plannedRPE: row.rpe) {
                    ledger.add(row.sets ?? 0, of: movement(row.exerciseId))
                }
            }
        }
        return ledger
    }

    /// Hard sets in `rows`, for days not in a plan yet.
    static func planned(rows: [GeneratedExercise],
                        movement: (Int) -> Movement? = Self.movement(id:)) -> SetLedger {
        var ledger = SetLedger()
        ledger.add(rows, movement: movement)
        return ledger
    }

    private mutating func add(_ rows: [GeneratedExercise], movement: (Int) -> Movement?) {
        for row in rows where Self.isHard(plannedRPE: row.rpe) { add(row.sets, of: movement(row.exerciseId)) }
    }

    /// Hard sets in `sessions`. The caller passes the sessions of one week.
    static func logged(_ sessions: [SavedSession],
                       movement: (String) -> Movement? = Self.movement(name:)) -> SetLedger {
        var ledger = SetLedger()
        var resolved: [String: Movement?] = [:]
        for exercise in sessions.flatMap(\.exercises) {
            let count = exercise.sets.filter(isHard).count
            guard count > 0 else { continue }
            let found: Movement?
            if let cached = resolved[exercise.name] {
                found = cached
            } else {
                found = movement(exercise.name)
                resolved[exercise.name] = found
            }
            ledger.add(count, of: found)
        }
        return ledger
    }

    private mutating func add(_ count: Int, of movement: Movement?) {
        guard count > 0, let movement, Self.isCounted(movement) else { return }
        for (bucket, value) in Self.credit(of: movement) { muscleSets[bucket, default: 0] += value * Double(count) }
        for group in PatternGroup.allCases where !group.patterns.isDisjoint(with: movement.patterns) {
            patternSets[group, default: 0] += count
        }
    }

    static func isCounted(_ movement: Movement) -> Bool {
        movement.modality.map(countedModalities.contains) ?? true
    }

    /// What one hard set of `movement` adds per bucket: 1 for a primary muscle,
    /// `secondaryCredit` for a secondary one, the larger when a bucket holds
    /// both. Modality is checked by the caller.
    static func credit(of movement: Movement) -> [MuscleBucket: Double] {
        var credit: [MuscleBucket: Double] = [:]
        for muscle in movement.muscles {
            guard let bucket = MuscleBucket.bucket(forSlug: muscle.slug) else { continue }
            let value: Double
            switch muscle.role {
            case "primary":   value = 1
            case "secondary": value = secondaryCredit
            default:          continue
            }
            credit[bucket] = max(credit[bucket] ?? 0, value)
        }
        return credit
    }

    /// `credit(of:)` for a planned set at `rpe`, empty when it is not a hard set.
    static func credit(of movement: Movement, rpe: Double) -> [MuscleBucket: Double] {
        rpe >= minimumRPE && isCounted(movement) ? credit(of: movement) : [:]
    }

    // MARK: - Hard set rules

    /// The top of the range decides: "6-7" reaches 7 and counts. A row with no
    /// readable RPE counts, since most written programs state none.
    static func isHard(plannedRPE rpe: String?) -> Bool {
        let numbers = (rpe ?? "").split { !$0.isNumber && $0 != "." }.compactMap { Double($0) }
        guard let top = numbers.max() else { return true }
        return top >= minimumRPE
    }

    /// A done working set, unless its logged effort is under RPE 7.
    static func isHard(_ set: LoggedSet) -> Bool {
        guard set.done, set.isWorkingSet else { return false }
        return set.effortRIR.map { $0 <= 10 - minimumRPE } ?? true
    }

    // MARK: - Catalog lookups

    static func movement(id: Int) -> Movement? {
        let db = CoachDatabase.shared
        guard let exercise = db.exercise(id: id) else { return nil }
        return Movement(muscles: db.musclesForExercise(id).map { ($0.slug, $0.role) },
                        patterns: Set(db.patternsForExercise(id)),
                        modality: exercise.modality)
    }

    /// Logged exercises store a name, matched the way `MuscleVolume` does.
    static func movement(name: String) -> Movement? {
        CoachDatabase.shared.listExercises(search: name)
            .first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            .flatMap { movement(id: $0.id) }
    }
}
