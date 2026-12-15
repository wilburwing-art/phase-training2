// Session.swift — app-side extensions and types around the session models.
// The models themselves (LoggedSet, LoggedExercise, ActiveSession,
// SavedSession) live in Shared/Models/SessionModels.swift so the watch app
// can compile them.

import Foundation

extension LoggedExercise {
    /// Pounds per logged unit: a `kg` row converts, `lbs`, `+lbs` and `bw` are pounds.
    var lbPerUnit: Double {
        LoadRule.isKg(unit) ? 1 / ImportUnitCorrection.kgPerLb : 1
    }

    /// Multiplier from this row's logged weight to the lifter's display unit.
    func weightFactor(usesImperial: Bool) -> Double {
        switch (LoadRule.isKg(unit), usesImperial) {
        case (true, true): return 1 / ImportUnitCorrection.kgPerLb
        case (false, false): return ImportUnitCorrection.kgPerLb
        default: return 1
        }
    }

    /// Map an `EquipmentCategory` to the weight-logging unit carried on the
    /// session row. `.repsOnly` collapses to bodyweight; everything else logs
    /// in lbs. Centralised so the generated / custom / bundled template
    /// builders stay in sync.
    static func unit(for category: EquipmentCategory?) -> String {
        category == .repsOnly ? bodyweightUnit : "lbs"
    }

    /// Equipment categories for exercise ids headed into a logged or template
    /// row. A custom exercise (negative id) has no catalog row, which the
    /// catalog lookup would classify as `.repsOnly`, hiding the weight field.
    /// It is an ordinary externally loaded lift, so it takes `.machineOther`,
    /// the catch-all loaded category.
    static func equipmentCategories(forExerciseIds ids: Set<Int>,
                                    catalog: CoachDatabase = .shared) -> [Int: EquipmentCategory] {
        let custom = ids.filter { $0 < 0 }
        var out = catalog.equipmentCategory(forExerciseIds: ids.subtracting(custom))
        for id in custom { out[id] = .machineOther }
        return out
    }

    static func equipmentCategory(forPicked ex: Exercise,
                                  catalog: CoachDatabase = .shared) -> EquipmentCategory? {
        equipmentCategories(forExerciseIds: [ex.id], catalog: catalog)[ex.id]
    }
}

extension LoggedExercise {
    /// The previous session's set to show beside row `setIdx`. Warm-up rows have
    /// none. A drop row pairs with the previous session's drop set at the same
    /// position among drops; a normal or failure row pairs with the previous
    /// normal or failure set at its position, so a ramp or a drop set does not
    /// shift the comparison.
    func previousSet(forRow setIdx: Int) -> LoggedSet? {
        guard sets.indices.contains(setIdx), sets[setIdx].setType != .warmup else { return nil }
        let isDrop = sets[setIdx].setType == .drop
        let sameClass: (LoggedSet) -> Bool = isDrop ? { $0.setType == .drop } : { $0.countsForStrength }
        let position = sets[..<setIdx].filter(sameClass).count
        let prev = prevSets.filter(sameClass)
        return prev.indices.contains(position) ? prev[position] : nil
    }
}

extension ActiveSession {
    /// Total load moved: weight × reps over done working sets, in the lifter's
    /// unit. Warm-ups are left out. A bodyweight row counts only its added load
    /// (a vest or plate), since the logged weight is the addition.
    func workingVolume(usesImperial: Bool) -> Double {
        exercises.reduce(0) { total, ex in
            let factor = ex.weightFactor(usesImperial: usesImperial)
            return total + ex.sets.reduce(0) { sum, set in
                guard set.done, set.isWorkingSet,
                      let w = set.weightValue, w > 0,
                      let r = set.repsValue, r > 0 else { return sum }
                return sum + w * Double(r) * factor
            }
        }
    }
}

/// Tag vocabulary for `SavedSession.sessionTags`. A raw-value enum so the
/// persisted strings stay stable; `label` is display-only.
enum SessionTag: String, Codable, CaseIterable, Identifiable {
    case testDay, maxAttempt, lightDay, techniqueFocus

    var id: String { rawValue }

    var label: String {
        switch self {
        case .testDay:        return "Test day"
        case .maxAttempt:     return "Max attempt"
        case .lightDay:       return "Light day"
        case .techniqueFocus: return "Technique focus"
        }
    }
}

struct SessionStats: Equatable {
    var totalSets: Int
    var doneSets: Int
    var avgRpe: String // matches prototype's "-" sentinel when no RPEs logged
}

/// A personal-record event: highest weight ever lifted at a given rep count
/// for a given exercise (matched by name). Emitted by `SessionStore.prs(in:)`
/// after each saved session for CompleteScreen to celebrate.
struct PersonalRecord: Equatable, Hashable {
    let exerciseName: String
    let reps: Int
    let weight: Double
    let previousBest: Double?
    let date: Date
    /// Pounds per unit of `weight` and `previousBest`, which stay in the
    /// row's unit as logged (`LoggedExercise.lbPerUnit`).
    var lbPerUnit: Double = 1
}
