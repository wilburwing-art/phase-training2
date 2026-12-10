// StrengthRateFitTests.swift — per-user strength time constants (user model 1.4).

import XCTest
@testable import PhaseTraining

final class StrengthRateFitTests: XCTestCase {

    private let monday = Date(timeIntervalSince1970: 1_759_104_000) // 2025-09-29, a Monday UTC
    private let day: TimeInterval = 86_400

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }

    private func at(_ dayIndex: Int, hour: Double = 0) -> Date {
        monday.addingTimeInterval(Double(dayIndex) * day + hour * 3600)
    }

    // MARK: - Synthetic athlete

    /// Deterministic LCG (Numerical Recipes constants).
    private struct LCG {
        var state: UInt64
        mutating func uniform() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        mutating func normal() -> Double {
            let u1 = max(uniform(), 1e-12), u2 = uniform()
            return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
        }
    }

    private struct Athlete {
        var sets: [LoadSet]
        var loadEvents: [QualityLoadEvent]
        /// Number of top-set observations that fall in each week.
        var observationsPerWeek: Int
    }

    private static let plantedFitnessDays = 25.0
    private static let plantedFatigueDays = 3.5
    private static let k1 = 0.6
    private static let k2 = 0.5
    private static let base: [StrengthStandards.CanonicalLift: Double] =
        [.bench: 225, .squat: 315, .deadlift: 405, .ohp: 135]

    /// Lift days Mon, Wed, Fri; bench and overhead press Monday, squat
    /// Wednesday, deadlift Friday. Session length cycles 30, 60, 90, 45
    /// minutes, each held two weeks (an 8-week block), with a few minutes of
    /// jitter. A 4-week cycle of 50, 65, 80, 35 left the 25-day fitness
    /// constant unidentified (fit 35.8, range 27.7 to 46.1): at that period a
    /// longer constant changes the fitness curve's amplitude, which k1
    /// absorbs, more than its phase. e1RM follows
    /// the planted curve read at the start of each lift day, with 0.3% noise.
    /// Weeks in `corrupted` log every top set 25% low.
    private func athlete(weeks: Int, corrupted: Set<Int> = [], seed: UInt64 = 42) -> Athlete {
        var rng = LCG(state: seed)
        let blockMinutes = [30.0, 60, 90, 45]
        let schedule: [(offset: Int, lifts: [StrengthStandards.CanonicalLift])] =
            [(0, [.bench, .ohp]), (2, [.squat]), (4, [.deadlift])]

        // Span as the fit builds it: from the day before the first lift day.
        let spanDays = weeks * 7 + 1
        var hours = [Double](repeating: 0, count: spanDays)
        var events: [QualityLoadEvent] = []
        for w in 0..<weeks {
            for slot in schedule {
                let minutes = blockMinutes[(w / 2) % 4] + (rng.uniform() * 8 - 4)
                let d = w * 7 + slot.offset
                hours[d + 1] = minutes / 60
                events.append(QualityLoadEvent(date: at(d), minutes: [.strength: minutes, .tissue: minutes / 2]))
            }
        }
        let seed = hours.prefix(StrengthRateFit.seedDays).reduce(0, +) / Double(StrengthRateFit.seedDays)
        let fitnessK = 1 - exp(-1 / Self.plantedFitnessDays)
        let fatigueK = 1 - exp(-1 / Self.plantedFatigueDays)
        var fitnessAt = [Double](repeating: 0, count: spanDays)
        var fatigueAt = [Double](repeating: 0, count: spanDays)
        var f = seed, g = seed
        for i in 0..<spanDays {
            fitnessAt[i] = f
            fatigueAt[i] = g
            f += (hours[i] - f) * fitnessK
            g += (hours[i] - g) * fatigueK
        }

        var sets: [LoadSet] = []
        for w in 0..<weeks {
            for slot in schedule {
                let d = w * 7 + slot.offset
                for lift in slot.lifts {
                    let truth = Self.base[lift]! * (1 + Self.k1 * fitnessAt[d + 1] - Self.k2 * fatigueAt[d + 1])
                    var e1RM = truth * (1 + 0.003 * rng.normal())
                    if corrupted.contains(w) { e1RM *= 0.75 }
                    let top = e1RM / (1 + 5.0 / 30)
                    let date = at(d, hour: 17)
                    sets.append(LoadSet(date: date, exercise: lift.label, weight: top * 0.6, reps: 8))
                    sets.append(LoadSet(date: date, exercise: lift.label, weight: top, reps: 5))
                    sets.append(LoadSet(date: date, exercise: lift.label, weight: top * 0.85, reps: 5))
                }
            }
        }
        return Athlete(sets: sets, loadEvents: events, observationsPerWeek: 4)
    }

    private func fit(_ a: Athlete, isExcluded: (Date) -> Bool = { _ in false }) -> StrengthRateFitResult {
        StrengthRateFit.fit(sets: a.sets, loadEvents: a.loadEvents, isExcluded: isExcluded, calendar: utc)
    }

    private func relativeError(_ value: Double, _ truth: Double) -> Double {
        abs(value - truth) / truth
    }

    // MARK: - 1. Recovery

    func test_sixteenWeeks_recoversPlantedConstantsWithin20Percent() {
        let result = fit(athlete(weeks: 16))
        let p = result.params
        let message = "fitted \(p.fitnessDays)/\(p.fatigueDays), ranges \(result.fitnessDaysRange) / \(result.fatigueDaysRange)"

        XCTAssertTrue(result.isLearned, message)
        XCTAssertEqual(result.observations, 64)
        XCTAssertEqual(result.qualifyingWeeks, 16)
        XCTAssertLessThan(relativeError(p.fitnessDays, Self.plantedFitnessDays), 0.20, message)
        XCTAssertLessThan(relativeError(p.fatigueDays, Self.plantedFatigueDays), 0.20, message)
        XCTAssertEqual(p.gain, FormParams.prior.gain)
        XCTAssertTrue(result.fitnessDaysRange.contains(p.fitnessDays), message)
        XCTAssertTrue(result.fatigueDaysRange.contains(p.fatigueDays), message)
        XCTAssertLessThan(p.fatigueDays, p.fitnessDays)
        XCTAssertTrue(StrengthRateFit.fitnessDaysBounds.contains(p.fitnessDays))
        XCTAssertTrue(StrengthRateFit.fatigueDaysBounds.contains(p.fatigueDays))
    }

    // MARK: - 2. Gate on short history

    func test_fourWeeks_returnsThePrior() {
        let result = fit(athlete(weeks: 4))
        XCTAssertFalse(result.isLearned)
        XCTAssertEqual(result.params, .prior)
        XCTAssertEqual(result.qualifyingWeeks, 4)
        XCTAssertEqual(result.observations, 16)
        let z = StrengthRateFit.priorBandZ * StrengthRateFit.sigma
        XCTAssertEqual(result.fitnessDaysRange.lowerBound, 42 * exp(-z), accuracy: 1e-9)
        XCTAssertEqual(result.fitnessDaysRange.upperBound, 42 * exp(z), accuracy: 1e-9)
        XCTAssertEqual(result.fatigueDaysRange.lowerBound, 7 * exp(-z), accuracy: 1e-9)
        XCTAssertEqual(result.fatigueDaysRange.upperBound, 7 * exp(z), accuracy: 1e-9)
    }

    // MARK: - 3. Excluded range

    func test_excludedRange_leavesTheFit() {
        let corruptedWeeks: Set<Int> = [6, 7]
        let clean = fit(athlete(weeks: 16))
        let dirty = athlete(weeks: 16, corrupted: corruptedWeeks)
        let excluded: (Date) -> Bool = { date in
            let index = Int(date.timeIntervalSince(self.monday) / self.day)
            return corruptedWeeks.contains(index / 7)
        }
        let withExclusion = fit(dirty, isExcluded: excluded)
        let withoutExclusion = fit(dirty)

        XCTAssertTrue(withExclusion.isLearned)
        XCTAssertEqual(withExclusion.observations, clean.observations - corruptedWeeks.count * dirty.observationsPerWeek)
        XCTAssertEqual(withExclusion.qualifyingWeeks, 16, "excluded days keep their load")
        XCTAssertLessThan(relativeError(withExclusion.params.fitnessDays, clean.params.fitnessDays), 0.05,
                          "\(withExclusion.params) vs \(clean.params)")
        XCTAssertLessThan(relativeError(withExclusion.params.fatigueDays, clean.params.fatigueDays), 0.05,
                          "\(withExclusion.params) vs \(clean.params)")

        let moved = max(relativeError(withoutExclusion.params.fitnessDays, clean.params.fitnessDays),
                        relativeError(withoutExclusion.params.fatigueDays, clean.params.fatigueDays))
        XCTAssertGreaterThan(moved, 0.05, "corrupted fit \(withoutExclusion.params) vs clean \(clean.params)")
    }

    // MARK: - 4. Weekly top sets

    func test_weeklyTopSets_heaviestPerLiftPerWeek_skippingUnloadedAndOffLiftSets() {
        let sets = [
            LoadSet(date: at(0, hour: 17), exercise: "Bench Press", weight: 200, reps: 5),
            LoadSet(date: at(2, hour: 17), exercise: "Barbell Bench Press", weight: 210, reps: 3),
            LoadSet(date: at(4, hour: 17), exercise: "Bench Press", weight: 180, reps: 10),
            LoadSet(date: at(1, hour: 17), exercise: "Incline Bench Press", weight: 300, reps: 5),
            LoadSet(date: at(1, hour: 17), exercise: "Romanian Deadlift", weight: 400, reps: 8),
            LoadSet(date: at(3, hour: 17), exercise: "Deadlift", weight: 0, reps: 5),
            LoadSet(date: at(3, hour: 17), exercise: "Pull-Up", weight: 45, reps: 5),
            LoadSet(date: at(3, hour: 17), exercise: "Weighted Pull-Up", weight: 70, reps: 3),
            LoadSet(date: at(3, hour: 17), exercise: "Deadlift", weight: 365, reps: 3),
            // Next week: a lighter bench still counts as its own week.
            LoadSet(date: at(7, hour: 17), exercise: "Bench Press", weight: 150, reps: 5),
        ]
        let obs = StrengthRateFit.weeklyTopSets(sets: sets, calendar: utc)

        XCTAssertFalse(obs.contains { $0.lift == .pullup })
        XCTAssertEqual(Set(obs.map(\.lift)), [.bench, .deadlift])
        XCTAssertEqual(obs.count, 3)

        let week1Bench = obs.filter { $0.lift == .bench && $0.date < at(7) }
        XCTAssertEqual(week1Bench.count, 1)
        let e1RMs = [200.0 * (1 + 5.0 / 30), 210 * (1 + 3.0 / 30), 180 * (1 + 10.0 / 30)]
        XCTAssertEqual(week1Bench.first?.e1RM ?? 0, e1RMs.max()!, accuracy: 1e-9)
        XCTAssertEqual(week1Bench.first?.date, at(4, hour: 17), "dated at the winning set")

        let deadlift = obs.filter { $0.lift == .deadlift }
        XCTAssertEqual(deadlift.count, 1)
        XCTAssertEqual(deadlift.first?.e1RM ?? 0, 365 * (1 + 3.0 / 30), accuracy: 1e-9,
                       "Romanian deadlift and the weight-0 set are skipped")

        XCTAssertEqual(obs.filter { $0.lift == .bench && $0.date >= at(7) }.count, 1)

        let excluded = StrengthRateFit.weeklyTopSets(sets: sets, isExcluded: { $0 >= self.at(4) && $0 < self.at(5) },
                                                     calendar: utc)
        XCTAssertEqual(excluded.first { $0.lift == .bench && $0.date < at(7) }?.e1RM ?? 0,
                       200 * (1 + 5.0 / 30), accuracy: 1e-9, "excluded day's set leaves; next best wins")
    }

    // MARK: - 5. Gate edges

    private func lifting(weeks: Int, daysPerWeek: Int = 2) -> [QualityLoadEvent] {
        (0..<weeks).flatMap { w in
            (0..<daysPerWeek).map { d in
                QualityLoadEvent(date: at(w * 7 + d * 2), minutes: [.strength: 60 + Double(w % 3) * 10])
            }
        }
    }

    private func observations(_ count: Int) -> [StrengthObservation] {
        let lifts: [StrengthStandards.CanonicalLift] = [.bench, .squat, .deadlift, .ohp]
        return (0..<count).map { i in
            StrengthObservation(lift: lifts[i % lifts.count], date: at((i / lifts.count + 1) * 7, hour: 17),
                                e1RM: 200 + Double(i % 5) * 3)
        }
    }

    func test_gate_eightWeeksNeedsSixObservations() {
        let five = StrengthRateFit.fit(observations: observations(5), loadEvents: lifting(weeks: 8), calendar: utc)
        XCTAssertFalse(five.isLearned)
        XCTAssertEqual(five.params, .prior)
        XCTAssertEqual(five.qualifyingWeeks, 8)
        XCTAssertEqual(five.observations, 5)

        let six = StrengthRateFit.fit(observations: observations(6), loadEvents: lifting(weeks: 8), calendar: utc)
        XCTAssertTrue(six.isLearned)
        XCTAssertEqual(six.observations, 6)
        XCTAssertTrue(StrengthRateFit.fitnessDaysBounds.contains(six.params.fitnessDays))
        XCTAssertTrue(StrengthRateFit.fatigueDaysBounds.contains(six.params.fatigueDays))
    }

    func test_gate_sevenWeeksOrOneDayWeeksAreNotLearned() {
        let seven = StrengthRateFit.fit(observations: observations(6), loadEvents: lifting(weeks: 7), calendar: utc)
        XCTAssertFalse(seven.isLearned)
        XCTAssertEqual(seven.qualifyingWeeks, 7)

        let single = StrengthRateFit.fit(observations: observations(6),
                                         loadEvents: lifting(weeks: 12, daysPerWeek: 1), calendar: utc)
        XCTAssertFalse(single.isLearned)
        XCTAssertEqual(single.qualifyingWeeks, 0, "one strength day a week does not qualify")
    }

    func test_grid_isLogSpacedOverTheBounds() {
        let f = StrengthRateFit.grid(StrengthRateFit.fitnessDaysBounds)
        XCTAssertEqual(f.count, StrengthRateFit.gridSize)
        XCTAssertEqual(f.first!, 10, accuracy: 1e-9)
        XCTAssertEqual(f.last!, 120, accuracy: 1e-9)
        XCTAssertEqual(f[1] / f[0], f[39] / f[38], accuracy: 1e-9)
    }
}
