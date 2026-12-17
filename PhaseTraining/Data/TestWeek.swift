// TestWeek.swift — user model 3.2: the opt-in test week.
//
// When the arc deload fires for a lifter who opted in, the week is still the
// deload, but each main-lift day serves the matching test-week routine
// (coach.db 580 to 584) in place of its deload workout. Each main lift is
// tested at most once in the week. Days the user pinned keep what they pinned.
//
// `apply` is pure over the plan: the coach.db build is injected so tests can
// drive it with hand-built plans.

import Foundation

enum TestWeek {
    typealias Lift = StrengthStandards.CanonicalLift

    /// Test routine slug per main lift. Deadlift resolves through
    /// `deadliftSlug(dayExerciseName:sessions:)`.
    static let routineSlugs: [Lift: String] = [
        .squat: "test-week-squat",
        .bench: "test-week-bench",
        .ohp: "test-week-overhead-press",
    ]
    static let deadliftSlug = "test-week-deadlift"
    static let trapBarDeadliftSlug = "test-week-trap-bar-deadlift"

    /// coach.db routine id per test-week slug.
    static let routineIdBySlug: [String: Int] = Dictionary(
        CoachDatabase.shared.listRoutines()
            .filter { $0.slug.hasPrefix("test-week-") }
            .map { ($0.slug, $0.id) },
        uniquingKeysWith: { first, _ in first })

    /// The main lift a test-week routine tests: the inverse of
    /// `routineIdBySlug`. Both deadlift slugs map to `.deadlift`.
    static func lift(forRoutineId routineId: Int) -> Lift? {
        guard let slug = routineIdBySlug.first(where: { $0.value == routineId })?.key else { return nil }
        if slug == deadliftSlug || slug == trapBarDeadliftSlug { return .deadlift }
        return routineSlugs.first { $0.value == slug }?.key
    }

    /// The first exercise, in workout order, that logs a main lift not in
    /// `excluding`.
    static func lift(in workout: GeneratedWorkout,
                     excluding: Set<Lift>) -> (lift: Lift, exerciseName: String)? {
        for ex in workout.exercises {
            if let lift = StrengthRateFit.mainLift(named: ex.name), !excluding.contains(lift) {
                return (lift, ex.name)
            }
        }
        return nil
    }

    /// True for the barbell front squat, which `StrengthRateFit` does not
    /// count as a squat (user model 3.8).
    static func isFrontSquat(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("front squat") && lower.contains("barbell")
    }

    /// The first barbell front squat in the workout, as a squat test host.
    static func frontSquat(in workout: GeneratedWorkout) -> (lift: Lift, exerciseName: String)? {
        workout.exercises.first { isFrontSquat($0.name) }.map { (.squat, $0.name) }
    }

    /// The deadlift variation the user logs. The newest saved session with a
    /// deadlift that has a done set decides; with none logged, the day's own
    /// exercise name decides. Trap or hex bar → the trap bar test.
    static func deadliftSlug(dayExerciseName: String, sessions: [SavedSession]) -> String {
        let logged = sessions.sorted { $0.startTime > $1.startTime }.lazy
            .flatMap(\.exercises)
            .first { ex in
                StrengthRateFit.mainLift(named: ex.name) == .deadlift && ex.sets.contains(where: \.done)
            }
        return isTrapBar(logged?.name ?? dayExerciseName) ? trapBarDeadliftSlug : deadliftSlug
    }

    private static func isTrapBar(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("trap") || lower.contains("hex")
    }

    /// The test routine's slug for `lift` on a day whose exercise is `exerciseName`.
    static func slug(for lift: Lift, exerciseName: String, sessions: [SavedSession]) -> String? {
        lift == .deadlift
            ? deadliftSlug(dayExerciseName: exerciseName, sessions: sessions)
            : routineSlugs[lift]
    }

