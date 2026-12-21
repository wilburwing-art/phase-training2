// CustomRoutine.swift — user-created workouts.
//
// Stored as JSON in UserDefaults (key: `pt_custom_routines`). Kept structurally
// distinct from the bundled `Routine` type so coach.db stays read-only and we
// don't have to invent fake int ids for custom rows.
//
// Each CustomRoutine owns its own exercise list. Each CustomRoutineExercise
// references a real coach.db exercise by id (so substitutions still work) but
// carries its own sets / reps / rest / notes that the user picked when
// building the workout.
//
// Bridges to the active-session runtime via `toWorkoutTemplate()`.

import Foundation

struct CustomRoutine: Codable, Identifiable, Hashable {
    var id: String           // UUID().uuidString
    var name: String
    var exercises: [CustomRoutineExercise]
    var createdAt: Date
}

struct CustomRoutineExercise: Codable, Identifiable, Hashable {
    var id: String           // UUID().uuidString
    var exerciseId: Int      // coach.db exercises.id
    var name: String
    var position: Int
    var sets: Int?
    var reps: String?
    var rest: String?
    var notes: String?
    /// Optional integer that groups two-plus exercises into a superset.
    /// Same value across rows = "rotate sets between these, rest after the
    /// last." Mirrors routine_exercises.superset_group. Optional so older
    /// JSON-encoded routines decode unchanged.
    var supersetGroup: Int?
}

// MARK: - Bridging to the workout runtime

extension CustomRoutine {
    /// Empty starter for the "+ Create custom workout" entry point.
    /// A4 — copy a bundled coach.db routine into an editable saved workout,
    /// keeping each row's exercise id, prescription and superset group. Rows
    /// come from `CoachDatabase.exercises(forRoutineId:)`; order follows
    /// their `position`.
    static func from(bundledName name: String, exercises rows: [RoutineExercise],
                     now: Date = Date()) -> CustomRoutine {
        let ordered = rows.sorted { $0.position < $1.position }
        return CustomRoutine(
            id: UUID().uuidString,
            name: name,
            exercises: ordered.enumerated().map { idx, row in
                CustomRoutineExercise(
                    id: UUID().uuidString,
                    exerciseId: row.exerciseId,
                    name: row.name,
                    position: idx,
                    sets: row.sets,
                    reps: row.reps,
                    rest: row.rest,
                    notes: row.notes,
                    supersetGroup: row.supersetGroup)
            },
            createdAt: now)
    }

    static func makeBlank() -> CustomRoutine {
        CustomRoutine(
            id: UUID().uuidString,
            name: "",
            exercises: [],
            createdAt: Date()
        )
    }

    /// Convert to a WorkoutTemplate so SessionStore.createSession can consume
    /// it the same way it consumes bundled routines.
    func toWorkoutTemplate() -> WorkoutTemplate {
        // Reps-only movements log as bodyweight (no weight input on the log row).
        let categories = LoggedExercise.equipmentCategories(
            forExerciseIds: Set(exercises.map(\.exerciseId)))
        return WorkoutTemplate(
            id: "custom-\(id)",
            name: name.isEmpty ? "Custom workout" : name,
            category: "Custom",
            exercises: exercises.map { cex in
                ExerciseTemplate(
                    id: "cex-\(cex.id)",
                    name: cex.name,
                    type: nil,
                    unit: LoggedExercise.unit(for: categories[cex.exerciseId]),
                    targetSets: cex.sets ?? 3,
                    targetReps: Self.parseRepsLeading(cex.reps) ?? 8,
                    rest: AuthoredRoutine.parseRest(cex.rest) ?? 90,
                    supersetGroup: cex.supersetGroup,
                    repsLabel: cex.reps
                )
            }
        )
    }

    private static func parseRepsLeading(_ s: String?) -> Int? {
        guard let s, let digits = s.prefix(while: { $0.isNumber }).description as String?, let n = Int(digits) else { return nil }
        return n
    }
}

extension CustomRoutine {
    static func copying(_ template: WorkoutTemplate, store: SessionStore) -> CustomRoutine {
        CustomRoutine(
            id: UUID().uuidString, name: template.name,
            exercises: template.exercises.enumerated().map { index, row in
                CustomRoutineExercise(
                    id: UUID().uuidString, exerciseId: ExerciseNameLookup.anyId(row.name) ?? 0,
                    name: row.name, position: index + 1, sets: row.targetSets,
                    reps: row.repsLabel ?? String(store.askedReps(for: row, templateId: template.id)),
                    rest: "\(row.rest)s", notes: nil, supersetGroup: row.supersetGroup)
            }, createdAt: Date())
    }
}
