// StrengthRateFit.swift — per-user strength fitness and fatigue time
// constants, fitted against weekly top-set e1RM on the main lifts
// (PLAN-user-model.md part 3, backlog 2026-12 user model 1.4).
//
// PURE. For each (fitnessDays, fatigueDays) on a log grid the `FormModel`
// recursion runs over daily strength hours; the e1RM response is linear in
// the fitness and fatigue it reads, so per-lift intercepts and the two gains
// come from a small non-negative least squares. Each grid point is scored by
// its residual likelihood plus a log-normal prior centred on
// `FormParams.prior` and weighted as `pseudoObservations` points; the
// estimate is the posterior mean in log space with a 10th to 90th percentile
// range. Below the data gate the prior comes back unchanged.
//
// Independent of `TrainingLoadModel.fit`, whose coarse grid fits landed on
// its corners (PLAN-next-gen.md, B1a).

import Foundation

/// One week's top set on one main lift.
struct StrengthObservation: Equatable, Sendable {
    let lift: StrengthStandards.CanonicalLift
    let date: Date
    let e1RM: Double
}

struct StrengthRateFitResult: Equatable, Sendable {
    let params: FormParams
    let fitnessDaysRange: ClosedRange<Double>
    let fatigueDaysRange: ClosedRange<Double>
    let isLearned: Bool
    let observations: Int
    let qualifyingWeeks: Int
}

enum StrengthRateFit {

    // MARK: - Constants

    /// Lifts whose top sets feed the fit. Pull-ups are out: a bodyweight set
    /// carries no load without body weight.
    static let mainLifts: [StrengthStandards.CanonicalLift] = [.bench, .squat, .deadlift, .ohp]

    static let gridSize = 40
    static let fitnessDaysBounds: ClosedRange<Double> = 10...120
    static let fatigueDaysBounds: ClosedRange<Double> = 1...30
    /// Weight of the prior, in observations.
    static let pseudoObservations = 4.0
    /// Prior spread of ln(days) around `FormParams.prior`.
    static let sigma = 0.5
    /// z for the prior's own 80% band.
    static let priorBandZ = 1.2816
    static let rangeQuantiles = (low: 0.1, high: 0.9)
    static let ridge = 1e-9
    static let sseFloor = 1e-6
    /// Days at the start of the span whose mean strength hours seed both states.
    static let seedDays = 28

    /// Gate: weeks with at least `minStrengthDaysPerWeek` strength days.
    static let minQualifyingWeeks = 8
    static let minStrengthDaysPerWeek = 2
    static let minObservations = 6

    // MARK: - Observations

    /// The main lift an exercise name logs, if any.
    static func mainLift(named name: String) -> StrengthStandards.CanonicalLift? {
        mainLifts.first { $0.matches(name: name) }
    }

    /// One observation per main lift per calendar week: the set with the
    /// highest e1RM, dated at that set. Sets on an excluded day, with weight
    /// 0, or on a name no main lift matches are skipped.
    static func weeklyTopSets(
        sets: [LoadSet],
        isExcluded: (Date) -> Bool = { _ in false },
        calendar: Calendar = .current
    ) -> [StrengthObservation] {
        struct Key: Hashable { let lift: StrengthStandards.CanonicalLift; let week: Date }
        var best: [Key: StrengthObservation] = [:]
        for set in sets where set.weight > 0 {
            guard let lift = mainLift(named: set.exercise),
                  !isExcluded(set.date),
                  let week = calendar.dateInterval(of: .weekOfYear, for: set.date)?.start else { continue }
            let e1RM = set.e1RM
            guard e1RM > 0 else { continue }
            let key = Key(lift: lift, week: week)
            if let current = best[key], current.e1RM >= e1RM { continue }
            best[key] = StrengthObservation(lift: lift, date: set.date, e1RM: e1RM)
        }
        return best.values.sorted {
            $0.date != $1.date ? $0.date < $1.date : $0.lift.rawValue < $1.lift.rawValue
        }
    }

