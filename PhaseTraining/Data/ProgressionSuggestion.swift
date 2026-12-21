// ProgressionSuggestion.swift — the next-weight suggestion on the Log pill,
// the Today tile and the weight-box prefill.
//
// The number is `LoadRule.target`, the same rule behind the plan note, fed
// from the lifter's history profile (proven-strength estimate, usual plate
// step, autoregulation) and last session's sets reduced the way the plan
// note reduces them (`LastAttempt.from`). This file words it: the delta
// against last session's working weight, and what the number rests on
// (last session, a rep remap, or history for a lift never logged here).
//
// `fromHistory` stays for the exercise strength card, which shows a load
// for N reps from the estimate with no progression.

import Foundation

enum ProgressionSuggestion {

    enum Basis: Equatable {
        /// Progressed from the previous session's top set.
        case lastSession
        /// Proven strength, for an exercise never logged in the app.
        case history
        /// Today's reps differ too much from last session's: the load is
        /// for today's reps, so a lighter number is not a back-off.
        case repRemap
    }

    /// The saved session last session's sets came from: what it asked for
    /// and when. The plan note's `LastAttempt` carries the same two.
    struct PreviousSession: Equatable {
        let targetReps: Int
        let date: Date
    }

    /// At or above this many reps in reserve, `fromHistory` credits a set
    /// as short of a max effort.
    static let easyRIR = 3.0
    /// Most reps in reserve `fromHistory` credits to an easy set.
    static let maxEffortCreditReps = 4.0

    /// What to render on the exercise tile.
    struct Result: Equatable {
        let suggestedWeight: Double
        /// Suggested minus last session's working weight, in the unit.
        let delta: Double
        /// Short tag for the meta line: "+5", "hold", "−5", "for 5 reps".
        let label: String
        /// Free-text rationale for tooltips / accessibility.
        let rationale: String
        /// What the number rests on, so a screen can word it: a lower load
        /// for more reps is not a "back off".
        var basis: Basis = .lastSession
        var isSoftened: Bool = false

        /// Suggested weight as a tidy string ("190", "187.5"), formatted
        /// like the plan note.
        var suggestedWeightString: String { LoadRule.format(suggestedWeight) }
    }

    /// True for movements where the smallest meaningful jump on the available
    /// plate set is the small one. Resolved by name match against a curated
    /// list. Anything we don't recognize defaults to "isolation" so we err on
    /// the side of conservative bumps — pushing 5 lb every session on a
    /// lateral raise is a fast way to break form.
    private static let compoundKeywords: Set<String> = [
        "squat", "deadlift", "bench press", "overhead press", "ohp",
        "press", "row", "pull-up", "pullup", "chin-up", "chinup",
        "clean", "snatch", "front squat", "back squat", "split squat",
        "rdl", "romanian deadlift", "sumo", "good morning",
        "hip thrust", "thrust", "lunge", "step-up", "stepup",
        "dip"
    ]

    static func isCompound(name: String) -> Bool {
        let lower = name.lowercased()
        return compoundKeywords.contains(where: { lower.contains($0) })
    }

    /// A working load for `targetReps` from a proven-strength estimate
    /// (`ProvenStrength`, in lb), for an exercise with no previous native
    /// session to progress from. Epley maps the estimate to the target reps,
    /// then the load snaps DOWN to the unit's small step (2.5 lb / 1.25 kg):
    /// a first suggestion from history should never round up. Nil for
    /// bodyweight estimates or a non-numeric target.
    static func fromHistory(_ prior: PriorBest, targetReps: Int, unit: String) -> Result? {
        guard prior.weight > 0, prior.reps > 0, targetReps > 0 else { return nil }
        var e1rm = StrengthStandards.epley1RM(weight: prior.weight, reps: prior.reps)
        // Effort the way a native hit steers the next weight: a set with 3 or
        // more reps in reserve was not a max effort, so its 1RM is read at the
        // reps it had left (capped, so a loose RPE cannot inflate the load).
        // A set at or near failure is taken as it stands.
        if let rir = prior.rir, rir >= easyRIR, prior.reps > 1 {
            let spare = min(rir, maxEffortCreditReps)
            e1rm *= (1 + (Double(prior.reps) + spare) / 30) / (1 + Double(prior.reps) / 30)
        }
        var load = e1rm / (1 + Double(targetReps) / 30)
        let step: Double
        if unit.lowercased() == "kg" {
            load *= ImportUnitCorrection.kgPerLb
            step = 1.25
        } else {
            step = 2.5
        }
        // The tolerance absorbs kg round-trips: 225 lb stored as kg reads
        // back as 224.99999 and would otherwise snap down to 222.5.
        let snapped = ((load + 1e-6) / step).rounded(.down) * step
        guard snapped > 0 else { return nil }
        return Result(suggestedWeight: snapped, delta: 0, label: "from history",
                      rationale: "From your recent logged and imported sets", basis: .history)
    }

    /// The plate step table: compound 5 lb / 2.5 kg, isolation 2.5 lb /
    /// 1.25 kg.
    static func bumpFor(
        unit: String,
        compound: Bool
    ) -> Double {
        let lower = unit.lowercased()
        if lower == "kg" {
            return compound ? 2.5 : 1.25
        }
        return compound ? 5.0 : 2.5
    }

