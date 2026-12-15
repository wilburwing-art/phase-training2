import XCTest
@testable import PhaseTraining

/// The history-aware suggestion behind the Log pill and the Today tile: the
/// profile's estimate is the prior, its usual step is the grid, and a big rep
/// gap is worded for today's reps. Numbers worked by hand from `LoadRule`.
final class ProgressionSuggestionProfileTests: XCTestCase {

    private let now = Date()

    private func sets(_ w: Double, _ r: Int, count: Int = 3) -> [LoggedSet] {
        (1...count).map { LoggedSet(num: $0, weight: "\(w)", reps: "\(r)", rpe: "", done: true) }
    }

    private func profile(estimate: PriorBest? = nil, step: Double? = nil, plateau: Bool = false)
        -> HistoryProfile.ExerciseProfile {
        .init(name: "x", estimate: estimate, trend: plateau ? .flat(0) : .unknown, plateau: plateau,
              typicalStepLb: step, lastTrained: now, bestE1RM: 0, bestDate: now, workouts: 6, excludedSets: 0,
              latestBest: .init(date: now, weightLb: 0, reps: 0), recentBests: [])
    }

    private func suggest(_ prev: [LoggedSet], target: Int, lastTarget: Int? = nil,
                         name: String = "Barbell Back Squat",
                         unit: String = "lbs", profile p: HistoryProfile.ExerciseProfile?) -> ProgressionSuggestion.Result? {
        ProgressionSuggestion.suggest(prevSets: prev, targetReps: target, exerciseName: name, unit: unit, profile: p,
                                      previous: .init(targetReps: lastTarget ?? target, date: now))
    }

    func test_neverLoggedHere_stepsUpFromTheEstimate() throws {
        // Estimate 225 x 5, nothing logged: step up, 230.6 -> 230.
        let p = profile(estimate: PriorBest(weight: 225, reps: 5, date: now))
        let r = try XCTUnwrap(ProgressionSuggestion.suggest(prevSets: [], targetReps: 5, exerciseName: "Barbell Back Squat",
                                                            unit: "lbs", profile: p))
        XCTAssertEqual(r.basis, .history)
        XCTAssertEqual(r.label, "from history")
        XCTAssertEqual(r.suggestedWeight, 230)
        XCTAssertNil(ProgressionSuggestion.suggest(prevSets: [], targetReps: 5, exerciseName: "Barbell Back Squat",
                                                   unit: "lbs", profile: profile()))
    }

    func test_theEstimateIsThePrior_soALightDayDoesNotPullItDown() throws {
        // Estimate 245 x 5; last session a light 185 x 5. The light day is
        // not evidence against the best: step up from 245, 251.1 -> 250.
        let r = try XCTUnwrap(suggest(sets(185, 5), target: 5,
                                      profile: profile(estimate: PriorBest(weight: 245, reps: 5, date: now))))
        XCTAssertEqual(r.basis, .lastSession)
        XCTAssertEqual(r.suggestedWeight, 250)
        XCTAssertEqual(r.delta, 65)
    }

    func test_aMissAtTheBestHolds() throws {
        // Estimate 185 x 5, last 185 x 4 of 5: hold at 185 mapped to 5 reps.
        let r = try XCTUnwrap(suggest(sets(185, 4), target: 5,
                                      profile: profile(estimate: PriorBest(weight: 185, reps: 5, date: now))))
        XCTAssertEqual(r.suggestedWeight, 185)
        XCTAssertEqual(r.label, "hold")
    }

    func test_aRepGap_mapsTheEstimateToTodaysReps() throws {
        // Last time 135 x 10 (e1RM 180); today asks for 5: 154.3 x1.025 -> 160.
        let est = PriorBest(weight: 135, reps: 10, date: now)
        let r = try XCTUnwrap(suggest(sets(135, 10), target: 5, lastTarget: 10, profile: profile(estimate: est)))
        XCTAssertEqual(r.basis, .repRemap)
        XCTAssertEqual(r.label, "for 5 reps")
        XCTAssertEqual(r.suggestedWeight, 160)
        // The other direction: 225 x 5 (e1RM 262.5) for 12 reps: 187.5 x1.025 -> 190.
        let more = try XCTUnwrap(suggest(sets(225, 5), target: 12, lastTarget: 5,
                                         profile: profile(estimate: PriorBest(weight: 225, reps: 5, date: now))))
        XCTAssertEqual(more.basis, .repRemap)
        XCTAssertEqual(more.suggestedWeight, 190)
        XCTAssertLessThan(more.suggestedWeight, 225)
    }