    // MARK: - Fit

    static func fit(
        sets: [LoadSet],
        loadEvents: [QualityLoadEvent],
        isExcluded: (Date) -> Bool = { _ in false },
        calendar: Calendar = .current
    ) -> StrengthRateFitResult {
        fit(observations: weeklyTopSets(sets: sets, isExcluded: isExcluded, calendar: calendar),
            loadEvents: loadEvents, calendar: calendar)
    }

    static func fit(
        observations: [StrengthObservation],
        loadEvents: [QualityLoadEvent],
        calendar: Calendar = .current
    ) -> StrengthRateFitResult {
        let weeks = qualifyingWeeks(loadEvents: loadEvents, calendar: calendar)
        let learned = weeks >= minQualifyingWeeks && observations.count >= minObservations
        guard learned, let posterior = posterior(observations: observations, loadEvents: loadEvents,
                                                 calendar: calendar) else {
            return StrengthRateFitResult(
                params: .prior,
                fitnessDaysRange: priorBand(FormParams.prior.fitnessDays),
                fatigueDaysRange: priorBand(FormParams.prior.fatigueDays),
                isLearned: false,
                observations: observations.count,
                qualifyingWeeks: weeks)
        }
        return StrengthRateFitResult(
            params: FormParams(fitnessDays: posterior.fitnessDays, fatigueDays: posterior.fatigueDays,
                               gain: FormParams.prior.gain),
            fitnessDaysRange: posterior.fitnessRange,
            fatigueDaysRange: posterior.fatigueRange,
            isLearned: true,
            observations: observations.count,
            qualifyingWeeks: weeks)
    }

    /// Calendar weeks with `minStrengthDaysPerWeek` or more days of strength load.
    static func qualifyingWeeks(loadEvents: [QualityLoadEvent], calendar: Calendar = .current) -> Int {
        var daysByWeek: [Date: Set<Date>] = [:]
        for event in loadEvents where (event.minutes[.strength] ?? 0) > 0 {
            guard let week = calendar.dateInterval(of: .weekOfYear, for: event.date)?.start else { continue }
            daysByWeek[week, default: []].insert(calendar.startOfDay(for: event.date))
        }
        return daysByWeek.values.filter { $0.count >= minStrengthDaysPerWeek }.count
    }

    /// Log-spaced grid values over `bounds`.
    static func grid(_ bounds: ClosedRange<Double>) -> [Double] {
        let lo = log(bounds.lowerBound), hi = log(bounds.upperBound)
        return (0..<gridSize).map { exp(lo + (hi - lo) * Double($0) / Double(gridSize - 1)) }
    }

    private static func priorBand(_ days: Double) -> ClosedRange<Double> {
        exp(log(days) - priorBandZ * sigma)...exp(log(days) + priorBandZ * sigma)
    }

    // MARK: - Posterior over the grid

    private struct Posterior {
        let fitnessDays: Double
        let fatigueDays: Double
        let fitnessRange: ClosedRange<Double>
        let fatigueRange: ClosedRange<Double>
    }

