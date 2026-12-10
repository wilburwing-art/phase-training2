// StrengthFitRolloverTests.swift — the strength fit is written once a training
// week from the rollover refresh (user model 1.9).

import XCTest
@testable import PhaseTraining

final class StrengthFitRolloverTests: XCTestCase {

    private let day: TimeInterval = 86_400
    private var suites: [String] = []

    override func tearDown() {
        for s in suites { UserDefaults(suiteName: s)?.removePersistentDomain(forName: s) }
        suites = []
        super.tearDown()
    }

    private func freshDefaults() -> UserDefaults {
        let name = "StrengthFitRolloverTests-\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    /// Wednesday noon of the current training week.
    private var wednesday: Date {
        Calendar.current.date(byAdding: DateComponents(day: 2, hour: 12), to: Date().startOfTrainingWeek())!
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

    /// Two squat sessions a week (the week's Wednesday and Monday) for
    /// `weeks` weeks before `now`, newest first, 5 lb heavier each week.
    private func history(before now: Date, weeks: Int = 10) -> [SavedSession] {
        (1...weeks).flatMap { w -> [SavedSession] in
            let wed = now.addingTimeInterval(-Double(7 * w) * day)
            let weight = 300 - 5 * Double(w)
            return [saved(wed, weight: weight), saved(wed.addingTimeInterval(-2 * day), weight: weight - 10)]
        }
    }

    private func wiredStore(_ defaults: UserDefaults, sessions: SessionStore?) -> PlanStore {
        let plan = PlanStore(defaults: defaults, today: Date())
        plan.sessionStore = sessions
        plan.importedSetsProvider = { [] }
        plan.importedWorkoutsProvider = { [] }
        return plan
    }

    private func sessionStore(_ sessions: [SavedSession]) -> SessionStore {
        let store = SessionStore(defaults: freshDefaults(), userDB: UserDatabase(path: ":memory:"))
        store.savedSessions = sessions
        return store
    }

    func test_nilSessionStore_writesNothing() {
        let defaults = freshDefaults()
        wiredStore(defaults, sessions: nil).refreshStrengthFit(now: wednesday)
        XCTAssertNil(defaults.data(forKey: UserModelStore.fitKey))
        XCTAssertNil(UserModelStore(defaults: defaults).fit)
    }

    func test_wired_writesFitWithRangesContainingParams() throws {
        let defaults = freshDefaults()
        let now = wednesday
        wiredStore(defaults, sessions: sessionStore(history(before: now))).refreshStrengthFit(now: now)

        let fit = try XCTUnwrap(UserModelStore(defaults: defaults).fit)
        XCTAssertEqual(fit.fittedAt.timeIntervalSince1970, now.timeIntervalSince1970, accuracy: 1)
        XCTAssertTrue(fit.strengthIsLearned, "10 weeks at 2 sessions clears the gate")
        let params = try XCTUnwrap(fit.strength)
        let fitness = try XCTUnwrap(fit.strengthFitnessDaysRange)
        let fatigue = try XCTUnwrap(fit.strengthFatigueDaysRange)
        XCTAssertTrue(fitness.contains(params.fitnessDays), "\(params.fitnessDays) outside \(fitness)")
        XCTAssertTrue(fatigue.contains(params.fatigueDays), "\(params.fatigueDays) outside \(fatigue)")
        XCTAssertTrue(StrengthRateFit.fitnessDaysBounds.contains(params.fitnessDays))
        XCTAssertTrue(StrengthRateFit.fatigueDaysBounds.contains(params.fatigueDays))
    }

    func test_belowGate_stillWritesPrior() throws {
        let defaults = freshDefaults()
        let now = wednesday
        wiredStore(defaults, sessions: sessionStore(history(before: now, weeks: 2))).refreshStrengthFit(now: now)

        let fit = try XCTUnwrap(UserModelStore(defaults: defaults).fit)
        XCTAssertFalse(fit.strengthIsLearned)
        XCTAssertEqual(fit.strength, .prior)
        XCTAssertTrue(try XCTUnwrap(fit.strengthFitnessDaysRange).contains(FormParams.prior.fitnessDays))
        XCTAssertTrue(try XCTUnwrap(fit.strengthFatigueDaysRange).contains(FormParams.prior.fatigueDays))
    }

    func test_secondCallSameWeek_doesNotRefit_nextWeekDoes() throws {
        let defaults = freshDefaults()
        let now = wednesday
        let sessions = sessionStore(history(before: now, weeks: 2))
        let plan = wiredStore(defaults, sessions: sessions)
        plan.refreshStrengthFit(now: now)
        let first = try XCTUnwrap(UserModelStore(defaults: defaults).fit)
        XCTAssertFalse(first.strengthIsLearned)

        // Enough history to clear the gate arrives later the same week.
        sessions.savedSessions = history(before: now)
        let thursday = now.addingTimeInterval(day)
        plan.refreshStrengthFit(now: thursday)
        XCTAssertEqual(UserModelStore(defaults: defaults).fit, first, "same training week: no refit")

        let nextWeek = Calendar.current.date(byAdding: .day, value: 7, to: now)!
        plan.refreshStrengthFit(now: nextWeek)
        let second = try XCTUnwrap(UserModelStore(defaults: defaults).fit)
        XCTAssertEqual(second.fittedAt.timeIntervalSince1970, nextWeek.timeIntervalSince1970, accuracy: 1)
        XCTAssertTrue(second.strengthIsLearned, "the next week's refit reads the added history")
    }

    /// Top sets older than the load window would be fitted against days with
    /// no load; the fit must read only sets inside `FormModel.windowDays`.
    func test_setsOlderThanTheLoadWindow_doNotChangeTheFit() throws {
        let now = wednesday
        let recent = history(before: now)
        let old = (0..<6).map { i in
            saved(now.addingTimeInterval(-Double(FormModel.windowDays + 10 + 7 * i) * day), weight: 100 + 40 * Double(i))
        }

        let baseDefaults = freshDefaults()
        wiredStore(baseDefaults, sessions: sessionStore(recent)).refreshStrengthFit(now: now)
        let base = try XCTUnwrap(UserModelStore(defaults: baseDefaults).fit)

        let withOldDefaults = freshDefaults()
        wiredStore(withOldDefaults, sessions: sessionStore(recent + old)).refreshStrengthFit(now: now)
        let withOld = try XCTUnwrap(UserModelStore(defaults: withOldDefaults).fit)

        XCTAssertEqual(withOld, base)
    }

    func test_refreshForCurrentWeek_writesFit() throws {
        let defaults = freshDefaults()
        let today = Date()
        let plan = wiredStore(defaults, sessions: sessionStore(history(before: today)))
        var memory = TrainingMemory()
        memory.equipment = [.fullGym]
        memory.experience = .intermediate
        memory.sessionMinutes = 60
        memory.liftDaysPerWeek = 3
        memory.onboardedAt = today
        XCTAssertNil(UserModelStore(defaults: defaults).fit)

        plan.refreshForCurrentWeek(memory: memory, today: today)

        let fit = try XCTUnwrap(UserModelStore(defaults: defaults).fit, "the rollover refresh writes the fit")
        XCTAssertEqual(fit.fittedAt.timeIntervalSince1970, today.timeIntervalSince1970, accuracy: 1)
        XCTAssertNotNil(fit.strengthFitnessDaysRange)
    }
}