    func test_personalStep_isTheGrid() throws {
        // Dumbbell curl 120 x 10: 123. On the lifter's 5 lb dumbbells -> 125;
        // on the 2.5 lb table -> 122.5.
        let est = PriorBest(weight: 120, reps: 10, date: now)
        let five = try XCTUnwrap(suggest(sets(120, 10), target: 10, name: "Dumbbell Curl",
                                         profile: profile(estimate: est, step: 5)))
        let table = try XCTUnwrap(suggest(sets(120, 10), target: 10, name: "Dumbbell Curl",
                                          profile: profile(estimate: est)))
        XCTAssertEqual(five.suggestedWeight, 125)
        XCTAssertEqual(table.suggestedWeight, 122.5)
        // Squat 280 x 5: 287. A 10 lb step -> 290; the 5 lb table -> 285.
        let squat = PriorBest(weight: 280, reps: 5, date: now)
        XCTAssertEqual(try XCTUnwrap(suggest(sets(280, 5), target: 5, profile: profile(estimate: squat, step: 10))).suggestedWeight, 290)
        XCTAssertEqual(try XCTUnwrap(suggest(sets(280, 5), target: 5, profile: profile(estimate: squat))).suggestedWeight, 285)
    }

    func test_personalStep_capsAJumpTooBigForTheWeight() {
        // A 20 lb step on a 60 lb lift: bigger than 2x table (5) and 10% (6) -> table.
        XCTAssertEqual(ProgressionSuggestion.personalStep(typicalStepLb: 20, workingWeight: 60, unit: "lbs", compound: false), 2.5)
        // On a 225 lb squat a 10 lb step is fine (<= 22.5).
        XCTAssertEqual(ProgressionSuggestion.personalStep(typicalStepLb: 10, workingWeight: 225, unit: "lbs", compound: true), 10)
        XCTAssertEqual(ProgressionSuggestion.personalStep(typicalStepLb: nil, workingWeight: 225, unit: "lbs", compound: true), 5)
    }

    func test_personalStep_inKg_snapsTo1_25() {
        XCTAssertEqual(ProgressionSuggestion.personalStep(typicalStepLb: 5, workingWeight: 60, unit: "kg", compound: true), 2.5)
        XCTAssertEqual(ProgressionSuggestion.personalStep(typicalStepLb: 2.5, workingWeight: 20, unit: "kg", compound: false), 1.25)
    }

    func test_aPlateauNoLongerChangesTheNumber() {
        // The add-a-rep branch is retired: the plan note's rule has none.
        let est = PriorBest(weight: 185, reps: 5, date: now)
        let flat = suggest(sets(185, 5), target: 5, profile: profile(estimate: est, step: 5, plateau: true))
        let moving = suggest(sets(185, 5), target: 5, profile: profile(estimate: est, step: 5, plateau: false))
        XCTAssertEqual(flat, moving)
        XCTAssertEqual(flat?.suggestedWeight, 190)
    }

    // MARK: - Autoregulation reaches the on-screen suggestion (P4 item 5)

    private func attempt(_ name: String, daysAgo: Double, done: Int, of target: Int,
                         weight: Double = 100, reps: Int = 5, now: Date) -> SavedSession {
        let when = now.addingTimeInterval(-daysAgo * 86_400)
        let sets = (0..<target).map { i in
            LoggedSet(num: i + 1, weight: "\(Int(weight))", reps: "\(reps)", rpe: "", done: i < done)
        }
        return SavedSession(templateId: "t", name: name, category: "c", startTime: when,
                            exercises: [LoggedExercise(id: "e", name: name, type: nil, unit: "lbs",
                                                       targetSets: target, targetReps: reps, rest: 90,
                                                       sets: sets, prevSets: [])],
                            feel: nil, note: nil, endTime: when, duration: 1800)
    }

    private func suggestion(_ sessions: [SavedSession], now: Date) -> ProgressionSuggestion.Result? {
        let profile = HistoryProfile.build(sessions: sessions, imported: [], now: now)
        let last = sessions.first!
        return ProgressionSuggestion.suggest(
            prevSets: last.exercises[0].sets, targetReps: 5, exerciseName: "Zz Squat", unit: "lb",
            profile: profile.profile(forExerciseNamed: "Zz Squat"),
            previous: .init(targetReps: last.exercises[0].targetReps, date: last.startTime))
    }

