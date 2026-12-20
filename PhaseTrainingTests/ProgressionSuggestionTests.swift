import XCTest
@testable import PhaseTraining

/// The Log pill's number is `LoadRule.target` on last session's sets. With no
/// history profile the last session is its own prior, so these numbers are
/// worked by hand from the rule: Epley e1RM mapped to today's reps, x1.025 /
/// x1.0 / x0.95 by the decision, snapped to the nearest plate step (5 lb
/// compound, 2.5 lb isolation, 2.5 / 1.25 kg).
final class ProgressionSuggestionTests: XCTestCase {

    func test_compoundDetection_byKeyword() {
        XCTAssertTrue(ProgressionSuggestion.isCompound(name: "Barbell Back Squat"))
        XCTAssertTrue(ProgressionSuggestion.isCompound(name: "Conventional Deadlift"))
        XCTAssertTrue(ProgressionSuggestion.isCompound(name: "Bench Press"))
        XCTAssertTrue(ProgressionSuggestion.isCompound(name: "Pull-Up"))
        XCTAssertFalse(ProgressionSuggestion.isCompound(name: "Lateral Raise"))
        XCTAssertFalse(ProgressionSuggestion.isCompound(name: "Bicep Curl"))
        XCTAssertFalse(ProgressionSuggestion.isCompound(name: "Tricep Pushdown"))
    }

    func test_bumpTable_byUnitAndCompound() {
        XCTAssertEqual(ProgressionSuggestion.bumpFor(unit: "lb", compound: true), 5.0)
        XCTAssertEqual(ProgressionSuggestion.bumpFor(unit: "lb", compound: false), 2.5)
        XCTAssertEqual(ProgressionSuggestion.bumpFor(unit: "kg", compound: true), 2.5)
        XCTAssertEqual(ProgressionSuggestion.bumpFor(unit: "kg", compound: false), 1.25)
        // Unknown unit falls back to lb.
        XCTAssertEqual(ProgressionSuggestion.bumpFor(unit: "stone", compound: true), 5.0)
    }

    // MARK: - Fixtures

    private let lastDate = Date(timeIntervalSince1970: 1_800_000_000)

    private func set(_ weight: String, _ reps: String, done: Bool = true,
                     type: SetType = .normal) -> LoggedSet {
        LoggedSet(num: 1, weight: weight, reps: reps, rpe: "", done: done, setType: type)
    }

    private func sets(_ w: String, _ r: String, count: Int = 3) -> [LoggedSet] {
        (0..<count).map { _ in set(w, r) }
    }

    /// No profile; last session asked for `lastTarget` reps (today's by default).
    private func suggest(_ prev: [LoggedSet], target: Int, lastTarget: Int? = nil,
                         name: String = "Bench Press", unit: String = "lbs",
                         band: ClosedRange<Int>? = nil,
                         profile: HistoryProfile.ExerciseProfile? = nil) -> ProgressionSuggestion.Result? {
        ProgressionSuggestion.suggest(
            prevSets: prev, targetReps: target, exerciseName: name, unit: unit, profile: profile,
            previous: .init(targetReps: lastTarget ?? target, date: lastDate),
            repBand: band)
    }

    // MARK: - The number

    func test_nothingToGoOn_isNil() {
        XCTAssertNil(suggest([], target: 5))
        XCTAssertNil(suggest([set("", "")], target: 5))
        XCTAssertNil(suggest([set("185", "5", done: false)], target: 5))
    }

    func test_hitReps_compound_stepsUpOnTheFivePoundGrid() throws {
        // 185 x 5 for 5: base 185, x1.025 = 189.6, nearest 5 -> 190.
        let r = try XCTUnwrap(suggest(sets("185", "5"), target: 5))
        XCTAssertEqual(r.suggestedWeight, 190)
        XCTAssertEqual(r.delta, 5)
        XCTAssertEqual(r.label, "+5")
        XCTAssertEqual(r.basis, .lastSession)
    }

