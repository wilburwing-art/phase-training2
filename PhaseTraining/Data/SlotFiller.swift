// SlotFiller.swift: turns a session template into movements for one athlete
// (PLAN-workout-generator.md, Selection). Nothing serves its output yet.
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
        /// is here with no movement.
        case filled([SlotResult])
        /// A required slot nothing could fill, with the drops that emptied it.
        case failed(SlotResult)
    }

    /// Fill `template` in slot order. A slot tries its own kind, then each
    /// fallback kind, and takes the first one with a candidate left.
    static func fill(_ template: SessionTemplate, for athlete: AthleteState) -> Outcome {
        var results: [SlotResult] = []
        var used: Set<Int> = []
        for slot in template.slots {
            let context = SlotScore.Context(slot: slot, objective: template.objective, templateId: template.id)
            let result = fill(context, for: athlete, excluding: used)
            if let movement = result.movement {
                used.insert(movement.exerciseId)
            } else if slot.isRequired {
                return .failed(result)
            }
            results.append(result)
        }
        return .filled(results)
    }

    static func fill(_ context: SlotScore.Context, for athlete: AthleteState,
                     excluding used: Set<Int> = []) -> SlotResult {
        let slot = context.slot
        var pools: [Pool] = []
        for kind in kindsToTry(slot) {
            let pool = pool(kind, for: athlete, excluding: used)
            pools.append(pool)
            if let pick = SlotScore.pick(from: pool.candidates, in: context, for: athlete) {
                return SlotResult(slot: slot, pools: pools, movement: pick.movement, topFactor: pick.topFactor)
            }
        }
        return SlotResult(slot: slot, pools: pools, movement: nil, topFactor: nil)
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
