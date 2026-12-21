// LogScreenHelpers.swift — Pure logic + formatters for LogScreen.
//
// Extracted from LogScreen.swift (Tier 3 split). Weight-column
// display rules, progression-suggestion mapping, weight + reps propagation,
// bulk-mark-done, and the static
// time formatters. No view code.

import SwiftUI

/// The line that tells a metric lifter to type pounds. Rows logged in the app
/// stay in lbs whatever the unit setting (owner decision 2026-12-16).
enum LogUnitNote {
    static let text = "Weights are logged in lbs"

    /// True when the setting is metric and at least one weight column reads
    /// lbs. Follows `LogScreen.weightColumnLabel`: an empty unit reads lbs, and
    /// a bodyweight row reads "+lbs" once its weight field is showing.
    /// `weightEntry` holds the indices of bodyweight rows opened for weight.
    static func shows(exercises: [LoggedExercise], weightEntry: Set<Int> = [], usesImperial: Bool) -> Bool {
        guard !usesImperial else { return false }
        return exercises.enumerated().contains { idx, ex in
            if ex.isBodyweight {
                return weightEntry.contains(idx) || ex.sets.contains { !$0.weight.isEmpty }
            }
            return ex.unit.isEmpty || ex.unit == "lbs"
        }
    }
}

extension LogScreen {
    /// Whether the weight column shows an editable number field for this
    /// exercise. Always true for weighted exercises. Bodyweight exercises
    /// collapse to a "BW" label unless the user opted into weight entry or a
    /// set already carries a weight (a weighted round logged earlier).
    func showsWeightInput(exIdx: Int) -> Bool {
        guard session.exercises.indices.contains(exIdx) else { return true }
        let ex = session.exercises[exIdx]
        if !ex.isBodyweight { return true }
        if weightEntryExercises.contains(exIdx) { return true }
        return ex.sets.contains { !$0.weight.isEmpty }
    }

    /// Header text for the weight column: the exercise's unit normally, "BW"
    /// for a collapsed bodyweight exercise, "+lbs" once weight entry is shown.
    func weightColumnLabel(exIdx: Int) -> String {
        guard session.exercises.indices.contains(exIdx) else { return "lbs" }
        let ex = session.exercises[exIdx]
        if ex.isBodyweight {
            return showsWeightInput(exIdx: exIdx) ? "+lbs" : "BW"
        }
        return ex.unit.isEmpty ? "lbs" : ex.unit
    }

    struct ProgressionPillModel {
        let text: String
        let tint: Color
        var rationale: String? = nil
        var showsRationale = false
    }

    func computeProgressionSuggestion(for ex: LoggedExercise) -> ProgressionPillModel? {
        // A max-hang test outranks set history on the protocols it covers.
        if ex.isBodyweight, let hang = store.hangboardLoad?(ex.name) {
            let load = SessionStore.weightString(abs(hang.addedLb))
            let what = hang.addedLb > 0 ? "+\(load) lbs"
                : hang.addedLb < 0 ? "take off \(load) lbs" : "body weight"
            return ProgressionPillModel(text: "MAX HANG · \(what) · \(hang.percentLabel)", tint: .accent)
        }
        // The plan note's rule (`LoadRule`) on last session's sets, judged
        // against what that session asked. Never logged here: the same rule
        // on proven strength from the whole history, imports included.
        guard let r = ProgressionSuggestion.suggest(
            prevSets: ex.prevSets,
            targetReps: ex.targetReps,
            exerciseName: ex.name,
            unit: ex.unit,
            profile: store.historyProfile.profile(forExerciseNamed: ex.name),
            previous: store.previousSession(forExerciseNamed: ex.name, prevSets: ex.prevSets),
            repBand: ex.repBand
        ) else { return nil }
        let weightStr = r.suggestedWeightString
        switch r.basis {
        case .history where ex.isBodyweight:
            return nil
        case .history, .repRemap:
            // A lighter load for more reps is not a back-off.
            return ProgressionPillModel(text: "SUGGESTED · \(weightStr) \(ex.unit) · \(r.label)", tint: .accent)
        case .lastSession:
            break
        }
        let label: String
        let tint: Color
        if r.isSoftened {
            return ProgressionPillModel(text: "LIGHTER · \(weightStr) \(ex.unit)", tint: .accent,
                                        rationale: r.rationale, showsRationale: true)
        }
        switch r.delta {
        case let d where d > 0:
            label = "SUGGESTED · \(weightStr) \(ex.unit) · \(r.label)"
            tint = .accent
        case let d where d < 0:
            label = "BACK OFF · \(weightStr) \(ex.unit) · \(r.label)"
            tint = .danger
        default:
            label = "HOLD · \(weightStr) \(ex.unit). Earn the reps"
            tint = .ink2
        }
        return ProgressionPillModel(text: label, tint: tint, rationale: r.rationale)
    }