    func test_beatReps_mapsTheExtraRepIntoTheLoad() throws {
        // 185 x 6 against 5: e1RM 222, at 5 reps 190.3, x1.025 = 195.0 -> 195.
        let r = try XCTUnwrap(suggest(sets("185", "6"), target: 5))
        XCTAssertEqual(r.suggestedWeight, 195)
        XCTAssertEqual(r.delta, 10)
    }

    func test_lightIsolation_holdsWhenTwoAndAHalfPercentIsUnderHalfAStep() throws {
        // 25 x 10 lateral raise: 25.6 snaps back to 25 on the 2.5 lb grid.
        let r = try XCTUnwrap(suggest(sets("25", "10"), target: 10, name: "Lateral Raise"))
        XCTAssertEqual(r.suggestedWeight, 25)
        XCTAssertEqual(r.delta, 0)
        XCTAssertEqual(r.label, "hold")
    }

    func test_missedByOne_holdsTheMappedLoad() throws {
        // 185 x 4 against 5: hold. e1RM 209.7, at 5 reps 179.7 -> 180.
        let r = try XCTUnwrap(suggest(sets("185", "4"), target: 5))
        XCTAssertEqual(r.suggestedWeight, 180)
        XCTAssertEqual(r.delta, -5)
        XCTAssertEqual(r.label, "−5")
    }

    func test_missedByTwo_stepsDown() throws {
        // 185 x 3 against 5: step down. e1RM 203.5, at 5 reps 174.4, x0.95 = 165.7 -> 165.
        let r = try XCTUnwrap(suggest(sets("185", "3"), target: 5))
        XCTAssertEqual(r.suggestedWeight, 165)
        XCTAssertEqual(r.delta, -20)
        XCTAssertLessThan(r.delta, 0)
    }

    func test_judgedAgainstLastSessionsTarget_notTodays() throws {
        // 185 x 8 hit an 8-rep target last time (step up); the same sets
        // against a 10-rep target are a miss by 2 (step down).
        let hit = try XCTUnwrap(suggest(sets("185", "8"), target: 8, lastTarget: 8))
        let missed = try XCTUnwrap(suggest(sets("185", "8"), target: 8, lastTarget: 10))
        XCTAssertEqual(hit.suggestedWeight, 190)     // 185 x1.025 = 189.6
        XCTAssertEqual(missed.suggestedWeight, 175)  // 185 x0.95 = 175.75
    }

    func test_metricUnits_compoundOnTheTwoAndAHalfKgGrid() throws {
        // 80 kg x 5: x1.025 = 82.0 kg -> 82.5.
        let r = try XCTUnwrap(suggest(sets("80", "5"), target: 5, name: "Squat", unit: "kg"))
        XCTAssertEqual(r.suggestedWeight, 82.5, accuracy: 1e-9)
        XCTAssertEqual(r.delta, 2.5, accuracy: 1e-9)
    }

    func test_metricUnits_isolationOnTheOnePointTwoFiveKgGrid() throws {
        // 30 kg x 12: x1.025 = 30.75 kg -> 31.25.
        let r = try XCTUnwrap(suggest(sets("30", "12"), target: 12, name: "Lateral Raise", unit: "kg"))
        XCTAssertEqual(r.suggestedWeight, 31.25, accuracy: 1e-9)
        XCTAssertEqual(r.suggestedWeightString, "31.25")
    }

    func test_repGap_isWordedForTodaysReps() throws {
        // 135 x 10 against today's 5: e1RM 180, at 5 reps 154.3, x1.025 = 158.1 -> 160.
        let r = try XCTUnwrap(suggest(sets("135", "10"), target: 5, lastTarget: 10))
        XCTAssertEqual(r.basis, .repRemap)
        XCTAssertEqual(r.label, "for 5 reps")
        XCTAssertEqual(r.suggestedWeight, 160)
        XCTAssertEqual(r.delta, 25)
    }

    func test_repGapLimitIsInclusiveOfTwo() throws {
        // Two reps apart is still last session's rule.
        XCTAssertEqual(try XCTUnwrap(suggest(sets("185", "7"), target: 5, lastTarget: 7)).basis, .lastSession)
        XCTAssertEqual(try XCTUnwrap(suggest(sets("185", "8"), target: 5, lastTarget: 8)).basis, .repRemap)
    }