    private static func posterior(
        observations: [StrengthObservation],
        loadEvents: [QualityLoadEvent],
        calendar: Calendar
    ) -> Posterior? {
        guard let series = DailySeries(observations: observations, loadEvents: loadEvents,
                                       calendar: calendar) else { return nil }
        let n = Double(observations.count)

        // Response on a relative scale, pooled over lifts.
        var sums: [StrengthStandards.CanonicalLift: (total: Double, count: Double)] = [:]
        for o in observations {
            sums[o.lift, default: (0, 0)].total += o.e1RM
            sums[o.lift, default: (0, 0)].count += 1
        }
        let lifts = sums.keys.sorted { $0.rawValue < $1.rawValue }
        let liftIndex = Dictionary(uniqueKeysWithValues: lifts.enumerated().map { ($1, $0) })
        let y = observations.map { $0.e1RM / (sums[$0.lift]!.total / sums[$0.lift]!.count) }
        let group = observations.map { liftIndex[$0.lift]! }

        let lnPriorF = log(FormParams.prior.fitnessDays)
        let lnPriorG = log(FormParams.prior.fatigueDays)
        var points: [(lnF: Double, lnG: Double, nlp: Double)] = []
        for tF in grid(fitnessDaysBounds) {
            for tG in grid(fatigueDaysBounds) where tG < tF {
                let (fitness, fatigue) = series.states(fitnessDays: tF, fatigueDays: tG)
                let sse = constrainedSSE(y: y, group: group, groups: lifts.count,
                                         fitness: fitness, fatigue: fatigue)
                let lnF = log(tF), lnG = log(tG)
                let prior = ((lnF - lnPriorF) * (lnF - lnPriorF) + (lnG - lnPriorG) * (lnG - lnPriorG))
                    / (sigma * sigma)
                let nlp = (n / 2) * log(sse / n + sseFloor) + (pseudoObservations / 2) * prior
                points.append((lnF, lnG, nlp))
            }
        }
        guard let minNLP = points.map(\.nlp).min() else { return nil }
        let raw = points.map { exp(-($0.nlp - minNLP)) }
        let total = raw.reduce(0, +)
        let weights = raw.map { $0 / total }

        var meanF = 0.0, meanG = 0.0
        for (p, w) in zip(points, weights) {
            meanF += w * p.lnF
            meanG += w * p.lnG
        }
        let fitnessRange = weightedRange(zip(points.map(\.lnF), weights))
        let fatigueRange = weightedRange(zip(points.map(\.lnG), weights))
        return Posterior(fitnessDays: exp(meanF), fatigueDays: exp(meanG),
                         fitnessRange: exp(fitnessRange.lowerBound)...exp(fitnessRange.upperBound),
                         fatigueRange: exp(fatigueRange.lowerBound)...exp(fatigueRange.upperBound))
    }

    /// 10th to 90th weighted percentile of one marginal: the first grid value
    /// whose cumulative weight reaches each quantile.
    private static func weightedRange<S: Sequence>(_ pairs: S) -> ClosedRange<Double>
    where S.Element == (Double, Double) {
        var marginal: [Double: Double] = [:]
        for (value, w) in pairs { marginal[value, default: 0] += w }
        let sorted = marginal.sorted { $0.key < $1.key }
        func quantile(_ q: Double) -> Double {
            var cumulative = 0.0
            for (value, w) in sorted {
                cumulative += w
                if cumulative >= q - 1e-12 { return value }
            }
            return sorted.last?.key ?? 0
        }
        return quantile(rangeQuantiles.low)...quantile(rangeQuantiles.high)
    }

    // MARK: - Least squares

    /// SSE of `y = a[group] + k1 * fitness - k2 * fatigue` with k1, k2 >= 0:
    /// the lowest SSE over the feasible active sets (both free, k1 = 0,
    /// k2 = 0, both 0).
    private static func constrainedSSE(y: [Double], group: [Int], groups: Int,
                                       fitness: [Double], fatigue: [Double]) -> Double {
        var best = Double.infinity
        for (useF, useG) in [(true, true), (false, true), (true, false), (false, false)] {
            var extra: [[Double]] = []
            if useF { extra.append(fitness) }
            if useG { extra.append(fatigue.map { -$0 }) }
            let p = groups + extra.count
            let row: (Int) -> [Double] = { i in
                var r = [Double](repeating: 0, count: p)
                r[group[i]] = 1
                for (j, column) in extra.enumerated() { r[groups + j] = column[i] }
                return r
            }
            var xtx = [[Double]](repeating: [Double](repeating: 0, count: p), count: p)
            var xty = [Double](repeating: 0, count: p)
            var rows: [[Double]] = []
            for i in y.indices {
                let r = row(i)
                rows.append(r)
                for a in 0..<p {
                    xty[a] += r[a] * y[i]
                    for b in 0..<p { xtx[a][b] += r[a] * r[b] }
                }
            }
            for a in 0..<p { xtx[a][a] += ridge }
            guard let beta = solve(xtx, xty) else { continue }
            if !extra.isEmpty, beta[groups...].contains(where: { $0 < 0 }) { continue }
            var sse = 0.0
            for (i, r) in rows.enumerated() {
                let fitted = zip(r, beta).reduce(0) { $0 + $1.0 * $1.1 }
                sse += (y[i] - fitted) * (y[i] - fitted)
            }
            best = min(best, sse)
        }
        return best
    }

