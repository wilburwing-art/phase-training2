// SlotFiller.swift: turns a session template into movements for one athlete
// (PLAN-workout-generator.md, Selection).
//
// Each slot starts from its vetted list (`slot_movements`) and drops what the
// athlete cannot or should not do, keeping the reason for every drop. Which
// movement fills a slot never changes the slots, their order or their
// prescription.

import Foundation

enum SlotFiller {

    /// Why a vetted movement was left out. A candidate that fails several is
    /// reported under the first one listed here.
    enum Filter: String, CaseIterable {
        case injury, disliked, experience, equipment, recovery
        /// An earlier slot of the session already uses it.
        case alreadyUsed
    }

    struct Drop: Equatable {
        let exerciseId: Int
        let filter: Filter
    }

    /// One kind's vetted list, split by the filters. Both halves keep the
    /// catalog order (exercise id).
    struct Pool: Equatable {
        let kind: SlotKind
        let candidates: [SlotMovement]
        let dropped: [Drop]
    }

    struct SlotResult: Equatable {
        let slot: SessionTemplate.Slot
        /// Every kind tried, in order. The last one filled the slot unless
        /// `movement` is nil.
        let pools: [Pool]
        let movement: SlotMovement?
        /// Why `movement` was picked over the other candidates. Nil with it.
        let topFactor: SlotScore.Factor?
        /// The kind that filled the slot: its own, or a fallback.
        var filledKind: SlotKind? { movement?.kind }
    }

    enum Outcome: Equatable {
        /// Every template slot in order. An optional slot nothing could fill
        /// is here with no movement, and so is a required one an injury emptied.
        case filled([SlotResult])
        /// A required slot nothing could fill, with the drops that emptied it.
        case failed(SlotResult)
    }

    /// The fewest movements a day keeps when an injury empties a required slot.
    static let fewestMovements = 3

    /// Fill `template` in slot order. A slot tries its own kind, then each
    /// fallback kind, and takes the first one with a candidate left. A deload
    /// week first gives slots the movements served the week before.
    static func fill(_ template: SessionTemplate, for athlete: AthleteState) -> Outcome {
        var results: [SlotResult] = []
        let repeats = weekBeforePicks(template, for: athlete)
        var used = Set(repeats.values.map(\.exerciseId))
        for slot in template.slots {
            let context = context(slot, template)
            let result = repeats[slot.position].map { repeated($0, in: context, for: athlete) }
                ?? fill(context, for: athlete, excluding: used)
            if let movement = result.movement {
                used.insert(movement.exerciseId)
            } else if slot.isRequired, !isEmptiedByInjury(context, for: athlete, excluding: used) {
                return .failed(result)
            }
            results.append(result)
        }
        if let empty = results.first(where: { $0.slot.isRequired && $0.movement == nil }),
           results.filter({ $0.movement != nil }).count < fewestMovements {
            return .failed(empty)
        }
        return .filled(results)
    }

    /// The athlete's injuries, and no other limit, leave the slot with nothing:
    /// it has a movement without them and none with them. Read rested, so a sore
    /// muscle does not count as an injury.
    static func isEmptiedByInjury(_ context: SlotScore.Context, for athlete: AthleteState,
                                  excluding used: Set<Int> = []) -> Bool {
        guard !athlete.contraindicatedExerciseIDs.isEmpty else { return false }
        var rested = athlete
        rested.blockedBuckets = []
        guard fill(context, for: rested, excluding: used).movement == nil else { return false }
        rested.contraindicatedExerciseIDs = []
        return fill(context, for: rested, excluding: used).movement != nil
    }

    static func fill(_ context: SlotScore.Context, for athlete: AthleteState,
                     excluding used: Set<Int> = []) -> SlotResult {
        let slot = context.slot
        var pools: [Pool] = []
        for kind in kindsToTry(slot) {
            let pool = pool(kind, for: athlete, excluding: used)
            pools.append(pool)
            if let pick = SlotScore.pick(from: pool.candidates.filter { fits($0, slot) }, in: context, for: athlete) {
                return SlotResult(slot: slot, pools: pools, movement: pick.movement, topFactor: pick.topFactor)
            }
        }
        return SlotResult(slot: slot, pools: pools, movement: nil, topFactor: nil)
    }

    /// An accessory slot does not fall back to a lead squat or hinge: it would
    /// be the day's second heavy one. The next fallback kind is tried instead.
    private static func fits(_ movement: SlotMovement, _ slot: SessionTemplate.Slot) -> Bool {
        !(slot.tier == .accessory && movement.kind != slot.kind && movement.tier == .lead
            && [.squat, .hinge].contains(movement.kind))
    }

    static func context(_ slot: SessionTemplate.Slot, _ template: SessionTemplate) -> SlotScore.Context {
        SlotScore.Context(slot: slot, objective: template.objective, templateId: template.id)
    }

    private static func repeated(_ movement: SlotMovement, in context: SlotScore.Context,
                                 for athlete: AthleteState) -> SlotResult {
        let kinds = kindsToTry(context.slot)
        let tried = kinds.prefix { $0 != movement.kind } + [movement.kind]
        return SlotResult(slot: context.slot, pools: tried.map { pool($0, for: athlete) }, movement: movement,
                          topFactor: SlotScore.pick(from: [movement], in: context, for: athlete)?.topFactor)
    }