    // 120 x 5 hit: step up to 123. Neutral -> 125; soften 116.85 -> 115;
    // amplify 128 -> 130 (5 lb grid).

    func test_twoSessionsUnderEightyPercentSoftenTheSuggestion() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let weak = [attempt("Zz Squat", daysAgo: 2, done: 3, of: 5, weight: 120, now: now),
                    attempt("Zz Squat", daysAgo: 6, done: 3, of: 5, weight: 120, now: now)]
        let ok = [attempt("Zz Squat", daysAgo: 2, done: 4, of: 5, weight: 120, now: now),
                  attempt("Zz Squat", daysAgo: 6, done: 4, of: 5, weight: 120, now: now)]
        let eased = try XCTUnwrap(suggestion(weak, now: now))
        let normal = try XCTUnwrap(suggestion(ok, now: now))
        XCTAssertEqual(normal.suggestedWeight, 125, "80% completion is not under the bar")
        XCTAssertEqual(eased.suggestedWeight, 115, "123 less 5%, nearest 5")
        XCTAssertLessThan(eased.suggestedWeight, normal.suggestedWeight)
    }

    func test_twoCleanSessionsAmplifyTheSuggestion() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let strong = [attempt("Zz Squat", daysAgo: 2, done: 5, of: 5, weight: 120, now: now),
                      attempt("Zz Squat", daysAgo: 6, done: 5, of: 5, weight: 120, now: now)]
        let r = try XCTUnwrap(suggestion(strong, now: now))
        XCTAssertEqual(r.suggestedWeight, 130, "123 plus 5 lb, nearest 5")
    }

    func test_aSingleWeakSessionChangesNothing() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let one = [attempt("Zz Squat", daysAgo: 2, done: 2, of: 5, weight: 120, now: now)]
        let r = try XCTUnwrap(suggestion(one, now: now))
        XCTAssertEqual(r.suggestedWeight, 125)
    }

    // MARK: - Imported effort steers suggestions (P4 item 6)

    private func importedHistory(rir: Double?, rpe: Double?, now: Date) throws -> HistoryProfile.ExerciseProfile {
        guard let squat = CoachDatabase.shared.exerciseId(forImportName: "Back Squat") else {
            throw XCTSkip("no Back Squat in the catalog")
        }
        let kg = 225 * ImportUnitCorrection.kgPerLb
        let sets = (0..<3).map { i in
            ImportedSet(id: "s\(i)", source: .fitbodCSV, exerciseId: squat, exerciseNameRaw: "Back Squat",
                        performedAt: now.addingTimeInterval(-3 * 86_400), setNum: i + 1,
                        weight: kg, reps: 5, rir: rir, rpe: rpe)
        }
        let profile = HistoryProfile.build(sessions: [], imported: sets, now: now)
        return try XCTUnwrap(profile.profile(forExerciseNamed: "Back Squat"))
    }

    func test_importedEffortReachesTheProfile() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(try importedHistory(rir: 3, rpe: nil, now: now).latestBest.rir, 3)
        XCTAssertEqual(try importedHistory(rir: nil, rpe: 7, now: now).latestBest.rir, 3, "RPE 7 is 3 in reserve")
        XCTAssertEqual(try importedHistory(rir: nil, rpe: 7, now: now).estimate?.rir, 3)
        XCTAssertNil(try importedHistory(rir: nil, rpe: nil, now: now).latestBest.rir)
    }

    func test_importedEasySetsRaiseTheFirstSuggestion() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func load(_ p: HistoryProfile.ExerciseProfile) throws -> Double {
            let est = try XCTUnwrap(p.estimate)
            return try XCTUnwrap(ProgressionSuggestion.fromHistory(est, targetReps: 5, unit: "lb")).suggestedWeight
        }
        let unrated = try load(importedHistory(rir: nil, rpe: nil, now: now))
        let easy = try load(importedHistory(rir: 3, rpe: nil, now: now))
        let failure = try load(importedHistory(rir: 0, rpe: nil, now: now))
        XCTAssertGreaterThan(easy, unrated)
        XCTAssertEqual(failure, unrated, "a set at failure is taken as it stands")
    }
}
