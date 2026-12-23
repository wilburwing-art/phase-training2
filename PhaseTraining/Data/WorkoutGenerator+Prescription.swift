// WorkoutGenerator+Prescription.swift
//
// Progressive-overload load math: the "target: X" note the custom-day
// refresh and the authored routines attach to a row. Pure, no state. Sets,
// reps, rest and RPE come from the season engine (`SportSeasonGenerator`).

import Foundation

extension WorkoutGenerator {
    /// "target: 195 lb" style hint — a LOAD to work up to at the prescribed
    /// reps. Priority order:
    ///   1. LLM strategy targetWeightOverrides — explicit prescriptions ("bench at 90%").
    ///   2. `LoadRule.target` from the prior best, last attempt, completion
    ///      pattern and usual step, at the band's midpoint reps. The Log pill
    ///      shows the same number. `repBand` turns on its double progression.
    ///   3. Nothing — no signal, no note.
    static func progressiveOverloadHint(
        for exercise: Exercise,
        context: GeneratorContext,
        memory: TrainingMemory,
        prescribedReps: String,
        strategy: GeneratorStrategy = .auto,
        repBand: ClosedRange<Int>? = nil
    ) -> String? {
        let key = exercise.name.lowercased()
        // Layer 1: explicit LLM override — a load to work up to, as given.
        if let override = strategy.targetWeightOverrides[key] {
            return formatTargetHint(weightLb: override, memory: memory)
        }
        // Layer 2: the shared load rule.
        let unit = memory.usesImperial ? "lb" : "kg"
        let target = LoadRule.target(
            prior: ExerciseKey.lookup(context.priorBest, name: exercise.name),
            last: ExerciseKey.lookup(context.lastAttempt, name: exercise.name),
            adjustment: adjustment(for: exercise, context: context),
            targetReps: repBandMidpoint(prescribedReps),
            exerciseName: exercise.name,
            typicalStepLb: ExerciseKey.lookup(context.loadStepLb, name: exercise.name),
            unit: unit,
            repBand: repBand)
        switch target {
        case let .load(value, _)?: return "target: \(LoadRule.format(value)) \(unit)"
        case let .reps(n)?:        return "target: \(n) reps"
        case nil:                  return nil
        }
    }

    /// The plan note for a row. A band row is priced at the reps Log will ask
    /// for (`LoadRule.bandReps`): the band's midpoint gives another load when
    /// last session sits outside the band.
    static func overloadHint(for row: GeneratedExercise, exercise: Exercise,
                             context: GeneratorContext, memory: TrainingMemory,
                             strategy: GeneratorStrategy = .auto) -> String? {
        let reps = row.repBand.map { band in
            String(LoadRule.bandReps(
                last: ExerciseKey.lookup(context.lastAttempt, name: exercise.name), band: band,
                adjustment: adjustment(for: exercise, context: context)))
        } ?? row.reps
        return progressiveOverloadHint(for: exercise, context: context, memory: memory,
                                       prescribedReps: reps, strategy: strategy, repBand: row.repBand)
    }

    private static func adjustment(for exercise: Exercise,
                                   context: GeneratorContext) -> AutoregulationEngine.Adjustment {
        AutoregulationEngine.classify(ExerciseKey.lookup(context.attemptHistory, name: exercise.name) ?? [])
    }

    /// Midpoint rep count of a prescription string: "5" → 5, "6-12" → 9,
    /// "8-15" → 12. Returns nil for non-numeric bands ("AMRAP", "30s hold").
    static func repBandMidpoint(_ reps: String) -> Int? {
        let parts = reps.split(separator: "-")
        if parts.count == 1, let r = Int(parts[0].trimmingCharacters(in: .whitespaces)) {
            return r
        }
        if parts.count == 2,
           let lo = Int(parts[0].trimmingCharacters(in: .whitespaces)),
           let hi = Int(parts[1].trimmingCharacters(in: .whitespaces)) {
            return Int((Double(lo + hi) / 2).rounded())
        }
        return nil
    }

    /// An LLM override load as a note: nearest 0.5 lb, or whole kg. No rep
    /// count, since the row already shows the prescribed reps.
    private static func formatTargetHint(weightLb: Double, memory: TrainingMemory) -> String {
        if memory.usesImperial {
            return "target: \(LoadRule.format((weightLb * 2).rounded() / 2)) lb"
        }
        return "target: \(LoadRule.format(BodyMetrics.lbToKg(weightLb).rounded())) kg"
    }
}
