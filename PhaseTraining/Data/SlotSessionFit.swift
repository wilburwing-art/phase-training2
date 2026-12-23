// SlotSessionFit.swift: cuts a filled session to the minutes the athlete has
// (PLAN-workout-generator.md, hard check 7). Nothing serves its output yet.
//
// It runs after SlotFiller, on the movements already picked. Filling a shorter
// template instead would let a later slot take a movement an earlier, dropped
// slot had used, so a shorter session could hold a movement the longer one
// does not.

import Foundation

enum SlotSessionFit {

    /// The fewest sets a slot is trimmed to for time. A deload or a low-energy
    /// day can go to one (`SlotSessionDay`).
    static let setFloor = 2

    struct Row: Equatable {
        let result: SlotFiller.SlotResult
        var sets: Int
        var rpe: Double

        /// What each of its sets adds to the week, per muscle.
        var credit: [MuscleBucket: Double] {
            guard let id = result.movement?.exerciseId, let movement = SetLedger.movement(id: id) else { return [:] }
            return SetLedger.credit(of: movement, rpe: rpe)
        }
    }

    /// The filled slots that fit in `minutes`, in template order, with the sets
    /// each one keeps. An optional slot nothing could fill takes no time and
    /// gets no row.
    ///
    /// Required slots are never dropped, so a session can still run over once
    /// every slot is at the floor. `estimatedMinutes` shows it.
    static func fit(_ results: [SlotFiller.SlotResult], toMinutes minutes: Int) -> [Row] {
        let filled = results.filter { $0.movement != nil }
        let sets = setsByPosition(filled.map(\.slot), toMinutes: minutes)
        return filled.compactMap { result in
            sets[result.slot.position].map { Row(result: result, sets: $0, rpe: result.slot.rpe) }
        }
    }

    /// The same cut on rows whose sets the week has already balanced
    /// (`SlotWeek`), for a day shorter than usual.
    static func fit(_ rows: [Row], toMinutes minutes: Int) -> [Row] {
        let balanced = Dictionary(uniqueKeysWithValues: rows.map { ($0.result.slot.position, $0.sets) })
        let sets = setsByPosition(rows.map(\.result.slot), startingAt: balanced, toMinutes: minutes)
        return rows.compactMap { row in
            sets[row.result.slot.position].map { Row(result: row.result, sets: $0, rpe: row.rpe) }
        }
    }

    /// Working minutes, warm-ups not counted, as for written routines.
    static func estimatedMinutes(_ rows: [Row]) -> Double {
        Double(rows.reduce(0) { $0 + $1.result.slot.estimatedSeconds(sets: $1.sets) }) / 60
    }

    /// Sets per slot position after the cut; a dropped slot is absent. Optional
    /// slots go first, from the end. Then one set at a time comes off the
    /// accessory slots, the main slots and last the lead, each time from the
    /// slot of that tier with the most sets, the later one on a tie.
    ///
    /// The order of cuts does not depend on `minutes`, which only decides how
    /// far along it to go. So a shorter session is always part of a longer one.
    /// `startingAt` holds balanced sets, the template's by default.
    static func setsByPosition(_ slots: [SessionTemplate.Slot], startingAt balanced: [Int: Int] = [:],
                               toMinutes minutes: Int) -> [Int: Int] {
        var kept = slots
        var sets = Dictionary(uniqueKeysWithValues: slots.map { ($0.position, balanced[$0.position] ?? $0.sets) })
        func isOver() -> Bool {
            kept.reduce(0) { $0 + $1.estimatedSeconds(sets: sets[$1.position] ?? 0) } > minutes * 60
        }

        while isOver(), let last = kept.lastIndex(where: { !$0.isRequired }) {
            sets[kept.remove(at: last).position] = nil
        }
        for tier in [SlotTier.accessory, .main, .lead] {
            let positions = kept.filter { $0.tier == tier }.map(\.position)
            while isOver(),
                  let next = positions.max(by: { (sets[$0] ?? 0, $0) < (sets[$1] ?? 0, $1) }),
                  let count = sets[next], count > setFloor {
                sets[next] = count - 1
            }
        }
        return sets
    }
}
