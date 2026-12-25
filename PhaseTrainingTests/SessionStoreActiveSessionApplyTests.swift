// SessionStoreActiveSessionApplyTests.swift — Phase 13f loss-prevention.
//
// SessionStore.applyWorkoutDiffToActiveSession must mutate the live exercise
// list to reflect a coach swap/adjust WITHOUT losing user-entered logged sets.
// These tests pin the contract because regressing it would silently delete
// logged work mid-session.

import XCTest
@testable import PhaseTraining

final class SessionStoreActiveSessionApplyTests: XCTestCase {

    // MARK: - Fixture helpers

    private func defaults() -> UserDefaults {
        let suite = "SessionStoreActiveSessionApplyTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    private func gex(_ id: String, _ exerciseId: Int, _ name: String, sets: Int, reps: String, rest: Int) -> GeneratedExercise {
        GeneratedExercise(id: id, exerciseId: exerciseId, name: name,
                          pattern: nil, isCompound: true,
                          sets: sets, reps: reps, restSeconds: rest, notes: nil)
    }

    private func workout(_ exs: [GeneratedExercise], title: String = "Push") -> GeneratedWorkout {
        GeneratedWorkout(title: title, summary: "test", exercises: exs, estimatedMinutes: 45, provenance: "test")
    }

    private func loggedExercise(_ id: String, _ name: String, target: Int, doneCount: Int) -> LoggedExercise {
        let sets = (0..<target).map { i in
            LoggedSet(num: i + 1,
                      weight: i < doneCount ? "135" : "",
                      reps: i < doneCount ? "5" : "",
                      rpe: i < doneCount ? "8" : "",
                      done: i < doneCount)
        }
        return LoggedExercise(id: id, name: name, type: nil, unit: "lbs",
                              targetSets: target, targetReps: 5, rest: 180,
                              sets: sets, prevSets: [])
    }

    // MARK: - Preserve done=true on surviving exercises

