// PlateTarget.swift — what the Log screen hands the plate calculator.

import Foundation

struct PlateTarget: Identifiable {
    let id = UUID()
    /// The next undone set's weight, else the last set's; empty when none.
    let weight: String
    /// The row's unit for the sheet to open in: false for a `kg` row, true
    /// for `lbs`, nil for a bodyweight row (the sheet falls back to the
    /// lifter's unit).
    let imperial: Bool?

    init(exercise ex: LoggedExercise) {
        let next = ex.sets.first { !$0.done && $0.weightValue != nil } ?? ex.sets.last { $0.weightValue != nil }
        weight = next?.weightValue.map { String(format: "%g", $0) } ?? ""
        if LoadRule.isKg(ex.unit) {
            imperial = false
        } else if ex.unit == LoggedExercise.bodyweightUnit {
            imperial = nil
        } else {
            imperial = true
        }
    }

    static let barSlugs: Set<String> = ["barbell", "trap-bar", "ez-bar"]

    /// True when the catalog says the exercise needs a loadable bar. Cached
    /// by name: the context menu asks on every render of every block.
    @MainActor static func isBarbell(_ name: String) -> Bool {
        if let hit = barbellCache[name] { return hit }
        var answer = false
        if let id = ExerciseLookupCache.shared.exercise(forName: name)?.id {
            let slugs = CoachDatabase.shared.requiredEquipmentSlugs(forExerciseIds: [id])[id] ?? []
            answer = !slugs.isDisjoint(with: barSlugs)
        }
        barbellCache[name] = answer
        return answer
    }

    @MainActor private static var barbellCache: [String: Bool] = [:]
}

/// The plate calculator's saved bar weight, one per unit: a 20 kg bar and a
/// 45 lb bar are separate entries.
enum PlateBar {
    static let lbKey = "plateCalculator.barText.lb"
    static let kgKey = "plateCalculator.barText.kg"
    /// One bare number for both units, written before the bar had a unit.
    static let legacyKey = "plateCalculator.barText"

    static func defaultWeight(imperial: Bool) -> Double { imperial ? 45 : 20 }

    /// The bar field's text for a unit: that unit's saved bar, else its default.
    static func text(imperial: Bool, defaults: UserDefaults = .standard) -> String {
        let saved = defaults.string(forKey: key(imperial: imperial)) ?? ""
        return saved.isEmpty ? String(format: "%g", defaultWeight(imperial: imperial)) : saved
    }

    static func save(_ text: String, imperial: Bool, defaults: UserDefaults = .standard) {
        defaults.set(text, forKey: key(imperial: imperial))
    }

    private static func key(imperial: Bool) -> String { imperial ? lbKey : kgKey }

    /// Moves the bare number to the lifter's unit, the unit the sheet opened
    /// in when it was saved. A bar already saved for that unit wins.
    static func migrateLegacy(lifterImperial: Bool, defaults: UserDefaults = .standard) {
        guard let legacy = defaults.string(forKey: legacyKey) else { return }
        if !legacy.isEmpty, (defaults.string(forKey: key(imperial: lifterImperial)) ?? "").isEmpty {
            save(legacy, imperial: lifterImperial, defaults: defaults)
        }
        defaults.removeObject(forKey: legacyKey)
    }
}
