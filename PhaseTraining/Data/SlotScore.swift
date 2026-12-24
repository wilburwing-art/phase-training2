// SlotScore.swift: ranks the movements left after `SlotFiller`'s filters and
// picks one (PLAN-workout-generator.md, Selection).
//
// Lead and main slots are held for a training block so the load can progress;
// accessory slots rotate by week. A deload week scores as the week before it.
// The same inputs always give the same pick.

import Foundation

enum SlotScore {

    /// What a movement is scored on, with the spec's starting weights. They
    /// add up to 100.
    enum Factor: String, Codable, CaseIterable {
        case objective, experience, recovery, preference, variety

        var weight: Double {
            switch self {
            case .objective:  return 30
            case .experience: return 20
            case .recovery:   return 20
            case .preference: return 20
            case .variety:    return 10
            }
        }
    }

    /// The slot being filled and the session it belongs to.
    struct Context {
        let slot: SessionTemplate.Slot
        let objective: TemplateObjective
        let templateId: String
    }

    struct Pick: Equatable {
        let movement: SlotMovement
        /// The factor that put the movement furthest ahead of the average
        /// candidate, or the objective when it is ahead on none. The raw points
        /// would name the objective nearly every time, since it weighs the most.
        let topFactor: Factor
    }

    /// How many of the best candidates the seed chooses between.
    static let shortlist = 3

    /// One of the three best candidates, chosen by the seed. A movement the
    /// athlete has sunk is used only when nothing else is left, and a tier the
    /// slot does not accept only when no accepted one is.
    static func pick(from candidates: [SlotMovement], in context: Context, for athlete: AthleteState) -> Pick? {
        let groups = Dictionary(grouping: candidates) { movement -> Int in
            let sunk = affinity(movement, athlete) <= AthleteState.affinitySinkThreshold
            let accepted = context.slot.tier.acceptedMovementTiers.contains(movement.tier)
            return (sunk ? 2 : 0) + (accepted ? 0 : 1)
        }
        guard let best = groups.keys.min(), let group = groups[best] else { return nil }

        let required = CoachDatabase.shared.requiredEquipmentSlugs(
            forExerciseIds: Set(group.map(\.exerciseId)))
        let seed = seed(context, athlete)
        let ranked = group.map { movement in
            (movement: movement, order: mixed("\(seed)-\(movement.exerciseId)"),
             points: points(movement, required: required[movement.exerciseId] ?? [],
                            in: context, for: athlete))
        }.sorted {
            let l = total($0.points), r = total($1.points)
            return l != r ? l > r : $0.order < $1.order
        }
        guard let chosen = ranked.prefix(shortlist).min(by: { $0.order < $1.order }) else { return nil }

        func lead(_ factor: Factor) -> Double {
            let mean = ranked.reduce(0) { $0 + ($1.points[factor] ?? 0) } / Double(ranked.count)
            return (chosen.points[factor] ?? 0) - mean
        }
        // The first factor in table order wins a tie. One the pick is not ahead
        // on is no reason for it: with nothing sore, recovery leads by 0.
        let top = Factor.allCases.filter { lead($0) > 1e-9 }
            .reduce(Factor.objective) { lead($1) > lead($0) + 1e-9 ? $1 : $0 }
        return Pick(movement: chosen.movement, topFactor: top)
    }

    /// Lead and main slots keep their movement for the block.
    static func isHeld(_ slot: SessionTemplate.Slot) -> Bool { slot.tier != .accessory }

    static func isDeload(_ athlete: AthleteState) -> Bool {
        SportSeasonGenerator.cycleStatus(athlete).state == .deload
    }

    // MARK: - Points

    static func points(_ movement: SlotMovement, required: Set<String>,
                       in context: Context, for athlete: AthleteState) -> [Factor: Double] {
        // Recovery and recency change during a block, so a held slot leaves
        // both out. A blocked prime mover is still dropped by the filter.
        let held = isHeld(context.slot)
        return Dictionary(uniqueKeysWithValues: Factor.allCases.map { factor in
            let fit: Double
            switch factor {
            case .objective:
                fit = (tierFit(movement.tier, slot: context.slot.tier)
                    + loadFit(required, objective: context.objective)) / 2
            case .experience: fit = experienceFit(movement, athlete.experience)
            case .recovery:   fit = held || !isEased(movement, athlete) ? 1 : 0
            case .preference: fit = preferenceFit(movement, athlete)
            case .variety:
                fit = held || isDeload(athlete)
                    || !athlete.recentMovementIDs.contains(movement.exerciseId) ? 1 : 0
            }
            return (factor, fit * factor.weight)
        })
    }

    /// Summed in table order: a dictionary's own order varies between runs,
    /// and floating point sums vary with it.
    static func total(_ points: [Factor: Double]) -> Double {
        Factor.allCases.reduce(0) { $0 + (points[$1] ?? 0) }
    }

