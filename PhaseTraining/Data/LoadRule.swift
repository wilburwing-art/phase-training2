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
//
// A row that asks for a rep band ("8-12") runs double progression instead of
// steps 1 to 3 when last session's asked reps sit inside the band: hold the
// load on the bar until every working set reaches the top, then step up.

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
                       typicalStepLb: Double?, unit: String,
                       repBand: ClosedRange<Int>? = nil) -> Target? {
        guard let prior = prior ?? last.map({ PriorBest(weight: $0.weight, reps: $0.reps, date: $0.date) })
        else { return nil }
        if prior.weight == 0 {
            return prior.reps > 0 ? .reps(prior.reps + 1) : nil
        }
        if let repBand, let last, bandApplies(repBand, last: last) {
            return bandTarget(last: last, band: repBand, adjustment: adjustment,
                              exerciseName: exerciseName, typicalStepLb: typicalStepLb, unit: unit)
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

    // MARK: - Rep band

    /// Whether last session can be read against `band`. The same lift can be
    /// 5 reps on a strength day and 8 to 12 on a size day, and the 5-rep load
    /// is the wrong one to hold for 8 to 12.
    static func bandApplies(_ band: ClosedRange<Int>?, last: LastAttempt?) -> Bool {
        guard let band, let last else { return false }
        return band.contains(last.targetReps)
    }

    /// Reps to aim for in `band`: one more than the weakest set on a hold,
    /// else the bottom of the band. A softened hold is lighter because sets
    /// went unfinished, so it asks for the weakest set's reps again.
    static func bandReps(last: LastAttempt?, band: ClosedRange<Int>,
                         adjustment: AutoregulationEngine.Adjustment) -> Int {
        guard let last, bandApplies(band, last: last),
              bandDecision(last: last, band: band) == .hold else { return band.lowerBound }
        let reps = (last.lowestReps ?? 0) + (adjustment == .soften ? 0 : 1)
        return min(max(reps, band.lowerBound), band.upperBound)
    }

    /// Step up once every working set reached the top of the band, step down
    /// when the best set fell two or more short of the bottom, else hold. An
    /// unknown `lowestReps` never steps up.
    private static func bandDecision(last: LastAttempt, band: ClosedRange<Int>) -> ProgressionDecision {
        if let lowest = last.lowestReps, lowest >= band.upperBound { return .stepUp }
        return last.reps <= band.lowerBound - 2 ? .stepDown : .hold
    }

    /// The load for a band row, from the weight last on the bar with no rep
    /// mapping. `.amplify` is ignored: meeting the asked reps twice is a
    /// normal fortnight inside a band. `.soften` lightens a hold only.
    private static func bandTarget(last: LastAttempt, band: ClosedRange<Int>,
                                   adjustment: AutoregulationEngine.Adjustment,
                                   exerciseName: String, typicalStepLb: Double?,
                                   unit: String) -> Target? {
        let weight = last.weight * (isKg(unit) ? ImportUnitCorrection.kgPerLb : 1)
        let step = ProgressionSuggestion.personalStep(
            typicalStepLb: typicalStepLb, workingWeight: weight, unit: unit,
            compound: ProgressionSuggestion.isCompound(name: exerciseName))
        // At least one grid step lighter. The tolerance is the one in `snap`.
        func lighter() -> Double {
            min(snap(weight * 0.95, to: step), (((weight - 1e-6) / step).rounded(.up) - 1) * step)
        }
        let decision = bandDecision(last: last, band: band)
        let value: Double
        switch decision {
        case .stepUp:
            value = max(snap(weight * 1.025, to: step), (((weight + 1e-6) / step).rounded(.down) + 1) * step)
        case .hold:
            value = adjustment == .soften ? lighter() : (weight * 100).rounded() / 100
        case .stepDown:
            value = lighter()
        }
        return value > 0 ? .load(value: value, decision: decision) : nil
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
