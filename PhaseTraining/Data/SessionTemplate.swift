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
    }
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