    /// 1 for the slot's own tier, half for a neighbour, 0 for two apart.
    private static func tierFit(_ tier: SlotTier, slot: SlotTier) -> Double {
        let order = SlotTier.allCases
        let distance = abs(order.firstIndex(of: tier)! - order.firstIndex(of: slot)!)
        return 1 - Double(distance) / 2
    }

    /// Strength wants load, size wants load on a stable base.
    private static func loadFit(_ required: Set<String>, objective: TemplateObjective) -> Double {
        let stable = !required.isDisjoint(with: stableEquipment)
        let loaded = stable || !required.isDisjoint(with: freeLoad)
        switch objective {
        case .strength: return loaded ? 1 : 0
        case .size:     return stable ? 1 : loaded ? 0.5 : 0
        case .general:  return loaded ? 1 : 0.5
        }
    }

    /// Benches and machines: the body or the load path is supported.
    static let stableEquipment: Set<String> = [
        "flat-bench", "adjustable-bench", "preacher-bench", "smith-machine", "cable-machine",
        "lat-pulldown", "leg-press", "hack-squat", "belt-squat", "leg-curl-machine", "leg-extension",
        "chest-press-machine", "shoulder-press-machine", "iso-lateral-machine", "pec-deck",
        "bicep-curl-machine", "tricep-extension-machine", "glute-kickback-machine",
        "hip-ad-ab-machine", "back-extension-machine", "reverse-hyper",
    ]

    private static let freeLoad = SportSeasonGenerator.loadingEquipment.union(["trap-bar", "ez-bar"])

    /// Half for a movement rated above the athlete, or two or more levels
    /// below.
    private static func experienceFit(_ movement: SlotMovement, _ experience: ExperienceLevel) -> Double {
        guard let difficulty = CoachDatabase.shared.exercise(id: movement.exerciseId)?.difficulty
        else { return 0.5 }
        let gap = experience.seasonRank - ExperienceLevel.seasonRank(forSeedToken: difficulty)
        return gap == 0 || gap == 1 ? 1 : 0.5
    }

    private static func isEased(_ movement: SlotMovement, _ athlete: AthleteState) -> Bool {
        !athlete.easedBuckets.isEmpty
            && !WorkoutGenerator.primaryMuscleBuckets(exerciseId: movement.exerciseId)
                .isDisjoint(with: athlete.easedBuckets)
    }

    /// Half is neutral. A quarter up or down per swap or "recommend more /
    /// less", and a quarter up for a lift of one of the athlete's goals.
    private static func preferenceFit(_ movement: SlotMovement, _ athlete: AthleteState) -> Double {
        let goal = name(movement).map { athlete.goalLiftNames.contains($0.lowercased()) } ?? false
        let fit = 0.5 + 0.25 * Double(affinity(movement, athlete)) + (goal ? 0.25 : 0)
        return min(1, max(0, fit))
    }

    private static func affinity(_ movement: SlotMovement, _ athlete: AthleteState) -> Int {
        guard !athlete.exerciseAffinities.isEmpty, let name = name(movement) else { return 0 }
        return athlete.affinity(for: name)
    }

    private static func name(_ movement: SlotMovement) -> String? {
        CoachDatabase.shared.exercise(id: movement.exerciseId)?.name
    }

    // MARK: - Seed

    /// Changes each block for a held slot and each week for an accessory.
    /// A block is the arc's build weeks plus its deload, as on the season
    /// engine's path.
    private static func seed(_ context: Context, _ athlete: AthleteState) -> String {
        let week = max(1, athlete.weekNumber - (isDeload(athlete) ? 1 : 0))
        let period = isHeld(context.slot)
            ? "b\((week - 1) / (PlanArc.buildWeeksBeforeDeload + 1))" : "w\(week)"
        return "\(athlete.sportSlug)-\(athlete.season.rawValue)-\(context.templateId)"
            + "-\(context.slot.position)-\(period)"
    }

    /// djb2 with a SplitMix64 finish. Plain djb2 moves every id by the same
    /// amount when the seed changes, so the order of two ids would never change.
    /// The season engine breaks its ties with it too.
    static func mixed(_ text: String) -> UInt64 {
        var h: UInt64 = 5381
        var text = text
        // The grid tests spend 15% of a debug build here when this walks
        // `text.utf8` through its iterator.
        text.withUTF8 { bytes in
            guard let base = bytes.baseAddress else { return }
            var i = 0
            while i < bytes.count { h = (h &* 33) &+ UInt64(base[i]); i += 1 }
        }
        h = (h ^ (h >> 30)) &* 0xbf58476d1ce4e5b9
        h = (h ^ (h >> 27)) &* 0x94d049bb133111eb
        return h ^ (h >> 31)
    }
}
