// LiftTrendScorecard.swift — frozen lift-trend predictions, their scoring
// against logged sets, and the trend-versus-last-value scorecard
// (PLAN-user-model.md part 4 and "Gates", backlog 2026-12 user model 1.6).
//
// PURE. One prediction per main lift per training week is frozen from
// history up to the freeze date only. It is scored against the first later
// day that lift is logged: the frozen line read at that set's date against
// the last value it had at freeze time.

import Foundation

enum LiftTrendPredictions {

    /// Fill `actual` and `scoredAt` on every open prediction whose lift has a
    /// set dated after `frozenAt` on a non-excluded day. Actual = the highest
    /// e1RM among that lift's sets on the first such calendar day; scoredAt =
    /// the date of that top set. Scored predictions are returned unchanged.
    static func score(_ predictions: [FrozenLiftPrediction], sets: [LoadSet],
                      isExcluded: (Date) -> Bool, calendar: Calendar) -> [FrozenLiftPrediction] {
        guard predictions.contains(where: { $0.actual == nil }) else { return predictions }
        var byLift: [StrengthStandards.CanonicalLift: [(date: Date, e1RM: Double)]] = [:]
        for set in sets where set.weight > 0 {
            guard let lift = StrengthRateFit.mainLift(named: set.exercise) else { continue }
            let e1RM = set.e1RM
            guard e1RM > 0, !isExcluded(set.date) else { continue }
            byLift[lift, default: []].append((set.date, e1RM))
        }
        return predictions.map { p in
            guard p.actual == nil else { return p }
            let after = (byLift[p.lift] ?? []).filter { $0.date > p.frozenAt }
            guard let first = after.min(by: { $0.date < $1.date }) else { return p }
            let sameDay = after.filter { calendar.isDate($0.date, inSameDayAs: first.date) }
            guard let top = sameDay.max(by: {
                $0.e1RM != $1.e1RM ? $0.e1RM < $1.e1RM : $0.date > $1.date
            }) else { return p }
            var scored = p
            scored.actual = top.e1RM
            scored.scoredAt = top.date
            return scored
        }
    }

    /// 4.8: clear `actual` and `scoredAt` on every scored prediction
    /// `shouldReopen` picks, so the next `score` rescores it. Open ones are
    /// returned unchanged.
    static func reopen(_ predictions: [FrozenLiftPrediction],
                       where shouldReopen: (FrozenLiftPrediction) -> Bool) -> [FrozenLiftPrediction] {
        predictions.map { p in
            guard p.actual != nil, shouldReopen(p) else { return p }
            var open = p
            open.actual = nil
            open.scoredAt = nil
            return open
        }
    }

    /// Drop every open prediction frozen in an earlier training week than
    /// `now`, then for each `StrengthRateFit.mainLifts` lift with no prediction
    /// (open or scored) frozen in `now`'s training week, freeze one from
    /// `LiftTrend(sets:isExcluded:calendar:).predict(lift:at: now)`.
    /// lastValue = e1RM of `LiftTrend.latest(lift:at: now)`. Skip the lift
    /// when predict returns nil or there is no last value. `testResults`
    /// weight their days' top sets (3.4).
    static func freeze(_ predictions: [FrozenLiftPrediction], sets: [LoadSet], now: Date,
                       isExcluded: (Date) -> Bool, calendar: Calendar,
                       testResults: [TestResult] = []) -> [FrozenLiftPrediction] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return predictions }
        var next = predictions.filter { $0.actual != nil || $0.frozenAt >= week.start }
        let frozenThisWeek = Set(next.filter { $0.frozenAt >= week.start && $0.frozenAt < week.end }.map(\.lift))
        let missing = StrengthRateFit.mainLifts.filter { !frozenThisWeek.contains($0) }
        guard !missing.isEmpty else { return next }

        let trend = LiftTrend(sets: sets, isExcluded: isExcluded, calendar: calendar,
                              testResults: testResults)
        for lift in missing {
            guard let band = trend.predict(lift: lift, at: now),
                  let last = trend.latest(lift: lift, at: now) else { continue }
            next.append(FrozenLiftPrediction(lift: lift, frozenAt: now, mid: band.mid, low: band.low,
                                             high: band.high, lastValue: last.e1RM,
                                             slopePerDay: band.slopePerDay))
        }
        return next
    }
}

struct LiftTrendScorecard: Equatable, Sendable {
    /// Scored pairs a lift needs before its chart shows (PLAN-user-model.md "Gates").
    static let requiredPairs = 30

    let pairs: Int
    let trendMAE: Double
    let lastValueMAE: Double
    /// pairs >= requiredPairs and trendMAE < lastValueMAE.
    let passes: Bool

    /// Scored predictions only; `lift` nil pools every lift. The chart gate
    /// (PLAN-user-model.md "Gates") is per lift.
    static func from(_ predictions: [FrozenLiftPrediction],
                     lift: StrengthStandards.CanonicalLift? = nil) -> LiftTrendScorecard {
        var n = 0, trendError = 0.0, lastError = 0.0
        for p in predictions where lift == nil || p.lift == lift {
            guard let actual = p.actual, let trend = p.trendValue else { continue }
            n += 1
            trendError += abs(trend - actual)
            lastError += abs(p.lastValue - actual)
        }
        guard n > 0 else { return LiftTrendScorecard(pairs: 0, trendMAE: 0, lastValueMAE: 0, passes: false) }
        let trendMAE = trendError / Double(n)
        let lastValueMAE = lastError / Double(n)
        return LiftTrendScorecard(pairs: n, trendMAE: trendMAE, lastValueMAE: lastValueMAE,
                                  passes: n >= requiredPairs && trendMAE < lastValueMAE)
    }
}
