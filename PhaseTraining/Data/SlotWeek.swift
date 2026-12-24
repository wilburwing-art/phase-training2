// SlotWeek.swift: balances a week of generated sessions against the weekly set
// bands (PLAN-workout-generator.md, hard checks 8 and 9). `SlotServing` calls it.
//
// Each generated day is filled and cut to time on its own, then the whole week
// is counted with the written days beside it. Only set counts move, and only on
// generated rows: a written day is counted and never edited. The result is the
// rested week. Soreness, low energy, a time chip and the deload are applied to
// one day afterwards (`SlotSessionDay.build(balanced:)`).

import Foundation

enum SlotWeek {

    enum Day {
        /// A day built from a template. The other two are what it changes to
        /// when moving sets cannot settle the week's press rule: `easing` when a
        /// climber presses more than they pull (`ComplementFocus.easingPressing`),
        /// `pressing` when the week presses too little (`addingPressing`). Leave
        /// both nil for a climber in season, when the wall carries the pulling.
        case generated(SessionTemplate, easing: SessionTemplate? = nil, pressing: SessionTemplate? = nil)
        /// A day served as written. In a deload week pass its sets before the
        /// deload cut, so they compare with the generated days' uncut sets.
        case written([GeneratedExercise])

        fileprivate func changed(toEase: Bool) -> Day? {
            guard case .generated(_, let easing, let pressing) = self else { return nil }
            return (toEase ? easing : pressing).map { .generated($0) }
        }
    }

    enum Outcome: Equatable {
        case built(SessionTemplate, [SlotSessionFit.Row])
        case written
        /// A required slot nothing could fill. The day adds nothing to the
        /// week, so balance again with the written day served in its place.
        case failed(SlotFiller.SlotResult)
    }

    /// What the week's pressing owes.
    enum PressRule: Equatable {
        case none
        /// At least this many push sets (`SessionMix.weeklyPushFloor`).
        case atLeast(Int)
        /// Between half and all of the week's pull sets.
        case matchesPulling

        /// The rule a sport's week is held to today: a push floor for sports
        /// that load the legs, the pull balance for climbers with something to
        /// pull on.
        init(family: SessionMix.Family, liftDays: Int, equipment: Set<String>) {
            guard liftDays > 1 else { self = .none; return }
            guard family == .upperDominant else { self = .atLeast(SessionMix.weeklyPushFloor); return }
            let canPull = equipment.isEmpty || !equipment.isDisjoint(with: SportSeasonGenerator.loadingEquipment)
            self = canPull ? .matchesPulling : .none
        }

        /// Sets the week is away from the rule, 0 when it holds.
        func shortfall(push: Int, pull: Int) -> Int {
            switch self {
            case .none:               return 0
            case .atLeast(let floor): return max(0, floor - push)
            case .matchesPulling:     return pull > 0 ? max(0, push - pull, (pull + 1) / 2 - push) : 0
            }
        }
    }

    /// The most sets balancing gives a slot, unless its template asks for more.
    static func setCeiling(_ slot: SessionTemplate.Slot) -> Int {
        max(slot.sets, slot.tier == .accessory ? 4 : 5)
    }

