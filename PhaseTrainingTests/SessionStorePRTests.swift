import XCTest
@testable import PhaseTraining

final class SessionStorePRTests: XCTestCase {

    private func freshStore(_ suite: String = #function) -> SessionStore {
        let defaults = UserDefaults(suiteName: "SessionStorePRTests.\(suite)")!
        defaults.removePersistentDomain(forName: "SessionStorePRTests.\(suite)")
        return SessionStore(defaults: defaults)
    }

    /// Helper: build a saved session with a single exercise + a list of
    /// (weight, reps) tuples for the sets. All sets marked done.
    private func savedSession(
        templateId: String = "t",
        exerciseName: String,
        sets: [(weight: String, reps: String)],
        unit: String = "lbs",
        endTime: Date = Date()
    ) -> SavedSession {
        let logged = LoggedExercise(
            id: exerciseName,
            name: exerciseName,
            type: nil,
            unit: unit,
            targetSets: sets.count,
            targetReps: 5,
            rest: 90,
            sets: sets.enumerated().map { i, s in
                LoggedSet(num: i + 1, weight: s.weight, reps: s.reps, rpe: "", done: true)
            },
            prevSets: []
        )
        return SavedSession(
            templateId: templateId, name: exerciseName, category: "",
            startTime: endTime.addingTimeInterval(-3600),
            exercises: [logged],
            feel: nil, note: nil,
            endTime: endTime, duration: 3600
        )
    }

    /// Build a LoggedExercise inline for the "in-progress" PR query.
    private func loggedExercise(
        name: String,
        sets: [(weight: String, reps: String, done: Bool)]
    ) -> LoggedExercise {
        LoggedExercise(
            id: name, name: name, type: nil, unit: "lbs",
            targetSets: sets.count, targetReps: 5, rest: 90,
            sets: sets.enumerated().map { i, s in
                LoggedSet(num: i + 1, weight: s.weight, reps: s.reps, rpe: "", done: s.done)
            },
            prevSets: []
        )
    }

    // MARK: - Empty-history case

    func test_firstEverWorkout_isAllPRs() {
        let store = freshStore()
        let ex = loggedExercise(name: "Bench Press", sets: [
            (weight: "135", reps: "5", done: true),
            (weight: "135", reps: "5", done: true),
        ])
        let prs = store.personalRecords(in: [ex])
        XCTAssertEqual(prs.count, 1, "Two same-weight sets dedup to one (exercise, reps) PR")
        XCTAssertEqual(prs.first?.weight, 135)
        XCTAssertNil(prs.first?.previousBest, "First ever rep×weight has no prior best")
    }

    // MARK: - Beats prior

    func test_beatsPriorWeightAtSameReps_emitsPR() {
        let store = freshStore()
        // Prior session: bench 135 × 5.
        store.saveAll([savedSession(exerciseName: "Bench Press",
                                    sets: [("135", "5")],
                                    endTime: Date().addingTimeInterval(-86400))])

        let ex = loggedExercise(name: "Bench Press",
                                sets: [(weight: "140", reps: "5", done: true)])
        let prs = store.personalRecords(in: [ex])
        XCTAssertEqual(prs.count, 1)
        XCTAssertEqual(prs.first?.weight, 140)
        XCTAssertEqual(prs.first?.previousBest, 135)
    }

    // MARK: - Same or less

    func test_sameWeightAsPrior_isNotPR() {
        let store = freshStore()
        store.saveAll([savedSession(exerciseName: "Bench Press",
                                    sets: [("135", "5")],
                                    endTime: Date().addingTimeInterval(-86400))])

        let ex = loggedExercise(name: "Bench Press",
                                sets: [(weight: "135", reps: "5", done: true)])
        XCTAssertTrue(store.personalRecords(in: [ex]).isEmpty)
    }

    // MARK: - Cross-template (the upgrade over old impl)

