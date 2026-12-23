import XCTest
@testable import PhaseTraining

/// Recovery reaches the season engine (MuscleRecovery): a blocked muscle's
/// prime movers never appear, a part-recovered one's give way inside their
/// demand and cap at RPE 7, and only the lift days whose recovery changed
/// are rebuilt.
final class SorenessSelectionTests: XCTestCase {

    // MARK: - Fixtures

    /// Fixed Monday anchor (2026-05-11).
    private func monday() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11; c.hour = 8
        return Calendar.current.date(from: c)!
    }

    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: monday())!
    }

    private func memory(sport slug: String, season: SeasonPhase, lifts: Int = 3) throws -> TrainingMemory {
        var m = TrainingMemory()
        m.equipment = [.fullGym]
        m.experience = .intermediate
        m.sessionMinutes = 60
        m.liftDaysPerWeek = lifts
        let sport = try XCTUnwrap(Sport.resolve(slug: slug))
        m.sports = [sport]
        m.primarySport = sport
        m.seasonsBySport = [sport: season]
        m.defaultSeason = season
        m.onboardedAt = monday()
        return m
    }

    private func entry(_ date: Date, _ severity: String, _ areas: [String], pain: Bool = false) -> SorenessEntry {
        SorenessEntry(date: date, energy: "normal", soreness: severity, pain: pain, areas: areas)
    }

    private func soreCount(_ w: GeneratedWorkout, _ area: String) -> Int {
        w.exercises.filter { WorkoutGenerator.primaryMuscleBuckets(exerciseId: $0.exerciseId).contains(area) }.count
    }

    private func demands(_ w: GeneratedWorkout) -> [String] {
        let tail = w.provenance.components(separatedBy: "demands: ").last ?? ""
        return tail.split(separator: "/").map(String.init).sorted()
    }

    private func session(_ m: TrainingMemory, index: Int, lifts: Int,
                         recovery: RecoveryStatus = .none) -> GeneratedWorkout {
        let athlete = AthleteState.from(m, variant: SportSeasonGenerator.defaultVariant(forSport: m.primarySport?.slug),
                                        recovery: recovery)
        return SportSeasonGenerator.generateSession(athlete, sessionIndex: index, sessionsInWeek: lifts)
    }

    private func freshStore() -> PlanStore {
        let suite = "SorenessSelectionTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return PlanStore(defaults: d, today: monday())
    }

    // MARK: - Check-in window

    private func status(_ date: Date, _ m: TrainingMemory,
                        exposures: [MuscleFreshness.Exposure] = []) -> RecoveryStatus {
        MuscleRecovery.status(on: date, exposures: exposures, soreness: m.soreness, now: monday())
    }

    func test_window_coversTheCheckInDayAndTheNext() throws {
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        m.soreness = [entry(monday(), "mild", ["quads"])]
        XCTAssertEqual(status(day(0), m).eased, ["quads"])
        XCTAssertEqual(status(day(1), m).eased, ["quads"])
        XCTAssertEqual(status(day(2), m).eased, [])
        XCTAssertEqual(status(day(-1), m).eased, [])
        XCTAssertEqual(status(day(0), m).blocked, [], "mild eases, it does not block")
    }

    func test_window_highOrPainBlocks_andANewerNoneClears() throws {
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        m.soreness = [entry(monday(), "high", ["quads", "glutes"])]
        XCTAssertEqual(status(day(0), m).blocked, ["quads", "glutes"])
        m.soreness = [entry(monday(), "none", ["back"], pain: true)]
        XCTAssertEqual(status(day(0), m).blocked, ["back"], "pain blocks")
        m.soreness = [entry(monday(), "high", ["quads"]), entry(day(1), "none", [])]
        XCTAssertEqual(status(day(1), m), RecoveryStatus.none, "Tuesday's 'none' replaces Monday's report")
    }

    func test_model_blocksTheDayAfterAHeavyLegSession_andANoneCheckInOnlyLiftsTheEasedTier() throws {
        // Twelve sets of quads Monday evening: Tuesday noon is 18h into a
        // ~85h recovery, so quads are blocked; by Friday they are recovered.
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        let legs = [MuscleFreshness.Exposure(start: monday().addingTimeInterval(10 * 3600),
                                             loads: ["quadriceps": 12])]
        XCTAssertTrue(status(day(1), m, exposures: legs).blocked.contains("quads"))
        XCTAssertFalse(status(day(4), m, exposures: legs).blocked.contains("quads"))
        XCTAssertFalse(status(day(4), m, exposures: legs).eased.contains("quads"))

        // Not sore the morning after is not recovered: soreness lags the
        // work, so a "none" check-in leaves the model's block in place.
        m.soreness = [entry(day(1).addingTimeInterval(-3 * 3600), "none", [])]
        XCTAssertTrue(status(day(1), m, exposures: legs).blocked.contains("quads"),
                      "a 'none' check-in must not lift a block the volume model set")

        // Thursday noon is 66h into the ~85h recovery: part-recovered, eased.
        // Feeling fine then does lift the eased tier.
        m.soreness = []
        XCTAssertTrue(status(day(3), m, exposures: legs).eased.contains("quads"))
        m.soreness = [entry(day(3).addingTimeInterval(-1 * 3600), "none", [])]
        XCTAssertFalse(status(day(3), m, exposures: legs).eased.contains("quads"))
        XCTAssertFalse(status(day(3), m, exposures: legs).blocked.contains("quads"))
    }

    /// Owner decision 11e #8 (A): on a written sport day, a group whose only
    /// unrecovered load is the program's own earlier days is eased with its
    /// rows kept. Load from another session and a high check-in still block.
    func test_writtenDay_easesItsOwnProgramsLoad_andStillBlocksOtherLoad() throws {
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        let start = monday().addingTimeInterval(10 * 3600)    // Monday 6pm
        let own = MuscleFreshness.Exposure(start: start, loads: ["quadriceps": 12],
                                           templateId: "gen-written")
        func written(_ exposures: [MuscleFreshness.Exposure]) -> RecoveryStatus {
            MuscleRecovery.writtenDayStatus(on: day(1), exposures: exposures,
                                            writtenTemplateIds: ["gen-written"],
                                            soreness: m.soreness, now: monday())
        }
        XCTAssertTrue(status(day(1), m, exposures: [own]).blocked.contains("quads"),
                      "the plain model blocks")
        XCTAssertFalse(written([own]).blocked.contains("quads"))
        XCTAssertTrue(written([own]).eased.contains("quads"))

        // The same load from a session outside the program still blocks.
        let other = MuscleFreshness.Exposure(start: start, loads: ["quadriceps": 12],
                                             templateId: "gen-complement")
        XCTAssertTrue(written([other]).blocked.contains("quads"))
        // So does part of it, when the rest came from the program.
        let some = MuscleFreshness.Exposure(start: start, loads: ["quadriceps": 6],
                                            templateId: nil)
        XCTAssertTrue(written([own, some]).blocked.contains("quads"))

        // A high check-in on the quads still blocks them.
        m.soreness = [entry(day(1).addingTimeInterval(-2 * 3600), "high", ["quads"])]
        XCTAssertTrue(written([own]).blocked.contains("quads"))
    }

    /// The reported case: box jumps and trap bar deadlift the evening before,
    /// quads, hamstrings and glutes all near 22% the next morning. The next
    /// day's session holds no movement whose prime movers include any of the
    /// three, whether or not the athlete checks in "not sore".
    func test_trapBarAndBoxJumpsYesterday_blockAllThreeLegGroupsToday() throws {
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        let start = monday().addingTimeInterval(10 * 3600)    // Monday 6pm
        let legs = [MuscleFreshness.Exposure(start: start, loads: [
            "quadriceps": 9, "glutes": 9, "hamstrings": 5, "calves": 1.5])]
        let legBuckets: Set<String> = ["quads", "hamstrings", "glutes"]
        m.soreness = [entry(day(1).addingTimeInterval(-2 * 3600), "none", [])]
        let recovery = status(day(1), m, exposures: legs)
        XCTAssertTrue(legBuckets.isSubset(of: recovery.blocked), "\(recovery.blocked)")

        for index in 0..<3 {
            let w = session(m, index: index, lifts: 3, recovery: recovery)
            let hit = w.exercises.filter {
                !WorkoutGenerator.primaryMuscleBuckets(exerciseId: $0.exerciseId).isDisjoint(with: legBuckets)
            }
            XCTAssertTrue(hit.isEmpty, "session \(index): \(hit.map(\.name))")
        }
    }

    /// Every primary muscle counts, not just the first row coach.db lists.
    /// Trap Bar Deadlift is tagged quads, hamstrings and glutes; Conventional
    /// Deadlift lists the erectors first. Both must read as hamstring work.
    func test_primaryMuscleBuckets_readsEveryPrimaryMuscle() throws {
        let db = CoachDatabase.shared
        let trapBar = try XCTUnwrap(db.listExercises(search: "Trap Bar Deadlift")
            .first { $0.name == "Trap Bar Deadlift" })
        XCTAssertEqual(WorkoutGenerator.primaryMuscleBuckets(exerciseId: trapBar.id),
                       ["quads", "hamstrings", "glutes"])
        let conventional = try XCTUnwrap(db.listExercises(search: "Conventional Deadlift")
            .first { $0.name == "Conventional Deadlift" })
        XCTAssertTrue(WorkoutGenerator.primaryMuscleBuckets(exerciseId: conventional.id)
            .isSuperset(of: ["back", "hamstrings", "glutes"]))
    }

    // MARK: - Engine

    /// Same demands served; never more sore prime movers; any that stay are
    /// capped at RPE 7. Prints the counts the plan asked to measure.
    func test_engine_soreTierKeepsDemands_andCapsWhatStays() throws {
        let cases: [(String, SeasonPhase, String)] = [
            ("alpine-skiing", .offSeason, "quads"),
            ("climbing", .inSeason, "chest"),
            ("climbing", .preSeason, "back"),
        ]
        var anyFewer = false
        for (slug, season, area) in cases {
            let m = try memory(sport: slug, season: season)
            var before = 0, after = 0
            for i in 0..<3 {
                let base = session(m, index: i, lifts: 3)
                let sore = session(m, index: i, lifts: 3, recovery: RecoveryStatus(eased: [area]))
                XCTAssertEqual(demands(sore), demands(base), "\(slug) \(season) s\(i): a demand was lost")
                XCTAssertLessThanOrEqual(soreCount(sore, area), soreCount(base, area))
                for ex in sore.exercises where WorkoutGenerator.primaryMuscleBuckets(exerciseId: ex.exerciseId).contains(area) {
                    XCTAssertEqual(capRPE(ex.rpe ?? "", to: 7.0), ex.rpe, "\(ex.name) not capped at RPE 7")
                }
                XCTAssertEqual(sore.soreAreas, [area])
                before += soreCount(base, area); after += soreCount(sore, area)
            }
            if after < before { anyFewer = true }
            print("SORE-MEASURE \(slug) \(season) \(area): \(before) -> \(after) sore prime movers over 3 sessions")
        }
        XCTAssertTrue(anyFewer, "the sore tier never substituted anything")
    }

    func test_engine_blockedMuscleNeverAppears_andTheSessionKeepsItsSize() throws {
        let cases: [(String, SeasonPhase, String)] = [
            ("alpine-skiing", .offSeason, "quads"),
            ("alpine-skiing", .preSeason, "glutes"),
            ("climbing", .preSeason, "forearms"),
            ("climbing", .inSeason, "back"),
        ]
        for (slug, season, area) in cases {
            let m = try memory(sport: slug, season: season)
            for i in 0..<3 {
                let base = session(m, index: i, lifts: 3)
                let gated = session(m, index: i, lifts: 3, recovery: RecoveryStatus(blocked: [area]))
                XCTAssertEqual(soreCount(gated, area), 0, "\(slug) \(season) s\(i) kept a \(area) prime mover")
                XCTAssertEqual(gated.blockedAreas, [area])
                if soreCount(base, area) > 0 {
                    XCTAssertEqual(gated.skippedAreas, [area])
                    XCTAssertTrue(gated.summary.contains("still recovering"), gated.summary)
                }
                print("GATE-MEASURE \(slug) \(season) s\(i) \(area): \(base.exercises.count) -> \(gated.exercises.count) movements, \(soreCount(base, area)) blocked")
            }
        }
    }

    // MARK: - PlanStore

    func test_generate_appliesTheCheckInToItsWindow() throws {
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        m.soreness = [entry(monday(), "mild", ["quads"])]
        let store = freshStore()
        _ = store.generate(from: m, today: monday())
        let days = try XCTUnwrap(store.plan?.days)
        for d in days where d.kind == .lift {
            let inWindow = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: monday()),
                                                           to: Calendar.current.startOfDay(for: d.date)).day! <= 1
            XCTAssertEqual(d.generatedWorkout?.soreAreas, inWindow ? ["quads"] : nil, "\(d.date)")
            XCTAssertNil(d.generatedWorkout?.blockedAreas)
        }
    }

    /// Engine days keep their session through a high check-in. A written
    /// day that loses its blocked rows below three movements is built by the
    /// engine instead (`AuthoredRoutine.workout`), so authored serving is off.
    func test_applyRecovery_changesOnlyWindowDays_keepsSessions_andIsIdempotent() throws {
        let restore = SeasonInvariantTests.authoredOff(); defer { restore() }
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        let store = freshStore()
        _ = store.generate(from: m, today: monday())
        let before = try XCTUnwrap(store.plan?.days)

        m.soreness = [entry(monday(), "high", ["quads"])]
        store.applyRecovery(memory: m, today: monday())
        let after = try XCTUnwrap(store.plan?.days)

        let cal = Calendar.current
        var changedAny = false
        for (b, a) in zip(before, after) {
            XCTAssertEqual(a.title, b.title, "the session changed on \(b.date)")
            let inWindow = cal.isDate(b.date, inSameDayAs: day(0)) || cal.isDate(b.date, inSameDayAs: day(1))
            if b.kind == .lift && inWindow {
                XCTAssertEqual(a.generatedWorkout?.blockedAreas, ["quads"])
                XCTAssertEqual(soreCount(try XCTUnwrap(a.generatedWorkout), "quads"), 0)
                if a.generatedWorkout != b.generatedWorkout { changedAny = true }
            } else {
                XCTAssertEqual(a, b, "a day outside the window changed: \(b.date)")
            }
        }
        XCTAssertTrue(changedAny || !before.contains { $0.kind == .lift && cal.startOfDay(for: $0.date) <= cal.startOfDay(for: day(1)) })

        store.applyRecovery(memory: m, today: monday())
        XCTAssertEqual(store.plan?.days, after, "a second apply changed something")
    }

    /// 2.25: a check-in in an arc deload week or an Easy week rebuilds the
    /// window's lift days with the week's cut and tone, the same workout a
    /// week planned with that check-in already saved shows.
    func test_applyRecovery_inADeloadOrEasyWeek_keepsTheCutSetsAndTone() throws {
        let cal = Calendar.current
        var rebuilt = 0
        for slug in ["alpine-skiing", "trail-running"] {
            for lifts in [3, 4] {
                for week in ["deload", "easy"] {
                    var m = try memory(sport: slug, season: .offSeason, lifts: lifts)
                    func fresh(_ memory: TrainingMemory) -> PlanStore {
                        let store = freshStore()
                        if week == "deload" { store.overrides.arcDeload = .applied } else { store.overrides.weekTone = .recovery }
                        _ = store.generate(from: memory, today: monday())
                        return store
                    }
                    let store = fresh(m)
                    if week == "deload" { XCTAssertTrue(store.isArcDeloadWeek) }
                    m.soreness = [entry(monday(), "high", ["quads"])]
                    store.applyRecovery(memory: m, today: monday())
                    let after = try XCTUnwrap(store.plan?.days)
                    let planned = try XCTUnwrap(fresh(m).plan?.days)
                    for (a, p) in zip(after, planned) where a.kind == .lift
                        && cal.startOfDay(for: a.date) <= cal.startOfDay(for: day(1)) {
                        let label = "\(slug) \(lifts) lifts \(week) \(a.date)"
                        let got = try XCTUnwrap(a.generatedWorkout, label)
                        let want = try XCTUnwrap(p.generatedWorkout, label)
                        XCTAssertEqual(got.blockedAreas, ["quads"], label)
                        XCTAssertEqual(got.exercises.map(\.exerciseId), want.exercises.map(\.exerciseId), label)
                        XCTAssertEqual(got.exercises.map(\.sets), want.exercises.map(\.sets), label)
                        XCTAssertEqual(got.exercises.map(\.rpe), want.exercises.map(\.rpe), label)
                        rebuilt += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(rebuilt, 0, "no lift day fell in the check-in window")
    }

    func test_applyRecovery_undoesAnExpiredCheckIn() throws {
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        m.soreness = [entry(monday(), "mild", ["quads"])]
        let store = freshStore()
        _ = store.generate(from: m, today: monday())
        XCTAssertTrue(store.plan?.days.contains { $0.generatedWorkout?.soreAreas != nil } ?? false)

        m.soreness = [entry(monday(), "none", [])]
        store.applyRecovery(memory: m, today: monday())
        XCTAssertFalse(store.plan?.days.contains { $0.generatedWorkout?.soreAreas != nil } ?? true)
        XCTAssertFalse(store.plan?.days.contains { $0.generatedWorkout?.blockedAreas != nil } ?? true)
    }

    func test_applyRecovery_skipsDuringAnActiveSession() throws {
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        let store = freshStore()
        _ = store.generate(from: m, today: monday())
        let before = store.plan
        let sessions = SessionStore(defaults: UserDefaults(suiteName: "soreness-session-\(UUID().uuidString)")!,
                                    userDB: UserDatabase(path: ":memory:"))
        sessions.active = ActiveSession(templateId: "t", name: "Lower A", category: "lift",
                                        startTime: monday(), exercises: [])
        store.sessionStore = sessions

        m.soreness = [entry(monday(), "high", ["quads"])]
        store.applyRecovery(memory: m, today: monday())
        XCTAssertEqual(store.plan, before)
    }

    func test_applyRecovery_afterALoggedLegSession_dropsQuadsFromTheNextLiftDay() throws {
        let m = try memory(sport: "alpine-skiing", season: .offSeason, lifts: 5)
        let store = freshStore()
        let sessions = SessionStore(defaults: UserDefaults(suiteName: "recovery-session-\(UUID().uuidString)")!,
                                    userDB: UserDatabase(path: ":memory:"))
        store.sessionStore = sessions
        _ = store.generate(from: m, today: monday())
        let cal = Calendar.current
        let next = try XCTUnwrap(store.plan?.days.first {
            $0.kind == .lift && cal.startOfDay(for: $0.date) > cal.startOfDay(for: monday())
                && cal.startOfDay(for: $0.date) <= cal.startOfDay(for: day(2))
        }, "fixture needs a lift day on Tuesday or Wednesday")

        // Twelve sets of quads at 6pm the evening before that day.
        let start = cal.startOfDay(for: next.date).addingTimeInterval(-6 * 3600)
        let squat = LoggedExercise(id: "x", name: "Barbell Back Squat", type: nil, unit: "lbs",
                                   targetSets: 6, targetReps: 5, rest: 120,
                                   sets: (1...6).map { LoggedSet(num: $0, weight: "185", reps: "5", rpe: "", done: true) },
                                   prevSets: [])
        let split = LoggedExercise(id: "y", name: "Bulgarian Split Squat", type: nil, unit: "lbs",
                                   targetSets: 6, targetReps: 8, rest: 90,
                                   sets: (1...6).map { LoggedSet(num: $0, weight: "40", reps: "8", rpe: "", done: true) },
                                   prevSets: [])
        sessions.savedSessions.insert(SavedSession(templateId: "t", name: "Legs", category: "lift",
                                                   startTime: start, exercises: [squat, split],
                                                   endTime: start.addingTimeInterval(3600), duration: 3600), at: 0)
        store.applyRecovery(memory: m, today: start.addingTimeInterval(3600))

        let rebuilt = try XCTUnwrap(store.plan?.days.first { $0.id == next.id }?.generatedWorkout)
        XCTAssertTrue(rebuilt.blockedAreas?.contains("quads") ?? false, "\(rebuilt.blockedAreas ?? [])")
        XCTAssertEqual(soreCount(rebuilt, "quads"), 0, rebuilt.exercises.map(\.name).joined(separator: ", "))
    }

    // MARK: - Today's eased caption (workout generator 4.16)

    /// Every day of the week is built with sore quads. The stamp holds quads
    /// on all of them; the caption names quads on the days that train them.
    private func assertCaptionFollowsTheRows(_ week: [GeneratedWorkout], _ source: String,
                                             file: StaticString = #filePath, line: UInt = #line) {
        for w in week {
            let rows = "\(source) \(w.title): \(w.exercises.map(\.name).joined(separator: ", "))"
            XCTAssertEqual(w.soreAreas, ["quads"], rows, file: file, line: line)
            XCTAssertEqual(w.easedCaption, soreCount(w, "quads") > 0 ? "Eased for sore quads." : nil,
                           rows, file: file, line: line)
        }
        XCTAssertTrue(week.contains { $0.easedCaption == nil }, "\(source): no day without quads", file: file, line: line)
        XCTAssertTrue(week.contains { $0.easedCaption != nil }, "\(source): no day with quads", file: file, line: line)
    }

    func test_easedCaption_onGeneratedDays() {
        SlotServing.override = true
        defer { SlotServing.override = nil }
        var m = TrainingMemory()
        m.equipment = [.fullGym]
        m.experience = .intermediate
        m.sessionMinutes = 60
        m.liftDaysPerWeek = 4
        m.focusByPhase[m.seasonForPlanner] = .size
        m.soreness = [entry(monday(), "mild", ["quads"])]
        let week = (0..<4).map { lift(m, on: monday(), index: $0, lifts: 4) }
        XCTAssertTrue(week.allSatisfy { $0.exercises.allSatisfy { $0.slotReason != nil } }, "fixture: not generated")
        XCTAssertNil(week[0].easedCaption, "Upper A")
        XCTAssertEqual(week[1].easedCaption, "Eased for sore quads.", "Lower A")
        assertCaptionFollowsTheRows(week, "generated")
    }

    func test_easedCaption_onWrittenDays() throws {
        var week: [GeneratedWorkout] = []
        for (slug, season) in [("alpine-skiing", SeasonPhase.offSeason), ("climbing", .preSeason), ("climbing", .inSeason)] {
            var m = try memory(sport: slug, season: season)
            m.soreness = [entry(monday(), "mild", ["quads"])]
            week += (0..<3).map { lift(m, on: monday(), index: $0) }.filter { $0.authoredRoutineId != nil }
        }
        assertCaptionFollowsTheRows(week, "written")
    }

    func test_easedCaption_onEngineDays() throws {
        var week: [GeneratedWorkout] = []
        for slug in ["alpine-skiing", "climbing"] {
            let m = try memory(sport: slug, season: .offSeason)
            week += (0..<3).map { session(m, index: $0, lifts: 3, recovery: RecoveryStatus(eased: ["quads"])) }
        }
        assertCaptionFollowsTheRows(week, "engine")
    }

    /// `SorenessEasesTodayUITests` checks in with sore quads on this day: the
    /// only lift day of the week `--seed-ski-primary --seed-one-lift-day`
    /// writes. It has to train quads whatever date the test runs on.
    func test_easedCaption_onTheSeededSkiDay_namesQuadsAllYear() throws {
        for week in 0..<52 {
            var m = try memory(sport: "alpine-skiing", season: .offSeason)
            m.onboardedAt = nil
            m.sessionMinutes = TrainingMemory().sessionMinutes
            m.age = 33
            let date = day(week * 7 + week % 7)
            m.soreness = [entry(date, "mild", ["quads"])]
            let w = lift(m, on: date, index: 0, lifts: 1)
            XCTAssertEqual(w.easedCaption, "Eased for sore quads.",
                           "\(date) \(w.title): \(w.exercises.map(\.name).joined(separator: ", "))")
        }
    }

    // MARK: - Check-in energy and time chip (P4 item 3)

    private func lift(_ m: TrainingMemory, on date: Date, index: Int = 0, lifts: Int = 3) -> GeneratedWorkout {
        // The session's own clock: `onboardedAt` is fixed, so the phase week
        // would otherwise move with the wall clock.
        var dm = m
        dm.planClock = date
        return WorkoutGenerator.generateLift(
            liftIndex: index, totalLifts: lifts, memory: dm, profile: DemographicProfile.from(m),
            hashSeed: m.planInputsHash, date: date)
    }

    private func checkIn(_ date: Date, energy: String = "normal", time: Int? = nil) -> SorenessEntry {
        SorenessEntry(date: date, energy: energy, soreness: "none", areas: [], timeBudget: time)
    }

    func test_lowEnergyCheckIn_easesTodaysSession() throws {
        for slug in ["alpine-skiing", "mountain-biking"] {
            var m = try memory(sport: slug, season: .preSeason)
            let normal = lift(m, on: monday())
            m.soreness = [checkIn(monday(), energy: "low")]
            let eased = lift(m, on: monday())
            XCTAssertEqual(eased.easedForLowEnergy, true, slug)
            XCTAssertNil(normal.easedForLowEnergy, slug)
            XCTAssertEqual(eased.exercises.count, normal.exercises.count, slug)
            for (i, (a, b)) in zip(eased.exercises, normal.exercises).enumerated() {
                XCTAssertEqual(a.exerciseId, b.exerciseId, slug)
                XCTAssertEqual(a.sets, i == 0 ? b.sets : max(1, b.sets - 1), "\(slug) \(a.name)")
                let top = (a.rpe ?? "").split(whereSeparator: { !$0.isNumber && $0 != "." })
                    .compactMap { Double($0) }.max() ?? 7
                XCTAssertLessThanOrEqual(top, 7, "\(slug) \(a.name) rpe \(a.rpe ?? "nil")")
            }
        }
    }

    func test_lowEnergyDoesNotCarryToTheNextDay() throws {
        var m = try memory(sport: "alpine-skiing", season: .preSeason)
        m.soreness = [checkIn(monday(), energy: "low")]
        XCTAssertNil(lift(m, on: day(1)).easedForLowEnergy)
    }

    func test_timeChip_shortensTodaysSession() throws {
        for slug in ["alpine-skiing", "mountain-biking"] {
            var m = try memory(sport: slug, season: .preSeason)
            m.sessionMinutes = 90
            let full = lift(m, on: monday())
            m.soreness = [checkIn(monday(), time: 30)]
            let short = lift(m, on: monday())
            XCTAssertEqual(short.timeBudgetMinutes, 30, slug)
            XCTAssertLessThan(short.estimatedMinutes, full.estimatedMinutes, slug)
        }
    }

    func test_applyRecovery_rebuildsTodayForTheTimeChipAndLeavesOtherDays() throws {
        var m = try memory(sport: "alpine-skiing", season: .preSeason)
        m.sessionMinutes = 90
        let store = freshStore()
        _ = store.generate(from: m, today: monday())
        let before = try XCTUnwrap(store.plan?.days)
        guard let todayIdx = before.firstIndex(where: {
            $0.kind == .lift && Calendar.current.isDate($0.date, inSameDayAs: monday())
        }) else { throw XCTSkip("no lift on the anchor Monday") }

        m.soreness = [checkIn(monday(), energy: "low", time: 30)]
        store.applyRecovery(memory: m, today: monday())
        let after = try XCTUnwrap(store.plan?.days)
        XCTAssertEqual(after[todayIdx].generatedWorkout?.timeBudgetMinutes, 30)
        XCTAssertEqual(after[todayIdx].generatedWorkout?.easedForLowEnergy, true)
        XCTAssertLessThan(after[todayIdx].generatedWorkout?.estimatedMinutes ?? .max,
                          before[todayIdx].generatedWorkout?.estimatedMinutes ?? 0)
        for i in before.indices where i != todayIdx {
            XCTAssertEqual(after[i].generatedWorkout?.timeBudgetMinutes, nil)
        }
        store.applyRecovery(memory: m, today: monday())
        XCTAssertEqual(store.plan?.days, after, "a second apply changed something")
    }

    // MARK: - Post-workout hurt areas (P4 item 4)

    private func hurt(_ areas: [String], hoursBefore: Double, of date: Date) -> FeedbackEntry {
        FeedbackEntry(date: date.addingTimeInterval(-hoursBefore * 3600), sessionId: nil,
                      difficulty: "right", hurtAreas: areas, notes: nil)
    }

    func test_hurtKnee_easesQuadsAndHamstringsForThirtySixHours() {
        let tue = day(1)   // anchored at noon
        let fresh = MuscleRecovery.status(on: tue, exposures: [], soreness: [],
                                          feedback: [hurt(["knee"], hoursBefore: 20, of: tue)], now: monday())
        XCTAssertEqual(fresh.eased, ["quads", "hamstrings"])
        XCTAssertTrue(fresh.blocked.isEmpty)
        let stale = MuscleRecovery.status(on: tue, exposures: [], soreness: [],
                                          feedback: [hurt(["knee"], hoursBefore: 40, of: tue)], now: monday())
        XCTAssertTrue(stale.eased.isEmpty)
    }

    func test_everyHurtJointMapsToRealBuckets() {
        for joint in ["knee", "shoulder", "lower back", "elbow", "wrist", "neck", "hip", "ankle"] {
            let b = MuscleRecovery.buckets(forHurtArea: joint)
            XCTAssertFalse(b.isEmpty, joint)
            XCTAssertTrue(b.isSubset(of: MuscleBucket.sorenessPrimarySlugs), joint)
        }
        XCTAssertTrue(MuscleRecovery.buckets(forHurtArea: "bench").isEmpty)
    }

    func test_hurtKnee_changesTheNextLegSession() throws {
        var m = try memory(sport: "alpine-skiing", season: .offSeason)
        let when = day(1)
        let before = lift(m, on: when)
        m.feedback = [hurt(["knee"], hoursBefore: 20, of: when)]
        let after = lift(m, on: when)
        XCTAssertEqual(Set(after.soreAreas ?? []), ["quads", "hamstrings"])
        XCTAssertNil(before.soreAreas)
        // Alpine off-season is a written day since 2026-12-13: the hurt knee
        // eases it and it stays the written routine.
        XCTAssertNotNil(before.authoredRoutineId)
        XCTAssertEqual(after.authoredRoutineId, before.authoredRoutineId)
    }

    func test_feedbackEntry_decodesStoredPayloadWithRanLong() throws {
        let json = """
        {"id":"\(UUID().uuidString)","date":0,"sessionId":"a","difficulty":"right",
         "hurtAreas":["knee"],"ranLong":true,"notes":"n"}
        """
        let entry = try JSONDecoder().decode(FeedbackEntry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.hurtAreas, ["knee"])
        XCTAssertEqual(entry.notes, "n")
    }
}