    func testAdjustPreservesAllDoneSetsOnSurvivingExercise() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test",
            name: "Push Day",
            category: "Generated",
            startTime: Date(),
            exercises: [loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 4)],
            feel: nil, note: nil
        ))

        let before = workout([gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180)])
        var after = before
        after.exercises[0].sets = 3   // user "lighter today, only 3 sets"
        let diff = WorkoutDiff(before: before, after: after,
                               changes: [WorkoutChange(op: "adjust", exerciseName: "Bench Press", sets: 3)],
                               reasoning: nil)

        XCTAssertTrue(store.applyWorkoutDiffToActiveSession(diff, forDay: Date()))
        let updated = store.active!.exercises[0]

        XCTAssertEqual(updated.targetSets, 3, "Target updated")
        XCTAssertEqual(updated.sets.filter(\.done).count, 4, "All 4 logged sets are preserved")
        XCTAssertEqual(updated.sets.first?.weight, "135")
    }

    func testAdjustPadsEmptySetsWhenTargetGrows() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [loggedExercise("gex-ex-0", "Bench Press", target: 3, doneCount: 0)],
            feel: nil, note: nil
        ))

        let before = workout([gex("ex-0", 11, "Bench Press", sets: 3, reps: "5", rest: 180)])
        var after = before
        after.exercises[0].sets = 5
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        let updated = store.active!.exercises[0]
        XCTAssertEqual(updated.sets.count, 5)
        XCTAssertTrue(updated.sets.allSatisfy { !$0.done }, "New rows are empty + undone")
    }

    // MARK: - Swap: new exercise gets fresh empty sets

    func testSwapInsertsFreshLoggedExerciseForNewName() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [
                loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 0),
                loggedExercise("gex-ex-1", "Overhead Press", target: 4, doneCount: 0),
            ],
            feel: nil, note: nil
        ))

        let before = workout([
            gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180),
            gex("ex-1", 12, "Overhead Press", sets: 4, reps: "8", rest: 120),
        ])
        var after = before
        after.exercises[0] = gex("ex-0", 0, "Floor Press", sets: 5, reps: "5", rest: 180)
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        let exs = store.active!.exercises
        XCTAssertEqual(exs.count, 2)
        XCTAssertEqual(exs[0].name, "Floor Press")
        XCTAssertEqual(exs[0].sets.count, 5)
        XCTAssertTrue(exs[0].sets.allSatisfy { !$0.done })
    }

    // MARK: - Removed exercise with done work is carried forward (lossless)

    func testRemovedExerciseWithLoggedWorkIsCarriedForward() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [
                loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 3),  // user logged work
                loggedExercise("gex-ex-1", "Overhead Press", target: 4, doneCount: 0)
            ],
            feel: nil, note: nil
        ))

        let before = workout([
            gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180),
            gex("ex-1", 12, "Overhead Press", sets: 4, reps: "8", rest: 120),
        ])
        // Coach removed Bench from the workout entirely. User had 3 done sets — must persist.
        let after = workout([gex("ex-1", 12, "Overhead Press", sets: 4, reps: "8", rest: 120)])
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        let exs = store.active!.exercises
        XCTAssertEqual(exs.count, 2, "Bench survives because user had logged sets there")
        XCTAssertTrue(exs.contains { $0.name == "Bench Press" })
    }

    func testRemovedExerciseWithoutLoggedWorkIsDropped() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [
                loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 0),    // no logged work
                loggedExercise("gex-ex-1", "Overhead Press", target: 4, doneCount: 0),
            ],
            feel: nil, note: nil
        ))

        let before = workout([
            gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180),
            gex("ex-1", 12, "Overhead Press", sets: 4, reps: "8", rest: 120),
        ])
        let after = workout([gex("ex-1", 12, "Overhead Press", sets: 4, reps: "8", rest: 120)])
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        let exs = store.active!.exercises
        XCTAssertEqual(exs.count, 1)
        XCTAssertEqual(exs[0].name, "Overhead Press", "Bench dropped — no work to preserve")
    }

    // MARK: - Title sync

    func testSessionNameMirrorsDiffAfterTitle() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [loggedExercise("gex-ex-0", "Bench Press", target: 3, doneCount: 0)],
            feel: nil, note: nil
        ))
        let before = workout([gex("ex-0", 11, "Bench Press", sets: 3, reps: "5", rest: 180)], title: "Push Day")
        let after  = workout([gex("ex-0", 11, "Bench Press", sets: 3, reps: "5", rest: 180)], title: "Lighter Push")
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        XCTAssertEqual(store.active?.name, "Lighter Push")
    }

    // MARK: - No active session

    func testReturnsFalseWhenNoActiveSession() {
        let store = SessionStore(defaults: defaults())
        let w = workout([gex("ex-0", 11, "Bench", sets: 3, reps: "5", rest: 180)])
        let diff = WorkoutDiff(before: w, after: w, changes: [], reasoning: nil)
        XCTAssertFalse(store.applyWorkoutDiffToActiveSession(diff, forDay: Date()))
    }

    // MARK: - Match by id, not name (the #11 fix)

    /// A swap keeps the slot id but changes the name. Matching by id preserves
    /// the logged sets; the old name-match dropped + re-added the row, losing them.
    func testSwapByIdPreservesLoggedSets() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 3)],
            feel: nil, note: nil
        ))

        let before = workout([gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180)])
        var after = before
        after.exercises[0] = gex("ex-0", 0, "Floor Press", sets: 5, reps: "5", rest: 180) // same id, new name
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        let exs = store.active!.exercises
        XCTAssertEqual(exs.count, 1, "Swap updates in place — no orphaned Bench row")
        XCTAssertEqual(exs[0].name, "Floor Press", "Name reflects the swap")
        XCTAssertEqual(exs[0].sets.filter(\.done).count, 3, "The 3 logged sets survive the swap")
        XCTAssertEqual(exs[0].sets.first?.weight, "135")
    }

    /// Two exercises share a name but have distinct ids — the name-keyed map
    /// collapsed them; id-keying keeps both and preserves the worked one's sets.
    func testDuplicateNamesNotCollapsedByIdMatch() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Arms", category: "Generated", startTime: Date(),
            exercises: [
                loggedExercise("gex-ex-0", "Dumbbell Press", target: 3, doneCount: 2),  // worked
                loggedExercise("gex-ex-1", "Dumbbell Press", target: 3, doneCount: 0),
            ],
            feel: nil, note: nil
        ))

        let before = workout([
            gex("ex-0", 11, "Dumbbell Press", sets: 3, reps: "8", rest: 120),
            gex("ex-1", 11, "Dumbbell Press", sets: 3, reps: "8", rest: 120),
        ])
        let diff = WorkoutDiff(before: before, after: before, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        let exs = store.active!.exercises
        XCTAssertEqual(exs.count, 2, "Duplicate-named rows stay separate by id")
        XCTAssertEqual(exs.first(where: { $0.id == "gex-ex-0" })?.sets.filter(\.done).count, 2,
                       "The worked row keeps its logged sets")
    }

    /// A genuinely new exercise (id matches nothing) is still added fresh.
    func testGenuineAddStillAddsFreshExercise() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 2)],
            feel: nil, note: nil
        ))

        let before = workout([gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180)])
        let after = workout([
            gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180),
            gex("ex-9", 99, "Cable Fly", sets: 3, reps: "12", rest: 90), // unmatched id → fresh add
        ])
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        let exs = store.active!.exercises
        XCTAssertEqual(exs.count, 2)
        XCTAssertEqual(exs.first(where: { $0.name == "Bench Press" })?.sets.filter(\.done).count, 2,
                       "Existing Bench keeps its logged sets")
        let added = exs.first(where: { $0.name == "Cable Fly" })
        XCTAssertNotNil(added, "New exercise is added")
        XCTAssertEqual(added?.sets.count, 3)
        XCTAssertTrue(added?.sets.allSatisfy { !$0.done } ?? false, "New exercise starts empty")
    }

    // MARK: - Only the rows the diff changed (user model 2.26)

    /// LogScreen.swapExercise renames the session row and leaves the plan
    /// alone. A coach Apply that changes another row keeps the swap.
    func testUnrelatedApplyKeepsLogScreenSwap() {
        let store = SessionStore(defaults: defaults())
        var swapped = loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 0)
        swapped.name = "Floor Press"
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [swapped, loggedExercise("gex-ex-1", "Overhead Press", target: 4, doneCount: 0)],
            feel: nil, note: nil
        ))

        let before = workout([
            gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180),
            gex("ex-1", 12, "Overhead Press", sets: 4, reps: "8", rest: 120),
        ])
        var after = before
        after.exercises[1].sets = 3
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        XCTAssertTrue(store.applyWorkoutDiffToActiveSession(diff, forDay: Date()))
        let exs = store.active!.exercises
        XCTAssertEqual(exs.map(\.name), ["Floor Press", "Overhead Press"], "The Log screen swap stays")
        XCTAssertEqual(exs[1].targetSets, 3, "The changed row takes the edit")
    }

    /// A row the user added in the Log screen is not in the plan. An Apply
    /// that does not touch it keeps it, logged sets or not.
    func testUnrelatedApplyKeepsRowThePlanLacks() {
        let store = SessionStore(defaults: defaults())
        store.saveActive(ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [
                loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 0),
                loggedExercise("ad-hoc-1234", "Cable Fly", target: 3, doneCount: 0),
            ],
            feel: nil, note: nil
        ))

        let before = workout([gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180)])
        var after = before
        after.exercises[0].sets = 4
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        let exs = store.active!.exercises
        XCTAssertEqual(exs.map(\.name), ["Bench Press", "Cable Fly"])
        XCTAssertEqual(exs[0].targetSets, 4)
    }

    // MARK: - A card for another day (user model 2.26)

    /// A card proposed for tomorrow edits tomorrow's plan only. The live
    /// session is today's and stays as it is.
    func testCardForAnotherDayLeavesLiveSessionAlone() {
        let store = SessionStore(defaults: defaults())
        let live = ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 2)],
            feel: nil, note: nil
        )
        store.saveActive(live)

        let before = workout([gex("ex-0", 11, "Squat", sets: 5, reps: "5", rest: 180)], title: "Legs")
        var after = before
        after.exercises[0].sets = 3
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!

        XCTAssertFalse(store.applyWorkoutDiffToActiveSession(diff, forDay: tomorrow))
        XCTAssertEqual(store.active, live)
    }

    /// A workout logged after the fact belongs to the day it happened.
    func testLoggedForSessionTakesCardsForItsOwnDay() {
        let store = SessionStore(defaults: defaults())
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        var live = ActiveSession(
            templateId: "gen-test", name: "Push Day", category: "Generated", startTime: Date(),
            exercises: [loggedExercise("gex-ex-0", "Bench Press", target: 5, doneCount: 0)],
            feel: nil, note: nil
        )
        live.loggedFor = LoggedFor(start: yesterday, minutes: 45)
        store.saveActive(live)

        let before = workout([gex("ex-0", 11, "Bench Press", sets: 5, reps: "5", rest: 180)])
        var after = before
        after.exercises[0].sets = 3
        let diff = WorkoutDiff(before: before, after: after, changes: [], reasoning: nil)

        XCTAssertFalse(store.applyWorkoutDiffToActiveSession(diff, forDay: Date()))
        XCTAssertTrue(store.applyWorkoutDiffToActiveSession(diff, forDay: yesterday))
        XCTAssertEqual(store.active?.exercises[0].targetSets, 3)
    }

    // MARK: - A card on a row swapped in the Log screen (workout generator 4.29)

    /// Bench Press swapped to a bodyweight Push-up in the Log screen with two
    /// sets logged, after `edit` is applied to the Bench Press slot in the plan.
    private func swappedRow(after edit: (inout GeneratedExercise) -> Void) -> LoggedExercise {
        let store = SessionStore(defaults: defaults())
        var row = loggedExercise("ex-0", "Push-up", target: 5, doneCount: 2)
        row.type = "Bodyweight"
        row.unit = LoggedExercise.bodyweightUnit
        row.targetReps = 10
        row.repBand = 8...12
        row.prevSets = [LoggedSet(num: 1, weight: "", reps: "14", rpe: "", done: true)]
        row.lastNote = "hands on the low bar"
        store.saveActive(ActiveSession(templateId: "gen-test", name: "Push Day", category: "Generated",
                                       startTime: Date(), exercises: [row], feel: nil, note: nil))
        var slot = gex("ex-0", 11, "Bench Press", sets: 5, reps: "8-12", rest: 180)
        slot.repBand = 8...12
        let before = workout([slot])
        var after = before
        edit(&after.exercises[0])
        store.applyWorkoutDiffToActiveSession(
            WorkoutDiff(before: before, after: after, changes: [], reasoning: nil), forDay: Date())
        return store.active!.exercises[0]
    }

    func testCardThatKeepsTheExerciseLeavesALogScreenSwapAlone() {
        let row = swappedRow { $0.sets = 3; $0.restSeconds = 90 }
        XCTAssertEqual(row.name, "Push-up")
        XCTAssertEqual(row.type, "Bodyweight")
        XCTAssertEqual(row.unit, LoggedExercise.bodyweightUnit)
        XCTAssertEqual(row.prevSets.first?.reps, "14")
        XCTAssertEqual(row.lastNote, "hands on the low bar")
        XCTAssertEqual(row.sets.filter(\.done).count, 2)
        XCTAssertEqual(row.targetSets, 3, "The card's sets still land")
        XCTAssertEqual(row.rest, 90, "The card's rest still lands")
        XCTAssertEqual(row.targetReps, 10, "The band did not change, so the asked reps stay")
    }

    func testRepsOnlyCardReachesASwappedRow() {
        let row = swappedRow { $0.reps = "5"; $0.repBand = nil }
        XCTAssertEqual(row.name, "Push-up")
        XCTAssertEqual(row.targetReps, 5)
        XCTAssertNil(row.repBand)
    }

    func testCardThatSwapsTheExerciseRenamesASwappedRow() {
        let row = swappedRow { $0.name = "Overhead Press" }
        XCTAssertEqual(row.name, "Overhead Press")
        XCTAssertEqual(row.unit, "lbs")
        XCTAssertTrue(row.prevSets.isEmpty, "Push-up history does not follow the new exercise")
        XCTAssertNil(row.lastNote)
        XCTAssertEqual(row.sets.filter(\.done).count, 2, "Logged sets survive")
    }

    // MARK: - Rep band

    /// A live Bench Press row on 8 to 12 that asks for 10 today, after `edit`
    /// is applied to its slot in the plan.
    private func bandRows(after edit: (inout GeneratedWorkout) -> Void) -> [LoggedExercise] {
        let store = SessionStore(defaults: defaults())
        var row = loggedExercise("gex-ex-0", "Bench Press", target: 3, doneCount: 0)
        row.targetReps = 10
        row.repBand = 8...12
        store.saveActive(ActiveSession(templateId: "gen-test", name: "Push Day", category: "Generated",
                                       startTime: Date(), exercises: [row], feel: nil, note: nil))
        var slot = gex("ex-0", 11, "Bench Press", sets: 3, reps: "8-12", rest: 120)
        slot.repBand = 8...12
        let before = workout([slot])
        var after = before
        edit(&after)
        store.applyWorkoutDiffToActiveSession(
            WorkoutDiff(before: before, after: after, changes: [], reasoning: nil), forDay: Date())
        return store.active!.exercises
    }

    func testSetsOnlyEditKeepsTheBandAndAskedReps() {
        let row = bandRows { $0.exercises[0].sets = 4 }[0]
        XCTAssertEqual(row.targetSets, 4)
        XCTAssertEqual(row.targetReps, 10)
        XCTAssertEqual(row.repBand, 8...12)
    }

    func testRepsEditClearsTheBand() {
        let row = bandRows { $0.exercises[0].reps = "5"; $0.exercises[0].repBand = nil }[0]
        XCTAssertEqual(row.targetReps, 5)
        XCTAssertNil(row.repBand)
        // The same text as a fixed prescription still turns the band off.
        let sameText = bandRows { $0.exercises[0].repBand = nil }[0]
        XCTAssertEqual(sameText.targetReps, 8)
        XCTAssertNil(sameText.repBand)
    }

    func testSwapOnABandRowAsksTheBottomOfTheBand() {
        let row = bandRows { $0.exercises[0].name = "Floor Press" }[0]
        XCTAssertEqual(row.name, "Floor Press")
        XCTAssertEqual(row.targetReps, 8)
        XCTAssertEqual(row.repBand, 8...12)
    }

    func testAddedRowCarriesTheBand() {
        let rows = bandRows {
            var added = gex("ex-1", 12, "Overhead Press", sets: 3, reps: "8-12", rest: 90)
            added.repBand = 8...12
            $0.exercises.append(added)
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[1].repBand, 8...12)
        XCTAssertEqual(rows[1].targetReps, 8)
    }

    // MARK: - Hold label and last note follow the exercise (workout generator 4.31)

    /// A store whose history holds one "elbows in" note for Push-Up.
    private func storeWithPushUpNote() -> SessionStore {
        let store = SessionStore(defaults: defaults(), userDB: UserDatabase(path: ":memory:"))
        var past = loggedExercise("old", "Push-Up", target: 1, doneCount: 1)
        past.note = "elbows in"
        let start = Date().addingTimeInterval(-3 * 86_400)
        store.saveAll([SavedSession(templateId: "old", name: "Push", category: "lift", startTime: start,
                                    exercises: [past], feel: nil, note: nil,
                                    endTime: start.addingTimeInterval(3000), duration: 3000)])
        return store
    }

    private func hangRow() -> LoggedExercise {
        var row = loggedExercise("ex-0", "Fat-Grip Dead Hang", target: 5, doneCount: 2)
        row.repsLabel = "8s hold"
        row.lastNote = "seat 4"
        row.note = "left hand sore"
        return row
    }

    private func catalogExercise(_ name: String) throws -> Exercise {
        try XCTUnwrap(CoachDatabase.shared.listExercises(search: name)
            .first { $0.name.caseInsensitiveCompare(name) == .orderedSame }, name)
    }

    /// The live row after a coach card, built the way the app builds it,
    /// changes a Fat-Grip Dead Hang slot written as "8s hold".
    private func hangSlot(row: LoggedExercise, store: SessionStore, card changes: WorkoutChange...) -> LoggedExercise {
        store.saveActive(ActiveSession(templateId: "gen-test", name: "Hang Day", category: "Generated",
                                       startTime: Date(), exercises: [row], feel: nil, note: nil))
        let planned = workout([gex("ex-0", 11, "Fat-Grip Dead Hang", sets: 5, reps: "8s hold", rest: 180)])
        let diff = WorkoutDiffBuilder.diff(
            for: CoachWorkoutProposal(dateString: "2026-12-24", changes: changes, reasoning: nil), workout: planned)
        XCTAssertFalse(diff.isNoop)
        store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
        return store.active!.exercises[0]
    }

    private let swapToPushUp = WorkoutChange(op: "swap", fromName: "Fat-Grip Dead Hang", toName: "Push-Up")

    private func adjust(_ name: String = "Fat-Grip Dead Hang", sets: Int? = nil, reps: String? = nil) -> WorkoutChange {
        WorkoutChange(op: "adjust", exerciseName: name, sets: sets, reps: reps)
    }

    func testLogSwapDropsTheHoldLabelAndShowsTheNewExercisesNote() throws {
        let row = storeWithPushUpNote().swappedRow(hangRow(), to: try catalogExercise("Push-Up"))
        XCTAssertEqual(row.name, "Push-Up")
        XCTAssertNil(row.repsLabel)
        XCTAssertEqual(row.lastNote, "elbows in")
        XCTAssertEqual(row.note, "left hand sore", "this session's own note stays")
        XCTAssertEqual(row.sets.filter(\.done).count, 2)
    }

    func testLogSwapToAnExerciseWithNoNoteShowsNone() throws {
        let store = SessionStore(defaults: defaults(), userDB: UserDatabase(path: ":memory:"))
        XCTAssertNil(store.swappedRow(hangRow(), to: try catalogExercise("Push-Up")).lastNote)
    }

    func testLogSwapToTheSameExerciseKeepsTheHold() throws {
        let store = SessionStore(defaults: defaults(), userDB: UserDatabase(path: ":memory:"))
        let row = store.swappedRow(hangRow(), to: try catalogExercise("Fat-Grip Dead Hang"))
        XCTAssertEqual(row.repsLabel, "8s hold")
    }

    func testCardSwapDropsTheHoldLabelAndShowsTheNewExercisesNote() {
        let row = hangSlot(row: hangRow(), store: storeWithPushUpNote(), card: swapToPushUp)
        XCTAssertEqual(row.name, "Push-Up")
        XCTAssertNil(row.repsLabel)
        XCTAssertEqual(row.lastNote, "elbows in")
        XCTAssertEqual(row.sets.filter(\.done).count, 2)
    }

    func testCardSwapThatAlsoWritesAHoldShowsTheNewHold() {
        let row = hangSlot(row: hangRow(), store: storeWithPushUpNote(),
                           card: swapToPushUp, adjust("Push-Up", reps: "20s hold"))
        XCTAssertEqual(row.repsLabel, "20s hold")
    }

    func testCardThatChangesRepsUpdatesTheLabel() {
        let store = storeWithPushUpNote()
        XCTAssertNil(hangSlot(row: hangRow(), store: store, card: adjust(reps: "5")).repsLabel)
        let longer = hangSlot(row: hangRow(), store: store, card: adjust(reps: "12s hold"))
        XCTAssertEqual(longer.repsLabel, "12s hold")
        XCTAssertEqual(longer.targetReps, 12)
        XCTAssertEqual(longer.lastNote, "seat 4", "the exercise did not change")
    }

    func testCardThatChangesOnlySetsKeepsTheHold() {
        let row = hangSlot(row: hangRow(), store: storeWithPushUpNote(), card: adjust(sets: 3))
        XCTAssertEqual(row.repsLabel, "8s hold")
    }

    /// The plan still says "8s hold"; the lifter swapped the hang to Push-Up.
    func testNoCardBringsTheHoldBackAfterALogSwap() throws {
        let store = storeWithPushUpNote()
        let swapped = store.swappedRow(hangRow(), to: try catalogExercise("Push-Up"))
        for card in [adjust(sets: 3), adjust(reps: "12s hold"), swapToPushUp] {
            let row = hangSlot(row: swapped, store: store, card: card)
            XCTAssertEqual(row.name, "Push-Up", "\(card)")
            XCTAssertNil(row.repsLabel, "\(card)")
            XCTAssertEqual(row.lastNote, "elbows in", "\(card)")
        }
    }

    private let swapToPlank = WorkoutChange(op: "swap", fromName: "Fat-Grip Dead Hang", toName: "Front Plank")

    /// Both exercises are holds, so the plan keeps "8s hold" and so does the row (4.40).
    func testCardSwapBetweenTwoHoldsKeepsTheLabel() throws {
        let store = storeWithPushUpNote()
        let row = hangSlot(row: hangRow(), store: store, card: swapToPlank)
        XCTAssertEqual(row.name, "Front Plank")
        XCTAssertEqual(row.repsLabel, "8s hold")
        XCTAssertEqual(row.targetReps, 8)
        XCTAssertNil(row.lastNote, "the hang's note does not follow")
        XCTAssertEqual(row.sets.filter(\.done).count, 2)
        // The lifter already made the same swap in Log; the card now asks for the hold.
        let swapped = store.swappedRow(hangRow(), to: try catalogExercise("Front Plank"))
        XCTAssertNil(swapped.repsLabel)
        XCTAssertEqual(hangSlot(row: swapped, store: store, card: swapToPlank).repsLabel, "8s hold")
    }

    /// The row a card swap leaves in a live session, the row it adds to a
    /// session without the slot, and the row of a session started later.
    private func rowsAfterSwap(_ from: String, reps: String, to: String) throws -> [LoggedExercise] {
        let planned = workout([gex("ex-0", 11, from, sets: 3, reps: reps, rest: 90)])
        let diff = WorkoutDiffBuilder.diff(
            for: CoachWorkoutProposal(dateString: "2026-12-24", changes: [
                WorkoutChange(op: "swap", fromName: from, toName: to)], reasoning: nil),
            workout: planned)
        let store = storeWithPushUpNote()
        var row = loggedExercise("ex-0", from, target: 3, doneCount: 1)
        row.repsLabel = reps
        func applied(to rows: [LoggedExercise]) throws -> LoggedExercise {
            store.saveActive(ActiveSession(templateId: "gen-test", name: "Carry Day", category: "Generated",
                                           startTime: Date(), exercises: rows, feel: nil, note: nil))
            store.applyWorkoutDiffToActiveSession(diff, forDay: Date())
            return try XCTUnwrap(store.active?.exercises.first)
        }
        let rows = [
            try applied(to: [row]),
            try applied(to: []),
            try XCTUnwrap(store.createSession(from: diff.after.toWorkoutTemplate(id: "gen-test")).exercises.first),
        ]
        for r in rows { XCTAssertEqual(r.name, to) }
        return rows
    }

    /// Push-Up is not done for distance, so no row shows the carry's text (4.41).
    func testCardSwapOnACarryShowsNoDistance() throws {
        let rows = try rowsAfterSwap("Farmer's Carry", reps: "40-60 ft", to: "Push-Up")
        XCTAssertEqual(rows.map(\.repsLabel), [nil, nil, nil])
        XCTAssertEqual(rows.map(\.targetReps), [8, 8, 8])
    }

    func testCardSwapShowsThePlansTextOnEveryRow() throws {
        let carries = try rowsAfterSwap("Farmer's Carry", reps: "40-60 ft", to: "Yoke Walk")
        XCTAssertEqual(carries.map(\.repsLabel), ["40-60 ft", "40-60 ft", "40-60 ft"])
        let sides = try rowsAfterSwap("Single-Leg Glute Bridge", reps: "8 per side", to: "Loaded Step-Up")
        XCTAssertEqual(sides.map(\.repsLabel), ["8 per side", "8 per side", "8 per side"])
        XCTAssertEqual(sides.map(\.targetReps), [8, 8, 8])
    }

    /// A session started later from the plan the card edited (4.36).
    func testSessionStartedAfterACardSwapCarriesNoOldHold() throws {
        let store = storeWithPushUpNote()
        func started(_ changes: WorkoutChange...) throws -> LoggedExercise {
            let planned = workout([gex("ex-0", 11, "Fat-Grip Dead Hang", sets: 5, reps: "8s hold", rest: 180)])
            let diff = WorkoutDiffBuilder.diff(
                for: CoachWorkoutProposal(dateString: "2026-12-24", changes: changes, reasoning: nil), workout: planned)
            return try XCTUnwrap(store.createSession(from: diff.after.toWorkoutTemplate(id: "gen-test")).exercises.first)
        }
        let pushUp = try started(swapToPushUp)
        XCTAssertEqual(pushUp.name, "Push-Up")
        XCTAssertNil(pushUp.repsLabel)
        XCTAssertEqual(pushUp.targetReps, 8)
        let plank = try started(WorkoutChange(op: "swap", fromName: "Fat-Grip Dead Hang", toName: "Front Plank"))
        XCTAssertEqual(plank.repsLabel, "8s hold")
    }

    // MARK: - Added rows (workout generator 4.35)

    func testPickedRowShowsTheExercisesLastNote() throws {
        let row = storeWithPushUpNote().pickedRow(try catalogExercise("Push-Up"))
        XCTAssertEqual(row.name, "Push-Up")
        XCTAssertEqual(row.lastNote, "elbows in")
        XCTAssertNil(row.note)
        XCTAssertEqual(row.prevSets.count, 1)
        XCTAssertEqual(row.sets.count, 3)
        XCTAssertEqual(row.targetReps, 8)
    }

    func testPickedRowWithNoNoteShowsNone() throws {
        let store = SessionStore(defaults: defaults(), userDB: UserDatabase(path: ":memory:"))
        XCTAssertNil(store.pickedRow(try catalogExercise("Push-Up")).lastNote)
    }

    /// The live session was started from something else, so it holds no row for
    /// the slot the card edits and the card adds one.
    private func addedRow(card changes: WorkoutChange...) throws -> LoggedExercise {
        let store = storeWithPushUpNote()
        store.saveActive(ActiveSession(templateId: "freestyle", name: "Freestyle", category: "lift",
                                       startTime: Date(), exercises: [loggedExercise("mine", "Cable Fly", target: 3, doneCount: 1)],
                                       feel: nil, note: nil))
        let planned = workout([gex("ex-0", 11, "Fat-Grip Dead Hang", sets: 5, reps: "8s hold", rest: 180)])
        let diff = WorkoutDiffBuilder.diff(
            for: CoachWorkoutProposal(dateString: "2026-12-24", changes: changes, reasoning: nil), workout: planned)
        XCTAssertTrue(store.applyWorkoutDiffToActiveSession(diff, forDay: Date()))
        return try XCTUnwrap(store.active?.exercises.first { $0.id == "gex-ex-0" })
    }

    func testAddedHoldKeepsItsLabel() throws {
        let row = try addedRow(card: adjust(sets: 3))
        XCTAssertEqual(row.name, "Fat-Grip Dead Hang")
        XCTAssertEqual(row.repsLabel, "8s hold")
        XCTAssertNil(row.lastNote)
        XCTAssertEqual(try addedRow(card: adjust(reps: "12s hold")).repsLabel, "12s hold")
        XCTAssertNil(try addedRow(card: adjust(reps: "5")).repsLabel)
    }

    /// Push-Up is not a hold, so the added row must not show the hang's text.
    func testAddedRowAfterASwapShowsTheNoteAndNoOldHold() throws {
        let row = try addedRow(card: swapToPushUp)
        XCTAssertEqual(row.name, "Push-Up")
        XCTAssertNil(row.repsLabel)
        XCTAssertEqual(row.lastNote, "elbows in")
        XCTAssertEqual(try addedRow(card: swapToPushUp, adjust("Push-Up", reps: "20s hold")).repsLabel, "20s hold")
    }

    func testAddedRowAfterASwapBetweenTwoHoldsKeepsTheLabel() throws {
        let row = try addedRow(card: swapToPlank)
        XCTAssertEqual(row.name, "Front Plank")
        XCTAssertEqual(row.repsLabel, "8s hold")
    }

    func testAddedSlotKeepsItsHoldLabel() {
        let rows = bandRows {
            $0.exercises.append(gex("ex-1", 12, "Fat-Grip Dead Hang", sets: 3, reps: "8s hold", rest: 90))
        }
        XCTAssertEqual(rows.last?.repsLabel, "8s hold")
    }
}