    func test_priorWasUnderDifferentTemplate_stillCounts() {
        let store = freshStore()
        // Old plan: bench under "push-A" template.
        store.saveAll([savedSession(templateId: "push-A",
                                    exerciseName: "Bench Press",
                                    sets: [("135", "5")],
                                    endTime: Date().addingTimeInterval(-86400))])

        // New plan regenerated → different templateId → same exercise hits a PR.
        let ex = loggedExercise(name: "Bench Press",
                                sets: [(weight: "140", reps: "5", done: true)])
        let prs = store.personalRecords(in: [ex])
        XCTAssertEqual(prs.count, 1)
        XCTAssertEqual(prs.first?.previousBest, 135,
                       "PR detection should look across templates by exercise name")
    }

    // MARK: - Per-rep specificity

    func test_PR_isPerRepCount_independent() {
        let store = freshStore()
        store.saveAll([savedSession(exerciseName: "Squat",
                                    sets: [("225", "5"), ("185", "10")],
                                    endTime: Date().addingTimeInterval(-86400))])

        // Today: 230×5 (PR), 185×10 (tie, not PR).
        let ex = loggedExercise(name: "Squat", sets: [
            (weight: "230", reps: "5", done: true),
            (weight: "185", reps: "10", done: true),
        ])
        let prs = store.personalRecords(in: [ex])
        XCTAssertEqual(prs.count, 1)
        XCTAssertEqual(prs.first?.reps, 5)
    }

    // MARK: - Unfinished sets don't qualify

    func test_undoneSets_areIgnored() {
        let store = freshStore()
        let ex = loggedExercise(name: "Bench Press", sets: [
            (weight: "200", reps: "5", done: false),   // not done — ignored
        ])
        XCTAssertTrue(store.personalRecords(in: [ex]).isEmpty)
    }

    // MARK: - Historical walk (allPersonalRecords)

    func test_allPersonalRecords_emitsEventsNewestFirstWithProgressingPriorBest() {
        let store = freshStore()
        let now = Date()
        // 3 sessions, oldest → newest: 135, 145, 155 all at 5 reps.
        store.saveAll([
            savedSession(exerciseName: "Bench Press", sets: [("155", "5")],
                         endTime: now.addingTimeInterval(-1 * 86400)),
            savedSession(exerciseName: "Bench Press", sets: [("145", "5")],
                         endTime: now.addingTimeInterval(-3 * 86400)),
            savedSession(exerciseName: "Bench Press", sets: [("135", "5")],
                         endTime: now.addingTimeInterval(-5 * 86400)),
        ])

        let events = store.allPersonalRecords()
        XCTAssertEqual(events.count, 3, "Each progressing session sets a new PR")
        // Newest first
        XCTAssertEqual(events[0].weight, 155)
        XCTAssertEqual(events[0].previousBest, 145)
        XCTAssertEqual(events[1].weight, 145)
        XCTAssertEqual(events[1].previousBest, 135)
        XCTAssertEqual(events[2].weight, 135)
        XCTAssertNil(events[2].previousBest, "First-ever 5-rep bench has no prior best")
    }

    func test_allPersonalRecords_dedupsPerExercisePerRepsWithinSession() {
        let store = freshStore()
        // Two sets at same (exercise, reps, weight) in one session → one PR.
        store.saveAll([
            savedSession(exerciseName: "Squat",
                         sets: [("225", "5"), ("225", "5")])
        ])
        XCTAssertEqual(store.allPersonalRecords().count, 1)
    }

    func test_allPersonalRecords_isEmptyWhenNoCompletedWeightedSets() {
        let store = freshStore()
        XCTAssertTrue(store.allPersonalRecords().isEmpty)
    }

    // MARK: - Warmup-set exclusion (correctness invariant)

    /// A warmup set heavier than any working set must NEVER fire a PR.
    /// This is the load-bearing invariant for the warmup column.
    func test_warmupSet_neverCountsAsPR_inProgressFlow() {
        let store = freshStore()
        let logged = LoggedExercise(
            id: "Bench Press", name: "Bench Press", type: nil, unit: "lbs",
            targetSets: 2, targetReps: 5, rest: 90,
            sets: [
                LoggedSet(num: 1, weight: "999", reps: "5", rpe: "", done: true, setType: .warmup),
                LoggedSet(num: 2, weight: "135", reps: "5", rpe: "", done: true),
            ],
            prevSets: []
        )
        let prs = store.personalRecords(in: [logged])
        XCTAssertEqual(prs.count, 1, "Working set fires PR; warmup does not")
        XCTAssertEqual(prs.first?.weight, 135,
                       "PR weight reflects working set, not the heavier warmup")
    }

