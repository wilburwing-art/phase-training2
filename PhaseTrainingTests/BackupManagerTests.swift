import XCTest
@testable import PhaseTraining

final class BackupManagerTests: XCTestCase {

    private func freshDefaults(_ suite: String = #function) -> UserDefaults {
        let d = UserDefaults(suiteName: "BackupManagerTests.\(suite)")!
        d.removePersistentDomain(forName: "BackupManagerTests.\(suite)")
        return d
    }

    // MARK: - Round-trip

    func test_emptyDefaults_roundTripCleanly() throws {
        let defaults = freshDefaults()
        let envelope = BackupManager.snapshot(defaults: defaults)
        let data = try BackupManager.encode(envelope)
        let decoded = try BackupManager.decode(data)
        XCTAssertEqual(decoded.schemaVersion, BackupEnvelope.currentSchemaVersion)
        XCTAssertNil(decoded.memory)
        XCTAssertTrue(decoded.savedSessions.isEmpty)
        XCTAssertTrue(decoded.customRoutines.isEmpty)
        XCTAssertNil(decoded.plan)
        XCTAssertNil(decoded.overrides)
        XCTAssertFalse(decoded.reminderEnabled)
    }

    /// 11c 2.5: a routine with exercise rows survives snapshot, encode,
    /// decode and restore with its rows in position order and every
    /// prescription field (nil included) intact.
    func test_customRoutineExercises_roundTripThroughBackup() throws {
        let originalDB = UserDatabase(path: ":memory:")
        let restoredDB = UserDatabase(path: ":memory:")
        let created = Date(timeIntervalSince1970: 1_780_000_000)
        originalDB.save(CustomRoutine(id: "r-full", name: "Garage Pull", exercises: [
            CustomRoutineExercise(id: "e1", exerciseId: 202, name: "Curl", position: 1,
                                  sets: nil, reps: nil, rest: nil, notes: "slow eccentric"),
            CustomRoutineExercise(id: "e0", exerciseId: 101, name: "Row", position: 0,
                                  sets: 4, reps: "6-8", rest: "2 min", notes: nil),
        ], createdAt: created))

        let envelope = BackupManager.snapshot(defaults: freshDefaults("original"), userDB: originalDB)
        let decoded = try BackupManager.decode(try BackupManager.encode(envelope))
        try BackupManager.restore(decoded, into: freshDefaults("restored"), userDB: restoredDB)

        let got = try XCTUnwrap(restoredDB.routine(id: "r-full"))
        XCTAssertEqual(got.name, "Garage Pull")
        XCTAssertEqual(got.createdAt, created)
        XCTAssertEqual(got.exercises.map(\.id), ["e0", "e1"])
        XCTAssertEqual(got.exercises.map(\.exerciseId), [101, 202])
        XCTAssertEqual(got.exercises[0].sets, 4)
        XCTAssertEqual(got.exercises[0].reps, "6-8")
        XCTAssertEqual(got.exercises[0].rest, "2 min")
        XCTAssertNil(got.exercises[0].notes)
        XCTAssertNil(got.exercises[1].sets)
        XCTAssertNil(got.exercises[1].reps)
        XCTAssertNil(got.exercises[1].rest)
        XCTAssertEqual(got.exercises[1].notes, "slow eccentric")
    }

    /// 11c 3.9: superset groups on saved-workout rows survive snapshot,
    /// encode, decode and restore.
    func test_customRoutineSupersetGroups_roundTripThroughBackup() throws {
        let originalDB = UserDatabase(path: ":memory:")
        let restoredDB = UserDatabase(path: ":memory:")
        originalDB.save(CustomRoutine(id: "r-ss", name: "Pair Day", exercises: [
            CustomRoutineExercise(id: "e0", exerciseId: 101, name: "Row", position: 0,
                                  sets: 3, reps: "8", rest: nil, notes: nil, supersetGroup: 1),
            CustomRoutineExercise(id: "e1", exerciseId: 202, name: "Press", position: 1,
                                  sets: 3, reps: "8", rest: "90", notes: nil, supersetGroup: 1),
            CustomRoutineExercise(id: "e2", exerciseId: 303, name: "Plank", position: 2,
                                  sets: 2, reps: "30s", rest: nil, notes: nil, supersetGroup: nil),
        ], createdAt: Date(timeIntervalSince1970: 1_780_000_000)))

        let envelope = BackupManager.snapshot(defaults: freshDefaults("original"), userDB: originalDB)
        let decoded = try BackupManager.decode(try BackupManager.encode(envelope))
        try BackupManager.restore(decoded, into: freshDefaults("restored"), userDB: restoredDB)

        let got = try XCTUnwrap(restoredDB.routine(id: "r-ss"))
        XCTAssertEqual(got.exercises.map(\.supersetGroup), [1, 1, nil])
    }

