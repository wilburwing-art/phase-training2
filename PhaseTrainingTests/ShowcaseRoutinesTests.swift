// ShowcaseRoutinesTests.swift — showcase 2.1: the four general routines built
// by id for the Today wheel, and the card fields a wheel stop carries.
//
// Runs against the real bundled coach.db.

import XCTest
@testable import PhaseTraining

final class ShowcaseRoutinesTests: XCTestCase {

    private func memory(equipment: [Equipment]) -> TrainingMemory {
        var memory = TrainingMemory()
        memory.equipment = equipment
        memory.primarySport = Sport.resolve(slug: "mountain-biking")
        return memory
    }

    func testEveryShowcaseRoutineBuildsAFullSessionWithAFullGym() {
        let mem = memory(equipment: [.fullGym])
        let profile = DemographicProfile.from(mem)
        for id in ShowcaseRoutines.ids {
            let workout = ShowcaseRoutines.workout(routineId: id, memory: mem, profile: profile)
            XCTAssertNotNil(workout, "routine \(id)")
            XCTAssertGreaterThanOrEqual(workout?.exercises.count ?? 0, 4, "routine \(id)")
            XCTAssertTrue(workout?.exercises.allSatisfy { $0.exerciseId > 0 && $0.sets > 0 } ?? false,
                          "routine \(id)")
            XCTAssertEqual(workout?.authoredRoutineId, id)
        }
    }

    func testBodyweightProfileSwapsOrDropsGymRows() {
        let gym = memory(equipment: [.fullGym])
        let bw = memory(equipment: [.bodyweight])
        let gymProfile = DemographicProfile.from(gym)
        let bwProfile = DemographicProfile.from(bw)
        for id in ShowcaseRoutines.ids {
            let full = ShowcaseRoutines.workout(routineId: id, memory: gym, profile: gymProfile)
            guard let workout = ShowcaseRoutines.workout(routineId: id, memory: bw, profile: bwProfile) else {
                continue
            }
            XCTAssertFalse(workout.exercises.isEmpty, "routine \(id)")
            let swapped = workout.exercises.contains { ($0.notes ?? "").contains("Swapped in for") }
            let differs = workout.exercises.map(\.exerciseId) != full?.exercises.map(\.exerciseId)
            XCTAssertTrue(swapped || differs,
                          "routine \(id) served the full-gym list unchanged to a bodyweight profile")
        }
    }

    func testBuildIsDeterministic() {
        let mem = memory(equipment: [.fullGym])
        let profile = DemographicProfile.from(mem)
        for id in ShowcaseRoutines.ids {
            let a = ShowcaseRoutines.workout(routineId: id, memory: mem, profile: profile)
            let b = ShowcaseRoutines.workout(routineId: id, memory: mem, profile: profile)
            XCTAssertEqual(a?.exercises.map(\.exerciseId), b?.exercises.map(\.exerciseId), "routine \(id)")
            XCTAssertEqual(a?.title, b?.title, "routine \(id)")
        }
    }

    func testShowcaseRoutinesNeverServeOnAPlannedDay() {
        let slugs = CoachDatabase.shared.sportCategoryRows().map(\.slug)
        XCTAssertFalse(slugs.isEmpty)
        let showcase = Set(ShowcaseRoutines.ids)
        // Every routines.phase value, so every label the selector can ask for.
        let labels = AuthoredRoutineSelector.allPhaseLabels
        for phase in SeasonPhase.allCases {
            XCTAssertTrue(Set(AuthoredRoutineSelector.phaseLabels(for: phase)).isSubset(of: Set(labels)))
        }
        for slug in slugs + [AuthoredRoutineSelector.genericBaseSlug] {
            let served = Set(CoachDatabase.shared.authoredRoutineIds(sportSlug: slug, phaseLabels: labels))
            XCTAssertTrue(served.isDisjoint(with: showcase), "\(slug) serves \(served.intersection(showcase))")
        }
    }