    func test_warmupSet_neverCountsAsPR_acrossHistory() {
        let store = freshStore()
        // Save a session where the warmup is heavier than the working set.
        let now = Date()
        let warmupHeavy = LoggedExercise(
            id: "Bench Press", name: "Bench Press", type: nil, unit: "lbs",
            targetSets: 2, targetReps: 5, rest: 90,
            sets: [
                LoggedSet(num: 1, weight: "315", reps: "5", rpe: "", done: true, setType: .warmup),
                LoggedSet(num: 2, weight: "135", reps: "5", rpe: "", done: true),
            ],
            prevSets: []
        )
        let session = SavedSession(
            templateId: "t", name: "Bench Press", category: "",
            startTime: now.addingTimeInterval(-3600),
            exercises: [warmupHeavy],
            feel: nil, note: nil,
            endTime: now, duration: 3600
        )
        store.saveAll([session])

        let events = store.allPersonalRecords()
        XCTAssertEqual(events.count, 1, "Only the working set should produce a PR event")
        XCTAssertEqual(events.first?.weight, 135,
                       "Historical-walk PR must come from the working set, not the warmup")
    }

    private func benchExercise(_ sets: [LoggedSet]) -> LoggedExercise {
        LoggedExercise(id: "Bench Press", name: "Bench Press", type: nil, unit: "lbs",
                       targetSets: sets.count, targetReps: 5, rest: 90, sets: sets, prevSets: [])
    }

    private func benchSession(_ sets: [LoggedSet]) -> SavedSession {
        let now = Date()
        return SavedSession(templateId: "t", name: "Bench Press", category: "",
                            startTime: now.addingTimeInterval(-3600), exercises: [benchExercise(sets)],
                            feel: nil, note: nil, endTime: now, duration: 3600)
    }

    func test_dropSet_neverCountsAsPR_inProgressFlow() {
        let store = freshStore()
        let logged = benchExercise([
            LoggedSet(num: 1, weight: "135", reps: "5", rpe: "", done: true),
            LoggedSet(num: 2, weight: "999", reps: "5", rpe: "", done: true, setType: .drop),
        ])
        let prs = store.personalRecords(in: [logged])
        XCTAssertEqual(prs.count, 1)
        XCTAssertEqual(prs.first?.weight, 135, "the heavier drop set must not set the PR")
    }