    func test_fullDataRoundTrip_preservesEverything() throws {
        let original = freshDefaults("original")
        // Customs + saved sessions live in user.db. Each world (original vs.
        // restored) gets its own isolated in-memory UserDatabase that's
        // threaded through both the stores AND BackupManager so snapshot /
        // restore see the same data the stores wrote.
        let originalDB = UserDatabase(path: ":memory:")
        let restoredDB = UserDatabase(path: ":memory:")

        // Populate every store
        let memoryStore = MemoryStore(defaults: original)
        memoryStore.update { mem in
            mem.experience = .advanced
            mem.age = 28
            // Deliberately NOT the default ([.fullGym]) — a fixture equal to the
            // default can't tell a real restore apart from a fresh memory, so the
            // assertion below would pass on a restore that silently did nothing.
            mem.equipment = [.dumbbells, .pullUpBar]
            mem.seasonMonthsBySport = [Sport(slug: "skiing", name: "Skiing"): SeasonMonths(startMonth: 12, endMonth: 3)]
            mem.focusByPhase = [.offSeason: .strength]
        }
        memoryStore.completeOnboarding()

        let sessionStore = SessionStore(defaults: original, userDB: originalDB)
        let active = ActiveSession(
            templateId: "t1", name: "Push", category: "cat",
            startTime: Date(),
            exercises: [],
            feel: nil, note: nil
        )
        sessionStore.saveActive(active)
        let dropSession = SavedSession(
            templateId: "t2", name: "Bench", category: "cat",
            startTime: Date(timeIntervalSince1970: 1_780_000_000),
            exercises: [LoggedExercise(
                id: "bench", name: "Bench Press", type: nil, unit: "lbs", targetSets: 2, targetReps: 5, rest: 90,
                sets: [LoggedSet(num: 1, weight: "135", reps: "5", rpe: "", done: true),
                       LoggedSet(num: 2, weight: "100", reps: "10", rpe: "", done: true, setType: .drop)],
                prevSets: [])],
            feel: nil, note: nil, endTime: Date(timeIntervalSince1970: 1_780_003_600), duration: 3600
        )
        sessionStore.saveAll([dropSession])

        let customStore = CustomRoutineStore(defaults: original, userDB: originalDB)
        customStore.save(CustomRoutine(
            id: "abc", name: "My push", exercises: [], createdAt: Date()
        ))

        let planStore = PlanStore(defaults: original)
        _ = planStore.generate(from: memoryStore.memory)

        // Snapshot + encode + decode + restore into a FRESH defaults bucket
        let envelope = BackupManager.snapshot(defaults: original, userDB: originalDB)
        let data = try BackupManager.encode(envelope)
        let decoded = try BackupManager.decode(data)

        let restored = freshDefaults("restored")
        try BackupManager.restore(decoded, into: restored, userDB: restoredDB)

        let restoredMemory = MemoryStore(defaults: restored)
        let restoredSession = SessionStore(defaults: restored, userDB: restoredDB)
        let restoredCustom = CustomRoutineStore(defaults: restored, userDB: restoredDB)
        let restoredPlan = PlanStore(defaults: restored)

        XCTAssertEqual(restoredMemory.memory.experience, .advanced)
        XCTAssertEqual(restoredMemory.memory.age, 28)
        XCTAssertEqual(restoredMemory.memory.equipment, [.dumbbells, .pullUpBar])
        XCTAssertEqual(restoredMemory.memory.seasonMonthsBySport,
                       [Sport(slug: "skiing", name: "Skiing"): SeasonMonths(startMonth: 12, endMonth: 3)])
        XCTAssertEqual(restoredMemory.memory.focusByPhase, [.offSeason: .strength])
        XCTAssertTrue(restoredMemory.isOnboarded)

        XCTAssertEqual(restoredSession.savedSessions.first?.exercises.first?.sets.map(\.setType), [.normal, .drop])
        XCTAssertNotNil(restoredSession.active)
        XCTAssertEqual(restoredSession.active?.templateId, "t1")

        XCTAssertEqual(restoredCustom.routines.count, 1)
        XCTAssertEqual(restoredCustom.routines.first?.name, "My push")

        XCTAssertNotNil(restoredPlan.plan)
        XCTAssertEqual(restoredPlan.plan?.days.count, 7)
    }

