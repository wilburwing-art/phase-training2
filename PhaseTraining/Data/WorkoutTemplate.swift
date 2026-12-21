// WorkoutTemplate.swift — Workout template models + the hardcoded upper-1 template.
// Ports `handoff/proto/data.jsx:3-17` to Swift.

import Foundation

struct ExerciseTemplate: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let type: String?
    let unit: String
    var targetSets: Int
    var targetReps: Int
    var rest: Int
    /// Coaching hints (build 70). Both nil for upper-1 + other hardcoded
    /// templates; populated when the workout comes from the generator's
    /// prescription path. Surface to the user above the set rows.
    var rpe: String?
    var tempo: String?
    /// Superset grouping (build 99). Propagated from
    /// routine_exercises.superset_group; null = not in a superset. Same
    /// integer across two-plus exercises means "rotate between these
    /// sets, then rest." Survives the trip through SessionStore into
    /// LoggedExercise so LogScreen can use it for visual + nav grouping.
    var supersetGroup: Int?
    /// The prescription as written ("8s hold", "6 hangs (7s on / 3s off)",
    /// "30-60 sec"). `targetReps` keeps only its leading number, which read a
    /// timed hold as that many reps; this keeps the text for Log and the hold
    /// timer. Nil for plain rep counts.
    var repsLabel: String? = nil
    /// Generated warm-up ramp for this lift. Session start inserts one
    /// warm-up row per step ahead of the working sets. Nil on payloads
    /// written before the field existed and on lifts with no ramp.
    var warmUpSets: [WarmUpSet]? = nil
    /// The rep band a generated row asks for. Nil on written rows.
    var repBand: ClosedRange<Int>? = nil

    /// Convenience init so the upper-1 template + everywhere else that
    /// constructs an ExerciseTemplate without coaching hints stays unchanged.
    init(id: String, name: String, type: String?, unit: String,
         targetSets: Int, targetReps: Int, rest: Int,
         rpe: String? = nil, tempo: String? = nil,
         supersetGroup: Int? = nil, repsLabel: String? = nil,
         warmUpSets: [WarmUpSet]? = nil,
         repBand: ClosedRange<Int>? = nil) {
        self.id = id
        self.name = name
        self.type = type
        self.unit = unit
        self.targetSets = targetSets
        self.targetReps = targetReps
        self.rest = rest
        self.rpe = rpe
        self.tempo = tempo
        self.supersetGroup = supersetGroup
        self.repsLabel = ExerciseTemplate.nonNumeric(repsLabel)
        self.warmUpSets = (warmUpSets?.isEmpty ?? true) ? nil : warmUpSets
        self.repBand = repBand
    }

    /// The row after the exercise editor saves, having opened on `opened` reps.
    /// Everything the editor does not show is kept. Unchanged reps also keep
    /// the target, the band and the written label, so a sets or rest edit
    /// leaves a hold a hold; new reps are the lifter's own number.
    func edited(sets: Int, reps: Int, openedWith opened: Int, rest: Int) -> ExerciseTemplate {
        var row = self
        row.targetSets = sets
        row.rest = rest
        if reps != opened {
            row.targetReps = reps
            row.repBand = nil
            row.repsLabel = nil
        }
        return row
    }

    /// The label only when it says more than a number ("8", "8-10" carry
    /// nothing `targetReps` doesn't).
    static func nonNumeric(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        return s.allSatisfy { $0.isNumber || $0 == "-" || $0 == " " } ? nil : s
    }
}

struct WorkoutTemplate: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let category: String
    let exercises: [ExerciseTemplate]
}

extension WorkoutTemplate {
    static let upper1 = WorkoutTemplate(
        id: "upper-1",
        name: "Upper Body Day 1",
        category: "Push / Pull / Accessories",
        exercises: [
            ExerciseTemplate(id: "bench",    name: "Bench Press",    type: "Barbell",  unit: "lbs",  targetSets: 5, targetReps: 5,  rest: 120),
            ExerciseTemplate(id: "pullup",   name: "Pull Up",        type: nil,        unit: "+lbs", targetSets: 4, targetReps: 5,  rest: 120),
            ExerciseTemplate(id: "ohp",      name: "Overhead Press", type: "Barbell",  unit: "lbs",  targetSets: 4, targetReps: 8,  rest: 120),
            ExerciseTemplate(id: "row",      name: "Incline Row",    type: "Dumbbell", unit: "lbs",  targetSets: 4, targetReps: 10, rest: 90),
            ExerciseTemplate(id: "skull",    name: "Skullcrusher",   type: "Barbell",  unit: "lbs",  targetSets: 3, targetReps: 10, rest: 90),
            ExerciseTemplate(id: "facepull", name: "Face Pull",      type: "Cable",    unit: "lbs",  targetSets: 3, targetReps: 15, rest: 60),
        ]
    )

    static func byId(_ id: String) -> WorkoutTemplate? {
        switch id {
        case "upper-1": return upper1
        default:        return nil
        }
    }
}

extension ExerciseTemplate {
    /// A picked movement owns its identity and logging unit.
    static func picked(_ exercise: Exercise, replacing old: ExerciseTemplate? = nil) -> ExerciseTemplate {
        ExerciseTemplate(
            id: "picked-\(UUID().uuidString)", name: exercise.name, type: exercise.modality,
            unit: LoggedExercise.unit(for: LoggedExercise.equipmentCategory(forPicked: exercise)),
            targetSets: exercise.defaultSets ?? old?.targetSets ?? 3,
            targetReps: exercise.defaultReps.flatMap { Int($0.prefix(while: \.isNumber)) } ?? old?.targetReps ?? 8,
            rest: AuthoredRoutine.parseRest(exercise.defaultRest) ?? old?.rest ?? 90,
            supersetGroup: old?.supersetGroup)
    }
}