    /// `days` in lift index order. `minutes` is the usual session length.
    /// `servedBefore` is what each day served last week, by index, which a
    /// deload week repeats; empty reads the athlete's own. `setsBefore` is the
    /// sets of those movements before any cut: a deload day that repeats last
    /// week's session has them, and the rest of the week is balanced around it.
    /// Balancing it again could settle on other sets. A `strategy` that
    /// pushes adds its sets here, where every limit of the week is known; one
    /// that cuts is applied to the day (`SlotSessionDay`).
    static func build(_ days: [Day], for athlete: AthleteState, minutes: Int,
                      emphasis: WeeklySetBands.Emphasis, press: PressRule,
                      servedBefore: [Int: [Int]] = [:], setsBefore: [Int: [Int: Int]] = [:],
                      strategy: GeneratorStrategy = .auto) -> [Outcome] {
        var rested = athlete
        rested.blockedBuckets = []
        rested.easedBuckets = []
        var days = days
        while true {
            var fixed: Set<Int> = []
            let filled = days.enumerated().map { index, day -> Outcome in
                var athlete = rested
                if !servedBefore.isEmpty { athlete.weekBeforeMovementIDs = servedBefore[index] ?? [] }
                let outcome = fill(day, for: athlete, minutes: minutes)
                guard SlotScore.isDeload(athlete), let sets = setsBefore[index],
                      let repeated = repeating(outcome, sets, minutes: minutes) else { return outcome }
                fixed.insert(index)
                return repeated
            }
            var week = Week(filled, written: days, fixed: fixed,
                            minutes: minutes, press: press,
                            bands: bands(emphasis, for: athlete, liftDays: days.count))
            week.settlePressing()
            // One day changes at a time, and a changed day has no change left.
            if week.shortfall > 0 {
                let toEase = press == .matchesPulling && week.push > week.pull
                if let index = days.indices.first(where: {
                    !fixed.contains($0) && days[$0].changed(toEase: toEase) != nil
                }),
                   let day = days[index].changed(toEase: toEase) {
                    days[index] = day
                    continue
                }
            }
            week.trimToCeilings()
            week.topUpToFloors()
            if strategy.intensityBias == .push { week.push(strategy) }
            guard SlotScore.isDeload(athlete) else { return week.outcomes }
            return week.outcomes.enumerated().map { index, outcome in
                droppingNew(outcome, servedBefore: servedBefore[index] ?? athlete.weekBeforeMovementIDs)
            }
        }
    }

    /// A deload day without the optional rows last week did not have: a slot
    /// dropped then for a ceiling is filled again now. They go after the week is
    /// balanced, because last week's sets were settled with the slot filled too.
    /// A day whose required rows are not last week's is another session, and
    /// keeps every row.
    private static func droppingNew(_ outcome: Outcome, servedBefore served: [Int]) -> Outcome {
        func isRepeat(_ row: SlotSessionFit.Row) -> Bool {
            row.result.movement.map { served.contains($0.exerciseId) } ?? false
        }
        guard case .built(let template, let rows) = outcome,
              rows.allSatisfy({ !$0.result.slot.isRequired || isRepeat($0) }) else { return outcome }
        return .built(template, rows.filter { $0.result.slot.isRequired || isRepeat($0) })
    }

    /// The day with last week's sets, or nil when it is not last week's session:
    /// a movement of either one is missing from the other, or the sets no longer
    /// fit the minutes. An optional row last week did not have is left out.
    private static func repeating(_ outcome: Outcome, _ sets: [Int: Int], minutes: Int) -> Outcome? {
        guard case .built(let template, let rows) = outcome else { return nil }
        var repeated: [SlotSessionFit.Row] = []
        for var row in rows {
            guard let last = row.result.movement.flatMap({ sets[$0.exerciseId] }) else {
                if row.result.slot.isRequired { return nil }
                continue
            }
            // The athlete can have asked for more than a slot takes.
            row.sets = min(last, setCeiling(row.result.slot))
            repeated.append(row)
        }
        guard repeated.count == sets.count,
              SlotSessionFit.estimatedMinutes(repeated) <= Double(minutes) else { return nil }
        return .built(template, repeated)
    }

    /// Hard sets each muscle has left for `day` once the week's other days are
    /// counted, below 0 where those days alone pass the ceiling. `outcomes` is
    /// what `build` returned for `days`.
    static func room(on day: Int, of days: [Day], balanced outcomes: [Outcome], for athlete: AthleteState,
                     emphasis: WeeklySetBands.Emphasis) -> [MuscleBucket: Double] {
        var room = bands(emphasis, for: athlete, liftDays: days.count).mapValues(\.upperBound)
        for index in days.indices where index != day {
            if case .written(let rows) = days[index] {
                for (bucket, sets) in SetLedger.planned(rows: rows).muscleSets { room[bucket, default: 0] -= sets }
            } else if case .built(_, let rows) = outcomes[index] {
                for row in rows {
                    for (bucket, value) in row.credit { room[bucket, default: 0] -= value * Double(row.sets) }
                }
            }
        }
        return room
    }

