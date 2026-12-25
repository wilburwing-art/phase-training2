// WorkoutDiffBuilderTests.swift — Phase 13d/13f workout-edit shaping.
//
// WorkoutDiffBuilder.diff(for:workout:) takes a CoachWorkoutProposal and a
// snapshot of today's GeneratedWorkout and returns a WorkoutDiff (before +
// after). Swap preserves slot id and per-exercise targets; adjust clamps
// numeric inputs; unknown names are skipped silently.

import XCTest
@testable import PhaseTraining

final class WorkoutDiffBuilderTests: XCTestCase {

    // MARK: - Fixture

    private func fixtureWorkout() -> GeneratedWorkout {
        GeneratedWorkout(
            title: "Push Day",
            summary: "5 movements · ~45 min",
            exercises: [
                GeneratedExercise(id: "ex-0", exerciseId: 11, name: "Bench Press",
                                  pattern: "horizontal_push", isCompound: true,
                                  sets: 5, reps: "5", restSeconds: 180, notes: nil),
                GeneratedExercise(id: "ex-1", exerciseId: 12, name: "Overhead Press",
                                  pattern: "vertical_push", isCompound: true,
                                  sets: 4, reps: "8", restSeconds: 120, notes: nil),
                GeneratedExercise(id: "ex-2", exerciseId: 13, name: "Dips",
                                  pattern: "vertical_push", isCompound: false,
                                  sets: 3, reps: "8-10", restSeconds: 90, notes: nil),
            ],
            estimatedMinutes: 45,
            provenance: "test"
        )
    }

    private func proposal(_ changes: [WorkoutChange]) -> CoachWorkoutProposal {
        CoachWorkoutProposal(dateString: "2026-05-18", changes: changes, reasoning: "test")
    }

    // MARK: - swap

