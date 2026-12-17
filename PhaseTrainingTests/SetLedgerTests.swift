import XCTest
@testable import PhaseTraining

final class SetLedgerTests: XCTestCase {

    // MARK: - Credit

    func test_bench_givesTricepsHalfCredit() throws {
        let bench = try XCTUnwrap(SetLedger.movement(name: "Barbell Bench Press"))
        let ledger = SetLedger.planned(plan([lift([row(1, sets: 4)])]), movement: { _ in bench })
        XCTAssertEqual(ledger.sets(.chest), 4)
        XCTAssertEqual(ledger.sets(.triceps), 2)
        XCTAssertEqual(ledger.sets(.push), 4)
        XCTAssertEqual(ledger.sets(.pull), 0)
    }

    func test_overheadPress_countsShouldersOnce() {
        let press = SetLedger.Movement(
            muscles: [("shoulders", "primary"), ("delt-anterior", "primary"),
                      ("delt-lateral", "secondary"), ("triceps", "secondary"), ("core", "stabilizer")],
            patterns: ["vertical-push"])
        let ledger = SetLedger.planned(plan([lift([row(1, sets: 3)])]), movement: { _ in press })
        XCTAssertEqual(ledger.sets(.shoulders), 3)
        XCTAssertEqual(ledger.sets(.triceps), 1.5)
        XCTAssertEqual(ledger.sets(.core), 0)
    }

    func test_highestRoleWins_whateverTheTagOrder() {
        let m = SetLedger.Movement(muscles: [("delt-lateral", "secondary"), ("shoulders", "primary")])
        let ledger = SetLedger.planned(plan([lift([row(1, sets: 2)])]), movement: { _ in m })
        XCTAssertEqual(ledger.sets(.shoulders), 2)
    }

    func test_movementInTwoGroups_countsInBoth() {
        let thruster = SetLedger.Movement(muscles: [("quadriceps", "primary")], patterns: ["squat", "vertical-push"])
        let ledger = SetLedger.planned(plan([lift([row(1, sets: 3)])]), movement: { _ in thruster })
        XCTAssertEqual(ledger.sets(.knee), 3)
        XCTAssertEqual(ledger.sets(.push), 3)
    }

    func test_onlyStrengthAndPowerCount() {
        for (modality, expected) in [("strength", 2.0), ("power", 2), ("endurance", 0), ("sport_drill", 0),
                                     ("mobility", 0), ("plyometric", 0)] {
            let m = SetLedger.Movement(muscles: [("quadriceps", "primary")], patterns: ["squat"], modality: modality)
            let ledger = SetLedger.planned(plan([lift([row(1, sets: 2)])]), movement: { _ in m })
            XCTAssertEqual(ledger.sets(.quads), expected, modality)
            XCTAssertEqual(ledger.sets(.knee), Int(expected), modality)
        }
    }

    // MARK: - Planned weeks

    func test_plannedRowUnderRPE7_doesNotCount() {
        for (rpe, counts) in [("6", false), ("5-6", false), ("RPE 6", false), ("6.5", false),
                              ("6-7", true), ("7", true), ("8-9", true), ("", true)] {
            XCTAssertEqual(SetLedger.isHard(plannedRPE: rpe), counts, rpe)
        }
        XCTAssertTrue(SetLedger.isHard(plannedRPE: nil))
        let ledger = SetLedger.planned(plan([lift([row(1, sets: 3, rpe: "6"), row(1, sets: 2, rpe: "8")])]),
                                       movement: { _ in self.squat })
        XCTAssertEqual(ledger.sets(.quads), 2)
    }

    func test_plan_addsLiftDaysAndSkipsOthers() {
        var sport = lift([row(1, sets: 5)])
        sport.kind = .sport
        let ledger = SetLedger.planned(plan([lift([row(1, sets: 3)]), sport, lift([row(1, sets: 4)])]),
                                       movement: { _ in self.squat })
        XCTAssertEqual(ledger.sets(.quads), 7)
        XCTAssertEqual(ledger.sets(.knee), 7)
    }

    func test_warmUpRamp_isNotCounted() {
        var r = row(1, sets: 3)
        r.warmUpSets = WarmUpSet.standardRamp
        XCTAssertEqual(SetLedger.planned(plan([lift([r])]), movement: { _ in self.squat }).sets(.quads), 3)
    }