    /// The two set columns that forward-fill as the user types. Weight has
    /// worked this way since the log shipped; reps joined it because the same
    /// thing is true of them — a lifter who does 8 on set 1 is usually about to
    /// log 8 again, and typing it into every row is the same wasted work.
    /// The raw value namespaces the debounce keys so an edit to one column
    /// never cancels the other's pending fill.
    enum SetColumn: String {
        case weight = "w"
        case reps = "r"

        var keyPath: WritableKeyPath<LoggedSet, String> {
            switch self {
            case .weight: return \.weight
            case .reps:   return \.reps
            }
        }
    }

    /// Debounce a column's forward-fill until typing pauses, so partial values
    /// (1, 13, 135) don't briefly land in the sets below. The pre-burst
    /// `oldValue` is captured on the first change of a burst — by the last
    /// keystroke the immediate `oldValue` is the user's own half-typed number,
    /// which would match nothing downstream.
    func schedulePropagation(exIdx: Int, setIdx: Int, column: SetColumn,
                             oldValue: String, newValue: String) {
        let key = "\(column.rawValue)-\(exIdx)-\(setIdx)"
        if setPropagateTasks[key] == nil { setPropagateOld[key] = oldValue }
        setPropagateTasks[key]?.cancel()
        setPropagateTasks[key] = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            propagateSetColumn(exIdx: exIdx, fromSetIdx: setIdx, column: column,
                               oldValue: setPropagateOld[key] ?? oldValue,
                               newValue: newValue)
            setPropagateTasks[key] = nil
            setPropagateOld[key] = nil
        }
    }

    /// After the user edits a set's weight or reps, copy the new value into any
    /// later set in the same exercise that is still empty or still matched the
    /// previous value. The rule itself lives on the set array
    /// (`propagateForward`), so it is testable without a view.
    func propagateSetColumn(exIdx: Int, fromSetIdx: Int, column: SetColumn,
                            oldValue: String, newValue: String) {
        // The debounced caller can fire after an index change (delete/reorder),
        // so guard the exercise index before touching it.
        guard session.exercises.indices.contains(exIdx) else { return }
        session.exercises[exIdx].sets.propagateForward(
            column.keyPath, from: fromSetIdx, replacing: oldValue, with: newValue
        )
    }

    /// Propagate the most-recent filled weight + reps into any empty set and
    /// mark every set in this exercise done. No haptic / rest side-effects —
    /// callers own those. Set 1 is usually pre-filled, so sets 2-N inherit even
    /// when the user only edited set 1.
    func markAllSetsDone(exIdx: Int) {
        var updated = session
        Self.markAllSetsDone(in: &updated, exIdx: exIdx)
        session = updated
    }

    /// The per-exercise rule, applied to a local copy so a whole-workout log
    /// assigns `session` (and saves) once.
    static func markAllSetsDone(in session: inout ActiveSession, exIdx: Int) {
        var sourceWeight: String? = nil
        var sourceReps: String? = nil
        for set in session.exercises[exIdx].sets {
            if !set.weight.isEmpty { sourceWeight = set.weight }
            if !set.reps.isEmpty { sourceReps = set.reps }
        }
        for setIdx in session.exercises[exIdx].sets.indices {
            if session.exercises[exIdx].sets[setIdx].weight.isEmpty, let w = sourceWeight {
                session.exercises[exIdx].sets[setIdx].weight = w
            }
            if session.exercises[exIdx].sets[setIdx].reps.isEmpty, let r = sourceReps {
                session.exercises[exIdx].sets[setIdx].reps = r
            }
            session.exercises[exIdx].sets[setIdx].done = true
        }
    }

    // MARK: - Formatters

    static func fmtTime(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func fmtElapsed(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%d:%02d:%02d", h, m, s)
    }
}
