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

    /// The template for one person, with the limits `SetScheme.adjusted` gives
    /// other sessions: a beginner's sets, effort and rep floor, and at 60 and
    /// over more rest and an effort cap. An advanced athlete's extra sets come
    /// from the week's balance (`SlotWeek`).
    /// Set before a day is fitted to its minutes, so the time is counted right.
    func adjusted(experience: ExperienceLevel, age: Int?) -> SessionTemplate {
        let isBeginner = experience == .beginner
        let isMaster = age.map { $0 >= SetScheme.masterAge } ?? false
        guard isBeginner || isMaster else { return self }
        return SessionTemplate(id: id, name: name, objective: objective, slots: slots.map { slot in
            var (sets, reps, rest, rpe) = (slot.sets, slot.reps, slot.restSeconds, slot.rpe)
            if isBeginner {
                sets = min(sets, SetScheme.beginnerSetCap)
                rpe = min(rpe, Double(SetScheme.beginnerRPECap))
                let floor = SetScheme.beginnerRepFloor
                if reps.lowerBound < floor.lowerBound {
                    reps = floor.lowerBound...max(reps.upperBound, floor.upperBound)
                }
            }
            if isMaster {
                rest += SetScheme.masterExtraRest
                rpe = min(rpe, Double(SetScheme.masterRPECap))
            }
            return Slot(position: slot.position, kind: slot.kind, tier: slot.tier, sets: sets, reps: reps,
                        restSeconds: rest, rpe: rpe, isRequired: slot.isRequired, fallbackKinds: slot.fallbackKinds)
        })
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