    func test_pinnedRoutineDay_readsTheRoutinesRows() {
        let day = DayPlan(date: Date(timeIntervalSince1970: 0), kind: .lift, title: "Pinned", routineId: 42)
        let ledger = SetLedger.planned(plan([day]), movement: { _ in self.squat }, routineRows: { id in
            id == 42 ? [RoutineExercise(id: 1, exerciseId: 1, name: "Squat", position: 1, sets: 5),
                        RoutineExercise(id: 2, exerciseId: 1, name: "Squat", position: 2, sets: 3, rpe: "6")] : []
        })
        XCTAssertEqual(ledger.sets(.quads), 5)
    }

    // MARK: - Logged sessions

    func test_logged_excludesWarmUpsUndoneAndEasySets() {
        let sets = [
            set(type: .warmup), set(done: false),
            set(rpe: "6"), set(rir: "4"),
            set(), set(rpe: "7"), set(rir: "3"), set(type: .drop), set(type: .failure),
        ]
        let counted = sets.filter { SetLedger.isHard($0) }.count
        let expected = 3 + [SetType.drop, .failure].filter(\.isWorkingSet).count
        XCTAssertEqual(counted, expected)
        let ledger = SetLedger.logged([session(sets)], movement: { _ in self.squat })
        XCTAssertEqual(ledger.sets(.quads), Double(expected))
        XCTAssertEqual(ledger.sets(.glutes), Double(expected) / 2)
    }

    func test_logged_addsSessions_andSkipsUnknownNames() {
        let ledger = SetLedger.logged([session([set(), set()]), session([set()]), session([set()], name: "Nope")],
                                      movement: { $0 == "Squat" ? self.squat : nil })
        XCTAssertEqual(ledger.sets(.quads), 3)
    }

    /// The same work reads the same planned and logged, through the catalog.
    func test_catalog_plannedAndLoggedAgree() throws {
        let squat = try XCTUnwrap(CoachDatabase.shared.listExercises(search: "Barbell Back Squat")
            .first { $0.name == "Barbell Back Squat" })
        let planned = SetLedger.planned(plan([lift([row(squat.id, sets: 3)])]))
        let logged = SetLedger.logged([session([set(), set(), set()], name: squat.name)])
        XCTAssertEqual(planned, logged)
        XCTAssertEqual(planned.sets(.quads), 3)
        XCTAssertEqual(planned.sets(.glutes), 3)
        XCTAssertEqual(planned.sets(.hamstrings), 1.5)
        XCTAssertEqual(planned.sets(.knee), 3)
    }

    // MARK: - Fixtures

    private let squat = SetLedger.Movement(muscles: [("quadriceps", "primary"), ("glutes", "secondary")],
                                           patterns: ["squat"])

    private func row(_ id: Int, sets: Int, rpe: String? = nil) -> GeneratedExercise {
        GeneratedExercise(id: "r\(id)", exerciseId: id, name: "Row", isCompound: true,
                          sets: sets, reps: "5", restSeconds: 120, rpe: rpe)
    }

    private func lift(_ rows: [GeneratedExercise]) -> DayPlan {
        DayPlan(date: Date(timeIntervalSince1970: 0), kind: .lift, title: "Lift",
                generatedWorkout: GeneratedWorkout(title: "Lift", summary: "", exercises: rows,
                                                   estimatedMinutes: 45, provenance: ""))
    }

    private func plan(_ days: [DayPlan]) -> WeekPlan {
        WeekPlan(days: days, generatedAt: Date(timeIntervalSince1970: 0), inputsHash: "")
    }

    private func set(rpe: String = "", rir: String = "", type: SetType = .normal, done: Bool = true) -> LoggedSet {
        LoggedSet(num: 1, weight: "135", reps: "5", rpe: rpe, done: done, setType: type, rir: rir)
    }

    private func session(_ sets: [LoggedSet], name: String = "Squat") -> SavedSession {
        let start = Date(timeIntervalSince1970: 0)
        let exercise = LoggedExercise(id: name, name: name, type: nil, unit: "lbs", targetSets: sets.count,
                                      targetReps: 5, rest: 90, sets: sets, prevSets: [])
        return SavedSession(templateId: "t", name: "Workout", category: "", startTime: start,
                            exercises: [exercise], feel: nil, note: nil,
                            endTime: start.addingTimeInterval(3600), duration: 3600)
    }
}
