// UserModelCorrectionTests.swift — user model 4.4: "That week was off".
//
// A correction drops its days from the strength fit, the adherence model and
// the lift trend; PlanStore stores and deletes corrections and forces a
// strength refit in the same training week; the belief page lists them
// newest first.

import XCTest
@testable import PhaseTraining

@MainActor
final class UserModelCorrectionTests: XCTestCase {

    private let day: TimeInterval = 86_400
    private let cal = Calendar.current
    private var suites: [String] = []

    override func tearDown() {
        for s in suites { UserDefaults(suiteName: s)?.removePersistentDomain(forName: s) }
        suites = []
        super.tearDown()
    }

    private func freshDefaults() -> UserDefaults {
        let name = "UserModelCorrectionTests-\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    /// Monday 2026-10-05, 12:00 local, plus `offset` days.
    private func at(_ offset: Int) -> Date {
        let monday = cal.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: 12))!
        return cal.date(byAdding: .day, value: offset, to: monday)!
    }

    /// A store holding one correction over `start...end`.
    private func correctionStore(excluding start: Date, _ end: Date) -> UserModelStore {
        let store = UserModelStore(defaults: freshDefaults())
        store.corrections = [ModelCorrection(start: start, end: end, reason: .illness)]
        return store
    }

    // MARK: - Strength fit

    /// Ten weeks of Mon bench, Wed squat, Fri deadlift, each heavier every
    /// week. Week `bad` logs every top set 25% low; `dropped` weeks are left out.
    private func liftHistory(bad: Int? = nil, dropped: Set<Int> = []) -> (sets: [LoadSet], events: [QualityLoadEvent]) {
        let schedule: [(offset: Int, exercise: String, base: Double)] =
            [(0, "Bench Press", 185), (2, "Back Squat", 275), (4, "Deadlift", 335)]
        var sets: [LoadSet] = []
        var events: [QualityLoadEvent] = []
        for w in 0..<10 {
            for slot in schedule {
                let date = at(-70 + w * 7 + slot.offset)
                events.append(QualityLoadEvent(date: date, minutes: [.strength: 60, .tissue: 30]))
                guard !dropped.contains(w) else { continue }
                let weight = (slot.base + 5 * Double(w)) * (w == bad ? 0.75 : 1)
                sets.append(LoadSet(date: date, exercise: slot.exercise, weight: weight, reps: 5))
            }
        }
        return (sets, events)
    }

    func test_strength_plantedBadWeekMovesTheFit_correctionRestoresCleanObservations() {
        let clean = liftHistory()
        let planted = liftHistory(bad: 6)
        let cleanObs = StrengthRateFit.weeklyTopSets(sets: clean.sets, calendar: cal)
        let plantedObs = StrengthRateFit.weeklyTopSets(sets: planted.sets, calendar: cal)
        let cleanFit = StrengthRateFit.fit(sets: clean.sets, loadEvents: clean.events, calendar: cal)
        let plantedFit = StrengthRateFit.fit(sets: planted.sets, loadEvents: planted.events, calendar: cal)
        XCTAssertTrue(plantedObs != cleanObs || plantedFit.params != cleanFit.params,
                      "a 25% low week moves the fit")

        let store = correctionStore(excluding: at(-70 + 6 * 7), at(-70 + 6 * 7 + 6))
        let corrected = StrengthRateFit.weeklyTopSets(sets: planted.sets, isExcluded: { store.isExcluded($0) },
                                                      calendar: cal)
        let withoutWeek = liftHistory(dropped: [6])
        XCTAssertEqual(corrected, StrengthRateFit.weeklyTopSets(sets: withoutWeek.sets, calendar: cal))
        XCTAssertEqual(corrected.count, cleanObs.count - 3, "the week's three top sets drop out")

        let correctedFit = StrengthRateFit.fit(sets: planted.sets, loadEvents: planted.events,
                                               isExcluded: { store.isExcluded($0) }, calendar: cal)
        XCTAssertEqual(correctedFit,
                       StrengthRateFit.fit(sets: withoutWeek.sets, loadEvents: withoutWeek.events, calendar: cal))
        XCTAssertTrue(StrengthRateFit.fitnessDaysBounds.contains(correctedFit.params.fitnessDays))
        XCTAssertTrue(StrengthRateFit.fatigueDaysBounds.contains(correctedFit.params.fatigueDays))
    }

    // MARK: - Adherence

    private func outcome(_ date: Date) -> DayOutcome {
        let d = cal.startOfDay(for: date)
        return DayOutcome(sessionId: Double.random(in: 0...1e9), date: d.addingTimeInterval(18 * 3_600),
                          kind: .asPlanned, plannedDayKind: .lift, plannedTitle: nil, plannedRoutineId: nil,
                          plannedExercises: [], plannedWorkingSets: 0, plannedMinutes: 60,
                          targetMinutes: nil, loggedTemplateId: "", loggedTitle: "",
                          loggedExercises: [], completedWorkingSets: 0, durationMinutes: 0, swaps: [],
                          dropped: [], added: [], recordedAt: d.addingTimeInterval(20 * 3_600))
    }

    private func miss(_ date: Date) -> MissedWorkoutEntry {
        let d = cal.startOfDay(for: date)
        return MissedWorkoutEntry(date: d, plannedKind: .lift, plannedTitle: nil, resolution: .dropped,
                                  loggedAt: d.addingTimeInterval(30 * 3_600))
    }

    private func adherence(_ outcomes: [DayOutcome], _ missed: [MissedWorkoutEntry],
                           isExcluded: @escaping (Date) -> Bool = { _ in false }) -> AdherenceModel {
        AdherenceModel(history: SessionLikelihoodEngine.History(outcomes: outcomes, missed: missed, sessionStarts: []),
                       isExcluded: isExcluded, snapshots: [], sessions: [], defaultMinutes: 60,
                       now: at(0), calendar: cal)
    }

    /// Mon, Wed, Fri of the eight weeks before `at(0)`, all kept, except
    /// week `skipping` (weeks back), which has no outcomes.
    private func keptDays(skipping: Int? = nil) -> [DayOutcome] {
        (1...8).filter { $0 != skipping }.flatMap { w in [0, 2, 4].map { outcome(at(-7 * w + $0)) } }
    }

    func test_adherence_missedRunLowersRate_correctionRestoresCleanRate() {
        let kept = keptDays(skipping: 3)
        let clean = adherence(kept, [])
        // A sick week three weeks back: Mon, Wed and Fri planned and missed.
        let sickDays = [0, 2, 4].map { at(-21 + $0) }
        let sick = adherence(kept, sickDays.map(miss))
        XCTAssertLessThan(sick.pooled.rate, clean.pooled.rate)
        XCTAssertEqual(sick.pooled.missed, 3)

        let store = correctionStore(excluding: at(-21), at(-15))
        let corrected = adherence(kept, sickDays.map(miss), isExcluded: { store.isExcluded($0) })
        XCTAssertEqual(corrected.pooled, clean.pooled)
        XCTAssertEqual(corrected.pooled.samples, sick.pooled.samples - 3)
        XCTAssertEqual(corrected.weekdays, clean.weekdays)
        XCTAssertEqual(corrected.slots, clean.slots)
    }

    func test_adherence_excludedKeptDayCountsAsNeither() {
        let store = correctionStore(excluding: at(-7), at(-7))
        let corrected = adherence(keptDays(), [], isExcluded: { store.isExcluded($0) })
        XCTAssertEqual(corrected.pooled.happened, keptDays().count - 1)
        XCTAssertEqual(corrected.pooled.missed, 0)
    }

    // MARK: - Lift trend

    func test_liftTrend_plantedLowPointMovesPrediction_correctionRestoresClean() throws {
        func sets(low: Bool) -> [LoadSet] {
            (1...10).map { w in
                let weight = (200 + 5 * Double(w)) * (low && w == 7 ? 0.75 : 1)
                return LoadSet(date: at(-77 + 7 * w), exercise: "Back Squat", weight: weight, reps: 5)
            }
        }
        let predictAt = at(0)
        let clean = try XCTUnwrap(LiftTrend(sets: sets(low: false), calendar: cal).predict(lift: .squat, at: predictAt))
        let planted = try XCTUnwrap(LiftTrend(sets: sets(low: true), calendar: cal).predict(lift: .squat, at: predictAt))
        XCTAssertNotEqual(planted.mid, clean.mid, accuracy: 1e-6)

        let lowDay = at(-77 + 49)
        let store = correctionStore(excluding: lowDay, lowDay)
        let corrected = try XCTUnwrap(LiftTrend(sets: sets(low: true), isExcluded: { store.isExcluded($0) },
                                                calendar: cal).predict(lift: .squat, at: predictAt))
        let withoutPoint = sets(low: false).filter { !cal.isDate($0.date, inSameDayAs: lowDay) }
        let expected = try XCTUnwrap(LiftTrend(sets: withoutPoint, calendar: cal).predict(lift: .squat, at: predictAt))
        XCTAssertEqual(corrected, expected)
        XCTAssertEqual(corrected.mid, clean.mid, accuracy: 1.0, "a clean linear history predicts the same line")
    }

    // MARK: - PlanStore

    /// Wednesday noon of the current training week.
    private var wednesday: Date {
        cal.date(byAdding: DateComponents(day: 2, hour: 12), to: Date().startOfTrainingWeek())!
    }

    private func saved(_ start: Date, weight: Double) -> SavedSession {
        let ex = LoggedExercise(id: "gex-a", name: "Barbell Back Squat", type: nil, unit: "lbs", targetSets: 3,
                                targetReps: 5, rest: 120,
                                sets: (1...3).map { LoggedSet(num: $0, weight: String(weight), reps: "5", rpe: "",
                                                              done: true) },
                                prevSets: [])
        return SavedSession(templateId: "gen-x", name: "Lower", category: "Generated", startTime: start,
                            exercises: [ex], feel: nil, note: nil, endTime: start.addingTimeInterval(3600),
                            duration: 3600)
    }

    private func wiredStore(_ defaults: UserDefaults, before now: Date) -> PlanStore {
        let sessions = SessionStore(defaults: freshDefaults(), userDB: UserDatabase(path: ":memory:"))
        sessions.savedSessions = (1...10).flatMap { w -> [SavedSession] in
            let wed = now.addingTimeInterval(-Double(7 * w) * day)
            let weight = 300 - 5 * Double(w)
            return [saved(wed, weight: weight), saved(wed.addingTimeInterval(-2 * day), weight: weight - 10)]
        }
        let plan = PlanStore(defaults: defaults, today: Date())
        plan.sessionStore = sessions
        plan.importedSetsProvider = { [] }
        plan.importedWorkoutsProvider = { [] }
        return plan
    }

    func test_store_addPersistsInOrder_removeDeletes() async throws {
        let defaults = freshDefaults()
        let now = wednesday
        let plan = wiredStore(defaults, before: now)
        let later = now.addingTimeInterval(-7 * day)
        let earlier = now.addingTimeInterval(-13 * day)

        plan.addCorrection(start: later, end: earlier, reason: .travel, now: now)
        await plan.strengthFitTask?.value
        let stored = try XCTUnwrap(UserModelStore(defaults: defaults).corrections.first)
        XCTAssertEqual(UserModelStore(defaults: defaults).corrections.count, 1)
        XCTAssertEqual(stored.start, earlier, "a reversed range is stored in order")
        XCTAssertEqual(stored.end, later)
        XCTAssertEqual(stored.reason, .travel)
        XCTAssertTrue(UserModelStore(defaults: defaults).isExcluded(now.addingTimeInterval(-10 * day)))

        plan.removeCorrection(id: stored.id, now: now)
        await plan.strengthFitTask?.value
        XCTAssertTrue(UserModelStore(defaults: defaults).corrections.isEmpty)
        XCTAssertNil(defaults.data(forKey: UserModelStore.correctionsKey))
    }

    func test_store_correctionForcesRefitInTheSameTrainingWeek() async throws {
        let defaults = freshDefaults()
        let now = wednesday
        let plan = wiredStore(defaults, before: now)
        plan.refreshStrengthFit(now: now)
        await plan.strengthFitTask?.value
        XCTAssertEqual(try XCTUnwrap(UserModelStore(defaults: defaults).fit).fittedAt.timeIntervalSince1970,
                       now.timeIntervalSince1970, accuracy: 1)

        let thursday = now.addingTimeInterval(day)
        plan.addCorrection(start: now.addingTimeInterval(-14 * day), end: now.addingTimeInterval(-8 * day),
                           reason: .illness, now: thursday)
        await plan.strengthFitTask?.value
        XCTAssertEqual(try XCTUnwrap(UserModelStore(defaults: defaults).fit).fittedAt.timeIntervalSince1970,
                       thursday.timeIntervalSince1970, accuracy: 1, "a correction refits within the week")

        let friday = thursday.addingTimeInterval(day)
        plan.removeCorrection(id: try XCTUnwrap(UserModelStore(defaults: defaults).corrections.first).id,
                              now: friday)
        await plan.strengthFitTask?.value
        XCTAssertEqual(try XCTUnwrap(UserModelStore(defaults: defaults).fit).fittedAt.timeIntervalSince1970,
                       friday.timeIntervalSince1970, accuracy: 1, "a deletion refits within the week")
    }

    func test_store_forcedRefitCancelsTheInFlightFit() async throws {
        let defaults = freshDefaults()
        let now = wednesday
        let plan = wiredStore(defaults, before: now)
        plan.refreshStrengthFit(now: now)
        let stale = try XCTUnwrap(plan.strengthFitTask)

        let thursday = now.addingTimeInterval(day)
        plan.addCorrection(start: now.addingTimeInterval(-14 * day), end: now.addingTimeInterval(-8 * day),
                           reason: .injury, now: thursday)
        await plan.strengthFitTask?.value
        await stale.value
        XCTAssertEqual(try XCTUnwrap(UserModelStore(defaults: defaults).fit).fittedAt.timeIntervalSince1970,
                       thursday.timeIntervalSince1970, accuracy: 1, "the cancelled fit never writes")
        XCTAssertNil(plan.strengthFitTask)
    }

    // MARK: - Lift-trend rescore (4.8)

    func test_reopen_clearsOnlyPickedScoredPredictions() {
        let scoredA = FrozenLiftPrediction(lift: .squat, frozenAt: at(0), mid: 300, low: 290, high: 310,
                                           lastValue: 295, actual: 280, scoredAt: at(2))
        let scoredB = FrozenLiftPrediction(lift: .bench, frozenAt: at(0), mid: 200, low: 190, high: 210,
                                           lastValue: 195, actual: 205, scoredAt: at(4))
        let open = FrozenLiftPrediction(lift: .deadlift, frozenAt: at(0), mid: 400, low: 390, high: 410,
                                        lastValue: 395)
        let all = LiftTrendPredictions.reopen([scoredA, scoredB, open]) { _ in true }
        XCTAssertNil(all[0].actual)
        XCTAssertNil(all[0].scoredAt)
        XCTAssertNil(all[1].actual)
        XCTAssertEqual(all[2], open, "an open prediction is returned unchanged")
        let picked = LiftTrendPredictions.reopen([scoredA, scoredB]) { $0.lift == .bench }
        XCTAssertEqual(picked[0], scoredA, "an unpicked scored prediction keeps its score")
        XCTAssertNil(picked[1].actual)
    }

    /// A squat prediction frozen Tuesday three weeks back scores on Wednesday
    /// (285 lb). Correcting that Wednesday rescores it on the next clean
    /// squat, Monday two weeks back (280 lb); deleting the correction puts the
    /// Wednesday score back.
    func test_store_correctionRescoresAPredictionScoredOnACoveredDay() async throws {
        let defaults = freshDefaults()
        let now = wednesday
        let plan = wiredStore(defaults, before: now)
        let wed3 = now.addingTimeInterval(-21 * day)
        let mon2 = now.addingTimeInterval(-16 * day)
        let store = UserModelStore(defaults: defaults)
        store.predictions = [FrozenLiftPrediction(lift: .squat, frozenAt: now.addingTimeInterval(-22 * day),
                                                  mid: 300, low: 290, high: 310, lastValue: 280)]
        plan.refreshLiftTrendPredictions(now: now, freeze: false)
        let first = try XCTUnwrap(UserModelStore(defaults: defaults).predictions.first)
        XCTAssertEqual(try XCTUnwrap(first.scoredAt).timeIntervalSince1970, wed3.timeIntervalSince1970, accuracy: 1)
        let firstActual = try XCTUnwrap(first.actual)

        plan.addCorrection(start: wed3, end: wed3, reason: .loggingError, now: now)
        await plan.strengthFitTask?.value
        let rescored = try XCTUnwrap(UserModelStore(defaults: defaults).predictions.first)
        XCTAssertEqual(try XCTUnwrap(rescored.scoredAt).timeIntervalSince1970, mon2.timeIntervalSince1970,
                       accuracy: 1, "rescored on the next clean set")
        XCTAssertLessThan(try XCTUnwrap(rescored.actual), firstActual, "280 lb scores below 285 lb")
        XCTAssertEqual(rescored.id, first.id)

        let id = try XCTUnwrap(UserModelStore(defaults: defaults).corrections.first).id
        plan.removeCorrection(id: id, now: now)
        await plan.strengthFitTask?.value
        let restored = try XCTUnwrap(UserModelStore(defaults: defaults).predictions.first)
        XCTAssertEqual(try XCTUnwrap(restored.scoredAt).timeIntervalSince1970, wed3.timeIntervalSince1970,
                       accuracy: 1, "a deleted correction rescores against the day it hid")
        XCTAssertEqual(restored.actual, firstActual)
    }

    /// A correction outside a prediction's scoring window leaves its score alone.
    func test_store_correctionElsewhereKeepsTheScore() async throws {
        let defaults = freshDefaults()
        let now = wednesday
        let plan = wiredStore(defaults, before: now)
        let store = UserModelStore(defaults: defaults)
        store.predictions = [FrozenLiftPrediction(lift: .squat, frozenAt: now.addingTimeInterval(-22 * day),
                                                  mid: 300, low: 290, high: 310, lastValue: 280)]
        plan.refreshLiftTrendPredictions(now: now, freeze: false)
        let first = try XCTUnwrap(UserModelStore(defaults: defaults).predictions.first)

        plan.addCorrection(start: now.addingTimeInterval(-9 * day), end: now.addingTimeInterval(-7 * day),
                           reason: .travel, now: now)
        await plan.strengthFitTask?.value
        XCTAssertEqual(UserModelStore(defaults: defaults).predictions.first, first)
        let id = try XCTUnwrap(UserModelStore(defaults: defaults).corrections.first).id
        plan.removeCorrection(id: id, now: now)
        await plan.strengthFitTask?.value
        XCTAssertEqual(UserModelStore(defaults: defaults).predictions.first, first)
    }

    // MARK: - Belief page

    func test_beliefModel_listsCorrectionsNewestFirst() {
        let a = ModelCorrection(start: at(-40), end: at(-34), reason: .illness)
        let b = ModelCorrection(start: at(-10), end: at(-8), reason: .travel)
        let c = ModelCorrection(start: at(-25), end: at(-20), reason: .loggingError)
        let model = BeliefScreenModel(loadEvents: [], fit: nil, observations: 0, qualifyingWeeks: 0,
                                      adherence: adherence([], []), now: at(0), calendar: cal,
                                      corrections: [a, b, c])
        XCTAssertEqual(model.corrections, [b, c, a])
        XCTAssertTrue(BeliefScreenModel(loadEvents: [], fit: nil, observations: 0, qualifyingWeeks: 0,
                                        adherence: adherence([], []), now: at(0), calendar: cal)
            .corrections.isEmpty)
    }

    func test_reasonLabels() {
        XCTAssertEqual(CorrectionReason.allCases.map(\.label), ["Illness", "Injury", "Travel", "Logging error"])
    }
}
