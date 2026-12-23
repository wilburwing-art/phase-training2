// SlotSessionDay.swift: one day's generated session, with that day's changes
// applied (PLAN-workout-generator.md).
//
// The session is filled first as if nothing were sore, then changed. Filling
// with the soreness in hand would re-rank slots it has nothing to do with.
// Each change can only take away or replace: none adds a slot or a set.

import Foundation

enum SlotSessionDay {

    /// The most a sore or low-energy row is taken to.
    static let easedRPE = 7.0

    enum Outcome: Equatable {
        case built([SlotSessionFit.Row])
        /// A required slot nothing could fill.
        case failed(SlotFiller.SlotResult)
    }

    /// `athlete` carries the day's recovery and the week's place in the arc.
    /// `minutes` is the day's time chip, or the usual session length.
    /// `balanced` is this day's rows from `SlotWeek`, already filled and cut to
    /// the usual length; without it the day is built on its own.
    /// `room` is what the week's other days leave this one per muscle
    /// (`SlotWeek.room`). Movements swapped in for soreness are kept inside it.
    /// `strategy` takes sets off for an easier week. The sets of a harder one
    /// are already in `balanced`.
    static func build(_ template: SessionTemplate, for athlete: AthleteState,
                      minutes: Int, lowEnergy: Bool = false,
                      balanced: [SlotSessionFit.Row]? = nil,
                      room: [MuscleBucket: Double] = [:],
                      strategy: GeneratorStrategy = .auto) -> Outcome {
        if let balanced {
            return change(SlotSessionFit.fit(balanced, toMinutes: minutes), in: template,
                          for: athlete, lowEnergy: lowEnergy, room: room, strategy: strategy)
        }
        var rested = athlete
        rested.blockedBuckets = []
        rested.easedBuckets = []
        switch SlotFiller.fill(template, for: rested) {
        case .failed(let result):
            return .failed(result)
        case .filled(let results):
            return change(SlotSessionFit.fit(results, toMinutes: minutes), in: template,
                          for: athlete, lowEnergy: lowEnergy, room: room, strategy: strategy)
        }
    }

    private static func change(_ rows: [SlotSessionFit.Row], in template: SessionTemplate,
                               for athlete: AthleteState, lowEnergy: Bool,
                               room: [MuscleBucket: Double], strategy: GeneratorStrategy) -> Outcome {
        let refilled = refillBlocked(rows, in: template, for: athlete, room: room)
        guard case .built(var rows) = refilled else { return refilled }
        if SlotScore.isDeload(athlete) { cutForDeload(&rows) }
        scale(&rows, for: athlete, lowEnergy: lowEnergy, strategy: strategy)
        ease(&rows, for: athlete, lowEnergy: lowEnergy)
        return .built(rows)
    }

    /// Refills the rows whose prime mover is blocked and leaves the rest. An
    /// optional row with no replacement is dropped.
    private static func refillBlocked(_ rows: [SlotSessionFit.Row], in template: SessionTemplate,
                                      for athlete: AthleteState, room: [MuscleBucket: Double]) -> Outcome {
        func isBlocked(_ row: SlotSessionFit.Row) -> Bool { loads(row, athlete.blockedBuckets) }
        var used = Set(rows.filter { !isBlocked($0) }.compactMap { $0.result.movement?.exerciseId })
        var out: [SlotSessionFit.Row] = []
        var refilled: Set<Int> = []
        for row in rows {
            guard isBlocked(row) else { out.append(row); continue }
            let context = SlotScore.Context(slot: row.result.slot, objective: template.objective,
                                            templateId: template.id)
            let result = SlotFiller.fill(context, for: athlete, excluding: used)
            if let movement = result.movement {
                used.insert(movement.exerciseId)
                refilled.insert(row.result.slot.position)
                out.append(SlotSessionFit.Row(result: result, sets: row.sets, rpe: row.rpe))
            } else if row.result.slot.isRequired {
                return .failed(result)
            }
        }
        keepInside(room, &out, refilled: refilled)
        return .built(out)
    }

