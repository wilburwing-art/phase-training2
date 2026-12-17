// SlotMovement.swift: the movements vetted for each slot of a generated
// session (coach.db `slot_movements`, source db/source/slot_movements.json).
//
// The raw values are the database tokens. build_db.py holds the same list of
// kinds and refuses a source file with an unknown or empty one.

import Foundation

enum SlotKind: String, Codable, CaseIterable {
    case squat, hinge
    case horizontalPush = "horizontal-push"
    case inclinePush = "incline-push"
    case horizontalPull = "horizontal-pull"
    case verticalPush = "vertical-push"
    case verticalPull = "vertical-pull"
    case singleLeg = "single-leg"
    case hamstringIsolation = "hamstring-isolation"
    case quadIsolation = "quad-isolation"
    case glute
    case lateralDelt = "lateral-delt"
    case rearDelt = "rear-delt"
    case biceps, triceps, calf, core, carry
}

/// lead: a barbell-class lift that can open a session and be progressed for a
/// block. main: a compound that can carry the slot when no lead fits.
/// accessory: isolation, or a light or bodyweight variation.
enum SlotTier: String, Codable, CaseIterable {
    case lead, main, accessory
}

struct SlotMovement: Equatable {
    let exerciseId: Int
    let slug: String
    let kind: SlotKind
    let tier: SlotTier
    let minExperience: ExperienceLevel

    func suits(_ experience: ExperienceLevel) -> Bool {
        minExperience.seasonRank <= experience.seasonRank
    }
}
