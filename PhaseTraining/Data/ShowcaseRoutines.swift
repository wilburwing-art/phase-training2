//
//  ShowcaseRoutines.swift
//  PhaseTraining
//
//  The four general-purpose routines (upper and lower, strength and muscle
//  growth) that the Today wheel can offer as stops. They carry no sport tag,
//  so the authored selector never serves them on a planned day; this builds
//  them directly by id with the user's equipment swaps and injury filters.
//

import Foundation

enum ShowcaseRoutines {
    static let ids = [573, 574, 575, 576]

    /// The split each routine trains, for the resolver's focus argument.
    static func focus(routineId: Int) -> WorkoutFocus? {
        switch routineId {
        case 573, 575: return .upper
        case 574, 576: return .lower
        default:       return nil
        }
    }

    /// The routine as authored, resolved for this user. nil for an id outside
    /// `ids`, or when nothing runnable is left after equipment and injury
    /// filtering. The routines carry no week progression, so no plan week.
    static func workout(routineId: Int, memory: TrainingMemory, profile: DemographicProfile,
                        context: GeneratorContext = .empty) -> GeneratedWorkout? {
        guard ids.contains(routineId), let focus = focus(routineId: routineId) else { return nil }
        guard let workout = AuthoredRoutine.workout(
            forRoutineId: routineId, memory: memory, context: context,
            focus: focus, profile: profile),
              !workout.exercises.isEmpty else { return nil }
        return workout
    }
}