    /// Whether the trap bar test still holds a trap or hex bar deadlift after
    /// this user's injury, equipment and preference filters. Muscle recovery
    /// plays no part: a sore day is for the build to refuse.
    static func canServeTrapBar(memory: TrainingMemory, profile: DemographicProfile) -> Bool {
        guard let routineId = routineIdBySlug[trapBarDeadliftSlug] else { return false }
        return AuthoredRoutine.resolvedRows(forRoutineId: routineId, profile: profile,
                                            preferences: RoutinePreferences.from(memory),
                                            experience: memory.experience)
            .contains { isTrapBar($0.name) }
    }

    /// Serve the test routines on the week's main-lift days. A day is eligible
    /// when it is a lift day with a workout and the user pinned nothing on
    /// it (no picked routine, no saved workout). A day with no untested main
    /// lift, or whose build comes back nil or without the lift (an injury or
    /// equipment filter changed it), keeps its deload workout.
    ///
    /// A barbell front squat day hosts the squat test only when no back squat
    /// day in range took it (user model 3.8): a second pass after the main
    /// one, so a week with a back squat day tests the squat there.
    ///
    /// `alreadyTested` seeds the tested set, so a re-run after a check-in does
    /// not test a lift the week already serves. `from` skips days that start
    /// before its start of day. A day already serving a test routine keeps it.
    ///
    /// `trapBarServable` is `canServeTrapBar` for this user. When false, the
    /// barbell deadlift test stands in for the trap bar one.
    static func apply(to plan: WeekPlan,
                      overrides: WeekOverrides,
                      sessions: [SavedSession],
                      trapBarServable: Bool,
                      alreadyTested: Set<Lift> = [],
                      from: Date? = nil,
                      build: (_ routineId: Int, _ day: DayPlan) -> GeneratedWorkout?) -> WeekPlan {
        var updated = plan
        var tested = alreadyTested
        let fromStart = from.map { Calendar.current.startOfDay(for: $0) }
        let order = updated.days.indices.sorted { updated.days[$0].date < updated.days[$1].date }
        let passes: [(GeneratedWorkout, Set<Lift>) -> (lift: Lift, exerciseName: String)?] = [
            { workout, tested in lift(in: workout, excluding: tested) },
            { workout, tested in tested.contains(.squat) ? nil : frontSquat(in: workout) },
        ]
        for find in passes {
            for idx in order {
                let day = updated.days[idx]
                guard day.kind == .lift, let workout = day.generatedWorkout,
                      fromStart.map({ Calendar.current.startOfDay(for: day.date) >= $0 }) ?? true,
                      day.routineId.flatMap(lift(forRoutineId:)) == nil,
                      overrides.override(on: day.date)?.routineId == nil,
                      overrides.customRoutineId(for: day.date) == nil,
                      let found = find(workout, tested),
                      let slug = slug(for: found.lift, exerciseName: found.exerciseName, sessions: sessions),
                      let routineId = routineIdBySlug[
                          slug == trapBarDeadliftSlug && !trapBarServable ? deadliftSlug : slug],
                      let test = build(routineId, day),
                      test.exercises.contains(where: { StrengthRateFit.mainLift(named: $0.name) == found.lift })
                else { continue }
                updated.days[idx].generatedWorkout = test
                updated.days[idx].routineId = routineId
                updated.days[idx].title = test.title
                tested.insert(found.lift)
            }
        }
        return updated
    }

    /// The test routine as served: authored sets and reps with no load
    /// target, and the standard ramp on the first exercise. The overload hint
    /// maps the best set to 3 reps and steps it up 2.5% (225x5 reads about
    /// 245x3, past the estimated 3RM), against an RPE 8-9 top set, so the
    /// lifter works up by feel instead.
    static func workout(routineId: Int, memory: TrainingMemory, context: GeneratorContext,
                        focus: WorkoutFocus, profile: DemographicProfile,
                        blockedBuckets: Set<String> = []) -> GeneratedWorkout? {
        guard var workout = AuthoredRoutine.workout(
            forRoutineId: routineId, memory: memory, context: context,
            focus: focus, profile: profile, blockedBuckets: blockedBuckets, loadTargets: false),
              !workout.exercises.isEmpty else { return nil }
        workout.exercises[0].warmUpSets = WarmUpSet.standardRamp
        return workout
    }
}
