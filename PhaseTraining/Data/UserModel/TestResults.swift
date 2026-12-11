// TestResults.swift — keeps the top set of each test-week session
// (backlog 2026-12 user model 3.4).
//
// PURE. A saved session is a test when its day's planned routine is a
// test-week routine and the lifter ran it (as planned or modified). Its
// heaviest-by-e1RM set of that routine's lift becomes one `TestResult`, with
// the frozen trend line read at the session date as `predicted`.

import Foundation

enum TestResults {

    /// `existing` with this session's result replaced. A `.switched`,
    /// `.unplanned` or `.abandoned` day, a routine that is no test, or a test
    /// with no loaded set of its lift leaves only the removal of any earlier
    /// entry for the session.
    static func record(session: SavedSession,
                       outcome: DayOutcome,
                       predictions: [FrozenLiftPrediction],
                       existing: [TestResult],
                       liftForRoutineId: (Int) -> StrengthStandards.CanonicalLift?) -> [TestResult] {
        var next = existing.filter { $0.sessionId != session.id }
        guard outcome.kind == .asPlanned || outcome.kind == .modified,
              let routineId = outcome.plannedRoutineId,
              let lift = liftForRoutineId(routineId) else { return next }

        let top = TwinInputs.sets(from: [session])
            .filter { $0.weight > 0 && StrengthRateFit.mainLift(named: $0.exercise) == lift }
            .max { a, b in a.e1RM != b.e1RM ? a.e1RM < b.e1RM : a.weight < b.weight }
        guard let top else { return next }

        let date = session.startTime
        let predicted = predictions
            .filter { $0.lift == lift && $0.frozenAt <= date }
            .max { $0.frozenAt < $1.frozenAt }
            .map { $0.mid + ($0.slopePerDay ?? 0) * date.timeIntervalSince($0.frozenAt) / 86_400 }

        next.append(TestResult(lift: lift, date: date, weight: top.weight, reps: top.reps,
                               e1RM: top.e1RM, sessionId: session.id, predicted: predicted))
        return next
    }
}