    func testShowcaseOptionCarriesGoalAndCardFields() {
        let mem = memory(equipment: [.fullGym])
        let profile = DemographicProfile.from(mem)
        let expected: [Int: String] = [573: "Strength", 574: "Strength",
                                       575: "Muscle growth", 576: "Muscle growth"]
        for (id, goal) in expected {
            guard let workout = ShowcaseRoutines.workout(routineId: id, memory: mem, profile: profile) else {
                XCTFail("routine \(id) did not build"); continue
            }
            let option = WorkoutWheelOption.showcase(routineId: id, workout: workout)
            XCTAssertEqual(option.goalLabel, goal)
            XCTAssertEqual(option.id, "showcase:\(id)")
            XCTAssertEqual(option.id, WorkoutWheelOption.showcaseId(id))
            XCTAssertTrue(option.isShowcase)
            XCTAssertFalse(option.isSample)
            XCTAssertNil(option.routineId)
            XCTAssertNil(option.subtitle)
            XCTAssertEqual(option.showcaseRoutineId, id)
            XCTAssertEqual(option.title, workout.title)
            XCTAssertEqual(option.minutes, workout.estimatedMinutes)
            XCTAssertLessThanOrEqual(option.exerciseNames.count, 5)
            XCTAssertEqual(option.exerciseNames, Array(workout.exercises.map(\.name).prefix(5)))
        }
    }

    func testIdOutsideTheListReturnsNil() {
        let mem = memory(equipment: [.fullGym])
        let profile = DemographicProfile.from(mem)
        // 299 is a real authored routine; it still is not a showcase stop.
        for id in [0, -1, 299, 572, 577] {
            XCTAssertNil(ShowcaseRoutines.workout(routineId: id, memory: mem, profile: profile), "id \(id)")
        }
    }

    func testGoalTileLookup() {
        XCTAssertEqual(WorkoutGoalTile.tile(forGoal: "strength"), .strength)
        XCTAssertEqual(WorkoutGoalTile.tile(forGoal: "direct_strength"), .strength)
        XCTAssertEqual(WorkoutGoalTile.tile(forGoal: "hypertrophy"), .hypertrophy)
        XCTAssertEqual(WorkoutGoalTile.tile(forGoal: "pt_rehab"), .prehab)
        XCTAssertEqual(WorkoutGoalTile.tile(forGoal: "mobility"), .other)
        XCTAssertEqual(WorkoutGoalTile.tile(forGoal: nil), .other)
        XCTAssertEqual(CoachDatabase.shared.routineGoal(id: 573), "strength")
        XCTAssertNil(CoachDatabase.shared.routineGoal(id: -1))
    }

    func testFillCardTakesMinutesAndFirstFiveNames() {
        let mem = memory(equipment: [.fullGym])
        let profile = DemographicProfile.from(mem)
        guard var workout = ShowcaseRoutines.workout(routineId: 573, memory: mem, profile: profile),
              let first = workout.exercises.first else {
            return XCTFail("573 did not build")
        }
        while workout.exercises.count < 7 { workout.exercises.append(first) }
        var option = WorkoutWheelOption(id: "x", title: "x", subtitle: nil, routineId: nil)
        option.fillCard(from: workout)
        XCTAssertEqual(option.minutes, workout.estimatedMinutes)
        XCTAssertEqual(option.exerciseNames, Array(workout.exercises.map(\.name).prefix(5)))
        XCTAssertNil(option.goalLabel)
    }

    func testSavedOptionOrdersByPositionAndEstimatesMinutes() {
        func row(_ name: String, _ position: Int, sets: Int?, reps: String?) -> CustomRoutineExercise {
            CustomRoutineExercise(id: UUID().uuidString, exerciseId: position + 1, name: name,
                                  position: position, sets: sets, reps: reps)
        }
        let routine = CustomRoutine(
            id: "r1", name: "Legs",
            exercises: [row("F", 5, sets: 4, reps: "8"), row("A", 0, sets: nil, reps: nil),
                        row("C", 2, sets: 1, reps: "20 min"), row("B", 1, sets: 3, reps: "10"),
                        row("E", 4, sets: 3, reps: "10"), row("D", 3, sets: 3, reps: "10")],
            createdAt: Date())
        let option = WorkoutWheelOption.saved(routine)
        XCTAssertEqual(option.exerciseNames, ["A", "B", "C", "D", "E"])
        // A has no sets and counts as 3, the default CustomRoutine.swift serves.
        // 3+3+3+3+4 sets at 90 s = 1440 s, plus 20 min = 2640 s.
        XCTAssertEqual(option.minutes, 2640 / 60)
        XCTAssertEqual(option.routineId, "r1")
        XCTAssertNil(option.goalLabel)
        XCTAssertFalse(option.isShowcase)

        let tiny = CustomRoutine(id: "r2", name: "", exercises: [row("A", 0, sets: 1, reps: "5")],
                                 createdAt: Date())
        let tinyOption = WorkoutWheelOption.saved(tiny)
        XCTAssertEqual(tinyOption.minutes, 15, "floored at 15")
        XCTAssertEqual(tinyOption.title, "Saved workout")
    }
}
