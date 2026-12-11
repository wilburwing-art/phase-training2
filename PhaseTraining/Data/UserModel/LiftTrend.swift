// LiftTrend.swift — per-lift e1RM trend with an 80% prediction band
// (PLAN-user-model.md part 4, backlog 2026-12 user model 1.5).
//
// PURE. For each main lift, a recency-weighted least squares line through the
// weekly top-set e1RM of the last 12 weeks, read at the prediction date. The
// band is the weighted-regression prediction interval with a noise floor, so
// a flat, noiseless history still gets a band. Nothing dated after the
// prediction date is read: a prediction frozen at rollover can be scored
// later without peeking (1.6).
//
// Test weeks (3.4): an observation counts `testWeight` times when a test
// result for its lift falls on the same calendar day, dated no later than
// the prediction date. The weight follows the week's top set: in a week
// whose top set came from another day than the test, that top set keeps
// weight 1 and the test itself does not feed the line.

import Foundation

struct LiftTrendBand: Equatable, Sendable {
    let mid: Double
    let low: Double
    let high: Double
    /// The fitted line's slope in e1RM per day.
    let slopePerDay: Double
    /// Observations inside the window that fed the line.
    let points: Int
}

struct LiftTrend: Sendable {

    // MARK: - Constants

    static let windowDays = 84.0
    /// Recency weight halves every `halfLifeDays` before the prediction date.
    static let halfLifeDays = 42.0
    static let minPoints = 4
    /// The residual spread never reads below this fraction of the weighted
    /// mean e1RM: a logged top set varies day to day.
    static let noiseFloorFraction = 0.02
    /// Recency-weight multiplier for an observation on a test-result day.
    static let testWeight = 2.0

    private static let secondsPerDay = 86_400.0

    /// Two-sided 80% Student t quantiles, by degrees of freedom.
    private static let tTable: [(df: Int, t: Double)] = [
        (1, 3.078), (2, 1.886), (3, 1.638), (4, 1.533), (5, 1.476), (6, 1.440),
        (7, 1.415), (8, 1.397), (9, 1.383), (10, 1.372), (12, 1.356), (15, 1.341),
        (20, 1.325), (30, 1.310),
    ]
    private static let tAbove30 = 1.282

    // MARK: - State

    private enum Source: Sendable {
        case observations([StrengthStandards.CanonicalLift: [StrengthObservation]])
        /// Raw sets, exclusions already dropped. Weekly top sets are taken per
        /// prediction date, so a heavier set later in that week cannot replace
        /// the week's observation.
        case sets([LoadSet], Calendar)
    }

    private let source: Source
    private let testResults: [TestResult]
    private let calendar: Calendar

    init(observations: [StrengthObservation], testResults: [TestResult] = [],
         calendar: Calendar = .current) {
        source = .observations(Dictionary(grouping: observations, by: \.lift))
        self.testResults = testResults
        self.calendar = calendar
    }

    init(sets: [LoadSet], isExcluded: (Date) -> Bool = { _ in false }, calendar: Calendar = .current,
         testResults: [TestResult] = []) {
        source = .sets(sets.filter { !isExcluded($0.date) }, calendar)
        self.testResults = testResults
        self.calendar = calendar
    }

    /// `lift`'s observations dated on or before `date`, oldest first.
    private func observations(lift: StrengthStandards.CanonicalLift, through date: Date) -> [StrengthObservation] {
        switch source {
        case .observations(let byLift):
            return (byLift[lift] ?? []).filter { $0.date <= date }.sorted { $0.date < $1.date }
        case .sets(let sets, let calendar):
            return StrengthRateFit.weeklyTopSets(sets: sets.filter { $0.date <= date }, calendar: calendar)
                .filter { $0.lift == lift }
        }
    }

    /// The latest observation for `lift` dated on or before `date`.
    func latest(lift: StrengthStandards.CanonicalLift, at date: Date) -> StrengthObservation? {
        observations(lift: lift, through: date).last
    }

    // MARK: - Prediction

    /// The trend's e1RM for `lift` at `date` with an 80% band. Nil under
    /// `minPoints` observations in the window ending at `date`, or when they
    /// span less than a day.
    func predict(lift: StrengthStandards.CanonicalLift, at date: Date) -> LiftTrendBand? {
        let windowStart = date.addingTimeInterval(-Self.windowDays * Self.secondsPerDay)
        let points = observations(lift: lift, through: date).filter { $0.date > windowStart }
        guard points.count >= Self.minPoints,
              let first = points.map(\.date).min(), let last = points.map(\.date).max(),
              last.timeIntervalSince(first) >= Self.secondsPerDay else { return nil }

        let x = points.map { $0.date.timeIntervalSince(date) / Self.secondsPerDay }
        let y = points.map(\.e1RM)
        let testDays = testResults.filter { $0.lift == lift && $0.date <= date }.map(\.date)
        let w = zip(points, x).map { point, xi in
            let isTest = testDays.contains { calendar.isDate($0, inSameDayAs: point.date) }
            return pow(0.5, -xi / Self.halfLifeDays) * (isTest ? Self.testWeight : 1)
        }
        let wSum = w.reduce(0, +)
        let v = w.map { $0 / wSum }

        let xbar = zip(v, x).reduce(0) { $0 + $1.0 * $1.1 }
        let ybar = zip(v, y).reduce(0) { $0 + $1.0 * $1.1 }
        let d = x.map { $0 - xbar }
        let sxx = zip(v, d).reduce(0) { $0 + $1.0 * $1.1 * $1.1 }
        guard sxx > 0 else { return nil }
        let sxy = (0..<points.count).reduce(0) { $0 + v[$1] * d[$1] * (y[$1] - ybar) }
        let slope = sxy / sxx
        let intercept = ybar - slope * xbar

        let sumV2 = v.reduce(0) { $0 + $1 * $1 }
        let nEff = 1 / sumV2
        let residualSS = (0..<points.count).reduce(0) { acc, i in
            let r = y[i] - (intercept + slope * x[i])
            return acc + v[i] * r * r
        }
        let s2 = residualSS * nEff / max(nEff - 2, 1)
        let s = max(sqrt(s2), Self.noiseFloorFraction * ybar)

        let sumV2D2 = zip(v, d).reduce(0) { $0 + $1.0 * $1.0 * $1.1 * $1.1 }
        let variance = s * s * (1 + sumV2 + xbar * xbar * sumV2D2 / (sxx * sxx))
        let halfWidth = Self.tQuantile(df: max(1, Int((nEff - 2).rounded(.down)))) * sqrt(variance)

        return LiftTrendBand(mid: intercept,
                             low: max(0, intercept - halfWidth),
                             high: intercept + halfWidth,
                             slopePerDay: slope,
                             points: points.count)
    }

    /// The largest tabulated df not above `df`; 1.282 above 30.
    static func tQuantile(df: Int) -> Double {
        if df > 30 { return tAbove30 }
        return tTable.last(where: { $0.df <= df })?.t ?? tTable[0].t
    }
}