    private static func bands(_ emphasis: WeeklySetBands.Emphasis, for athlete: AthleteState,
                              liftDays: Int) -> [MuscleBucket: ClosedRange<Double>] {
        Dictionary(uniqueKeysWithValues: MuscleBucket.allCases.map {
            ($0, WeeklySetBands.band($0, emphasis, experience: athlete.experience, liftDays: liftDays))
        })
    }

    private static func fill(_ day: Day, for athlete: AthleteState, minutes: Int) -> Outcome {
        guard case .generated(let template, _, _) = day else { return .written }
        switch SlotFiller.fill(template, for: athlete) {
        case .failed(let result):  return .failed(result)
        case .filled(let results): return .built(template, SlotSessionFit.fit(results, toMinutes: minutes))
        }
    }

    // MARK: - The week being balanced

    /// One generated row and what each of its sets adds to the week.
    private struct Item {
        let day: Int, slot: SessionTemplate.Slot
        let credit: [MuscleBucket: Double]
        let isPush: Bool, isPull: Bool
        /// On a day that repeats last week's sets, which no step moves.
        let isFixed: Bool
        var sets: Int
    }

    private struct Move {
        let item: Int, by: Int
    }

    private struct Week {
        private let start: [Outcome]
        private let minutes: Int
        private let press: PressRule
        private let bands: [MuscleBucket: ClosedRange<Double>]
        private var items: [Item] = []
        private var muscles: [MuscleBucket: Double]
        /// Muscles the written days alone take past the ceiling.
        private let outOfReach: Set<MuscleBucket>
        private let hasWrittenDay: Bool
        private(set) var push: Int
        private(set) var pull: Int

        init(_ outcomes: [Outcome], written days: [Day], fixed: Set<Int>, minutes: Int, press: PressRule,
             bands: [MuscleBucket: ClosedRange<Double>]) {
            (start, self.minutes, self.press, self.bands) = (outcomes, minutes, press, bands)
            let written = days.flatMap { day -> [GeneratedExercise] in
                if case .written(let rows) = day { return rows } else { return [] }
            }
            hasWrittenDay = days.contains { if case .written = $0 { return true } else { return false } }
            let writtenSets = SetLedger.planned(rows: written)
            muscles = writtenSets.muscleSets
            outOfReach = Set(MuscleBucket.allCases.filter {
                writtenSets.sets($0) > (bands[$0]?.upperBound ?? .infinity)
            })
            push = WorkoutGenerator.patternSets(written, SetLedger.PatternGroup.push.patterns)
            pull = WorkoutGenerator.patternSets(written, SetLedger.PatternGroup.pull.patterns)
            for (day, outcome) in outcomes.enumerated() {
                guard case .built(_, let rows) = outcome else { continue }
                for row in rows {
                    guard let id = row.result.movement?.exerciseId,
                          let movement = SetLedger.movement(id: id) else { continue }
                    items.append(Item(
                        day: day, slot: row.result.slot,
                        credit: SetLedger.credit(of: movement, rpe: row.rpe),
                        isPush: !movement.patterns.isDisjoint(with: SetLedger.PatternGroup.push.patterns),
                        isPull: !movement.patterns.isDisjoint(with: SetLedger.PatternGroup.pull.patterns),
                        isFixed: fixed.contains(day), sets: 0))
                    apply(Move(item: items.count - 1, by: row.sets))
                }
            }
        }

