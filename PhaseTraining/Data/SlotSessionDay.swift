// SlotSessionDay.swift: one day's generated session, with that day's changes
// applied (PLAN-workout-generator.md). Nothing serves its output yet.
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
    static func build(_ template: SessionTemplate, for athlete: AthleteState,
                      minutes: Int, lowEnergy: Bool = false,
                      balanced: [SlotSessionFit.Row]? = nil) -> Outcome {
        if let balanced {
            return change(SlotSessionFit.fit(balanced, toMinutes: minutes), in: template,
                          for: athlete, lowEnergy: lowEnergy)
        }
        var rested = athlete
        rested.blockedBuckets = []
        rested.easedBuckets = []
        switch SlotFiller.fill(template, for: rested) {
        case .failed(let result):
            return .failed(result)
        case .filled(let results):
            return change(SlotSessionFit.fit(results, toMinutes: minutes), in: template,
                          for: athlete, lowEnergy: lowEnergy)
        }
    }

    private static func change(_ rows: [SlotSessionFit.Row], in template: SessionTemplate,
                               for athlete: AthleteState, lowEnergy: Bool) -> Outcome {
        let refilled = refillBlocked(rows, in: template, for: athlete)
        guard case .built(var rows) = refilled else { return refilled }
        if SlotScore.isDeload(athlete) { cutForDeload(&rows) }
        ease(&rows, for: athlete, lowEnergy: lowEnergy)
        return .built(rows)
    }

    /// Refills the rows whose prime mover is blocked and leaves the rest. An
    /// optional row with no replacement is dropped.
    private static func refillBlocked(_ rows: [SlotSessionFit.Row], in template: SessionTemplate,
                                      for athlete: AthleteState) -> Outcome {
        func isBlocked(_ row: SlotSessionFit.Row) -> Bool { loads(row, athlete.blockedBuckets) }
        var used = Set(rows.filter { !isBlocked($0) }.compactMap { $0.result.movement?.exerciseId })
        var out: [SlotSessionFit.Row] = []
        for row in rows {
            guard isBlocked(row) else { out.append(row); continue }
            let context = SlotScore.Context(slot: row.result.slot, objective: template.objective,
                                            templateId: template.id)
            let result = SlotFiller.fill(context, for: athlete, excluding: used)
            if let movement = result.movement {
                used.insert(movement.exerciseId)
                out.append(SlotSessionFit.Row(result: result, sets: row.sets, rpe: row.rpe))
            } else if row.result.slot.isRequired {
                return .failed(result)
            }
        }
        return .built(out)
    }

    /// The same share of the sets every deload keeps, floor one. Effort holds.
    private static func cutForDeload(_ rows: inout [SlotSessionFit.Row]) {
        for i in rows.indices {
            let scaled = Double(rows[i].sets) * SportSeasonGenerator.deloadSetsFactor
            rows[i].sets = max(1, Int(scaled.rounded()))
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