    func test_dropSet_neverCountsAsPR_acrossHistory() {
        let defaults = UserDefaults(suiteName: "SessionStorePRTests.dropAcrossHistory")!
        defaults.removePersistentDomain(forName: "SessionStorePRTests.dropAcrossHistory")
        let db = UserDatabase(path: ":memory:")
        let store = SessionStore(defaults: defaults, userDB: db)
        store.saveAll([benchSession([
            LoggedSet(num: 1, weight: "135", reps: "5", rpe: "", done: true),
            LoggedSet(num: 2, weight: "315", reps: "5", rpe: "", done: true, setType: .drop),
        ])])
        let events = store.allPersonalRecords()
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.weight, 135)
        XCTAssertEqual(db.bestWeightsByExerciseAndReps()["Bench Press"]?[5], 135)
        XCTAssertEqual(db.qualifyingSetsForPRs().map(\.weight), [135])
    }

    func test_failureSet_countsAsPR() {
        let store = freshStore()
        let logged = benchExercise([
            LoggedSet(num: 1, weight: "135", reps: "5", rpe: "", done: true),
            LoggedSet(num: 2, weight: "145", reps: "4", rpe: "", done: true, setType: .failure),
        ])
        let prs = store.personalRecords(in: [logged])
        XCTAssertEqual(prs.first { $0.reps == 4 }?.weight, 145, "the failure set is a PR at its own rep count")
    }

    // MARK: - kg rows compare in lb

    private func kgBench(_ weight: String) -> SavedSession {
        savedSession(exerciseName: "Bench Press", sets: [(weight, "5")], unit: "kg",
                     endTime: Date().addingTimeInterval(-86400))
    }

    func test_kgPrior_lighterNativeSetIsNotPR_heavierIs() {
        let store = freshStore()
        store.saveAll([kgBench("100")])
        let light = loggedExercise(name: "Bench Press", sets: [(weight: "205", reps: "5", done: true)])
        XCTAssertTrue(store.personalRecords(in: [light]).isEmpty, "100 kg is 220.5 lb")
        let heavy = loggedExercise(name: "Bench Press", sets: [(weight: "225", reps: "5", done: true)])
        let prs = store.personalRecords(in: [heavy])
        XCTAssertEqual(prs.count, 1)
        XCTAssertEqual(prs.first?.weight, 225)
        XCTAssertEqual(prs.first?.previousBest ?? 0, 220.46, accuracy: 0.01)
    }

    func test_kgPrior_comesBackExactInKg() {
        for kg in stride(from: 20, through: 200, by: 5) {
            let store = freshStore()
            store.saveAll([kgBench(String(kg))])
            let next = savedSession(exerciseName: "Bench Press", sets: [(String(kg + 5), "5")], unit: "kg")
            XCTAssertEqual(store.personalRecords(in: next.exercises).first?.previousBest, Double(kg))
            store.saveAll([next, kgBench(String(kg))])
            XCTAssertEqual(store.allPersonalRecords().first?.previousBest, Double(kg))
        }
    }

    func test_kgPrior_roundedImportEqualToNativeSetIsNotPR() {
        let store = freshStore()
        store.saveAll([kgBench("61.2")])
        let same = loggedExercise(name: "Bench Press", sets: [(weight: "135", reps: "5", done: true)])
        XCTAssertTrue(store.personalRecords(in: [same]).isEmpty, "61.2 kg is 134.9 lb")
    }

    func test_allPersonalRecords_kgThenLbs() {
        let store = freshStore()
        let now = Date()
        store.saveAll([
            savedSession(exerciseName: "Bench Press", sets: [("225", "5")],
                         endTime: now.addingTimeInterval(-86400)),
            savedSession(exerciseName: "Bench Press", sets: [("205", "5")],
                         endTime: now.addingTimeInterval(-2 * 86400)),
            savedSession(exerciseName: "Bench Press", sets: [("100", "5")], unit: "kg",
                         endTime: now.addingTimeInterval(-3 * 86400)),
        ])
        let events = store.allPersonalRecords()
        XCTAssertEqual(events.map(\.weight), [225, 100], "205 lb after 100 kg is no PR")
        XCTAssertEqual(events[0].previousBest ?? 0, 220.46, accuracy: 0.01)
        XCTAssertNil(events[1].previousBest)
    }

    func test_allPersonalRecords_roundedKgThenLbsIsNoPR() {
        let store = freshStore()
        let now = Date()
        store.saveAll([
            savedSession(exerciseName: "Bench Press", sets: [("135", "5")],
                         endTime: now.addingTimeInterval(-86400)),
            savedSession(exerciseName: "Bench Press", sets: [("61.2", "5")], unit: "kg",
                         endTime: now.addingTimeInterval(-2 * 86400)),
        ])
        XCTAssertEqual(store.allPersonalRecords().map(\.weight), [61.2])
    }

    func test_bestWeightsByExerciseAndReps_returnsPounds() {
        let db = UserDatabase(path: ":memory:")
        let defaults = UserDefaults(suiteName: "SessionStorePRTests.bestLb")!
        defaults.removePersistentDomain(forName: "SessionStorePRTests.bestLb")
        let store = SessionStore(defaults: defaults, userDB: db)
        store.saveAll([kgBench("100")])
        XCTAssertEqual(db.bestWeightsByExerciseAndReps()["Bench Press"]?[5] ?? 0, 220.46, accuracy: 0.01)
    }
}