    /// Gaussian elimination with partial pivoting. Nil on a singular system.
    private static func solve(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        var m = a, v = b
        let n = v.count
        for col in 0..<n {
            guard let pivot = (col..<n).max(by: { abs(m[$0][col]) < abs(m[$1][col]) }),
                  abs(m[pivot][col]) > 0 else { return nil }
            m.swapAt(col, pivot)
            v.swapAt(col, pivot)
            for r in (col + 1)..<n {
                let f = m[r][col] / m[col][col]
                guard f != 0 else { continue }
                for c in col..<n { m[r][c] -= f * m[col][c] }
                v[r] -= f * v[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for r in stride(from: n - 1, through: 0, by: -1) {
            var s = v[r]
            for c in (r + 1)..<n { s -= m[r][c] * x[c] }
            x[r] = s / m[r][r]
        }
        return x
    }

    // MARK: - Daily series

    /// Daily strength hours from one day before the first load or
    /// observation to the last observation, and each observation's day index.
    private struct DailySeries {
        let hours: [Double]
        let observationDays: [Int]
        let seed: Double

        init?(observations: [StrengthObservation], loadEvents: [QualityLoadEvent], calendar: Calendar) {
            let loads = loadEvents.compactMap { e -> (day: Date, hours: Double)? in
                guard let minutes = e.minutes[.strength], minutes > 0 else { return nil }
                return (calendar.startOfDay(for: e.date), minutes / 60)
            }
            let obsDays = observations.map { calendar.startOfDay(for: $0.date) }
            guard let earliest = (loads.map(\.day) + obsDays).min(),
                  let lastObs = obsDays.max(),
                  let start = calendar.date(byAdding: .day, value: -1, to: earliest) else { return nil }
            func index(_ day: Date) -> Int {
                calendar.dateComponents([.day], from: start, to: day).day ?? 0
            }
            let count = index(lastObs) + 1
            var hours = [Double](repeating: 0, count: count)
            var seedTotal = 0.0
            for load in loads {
                let i = index(load.day)
                if i < StrengthRateFit.seedDays { seedTotal += load.hours }
                if i < count { hours[i] += load.hours }
            }
            self.hours = hours
            self.observationDays = obsDays.map(index)
            self.seed = seedTotal / Double(StrengthRateFit.seedDays)
        }

        /// Fitness and fatigue at the start of each observation's day.
        func states(fitnessDays: Double, fatigueDays: Double) -> (fitness: [Double], fatigue: [Double]) {
            let fitnessK = 1 - exp(-1 / fitnessDays)
            let fatigueK = 1 - exp(-1 / fatigueDays)
            var fitnessAt = [Double](repeating: 0, count: hours.count)
            var fatigueAt = [Double](repeating: 0, count: hours.count)
            var fitness = seed, fatigue = seed
            for (day, load) in hours.enumerated() {
                fitnessAt[day] = fitness
                fatigueAt[day] = fatigue
                fitness += (load - fitness) * fitnessK
                fatigue += (load - fatigue) * fatigueK
            }
            return (observationDays.map { fitnessAt[$0] }, observationDays.map { fatigueAt[$0] })
        }
    }
}