    // MARK: - Schema version guard

    func test_decode_rejectsNewerSchema() throws {
        // Build a JSON envelope claiming schemaVersion+1 — we should refuse.
        let future = BackupEnvelope(
            schemaVersion: BackupEnvelope.currentSchemaVersion + 1,
            exportedAt: Date(),
            memory: nil, savedSessions: [], activeSession: nil,
            customRoutines: [], plan: nil, overrides: nil,
            reminderEnabled: false
        )
        let data = try BackupManager.encode(future)
        XCTAssertThrowsError(try BackupManager.decode(data)) { err in
            guard case BackupError.schemaUnsupported(let v) = err else {
                return XCTFail("Expected schemaUnsupported, got \(err)")
            }
            XCTAssertEqual(v, BackupEnvelope.currentSchemaVersion + 1)
        }
    }

    func test_decode_rejectsGarbageJSON() {
        let garbage = Data("not json".utf8)
        XCTAssertThrowsError(try BackupManager.decode(garbage)) { err in
            guard case BackupError.decode = err else {
                return XCTFail("Expected decode error, got \(err)")
            }
        }
    }

    // MARK: - Restore is destructive

    func test_restore_overwritesExistingData() throws {
        let defaults = freshDefaults()

        // Seed with old data
        let memoryStore = MemoryStore(defaults: defaults)
        memoryStore.update { $0.age = 50 }

        // Build a backup with different data
        var fresh = TrainingMemory()
        fresh.age = 25
        let envelope = BackupEnvelope(
            schemaVersion: BackupEnvelope.currentSchemaVersion,
            exportedAt: Date(),
            memory: fresh,
            savedSessions: [], activeSession: nil,
            customRoutines: [], plan: nil, overrides: nil,
            reminderEnabled: false
        )

        try BackupManager.restore(envelope, into: defaults)

        let restored = MemoryStore(defaults: defaults)
        XCTAssertEqual(restored.memory.age, 25,
                       "Restore should overwrite the pre-existing age")
    }

    // MARK: - Restore is atomic

    func test_restore_failingMidway_keepsPriorData() throws {
        let defaults = freshDefaults()
        let userDB = UserDatabase(path: ":memory:")

        // Seed prior data the failed restore must not destroy.
        let memoryStore = MemoryStore(defaults: defaults)
        memoryStore.update { $0.age = 50 }
        userDB.save(CustomRoutine(
            id: "keep", name: "Old push", exercises: [], createdAt: Date()
        ))
        userDB.saveSession(SavedSession(
            templateId: "t1", name: "Push", category: "cat",
            startTime: Date(timeIntervalSince1970: 1_000),
            exercises: [], feel: nil, note: nil,
            endTime: Date(timeIntervalSince1970: 4_000), duration: 3_000
        ))

        // Two sessions colliding on the start_time primary key can't both
        // land, so the repopulate comes up short mid-way.
        let clash = Date(timeIntervalSince1970: 9_000)
        let dup = SavedSession(
            templateId: "a", name: "A", category: "c",
            startTime: clash, exercises: [], feel: nil, note: nil,
            endTime: clash, duration: 0
        )
        var fresh = TrainingMemory()
        fresh.age = 25
        let envelope = BackupEnvelope(
            schemaVersion: BackupEnvelope.currentSchemaVersion,
            exportedAt: Date(),
            memory: fresh,
            savedSessions: [dup, dup], activeSession: nil,
            customRoutines: [], plan: nil, overrides: nil,
            reminderEnabled: false
        )

        XCTAssertThrowsError(try BackupManager.restore(envelope, into: defaults, userDB: userDB)) { err in
            guard case BackupError.restoreIncomplete = err else {
                return XCTFail("Expected restoreIncomplete, got \(err)")
            }
        }

        // Prior rows survived the failed restore, and defaults were never
        // touched — the DB stage aborts before any UserDefaults write.
        XCTAssertEqual(userDB.listRoutines().map(\.id), ["keep"])
        XCTAssertEqual(userDB.listSavedSessions().map(\.templateId), ["t1"])
        XCTAssertEqual(MemoryStore(defaults: defaults).memory.age, 50,
                       "A failed restore must not overwrite UserDefaults")
    }