    func test_pyramid_topSingleIsTheLastAttempt() throws {
        // 200 x 3 over 185 x 8, target 8: the heaviest set is the attempt
        // (the plan note reads it the same way). Missed by 5 -> step down:
        // e1RM 220, at 8 reps 173.7, x0.95 = 165.0. The 5-rep gap words it
        // for today's reps, so the pill does not read BACK OFF.
        let prev = [set("200", "3"), set("185", "8"), set("185", "8")]
        let r = try XCTUnwrap(suggest(prev, target: 8))
        XCTAssertEqual(r.suggestedWeight, 165)
        XCTAssertEqual(r.basis, .repRemap)
    }

    // MARK: - Rep band wording

    func test_band_wording() throws {
        let up = try XCTUnwrap(suggest(sets("185", "12"), target: 8, band: 8...12))
        XCTAssertEqual(up.rationale, "Every set reached 12 last time. Step up and start again at 8.")
        XCTAssertEqual(up.label, "+5")
        XCTAssertEqual(up.basis, .lastSession)  // 12 against 8 is past the rep gap

        let hold = try XCTUnwrap(suggest([set("185", "12"), set("185", "11")], target: 8, band: 8...12))
        XCTAssertEqual(hold.rationale, "Not every set reached 12 last time. Same load, add reps.")
        XCTAssertEqual(hold.label, "hold")
        XCTAssertEqual(hold.basis, .lastSession)

        let down = try XCTUnwrap(suggest(sets("185", "3"), target: 6, band: 6...10))
        XCTAssertEqual(down.rationale, "Reps fell below 6 last time. Back off.")
        XCTAssertEqual(down.label, "−10")
        XCTAssertEqual(down.basis, .lastSession)
    }

    func test_band_outsideIt_keepsTheRepRemapWording() throws {
        let r = try XCTUnwrap(suggest(sets("185", "5"), target: 10, lastTarget: 5, band: 8...12))
        XCTAssertEqual(r.basis, .repRemap)
        XCTAssertEqual(r, suggest(sets("185", "5"), target: 10, lastTarget: 5))
    }

    // MARK: - Softened wording

    private let unfinished = "Sets were left unfinished in recent sessions. Lighter load, finish every set."

    /// No estimate, so last session is still its own prior.
    private var softened: HistoryProfile.ExerciseProfile {
        HistoryProfile.ExerciseProfile(
            name: "Bench Press", estimate: nil, trend: .unknown, plateau: false, typicalStepLb: nil,
            lastTrained: lastDate, bestE1RM: 0, bestDate: lastDate, workouts: 2, excludedSets: 0,
            latestBest: .init(date: lastDate, weightLb: 185, reps: 5), recentBests: [],
            autoregulation: .soften)
    }

    func test_softened_writtenRow_saysSetsWereLeftUnfinished() throws {
        // 200 x 5 for 5: step up, x1.025 x0.95 = 194.75 -> 195.
        let up = try XCTUnwrap(suggest(sets("200", "5"), target: 5, profile: softened))
        XCTAssertEqual(up.label, "−5")
        XCTAssertEqual(up.rationale, unfinished)
        // 185 x 4 for 5: hold, 179.7 x0.95 = 170.7 -> 170.
        let hold = try XCTUnwrap(suggest(sets("185", "4"), target: 5, profile: softened))
        XCTAssertEqual(hold.label, "−15")
        XCTAssertEqual(hold.rationale, unfinished)
    }

    func test_softened_bandHold_saysSetsWereLeftUnfinished() throws {
        let r = try XCTUnwrap(suggest([set("185", "10"), set("185", "9")], target: 9, lastTarget: 8,
                                      band: 8...12, profile: softened))
        XCTAssertEqual(r.label, "−10")
        XCTAssertEqual(r.rationale, unfinished)
        XCTAssertEqual(r.basis, .lastSession)
    }

