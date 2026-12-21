import XCTest
@testable import PhaseTraining

/// Program quality 3.1. The plan note ("target: 190 lb") and the Log pill
/// ("SUGGESTED · 190 lbs") once ran two different rules and could disagree by
/// 10 lb on the same history. Both now call `LoadRule.target`. For each
/// fixture history this builds the plan note the generator writes
/// (`GeneratorContext.from` -> `progressiveOverloadHint`) and the pill's
/// number (`HistoryProfile.build` + the newest session's sets ->
/// `ProgressionSuggestion.suggest`) and asserts the same weight.
final class LoadRuleAgreementTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Fixtures

    private struct Set_ { let w: Double; let r: Int; var done = true; var warm = false }
    private struct Session_ { let daysAgo: Double; let target: Int; let sets: [Set_]; var targetSets: Int? = nil }

    private enum Lift {
        case squat, bench, lateral, curl
        var catalogId: Int {
            switch self {
            case .squat: return 57
            case .bench: return 900
            case .lateral: return 546
            case .curl: return 948
            }
        }
    }

    private func work(_ w: Double, _ r: Int, _ n: Int = 3) -> [Set_] {
        (0..<n).map { _ in Set_(w: w, r: r) }
    }

    private func saved(_ s: Session_, name: String, unit: String) -> SavedSession {
        let sets = s.sets.enumerated().map { i, x in
            LoggedSet(num: i + 1, weight: LoadRule.format(x.w), reps: "\(x.r)", rpe: "",
                      done: x.done, setType: x.warm ? .warmup : .normal)
        }
        let ex = LoggedExercise(id: "e", name: name, type: "Barbell", unit: unit,
                                targetSets: s.targetSets ?? s.sets.filter { !$0.warm }.count,
                                targetReps: s.target, rest: 120, sets: sets, prevSets: [])
        let start = now.addingTimeInterval(-s.daysAgo * 86_400)
        return SavedSession(templateId: "t", name: "n", category: "c", startTime: start,
                            exercises: [ex], feel: nil, note: nil,
                            endTime: start.addingTimeInterval(3_600), duration: 3_600)
    }

    private func exercise(_ id: Int) throws -> Exercise {
        try XCTUnwrap(CoachDatabase.shared.exercise(id: id), "catalog row \(id) missing")
    }

    /// (plan note weight, pill weight) for one history.
    private func both(_ lift: Lift, kg: Bool = false, today: Int, _ history: [Session_],
                      imported: [ImportedSet] = [], exerciseId: Int? = nil,
                      band: ClosedRange<Int>? = nil,
                      file: StaticString = #filePath, line: UInt = #line) throws -> (note: String?, pill: String?) {
        let ex = try exercise(exerciseId ?? lift.catalogId)
        let unit = kg ? "kg" : "lbs"
        let sessions = history.map { saved($0, name: ex.name, unit: unit) }

        var memory = TrainingMemory()
        memory.usesImperial = !kg
        let ctx = GeneratorContext.from(sessions: sessions, soreness: [], feedback: [],
                                        importedSets: imported, now: now)
        let hint = WorkoutGenerator.progressiveOverloadHint(for: ex, context: ctx, memory: memory,
                                                            prescribedReps: "\(today)", repBand: band)
        let noteUnit = kg ? " kg" : " lb"
        let note = hint.flatMap { h -> String? in
            guard h.hasPrefix("target: "), h.hasSuffix(noteUnit) else { return nil }
            return String(h.dropFirst("target: ".count).dropLast(noteUnit.count))
        }

        let profile = HistoryProfile.build(sessions: sessions, imported: imported, now: now)
            .profile(forExerciseNamed: ex.name)
        let newest = sessions.max { $0.startTime < $1.startTime }
        let newestEx = newest?.exercises.first
        let pill = ProgressionSuggestion.suggest(
            prevSets: newestEx?.sets ?? [], targetReps: today, exerciseName: ex.name, unit: unit,
            profile: profile,
            previous: newest.map { .init(targetReps: newestEx!.targetReps, date: $0.startTime) },
            repBand: band)
        return (note, pill?.suggestedWeightString)
    }

    private func assertAgree(_ lift: Lift, kg: Bool = false, today: Int, _ history: [Session_],
                             imported: [ImportedSet] = [], exerciseId: Int? = nil,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let r = try both(lift, kg: kg, today: today, history, imported: imported, exerciseId: exerciseId)
        XCTAssertNotNil(r.note, "plan note gave no load", file: file, line: line)
        XCTAssertEqual(r.note, r.pill, "plan note \(r.note ?? "nil") vs pill \(r.pill ?? "nil")",
                       file: file, line: line)
    }

    // MARK: - 20 histories

    func test_01_hitCompound_withWarmup() throws {
        try assertAgree(.squat, today: 5, [
            Session_(daysAgo: 7, target: 5, sets: work(175, 5)),
            Session_(daysAgo: 3, target: 5, sets: [Set_(w: 95, r: 8, warm: true)] + work(185, 5)),
        ])
    }

    func test_02_missByOne() throws {
        try assertAgree(.squat, today: 5, [
            Session_(daysAgo: 7, target: 5, sets: work(185, 5)),
            Session_(daysAgo: 3, target: 5, sets: work(185, 4)),
        ])
    }

    func test_03_missByTwoOrMore() throws {
        try assertAgree(.bench, today: 5, [
            Session_(daysAgo: 7, target: 5, sets: work(185, 5)),
            Session_(daysAgo: 3, target: 5, sets: work(185, 3)),
        ])
    }

    func test_04_beatReps() throws {
        try assertAgree(.squat, today: 5, [
            Session_(daysAgo: 3, target: 5, sets: work(185, 7)),
        ])
    }

    func test_05_lightDayBelowTheBest() throws {
        try assertAgree(.squat, today: 5, [
            Session_(daysAgo: 10, target: 5, sets: work(225, 5)),
            Session_(daysAgo: 3, target: 5, sets: work(185, 5)),
        ])
    }

    func test_06_repGapOverTwo() throws {
        try assertAgree(.bench, today: 5, [
            Session_(daysAgo: 3, target: 10, sets: work(135, 10)),
        ])
    }

    func test_07_softenPattern() throws {
        let partial = [Set_(w: 185, r: 5), Set_(w: 185, r: 2, done: false), Set_(w: 185, r: 2, done: false)]
        try assertAgree(.squat, today: 5, [
            Session_(daysAgo: 7, target: 5, sets: partial, targetSets: 3),
            Session_(daysAgo: 3, target: 5, sets: partial, targetSets: 3),
        ])
    }

    func test_08_amplifyPattern() throws {
        try assertAgree(.bench, today: 8, [
            Session_(daysAgo: 7, target: 8, sets: work(155, 8)),
            Session_(daysAgo: 3, target: 8, sets: work(155, 8)),
        ])
    }

    func test_09_kgCompound() throws {
        try assertAgree(.squat, kg: true, today: 5, [
            Session_(daysAgo: 7, target: 5, sets: work(77.5, 5)),
            Session_(daysAgo: 3, target: 5, sets: work(80, 5)),
        ])
    }

    func test_10_kgIsolation() throws {
        try assertAgree(.lateral, kg: true, today: 12, [
            Session_(daysAgo: 3, target: 12, sets: work(10, 12)),
        ])
    }

    func test_11_isolationHit() throws {
        try assertAgree(.lateral, today: 12, [
            Session_(daysAgo: 7, target: 12, sets: work(17.5, 12)),
            Session_(daysAgo: 3, target: 12, sets: work(20, 12)),
        ])
    }

    func test_12_isolationMissByTwo() throws {
        try assertAgree(.curl, today: 10, [
            Session_(daysAgo: 7, target: 10, sets: work(30, 10)),
            Session_(daysAgo: 3, target: 10, sets: work(30, 8)),
        ])
    }

    func test_13_importedOnlyEstimate() throws {
        guard let squat = CoachDatabase.shared.exerciseId(forImportName: "Back Squat") else {
            throw XCTSkip("no Back Squat in the catalog")
        }
        let kgLoad = 225 * ImportUnitCorrection.kgPerLb
        let sets = (0..<3).map { i in
            ImportedSet(id: "s\(i)", source: .fitbodCSV, exerciseId: squat, exerciseNameRaw: "Back Squat",
                        performedAt: now.addingTimeInterval(-5 * 86_400), setNum: i + 1,
                        weight: kgLoad, reps: 5, rir: nil, rpe: nil)
        }
        let r = try both(.squat, today: 5, [], imported: sets, exerciseId: squat)
        XCTAssertNotNil(r.note)
        XCTAssertEqual(r.note, r.pill)
    }

    func test_14_personalStepFivePounds() throws {
        let hist = [135.0, 140, 145, 150].enumerated().map { i, w in
            Session_(daysAgo: Double(30 - i * 7), target: 8, sets: work(w, 8))
        }
        try assertAgree(.bench, today: 8, hist)
    }

    func test_15_personalStepTenPounds() throws {
        let hist = [185.0, 195, 205, 215].enumerated().map { i, w in
            Session_(daysAgo: Double(30 - i * 7), target: 5, sets: work(w, 5))
        }
        try assertAgree(.squat, today: 5, hist)
    }

    func test_16_repGapOfTwoStaysOnLastSession() throws {
        try assertAgree(.bench, today: 6, [
            Session_(daysAgo: 3, target: 8, sets: work(155, 8)),
        ])
    }

    func test_17_isolationMoreRepsToday() throws {
        try assertAgree(.curl, today: 12, [
            Session_(daysAgo: 3, target: 10, sets: work(30, 10)),
        ])
    }

    func test_18_singleSession() throws {
        try assertAgree(.bench, today: 8, [
            Session_(daysAgo: 2, target: 8, sets: work(135, 8)),
        ])
    }

    func test_19_oldBestOutsideTheAttemptWindow() throws {
        try assertAgree(.squat, today: 5, [
            Session_(daysAgo: 60, target: 5, sets: work(225, 5)),
            Session_(daysAgo: 2, target: 5, sets: work(205, 5)),
        ])
    }

    func test_20_kgMissByOne() throws {
        try assertAgree(.bench, kg: true, today: 8, [
            Session_(daysAgo: 7, target: 8, sets: work(60, 8)),
            Session_(daysAgo: 3, target: 8, sets: work(60, 7)),
        ])
    }

    // MARK: - kg rows

    /// Native kg rows enter the profile in lb, so a kg lifter's plan note and
    /// pill land near what they lift. 80 kg x5 for 5 -> x1.025 = 82.0 kg ->
    /// 82.5 on the 2.5 kg grid (before the fix both read 80 "lb": 37.5 kg).
    func test_kgRowsLandOnTheLiftersOwnLoad() throws {
        let r = try both(.squat, kg: true, today: 5, [
            Session_(daysAgo: 3, target: 5, sets: work(80, 5)),
        ])
        XCTAssertEqual(r.note, "82.5")
        XCTAssertEqual(r.pill, "82.5")
    }

    // MARK: - LoadRule.target table

    private func target(_ prior: PriorBest?, _ last: LastAttempt? = nil,
                        adj: AutoregulationEngine.Adjustment = .neutral, reps: Int? = 5,
                        name: String = "Barbell Back Squat", step: Double? = nil,
                        unit: String = "lb", band: ClosedRange<Int>? = nil) -> LoadRule.Target? {
        LoadRule.target(prior: prior, last: last, adjustment: adj, targetReps: reps,
                        exerciseName: name, typicalStepLb: step, unit: unit, repBand: band)
    }

    private func pb(_ w: Double, _ r: Int) -> PriorBest { PriorBest(weight: w, reps: r, date: now) }
    private func la(_ w: Double, _ r: Int, _ t: Int) -> LastAttempt {
        LastAttempt(weight: w, reps: r, targetReps: t, date: now)
    }

    func test_target_nothingIsNil() {
        XCTAssertNil(target(nil))
    }

    func test_target_lastStandsInForAMissingPrior() {
        // 185x5 for 5: x1.025 = 189.6 -> 190 on the 5 lb compound grid.
        XCTAssertEqual(target(nil, la(185, 5, 5)), .load(value: 190, decision: .stepUp))
    }

    func test_target_bodyweightProgressesByReps() {
        XCTAssertEqual(target(pb(0, 12)), .reps(13))
        XCTAssertNil(target(pb(0, 0)))
    }

    func test_target_kgConvertsThenSnaps() {
        // 225 lb x5 for 5: x1.025 = 230.6 lb = 104.6 kg -> 105 on the 2.5 kg grid.
        XCTAssertEqual(target(pb(225, 5), unit: "kg"), .load(value: 105, decision: .stepUp))
    }

    func test_target_softenAndAmplify() {
        // 200x5 for 5, step up 205. Soften x0.95 = 194.75 -> 195. Amplify +5 = 210.
        XCTAssertEqual(target(pb(200, 5), adj: .soften), .load(value: 195, decision: .stepUp))
        XCTAssertEqual(target(pb(200, 5), adj: .amplify), .load(value: 210, decision: .stepUp))
        // A step-down (200x3 of 5) is neither softened nor amplified: 190.
        XCTAssertEqual(target(pb(200, 5), la(200, 3, 5), adj: .amplify), .load(value: 190, decision: .stepDown))
        XCTAssertEqual(target(pb(200, 5), la(200, 3, 5), adj: .soften), .load(value: 190, decision: .stepDown))
    }

    func test_target_personalStepRoundsOnly() {
        // 200x5 for 5, x1.025 = 205. A 10 lb step rounds it to 210; the rule
        // stays a 2.5% step, so 215 x1.025 = 220.4 -> 220.
        XCTAssertEqual(target(pb(200, 5), step: 10), .load(value: 210, decision: .stepUp))
        XCTAssertEqual(target(pb(215, 5), step: 10), .load(value: 220, decision: .stepUp))
    }

    func test_target_stepUpNeverBelowTheMappedLoad() {
        // 30 lb x12 for 12 on the 2.5 lb grid: 30.75 -> 30, floored at 30.
        XCTAssertEqual(target(pb(30, 12), reps: 12, name: "Dumbbell Curl"), .load(value: 30, decision: .stepUp))
    }

    // MARK: - Rep band (double progression)

    private let band = 8...12

    /// One set per entry in `reps`, reduced the way both callers reduce them.
    private func attempt(_ w: Double, _ reps: [Int], asked: Int = 8) throws -> LastAttempt {
        let sets = reps.enumerated().map { i, r in
            LoggedSet(num: i + 1, weight: LoadRule.format(w), reps: "\(r)", rpe: "", done: true, setType: .normal)
        }
        return try XCTUnwrap(LastAttempt.from(sets: sets, unit: "lb", targetReps: asked, date: now))
    }

    private func bandTarget(_ w: Double, _ reps: [Int], adj: AutoregulationEngine.Adjustment = .neutral,
                            name: String = "Bench Press", step: Double? = nil) throws -> LoadRule.Target? {
        target(nil, try attempt(w, reps), adj: adj, reps: 10, name: name, step: step, band: band)
    }

    private func bandSession(_ w: Double, _ reps: [Int], daysAgo: Double = 3, asked: Int = 8) -> Session_ {
        Session_(daysAgo: daysAgo, target: asked, sets: reps.map { Set_(w: w, r: $0) })
    }

    private func assertBand(_ lift: Lift, kg: Bool = false, _ history: [Session_], _ expected: String,
                            file: StaticString = #filePath, line: UInt = #line) throws {
        let r = try both(lift, kg: kg, today: 10, history, band: band)
        XCTAssertEqual(r.note, expected, "plan note", file: file, line: line)
        XCTAssertEqual(r.pill, expected, "pill", file: file, line: line)
    }

    func test_band_holdsUntilEverySetReachesTheTop() throws {
        XCTAssertEqual(try bandTarget(185, [10, 10, 9]), .load(value: 185, decision: .hold))
        XCTAssertEqual(try bandTarget(185, [12, 12, 11]), .load(value: 185, decision: .hold))
        XCTAssertEqual(try bandTarget(185, [12, 12, 12]), .load(value: 190, decision: .stepUp))
        try assertBand(.bench, [bandSession(185, [10, 10, 9])], "185")
        try assertBand(.bench, [bandSession(185, [12, 12, 11])], "185")
        try assertBand(.bench, [bandSession(185, [12, 12, 12])], "190")
    }

    func test_band_holdKeepsAnOffGridLoad() throws {
        XCTAssertEqual(try bandTarget(187, [10, 10, 9]), .load(value: 187, decision: .hold))
        try assertBand(.bench, [bandSession(187, [10, 10, 9])], "187")
    }

    func test_band_undoneSetHolds() throws {
        let sets = [Set_(w: 185, r: 12), Set_(w: 185, r: 12), Set_(w: 185, r: 12, done: false)]
        try assertBand(.bench, [Session_(daysAgo: 3, target: 8, sets: sets)], "185")
    }

    func test_band_unknownLowestRepsHolds() {
        let last = la(185, 12, 8)
        XCTAssertEqual(target(nil, last, band: band), .load(value: 185, decision: .hold))
        XCTAssertEqual(LoadRule.bandReps(last: last, band: band, adjustment: .neutral), 8)
    }

    func test_band_stepUpMovesAtLeastOneGridStep() throws {
        // 30 x1.025 = 30.75 snaps back to 30 on the 2.5 lb grid.
        XCTAssertEqual(try bandTarget(30, [12, 12, 12], name: "Dumbbell Curl"), .load(value: 32.5, decision: .stepUp))
        try assertBand(.curl, [bandSession(30, [12, 12, 12])], "32.5")
    }

    func test_band_stepsDownOnlyTwoRepsUnderTheBottom() throws {
        XCTAssertEqual(try bandTarget(185, [5, 5, 5]), .load(value: 175, decision: .stepDown))
        XCTAssertEqual(try bandTarget(185, [7, 7, 7]), .load(value: 185, decision: .hold))
        // 20 x0.95 = 19 snaps back to 20, so the next step down is used.
        XCTAssertEqual(try bandTarget(20, [5, 5, 5], name: "Dumbbell Curl"), .load(value: 17.5, decision: .stepDown))
        // Nothing lighter on the grid.
        XCTAssertNil(try bandTarget(2.5, [5, 5, 5], name: "Dumbbell Curl"))
        try assertBand(.bench, [bandSession(185, [5, 5, 5])], "175")
        try assertBand(.bench, [bandSession(185, [7, 7, 7])], "185")
    }

    func test_band_ignoredWhenLastSessionAskedForRepsOutsideIt() throws {
        let last = try attempt(185, [5, 5, 5], asked: 5)
        XCTAssertNotNil(target(nil, last, reps: 10))
        XCTAssertEqual(target(nil, last, reps: 10, band: band), target(nil, last, reps: 10))
        let history = [bandSession(185, [5, 5, 5], asked: 5)]
        let banded = try both(.bench, today: 10, history, band: band)
        let plain = try both(.bench, today: 10, history)
        XCTAssertNotNil(plain.note)
        XCTAssertEqual(banded.note, plain.note)
        XCTAssertEqual(banded.pill, plain.pill)
    }

    func test_band_autoregulation() throws {
        XCTAssertEqual(try bandTarget(185, [10, 10, 9], adj: .amplify), .load(value: 185, decision: .hold))
        XCTAssertEqual(try bandTarget(185, [12, 12, 12], adj: .amplify), .load(value: 190, decision: .stepUp))
        // Soften lightens a hold and nothing else: 185 x0.95 = 175.75 -> 175.
        XCTAssertEqual(try bandTarget(185, [10, 10, 9], adj: .soften), .load(value: 175, decision: .hold))
        XCTAssertEqual(try bandTarget(20, [10, 10, 9], adj: .soften, name: "Dumbbell Curl"),
                       .load(value: 17.5, decision: .hold))
        XCTAssertEqual(try bandTarget(185, [12, 12, 12], adj: .soften), .load(value: 190, decision: .stepUp))
        XCTAssertEqual(try bandTarget(185, [5, 5, 5], adj: .soften), .load(value: 175, decision: .stepDown))
        // Two sessions that met the asked 8 reps, the amplify pattern.
        try assertBand(.bench, [bandSession(185, [10, 10, 9], daysAgo: 7), bandSession(185, [10, 10, 9])], "185")
    }

    func test_band_kgHoldPrintsTheNumberItWasGiven() throws {
        for kg in [80.0, 82.5, 61.25, 81] {
            try assertBand(.bench, kg: true, [bandSession(kg, [10, 10, 9])], LoadRule.format(kg))
        }
        try assertBand(.bench, kg: true, [bandSession(80, [12, 12, 12])], "82.5")
    }

    func test_bandReps() throws {
        XCTAssertEqual(LoadRule.bandReps(last: try attempt(185, [12, 12, 12]), band: band, adjustment: .neutral), 8)
        XCTAssertEqual(LoadRule.bandReps(last: try attempt(185, [10, 10, 9]), band: band, adjustment: .neutral), 10)
        XCTAssertEqual(LoadRule.bandReps(last: try attempt(185, [12, 12, 11]), band: band, adjustment: .neutral), 12)
        XCTAssertEqual(LoadRule.bandReps(last: try attempt(185, [10, 9, 3]), band: band, adjustment: .neutral), 8)
        XCTAssertEqual(LoadRule.bandReps(last: try attempt(185, [5, 5, 5]), band: band, adjustment: .neutral), 8)
        XCTAssertEqual(LoadRule.bandReps(last: try attempt(185, [10, 10, 9], asked: 5), band: band, adjustment: .neutral), 8)
        XCTAssertEqual(LoadRule.bandReps(last: nil, band: band, adjustment: .neutral), 8)
    }

    func test_bandReps_softenedHoldAsksTheWeakestSetAgain() throws {
        func reps(_ r: [Int], _ adj: AutoregulationEngine.Adjustment = .soften) throws -> Int {
            LoadRule.bandReps(last: try attempt(185, r), band: band, adjustment: adj)
        }
        XCTAssertEqual(try reps([10, 10, 9]), 9)
        XCTAssertEqual(try reps([12, 12, 11]), 11)
        XCTAssertEqual(try reps([10, 9, 3]), 8)
        XCTAssertEqual(try reps([10, 10, 9], .amplify), 10)
        // Soften cuts neither a step up nor a step down.
        XCTAssertEqual(try reps([12, 12, 12]), 8)
        XCTAssertEqual(try reps([5, 5, 5]), 8)
    }

    func test_noBand_bestSetAloneStillStepsUp() throws {
        let last = try attempt(185, [12, 12, 11], asked: 12)
        XCTAssertEqual(target(nil, last, reps: 12, name: "Bench Press"), .load(value: 190, decision: .stepUp))
        let r = try both(.bench, today: 12, [bandSession(185, [12, 12, 11], asked: 12)])
        XCTAssertEqual(r.note, "190")
        XCTAssertEqual(r.pill, "190")
    }

    // MARK: - Rep band, row to Log

    /// A band row the way it travels: plan note, template, session, Log pill.
    /// All three weights must be `weight`, and the row must ask `asks`.
    /// `unfinishedBefore` adds an earlier session with one of three sets done.
    private func assertBandRow(_ lifted: Double, _ reps: [Int], lastAsked: Int = 8, kg: Bool = false,
                               unfinishedBefore: Bool = false,
                               weight: String, asks: Int,
                               file: StaticString = #filePath, line: UInt = #line) throws {
        let ex = try exercise(Lift.bench.catalogId)
        let unit = kg ? "kg" : "lbs"
        let start = Date().addingTimeInterval(-3 * 86_400)
        let sets = reps.enumerated().map { i, r in
            LoggedSet(num: i + 1, weight: LoadRule.format(lifted), reps: "\(r)", rpe: "", done: true)
        }
        let past = LoggedExercise(id: "e", name: ex.name, type: nil, unit: unit, targetSets: 3,
                                  targetReps: lastAsked, rest: 120, sets: sets, prevSets: [])
        let store = SessionStore(defaults: UserDefaults(suiteName: "band-\(UUID().uuidString)")!,
                                 userDB: UserDatabase(path: ":memory:"))
        var history = [SavedSession(templateId: "old", name: "n", category: "c", startTime: start,
                                    exercises: [past], feel: nil, note: nil,
                                    endTime: start.addingTimeInterval(3_600), duration: 3_600)]
        if unfinishedBefore {
            let earlier = start.addingTimeInterval(-7 * 86_400)
            let partial = (0..<3).map { i in
                LoggedSet(num: i + 1, weight: LoadRule.format(lifted), reps: "8", rpe: "", done: i == 0)
            }
            let before = LoggedExercise(id: "e", name: ex.name, type: nil, unit: unit, targetSets: 3,
                                        targetReps: lastAsked, rest: 120, sets: partial, prevSets: [])
            history.append(SavedSession(templateId: "old", name: "n", category: "c", startTime: earlier,
                                        exercises: [before], feel: nil, note: nil,
                                        endTime: earlier.addingTimeInterval(3_600), duration: 3_600))
        }
        store.saveAll(history)

        let row = GeneratedExercise(id: "r", exerciseId: ex.id, name: ex.name, isCompound: true,
                                    sets: 3, reps: "8-12", restSeconds: 120, repBand: band)
        let workout = GeneratedWorkout(title: "Push", summary: "", exercises: [row],
                                       estimatedMinutes: 30, provenance: "test")
        var memory = TrainingMemory()
        memory.usesImperial = !kg
        let ctx = GeneratorContext.from(sessions: store.savedSessions, soreness: [], feedback: [], now: Date())
        let note = "target: \(weight) \(kg ? "kg" : "lb")"
        XCTAssertEqual(WorkoutGenerator.overloadHint(for: row, exercise: ex, context: ctx, memory: memory),
                       note, "plan note", file: file, line: line)
        let refreshed = WorkoutGenerator.represcribe(workout: workout, mode: .weightsOnly, focus: .push,
                                                     memory: memory, context: ctx)
        XCTAssertEqual(refreshed.exercises[0].notes, note, "refreshed note", file: file, line: line)
        XCTAssertEqual(refreshed.exercises[0].repBand, band, file: file, line: line)

        var template = workout.toWorkoutTemplate(id: "today")
        let t = template.exercises[0]
        XCTAssertEqual(t.unit, "lbs", file: file, line: line)
        XCTAssertEqual(t.repBand, band, file: file, line: line)
        if kg {
            // Generated rows always log in lbs, so the kg row is built here.
            template = WorkoutTemplate(id: template.id, name: template.name, category: template.category, exercises: [
                ExerciseTemplate(id: t.id, name: t.name, type: t.type, unit: "kg", targetSets: t.targetSets,
                                 targetReps: t.targetReps, rest: t.rest, repBand: t.repBand)
            ])
        }
        let logged = store.createSession(from: template).exercises[0]
        XCTAssertEqual(logged.targetReps, asks, "asked reps", file: file, line: line)
        XCTAssertEqual(logged.repBand, band, file: file, line: line)
        XCTAssertEqual(logged.sets.map(\.weight), [weight, weight, weight], "prefill", file: file, line: line)
        XCTAssertEqual(logged.sets.map(\.reps), Array(repeating: "\(asks)", count: 3), file: file, line: line)

        let pill = ProgressionSuggestion.suggest(
            prevSets: logged.prevSets, targetReps: logged.targetReps, exerciseName: logged.name,
            unit: logged.unit, profile: store.historyProfile.profile(forExerciseNamed: logged.name),
            previous: store.previousSession(forExerciseNamed: logged.name, prevSets: logged.prevSets),
            repBand: logged.repBand)
        XCTAssertEqual(pill?.suggestedWeightString, weight, "pill", file: file, line: line)
    }

    func test_bandRow_holdAsksOneMoreThanTheWeakestSet() throws {
        try assertBandRow(185, [10, 10, 9], weight: "185", asks: 10)
    }

    /// 1 of 3 sets then 3 of 3 averages 67%, under the 80% bar: 185 -> 175,
    /// at the weakest set's 9 reps where a plain hold asks 10.
    func test_bandRow_softenedHoldAsksTheSameReps() throws {
        try assertBandRow(185, [10, 10, 9], unfinishedBefore: true, weight: "175", asks: 9)
    }

    func test_bandRow_stepUpStartsAgainAtTheBottom() throws {
        try assertBandRow(185, [12, 12, 12], weight: "190", asks: 8)
    }

    func test_bandRow_stepDownAsksTheBottom() throws {
        try assertBandRow(185, [5, 5, 5], weight: "175", asks: 8)
    }

    /// 185x5 -> e1RM 215.8 -> 170.4 at 8 reps, x1.025 = 174.7 -> 175. The
    /// band's midpoint, 10 reps, would have given 165 on the note alone.
    func test_bandRow_lastSessionOutsideTheBand() throws {
        try assertBandRow(185, [5, 5, 5], lastAsked: 5, weight: "175", asks: 8)
    }

    func test_bandRow_kg() throws {
        try assertBandRow(80, [10, 10, 9], kg: true, weight: "80", asks: 10)
        try assertBandRow(80, [12, 12, 12], kg: true, weight: "82.5", asks: 8)
    }

    func test_askedReps_noBandIsTheTarget_andNoHistoryIsTheBottom() {
        let sets = [LoggedSet(num: 1, weight: "185", reps: "9", rpe: "", done: true)]
        XCTAssertEqual(ProgressionSuggestion.askedReps(targetReps: 5, repBand: nil, prevSets: sets,
                                                       unit: "lbs", previous: nil, adjustment: .neutral), 5)
        XCTAssertEqual(ProgressionSuggestion.askedReps(targetReps: 5, repBand: band, prevSets: [],
                                                       unit: "lbs", previous: nil, adjustment: .neutral), 8)
        // No saved session to read: the sets count as asked for the bottom.
        XCTAssertEqual(ProgressionSuggestion.askedReps(targetReps: 5, repBand: band, prevSets: sets,
                                                       unit: "lbs", previous: nil, adjustment: .neutral), 10)
    }

    // MARK: - Today tile and Log share one last-session lookup

    private func tileStore() -> SessionStore {
        SessionStore(defaults: UserDefaults(suiteName: "tile-\(UUID().uuidString)")!,
                     userDB: UserDatabase(path: ":memory:"))
    }

    private func loggedRow(_ ex: Exercise, rowId: String, weights: [Double], reps: [Int], asked: Int,
                           done: Bool = true, warmUp: Bool = false) -> LoggedExercise {
        var sets = zip(weights, reps).enumerated().map { i, wr in
            LoggedSet(num: i + 1, weight: LoadRule.format(wr.0), reps: "\(wr.1)", rpe: "", done: done)
        }
        if warmUp {
            sets.insert(LoggedSet(num: 0, weight: "45", reps: "10", rpe: "", done: done, setType: .warmup), at: 0)
        }
        return LoggedExercise(id: rowId, name: ex.name, type: nil, unit: "lbs", targetSets: 3, targetReps: asked,
                              rest: 120, sets: sets, prevSets: [])
    }

    private func savedWith(_ row: LoggedExercise, template: String, daysAgo: Double) -> SavedSession {
        let start = Date().addingTimeInterval(-daysAgo * 86_400)
        return SavedSession(templateId: template, name: "n", category: "c", startTime: start,
                            exercises: [row], feel: nil, note: nil,
                            endTime: start.addingTimeInterval(3_600), duration: 3_600)
    }

    private func todayTemplate(_ ex: Exercise, rowId: String, targetReps: Int, band: ClosedRange<Int>?) -> WorkoutTemplate {
        WorkoutTemplate(id: "today", name: "Today", category: "lift", exercises: [
            ExerciseTemplate(id: rowId, name: ex.name, type: nil, unit: "lbs", targetSets: 3,
                             targetReps: targetReps, rest: 120, repBand: band)
        ])
    }

    /// What the tile shows, what Log prefills and what its pill says.
    private func tileAndLog(_ store: SessionStore, _ tmpl: WorkoutTemplate)
        -> (tileLoad: String?, tileReps: Int, prefill: [String], logReps: Int, pill: String?) {
        let row = tmpl.exercises[0]
        let reps = store.askedReps(for: row, templateId: tmpl.id)
        let load = TodayScreen.loadText(for: row, templateId: tmpl.id, asked: reps, store: store)
        let logged = store.createSession(from: tmpl).exercises[0]
        let pill = ProgressionSuggestion.suggest(
            prevSets: logged.prevSets, targetReps: logged.targetReps, exerciseName: logged.name,
            unit: logged.unit, profile: store.historyProfile.profile(forExerciseNamed: logged.name),
            previous: store.previousSession(forExerciseNamed: logged.name, prevSets: logged.prevSets),
            repBand: logged.repBand)
        return (load, reps, logged.sets.map(\.weight), logged.targetReps, pill?.suggestedWeightString)
    }

    /// 185x8 maps to 175.8 at 10 reps. Two reps short steps down to 165; with
    /// no last session the same estimate steps up to 180.
    func test_tile_workoutReshuffled_agreesWithLog_plainRow() throws {
        let ex = try exercise(Lift.squat.catalogId)
        let store = tileStore()
        store.saveAll([
            savedWith(loggedRow(ex, rowId: "other", weights: [185, 185, 185], reps: [8, 8, 8], asked: 10),
                      template: "old", daysAgo: 3),
        ])
        let tmpl = todayTemplate(ex, rowId: "r", targetReps: 10, band: nil)
        let never = ProgressionSuggestion.suggest(
            prevSets: [], targetReps: 10, exerciseName: ex.name, unit: "lbs",
            profile: store.historyProfile.profile(forExerciseNamed: ex.name))
        let got = tileAndLog(store, tmpl)
        XCTAssertEqual(never?.suggestedWeightString, "180", "the never-logged path must give another load")
        XCTAssertEqual(got.tileLoad, "165 lbs · −20")
        XCTAssertEqual(got.tileReps, 10)
        XCTAssertEqual(got.logReps, 10)
        XCTAssertEqual(got.prefill.last, "185")
        XCTAssertEqual(got.pill, "165")
    }

    func test_tile_workoutReshuffled_agreesWithLog_bandRow() throws {
        let ex = try exercise(Lift.bench.catalogId)
        let store = tileStore()
        store.saveAll([
            savedWith(loggedRow(ex, rowId: "e", weights: [225, 225, 225], reps: [5, 5, 5], asked: 5),
                      template: "older", daysAgo: 60),
            savedWith(loggedRow(ex, rowId: "other", weights: [185, 185, 185], reps: [10, 10, 9], asked: 8),
                      template: "old", daysAgo: 3),
        ])
        let tmpl = todayTemplate(ex, rowId: "r", targetReps: 8, band: band)
        let never = ProgressionSuggestion.suggest(
            prevSets: [], targetReps: 8, exerciseName: ex.name, unit: "lbs",
            profile: store.historyProfile.profile(forExerciseNamed: ex.name), repBand: band)
        XCTAssertNotEqual(never?.suggestedWeightString, "185", "the never-logged path must differ")
        let got = tileAndLog(store, tmpl)
        XCTAssertEqual(got.tileReps, 10)
        XCTAssertEqual(got.logReps, 10)
        XCTAssertEqual(got.tileLoad, "185 lbs · hold")
        XCTAssertEqual(got.prefill, ["185", "185", "185"])
        XCTAssertEqual(got.pill, "185")
    }

    /// The day preview reads `askedReps`; both library saves store it.
    func test_pickedRowsUseReplacementIdentityAndUnits() throws {
        let loaded = try exercise(Lift.bench.catalogId)
        let bodyweight = try XCTUnwrap(CoachDatabase.shared.listExercises(search: "Plank").first {
            LoggedExercise.equipmentCategory(forPicked: $0) == .repsOnly
        })
        let first = ExerciseTemplate.picked(loaded)
        let replacement = ExerciseTemplate.picked(bodyweight, replacing: first)
        XCTAssertNotEqual(first.id, replacement.id)
        XCTAssertEqual(first.unit, "lbs")
        XCTAssertEqual(replacement.unit, LoggedExercise.bodyweightUnit)
        XCTAssertEqual(ExerciseTemplate.picked(bodyweight).unit, LoggedExercise.bodyweightUnit)
    }

    func test_libraryCopiesPreserveHoldLabelsAndSupersets() {
        let store = tileStore()
        let row = ExerciseTemplate(id: "hold", name: "Plank", type: nil, unit: "bw",
                                   targetSets: 3, targetReps: 8, rest: 90,
                                   supersetGroup: 2, repsLabel: "8s hold")
        let template = WorkoutTemplate(id: "test", name: "Test", category: "Custom", exercises: [row])
        for copy in [TodayScreen.libraryCopy(of: template, store: store),
                     DayWorkoutPreviewSheet.libraryCopy(of: template, store: store)] {
            XCTAssertEqual(copy.exercises.first?.supersetGroup, 2)
            XCTAssertEqual(copy.exercises.first?.reps, "8s hold")
            XCTAssertEqual(copy.toWorkoutTemplate().exercises.first?.repsLabel, "8s hold")
        }
    }

    func test_librarySave_bandRowKeepsAskedReps_writtenRowUnchanged() throws {
        let ex = try exercise(Lift.bench.catalogId)
        let store = tileStore()
        store.saveAll([
            savedWith(loggedRow(ex, rowId: "r", weights: [185, 185, 185], reps: [10, 10, 9], asked: 8),
                      template: "today", daysAgo: 3),
        ])
        for (rowBand, expected) in [(band, 10), (nil, 8)] as [(ClosedRange<Int>?, Int)] {
            let tmpl = todayTemplate(ex, rowId: "r", targetReps: 8, band: rowBand)
            XCTAssertEqual(store.askedReps(for: tmpl.exercises[0], templateId: tmpl.id), expected)
            for copy in [TodayScreen.libraryCopy(of: tmpl, store: store),
                         DayWorkoutPreviewSheet.libraryCopy(of: tmpl, store: store)] {
                XCTAssertEqual(copy.exercises.map(\.reps), ["\(expected)"])
                XCTAssertEqual(copy.exercises.map(\.sets), [3])
                XCTAssertEqual(copy.exercises.map(\.rest), ["120s"])
            }
        }
    }

    func test_tile_templateMatchBeatsNewerOtherTemplate() throws {
        let ex = try exercise(Lift.bench.catalogId)
        let store = tileStore()
        store.saveAll([
            savedWith(loggedRow(ex, rowId: "r", weights: [135, 135, 135], reps: [10, 10, 10], asked: 10),
                      template: "today", daysAgo: 10),
            savedWith(loggedRow(ex, rowId: "x", weights: [185, 185, 185], reps: [10, 10, 10], asked: 10),
                      template: "other", daysAgo: 2),
        ])
        let tmpl = todayTemplate(ex, rowId: "r", targetReps: 10, band: nil)
        XCTAssertEqual(store.lastLogged(for: tmpl.exercises[0], templateId: "today")?.exercise.sets.first?.weight, "135")
        let got = tileAndLog(store, tmpl)
        XCTAssertEqual(got.tileLoad, "170 lbs · +35")
        XCTAssertEqual(got.prefill.last, "135")
        XCTAssertEqual(got.pill, "170")
    }

    func test_lastLogged_cacheFollowsEveryWrite() throws {
        let ex = try exercise(Lift.bench.catalogId)
        let store = tileStore()
        let row = todayTemplate(ex, rowId: "r", targetReps: 10, band: nil).exercises[0]
        XCTAssertNil(store.lastLogged(for: row, templateId: "today"))
        XCTAssertNil(store.lastLogged(for: row, templateId: "today"), "a cached miss stays a miss")

        let first = savedWith(loggedRow(ex, rowId: "r", weights: [135], reps: [10], asked: 10),
                              template: "today", daysAgo: 5)
        store.updateSession(first)
        XCTAssertEqual(store.lastLogged(for: row, templateId: "today")?.exercise.sets.first?.weight, "135")

        let newer = savedWith(loggedRow(ex, rowId: "r", weights: [145], reps: [10], asked: 10),
                              template: "today", daysAgo: 1)
        store.updateSession(newer)
        XCTAssertEqual(store.lastLogged(for: row, templateId: "today")?.exercise.sets.first?.weight, "145")

        store.deleteSession(id: newer.startTime.timeIntervalSince1970)
        XCTAssertEqual(store.lastLogged(for: row, templateId: "today")?.exercise.sets.first?.weight, "135")

        store.clearSavedSessions()
        XCTAssertNil(store.lastLogged(for: row, templateId: "today"))
    }

    func test_tile_warmUpFirstRow_showsWorkingWeightLogPrefills() throws {
        let ex = try exercise(Lift.bench.catalogId)
        let store = tileStore()
        store.saveAll([
            savedWith(loggedRow(ex, rowId: "r", weights: [135, 135, 135], reps: [10, 10, 10], asked: 10,
                                done: false, warmUp: true),
                      template: "today", daysAgo: 3),
        ])
        let tmpl = todayTemplate(ex, rowId: "r", targetReps: 10, band: nil)
        let row = tmpl.exercises[0]
        let last = try XCTUnwrap(store.lastLogged(for: row, templateId: "today"))
        XCTAssertEqual(last.exercise.sets.first?.weight, "45")
        let suggestion = ProgressionSuggestion.suggest(
            prevSets: last.exercise.sets, targetReps: 10, exerciseName: ex.name, unit: "lbs",
            profile: store.historyProfile.profile(forExerciseNamed: ex.name), previous: last.previous)
        try XCTSkipIf(suggestion != nil, "suggest answers here, so the fallback is not reached")
        let got = tileAndLog(store, tmpl)
        XCTAssertEqual(got.tileLoad, "135 lbs")
        XCTAssertEqual(got.prefill.last, "135")
    }
}
