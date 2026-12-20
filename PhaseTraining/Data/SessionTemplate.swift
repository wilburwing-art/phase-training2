// SessionTemplate.swift: the shape of a generated session, an ordered list of
// slots with their role and prescription (coach.db `session_templates` and
// `session_template_slots`, source db/source/session_template*.json).
//
// The raw values are the database tokens. build_db.py refuses a template that
// is out of order or has a slot no beginner movement can fill.

import Foundation

enum TemplateObjective: String, CaseIterable {
    case strength, size, general
}

struct SessionTemplate: Equatable {
    let id: String
    let name: String
    let objective: TemplateObjective
    let slots: [Slot]

    struct Slot: Equatable {
        let position: Int
        let kind: SlotKind
        let tier: SlotTier
        let sets: Int
        let reps: ClosedRange<Int>
        let restSeconds: Int
        let rpe: Double
        let isRequired: Bool
        let fallbackKinds: [SlotKind]

        /// Working time plus rest: 3 s a rep at the top of the range and 15 s
        /// to set up, then the rest after each set, the last one included as
        /// the change to the next slot. Warm-up sets are not counted.
        var estimatedSeconds: Int { estimatedSeconds(sets: sets) }

        /// The same with `sets` in place of the template's count.
        func estimatedSeconds(sets: Int) -> Int {
            sets * (3 * reps.upperBound + 15 + restSeconds)
        }
    }

    /// Minutes for `slots` (all of them by default), by `Slot.estimatedSeconds`.
    func estimatedMinutes(_ slots: [Slot]? = nil) -> Double {
        Double((slots ?? self.slots).reduce(0) { $0 + $1.estimatedSeconds }) / 60
    }

    var requiredSlots: [Slot] { slots.filter(\.isRequired) }
}

extension SlotTier {
    /// Movement tiers a template slot of this tier may be filled from. Keep in
    /// step with ACCEPTED_MOVEMENT_TIERS in scripts/db/build_db.py. A lead slot
    /// takes a main movement too: vertical pull has no beginner lead, and
    /// single-leg and the isolation kinds have no lead at all.
    var acceptedMovementTiers: [SlotTier] {
        switch self {
        case .lead, .main: return [.lead, .main]
        case .accessory: return [.main, .accessory]
        }
    }
}

extension ComplementFocus {
    /// The template a generated complement day is built from: one per focus,
    /// general objective, named for the focus (`title`).
    var templateId: String {
        let kebab = rawValue.reduce(into: "") { out, ch in
            out += ch.isUppercase ? "-\(ch.lowercased())" : String(ch)
        }
        return "complement-\(kebab)-general"
    }
}
