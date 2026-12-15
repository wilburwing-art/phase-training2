// LoadRule.swift — the one next-load rule.
//
// The plan note ("target: 195 lb"), the Log pill, the Today tile and the
// weight-box prefill all take their number from `target`, so they agree.
// Pure, no state. Prior best and last attempt come in lb; the answer goes
// out in the caller's unit, on the lifter's own plate step.
//
//   1. Prior best (or, with none, the last attempt itself) as an Epley e1RM,
//      mapped to today's target reps.
//   2. `ProgressionDecision`: step up 2.5%, hold, or step down 5%. A step-up
//      never drops below the mapped load.
//   3. `AutoregulationEngine`: soften x0.95 or amplify +5 lb, skipped when the
//      decision is a step-down.
//   4. Convert to the unit and snap to the nearest step
//      (`ProgressionSuggestion.personalStep`).
// A bodyweight prior (weight 0) progresses by reps instead: one more than
// the best set.

import Foundation

enum LoadRule {

    enum Target: Equatable {
        /// A load in the caller's unit, on the step grid.
        case load(value: Double, decision: ProgressionDecision)
        /// Bodyweight: beat the best set by one rep.
        case reps(Int)
    }

    static func target(prior: PriorBest?, last: LastAttempt?,
                       adjustment: AutoregulationEngine.Adjustment,
                       targetReps: Int?, exerciseName: String,
                       typicalStepLb: Double?, unit: String) -> Target? {
        guard let prior = prior ?? last.map({ PriorBest(weight: $0.weight, reps: $0.reps, date: $0.date) })
        else { return nil }
        if prior.weight == 0 {
            return prior.reps > 0 ? .reps(prior.reps + 1) : nil
        }
        let decision = ProgressionDecision.decide(prior: prior, last: last)

        let baseLb: Double
        if prior.reps > 0, let reps = targetReps, reps > 0 {
            let e1rm = StrengthStandards.epley1RM(weight: prior.weight, reps: prior.reps)
            baseLb = e1rm / (1 + Double(reps) / 30.0)
        } else {
            baseLb = prior.weight
        }
        var lb = baseLb * decision.loadMultiplier
        if decision == .stepUp { lb = max(baseLb, lb) }
        // An injury-risk step-down outranks the completion pattern.
        if !(decision == .stepDown && adjustment.isActive) {
            lb = lb * adjustment.loadMultiplier + adjustment.flatAddLb
        }

        let perLb = isKg(unit) ? ImportUnitCorrection.kgPerLb : 1
        let base = baseLb * perLb
        let step = ProgressionSuggestion.personalStep(
            typicalStepLb: typicalStepLb, workingWeight: base, unit: unit,
            compound: ProgressionSuggestion.isCompound(name: exerciseName))
        var value = snap(lb * perLb, to: step)
        // A step-up never lands below the mapped load snapped down. A soften
        // is the one deliberate cut under it.
        if decision == .stepUp, adjustment != .soften {
            value = max(value, ((base + 1e-6) / step).rounded(.down) * step)
        }
        guard value > 0 else { return nil }
        return .load(value: value, decision: decision)
    }

    static func isKg(_ unit: String) -> Bool { unit.lowercased() == "kg" }

    /// Nearest multiple of `step`. The tolerance keeps a kg round trip
    /// (224.99999) on the step it came from.
    static func snap(_ value: Double, to step: Double) -> Double {
        ((value + 1e-6) / step).rounded() * step
    }

    /// A load as the plan note, the pill, the tile and the weight box all
    /// print it: "190", "187.5", "91.25".
    static func format(_ value: Double) -> String {
        let cents = (value * 100).rounded() / 100
        if cents == cents.rounded() { return "\(Int(cents))" }
        var s = String(format: "%.2f", cents)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }
}