    func test_restore_failingUserDefaultsWrite_rollsBackBothStores() throws {
        let defaults = freshDefaults()
        let userDB = UserDatabase(path: ":memory:")

        // Seed prior state in BOTH stores, plus a legacy key the restore
        // would otherwise wipe at the end of the sequence.
        let memoryStore = MemoryStore(defaults: defaults)
        memoryStore.update { $0.age = 50 }
        defaults.set(true, forKey: "pt_weekly_reminder_enabled")
        defaults.set(Data("legacy".utf8), forKey: "pt_sessions")
        userDB.save(CustomRoutine(
            id: "keep", name: "Old push", exercises: [], createdAt: Date()
        ))

        // An ActiveSession whose startTime encodes to a non-finite Double:
        // jsonEncoder() (default .throw non-conforming-float strategy)
        // rejects it. The memory write (first in the sequence) has already
        // landed by then, so this exercises the mid-sequence rollback.
        let poisoned = ActiveSession(
            templateId: "t", name: "T", category: "c",
            startTime: Date(timeIntervalSince1970: .infinity),
            exercises: [], feel: nil, note: nil
        )
        var fresh = TrainingMemory()
        fresh.age = 25
        let envelope = BackupEnvelope(
            schemaVersion: BackupEnvelope.currentSchemaVersion,
            exportedAt: Date(),
            memory: fresh,
            savedSessions: [], activeSession: poisoned,
            customRoutines: [CustomRoutine(
                id: "new", name: "New", exercises: [], createdAt: Date()
            )],
            plan: nil, overrides: nil,
            reminderEnabled: false
        )

        XCTAssertThrowsError(try BackupManager.restore(envelope, into: defaults, userDB: userDB)) { err in
            guard case BackupError.restoreIncomplete = err else {
                return XCTFail("Expected restoreIncomplete, got \(err)")
            }
        }

        // pt_training_memory was already overwritten (age 25) before the
        // active-session encode threw — the rollback must put age 50 back,
        // restore every other touched key, and undo the SQLite populate.
        XCTAssertEqual(MemoryStore(defaults: defaults).memory.age, 50,
                       "Memory written before the failure must be rolled back")
        XCTAssertNil(defaults.data(forKey: "pt_active_session"))
        XCTAssertTrue(defaults.bool(forKey: "pt_weekly_reminder_enabled"))
        XCTAssertEqual(defaults.data(forKey: "pt_sessions"), Data("legacy".utf8),
                       "Legacy keys must survive a failed restore")
        XCTAssertEqual(userDB.listRoutines().map(\.id), ["keep"],
                       "The already-populated SQLite half must be rolled back too")
    }

    // MARK: - Memory schema fingerprint

    func test_snapshot_pinsMemorySchemaVersion() throws {
        let defaults = freshDefaults()
        let memoryStore = MemoryStore(defaults: defaults)
        memoryStore.update { $0.age = 30 }

        let envelope = BackupManager.snapshot(defaults: defaults)
        XCTAssertEqual(envelope.memorySchemaVersion, BackupEnvelope.currentMemorySchemaVersion)

        let decoded = try BackupManager.decode(try BackupManager.encode(envelope))
        XCTAssertEqual(decoded.memorySchemaVersion, BackupEnvelope.currentMemorySchemaVersion)
        XCTAssertFalse(decoded.isMemorySchemaStale)
    }