    /// Past this many reps between last session's working set and today's
    /// target, the suggestion is worded as a load for today's reps: the goal
    /// re-bands rows (build 155), so 135x10 last time and 5 reps today is
    /// routine.
    static let repGapLimit = 2

    /// The reps a row asks for today: `targetReps`, or with a band the count
    /// `LoadRule.bandReps` picks from last session's sets and the same
    /// `adjustment` that prices the row.
    static func askedReps(targetReps: Int, repBand: ClosedRange<Int>?,
                          prevSets: [LoggedSet], unit: String,
                          previous: PreviousSession?,
                          adjustment: AutoregulationEngine.Adjustment) -> Int {
        guard let repBand else { return targetReps }
        let last = LastAttempt.from(sets: prevSets, unit: unit,
                                    targetReps: previous?.targetReps ?? repBand.lowerBound,
                                    date: previous?.date ?? .distantPast)
        return LoadRule.bandReps(last: last, band: repBand, adjustment: adjustment)
    }

    /// The suggestion the Log pill, the Today tile and the prefill show.
    /// `LoadRule.target` with the profile's estimate as the prior, last
    /// session's sets as the last attempt (in `unit`), the profile's
    /// autoregulation and step. Sets that reduce to nothing with an estimate
    /// on file is the never-logged-here case (`.history`).
    ///
    /// `previous` is the session the sets came from. Without it the sets are
    /// read against today's target reps and dated by the profile.
    /// `repBand` is the band the row asks for, passed through to the rule.
    static func suggest(
        prevSets: [LoggedSet],
        targetReps: Int,
        exerciseName: String,
        unit: String,
        profile: HistoryProfile.ExerciseProfile?,
        previous: PreviousSession? = nil,
        repBand: ClosedRange<Int>? = nil
    ) -> Result? {
        let perLb = LoadRule.isKg(unit) ? ImportUnitCorrection.kgPerLb : 1
        let last = LastAttempt.from(sets: prevSets, unit: unit,
                                    targetReps: previous?.targetReps ?? targetReps,
                                    date: previous?.date ?? profile?.lastTrained ?? .distantPast)
        let adjustment = profile?.autoregulation ?? .neutral
        guard case let .load(value, decision)? = LoadRule.target(
            prior: profile?.estimate, last: last,
            adjustment: adjustment,
            targetReps: targetReps > 0 ? targetReps : nil,
            exerciseName: exerciseName,
            typicalStepLb: profile?.typicalStepLb, unit: unit,
            repBand: repBand)
        else { return nil }

        guard let last else {
            return Result(suggestedWeight: value, delta: 0, label: "from history",
                          rationale: "From your recent logged and imported sets", basis: .history)
        }
        let delta = ((value - last.weight * perLb) * 1000).rounded() / 1000
        // A step-down is never softened, so it keeps its own words.
        let softened = adjustment == .soften && decision != .stepDown && delta < 0
            ? "Sets were left unfinished in recent sessions. Lighter load, finish every set."
            : nil
        if let repBand, LoadRule.bandApplies(repBand, last: last) {
            let rationale: String
            switch decision {
            case .stepUp:
                rationale = "Every set reached \(repBand.upperBound) last time. "
                    + "Step up and start again at \(repBand.lowerBound)."
            case .hold:
                rationale = "Not every set reached \(repBand.upperBound) last time. Same load, add reps."
            case .stepDown:
                rationale = "Reps fell below \(repBand.lowerBound) last time. Back off."
            }
            return Result(suggestedWeight: value, delta: delta, label: signedLabel(delta),
                          rationale: softened ?? rationale, basis: .lastSession, isSoftened: softened != nil)
        }
        if abs(last.reps - targetReps) > repGapLimit {
            return Result(suggestedWeight: value, delta: delta, label: "for \(targetReps) reps",
                          rationale: "Last time was \(last.reps) reps; today asks for \(targetReps).",
                          basis: .repRemap)
        }
        let rationale: String
        switch decision {
        case .stepUp:   rationale = "Hit reps last time. Step up."
        case .hold:     rationale = "Missed reps by 1 last time. Hold and earn them."
        case .stepDown: rationale = "Missed reps by 2 or more last time. Back off."
        }
        return Result(suggestedWeight: value, delta: delta, label: signedLabel(delta),
                      rationale: softened ?? rationale, basis: .lastSession, isSoftened: softened != nil)
    }

    /// The lifter's usual jump (`HistoryProfile.typicalStepLb`) in `unit`,
    /// snapped to 1.25 kg for kg users. Falls back to the table when there is
    /// none, or when it is bigger than both twice the table step and 10% of
    /// the working weight (a sparse history should not produce a +20 lb jump;
    /// a 5 lb dumbbell pair on a 25 lb curl is fine).
    static func personalStep(typicalStepLb: Double?, workingWeight: Double,
                             unit: String, compound: Bool) -> Double {
        let table = bumpFor(unit: unit, compound: compound)
        guard let lb = typicalStepLb, lb > 0 else { return table }
        let step = LoadRule.isKg(unit)
            ? max(1.25, (lb * ImportUnitCorrection.kgPerLb / 1.25).rounded() * 1.25)
            : lb
        return step > max(2 * table, workingWeight * 0.10) ? table : step
    }

    private static func signedLabel(_ v: Double) -> String {
        if v == 0 { return "hold" }
        let prefix = v > 0 ? "+" : "−"
        return prefix + LoadRule.format(abs(v))
    }
}