    /// In a deload week, the slots that take a movement served the week before,
    /// by position.
    ///
    /// `weekBeforeMovementIDs` does not say which slot held which, so this
    /// walks the slots in order and tries the choices. A held slot scores the
    /// same as last week, so once the slots before it are settled its own pick
    /// says which movement it had. The best walk places the most movements,
    /// then the most required slots, then the earliest optional ones, the
    /// order `SlotSessionFit` keeps them in. Two slots of one kind can still
    /// trade movements, so the walk nearest to last week's order wins a tie.
    private static func weekBeforePicks(_ template: SessionTemplate,
                                        for athlete: AthleteState) -> [Int: SlotMovement] {
        let served = athlete.weekBeforeMovementIDs
        guard !served.isEmpty, SlotScore.isDeload(athlete) else { return [:] }
        let options = template.slots.map { slot in
            kindsToTry(slot).flatMap { pool($0, for: athlete).candidates }
                .filter { served.contains($0.exerciseId) && fits($0, slot) }
        }
        let reachable = Set(options.joined().map(\.exerciseId)).count
        var best: [Int: SlotMovement] = [:]
        var bestRank = [0, 0, 0, 0]

        func walk(_ index: Int, _ picks: [Int: SlotMovement], _ used: Set<Int>) {
            // Too few slots left to beat the best walk.
            guard min(reachable, picks.count + template.slots.count - index) >= bestRank[0] else { return }
            guard index < template.slots.count else {
                let placed = template.slots.filter { picks[$0.position] != nil }
                let rank = [placed.count, placed.filter(\.isRequired).count,
                            -placed.reduce(0) { $0 + $1.position },
                            -outOfOrder(placed.compactMap { picks[$0.position]?.exerciseId }, in: served)]
                if bestRank.lexicographicallyPrecedes(rank) { (best, bestRank) = (picks, rank) }
                return
            }
            let slot = template.slots[index]
            var choices = options[index].filter { !used.contains($0.exerciseId) }
            if SlotScore.isHeld(slot), !choices.isEmpty,
               let own = fill(context(slot, template), for: athlete, excluding: used).movement,
               served.contains(own.exerciseId) {
                choices = [own]
            }
            for movement in choices {
                var picks = picks
                picks[slot.position] = movement
                walk(index + 1, picks, used.union([movement.exerciseId]))
            }
            walk(index + 1, picks, used)
        }
        walk(0, [:], [])
        return best
    }

    /// Pairs of `ids` that `served` has the other way round.
    private static func outOfOrder(_ ids: [Int], in served: [Int]) -> Int {
        let places = ids.compactMap(served.firstIndex(of:))
        return places.indices.reduce(0) { count, i in
            count + places[(i + 1)...].filter { $0 < places[i] }.count
        }
    }

    /// The slot's kind, the template's fallbacks, then the catalog's defaults
    /// for the kind (`slot_fallbacks`), each once.
    static func kindsToTry(_ slot: SessionTemplate.Slot) -> [SlotKind] {
        var seen: Set<SlotKind> = []
        return ([slot.kind] + slot.fallbackKinds + CoachDatabase.shared.slotFallbacks(slot.kind))
            .filter { seen.insert($0).inserted }
    }

    static func pool(_ kind: SlotKind, for athlete: AthleteState, excluding used: Set<Int> = []) -> Pool {
        let vetted = CoachDatabase.shared.slotMovements(kind)
        let required = CoachDatabase.shared.requiredEquipmentSlugs(
            forExerciseIds: Set(vetted.map(\.exerciseId)))
        var candidates: [SlotMovement] = []
        var dropped: [Drop] = []
        for movement in vetted {
            if let filter = firstFailed(movement, required: required[movement.exerciseId] ?? [],
                                        athlete: athlete, used: used) {
                dropped.append(Drop(exerciseId: movement.exerciseId, filter: filter))
            } else {
                candidates.append(movement)
            }
        }
        return Pool(kind: kind, candidates: candidates, dropped: dropped)
    }

    private static func firstFailed(_ movement: SlotMovement, required: Set<String>,
                                    athlete: AthleteState, used: Set<Int>) -> Filter? {
        let id = movement.exerciseId
        return Filter.allCases.first { filter in
            switch filter {
            case .injury:
                return athlete.contraindicatedExerciseIDs.contains(id)
            case .disliked:
                guard !athlete.dislikedNameKeywords.isEmpty,
                      let name = CoachDatabase.shared.exercise(id: id)?.name else { return false }
                return athlete.isDisliked(name)
            case .experience:
                return !movement.suits(athlete.experience)
            case .equipment:
                // An empty available set is a full gym (`allowedCoachDbSlugs`).
                return !athlete.availableEquipmentSlugs.isEmpty
                    && !required.isSubset(of: athlete.availableEquipmentSlugs)
            case .recovery:
                return !athlete.blockedBuckets.isEmpty
                    && !WorkoutGenerator.primaryMuscleBuckets(exerciseId: id)
                        .isDisjoint(with: athlete.blockedBuckets)
            case .alreadyUsed:
                return used.contains(id)
            }
        }
    }
}