        /// The days with the balanced sets. A row balanced to nothing is gone.
        var outcomes: [Outcome] {
            start.enumerated().map { day, outcome in
                guard case .built(let template, let rows) = outcome else { return outcome }
                return .built(template, rows.compactMap { row in
                    let position = row.result.slot.position
                    guard let item = items.first(where: { $0.day == day && $0.slot.position == position })
                    else { return row }
                    guard item.sets > 0 else { return nil }
                    var row = row
                    row.sets = item.sets
                    return row
                })
            }
        }

        private mutating func apply(_ move: Move) {
            items[move.item].sets += move.by
            let item = items[move.item]
            for (bucket, value) in item.credit { muscles[bucket, default: 0] += value * Double(move.by) }
            if item.isPush { push += move.by }
            if item.isPull { pull += move.by }
        }

        // MARK: Limits

        private func sets(_ bucket: MuscleBucket) -> Double { muscles[bucket] ?? 0 }

        private func after(_ move: Move, _ bucket: MuscleBucket) -> Double {
            sets(bucket) + (items[move.item].credit[bucket] ?? 0) * Double(move.by)
        }

        var shortfall: Int { press.shortfall(push: push, pull: pull) }

        private func shortfall(after move: Move) -> Int {
            let item = items[move.item]
            return press.shortfall(push: push + (item.isPush ? move.by : 0), pull: pull + (item.isPull ? move.by : 0))
        }

        private func breaksAFloor(_ move: Move) -> Bool {
            items[move.item].credit.keys.contains {
                let floor = bands[$0]?.lowerBound ?? 0
                return after(move, $0) < floor && sets($0) >= floor
            }
        }

        /// One more set fits the slot, the day's minutes and every ceiling.
        private func canAdd(_ index: Int) -> Bool {
            let item = items[index]
            guard !item.isFixed, item.sets > 0, item.sets < SlotWeek.setCeiling(item.slot) else { return false }
            let seconds = items.filter { $0.day == item.day }
                .reduce(item.slot.estimatedSeconds(sets: 1)) { $0 + $1.slot.estimatedSeconds(sets: $1.sets) }
            return seconds <= minutes * 60 && item.credit.keys.allSatisfy {
                after(Move(item: index, by: 1), $0) <= (bands[$0]?.upperBound ?? .infinity)
            }
        }

        // MARK: Steps

        /// Moves press and pull sets until the press rule holds or no move
        /// helps, on accessory slots first, then main, then the lead. An
        /// optional press is dropped only when no single set helps.
        mutating func settlePressing() {
            while shortfall > 0 {
                let tooMuch = press == .matchesPulling && push > pull
                let moves = items.indices.filter { !items[$0].isFixed }.flatMap { index -> [Move] in
                    var out: [Move] = []
                    let item = items[index]
                    if item.sets > SlotSessionFit.setFloor {
                        out.append(Move(item: index, by: -1))
                    } else if tooMuch, item.sets > 0, !item.slot.isRequired {
                        out.append(Move(item: index, by: -item.sets))
                    }
                    if canAdd(index) { out.append(Move(item: index, by: 1)) }
                    return out
                }.filter { shortfall(after: $0) < shortfall }
                // Accessory slots first; within a tier, cut when the week
                // presses too much and add when it presses too little. Then
                // the slot furthest from its template the other way.
                func rank(_ move: Move) -> [Int] {
                    let item = items[move.item]
                    return [abs(move.by) == 1 ? 0 : 1, tierRank(item.slot.tier), (move.by < 0) == tooMuch ? 0 : 1,
                            breaksAFloor(move) ? 1 : 0, move.by * item.sets, -move.item]
                }
                guard let best = moves.min(by: { rank($0).lexicographicallyPrecedes(rank($1)) }) else { return }
                apply(best)
            }
        }

        private func tierRank(_ tier: SlotTier) -> Int {
            switch tier {
            case .accessory: return 0
            case .main:      return 1
            case .lead:      return 2
            }
        }