    func testSwapReplacesByNameCaseInsensitive() {
        let workout = fixtureWorkout()
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "swap", fromName: "bench press", toName: "Floor Press")]),
            workout: workout
        )
        XCTAssertFalse(diff.isNoop)
        XCTAssertEqual(diff.after.exercises[0].name, "Floor Press (Barbell)", "the alias resolves to the catalog name")
    }

    func testSwapPreservesSlotIdAndTargets() {
        let workout = fixtureWorkout()
        let priorBench = workout.exercises[0]
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "swap", fromName: "Bench Press", toName: "DB Bench")]),
            workout: workout
        )
        let after = diff.after.exercises[0]
        XCTAssertEqual(after.id, priorBench.id, "Slot id should survive swap (session pairing relies on it)")
        XCTAssertEqual(after.sets, priorBench.sets)
        XCTAssertEqual(after.reps, priorBench.reps)
        XCTAssertEqual(after.restSeconds, priorBench.restSeconds)
        XCTAssertEqual(after.exerciseId, 0, "exerciseId=0 sentinel marks 'no coach.db ref'")
    }

    func testSwapWithUnknownFromNameIsNoop() {
        let workout = fixtureWorkout()
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "swap", fromName: "Goblet Squat", toName: "Front Squat")]),
            workout: workout
        )
        XCTAssertTrue(diff.isNoop)
    }

    // MARK: - adjust

    func testAdjustClampsSetsToRange() {
        let workout = fixtureWorkout()
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([
                WorkoutChange(op: "adjust", exerciseName: "Bench Press", sets: 0),     // → 1
                WorkoutChange(op: "adjust", exerciseName: "Overhead Press", sets: 99), // → 20
            ]),
            workout: workout
        )
        XCTAssertEqual(diff.after.exercises[0].sets, 1)
        XCTAssertEqual(diff.after.exercises[1].sets, 20)
    }

    func testAdjustClampsRestSecondsToRange() {
        let workout = fixtureWorkout()
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([
                WorkoutChange(op: "adjust", exerciseName: "Bench Press", restSeconds: 5),     // → 15
                WorkoutChange(op: "adjust", exerciseName: "Dips", restSeconds: 9999),         // → 600
            ]),
            workout: workout
        )
        XCTAssertEqual(diff.after.exercises[0].restSeconds, 15)
        XCTAssertEqual(diff.after.exercises[2].restSeconds, 600)
    }

    func testAdjustRepsIsFreeText() {
        let workout = fixtureWorkout()
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([
                WorkoutChange(op: "adjust", exerciseName: "Dips", reps: "AMRAP")
            ]),
            workout: workout
        )
        XCTAssertEqual(diff.after.exercises[2].reps, "AMRAP")
    }

    func testAdjustUnknownNameIsNoop() {
        let workout = fixtureWorkout()
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "adjust", exerciseName: "Squat", sets: 3)]),
            workout: workout
        )
        XCTAssertTrue(diff.isNoop)
    }

    // MARK: - mixed batch

    func testMultipleChangesApplyIndependently() {
        let workout = fixtureWorkout()
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([
                WorkoutChange(op: "swap", fromName: "Bench Press", toName: "DB Bench"),
                WorkoutChange(op: "adjust", exerciseName: "Dips", sets: 5),
            ]),
            workout: workout
        )
        XCTAssertEqual(diff.after.exercises[0].name, "DB Bench")
        XCTAssertEqual(diff.after.exercises[2].sets, 5)
        XCTAssertEqual(diff.after.exercises[1].name, "Overhead Press", "Untouched exercise unchanged")
    }

    // MARK: - swap to a custom exercise

    /// The user named their own exercise, so the swap keeps its name and
    /// carries its negative id (catalog ids are positive, 0 is unresolved).
    func testSwapToACustomExerciseCarriesItsNegativeIdAndName() throws {
        let db = UserDatabase(path: ":memory:")
        let made = try db.createUserExercise(name: "Zorblax Floor Press", muscleBucket: .chest, notes: nil).get()
        let saved = ExerciseLookupCache.shared.userDB
        ExerciseLookupCache.shared.userDB = db
        defer { ExerciseLookupCache.shared.userDB = saved }

        let diff = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "swap", fromName: "Bench Press", toName: "zorblax floor press")]),
            workout: fixtureWorkout())
        let after = diff.after.exercises[0]
        XCTAssertEqual(after.exerciseId, -Int(made.id))
        XCTAssertEqual(after.name, "Zorblax Floor Press", "the stored custom name, not the model's casing")
    }

    // MARK: - Rep band

    private func bandedWorkout() -> GeneratedWorkout {
        var w = fixtureWorkout()
        w.exercises[2].repBand = 8...10
        w.exercises[2].uncutSets = 4
        return w
    }

    func testAdjustKeepsTheBandUnlessRepsAreSet() {
        let setsOnly = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "adjust", exerciseName: "Dips", sets: 5)]), workout: bandedWorkout())
        XCTAssertEqual(setsOnly.after.exercises[2].sets, 5)
        XCTAssertEqual(setsOnly.after.exercises[2].repBand, 8...10)
        XCTAssertNil(setsOnly.after.exercises[2].uncutSets, "the user's sets are what the next deload is cut from")

        let reps = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "adjust", exerciseName: "Dips", reps: "5")]), workout: bandedWorkout())
        XCTAssertEqual(reps.after.exercises[2].reps, "5")
        XCTAssertNil(reps.after.exercises[2].repBand)
        XCTAssertEqual(reps.after.exercises[2].uncutSets, 4)
    }

    func testSwapKeepsTheBand() {
        let diff = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "swap", fromName: "Dips", toName: "Floor Press")]),
            workout: bandedWorkout())
        XCTAssertNotEqual(diff.after.exercises[2].name, "Dips")
        XCTAssertEqual(diff.after.exercises[2].reps, "8-10")
        XCTAssertEqual(diff.after.exercises[2].repBand, 8...10)
    }

    // MARK: - Hold text on a swap (workout generator 4.36)

    /// The reps text of a slot written as `reps` after a card swaps its
    /// exercise to `name`.
    private func swappedSlot(reps: String, to name: String, band: ClosedRange<Int>? = nil) -> GeneratedExercise {
        var w = fixtureWorkout()
        w.exercises[0].exerciseId = 303
        w.exercises[0].name = "Fat-Grip Dead Hang"
        w.exercises[0].reps = reps
        w.exercises[0].repBand = band
        return WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "swap", fromName: "Fat-Grip Dead Hang", toName: name)]),
            workout: w).after.exercises[0]
    }

    func testSwapFromAHoldToARepExerciseTakesItsOwnDose() {
        for hold in ["8s hold", "20-45 sec", "6 hangs (7s on / 3s off)"] {
            let slot = swappedSlot(reps: hold, to: "Push-Up", band: 8...12)
            XCTAssertEqual(slot.name, "Push-Up")
            XCTAssertEqual(slot.reps, "8-15", hold)
            XCTAssertNil(slot.repBand, hold)
            XCTAssertEqual(slot.sets, 5, hold)
            XCTAssertEqual(slot.restSeconds, 180, hold)
        }
    }

    func testSwapFromAHoldToATimedDrillTakesItsOwnTime() {
        XCTAssertEqual(swappedSlot(reps: "8s hold", to: "Jump Rope").reps, "60s")
    }

    func testSwapFromAHoldToAnExerciseTheCatalogLacksTakesPlainReps() {
        let slot = swappedSlot(reps: "8s hold", to: "Zorblax Press")
        XCTAssertEqual(slot.exerciseId, 0)
        XCTAssertEqual(slot.reps, "8-12")
    }

    func testSwapBetweenHoldsKeepsTheHold() {
        for hold in ["Front Plank", "Plank", "Reverse Plank", "L-Sit", "Wall Sit",
                     "Hangboard Repeaters (Endurance Variant)"] {
            XCTAssertEqual(swappedSlot(reps: "8s hold", to: hold).reps, "8s hold", hold)
        }
    }

    func testSwapFromAHoldToATimedStrengthLiftTakesItsOwnTime() {
        XCTAssertEqual(swappedSlot(reps: "8s hold", to: "Lateral Step-Up").reps, "25 sec per side")
    }

    /// A circuit interval on a rep exercise is not a hold.
    func testSwapInACircuitKeepsTheInterval() {
        var w = fixtureWorkout()
        w.exercises[0].exerciseId = ExerciseLookupCache.shared.exerciseID(forName: "Goblet Squat") ?? 0
        w.exercises[0].name = "Goblet Squat"
        w.exercises[0].reps = "45 s"
        let after = WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "swap", fromName: "Goblet Squat", toName: "Push-Up")]),
            workout: w).after.exercises[0]
        XCTAssertEqual(after.name, "Push-Up")
        XCTAssertEqual(after.reps, "45 s")
    }

    func testSwapFromAPlainDoseKeepsIt() {
        XCTAssertEqual(swappedSlot(reps: "5", to: "Push-Up").reps, "5")
        XCTAssertEqual(swappedSlot(reps: "8 per side", to: "Push-Up").reps, "8 per side")
        XCTAssertEqual(swappedSlot(reps: "5", to: "Front Plank").reps, "5")
    }

    // MARK: - Distance text on a swap (workout generator 4.41)

    private func swappedCarry(reps: String, to name: String, band: ClosedRange<Int>? = nil) -> GeneratedExercise {
        var w = fixtureWorkout()
        w.exercises[0].exerciseId = ExerciseLookupCache.shared.exerciseID(forName: "Farmer's Carry") ?? 0
        w.exercises[0].name = "Farmer's Carry"
        w.exercises[0].reps = reps
        w.exercises[0].repBand = band
        return WorkoutDiffBuilder.diff(
            for: proposal([WorkoutChange(op: "swap", fromName: "Farmer's Carry", toName: name)]),
            workout: w).after.exercises[0]
    }

    func testSwapFromACarryToARepExerciseTakesItsOwnDose() {
        for distance in ["40-60 ft", "40 ft", "20-30m", "40 m", "40-60 ft per side", "30 yards"] {
            let slot = swappedCarry(reps: distance, to: "Push-Up", band: 8...12)
            XCTAssertEqual(slot.name, "Push-Up")
            XCTAssertEqual(slot.reps, "8-15", distance)
            XCTAssertNil(slot.repBand, distance)
            XCTAssertEqual(slot.sets, 5, distance)
            XCTAssertEqual(slot.restSeconds, 180, distance)
        }
    }

    func testSwapFromACarryToAHoldOrTimedDrillTakesItsOwnTime() {
        XCTAssertEqual(swappedCarry(reps: "40-60 ft", to: "Jump Rope").reps, "60s")
        XCTAssertNotNil(HoldProtocol.parse(swappedCarry(reps: "40-60 ft", to: "Front Plank").reps))
    }

    func testSwapFromACarryToAnExerciseTheCatalogLacksTakesPlainReps() {
        XCTAssertEqual(swappedCarry(reps: "40-60 ft", to: "Zorblax Press").reps, "8-12")
    }

    func testSwapBetweenCarriesKeepsTheDistance() {
        for carry in ["Yoke Walk", "Sandbag Bear Hug Carry", "Farmer Carry Loaded Hike", "Bear Crawl"] {
            let slot = swappedCarry(reps: "50 ft", to: carry)
            XCTAssertEqual(slot.name, carry)
            XCTAssertEqual(slot.reps, "50 ft", carry)
        }
    }

    /// Only a length unit makes a distance.
    func testSwapFromADoseThatIsNoDistanceKeepsIt() {
        for dose in ["8 per side", "10-12/side", "8-12", "AMRAP", "10 min EMOM", "max"] {
            XCTAssertEqual(swappedCarry(reps: dose, to: "Push-Up").reps, dose)
        }
    }
}