    /// A refill trains other muscles than the row the week was balanced with.
    /// While one is over its room, refilled accessory rows give sets down to the
    /// floor. Then an optional refilled row goes, and last a refilled main row
    /// gives sets, the order `SlotWeek` cuts in. The lead keeps its sets. Where
    /// the rows that must stay are over by themselves, only the first step runs.
    private static func keepInside(_ room: [MuscleBucket: Double], _ rows: inout [SlotSessionFit.Row],
                                   refilled: Set<Int>) {
        guard !room.isEmpty, !refilled.isEmpty else { return }
        let credits = Dictionary(uniqueKeysWithValues: rows.map { ($0.result.slot.position, $0.credit) })
        func credit(_ row: SlotSessionFit.Row, _ bucket: MuscleBucket) -> Double {
            credits[row.result.slot.position]?[bucket] ?? 0
        }
        func isRefilled(_ row: SlotSessionFit.Row) -> Bool { refilled.contains(row.result.slot.position) }
        /// The fewest sets a row can be left with.
        func least(_ row: SlotSessionFit.Row) -> Int {
            guard isRefilled(row) else { return row.sets }
            if !row.result.slot.isRequired { return 0 }
            return row.result.slot.tier == .lead ? row.sets : min(row.sets, SlotSessionFit.setFloor)
        }
        for bucket in MuscleBucket.allCases {
            let limit = room[bucket] ?? .infinity
            func total(_ sets: (SlotSessionFit.Row) -> Int) -> Double {
                rows.reduce(0) { $0 + credit($1, bucket) * Double(sets($1)) }
            }
            while total(\.sets) > limit {
                let loading = rows.indices.filter { isRefilled(rows[$0]) && credit(rows[$0], bucket) > 0 }
                /// The muscle as prime mover first, then the most sets, then the later row.
                func pick(_ fits: (SlotSessionFit.Row) -> Bool) -> Int? {
                    loading.filter { fits(rows[$0]) }.max {
                        (credit(rows[$0], bucket), rows[$0].sets, $0) < (credit(rows[$1], bucket), rows[$1].sets, $1)
                    }
                }
                func canGive(_ tier: SlotTier) -> Int? {
                    pick { $0.result.slot.tier == tier && $0.sets > SlotSessionFit.setFloor }
                }
                if let index = canGive(.accessory) {
                    rows[index].sets -= 1
                } else if total(least) > limit {
                    break
                } else if let index = pick({ !$0.result.slot.isRequired }) {
                    rows.remove(at: index)
                } else if let index = canGive(.main) {
                    rows[index].sets -= 1
                } else {
                    break
                }
            }
        }
    }

    /// The same share of the sets every deload keeps, floor one. Effort holds.
    private static func cutForDeload(_ rows: inout [SlotSessionFit.Row]) {
        for i in rows.indices {
            let scaled = Double(rows[i].sets) * SportSeasonGenerator.deloadSetsFactor
            rows[i].sets = max(1, Int(scaled.rounded()))
        }
    }

    /// An easier week and low readiness each take a share of the sets, down to
    /// the set floor on a normal day and to one in a deload or on low energy.
    private static func scale(_ rows: inout [SlotSessionFit.Row], for athlete: AthleteState, lowEnergy: Bool,
                              strategy: GeneratorStrategy) {
        let floor = SlotScore.isDeload(athlete) || lowEnergy ? 1 : SlotSessionFit.setFloor
        for i in rows.indices {
            var sets = rows[i].sets
            if strategy.intensityBias == .deload { sets = SportSeasonGenerator.strategyScaledSets(sets, strategy) }
            sets = SportSeasonGenerator.readinessScaledSets(sets, readiness: athlete.readinessScore)
            rows[i].sets = min(rows[i].sets, max(floor, sets))
        }
    }

    /// A row that loads an eased muscle keeps its movement and caps its effort.
    /// Low energy caps every row and takes a set, floor one, from all but the
    /// first (`WorkoutGenerator.easeForLowEnergy`).
    private static func ease(_ rows: inout [SlotSessionFit.Row], for athlete: AthleteState, lowEnergy: Bool) {
        for i in rows.indices {
            if lowEnergy && i > 0 { rows[i].sets = max(1, rows[i].sets - 1) }
            if lowEnergy || loads(rows[i], athlete.easedBuckets) {
                rows[i].rpe = min(rows[i].rpe, easedRPE)
            }
        }
    }

    private static func loads(_ row: SlotSessionFit.Row, _ buckets: Set<String>) -> Bool {
        guard !buckets.isEmpty, let id = row.result.movement?.exerciseId else { return false }
        return !WorkoutGenerator.primaryMuscleBuckets(exerciseId: id).isDisjoint(with: buckets)
    }
}