        /// Takes sets off accessory slots until no muscle is over its ceiling:
        /// first down to the set floor, then by dropping an optional slot whose
        /// prime mover is the muscle over. Only then does a main slot give sets,
        /// or go if it is optional: a beginner's presses alone can pass the
        /// triceps ceiling. A lead gives sets last, and only in a week with no
        /// written day: an injury that leaves one press puts it in every press
        /// slot of the week.
        ///
        /// Where the written days alone are over, no cut can bring the week
        /// inside, so accessory slots go to the set floor and no further.
        mutating func trimToCeilings() {
            var stuck: Set<MuscleBucket> = []
            func excess(_ bucket: MuscleBucket) -> Double { sets(bucket) - (bands[bucket]?.upperBound ?? .infinity) }
            while let bucket = MuscleBucket.allCases.filter({ !stuck.contains($0) && excess($0) > 0 })
                .max(by: { excess($0) < excess($1) }) {
                let moves = items.indices.compactMap { index -> Move? in
                    let item = items[index]
                    guard !item.isFixed, item.slot.tier != .lead || !hasWrittenDay, let credit = item.credit[bucket], item.sets > 0 else { return nil }
                    let isAccessory = item.slot.tier == .accessory
                    if outOfReach.contains(bucket), !isAccessory { return nil }
                    if item.sets > SlotSessionFit.setFloor { return Move(item: index, by: -1) }
                    if outOfReach.contains(bucket) || item.slot.isRequired || (isAccessory && credit < 1) { return nil }
                    return Move(item: index, by: -item.sets)
                }.filter { shortfall(after: $0) <= shortfall }
                func rank(_ move: Move) -> [Int] {
                    let item = items[move.item]
                    return [tierRank(item.slot.tier), move.by == -1 ? 0 : 1, breaksAFloor(move) ? 1 : 0,
                            (item.credit[bucket] ?? 0) == 1 ? 0 : 1, -item.sets, -move.item]
                }
                if let best = moves.min(by: { rank($0).lexicographicallyPrecedes(rank($1)) }) {
                    apply(best)
                } else {
                    stuck.insert(bucket)
                }
            }
        }

        /// Raises each slot's sets toward what a pushed week asks, one set at a
        /// time across the week, the lead slots first. A set that would pass a
        /// ceiling, the day's minutes or the press rule is left out.
        mutating func push(_ strategy: GeneratorStrategy) {
            let goals = items.map {
                min(SlotWeek.setCeiling($0.slot), SportSeasonGenerator.strategyScaledSets($0.sets, strategy))
            }
            let order = items.indices.sorted {
                (-tierRank(items[$0].slot.tier), $0) < (-tierRank(items[$1].slot.tier), $1)
            }
            // A press can wait for the pull that makes room for it.
            while let index = order.first(where: {
                items[$0].sets < goals[$0] && canAdd($0) && shortfall(after: Move(item: $0, by: 1)) <= shortfall
            }) { apply(Move(item: index, by: 1)) }
        }

        /// Adds sets to the accessory slots of a muscle under its floor while
        /// the day has the minutes and no ceiling is passed.
        mutating func topUpToFloors() {
            var stuck: Set<MuscleBucket> = []
            func missing(_ bucket: MuscleBucket) -> Double { (bands[bucket]?.lowerBound ?? 0) - sets(bucket) }
            while let bucket = MuscleBucket.allCases.filter({ !stuck.contains($0) && missing($0) > 0 })
                .max(by: { missing($0) < missing($1) }) {
                let moves = items.indices
                    .filter { items[$0].slot.tier == .accessory && items[$0].credit[bucket] != nil && canAdd($0) }
                    .map { Move(item: $0, by: 1) }
                    .filter { shortfall(after: $0) <= shortfall }
                func rank(_ move: Move) -> [Int] {
                    let item = items[move.item]
                    return [(item.credit[bucket] ?? 0) == 1 ? 0 : 1, item.sets, move.item]
                }
                if let best = moves.min(by: { rank($0).lexicographicallyPrecedes(rank($1)) }) {
                    apply(best)
                } else {
                    stuck.insert(bucket)
                }
            }
        }
    }
}
