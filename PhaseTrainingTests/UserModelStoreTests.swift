import XCTest
@testable import PhaseTraining

/// User model 1.3: the four user-model keys persist, ride in the backup
/// envelope from schema 4, restore destructively, and leave on erase.
@MainActor
final class UserModelStoreTests: XCTestCase {

    private func freshDefaults(_ tag: String = #function) -> UserDefaults {
        let suite = "UserModelStoreTests.\(tag).\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    private let day: TimeInterval = 86_400
    private var t0: Date { Date(timeIntervalSince1970: 1_780_000_000) }

    private func fill(_ store: UserModelStore) {
        store.fit = UserModelFit(fittedAt: t0,
                                 strength: FormParams(fitnessDays: 30, fatigueDays: 5, gain: 2.5),
                                 strengthIsLearned: true,
                                 strengthFitnessDaysRange: 22...41,
                                 strengthFatigueDaysRange: 3.5...7)
        store.corrections = [ModelCorrection(start: t0, end: t0.addingTimeInterval(6 * day), reason: .illness)]
        store.predictions = [FrozenLiftPrediction(lift: .squat, frozenAt: t0, mid: 140, low: 132,
                                                  high: 148, lastValue: 137.5)]
        store.testResults = [TestResult(lift: .bench, date: t0, weight: 100, reps: 3, e1RM: 110)]
    }

    // MARK: - Store

    func test_store_roundTripsEachKey() {
        let defaults = freshDefaults()
        let store = UserModelStore(defaults: defaults)
        XCTAssertNil(store.fit)
        XCTAssertTrue(store.corrections.isEmpty)
        fill(store)

        let reread = UserModelStore(defaults: defaults)
        XCTAssertEqual(reread.fit, store.fit)
        XCTAssertEqual(reread.fit?.strength?.fitnessDays, 30)
        XCTAssertEqual(reread.corrections.first?.reason, .illness)
        XCTAssertEqual(reread.predictions.first?.lift, .squat)
        XCTAssertEqual(reread.testResults.first?.e1RM, 110)
        for key in UserModelStore.keys { XCTAssertNotNil(defaults.object(forKey: key), key) }

        reread.corrections = []
        XCTAssertNil(defaults.object(forKey: UserModelStore.correctionsKey),
                     "an emptied list removes its key")
    }

    func test_fit_rangesRoundTrip_andPre19PayloadDecodesWithNilRanges() throws {
        let defaults = freshDefaults()
        let store = UserModelStore(defaults: defaults)
        fill(store)
        XCTAssertEqual(UserModelStore(defaults: defaults).fit?.strengthFitnessDaysRange, 22...41)
        XCTAssertEqual(UserModelStore(defaults: defaults).fit?.strengthFatigueDaysRange, 3.5...7)

        let pre19 = """
        {"fittedAt":1780000000,"strength":{"fitnessDays":30,"fatigueDays":5,"gain":2.5},
         "strengthIsLearned":true}
        """
        defaults.set(Data(pre19.utf8), forKey: UserModelStore.fitKey)
        let fit = try XCTUnwrap(UserModelStore(defaults: defaults).fit, "a pre-1.9 fit must still decode")
        XCTAssertEqual(fit.strength?.fitnessDays, 30)
        XCTAssertTrue(fit.strengthIsLearned)
        XCTAssertNil(fit.strengthFitnessDaysRange)
        XCTAssertNil(fit.strengthFatigueDaysRange)
    }

    func test_correction_coversWholeDaysAtBothEnds() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let start = cal.startOfDay(for: t0).addingTimeInterval(15 * 3600)
        let store = UserModelStore(defaults: freshDefaults())
        store.corrections = [ModelCorrection(start: start, end: start.addingTimeInterval(2 * day),
                                             reason: .travel)]
        XCTAssertTrue(store.isExcluded(cal.startOfDay(for: start), calendar: cal))
        XCTAssertTrue(store.isExcluded(cal.startOfDay(for: start).addingTimeInterval(3 * day - 1), calendar: cal))
        XCTAssertFalse(store.isExcluded(cal.startOfDay(for: start).addingTimeInterval(-1), calendar: cal))
        XCTAssertFalse(store.isExcluded(cal.startOfDay(for: start).addingTimeInterval(3 * day), calendar: cal))
    }

    // MARK: - Backup

    func test_v3Envelope_decodesWithEmptyUserModel() throws {
        let v3 = """
        {"schemaVersion":3,"exportedAt":0,"savedSessions":[],"customRoutines":[],
         "reminderEnabled":false,"userExercises":[]}
        """
        let decoded = try BackupManager.decode(Data(v3.utf8))
        XCTAssertEqual(decoded.schemaVersion, 3)
        XCTAssertNil(decoded.userModelFit)
        XCTAssertTrue(decoded.modelCorrections.isEmpty)
        XCTAssertTrue(decoded.liftTrendPredictions.isEmpty)
        XCTAssertTrue(decoded.testResults.isEmpty)
    }

    func test_backupRoundTrip_carriesAllFour() throws {
        let source = freshDefaults("source")
        fill(UserModelStore(defaults: source))
        let envelope = BackupManager.snapshot(defaults: source, userDB: UserDatabase(path: ":memory:"))
        XCTAssertEqual(envelope.schemaVersion, 4)
        let decoded = try BackupManager.decode(try BackupManager.encode(envelope))

        let target = freshDefaults("target")
        try BackupManager.restore(decoded, into: target, userDB: UserDatabase(path: ":memory:"))
        let restored = UserModelStore(defaults: target)
        let original = UserModelStore(defaults: source)
        XCTAssertEqual(restored.fit, original.fit)
        XCTAssertEqual(restored.corrections, original.corrections)
        XCTAssertEqual(restored.predictions, original.predictions)
        XCTAssertEqual(restored.testResults, original.testResults)
    }

    func test_restoringV3File_clearsUserModel() throws {
        let target = freshDefaults()
        fill(UserModelStore(defaults: target))
        let v3 = """
        {"schemaVersion":3,"exportedAt":0,"savedSessions":[],"customRoutines":[],"reminderEnabled":false}
        """
        try BackupManager.restore(try BackupManager.decode(Data(v3.utf8)), into: target,
                                  userDB: UserDatabase(path: ":memory:"))
        for key in UserModelStore.keys {
            XCTAssertNil(target.object(forKey: key), "\(key) survived a destructive restore")
        }
    }

    // MARK: - Erase

    func test_eraseAllData_clearsAllFour() {
        let d = freshDefaults()
        let db = UserDatabase(path: ":memory:")
        fill(UserModelStore(defaults: d))
        for key in UserModelStore.keys { XCTAssertNotNil(d.object(forKey: key), key) }

        BackupCoordinator().eraseAllData(store: MemoryStore(defaults: d),
                                         planStore: PlanStore(defaults: d, today: Date()),
                                         sessionStore: SessionStore(defaults: d, userDB: db),
                                         customStore: CustomRoutineStore(defaults: d, userDB: db),
                                         sportLogStore: SportLogStore(defaults: d),
                                         recentPicks: RecentPicksStore(defaults: d),
                                         conversation: CoachConversationStore(defaults: d),
                                         activityDetection: ActivityDetectionStore(defaults: d),
                                         defaults: d, userDB: db)

        for key in UserModelStore.keys { XCTAssertNil(d.object(forKey: key), "\(key) survived erase") }
        let store = UserModelStore(defaults: d)
        XCTAssertNil(store.fit)
        XCTAssertTrue(store.corrections.isEmpty && store.predictions.isEmpty && store.testResults.isEmpty)
    }
}
