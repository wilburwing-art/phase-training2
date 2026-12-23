// SlotReason.swift: the one line that says why a generated row is in the
// session (PLAN-workout-generator.md, step 6). Fixed strings, no model.
//
// The plan stores the parts and the text is built when shown, so a wording
// change reaches plans that are already saved.

import Foundation

struct SlotReason: Codable, Hashable {
    /// The kind of movement that filled the slot, which can be a fallback.
    var kind: SlotKind
    var factor: SlotScore.Factor
    /// The session's lead slot.
    var isLead: Bool
    /// The movement stays for the training block.
    var isHeld: Bool

    var text: String {
        let job = isLead ? "Main \(kind.reasonNoun)" : kind.reasonNoun.prefix(1).uppercased() + kind.reasonNoun.dropFirst()
        guard isHeld else { return "\(job) for today, \(factor.reasonClause)." }
        // The objective says nothing the slot has not said already.
        guard factor != .objective else { return "\(job) for today, held for this block so you can track it." }
        return "\(job) for today, \(factor.reasonClause) and held for this block so you can track it."
    }
}

extension SlotReason {
    /// Nil when nothing filled the slot.
    init?(_ result: SlotFiller.SlotResult) {
        guard let kind = result.filledKind, let factor = result.topFactor else { return nil }
        // `SlotSessionDay` fills with no soreness in hand and only then refills
        // the blocked rows, so a recovery drop marks a stand-in for one day.
        let isStandIn = result.pools.contains { $0.dropped.contains { $0.filter == .recovery } }
        self.init(kind: kind, factor: factor, isLead: result.slot.tier == .lead,
                  isHeld: SlotScore.isHeld(result.slot) && !isStandIn)
    }
}

extension SlotKind {
    fileprivate var reasonNoun: String {
        switch self {
        case .squat:              return "squat"
        case .hinge:              return "hip hinge"
        case .horizontalPush:     return "chest press"
        case .inclinePush:        return "incline press"
        case .horizontalPull:     return "row"
        case .verticalPush:       return "overhead press"
        case .verticalPull:       return "vertical pull"
        case .singleLeg:          return "single-leg work"
        case .hamstringIsolation: return "hamstring work"
        case .quadIsolation:      return "quad work"
        case .glute:              return "glute work"
        case .lateralDelt:        return "side shoulder work"
        case .rearDelt:           return "rear shoulder work"
        case .biceps:             return "biceps work"
        case .triceps:            return "triceps work"
        case .calf:               return "calf work"
        case .core:               return "core work"
        case .carry:              return "loaded carry"
        }
    }
}

extension SlotScore.Factor {
    /// Why this movement and not another vetted one.
    fileprivate var reasonClause: String {
        switch self {
        case .objective:  return "picked to fit the session's goal"
        case .experience: return "matched to your experience"
        case .recovery:   return "picked to go easy on sore muscles"
        case .preference: return "picked to suit your preferences and goals"
        case .variety:    return "picked for a change from recent sessions"
        }
    }
}

extension GeneratedWorkout {
    /// The reason for `exerciseId`'s row. Nil for written rows and for a
    /// movement the lifter swapped in, which no plan row explains.
    func slotReason(forExerciseId id: Int) -> SlotReason? {
        exercises.first { $0.exerciseId == id }?.slotReason
    }
}
