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
                      file: StaticString = #filePath, line: UInt = #line) throws -> (note: String?, pill: String?) {
        let ex = try exercise(exerciseId ?? lift.catalogId)
        let unit = kg ? "kg" : "lbs"
        let sessions = history.map { saved($0, name: ex.name, unit: unit) }

        var memory = TrainingMemory()
        memory.usesImperial = !kg
        let ctx = GeneratorContext.from(sessions: sessions, soreness: [], feedback: [],
                                        importedSets: imported, now: now)
        let hint = WorkoutGenerator.progressiveOverloadHint(for: ex, context: ctx, memory: memory,
                                                            prescribedReps: "\(today)")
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
            previous: newest.map { .init(targetReps: newestEx!.targetReps, date: $0.startTime) })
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
                        unit: String = "lb") -> LoadRule.Target? {
        LoadRule.target(prior: prior, last: last, adjustment: adj, targetReps: reps,
                        exerciseName: name, typicalStepLb: step, unit: unit)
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
}