    func test_decode_oldBackupWithoutFingerprint_isStaleButAccepted() throws {
        // A backup written before memorySchemaVersion existed: the field is
        // absent from the JSON and the embedded memory carries an old schema
        // version. It must decode fine — old backups are never rejected —
        // and read as stale via the payload-version fallback.
        var old = TrainingMemory()
        old.schemaVersion = 2
        old.age = 40
        let envelope = BackupEnvelope(
            schemaVersion: BackupEnvelope.currentSchemaVersion,
            exportedAt: Date(),
            memory: old,
            savedSessions: [], activeSession: nil,
            customRoutines: [], plan: nil, overrides: nil,
            reminderEnabled: false
        )
        let decoded = try BackupManager.decode(try BackupManager.encode(envelope))
        XCTAssertNil(decoded.memorySchemaVersion)
        XCTAssertTrue(decoded.isMemorySchemaStale)
        XCTAssertEqual(decoded.memory?.age, 40)
    }

    /// 11c 3.2: `AbandonedWorkoutEntry.hurtAreas` is new. A backup written
    /// before it has no such key and still decodes, and a new one keeps the areas.
    func test_decode_abandonmentWithoutHurtAreas_decodes_andNewAreasRoundTrip() throws {
        var envelope = BackupEnvelope(
            schemaVersion: BackupEnvelope.currentSchemaVersion,
            exportedAt: Date(),
            memory: nil, savedSessions: [], activeSession: nil,
            customRoutines: [], plan: nil, overrides: nil,
            reminderEnabled: false
        )
        envelope.abandonedWorkouts = [AbandonedWorkoutEntry(
            date: Date(timeIntervalSince1970: 1_780_000_000), plannedTitle: "Legs",
            reason: .pain, completionRatio: 0.2, note: "knee", hurtAreas: ["knee"])]
        let data = try BackupManager.encode(envelope)
        XCTAssertEqual(try BackupManager.decode(data).abandonedWorkouts.first?.hurtAreas, ["knee"])

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var rows = try XCTUnwrap(json["abandonedWorkouts"] as? [[String: Any]])
        XCTAssertNotNil(rows[0].removeValue(forKey: "hurtAreas"))
        json["abandonedWorkouts"] = rows
        let old = try BackupManager.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.abandonedWorkouts.count, 1)
        XCTAssertNil(old.abandonedWorkouts.first?.hurtAreas)
        XCTAssertEqual(old.abandonedWorkouts.first?.note, "knee")
    }

    func test_envelopeWithoutMemory_isNeverStale() {
        let envelope = BackupEnvelope(
            schemaVersion: BackupEnvelope.currentSchemaVersion,
            exportedAt: Date(),
            memory: nil, savedSessions: [], activeSession: nil,
            customRoutines: [], plan: nil, overrides: nil,
            reminderEnabled: false
        )
        XCTAssertFalse(envelope.isMemorySchemaStale,
                       "No memory payload means nothing can be stale")
    }

    // MARK: - v2 envelope (T0-3)

    /// The v1 envelope silently dropped sport logs and the entire imported
    /// history on a phone switch — the Fitbod/HealthKit rows behind priorBest
    /// and lifetime peaks, often the biggest thing in the app.
    func test_v2RoundTrip_preservesSportLogsAndImportedHistory() throws {
        let original = freshDefaults("v2-original")
        let db = UserDatabase(path: ":memory:")

        let logs = [SportLogEntry(date: Date(timeIntervalSince1970: 1_700_000_000),
                                  sport: Sport.catalog[0],
                                  durationMinutes: 90,
                                  intensity: .hard,
                                  note: nil,
                                  loggedAt: Date(timeIntervalSince1970: 1_700_000_100))]
        let logData = try JSONEncoder().encode(logs)
        original.set(logData, forKey: "pt_sport_logs")

        let sets = (1...3).map { i in
            ImportedSet(id: "fitbod:\(i)", source: .fitbodCSV, exerciseId: 42,
                        exerciseNameRaw: "Bench Press",
                        performedAt: Date(timeIntervalSince1970: TimeInterval(1_600_000_000 + i)),
                        setNum: i, weight: 60.0 + Double(i), reps: 8, rir: nil, rpe: nil)
        }
        db.insertImportedSets(sets)

        let envelope = BackupManager.snapshot(defaults: original, userDB: db)
        XCTAssertEqual(envelope.schemaVersion, BackupEnvelope.currentSchemaVersion)
        XCTAssertEqual(envelope.sportLogs.count, 1, "sport logs must be captured")
        XCTAssertEqual(envelope.importedSets.count, 3, "imported sets must be captured")

        let data = try BackupManager.encode(envelope)
        let decoded = try BackupManager.decode(data)
        let restored = freshDefaults("v2-restored")
        let restoredDB = UserDatabase(path: ":memory:")
        try BackupManager.restore(decoded, into: restored, userDB: restoredDB)

        XCTAssertEqual(restoredDB.allImportedSets().count, 3,
                       "a phone switch keeps the imported history")
        XCTAssertNotNil(restored.data(forKey: "pt_sport_logs"),
                        "a phone switch keeps logged sport sessions")
        let restoredLogs = try JSONDecoder().decode(
            [SportLogEntry].self, from: restored.data(forKey: "pt_sport_logs")!)
        XCTAssertEqual(restoredLogs.first?.durationMinutes, 90)
    }

    /// Restore is destructive by design; before T0-3 the imported tables were
    /// exempt, so the new device kept its OWN imports mixed into the restore.
    func test_restore_clearsPreexistingImportsOnTargetDevice() throws {
        let db = UserDatabase(path: ":memory:")
        db.insertImportedSets([
            ImportedSet(id: "stale:1", source: .fitbodCSV, exerciseId: 7,
                        exerciseNameRaw: "Squat", performedAt: Date(), setNum: 1,
                        weight: 100, reps: 5, rir: nil, rpe: nil)
        ])
        XCTAssertEqual(db.allImportedSets().count, 1)

        let envelope = BackupEnvelope(
            exportedAt: Date(),
            memory: nil, savedSessions: [], activeSession: nil,
            customRoutines: [], plan: nil, overrides: nil,
            reminderEnabled: false
        )
        try BackupManager.restore(envelope, into: freshDefaults("clears-imports"), userDB: db)

        XCTAssertTrue(db.allImportedSets().isEmpty,
                      "restore must not leave the target device's imports behind")
    }

    /// A v1 backup (no v2 fields at all) must still decode and restore.
    func test_v1Envelope_stillDecodes() throws {
        let v1JSON = """
        {"schemaVersion":1,"exportedAt":0,"savedSessions":[],
         "customRoutines":[],"reminderEnabled":true}
        """
        let decoded = try BackupManager.decode(Data(v1JSON.utf8))
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertTrue(decoded.sportLogs.isEmpty)
        XCTAssertTrue(decoded.importedSets.isEmpty)
        XCTAssertTrue(decoded.reminderEnabled)
    }

    // MARK: - Voice settings (voice 2.1)

    func test_voiceSettings_roundTripIntoAnotherPhone() throws {
        let src = freshDefaults("voice-src")
        VoiceSettings(cuesOn: true, level: .full, voiceId: "com.apple.voice.premium.en-US.Zoe").save(to: src)
        let envelope = BackupManager.snapshot(defaults: src, userDB: UserDatabase(path: ":memory:"))
        let decoded = try BackupManager.decode(try BackupManager.encode(envelope))
        let dst = freshDefaults("voice-dst")
        try BackupManager.restore(decoded, into: dst, userDB: UserDatabase(path: ":memory:"))
        XCTAssertEqual(VoiceSettings.load(from: dst),
                       VoiceSettings(cuesOn: true, level: .full, voiceId: "com.apple.voice.premium.en-US.Zoe"))
    }

    /// A backup from before voice settings, or from a phone that never set
    /// them, restores the target to the defaults: no key survives.
    func test_voiceSettings_absentInBackup_clearsTheTargetKeys() throws {
        let src = freshDefaults("voice-unset-src")
        let envelope = BackupManager.snapshot(defaults: src, userDB: UserDatabase(path: ":memory:"))
        XCTAssertNil(envelope.voiceSettings)
        let dst = freshDefaults("voice-unset-dst")
        VoiceSettings(cuesOn: true, level: .full, voiceId: "x").save(to: dst)
        try BackupManager.restore(envelope, into: dst, userDB: UserDatabase(path: ":memory:"))
        XCTAssertTrue(VoiceSettings.isUnset(in: dst))
        XCTAssertEqual(VoiceSettings.load(from: dst), VoiceSettings())
    }

    // MARK: - v3 envelope (custom exercises)

    func test_v3RoundTrip_keepsCustomExercisesWithTheirIds() throws {
        let src = UserDatabase(path: ":memory:")
        let a = try src.createUserExercise(name: "Zorblax Sled Push", muscleBucket: .quads, notes: "turf").get()
        let b = try src.createUserExercise(name: "Zorblax Band Row", muscleBucket: nil, notes: nil).get()
        src.deleteUserExercise(id: a.id)
        let c = try src.createUserExercise(name: "Zorblax Carry", muscleBucket: .core, notes: nil).get()
        XCTAssertEqual(src.listUserExercises().map(\.id).sorted(), [b.id, c.id], "fixture: a gap in the ids")

        let envelope = BackupManager.snapshot(defaults: freshDefaults("v3-src"), userDB: src)
        XCTAssertEqual(envelope.schemaVersion, BackupEnvelope.currentSchemaVersion)
        XCTAssertEqual(envelope.userExercises?.count, 2)

        let dst = UserDatabase(path: ":memory:")
        _ = try dst.createUserExercise(name: "Zorblax Local Only", muscleBucket: nil, notes: nil).get()
        let decoded = try BackupManager.decode(try BackupManager.encode(envelope))
        try BackupManager.restore(decoded, into: freshDefaults("v3-dst"), userDB: dst)

        XCTAssertEqual(dst.listUserExercises(), src.listUserExercises(),
                       "same rows, same ids, and the target device's own row is gone")
        XCTAssertEqual(dst.userExercise(id: c.id)?.exercise.id, -Int(c.id))
    }

    /// A v2 file has no userExercises key. It decodes, and restoring it is
    /// destructive like every other slice: the table ends empty.
    func test_v2Envelope_withoutCustomExercises_restoresToAnEmptyTable() throws {
        let v2JSON = """
        {"schemaVersion":2,"exportedAt":0,"savedSessions":[],"customRoutines":[],
         "reminderEnabled":false,"sportLogs":[],"importedSets":[],"importedWorkouts":[]}
        """
        let decoded = try BackupManager.decode(Data(v2JSON.utf8))
        XCTAssertEqual(decoded.schemaVersion, 2)
        XCTAssertNil(decoded.userExercises)

        let db = UserDatabase(path: ":memory:")
        _ = try db.createUserExercise(name: "Zorblax Stale", muscleBucket: nil, notes: nil).get()
        try BackupManager.restore(decoded, into: freshDefaults("v2-restore"), userDB: db)
        XCTAssertTrue(db.listUserExercises().isEmpty)
    }

    func test_decode_rejectsSchemaVersion5() {
        let v5JSON = """
        {"schemaVersion":5,"exportedAt":0,"savedSessions":[],"customRoutines":[],"reminderEnabled":false}
        """
        XCTAssertThrowsError(try BackupManager.decode(Data(v5JSON.utf8))) { err in
            guard case BackupError.schemaUnsupported(5) = err else {
                return XCTFail("Expected schemaUnsupported(5), got \(err)")
            }
        }
    }

    /// Two rows on one id can't both land, so the restore must stop and put
    /// the prior rows back in every table it touched.
    func test_restore_failingCustomExerciseInsert_keepsPriorData() throws {
        let defaults = freshDefaults()
        let db = UserDatabase(path: ":memory:")
        let prior = try db.createUserExercise(name: "Zorblax Keep", muscleBucket: .back, notes: nil).get()
        db.save(CustomRoutine(id: "keep", name: "Old push", exercises: [], createdAt: Date()))

        let clash = UserExercise(id: 7, name: "Zorblax One", muscleBucket: nil, notes: nil,
                                 createdAt: Date(timeIntervalSince1970: 0))
        var other = clash
        other.name = "Zorblax Two"
        let envelope = BackupEnvelope(exportedAt: Date(), memory: nil, savedSessions: [], activeSession: nil,
                                      customRoutines: [], plan: nil, overrides: nil, reminderEnabled: false,
                                      userExercises: [clash, other])

        XCTAssertThrowsError(try BackupManager.restore(envelope, into: defaults, userDB: db)) { err in
            guard case BackupError.restoreIncomplete(.customExercises) = err else {
                return XCTFail("Expected restoreIncomplete(.customExercises), got \(err)")
            }
        }
        XCTAssertEqual(db.listUserExercises(), [prior])
        XCTAssertEqual(db.listRoutines().map(\.id), ["keep"])
    }
}