    func test_softened_keepsTheWordingWhenSoftenDidNotLightenTheLoad() throws {
        // Step-downs are never softened.
        XCTAssertEqual(try XCTUnwrap(suggest(sets("185", "3"), target: 5, profile: softened)).rationale,
                       "Missed reps by 2 or more last time. Back off.")
        XCTAssertEqual(try XCTUnwrap(suggest(sets("185", "5"), target: 8, band: 8...12, profile: softened)).rationale,
                       "Reps fell below 8 last time. Back off.")
        // A band step up ignores soften.
        let bandUp = try XCTUnwrap(suggest(sets("185", "12"), target: 8, band: 8...12, profile: softened))
        XCTAssertEqual(bandUp.label, "+5")
        XCTAssertEqual(bandUp.rationale, "Every set reached 12 last time. Step up and start again at 8.")
        // 185 x 7 against 5 maps to 195.6, x1.025 x0.95 = 190.4 -> 190.
        let heavier = try XCTUnwrap(suggest(sets("185", "7"), target: 5, profile: softened))
        XCTAssertEqual(heavier.label, "+5")
        XCTAssertEqual(heavier.rationale, "Hit reps last time. Step up.")
        // A rep remap is explained by today's reps.
        let remap = try XCTUnwrap(suggest(sets("185", "5"), target: 10, lastTarget: 5, profile: softened))
        XCTAssertEqual(remap.basis, .repRemap)
        XCTAssertEqual(remap.rationale, "Last time was 5 reps; today asks for 10.")
    }

    // MARK: - Last-attempt reduction

    func test_lastAttempt_lowestRepsOverEveryWorkingSet() throws {
        func lowest(_ s: [LoggedSet]) throws -> Int? {
            try XCTUnwrap(LastAttempt.from(sets: s, unit: "lbs", targetReps: 8, date: lastDate)).lowestReps
        }
        // Warm-ups and drop sets do not count; a lighter back-off set does.
        XCTAssertEqual(try lowest([set("95", "3", type: .warmup), set("185", "12"), set("185", "10"),
                                   set("135", "2", type: .drop)]), 10)
        XCTAssertEqual(try lowest([set("185", "12"), set("155", "9")]), 9)
        XCTAssertEqual(try lowest([set("185", "12"), set("185", "12", done: false)]), 0)
        XCTAssertEqual(try lowest([set("185", "12"), set("185", "")]), 0)
    }

    func test_lastAttempt_heaviestWorkingSetAndBestRepsAtIt() throws {
        let prev = [set("225", "1", type: .warmup), set("185", "8"), set("205", "8", done: false),
                    set("195", "5"), set("195", "6"), set("245", "8", type: .drop)]
        let la = try XCTUnwrap(LastAttempt.from(sets: prev, unit: "lbs", targetReps: 8, date: lastDate))
        XCTAssertEqual(la.weight, 195)
        XCTAssertEqual(la.reps, 6)
        XCTAssertEqual(la.targetReps, 8)
        XCTAssertEqual(la.date, lastDate)
    }

    func test_lastAttempt_nilWhenNoUsableSets() {
        XCTAssertNil(LastAttempt.from(sets: [], unit: "lbs", targetReps: 5, date: lastDate))
        XCTAssertNil(LastAttempt.from(sets: [set("", "")], unit: "lbs", targetReps: 5, date: lastDate))
        XCTAssertNil(LastAttempt.from(sets: [set("0", "10")], unit: "lbs", targetReps: 5, date: lastDate))
        XCTAssertNil(LastAttempt.from(sets: [set("135", "0")], unit: "lbs", targetReps: 5, date: lastDate))
    }

    func test_suggestedWeightString_formatsTidily() throws {
        XCTAssertEqual(try XCTUnwrap(suggest(sets("185", "5"), target: 5)).suggestedWeightString, "190")
        // 135 x 5 lateral raise (isolation): 138.4 -> 137.5.
        XCTAssertEqual(try XCTUnwrap(suggest(sets("135", "5"), target: 5, name: "Lateral Raise")).suggestedWeightString,
                       "137.5")
    }
}
