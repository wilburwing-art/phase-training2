// PlanStoreSeamsTests.swift — characterization tests for PlanStore's
// non-generation seams:
//
//   - makeGeneratorContext / buildGeneratorContext: the public context seam
//     WeeklyCheckInFlow uses, and the store-wiring + soreness-window rules
//     behind it.
//   - applyCustomRoutineOverrides + composeWorkout(fromCustom:) (build 105):
//     exercised through generate(from:) since both are private post-processing
//     steps. Includes the override-exclusion contract (nil refinedByLLMAt →
//     refinementCandidates skips the day) that keeps the background LLM pass
//     from rerolling a user's saved-workout pick.
//   - captureRolloverIfNeeded: once-per-week-transition snapshot, idempotent.
//   - reloadFromDefaults: backup-restore re-read path; corrupt/absent blobs
//     degrade to a safe empty state.

import XCTest
@testable import PhaseTraining

final class PlanStoreSeamsTests: XCTestCase {

    // MARK: - Fixtures

    /// Fixed Monday anchor (2026-05-11) so week math is deterministic.
    private func monday() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11
        return Calendar.current.date(from: c)!
    }

    private func freshDefaults(_ tag: String = #function) -> UserDefaults {
        let suite = "PlanStoreSeamsTests.\(tag).\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    private func makeStore(today: Date? = nil, tag: String = #function) -> PlanStore {
        PlanStore(defaults: freshDefaults(tag), today: today ?? monday())
    }

    private func gymMemory() -> TrainingMemory {
        var m = TrainingMemory()
        m.equipment = [.fullGym]
        m.experience = .intermediate
        m.sessionMinutes = 60
        m.liftDaysPerWeek = 3
        return m
    }

    /// Isolated SessionStore (in-memory SQLite, fresh suite) for wiring into
    /// PlanStore. Tests assign `savedSessions` directly.
    private func emptySessionStore() -> SessionStore {
        SessionStore(defaults: freshDefaults("session-stub"),
                     userDB: UserDatabase(path: ":memory:"))
    }

    /// Isolated CustomRoutineStore with the given routines pre-loaded.
    private func customStore(with routines: [CustomRoutine]) -> CustomRoutineStore {
        let s = CustomRoutineStore(defaults: freshDefaults("custom-stub"),
                                   userDB: UserDatabase(path: ":memory:"))
        s.routines = routines
        return s
    }

    private func savedSession(name: String, weight: String, reps: String,
                              startTime: Date) -> SavedSession {
        let logged = LoggedExercise(
            id: name, name: name, type: nil, unit: "lbs",
            targetSets: 1, targetReps: 5, rest: 90,
            sets: [LoggedSet(num: 1, weight: weight, reps: reps, rpe: "", done: true)],
            prevSets: [])
        return SavedSession(
            templateId: "t", name: name, category: "",
            startTime: startTime, exercises: [logged], feel: nil, note: nil,
            endTime: startTime.addingTimeInterval(3600), duration: 3600)
    }

    private func customExercise(_ idx: Int, exerciseId: Int,
                                sets: Int?, reps: String?, rest: String?,
                                notes: String? = nil) -> CustomRoutineExercise {
        CustomRoutineExercise(id: "cex-\(idx)", exerciseId: exerciseId,
                              name: "Exercise \(idx)", position: idx,
                              sets: sets, reps: reps, rest: rest,
                              notes: notes, supersetGroup: nil)
    }

    /// Hand-built 7-day plan anchored to `start`. Lift days carry a minimal
    /// GeneratedWorkout so rollover snapshots have realistic shape.
    private func makePlan(_ kinds: [DayKind], anchoredTo start: Date,
                          hash: String = "fixture") -> WeekPlan {
        precondition(kinds.count == 7)
        let cal = Calendar.current
        let days = (0..<7).map { i -> DayPlan in
            let kind = kinds[i]
            return DayPlan(
                date: cal.date(byAdding: .day, value: i, to: start) ?? start,
                kind: kind,
                title: kind == .lift ? "Push day" : "Rest",
                routineId: nil,
                generatedWorkout: kind == .lift ? GeneratedWorkout(
                    title: "Push day", summary: "", exercises: [],
                    estimatedMinutes: 60, provenance: "") : nil)
        }
        return WeekPlan(days: days, generatedAt: start, inputsHash: hash)
    }

    /// Matches PlanStore's persistence codec (secondsSince1970 dates).
    private func planEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    // MARK: - Week-tab drag (swap)

    /// The Week tab's drop handler calls `swap`. Dragging a lift day onto the
    /// rest day after it pins the target as a lift; the next lift day stays
    /// queue-filled and must not come back as the same session.
    func test_swap_liftOntoRest_doesNotRepeatASession() throws {
        var memory = gymMemory()
        memory.primarySport = Sport.resolve(slug: "alpine-skiing")
        memory.onboardedAt = monday()
        let store = makeStore()
        _ = store.generate(from: memory, today: monday())
        let days = try XCTUnwrap(store.plan?.days)
        let liftIdx = try XCTUnwrap(days.firstIndex { $0.kind == .lift })
        let restIdx = try XCTUnwrap(days.indices.first { $0 > liftIdx && days[$0].kind == .rest })

        store.swap(sourceDate: days[liftIdx].date, targetDate: days[restIdx].date,
                   memory: memory, today: monday())

        let titles = try XCTUnwrap(store.plan?.days).filter { $0.kind == .lift }.map(\.title)
        XCTAssertGreaterThan(titles.count, 1)
        XCTAssertEqual(Set(titles).count, titles.count, "a lift session repeats after the swap: \(titles)")
    }

    private func skiMemory() -> TrainingMemory {
        var memory = gymMemory()
        memory.primarySport = Sport.resolve(slug: "alpine-skiing")
        memory.onboardedAt = monday()
        return memory
    }

    private func day(_ store: PlanStore, _ date: Date) -> DayPlan? {
        store.plan?.days.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    /// Moving a lift day onto a rest day keeps the session it carried, and it
    /// survives a later regenerate (a profile edit or a check-in).
    func test_swap_movedDayKeepsItsSession_andSurvivesRegenerate() throws {
        let memory = skiMemory()
        let store = makeStore()
        _ = store.generate(from: memory, today: monday())
        let days = try XCTUnwrap(store.plan?.days)
        // The LAST lift day moved backwards onto a rest day: under date-order
        // numbering it would become Session 1, so keeping proves the kept index.
        let liftIdx = try XCTUnwrap(days.lastIndex { $0.kind == .lift })
        let restIdx = try XCTUnwrap(days.indices.first { $0 < liftIdx && days[$0].kind == .rest })
        let moved = days[liftIdx]
        XCTAssertNotNil(moved.liftIndex)

        store.swap(sourceDate: moved.date, targetDate: days[restIdx].date, memory: memory, today: monday())

        let target = try XCTUnwrap(day(store, days[restIdx].date))
        XCTAssertEqual(target.title, moved.title)
        XCTAssertEqual(target.liftIndex, moved.liftIndex)
        // Same session, rebuilt for its new day: the source was trimmed by the
        // support-sport deconflict pass, which skips a day the user placed, so
        // the moved copy may carry more than the original but never less.
        let movedIds = Set(target.generatedWorkout?.exercises.map(\.exerciseId) ?? [])
        let originalIds = Set(moved.generatedWorkout?.exercises.map(\.exerciseId) ?? [])
        XCTAssertFalse(originalIds.isEmpty)
        XCTAssertTrue(originalIds.isSubset(of: movedIds), "original \(originalIds) not all in moved \(movedIds)")
        let titles = try XCTUnwrap(store.plan?.days).filter { $0.kind == .lift }.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count, "a session repeats: \(titles)")
        XCTAssertEqual(store.lastMove?.to, days[restIdx].date)

        _ = store.generate(from: memory, today: monday())
        XCTAssertEqual(day(store, days[restIdx].date)?.title, moved.title, "kept session lost on regenerate")
    }

    /// Lift onto lift: the two sessions trade days.
    func test_swap_liftOntoLift_tradesSessions() throws {
        let memory = skiMemory()
        let store = makeStore()
        _ = store.generate(from: memory, today: monday())
        let lifts = try XCTUnwrap(store.plan?.days).filter { $0.kind == .lift }
        XCTAssertGreaterThanOrEqual(lifts.count, 2)
        let (a, b) = (lifts[0], lifts[1])

        store.swap(sourceDate: a.date, targetDate: b.date, memory: memory, today: monday())

        XCTAssertEqual(day(store, a.date)?.title, b.title)
        XCTAssertEqual(day(store, b.date)?.title, a.title)
    }

    /// "Re-plan week" drops the kept sessions: the week equals a kind-only swap.
    func test_replanAfterMove_matchesKindOnlySwap() throws {
        let memory = skiMemory()
        let store = makeStore()
        _ = store.generate(from: memory, today: monday())
        let days = try XCTUnwrap(store.plan?.days)
        let liftIdx = try XCTUnwrap(days.lastIndex { $0.kind == .lift })
        let restIdx = try XCTUnwrap(days.indices.first { $0 < liftIdx && days[$0].kind == .rest })
        store.swap(sourceDate: days[liftIdx].date, targetDate: days[restIdx].date, memory: memory, today: monday())

        store.replanAfterMove(memory: memory, today: monday())
        XCTAssertNil(store.lastMove)
        XCTAssertNil(store.overrides.keptLiftIndexByDate)

        let kindOnly = makeStore(tag: "kind-only")
        _ = kindOnly.generate(from: memory, today: monday())
        kindOnly.updateOverrides(memory: memory, today: monday()) { o in
            o.dayOverrides = store.overrides.dayOverrides
        }
        XCTAssertEqual(store.plan?.days.map(\.title), kindOnly.plan?.days.map(\.title))
    }

    private func sportMemory(_ slug: String, _ season: SeasonPhase, lifts: Int) throws -> TrainingMemory {
        let sport = try XCTUnwrap(Sport.resolve(slug: slug))
        var m = gymMemory()
        m.primarySport = sport
        m.sports = [sport]
        m.seasonsBySport = [sport: season]
        m.defaultSeason = season
        m.liftDaysPerWeek = lifts
        m.onboardedAt = monday()
        m.phaseStartedAt = monday()
        return m
    }

    /// Days outside `dragged` whose kind differs, as "0 lift->rest".
    private func changed(_ before: [DayPlan], _ after: [DayPlan], except dragged: Set<Int>) -> [String] {
        before.indices.filter { !dragged.contains($0) && before[$0].kind != after[$0].kind }
            .map { "\($0) \(before[$0].kind)->\(after[$0].kind)" }
    }

    /// User model 2.14: the week found in 2.11. The rebuild dealt the shape
    /// again over the undragged days, so Thursday's sport moved to the weekend.
    func test_swap_leavesUndraggedSportDaysAlone() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        XCTAssertEqual(days.map(\.kind), [.sport, .lift, .rest, .sport, .rest, .lift, .rest])

        store.swap(sourceDate: days[1].date, targetDate: days[4].date, memory: memory, today: monday())

        let want: [DayKind] = [.sport, .rest, .rest, .sport, .lift, .lift, .rest]
        XCTAssertEqual(store.plan?.days.map(\.kind), want)
        _ = store.generate(from: memory, today: monday())
        XCTAssertEqual(store.plan?.days.map(\.kind), want, "the next rebuild dealt the week again")
    }

    /// Every lift dragged onto every rest day, deload weeks included, then a
    /// second drag: no other day changes and the lift count holds. Skips a
    /// drag that leaves three hard days in a row, which the CNS budget fixes.
    func test_swap_changesOnlyTheDraggedDays() throws {
        var drags = 0
        var failures: [String] = []
        for slug in ["trail-running", "alpine-skiing", "climbing"] {
            for season in [SeasonPhase.offSeason, .preSeason, .inSeason] {
                for lifts in 2...5 {
                    for deload in [false, true] {
                        let memory = try sportMemory(slug, season, lifts: lifts)
                        func fresh() -> PlanStore {
                            let store = makeStore()
                            if deload { store.overrides.arcDeload = .applied }
                            _ = store.generate(from: memory, today: monday())
                            return store
                        }
                        let first = try XCTUnwrap(fresh().plan).days
                        for s in first.indices where first[s].kind == .lift {
                            for t in first.indices where first[t].kind == .rest {
                                var dropped = try XCTUnwrap(fresh().plan)
                                dropped.days.swapAt(s, t)
                                (dropped.days[s].date, dropped.days[t].date) = (first[s].date, first[t].date)
                                guard !CNSBudgetEngine.violates(dropped) else { continue }
                                let store = fresh()
                                store.swap(sourceDate: first[s].date, targetDate: first[t].date, memory: memory, today: monday())
                                drags += 1
                                let label = "\(slug) \(season) \(lifts) lifts deload \(deload) \(s)->\(t)"
                                let after = try XCTUnwrap(store.plan).days
                                let diff = changed(first, after, except: [s, t])
                                if !diff.isEmpty { failures.append("\(label): \(diff)") }
                                if after[s].kind != .rest || after[t].kind != .lift { failures.append("\(label): drag lost") }

                                // Back again: the week it started as.
                                store.swap(sourceDate: first[t].date, targetDate: first[s].date, memory: memory, today: monday())
                                let back = changed(first, try XCTUnwrap(store.plan).days, except: [])
                                if !back.isEmpty { failures.append("\(label), back: \(back)") }
                            }
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(drags, 100)
        XCTAssertTrue(failures.isEmpty, "\(failures.count) of \(drags) drags:\n" + failures.prefix(20).joined(separator: "\n"))
    }

    /// A profile edit still plans a new week around the dragged days, and a
    /// reset day is dealt again.
    func test_swap_heldWeekYieldsToAProfileEditAndAReset() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        store.swap(sourceDate: days[1].date, targetDate: days[4].date, memory: memory, today: monday())

        var more = memory
        more.liftDaysPerWeek = 3
        XCTAssertEqual(store.generate(from: more, today: monday()).days.filter { $0.kind == .lift }.count, 3)

        store.updateOverrides(memory: memory, today: monday()) { o in
            o.clearDate(days[1].date)
            o.clearDate(days[4].date)
        }
        XCTAssertEqual(store.plan?.days.map(\.kind), days.map(\.kind))
    }

    /// Workout generator 4.38: one edit that changes the lift count, then a
    /// reset of its day, gives the week it started as. So does a reset of the
    /// second of two such edits, and one after an event came and went.
    func test_resettingAnEditedDay_givesTheWeekBack() throws {
        var resets = 0
        var failures: [String] = []
        for slug in ["trail-running", "alpine-skiing", "climbing"] {
            for lifts in 2...4 {
                for deload in [false, true] {
                    let memory = try sportMemory(slug, .offSeason, lifts: lifts)
                    func week() -> (PlanStore, [DayPlan]) {
                        let store = makeStore()
                        if deload { store.overrides.arcDeload = .applied }
                        return (store, store.generate(from: memory, today: monday()).days)
                    }
                    func edit(_ i: Int, in store: PlanStore) throws {
                        let day = try XCTUnwrap(store.plan).days[i]
                        if day.kind == .lift {
                            try accept([.removeSession(dayId: day.id)], in: store)
                            _ = store.generate(from: memory, today: monday())
                        } else {
                            store.setLiftFocus(.push, on: day.date, memory: memory, today: monday())
                        }
                    }
                    func check(_ label: String, _ store: PlanStore, _ before: [DayPlan]) throws {
                        resets += 1
                        let after = changed(before, try XCTUnwrap(store.plan).days, except: [])
                        if !after.isEmpty { failures.append("\(slug) \(lifts) lifts deload \(deload) \(label): \(after)") }
                    }
                    let planned = week().1
                    let edited = planned.indices.filter { planned[$0].kind == .lift || planned[$0].kind == .rest }
                    for i in edited {
                        let (store, days) = week()
                        try edit(i, in: store)
                        store.updateOverrides(memory: memory, today: monday()) { $0.clearDate(days[i].date) }
                        try check("reset \(i)", store, days)
                        _ = store.generate(from: memory, today: monday())
                        try check("reset \(i), rebuilt", store, days)

                        let (evented, first) = week()
                        try edit(i, in: evented)
                        evented.updateOverrides(memory: memory, today: monday()) { o in
                            o.events.append(WeekEvent(date: first[i].date, title: "Race", kind: .race, sport: nil))
                        }
                        evented.updateOverrides(memory: memory, today: monday()) { $0.clearDate(first[i].date) }
                        try check("event and reset \(i)", evented, first)

                        for j in edited where j != i {
                            let (store, days) = week()
                            try edit(j, in: store)
                            let one = try XCTUnwrap(store.plan).days
                            guard one[i].kind == days[i].kind else { continue }
                            try edit(i, in: store)
                            store.updateOverrides(memory: memory, today: monday()) { $0.clearDate(days[i].date) }
                            try check("edit \(j), then \(i) and its reset", store, one)
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(resets, 100)
        XCTAssertTrue(failures.isEmpty, "\(failures.count) of \(resets) resets:\n" + failures.prefix(20).joined(separator: "\n"))
    }

    /// Workout generator 4.38: resetting one side of a drag, or a day whose
    /// booking came after the week was held, leaves the week its lift count.
    func test_resettingADragSideOrALaterEvent_keepsTheLiftCount() throws {
        for lifts in 2...4 {
            let memory = try sportMemory("trail-running", .offSeason, lifts: lifts)
            let days = makeStore().generate(from: memory, today: monday()).days
            for s in days.indices where days[s].kind == .lift {
                for t in days.indices where days[t].kind == .rest {
                    func dragged() throws -> (PlanStore, Int) {
                        let store = makeStore()
                        _ = store.generate(from: memory, today: monday())
                        store.swap(sourceDate: days[s].date, targetDate: days[t].date, memory: memory, today: monday())
                        return (store, try XCTUnwrap(store.plan).days.filter { $0.kind == .lift }.count)
                    }
                    func count(_ store: PlanStore) -> Int { store.plan?.days.filter { $0.kind == .lift }.count ?? 0 }
                    for side in [s, t] {
                        let (store, planned) = try dragged()
                        store.updateOverrides(memory: memory, today: monday()) { $0.clearDate(days[side].date) }
                        XCTAssertEqual(count(store), planned, "\(lifts) lifts, \(s) to \(t), reset \(side)")
                    }
                    for other in days.indices where days[other].kind == .lift && other != s {
                        let (store, planned) = try dragged()
                        store.updateOverrides(memory: memory, today: monday()) { o in
                            o.events.append(WeekEvent(date: days[other].date, title: "Race", kind: .race, sport: nil))
                        }
                        store.updateOverrides(memory: memory, today: monday()) { $0.clearDate(days[other].date) }
                        XCTAssertEqual(count(store), planned, "\(lifts) lifts, \(s) to \(t), event on \(other)")
                    }
                }
            }
        }
    }

    // MARK: - 2.16 Coach edits survive a rebuild

    private func accept(_ edits: [PlanEdit], in store: PlanStore) throws {
        store.applyAccepted(try XCTUnwrap(store.propose(edits)))
    }

    func test_acceptedMove_survivesARebuild() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        try accept([.move(dayId: days[1].id, toDate: days[4].date)], in: store)

        _ = store.generate(from: memory, today: monday())

        XCTAssertEqual(store.plan?.days.map(\.kind), [.sport, .rest, .rest, .sport, .lift, .lift, .rest])
        XCTAssertEqual(day(store, days[4].date)?.title, days[1].title)
    }

    /// Every edit on every day: a rebuild shows the kinds the user accepted.
    /// Skips weeks the planner must change: three hard days in a row, or no
    /// rest day.
    func test_acceptedEdits_keepTheirKindsAfterARebuild() throws {
        var checked = 0
        var failures: [String] = []
        let climbing = try XCTUnwrap(Sport.resolve(slug: "climbing"))
        for slug in ["trail-running", "alpine-skiing"] {
            for season in [SeasonPhase.offSeason, .inSeason] {
                for lifts in 2...4 {
                    let memory = try sportMemory(slug, season, lifts: lifts)
                    let first = makeStore().generate(from: memory, today: monday()).days
                    for i in first.indices {
                        let edits: [(String, (DayPlan, [DayPlan]) -> [PlanEdit])] = [
                            ("lift", { d, _ in [.addSession(date: d.date, kind: .lift, title: "Lift", routineId: nil, sport: nil, note: nil)] }),
                            ("sport", { d, _ in [.swapKind(dayId: d.id, to: .sport, title: "Climb", routineId: nil, sport: climbing, note: nil)] }),
                            ("rest", { d, _ in [.removeSession(dayId: d.id)] }),
                            ("event", { d, _ in [.protectDay(dayId: d.id, eventTitle: "Wedding")] }),
                            ("move", { d, all in [.move(dayId: d.id, toDate: all[(i + 2) % 7].date)] }),
                            ("move and rest", { d, all in [.move(dayId: d.id, toDate: all[(i + 3) % 7].date), .removeSession(dayId: d.id)] }),
                        ]
                        for (name, make) in edits {
                            let store = makeStore()
                            let days = store.generate(from: memory, today: monday()).days
                            let diff = try XCTUnwrap(store.propose(make(days[i], days)))
                            store.applyAccepted(diff)
                            let want = try XCTUnwrap(store.plan)
                            guard !CNSBudgetEngine.violates(want), want.days.contains(where: { $0.kind == .rest }) else { continue }
                            let got = store.generate(from: memory, today: monday())
                            checked += 1
                            if got.days.map(\.kind) != want.days.map(\.kind) || (name == "sport" && got.days[i].sport != climbing)
                                || (name == "event" && got.days[i].title != "Wedding") {
                                failures.append("\(slug) \(season) \(lifts) lifts, \(name) \(i): \(want.days.map(\.kind.rawValue)) -> \(got.days.map(\.kind.rawValue))")
                            }
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 200)
        XCTAssertTrue(failures.isEmpty, "\(failures.count) of \(checked):\n" + failures.prefix(20).joined(separator: "\n"))
    }

    /// User model 2.29: a coach card that turns a rest day into a lift in an
    /// arc deload week builds that lift at the deload's x0.7 sets, as the
    /// week's other lifts are. The same card in a week that declined the
    /// deload gives the same rows at full sets.
    func test_acceptedRestToLift_inADeloadWeek_cutsTheSets() throws {
        var checked = 0
        for slug in ["trail-running", "alpine-skiing", "climbing"] {
            let memory = try sportMemory(slug, .offSeason, lifts: 2)
            let profile = memoryStore(memory)
            defer { withExtendedLifetime(profile) {} }
            func added(_ choice: ArcDeloadChoice) throws -> DayPlan? {
                let store = makeStore()
                store.overrides.arcDeload = choice
                let days = store.generate(from: memory, today: monday()).days
                store.memoryStore = profile
                let rest = try XCTUnwrap(days.first { $0.kind == .rest }, "\(slug): fixture has a rest day")
                try accept([.swapKind(dayId: rest.id, to: .lift, title: "Lift", routineId: nil, sport: nil, note: nil)], in: store)
                return day(store, rest.date)
            }
            let full = try XCTUnwrap(added(.declined))
            let cut = try XCTUnwrap(added(.applied))
            XCTAssertEqual(cut.kind, .lift, slug)
            let fullRows = try XCTUnwrap(full.generatedWorkout?.exercises)
            let cutRows = try XCTUnwrap(cut.generatedWorkout?.exercises)
            XCTAssertFalse(cutRows.isEmpty, slug)
            XCTAssertEqual(cutRows.map(\.exerciseId), fullRows.map(\.exerciseId), "\(slug): same rows")
            XCTAssertEqual(cutRows.map(\.sets),
                           fullRows.map { max(1, min(8, Int((Double($0.sets) * 0.7).rounded()))) },
                           "\(slug): deload sets")
            checked += 1
        }
        XCTAssertEqual(checked, 3)
    }

    /// An event or a day off outranks a day override, so an accepted edit has
    /// to replace it.
    func test_acceptedEdits_replaceAnEventAndADayOff() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        store.updateOverrides(memory: memory, today: monday()) { o in
            o.events.append(WeekEvent(date: days[0].date, title: "Long run", kind: .sportSession, sport: memory.primarySport))
            o.events.append(WeekEvent(date: days[6].date, title: "Race", kind: .race, sport: nil, intensity: .light))
            o.unavailableDays = [Weekday.from(date: days[2].date)]
        }
        let week = try XCTUnwrap(store.plan).days
        try accept([.removeSession(dayId: week[0].id),
                    .addSession(date: week[2].date, kind: .lift, title: "Lift", routineId: nil, sport: nil, note: nil),
                    .move(dayId: week[6].id, toDate: week[4].date)], in: store)

        _ = store.generate(from: memory, today: monday())

        let after = try XCTUnwrap(store.plan).days
        XCTAssertEqual(after[0].kind, .rest)
        XCTAssertEqual(after[2].kind, .lift)
        XCTAssertEqual(after[4].title, "Race")
        XCTAssertNotEqual(after[6].kind, .event)
    }

    /// Minutes change no day's kind, so a shortened day leaves the week free.
    func test_acceptedShorten_holdsNothing() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        try accept([.shorten(dayId: days[1].id, toMinutes: 30)], in: store)
        XCTAssertNil(store.overrides.heldDeal)
        XCTAssertTrue(store.overrides.dayOverrides.isEmpty)
    }

    // MARK: - 2.23 A coach workout card applies to the workout as it stands

    /// A lift day with two exercises to edit, and a pending card on the first.
    private func pendingWorkoutCard(
        in store: PlanStore
    ) throws -> (proposal: CoachWorkoutProposal, date: Date, other: WorkoutChange) {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        _ = store.generate(from: memory, today: monday())
        let lift = try XCTUnwrap(store.plan?.days.first { $0.kind == .lift })
        let rows = try XCTUnwrap(lift.generatedWorkout).exercises
        XCTAssertGreaterThan(rows.count, 1)
        let proposal = CoachWorkoutProposal(
            dateString: DayKeyFormatter.iso.string(from: lift.date),
            changes: [WorkoutChange(op: "adjust", exerciseName: rows[0].name, sets: rows[0].sets + 2)])
        return (proposal, lift.date,
                WorkoutChange(op: "swap", fromName: rows[1].name, toName: "Test Carry"))
    }

    func test_acceptedWorkoutProposal_keepsASwapMadeWhileItWasPending() throws {
        let store = makeStore()
        let card = try pendingWorkoutCard(in: store)
        let shown = try XCTUnwrap(day(store, card.date)?.generatedWorkout)
        let swap = CoachWorkoutProposal(dateString: card.proposal.dateString, changes: [card.other])
        XCTAssertTrue(store.applyWorkoutDiff(WorkoutDiffBuilder.diff(for: swap, workout: shown), on: card.date))
        XCTAssertNotNil(store.applyAccepted(card.proposal))

        let rows = try XCTUnwrap(day(store, card.date)?.generatedWorkout).exercises
        XCTAssertEqual(rows[1].name, "Test Carry", "the swap made while the card waited")
        XCTAssertEqual(rows[0].sets, shown.exercises[0].sets + 2, "the card's own change")
    }

    /// The lift moved away while the card waited: Apply must not put its
    /// workout back on the day it left.
    func test_acceptedWorkoutProposal_leavesADayThatLostItsWorkoutAlone() throws {
        let store = makeStore()
        let card = try pendingWorkoutCard(in: store)
        var plan = try XCTUnwrap(store.plan)
        let idx = try XCTUnwrap(plan.days.firstIndex { Calendar.current.isDate($0.date, inSameDayAs: card.date) })
        plan.days[idx].kind = .rest
        plan.days[idx].generatedWorkout = nil
        store.setPlan(plan)

        XCTAssertNil(store.applyAccepted(card.proposal))
        XCTAssertNil(day(store, card.date)?.generatedWorkout)
    }

    // MARK: - 2.19 A coach card applies to the week as it stands

    /// The card is on screen while the user drags another day. The rebuild
    /// gives every day a new id, so the edit has to be found by its date.
    func test_acceptedProposal_keepsAChangeMadeWhileItWasPending() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        let proposal = CoachProposal(ops: [ProposalOp(op: "remove_session", date: DayKeyFormatter.iso.string(from: days[1].date))])

        store.swap(sourceDate: days[2].date, targetDate: days[3].date, memory: memory, today: monday())
        XCTAssertEqual(store.plan?.days.map(\.kind), [.sport, .lift, .sport, .rest, .rest, .lift, .rest])
        XCTAssertNotNil(store.applyAccepted(proposal))

        let want: [DayKind] = [.sport, .rest, .sport, .rest, .rest, .lift, .rest]
        XCTAssertEqual(store.plan?.days.map(\.kind), want)
        XCTAssertEqual(store.generate(from: memory, today: monday()).days.map(\.kind), want, "the rebuild keeps both changes")
    }

    /// The user already made the change by hand, or the week rolled over.
    func test_acceptedProposal_withNothingLeftToChange_leavesTheWeekAlone() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        let remove = CoachProposal(ops: [ProposalOp(op: "remove_session", date: DayKeyFormatter.iso.string(from: days[1].date))])
        XCTAssertNotNil(store.applyAccepted(remove))
        let plan = store.plan
        let overridden = Set(store.overrides.dayOverrides.keys)

        XCTAssertNil(store.applyAccepted(remove))
        XCTAssertNil(store.applyAccepted(CoachProposal(ops: [ProposalOp(op: "remove_session", date: "2026-05-04")])))
        XCTAssertEqual(store.plan, plan)
        XCTAssertEqual(Set(store.overrides.dayOverrides.keys), overridden)
    }

    // MARK: - 2.18 Coach session details survive a rebuild

    /// A week holding a lift shortened to 30 minutes and a climb with a note.
    private func detailedWeek() throws -> (store: PlanStore, memory: TrainingMemory, days: [DayPlan]) {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        XCTAssertEqual(days.map(\.kind), [.sport, .lift, .rest, .sport, .rest, .lift, .rest], "fixture")
        try accept([.shorten(dayId: days[1].id, toMinutes: 30),
                    .swapKind(dayId: days[3].id, to: .sport, title: "Power endurance", routineId: nil,
                              sport: Sport.resolve(slug: "climbing"), note: "4x8 min climbs")], in: store)
        return (store, memory, days)
    }

    func test_acceptedDetails_surviveARebuild() throws {
        let (store, memory, days) = try detailedWeek()

        _ = store.generate(from: memory, today: monday())

        XCTAssertEqual(day(store, days[1].date)?.durationMinutes, 30)
        XCTAssertNil(day(store, days[5].date)?.durationMinutes)
        let sport = try XCTUnwrap(day(store, days[3].date))
        XCTAssertEqual(sport.sport?.slug, "climbing")
        XCTAssertEqual(sport.title, "Power endurance")
        XCTAssertEqual(sport.notes, "4x8 min climbs")
        XCTAssertNil(day(store, days[0].date)?.notes)
    }

    /// A note on a sport the day already had changes no kind.
    func test_acceptedNote_onTheSameSport_survivesARebuild() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        try accept([.swapKind(dayId: days[0].id, to: .sport, title: "Hills", routineId: nil,
                              sport: days[0].sport, note: "6x60 s uphill")], in: store)

        _ = store.generate(from: memory, today: monday())

        XCTAssertEqual(day(store, days[0].date)?.title, "Hills")
        XCTAssertEqual(day(store, days[0].date)?.notes, "6x60 s uphill")
        XCTAssertNil(store.overrides.heldDeal)
    }

    func test_drag_movesTheDetailsWithTheSession() throws {
        let (store, memory, days) = try detailedWeek()

        store.swap(sourceDate: days[1].date, targetDate: days[4].date, memory: memory, today: monday())
        XCTAssertEqual(day(store, days[4].date)?.durationMinutes, 30)
        XCTAssertNil(store.overrides.details(on: days[1].date))

        store.swap(sourceDate: days[3].date, targetDate: days[6].date, memory: memory, today: monday())
        XCTAssertEqual(day(store, days[6].date)?.title, "Power endurance")
        XCTAssertEqual(day(store, days[6].date)?.notes, "4x8 min climbs")
        XCTAssertNil(store.overrides.details(on: days[3].date))
        XCTAssertEqual(day(store, days[4].date)?.durationMinutes, 30)
    }

    /// The coach moving a detailed day writes what a drag writes.
    func test_acceptedMove_takesTheDetails() throws {
        let (store, memory, days) = try detailedWeek()
        let week = try XCTUnwrap(store.plan).days
        try accept([.move(dayId: week[1].id, toDate: week[4].date)], in: store)

        _ = store.generate(from: memory, today: monday())

        XCTAssertEqual(day(store, days[4].date)?.kind, .lift)
        XCTAssertEqual(day(store, days[4].date)?.durationMinutes, 30)
    }

    /// A kind change or a day reset drops the details, on the saved plan and
    /// on the rebuild.
    func test_kindChangeAndReset_dropTheDetails() throws {
        let (store, memory, days) = try detailedWeek()
        let week = try XCTUnwrap(store.plan).days
        try accept([.swapKind(dayId: week[1].id, to: .sport, title: "Run", routineId: nil,
                              sport: memory.primarySport, note: nil)], in: store)
        XCTAssertNil(day(store, days[1].date)?.durationMinutes)
        try accept([.addSession(date: days[1].date, kind: .lift, title: "Lift", routineId: nil, sport: nil, note: nil)],
                   in: store)
        store.updateOverrides(memory: memory, today: monday()) { $0.clearDate(days[3].date) }

        XCTAssertEqual(day(store, days[1].date)?.kind, .lift)
        XCTAssertNil(day(store, days[1].date)?.durationMinutes)
        XCTAssertNil(day(store, days[3].date)?.notes)
        XCTAssertNil(store.overrides.detailsByDate)
    }

    /// Another sport on the date, from outside the coach, hides the note.
    func test_anotherSportOnTheDate_doesNotShowTheNote() throws {
        let (store, memory, days) = try detailedWeek()
        store.updateOverrides(memory: memory, today: monday()) { o in
            o.events.append(WeekEvent(date: days[3].date, title: "Long run", kind: .sportSession, sport: memory.primarySport))
        }
        XCTAssertEqual(day(store, days[3].date)?.title, "Long run")
        XCTAssertNil(day(store, days[3].date)?.notes)
    }

    // MARK: - 2.22 A shortened lift gets a shorter workout

    private func rows(_ day: DayPlan?) -> [String] {
        (day?.generatedWorkout?.exercises ?? []).map { "\($0.exerciseId) \($0.sets) \($0.reps)" }
    }

    private func sets(_ day: DayPlan?) -> Int {
        (day?.generatedWorkout?.exercises ?? []).reduce(0) { $0 + $1.sets }
    }

    /// The store needs the profile to build a workout when the edit lands.
    private func memoryStore(_ memory: TrainingMemory) -> MemoryStore {
        let s = MemoryStore(defaults: freshDefaults("memory-stub"))
        s.memory = memory
        return s
    }

    /// An authored sport (trail running), the season engine (skiing) and a
    /// complement day, plain and in a deload week: 60 minutes to 30 cuts the
    /// workout on accept, a rebuild keeps that workout, and no other lift
    /// changes.
    func test_shortenedLift_getsASmallerWorkout() throws {
        var checked = 0
        for slug in ["trail-running", "alpine-skiing", "climbing"] {
            for lifts in [2, 4] {
                for deload in [false, true] {
                    let memory = try sportMemory(slug, .offSeason, lifts: lifts)
                    let profile = memoryStore(memory)
                    defer { withExtendedLifetime(profile) {} }
                    let store = makeStore()
                    if deload { store.overrides.arcDeload = .applied }
                    let days = store.generate(from: memory, today: monday()).days
                    store.memoryStore = profile
                    for lift in days where lift.kind == .lift && (lift.generatedWorkout?.estimatedMinutes ?? 0) > 35 {
                        let label = "\(slug) \(lifts) lifts deload \(deload) \(lift.title)"
                        let id = try XCTUnwrap(day(store, lift.date)).id
                        try accept([.shorten(dayId: id, toMinutes: 30)], in: store)
                        let accepted = day(store, lift.date)
                        XCTAssertLessThan(sets(accepted), sets(lift), label)
                        XCTAssertLessThan(accepted?.generatedWorkout?.estimatedMinutes ?? .max,
                                          lift.generatedWorkout?.estimatedMinutes ?? 0, label)
                        XCTAssertFalse(rows(accepted).isEmpty, label)

                        _ = store.generate(from: memory, today: monday())
                        XCTAssertEqual(rows(day(store, lift.date)), rows(accepted), "\(label): rebuild")
                        XCTAssertEqual(day(store, lift.date)?.title, accepted?.title, label)
                        for other in days where other.kind == .lift && other.date != lift.date
                            && day(store, other.date)?.durationMinutes == nil {
                            XCTAssertEqual(rows(day(store, other.date)), rows(other), "\(label): other day")
                        }
                        // Back to the full hour builds the full session again.
                        let again = try XCTUnwrap(day(store, lift.date)).id
                        try accept([.shorten(dayId: again, toMinutes: 60)], in: store)
                        XCTAssertEqual(rows(day(store, lift.date)), rows(lift), "\(label): back to 60")
                        checked += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 8)
    }

    /// A workout the user changed keeps its first rows.
    func test_shortenedLift_keepsAnEditedWorkout() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let profile = memoryStore(memory)
        defer { withExtendedLifetime(profile) {} }
        let store = makeStore()
        let lift = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift })
        store.memoryStore = profile
        var edited = try XCTUnwrap(store.plan)
        let i = try XCTUnwrap(edited.days.firstIndex { $0.id == lift.id })
        edited.days[i].generatedWorkout?.exercises[0].reps = "3"
        edited.days[i].generatedWorkout?.estimatedMinutes = 60
        edited.days[i].generatedWorkout?.refinedByLLMAt = monday()
        store.setPlan(edited)

        try accept([.shorten(dayId: lift.id, toMinutes: 30)], in: store)

        let after = rows(day(store, lift.date))
        XCTAssertLessThan(after.count, rows(edited.days[i]).count)
        XCTAssertEqual(after, Array(rows(edited.days[i]).prefix(after.count)))
        XCTAssertNotNil(day(store, lift.date)?.generatedWorkout?.refinedByLLMAt)
    }

    /// A saved workout is the user's own list, whatever the day's minutes.
    func test_shortenedLift_leavesASavedWorkoutAlone() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let profile = memoryStore(memory)
        defer { withExtendedLifetime(profile) {} }
        let store = makeStore()
        let custom = customStore(with: [CustomRoutine(
            id: "long", name: "Long one",
            exercises: (0..<8).map { customExercise($0, exerciseId: $0 + 1, sets: 5, reps: "5", rest: "2 min") },
            createdAt: monday())])
        store.customStore = custom
        let lift = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift })
        store.memoryStore = profile
        store.updateOverrides(memory: memory, today: monday()) { $0.customRoutineByDate[lift.date] = "long" }
        let before = rows(day(store, lift.date))
        XCTAssertEqual(before.count, 8, "fixture")

        try accept([.shorten(dayId: try XCTUnwrap(day(store, lift.date)).id, toMinutes: 30)], in: store)
        XCTAssertEqual(rows(day(store, lift.date)), before)
        _ = store.generate(from: memory, today: monday())
        XCTAssertEqual(rows(day(store, lift.date)), before)
    }

    /// A check-in rebuilds the day with the minutes it was shortened to.
    func test_shortenedLift_staysShortThroughACheckIn() throws {
        let today = Calendar.current.startOfDay(for: Date())
        var memory = try sportMemory("alpine-skiing", .offSeason, lifts: 4)
        let profile = memoryStore(memory)
        defer { withExtendedLifetime(profile) {} }
        let store = makeStore(today: today)
        let days = store.generate(from: memory, today: today).days
        guard let lift = days.first(where: { $0.kind == .lift && $0.date >= today }) else {
            throw XCTSkip("no lift left this week")
        }
        store.memoryStore = profile
        try accept([.shorten(dayId: lift.id, toMinutes: 30)], in: store)
        let short = try XCTUnwrap(day(store, lift.date)?.generatedWorkout)
        XCTAssertLessThan(short.estimatedMinutes, lift.generatedWorkout?.estimatedMinutes ?? 0)

        memory.soreness = [SorenessEntry(date: lift.date, energy: "low", soreness: "none", areas: [], timeBudget: nil)]
        store.applyRecovery(memory: memory, today: lift.date)
        let eased = try XCTUnwrap(day(store, lift.date)?.generatedWorkout)
        XCTAssertEqual(eased.easedForLowEnergy, true, "fixture")
        XCTAssertLessThanOrEqual(eased.estimatedMinutes, short.estimatedMinutes)
    }

    /// User model 2.31: a check-in rebuilds a focus-chip day as a session of
    /// that focus. Before, the rebuild went back to the rotation session
    /// while the reason line still named the chip. The first ski lift is a
    /// push session in the rotation, so a Legs chip on it shows the
    /// difference.
    func test_focusChipDay_keepsItsFocusThroughACheckIn() throws {
        var memory = try sportMemory("alpine-skiing", .offSeason, lifts: 4)
        let store = makeStore()
        let today = monday()
        let lift = try XCTUnwrap(store.generate(from: memory, today: today).days.first { $0.kind == .lift })
        func leading(_ w: GeneratedWorkout?) -> Set<String> {
            Set((w?.exercises ?? []).prefix(3).flatMap { CoachDatabase.shared.patternsForExercise($0.exerciseId) })
        }
        XCTAssertFalse(leading(lift.generatedWorkout).isDisjoint(with: SportSeasonGenerator.pushPatterns),
                       "fixture: the rotation day leads with pressing")
        store.setLiftFocus(.legs, on: lift.date, memory: memory, today: today)
        let picked = try XCTUnwrap(day(store, lift.date))
        XCTAssertEqual(picked.generatedReason, "You set this day as legs", "fixture")
        XCTAssertTrue(leading(picked.generatedWorkout).isDisjoint(with: SportSeasonGenerator.pushPatterns), "fixture")

        memory.soreness = [SorenessEntry(date: lift.date, energy: "normal", soreness: "high",
                                         areas: ["biceps", "triceps"], timeBudget: nil)]
        store.applyRecovery(memory: memory, today: lift.date)
        let rebuilt = try XCTUnwrap(day(store, lift.date)?.generatedWorkout)
        XCTAssertFalse((rebuilt.blockedAreas ?? []).isEmpty, "the check-in rebuilt the day")
        XCTAssertTrue(leading(rebuilt).isDisjoint(with: SportSeasonGenerator.pushPatterns),
                      "the leg day still leads without pressing: \(rebuilt.exercises.map(\.name))")
        XCTAssertEqual(rebuilt.focus, .legs)
    }

    /// Overrides and plans saved before 2.14 decode without the new fields.
    func test_heldDeal_legacyPayloadsDecode() throws {
        let memory = skiMemory()
        let store = makeStore()
        _ = store.generate(from: memory, today: monday())
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        func without(_ key: String, _ data: Data) throws -> Data {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            json.removeValue(forKey: key)
            return try JSONSerialization.data(withJSONObject: json)
        }
        let plan = try dec.decode(WeekPlan.self, from: without("deal", planEncoder().encode(XCTUnwrap(store.plan))))
        XCTAssertNil(plan.deal)
        XCTAssertEqual(plan.days.count, 7)
        var o = store.overrides
        o.heldDeal = store.plan?.deal
        o.weekTone = .busy
        let old = try dec.decode(WeekOverrides.self, from: without("heldDeal", planEncoder().encode(o)))
        XCTAssertNil(old.heldDeal)
        XCTAssertEqual(old.weekTone, .busy)
    }

    /// 2026-11c 5.4: the `--seed-missed-drop-demo` week (persisted
    /// plan, lift days titled by focus, no lift index), then a lift moved onto
    /// a rest day. The move regenerates the week, so with no primary sport
    /// every lift took the generator's "no-supported-sport" fallback, titled
    /// "Rest". With a supported sport, as every onboarded user has, no lift
    /// day reads "Rest".
    /// The `--seed-missed-drop-demo` week: lift days carry no
    /// `liftIndex`, as the seed writes them.
    private func missedDropSeedStore(tag: String = #function) throws -> (PlanStore, (Int) -> Date) {
        let cal = Calendar.current
        let today = monday()
        func date(_ o: Int) -> Date { cal.date(byAdding: .day, value: o, to: today)! }
        func lift(_ o: Int, _ focus: WorkoutFocus) -> DayPlan {
            DayPlan(date: date(o), kind: .lift, title: focus.title,
                    generatedWorkout: GeneratedWorkout(
                        title: focus.title, summary: "", exercises: [],
                        estimatedMinutes: 60, provenance: "seed", focus: focus),
                    generatedReason: "seed")
        }
        func rest(_ o: Int) -> DayPlan { DayPlan(date: date(o), kind: .rest, title: "Rest") }
        let seeded = WeekPlan(days: [lift(-2, .push), rest(-1), lift(0, .pull), rest(1),
                                     lift(2, .legs), lift(3, .upper), rest(4)],
                              generatedAt: today, inputsHash: "ui-test-seed")
        let defaults = freshDefaults(tag)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        defaults.set(try enc.encode(seeded), forKey: PlanStore.planKey)
        let store = PlanStore(defaults: defaults, today: today)
        XCTAssertEqual(store.plan?.days.count, 7, "seeded plan did not load")
        return (store, date)
    }

    func test_swap_inMissedDropSeedWeek_liftDaysKeepWorkoutTitles() throws {
        let (store, date) = try missedDropSeedStore()
        store.swap(sourceDate: date(0), targetDate: date(1), memory: skiMemory(), today: monday())

        let lifts = try XCTUnwrap(store.plan?.days).filter { $0.kind == .lift }
        XCTAssertFalse(lifts.isEmpty)
        for day in lifts {
            XCTAssertNotEqual(day.title, "Rest", "lift on \(day.date) titled Rest")
        }
        XCTAssertEqual(day(store, date(1))?.kind, .lift)
    }

    /// 11c 5.6: a lift moved in a week saved without lift indices keeps its
    /// session, so the target reads as a move rather than a kind override.
    func test_swap_inMissedDropSeedWeek_targetReadsAsMovedWorkout() throws {
        let (store, date) = try missedDropSeedStore()
        store.swap(sourceDate: date(0), targetDate: date(1), memory: skiMemory(), today: monday())

        let target = try XCTUnwrap(day(store, date(1)))
        XCTAssertEqual(target.kind, .lift)
        XCTAssertEqual(target.generatedReason, "You moved this workout here")
    }

    // MARK: - Planner version stamp (migrateIfStale)

    /// A store opened on a plan saved under `plannerVersion`.
    private func storeWithSavedPlan(plannerVersion: Int?, tag: String = #function) throws -> PlanStore {
        let defaults = freshDefaults(tag)
        var plan = makePlan([.lift, .rest, .lift, .rest, .lift, .rest, .rest], anchoredTo: monday())
        plan.plannerVersion = plannerVersion
        defaults.set(try planEncoder().encode(plan), forKey: "pt_week_plan")
        return PlanStore(defaults: defaults, today: monday())
    }

    func test_migrateIfStale_rebuildsAPlanSavedBeforeTheStamp() throws {
        let memory = skiMemory()
        let store = try storeWithSavedPlan(plannerVersion: nil)
        XCTAssertNil(store.plan?.plannerVersion)

        store.migrateIfStale(memory: memory, today: monday())

        XCTAssertEqual(store.plan?.plannerVersion, Planner.version)
        XCTAssertNotEqual(store.plan?.inputsHash, "fixture")
    }

    func test_migrateIfStale_rebuildsAnOlderPlannerVersion() throws {
        let store = try storeWithSavedPlan(plannerVersion: Planner.version - 1)
        store.migrateIfStale(memory: skiMemory(), today: monday())
        XCTAssertEqual(store.plan?.plannerVersion, Planner.version)
    }

    func test_migrateIfStale_leavesACurrentPlanAlone() throws {
        let store = try storeWithSavedPlan(plannerVersion: Planner.version)
        store.migrateIfStale(memory: skiMemory(), today: monday())
        XCTAssertEqual(store.plan?.inputsHash, "fixture")
    }

    func test_migrateIfStale_skipsDuringAnActiveSession() throws {
        let store = try storeWithSavedPlan(plannerVersion: nil)
        let sessions = emptySessionStore()
        sessions.active = ActiveSession(templateId: "t", name: "Lower A", category: "lift",
                                        startTime: monday(), exercises: [])
        store.sessionStore = sessions

        store.migrateIfStale(memory: skiMemory(), today: monday())

        XCTAssertEqual(store.plan?.inputsHash, "fixture", "rebuilt the week under an active session")
    }

    /// The rebuild keeps a Week-tab move: kept sessions live in overrides.
    func test_migrateIfStale_keepsAMovedSession() throws {
        let memory = skiMemory()
        let store = makeStore()
        _ = store.generate(from: memory, today: monday())
        let days = try XCTUnwrap(store.plan?.days)
        let liftIdx = try XCTUnwrap(days.lastIndex { $0.kind == .lift })
        let restIdx = try XCTUnwrap(days.indices.first { $0 < liftIdx && days[$0].kind == .rest })
        store.swap(sourceDate: days[liftIdx].date, targetDate: days[restIdx].date, memory: memory, today: monday())
        store.plan?.plannerVersion = nil

        store.migrateIfStale(memory: memory, today: monday())

        XCTAssertEqual(store.plan?.plannerVersion, Planner.version)
        XCTAssertEqual(day(store, days[restIdx].date)?.title, days[liftIdx].title)
    }

    /// Plans saved before the field existed decode with a nil stamp.
    func test_weekPlan_legacyPayloadDecodesWithNilVersion() throws {
        let plan = makePlan([.lift, .rest, .lift, .rest, .lift, .rest, .rest], anchoredTo: monday())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: planEncoder().encode(plan)) as? [String: Any])
        XCTAssertNotNil(json.removeValue(forKey: "plannerVersion"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let decoded = try decoder.decode(WeekPlan.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.plannerVersion)
        XCTAssertEqual(decoded.days.map(\.title), plan.days.map(\.title))
    }

    // MARK: - makeGeneratorContext (store wiring)

    func test_makeGeneratorContext_returnsEmptyWhenSessionStoreAbsent() {
        let store = makeStore()
        // Even with soreness on the memory, an unwired sessionStore must
        // short-circuit to .empty — the documented test/preview behavior.
        var memory = gymMemory()
        var sore = SorenessEntry(date: Calendar.current.date(byAdding: .day, value: -1, to: monday())!)
        sore.areas = ["quads"]
        memory.soreness = [sore]

        let ctx = store.makeGeneratorContext(memory: memory, today: monday(), includeParkedSignals: true)
        XCTAssertEqual(ctx, GeneratorContext.empty,
                       "no sessionStore wired → exactly the .empty context")
        XCTAssertTrue(ctx.isEmpty)
    }

    func test_makeGeneratorContext_wiresSessionHistoryIntoPriorBestAndReadiness() {
        let today = monday()
        let store = makeStore()
        let sessions = emptySessionStore()
        sessions.savedSessions = [
            savedSession(name: "Bench Press", weight: "225", reps: "5",
                         startTime: Calendar.current.date(byAdding: .day, value: -3, to: today)!)
        ]
        store.sessionStore = sessions

        let ctx = store.makeGeneratorContext(memory: gymMemory(), today: today)
        XCTAssertEqual(ctx.priorBest["bench press"]?.weight ?? 0, 225, accuracy: 0.001)
        XCTAssertEqual(ctx.priorBest["bench press"]?.reps, 5)
        XCTAssertTrue(ctx.hasReadinessData,
                      "a session 3 days ago is inside the 28-day readiness window")
    }

    func test_makeGeneratorContext_readsSportLogStore() throws {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        store.sessionStore = emptySessionStore()

        let sportLogs = SportLogStore(defaults: freshDefaults("sport-stub"))
        let climbing = try XCTUnwrap(Sport.catalog.first { $0.slug == "climbing" })
        sportLogs.log(sport: climbing, on: cal.date(byAdding: .day, value: -1, to: today)!,
                      durationMinutes: 90, intensity: .hard, now: today)
        sportLogs.log(sport: climbing, on: cal.date(byAdding: .day, value: -2, to: today)!,
                      durationMinutes: 90, intensity: .hard, now: today)
        sportLogs.log(sport: climbing, on: cal.date(byAdding: .day, value: -3, to: today)!,
                      durationMinutes: 60, intensity: .moderate, now: today)
        store.sportLogStore = sportLogs

        let ctx = store.makeGeneratorContext(memory: gymMemory(), today: today)
        XCTAssertTrue(ctx.hasReadinessData,
                      "the store's sport logs reach the context: the moderate day is a readiness event")
    }

    // MARK: - buildGeneratorContext signals (via the public seam)

    func test_generatorContext_sorenessWindow_keepsRecentDropsStale() {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        store.sessionStore = emptySessionStore()

        var memory = gymMemory()
        var recent = SorenessEntry(date: cal.date(byAdding: .day, value: -2, to: today)!)
        recent.areas = ["quads"]
        var stale = SorenessEntry(date: cal.date(byAdding: .day, value: -10, to: today)!)
        stale.areas = ["back"]
        memory.soreness = [recent, stale]

        let ctx = store.makeGeneratorContext(memory: memory, today: today, includeParkedSignals: true)
        XCTAssertTrue(ctx.recentSoreAreas.contains("quads"),
                      "2-day-old soreness is inside the 7-day window")
        XCTAssertFalse(ctx.recentSoreAreas.contains("back"),
                       "10-day-old soreness is outside the 7-day window")
    }

    func test_generatorContext_feedbackHurtAreasFlowThrough() {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        store.sessionStore = emptySessionStore()

        var memory = gymMemory()
        memory.feedback = [FeedbackEntry(
            date: cal.date(byAdding: .day, value: -1, to: today)!,
            sessionId: "s1",
            difficulty: "right",
            hurtAreas: ["Shoulder"],
            notes: nil
        )]

        let ctx = store.makeGeneratorContext(memory: memory, today: today, includeParkedSignals: true)
        XCTAssertTrue(ctx.recentSoreAreas.contains("shoulder"),
                      "hurt areas union into recentSoreAreas, lowercased")
    }

    // MARK: - Dragging a saved workout (user model 2.15)

    private func savedRoutine(_ id: String, exerciseId: Int) -> CustomRoutine {
        CustomRoutine(id: id, name: "Saved \(id)",
                      exercises: [customExercise(0, exerciseId: exerciseId, sets: 4, reps: "6-8", rest: "90s")],
                      createdAt: monday())
    }

    func test_swap_savedWorkoutOntoRest_movesWithItsDay() throws {
        let memory = skiMemory()
        let store = makeStore()
        store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
        let week = store.generate(from: memory, today: monday())
        let lift = try XCTUnwrap(week.days.first { $0.kind == .lift })
        let rest = try XCTUnwrap(week.days.last { $0.kind == .rest })
        let planned = lift.generatedWorkout?.exercises.map(\.exerciseId)
        XCTAssertFalse(try XCTUnwrap(planned).isEmpty, "fixture")
        XCTAssertTrue(store.switchWorkout(on: lift.date, to: "a"))
        store.overrides.setPrescriptionRefresh(.weightsOnly, for: lift.date)

        store.swap(sourceDate: lift.date, targetDate: rest.date, memory: memory, today: monday())

        XCTAssertEqual(day(store, lift.date)?.kind, .rest)
        XCTAssertNil(day(store, lift.date)?.generatedWorkout)
        XCTAssertEqual(day(store, rest.date)?.kind, .lift)
        XCTAssertEqual(day(store, rest.date)?.title, "Saved a")
        XCTAssertEqual(day(store, rest.date)?.generatedWorkout?.exercises.map(\.exerciseId), [101])
        XCTAssertNil(store.overrides.prescriptionRefreshMode(for: lift.date))
        XCTAssertEqual(store.overrides.prescriptionRefreshMode(for: rest.date), .weightsOnly)
        for other in week.days where other.date != lift.date && other.date != rest.date {
            XCTAssertEqual(day(store, other.date)?.kind, other.kind, "\(other.date)")
        }

        // Going back to the planned stop restores the session it displaced.
        XCTAssertTrue(store.switchWorkout(on: rest.date, to: nil))
        XCTAssertEqual(day(store, rest.date)?.generatedWorkout?.exercises.map(\.exerciseId), planned)
    }

    /// Workout generator 4.34: a saved workout tried on a rest day and dragged
    /// away takes the rest day with it. The planned stop shows it before and
    /// after a rebuild, and the week keeps its lift count.
    func test_swap_savedWorkoutOffARestDay_restsAgainAfterTheWheelsReturn() throws {
        let week = makeStore().generate(from: skiMemory(), today: monday())
        let rest = try XCTUnwrap(week.days.last { $0.kind == .rest })
        var drags = 0
        // A profile change deals the week anew with the dragged workout's day
        // counted, so the rebuild after the return deals the lift it owes.
        for profile in [false, true] {
            for target in week.days where target.date != rest.date && target.kind != .event {
                var memory = skiMemory()
                let store = makeStore()
                store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
                store.generate(from: memory, today: monday())
                XCTAssertTrue(store.switchWorkout(on: rest.date, to: "a"))
                store.swap(sourceDate: rest.date, targetDate: target.date, memory: memory, today: monday())
                XCTAssertEqual(day(store, target.date)?.title, "Saved a", "fixture")
                if profile {
                    memory.sessionMinutes = memory.sessionMinutes == 45 ? 60 : 45
                    store.generate(from: memory, today: monday())
                }
                XCTAssertTrue(store.switchWorkout(on: target.date, to: nil))
                let returned = store.plan?.days.map(\.kind)
                store.generate(from: memory, today: monday())

                let after = store.plan?.days.map(\.kind)
                let l = "profile \(profile), \(target.kind) \(target.date)"
                XCTAssertEqual(day(store, target.date)?.kind, .rest, l)
                if !profile { XCTAssertEqual(after, returned, l) }
                XCTAssertEqual(after?.filter { $0 == .lift }.count, week.days.filter { $0.kind == .lift }.count, l)
                drags += 1
            }
        }
        XCTAssertGreaterThan(drags, 0, "nothing to drag")
    }

    /// Workout generator 4.39: a saved workout tried on a rest or sport day,
    /// then dragged, given a focus or both. The planned stop shows that day,
    /// with its sport, before and after a rebuild, and the week keeps its lift
    /// count.
    func test_savedWorkoutOffARestOrSportDay_staysThatDayAfterTheWheelsReturn() throws {
        enum Step: String { case drag, focus }
        var returns: [DayKind: Int] = [:]
        var failures: [String] = []
        for slug in ["trail-running", "alpine-skiing"] {
            for lifts in 2...3 {
                let planned = makeStore().generate(from: try sportMemory(slug, .offSeason, lifts: lifts), today: monday()).days
                for i in planned.indices where planned[i].kind == .rest || planned[i].kind == .sport {
                    for steps in [[Step.focus], [.drag], [.drag, .focus], [.focus, .drag]] {
                        for t in planned.indices where t != i && (steps.contains(.drag) || t == (i + 1) % 7) {
                            // A profile change deals the week anew with the pin counted.
                            for profile in [false, true] {
                                var memory = try sportMemory(slug, .offSeason, lifts: lifts)
                                let store = makeStore()
                                store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
                                _ = store.generate(from: memory, today: monday())
                                XCTAssertTrue(store.switchWorkout(on: planned[i].date, to: "a"))
                                var at = i
                                for step in steps {
                                    switch step {
                                    case .focus:
                                        store.setLiftFocus(.push, on: planned[at].date, memory: memory, today: monday())
                                    case .drag:
                                        store.swap(sourceDate: planned[i].date, targetDate: planned[t].date,
                                                   memory: memory, today: monday())
                                        at = t
                                    }
                                }
                                if profile {
                                    memory.sessionMinutes = memory.sessionMinutes == 45 ? 60 : 45
                                    _ = store.generate(from: memory, today: monday())
                                }
                                let l = "\(slug) \(lifts) lifts, \(planned[i].kind) \(i) \(steps.map(\.rawValue)) to \(at), profile \(profile)"
                                XCTAssertEqual(day(store, planned[at].date)?.title, "Saved a", "\(l): fixture")
                                XCTAssertTrue(store.switchWorkout(on: planned[at].date, to: nil))
                                let returned = try XCTUnwrap(store.plan).days
                                _ = store.generate(from: memory, today: monday())
                                let after = try XCTUnwrap(store.plan).days
                                returns[planned[i].kind, default: 0] += 1
                                for (when, days) in [("returned", returned), ("rebuilt", after)]
                                where days[at].kind != planned[i].kind || days[at].sport?.slug != planned[i].sport?.slug {
                                    failures.append("\(l), \(when): \(days[at].kind) \(days[at].sport?.slug ?? "-")")
                                }
                                if !profile, after.map(\.kind) != returned.map(\.kind) {
                                    failures.append("\(l): \(returned.map(\.kind)) -> \(after.map(\.kind))")
                                }
                                let counts = [planned, after].map { $0.filter { $0.kind == .lift }.count }
                                if counts[0] != counts[1] { failures.append("\(l): \(counts) lifts") }
                            }
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(returns[.rest] ?? 0, 0, "no rest day")
        XCTAssertGreaterThan(returns[.sport] ?? 0, 0, "no sport day")
        XCTAssertTrue(failures.isEmpty, "\(failures.count) failures in \(returns):\n" + failures.prefix(30).joined(separator: "\n"))
    }

    /// Workout generator 4.39: an event or a day off stays on its day when the
    /// saved workout there is dragged away. The planned stop is then the one the
    /// new day had, before and after a rebuild. A second drag gives the week it
    /// gives when the wheel put the workout on that day itself.
    func test_savedWorkoutDraggedOffABookedDay_givesTheNewDayItsOwnStopBack() throws {
        var returns = 0
        var failures: [String] = []
        for booking in ["race", "sport", "travel", "off"] {
            for lifts in 2...3 {
                let memory = try sportMemory("trail-running", .offSeason, lifts: lifts)
                func booked(_ from: Date) -> PlanStore {
                    let store = makeStore()
                    store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
                    _ = store.generate(from: memory, today: monday())
                    store.updateOverrides(memory: memory, today: monday()) { o in
                        switch booking {
                        case "race":   o.events.append(WeekEvent(date: from, title: "Race", kind: .race, sport: nil))
                        case "sport":  o.events.append(WeekEvent(date: from, title: "Run", kind: .sportSession,
                                                                 sport: memory.primarySport))
                        case "travel": o.events.append(WeekEvent(date: from, title: "Trip", kind: .outOfTown, sport: nil))
                        default:       o.unavailableDays.insert(Weekday.from(date: from, calendar: .current))
                        }
                    }
                    return store
                }
                let from = try XCTUnwrap(makeStore().generate(from: memory, today: monday()).days.last { $0.kind == .rest }).date
                let before = try XCTUnwrap(booked(from).plan).days
                let s = try XCTUnwrap(before.firstIndex { $0.date == from })
                for t in before.indices where t != s {
                    for second in [Int?.none] + before.indices.filter({ $0 != s && $0 != t }).map(Optional.some) {
                        let store = booked(from)
                        XCTAssertTrue(store.switchWorkout(on: from, to: "a"))
                        store.swap(sourceDate: from, targetDate: before[t].date, memory: memory, today: monday())
                        let at = second ?? t
                        if let second {
                            store.swap(sourceDate: before[t].date, targetDate: before[second].date, memory: memory, today: monday())
                        }
                        let l = "\(booking) \(lifts) lifts, \(s) to \(t) to \(at)"
                        XCTAssertEqual(day(store, before[at].date)?.title, "Saved a", "\(l): fixture")
                        XCTAssertTrue(store.switchWorkout(on: before[at].date, to: nil))
                        let returned = try XCTUnwrap(store.plan).days
                        _ = store.generate(from: memory, today: monday())
                        let after = try XCTUnwrap(store.plan).days
                        returns += 1
                        // The planner may move another lift while the saved
                        // workout is there, so the other days are not compared.
                        func liftDays(_ days: [DayPlan]) -> Int { days.filter { $0.kind == .lift }.count }
                        var wanted = before
                        if let second {
                            let direct = booked(from)
                            XCTAssertTrue(direct.switchWorkout(on: before[t].date, to: "a"))
                            direct.swap(sourceDate: before[t].date, targetDate: before[second].date,
                                        memory: memory, today: monday())
                            XCTAssertTrue(direct.switchWorkout(on: before[second].date, to: nil))
                            wanted = direct.generate(from: memory, today: monday()).days
                        }
                        let kinds = "\(wanted.map { "\($0.kind)" }) \(returned.map { "\($0.kind)" }) \(after.map { "\($0.kind)" })"
                        if after[at].kind != before[t].kind || after[at].sport?.slug != before[t].sport?.slug
                            || after[s].kind != before[s].kind || liftDays(after) != liftDays(wanted)
                            || returned.map(\.kind) != after.map(\.kind) {
                            failures.append("\(l): \(kinds)")
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(returns, 0)
        XCTAssertTrue(failures.isEmpty, "\(failures.count) failures in \(returns):\n" + failures.prefix(30).joined(separator: "\n"))
    }

    /// Workout generator 4.39: the day the saved workout lands on keeps its own
    /// focus, length and session, and the day off holds no hidden lift.
    func test_savedWorkoutDraggedOffADayOff_keepsTheNewDaysOwnSession() throws {
        var checked = 0
        for lifts in 2...3 {
            for focus in [false, true] {
                let memory = try sportMemory("trail-running", .offSeason, lifts: lifts)
                let planned = makeStore().generate(from: memory, today: monday()).days
                for s in planned.indices where planned[s].kind == .rest {
                    for t in planned.indices where planned[t].kind == .lift {
                        let store = makeStore()
                        store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
                        _ = store.generate(from: memory, today: monday())
                        if focus { store.setLiftFocus(.push, on: planned[t].date, memory: memory, today: monday()) }
                        store.updateOverrides(memory: memory, today: monday()) { o in
                            o.unavailableDays.insert(Weekday.from(date: planned[s].date, calendar: .current))
                            o.setDetails(DayDetails(kind: .lift, minutes: 35), for: planned[t].date)
                        }
                        let before = try XCTUnwrap(store.plan).days
                        guard before[t].kind == .lift else { continue }
                        XCTAssertTrue(store.switchWorkout(on: planned[s].date, to: "a"))
                        store.swap(sourceDate: planned[s].date, targetDate: planned[t].date, memory: memory, today: monday())
                        XCTAssertEqual(day(store, planned[t].date)?.title, "Saved a", "fixture")
                        XCTAssertTrue(store.switchWorkout(on: planned[t].date, to: nil))
                        _ = store.generate(from: memory, today: monday())

                        let l = "\(lifts) lifts, focus \(focus), \(s) to \(t)"
                        let after = try XCTUnwrap(store.plan).days
                        XCTAssertEqual(after[t].title, before[t].title, l)
                        XCTAssertEqual(after[t].liftIndex, before[t].liftIndex, l)
                        XCTAssertEqual(after[t].durationMinutes, 35, l)
                        XCTAssertEqual(store.overrides.override(on: planned[t].date)?.liftFocus, focus ? .push : nil, l)
                        XCTAssertNil(store.overrides.override(on: planned[s].date), l)
                        store.updateOverrides(memory: memory, today: monday()) {
                            $0.unavailableDays.remove(Weekday.from(date: planned[s].date, calendar: .current))
                        }
                        // The same week with the day off and no saved workout.
                        let control = makeStore()
                        _ = control.generate(from: memory, today: monday())
                        if focus { control.setLiftFocus(.push, on: planned[t].date, memory: memory, today: monday()) }
                        for off in [true, false] {
                            control.updateOverrides(memory: memory, today: monday()) { o in
                                let weekday = Weekday.from(date: planned[s].date, calendar: .current)
                                if off { o.unavailableDays.insert(weekday) } else { o.unavailableDays.remove(weekday) }
                            }
                        }
                        XCTAssertEqual(store.plan?.days.filter { $0.kind == .lift }.count,
                                       control.plan?.days.filter { $0.kind == .lift }.count, "\(l), day on again")
                        checked += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 0)
    }

    /// Workout generator 4.39: a focus on a day whose saved workout was cleared
    /// is the user's own lift. The wheel's return leaves its pin.
    func test_focusAfterAClearedSavedWorkout_outlastsTheWheelsReturn() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
        let rest = try XCTUnwrap(store.generate(from: memory, today: monday()).days.last { $0.kind == .rest }).date
        XCTAssertTrue(store.switchWorkout(on: rest, to: "a"))
        store.updateOverrides(memory: memory, today: monday()) { $0.clearDate(rest) }
        store.setLiftFocus(.push, on: rest, memory: memory, today: monday())
        XCTAssertTrue(store.switchWorkout(on: rest, to: "a"))
        XCTAssertTrue(store.switchWorkout(on: rest, to: nil))
        _ = store.generate(from: memory, today: monday())
        XCTAssertEqual(day(store, rest)?.kind, .lift)
        XCTAssertEqual(store.overrides.override(on: rest)?.liftFocus, .push)
    }

    /// Workout generator 4.39: the stop keeps a sport the user picked over the
    /// one the week trains.
    func test_savedWorkoutDraggedOffAnotherSportsDay_keepsThatSport() throws {
        let memory = try sportMemory("trail-running", .offSeason, lifts: 2)
        let store = makeStore()
        store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
        let days = store.generate(from: memory, today: monday()).days
        let from = try XCTUnwrap(days.last { $0.kind == .sport }).date
        let to = try XCTUnwrap(days.first { $0.kind == .lift }).date
        store.updateOverrides(memory: memory, today: monday()) {
            $0.dayOverrides[Calendar.current.startOfDay(for: from)] = .sport(sportSlug: "climbing")
        }
        XCTAssertEqual(day(store, from)?.sport?.slug, "climbing", "fixture")
        XCTAssertTrue(store.switchWorkout(on: from, to: "a"))
        store.swap(sourceDate: from, targetDate: to, memory: memory, today: monday())
        XCTAssertTrue(store.switchWorkout(on: to, to: nil))
        XCTAssertEqual(day(store, to)?.sport?.slug, "climbing")
        _ = store.generate(from: memory, today: monday())
        XCTAssertEqual(day(store, to)?.kind, .sport)
        XCTAssertEqual(day(store, to)?.sport?.slug, "climbing")
    }

    /// Workout generator 4.34: two saved workouts dragged off rest days, one
    /// before the week was dealt anew and one after, both returned with no
    /// rebuild in between. The week still gets its planned lifts.
    func test_swap_twoSavedWorkoutsOffRestDays_keepTheLiftCountAfterBothReturns() throws {
        var memory = skiMemory()
        let store = makeStore()
        store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101), savedRoutine("b", exerciseId: 102)])
        let week = store.generate(from: memory, today: monday())
        let planned = week.days.filter { $0.kind == .lift }.count
        func dragOntoALift(_ id: String) throws -> Date {
            let days = try XCTUnwrap(store.plan).days
            let rest = try XCTUnwrap(days.last { $0.kind == .rest }).date
            let lift = try XCTUnwrap(days.last { $0.kind == .lift && $0.generatedReason != "Your saved workout" }).date
            XCTAssertTrue(store.switchWorkout(on: rest, to: id))
            store.swap(sourceDate: rest, targetDate: lift, memory: memory, today: monday())
            return lift
        }
        let first = try dragOntoALift("a")
        memory.sessionMinutes = memory.sessionMinutes == 45 ? 60 : 45
        store.generate(from: memory, today: monday())
        let second = try dragOntoALift("b")
        XCTAssertEqual(day(store, first)?.title, "Saved a", "fixture")
        XCTAssertEqual(day(store, second)?.title, "Saved b", "fixture")

        let built = try XCTUnwrap(store.plan?.deal?.liftCount)
        XCTAssertTrue(store.switchWorkout(on: first, to: nil))
        XCTAssertTrue(store.switchWorkout(on: second, to: nil))
        // A one-day rebuild before the next deal (a soreness check-in) reads
        // the count the lifts shown were built with.
        XCTAssertEqual(store.plan?.deal?.liftCount, built)
        store.generate(from: memory, today: monday())

        XCTAssertEqual(day(store, first)?.kind, .rest)
        XCTAssertEqual(day(store, second)?.kind, .rest)
        XCTAssertEqual(store.plan?.days.filter { $0.kind == .lift }.count, planned)
    }

    func test_swap_savedWorkoutDraggedThereAndBack() throws {
        let memory = skiMemory()
        let store = makeStore()
        store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
        let week = store.generate(from: memory, today: monday())
        let lift = try XCTUnwrap(week.days.first { $0.kind == .lift })
        let rest = try XCTUnwrap(week.days.last { $0.kind == .rest })
        store.updateOverrides(memory: memory, today: monday()) { $0.customRoutineByDate[lift.date] = "a" }

        store.swap(sourceDate: lift.date, targetDate: rest.date, memory: memory, today: monday())
        store.swap(sourceDate: rest.date, targetDate: lift.date, memory: memory, today: monday())

        XCTAssertEqual(day(store, lift.date)?.title, "Saved a")
        XCTAssertEqual(day(store, rest.date)?.kind, .rest)
    }

    func test_swap_twoSavedWorkouts_tradePlaces() throws {
        let memory = skiMemory()
        let store = makeStore()
        store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101), savedRoutine("b", exerciseId: 102)])
        let lifts = store.generate(from: memory, today: monday()).days.filter { $0.kind == .lift }
        let (first, second) = (lifts[0].date, lifts[1].date)
        store.updateOverrides(memory: memory, today: monday()) {
            $0.customRoutineByDate[first] = "a"
            $0.customRoutineByDate[second] = "b"
        }

        store.swap(sourceDate: first, targetDate: second, memory: memory, today: monday())

        XCTAssertEqual(day(store, first)?.title, "Saved b")
        XCTAssertEqual(day(store, second)?.title, "Saved a")
    }

    /// A saved workout turns the day it lands on into a lift, so it must not
    /// land on a race or a day off.
    func test_swap_savedWorkoutOntoARaceOrADayOff_staysPut() throws {
        let memory = skiMemory()
        for race in [true, false] {
            let store = makeStore()
            store.customStore = customStore(with: [savedRoutine("a", exerciseId: 101)])
            let week = store.generate(from: memory, today: monday())
            let lift = try XCTUnwrap(week.days.first { $0.kind == .lift })
            let rest = try XCTUnwrap(week.days.last { $0.kind == .rest })
            store.updateOverrides(memory: memory, today: monday()) {
                $0.customRoutineByDate[lift.date] = "a"
                if race {
                    $0.events.append(WeekEvent(date: rest.date, title: "Race", kind: .race, intensity: .hard))
                } else {
                    $0.unavailableDays.insert(Weekday.from(date: rest.date))
                }
            }

            store.swap(sourceDate: lift.date, targetDate: rest.date, memory: memory, today: monday())

            XCTAssertEqual(day(store, rest.date)?.kind, race ? .event : .rest, "race \(race)")
            XCTAssertEqual(day(store, lift.date)?.title, "Saved a", "race \(race)")
        }
    }

    // MARK: - Dragging a lift with a focus (user model 2.17)

    func test_swap_liftWithAFocusOntoRest_movesTheFocus() throws {
        let memory = skiMemory()
        let store = makeStore()
        let week = store.generate(from: memory, today: monday())
        let lift = try XCTUnwrap(week.days.first { $0.kind == .lift })
        store.updateOverrides(memory: memory, today: monday()) { $0.dayOverrides[lift.date] = .lift(focus: .push) }
        let rest = try XCTUnwrap(store.plan?.days.last { $0.kind == .rest })

        store.swap(sourceDate: lift.date, targetDate: rest.date, memory: memory, today: monday())

        XCTAssertEqual(day(store, rest.date)?.kind, .lift)
        XCTAssertEqual(store.overrides.override(on: rest.date)?.liftFocus, .push)
        XCTAssertEqual(store.overrides.override(on: lift.date), .rest)

        store.swap(sourceDate: rest.date, targetDate: lift.date, memory: memory, today: monday())
        XCTAssertEqual(store.overrides.override(on: lift.date)?.liftFocus, .push, "dragged back")
        XCTAssertEqual(store.overrides.override(on: rest.date), .rest, "dragged back")
    }

    func test_swap_twoLifts_tradeFocus() throws {
        let memory = skiMemory()
        let store = makeStore()
        let week = store.generate(from: memory, today: monday())
        let first = try XCTUnwrap(week.days.first { $0.kind == .lift }).date
        store.updateOverrides(memory: memory, today: monday()) { $0.dayOverrides[first] = .lift(focus: .legs) }
        let second = try XCTUnwrap(store.plan?.days.first { $0.kind == .lift && $0.date != first }).date

        store.swap(sourceDate: first, targetDate: second, memory: memory, today: monday())

        XCTAssertEqual(store.overrides.override(on: second)?.liftFocus, .legs)
        XCTAssertEqual(store.overrides.override(on: first), .lift())
    }

    // MARK: - Picking a focus (user model 2.20)

    /// A focus on each lift, and a lift added on each rest day, deload weeks
    /// included: no other day changes. Skips an added lift that leaves three
    /// hard days in a row, which the CNS budget fixes.
    func test_setLiftFocus_changesOnlyThatDay() throws {
        var picks: [DayKind: Int] = [:]
        var failures: [String] = []
        for slug in ["trail-running", "alpine-skiing", "climbing"] {
            for season in [SeasonPhase.offSeason, .preSeason, .inSeason] {
                for lifts in 2...5 {
                    for deload in [false, true] {
                        let memory = try sportMemory(slug, season, lifts: lifts)
                        func fresh() -> PlanStore {
                            let store = makeStore()
                            if deload { store.overrides.arcDeload = .applied }
                            _ = store.generate(from: memory, today: monday())
                            return store
                        }
                        let first = try XCTUnwrap(fresh().plan).days
                        for i in first.indices where first[i].kind == .lift || first[i].kind == .rest {
                            if first[i].kind == .rest {
                                var added = try XCTUnwrap(fresh().plan)
                                let lift = try XCTUnwrap(first.first { $0.kind == .lift })
                                added.days[i] = lift
                                added.days[i].date = first[i].date
                                // The last rest day stays a rest day.
                                guard !CNSBudgetEngine.violates(added),
                                      added.days.contains(where: { $0.kind == .rest }) else { continue }
                            }
                            let store = fresh()
                            store.setLiftFocus(.push, on: first[i].date, memory: memory, today: monday())
                            picks[first[i].kind, default: 0] += 1
                            let label = "\(slug) \(season) \(lifts) lifts deload \(deload) day \(i) \(first[i].kind)"
                            for pass in ["pick", "rebuild"] {
                                if pass == "rebuild" { _ = store.generate(from: memory, today: monday()) }
                                let after = try XCTUnwrap(store.plan).days
                                let diff = changed(first, after, except: [i])
                                if !diff.isEmpty { failures.append("\(label) \(pass): \(diff)") }
                                if after[i].kind != .lift { failures.append("\(label) \(pass): day is \(after[i].kind)") }
                            }
                            XCTAssertEqual(store.overrides.override(on: first[i].date), .lift(focus: .push), label)
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(picks[.lift] ?? 0, 100)
        XCTAssertGreaterThan(picks[.rest] ?? 0, 20)
        XCTAssertTrue(failures.isEmpty, "\(failures.count) failures in \(picks):\n" + failures.prefix(30).joined(separator: "\n"))
    }

    /// The week measured in 2.17: Wednesday's lift set to Push moved three
    /// other days.
    func test_setLiftFocus_onAFreshSkiWeek_holdsTheWeek() throws {
        let memory = skiMemory()
        let store = makeStore()
        let days = store.generate(from: memory, today: monday()).days
        for lift in days where lift.kind == .lift {
            store.setLiftFocus(.push, on: lift.date, memory: memory, today: monday())
            XCTAssertEqual(store.plan?.days.map(\.kind), days.map(\.kind), "\(lift.date)")
        }
        XCTAssertEqual(store.overrides.dayOverrides.count, days.filter { $0.kind == .lift }.count)
    }

    // MARK: - Custom-routine overrides (build 105 post-processing)

    func test_generate_customOverride_replacesLiftDayWorkout() throws {
        let today = monday()
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let liftDay = try XCTUnwrap(baseline.days.first { $0.kind == .lift })

        let routine = CustomRoutine(
            id: "rid-legs", name: "Garage Legs",
            exercises: [customExercise(0, exerciseId: 101, sets: 4, reps: "6-8", rest: "90s")],
            createdAt: today)
        store.customStore = customStore(with: [routine])
        store.updateOverrides(today: today) { $0.customRoutineByDate[liftDay.date] = routine.id }

        let regen = store.generate(from: memory, today: today)
        let cal = Calendar.current
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: liftDay.date) })
        XCTAssertEqual(day.title, "Garage Legs")
        XCTAssertEqual(day.kind, .lift)
        XCTAssertNil(day.routineId, "override days drop any bundled-routine reference")
        XCTAssertEqual(day.generatedReason, "Your saved workout")
        XCTAssertEqual(day.generatedWorkout?.provenance, "From your saved workouts")
        XCTAssertEqual(day.generatedWorkout?.exercises.map(\.exerciseId), [101])
    }

    func test_generate_customOverride_leavesNonOverrideDaysUntouched() throws {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let liftDay = try XCTUnwrap(baseline.days.first { $0.kind == .lift })

        let routine = CustomRoutine(
            id: "rid-legs", name: "Garage Legs",
            exercises: [customExercise(0, exerciseId: 101, sets: 3, reps: "10", rest: nil)],
            createdAt: today)
        store.customStore = customStore(with: [routine])
        store.updateOverrides(today: today) { $0.customRoutineByDate[liftDay.date] = routine.id }

        let regen = store.generate(from: memory, today: today)
        XCTAssertEqual(regen.days.count, baseline.days.count)
        for (idx, day) in regen.days.enumerated() where !cal.isDate(day.date, inSameDayAs: liftDay.date) {
            XCTAssertEqual(day.title, baseline.days[idx].title,
                           "non-override day \(idx) title should match the baseline regen")
            XCTAssertEqual(day.kind, baseline.days[idx].kind,
                           "non-override day \(idx) kind should match the baseline regen")
            XCTAssertNotEqual(day.generatedReason, "Your saved workout",
                              "only the override day carries the saved-workout reason")
        }
    }

    func test_generate_customOverride_convertsRestDayToLift() throws {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let restDay = try XCTUnwrap(baseline.days.first { $0.kind == .rest },
                                    "3-lift week should contain a rest day")

        let routine = CustomRoutine(
            id: "rid-extra", name: "Bonus Pump",
            exercises: [customExercise(0, exerciseId: 55, sets: 3, reps: "12", rest: nil)],
            createdAt: today)
        store.customStore = customStore(with: [routine])
        store.updateOverrides(today: today) { $0.customRoutineByDate[restDay.date] = routine.id }

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: restDay.date) })
        XCTAssertEqual(day.kind, .lift,
                       "a custom workout scheduled on a rest day flips the day to lift")
        XCTAssertEqual(day.title, "Bonus Pump")
        XCTAssertNotNil(day.generatedWorkout)
    }

    func test_generate_customOverride_missingRoutineIdIsNoop() throws {
        let today = monday()
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let liftDay = try XCTUnwrap(baseline.days.first { $0.kind == .lift })

        // customStore is wired but holds no routine with this id (deleted).
        store.customStore = customStore(with: [])
        store.updateOverrides(today: today) { $0.customRoutineByDate[liftDay.date] = "ghost-id" }

        let regen = store.generate(from: memory, today: today)
        XCTAssertEqual(regen.days.map(\.title), baseline.days.map(\.title),
                       "a dangling routine id must leave every day as the planner built it")
        XCTAssertFalse(regen.days.contains { $0.generatedReason == "Your saved workout" })
    }

    func test_generate_customOverride_withoutCustomStoreIsNoop() throws {
        let today = monday()
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let liftDay = try XCTUnwrap(baseline.days.first { $0.kind == .lift })

        // Override recorded but no customStore wired (pre-build-105 regression path).
        store.updateOverrides(today: today) { $0.customRoutineByDate[liftDay.date] = "rid-legs" }

        let regen = store.generate(from: memory, today: today)
        XCTAssertEqual(regen.days.map(\.title), baseline.days.map(\.title),
                       "no customStore → override picks gracefully have no effect")
        XCTAssertFalse(regen.days.contains { $0.generatedReason == "Your saved workout" })
    }

    // MARK: - composeWorkout(fromCustom:) mapping (via the override path)

    func test_composeFromCustom_mapsPrescriptionsAndParsesRest() throws {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let targetDate = baseline.days[0].date

        let routine = CustomRoutine(
            id: "rid-map", name: "Mapping Check",
            exercises: [
                customExercise(0, exerciseId: 11, sets: 4, reps: "6-8", rest: "2:00", notes: "slow eccentric"),
                customExercise(1, exerciseId: 22, sets: nil, reps: nil, rest: nil),
                customExercise(2, exerciseId: 33, sets: 3, reps: "10", rest: "90s"),
                customExercise(3, exerciseId: 44, sets: 3, reps: "12", rest: "1 min"),
            ],
            createdAt: today)
        store.customStore = customStore(with: [routine])
        store.updateOverrides(today: today) { $0.customRoutineByDate[targetDate] = routine.id }

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: targetDate) })
        let workout = try XCTUnwrap(day.generatedWorkout)

        XCTAssertEqual(workout.title, "Mapping Check")
        XCTAssertEqual(workout.exercises.count, 4)

        // Exercise 0: fully specified.
        let ex0 = workout.exercises[0]
        XCTAssertEqual(ex0.id, "custom-rid-map-0")
        XCTAssertEqual(ex0.exerciseId, 11)
        XCTAssertEqual(ex0.sets, 4)
        XCTAssertEqual(ex0.reps, "6-8")
        XCTAssertEqual(ex0.restSeconds, 120, "\"2:00\" parses as minutes:seconds")
        XCTAssertEqual(ex0.notes, "slow eccentric")
        XCTAssertFalse(ex0.isCompound)
        XCTAssertNil(ex0.pattern)
        XCTAssertNil(ex0.rpe)
        XCTAssertNil(ex0.tempo)
        XCTAssertEqual(ex0.source, .recipe)

        // Exercise 1: bare → fallback prescription.
        let ex1 = workout.exercises[1]
        XCTAssertEqual(ex1.sets, 3, "nil sets falls back to 3")
        XCTAssertEqual(ex1.reps, "8-12", "nil reps falls back to 8-12")
        XCTAssertEqual(ex1.restSeconds, 90, "nil rest falls back to 90s")
        XCTAssertNil(ex1.notes)

        // Rest-string variants.
        XCTAssertEqual(workout.exercises[2].restSeconds, 90, "\"90s\" parses to 90")
        XCTAssertEqual(workout.exercises[3].restSeconds, 60, "\"1 min\" parses to 60")

        // Duration estimate: 13 sets × 90s / 60 = 19 min.
        XCTAssertEqual(workout.estimatedMinutes, 19)
        XCTAssertEqual(workout.summary, "4 movements · ~19 min")
    }

    /// The override-exclusion contract from PlanStore+LLMRefinement: a
    /// custom-composed workout carries nil refinedByLLMAt AND the candidate
    /// filter skips the override day, so the background LLM pass can never
    /// reroll the user's saved-workout pick.
    func test_composeFromCustom_nilRefinedByLLMAt_excludedFromRefinementCandidates() throws {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let liftDay = try XCTUnwrap(baseline.days.first { $0.kind == .lift })

        let routine = CustomRoutine(
            id: "rid-pin", name: "Pinned Day",
            exercises: [customExercise(0, exerciseId: 7, sets: 3, reps: "8", rest: nil)],
            createdAt: today)
        store.customStore = customStore(with: [routine])
        store.updateOverrides(today: today) { $0.customRoutineByDate[liftDay.date] = routine.id }

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: liftDay.date) })
        XCTAssertNil(day.generatedWorkout?.refinedByLLMAt,
                     "custom-composed workouts must NOT look LLM-refined")

        let candidates = store.refinementCandidates(in: regen)
        XCTAssertFalse(candidates.contains { cal.isDate($0.day.date, inSameDayAs: liftDay.date) },
                       "the override day must be excluded from refinement candidates")
        XCTAssertFalse(candidates.isEmpty,
                       "the other lift days remain refinement candidates")
        for candidate in candidates {
            XCTAssertEqual(candidate.day.kind, .lift)
            XCTAssertNil(candidate.day.generatedWorkout?.refinedByLLMAt)
        }

        // Already-refined days drop out too (refinement is per-plan-version).
        var refinedPlan = regen
        let candidateIdx = try XCTUnwrap(candidates.first?.index)
        refinedPlan.days[candidateIdx].generatedWorkout?.refinedByLLMAt = today
        let after = store.refinementCandidates(in: refinedPlan)
        XCTAssertEqual(after.count, candidates.count - 1,
                       "stamping refinedByLLMAt removes that day from the candidate set")
    }

    func test_composeFromCustom_emptyNameAndSingleExerciseFallbacks() throws {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let targetDate = baseline.days[0].date

        let routine = CustomRoutine(
            id: "rid-unnamed", name: "",
            exercises: [customExercise(0, exerciseId: 9, sets: nil, reps: nil, rest: nil)],
            createdAt: today)
        store.customStore = customStore(with: [routine])
        store.updateOverrides(today: today) { $0.customRoutineByDate[targetDate] = routine.id }

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: targetDate) })
        XCTAssertEqual(day.title, "Custom workout", "empty routine name falls back")
        XCTAssertEqual(day.generatedWorkout?.title, "Custom workout")
        XCTAssertEqual(day.generatedWorkout?.summary, "1 movement · ~15 min",
                       "singular movement label + 15-minute floor on the estimate")
        XCTAssertEqual(day.generatedWorkout?.estimatedMinutes, 15)
    }

    // MARK: - captureRolloverIfNeeded

    func test_captureRollover_capturesPastWeekOnce_idempotentOnRepeat() {
        let today = monday()
        let cal = Calendar.current
        let lastMonday = cal.date(byAdding: .day, value: -7, to: today)!
        let store = makeStore()
        // Assign directly (not setPlan) so nothing has snapshotted yet —
        // mirrors a persisted plan loaded from a prior week.
        store.plan = makePlan([.lift, .rest, .lift, .rest, .lift, .rest, .rest],
                              anchoredTo: lastMonday)

        store.captureRolloverIfNeeded(today: today)
        XCTAssertEqual(store.pastPlans.count, 1)
        XCTAssertTrue(cal.isDate(store.pastPlans[0].weekStart, inSameDayAs: lastMonday))
        XCTAssertEqual(store.pastPlans[0].capturedAt, today)

        // Repeat call (e.g. app re-foregrounded Tuesday) — no second capture,
        // and the original snapshot is preserved, not replaced.
        store.captureRolloverIfNeeded(today: cal.date(byAdding: .day, value: 1, to: today)!)
        XCTAssertEqual(store.pastPlans.count, 1, "rollover capture is once per week transition")
        XCTAssertEqual(store.pastPlans[0].capturedAt, today,
                       "repeat call must not re-capture over the existing snapshot")
    }

    func test_captureRollover_skipsCurrentWeekPlan() {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        store.plan = makePlan([.lift, .rest, .lift, .rest, .lift, .rest, .rest],
                              anchoredTo: today)

        // Mid-week call against the in-flight week — setPlan owns that capture.
        store.captureRolloverIfNeeded(today: cal.date(byAdding: .day, value: 2, to: today)!)
        XCTAssertTrue(store.pastPlans.isEmpty,
                      "the current week must not be snapshotted by the rollover path")
    }

    func test_captureRollover_noopWithoutPlan() {
        let store = makeStore()
        XCTAssertNil(store.plan)
        store.captureRolloverIfNeeded(today: monday())
        XCTAssertTrue(store.pastPlans.isEmpty)
    }

    func test_init_capturesRolloverFromPersistedPriorWeekPlan() throws {
        let today = monday()
        let cal = Calendar.current
        let lastMonday = cal.date(byAdding: .day, value: -7, to: today)!
        let defaults = freshDefaults()

        // Persist a prior-week plan the way PlanStore would have.
        let stalePlan = makePlan([.lift, .rest, .lift, .rest, .lift, .rest, .rest],
                                 anchoredTo: lastMonday, hash: "prior-week")
        defaults.set(try planEncoder().encode(stalePlan), forKey: "pt_week_plan")

        // Opening the app on the new Monday: init must snapshot the old week.
        let store = PlanStore(defaults: defaults, today: today)
        XCTAssertEqual(store.pastPlans.count, 1)
        XCTAssertTrue(cal.isDate(store.pastPlans[0].weekStart, inSameDayAs: lastMonday))
        XCTAssertEqual(store.plan?.inputsHash, "prior-week",
                       "the stale plan stays loaded — capture doesn't clear it")
    }

    // MARK: - reloadFromDefaults

    func test_reloadFromDefaults_roundTripsPlanAndOverrides() {
        let today = monday()
        let defaults = freshDefaults()
        let store = PlanStore(defaults: defaults, today: today)
        let memory = gymMemory()
        let generated = store.generate(from: memory, today: today)
        store.updateOverrides(today: today) { o in
            o.unavailableDays.insert(.friday)
            o.customRoutineByDate[today] = "rid-1"
        }

        // Clobber the in-memory state WITHOUT touching defaults — simulates
        // the live store having drifted from what a backup-restore just wrote.
        store.plan = nil
        store.overrides = WeekOverrides(weekStart: today.addingTimeInterval(-7 * 86_400))

        store.reloadFromDefaults(today: today)
        XCTAssertEqual(store.plan?.inputsHash, generated.inputsHash)
        XCTAssertEqual(store.plan?.days.map(\.title), generated.days.map(\.title))
        XCTAssertTrue(store.overrides.unavailableDays.contains(.friday))
        XCTAssertEqual(store.overrides.customRoutineId(for: today), "rid-1")
        XCTAssertTrue(Calendar.current.isDate(store.overrides.weekStart, inSameDayAs: today))
    }

    func test_reloadFromDefaults_corruptBlobsYieldSafeEmptyState() {
        let today = monday()
        let defaults = freshDefaults()
        let store = PlanStore(defaults: defaults, today: today)
        _ = store.generate(from: gymMemory(), today: today)
        XCTAssertNotNil(store.plan)

        defaults.set(Data("definitely not json".utf8), forKey: "pt_week_plan")
        defaults.set(Data([0xFF, 0x00, 0x42]), forKey: "pt_week_overrides")

        store.reloadFromDefaults(today: today)
        XCTAssertNil(store.plan, "undecodable plan blob → nil plan, no crash")
        XCTAssertTrue(Calendar.current.isDate(store.overrides.weekStart, inSameDayAs: today))
        XCTAssertTrue(store.overrides.dayOverrides.isEmpty)
        XCTAssertTrue(store.overrides.customRoutineByDate.isEmpty)
    }

    func test_reloadFromDefaults_absentKeysClearPlan() {
        let today = monday()
        let defaults = freshDefaults()
        let store = PlanStore(defaults: defaults, today: today)
        _ = store.generate(from: gymMemory(), today: today)
        XCTAssertNotNil(store.plan)

        defaults.removeObject(forKey: "pt_week_plan")
        defaults.removeObject(forKey: "pt_week_overrides")

        store.reloadFromDefaults(today: today)
        XCTAssertNil(store.plan, "a restore that wiped the plan key must clear the live plan")
        XCTAssertTrue(store.overrides.unavailableDays.isEmpty)
    }

    func test_reloadFromDefaults_staleWeekOverridesResetToCurrentWeek() throws {
        let today = monday()
        let cal = Calendar.current
        let lastMonday = cal.date(byAdding: .day, value: -7, to: today)!
        let defaults = freshDefaults()
        let store = PlanStore(defaults: defaults, today: today)

        // Persist overrides anchored to LAST week — fresh-every-week semantics
        // say these must be discarded on reload.
        var stale = WeekOverrides(weekStart: lastMonday)
        stale.unavailableDays.insert(.friday)
        defaults.set(try planEncoder().encode(stale), forKey: "pt_week_overrides")

        store.reloadFromDefaults(today: today)
        XCTAssertTrue(cal.isDate(store.overrides.weekStart, inSameDayAs: today),
                      "stale weekStart → fresh overrides anchored to the current Monday")
        XCTAssertTrue(store.overrides.unavailableDays.isEmpty,
                      "last week's unavailable days must not leak into this week")
    }

    // MARK: - Prescription refresh (shape B of the saved-workout load options)

    /// Two REAL coach.db exercises from the horizontal-push pool — refresh
    /// tests must resolve real rows (a fake id hits the dangling-id keep
    /// path) and priorBest keys on the real lowercased name.
    private func realPushPair() throws -> (a: Exercise, b: Exercise) {
        let pool = CoachDatabase.shared.exercises(matchingPattern: "horizontal-push")
        let a = try XCTUnwrap(pool.first, "coach.db must have horizontal-push exercises")
        let b = try XCTUnwrap(pool.dropFirst().first)
        return (a, b)
    }

    /// Store with a 2-exercise custom routine scheduled on the first lift
    /// day, plus the given refresh mode. Returns the override date.
    private func refreshFixture(mode: PrescriptionRefreshMode?,
                                notes: String? = nil,
                                today: Date) throws -> (store: PlanStore, memory: TrainingMemory, date: Date) {
        let (a, b) = try realPushPair()
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let liftDay = try XCTUnwrap(baseline.days.first { $0.kind == .lift })

        let routine = CustomRoutine(
            id: "rid-refresh",
            name: "Refresh Check",
            exercises: [
                CustomRoutineExercise(id: "cex-0", exerciseId: a.id, name: a.name,
                                      position: 0, sets: 4, reps: "8-12", rest: "90s",
                                      notes: notes, supersetGroup: nil),
                CustomRoutineExercise(id: "cex-1", exerciseId: b.id, name: b.name,
                                      position: 1, sets: 3, reps: "10", rest: "60s",
                                      notes: nil, supersetGroup: nil),
            ],
            createdAt: today)
        store.customStore = customStore(with: [routine])
        store.updateOverrides(today: today) {
            $0.customRoutineByDate[liftDay.date] = routine.id
            if let mode { $0.setPrescriptionRefresh(mode, for: liftDay.date) }
        }
        return (store, memory, liftDay.date)
    }

    func test_generate_refreshFull_keepsExerciseIdentityAndOrder() throws {
        let today = monday()
        let cal = Calendar.current
        let (a, b) = try realPushPair()
        let (store, memory, date) = try refreshFixture(mode: .fullRefresh, today: today)

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: date) })
        let workout = try XCTUnwrap(day.generatedWorkout)

        XCTAssertEqual(workout.exercises.map(\.exerciseId), [a.id, b.id],
                       "fullRefresh must never re-pick or reorder exercises")
        XCTAssertEqual(workout.exercises.map(\.name), [a.name, b.name])
        XCTAssertEqual(workout.exercises.map(\.id), ["custom-rid-refresh-0", "custom-rid-refresh-1"],
                       "stored row ids survive (session pairing depends on them)")
    }

    func test_generate_refreshFull_appliesGeneratorPrescriptions_andKeepsUserNote() throws {
        let today = monday()
        let cal = Calendar.current
        let (store, memory, date) = try refreshFixture(
            mode: .fullRefresh, notes: "keep elbows in", today: today)

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: date) })
        let row0 = try XCTUnwrap(day.generatedWorkout?.exercises.first)

        // A generator-grade marker compose never produces: the RPE cue. Tempo
        // follows the season demand scheme, which sets one only for explosive
        // and eccentric work, so a pressing row has none.
        XCTAssertNotNil(row0.rpe, "fullRefresh rows carry the generator's RPE cue")
        // The user's own note is merged, not clobbered.
        XCTAssertTrue(row0.notes?.contains("keep elbows in") == true,
                      "user note must survive the refresh; got \(row0.notes ?? "nil")")
        XCTAssertNil(day.generatedWorkout?.refinedByLLMAt,
                     "refreshed workouts must NOT look LLM-refined")
    }

    func test_generate_refreshFull_survivesSecondGenerate_andIsDeterministic() throws {
        let today = monday()
        let cal = Calendar.current
        let (store, memory, date) = try refreshFixture(mode: .fullRefresh, today: today)

        let first = store.generate(from: memory, today: today)
        let second = store.generate(from: memory, today: today)
        let d1 = try XCTUnwrap(first.days.first { cal.isDate($0.date, inSameDayAs: date) })
        let d2 = try XCTUnwrap(second.days.first { cal.isDate($0.date, inSameDayAs: date) })

        XCTAssertEqual(d1.generatedWorkout?.exercises, d2.generatedWorkout?.exercises,
                       "the refresh is re-derived identically on every generate()")
    }

    func test_generate_refreshWeightsOnly_preservesSetsRepsRest_recomputesTarget() throws {
        let today = monday()
        let cal = Calendar.current
        let (a, _) = try realPushPair()
        let (store, memory, date) = try refreshFixture(mode: .weightsOnly, today: today)
        let sessions = emptySessionStore()
        sessions.savedSessions = [
            savedSession(name: a.name, weight: "225", reps: "5",
                         startTime: cal.date(byAdding: .day, value: -3, to: today)!)
        ]
        store.sessionStore = sessions

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: date) })
        let row0 = try XCTUnwrap(day.generatedWorkout?.exercises.first)

        XCTAssertEqual(row0.sets, 4, "weightsOnly keeps stored sets")
        XCTAssertEqual(row0.reps, "8-12", "weightsOnly keeps stored reps")
        XCTAssertEqual(row0.restSeconds, 90, "weightsOnly keeps stored rest")
        XCTAssertNil(row0.rpe, "weightsOnly must not add prescription cues")
        XCTAssertNil(row0.tempo)
        XCTAssertTrue(row0.notes?.contains("target:") == true,
                      "weightsOnly recomputes the overload target; got \(row0.notes ?? "nil")")
    }

    func test_generate_refreshWeightsOnly_noPriorBest_leavesRowUntouched() throws {
        let today = monday()
        let cal = Calendar.current
        let (store, memory, date) = try refreshFixture(mode: .weightsOnly, today: today)
        // No sessionStore wired → empty context → no priorBest.

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: date) })
        let row0 = try XCTUnwrap(day.generatedWorkout?.exercises.first)

        XCTAssertEqual(row0.sets, 4)
        XCTAssertEqual(row0.reps, "8-12")
        XCTAssertEqual(row0.restSeconds, 90)
        XCTAssertNil(row0.notes, "no priorBest and no user note → row unchanged")
    }

    func test_generate_refresh_unresolvableExerciseId_keepsStoredRow() throws {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let liftDay = try XCTUnwrap(baseline.days.first { $0.kind == .lift })

        let routine = CustomRoutine(
            id: "rid-dangle", name: "Dangling",
            exercises: [CustomRoutineExercise(id: "cex-0", exerciseId: 999_999,
                                              name: "Ghost Press", position: 0,
                                              sets: 5, reps: "6", rest: "120s",
                                              notes: nil, supersetGroup: nil)],
            createdAt: today)
        store.customStore = customStore(with: [routine])
        store.updateOverrides(today: today) {
            $0.customRoutineByDate[liftDay.date] = routine.id
            $0.setPrescriptionRefresh(.fullRefresh, for: liftDay.date)
        }

        let regen = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: liftDay.date) })
        let row = try XCTUnwrap(day.generatedWorkout?.exercises.first)

        XCTAssertEqual(row.sets, 5, "unresolvable id keeps the stored prescription")
        XCTAssertEqual(row.reps, "6")
        XCTAssertEqual(row.restSeconds, 120)
        XCTAssertNil(row.rpe)
    }

    func test_generate_refreshWithoutCustomOverride_isNoop() throws {
        let today = monday()
        let cal = Calendar.current
        let store = makeStore()
        let memory = gymMemory()
        let baseline = store.generate(from: memory, today: today)
        let liftDay = try XCTUnwrap(baseline.days.first { $0.kind == .lift })

        // Refresh intent WITHOUT a custom override on the date.
        store.updateOverrides(today: today) {
            $0.setPrescriptionRefresh(.fullRefresh, for: liftDay.date)
        }
        let regen = store.generate(from: memory, today: today)
        let before = try XCTUnwrap(baseline.days.first { cal.isDate($0.date, inSameDayAs: liftDay.date) })
        let after = try XCTUnwrap(regen.days.first { cal.isDate($0.date, inSameDayAs: liftDay.date) })

        XCTAssertEqual(before.generatedWorkout?.exercises, after.generatedWorkout?.exercises,
                       "refresh is gated on the custom override existing")
    }

    func test_refreshedDay_excludedFromRefinementCandidates() throws {
        let today = monday()
        let cal = Calendar.current
        let (store, memory, date) = try refreshFixture(mode: .fullRefresh, today: today)

        let regen = store.generate(from: memory, today: today)
        let candidates = store.refinementCandidates(in: regen)
        XCTAssertFalse(candidates.contains { cal.isDate($0.day.date, inSameDayAs: date) },
                       "a refreshed custom day stays excluded from LLM refinement")
    }

    // MARK: - Staged next-week plan (T0-8)

    /// The Weekly Check-In plans NEXT week. Staging must not disturb the
    /// in-flight week — `plan.today()` matches by date, so installing next
    /// week's days immediately would blank Today until Monday.
    func test_stagePlan_doesNotReplaceCurrentWeek() {
        let today = monday()
        let cal = Calendar.current
        let nextMonday = cal.date(byAdding: .day, value: 7, to: today)!
        let store = makeStore(today: today)
        let current = makePlan([.lift, .rest, .lift, .rest, .lift, .rest, .rest],
                               anchoredTo: today)
        store.setPlan(current)

        let staged = makePlan([.rest, .lift, .rest, .lift, .rest, .lift, .rest],
                              anchoredTo: nextMonday, hash: "staged")
        var o = WeekOverrides(weekStart: nextMonday)
        o.unavailableDays = [.wednesday]
        store.stagePlan(staged, overrides: o)

        XCTAssertNotNil(store.plan?.today(now: today), "current week still resolves Today")
        XCTAssertEqual(store.plan?.inputsHash, "fixture", "live plan untouched by staging")
        XCTAssertEqual(store.pendingPlan?.inputsHash, "staged")
        XCTAssertEqual(store.overrides.unavailableDays, [], "this week's overrides untouched")
    }

    /// Once the staged week actually begins, promotion installs both the plan
    /// and the overrides it was built against — the half that used to be
    /// discarded, since PlanStore resets overrides stamped for another week.
    func test_promotePending_installsPlanAndOverrides_whenWeekArrives() {
        let today = monday()
        let cal = Calendar.current
        let nextMonday = cal.date(byAdding: .day, value: 7, to: today)!
        let store = makeStore(today: today)
        let staged = makePlan([.rest, .lift, .rest, .lift, .rest, .lift, .rest],
                              anchoredTo: nextMonday, hash: "staged")
        var o = WeekOverrides(weekStart: nextMonday)
        o.unavailableDays = [.wednesday]
        store.stagePlan(staged, overrides: o)

        store.promotePendingIfDue(today: nextMonday)

        XCTAssertEqual(store.plan?.inputsHash, "staged", "staged plan is now live")
        XCTAssertEqual(store.overrides.unavailableDays, [.wednesday],
                       "the constraints entered during check-in survived the rollover")
        XCTAssertNil(store.pendingPlan, "slot consumed on promotion")
        XCTAssertNil(store.pendingOverrides)
    }

    /// A staged plan whose week came and went while the app was closed must be
    /// dropped, never installed over a later week.
    func test_promotePending_dropsStaleStagedPlan() {
        let today = monday()
        let cal = Calendar.current
        let nextMonday = cal.date(byAdding: .day, value: 7, to: today)!
        let twoWeeksOn = cal.date(byAdding: .day, value: 14, to: today)!
        let store = makeStore(today: today)
        let current = makePlan([.lift, .rest, .lift, .rest, .lift, .rest, .rest],
                               anchoredTo: today)
        store.setPlan(current)
        store.stagePlan(makePlan([.rest, .lift, .rest, .lift, .rest, .lift, .rest],
                                 anchoredTo: nextMonday, hash: "staged"),
                        overrides: WeekOverrides(weekStart: nextMonday))

        store.promotePendingIfDue(today: twoWeeksOn)

        XCTAssertNil(store.pendingPlan, "stale staged plan is discarded")
        XCTAssertEqual(store.plan?.inputsHash, "fixture",
                       "a week-old staged plan never overwrites the live one")
    }

    /// Staging survives a relaunch: the slot is persisted, and a store created
    /// once the week has arrived promotes it during init.
    func test_stagedPlan_persistsAndPromotesOnNextLaunch() {
        let today = monday()
        let cal = Calendar.current
        let nextMonday = cal.date(byAdding: .day, value: 7, to: today)!
        let suite = "PlanStoreSeamsTests.staged.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let first = PlanStore(defaults: defaults, today: today)
        var o = WeekOverrides(weekStart: nextMonday)
        o.unavailableDays = [.friday]
        first.stagePlan(makePlan([.rest, .lift, .rest, .lift, .rest, .lift, .rest],
                                 anchoredTo: nextMonday, hash: "staged"),
                        overrides: o)

        let relaunched = PlanStore(defaults: defaults, today: nextMonday)

        XCTAssertEqual(relaunched.plan?.inputsHash, "staged",
                       "init promotes a staged plan whose week has begun")
        XCTAssertEqual(relaunched.overrides.unavailableDays, [.friday])
        XCTAssertNil(relaunched.pendingPlan)
    }

    // MARK: - Sample workouts on Today's wheel (2026-09-04)

    /// A new user has no saved workouts, so the wheel offers one sample per
    /// season for their sport. The sample is a real generator run against a
    /// season-swapped copy of the profile: deterministic, non-empty, and
    /// subject to the same injury and equipment filters as a real plan.
    func test_sampleSwitch_stashesPlannedDayAndRestores() throws {
        let defaults = UserDefaults(suiteName: "PlanStoreSeamsTests.sample.\(UUID().uuidString)")!
        var memory = TrainingMemory()
        memory.primarySport = Sport.resolve(slug: "alpine-skiing")
        memory.onboardedAt = Date()
        memory.liftDaysPerWeek = 3
        let store = PlanStore(defaults: defaults)
        let today = Date()
        _ = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(store.plan?.today())
        let plannedTitle = day.title

        // Build a sample the way TodayScreen does.
        var mem = memory; let sport = mem.primarySport!
        mem.seasonsBySport[sport] = .preSeason; mem.defaultSeason = .preSeason
        mem.planClock = today
        let sample = WorkoutGenerator.generateLift(
            liftIndex: 0, totalLifts: 3, memory: mem, profile: DemographicProfile.from(mem),
            hashSeed: "sample-alpine-skiing-pre_season")
        XCTAssertFalse(sample.exercises.isEmpty)

        XCTAssertTrue(store.switchWorkout(on: today, toSampleId: "sample:pre_season",
                                          workout: sample, title: "Pre-season sample"))
        XCTAssertEqual(store.plan?.today()?.title, "Pre-season sample")
        XCTAssertEqual(store.overrides.customRoutineId(for: today), "sample:pre_season")

        // Back to the plan restores the displaced day exactly.
        XCTAssertTrue(store.switchWorkout(on: today, to: nil))
        XCTAssertEqual(store.plan?.today()?.title, plannedTitle)
        XCTAssertNil(store.overrides.customRoutineId(for: today))
    }

    /// Showcase 2.2. A showcase stop rides the sample seam: the planner's day
    /// is stashed once, the day reads as the showcase routine with its own
    /// reason, and the planned stop restores the displaced day exactly.
    func test_showcaseSwitch_stashesPlannedDayAndRestores() throws {
        let defaults = freshDefaults()
        var memory = gymMemory()
        memory.onboardedAt = Date()
        let store = PlanStore(defaults: defaults)
        let today = Date()
        _ = store.generate(from: memory, today: today)
        let day = try XCTUnwrap(store.plan?.today())
        let plannedTitle = day.title
        let plannedWorkout = day.generatedWorkout
        let plannedReason = day.generatedReason

        let showcase = try XCTUnwrap(ShowcaseRoutines.workout(
            routineId: 573, memory: memory, profile: DemographicProfile.from(memory)))
        let option = WorkoutWheelOption.showcase(routineId: 573, workout: showcase)
        XCTAssertEqual(option.id, "showcase:573")

        XCTAssertTrue(store.switchWorkout(on: today, toSampleId: option.id, workout: showcase,
                                          title: option.title, reason: PlanStore.showcaseReason))
        let switched = try XCTUnwrap(store.plan?.today())
        XCTAssertEqual(switched.title, option.title)
        XCTAssertEqual(switched.generatedWorkout, showcase)
        XCTAssertEqual(switched.generatedReason, "A showcase session")
        XCTAssertEqual(switched.kind, .lift)
        XCTAssertEqual(store.overrides.customRoutineId(for: today), "showcase:573")

        // A second switch must not overwrite the stash with the first showcase.
        let lower = try XCTUnwrap(ShowcaseRoutines.workout(
            routineId: 574, memory: memory, profile: DemographicProfile.from(memory)))
        XCTAssertTrue(store.switchWorkout(on: today, toSampleId: "showcase:574", workout: lower,
                                          title: lower.title, reason: PlanStore.showcaseReason))

        XCTAssertTrue(store.switchWorkout(on: today, to: nil))
        let restored = try XCTUnwrap(store.plan?.today())
        XCTAssertEqual(restored.title, plannedTitle)
        XCTAssertEqual(restored.generatedWorkout, plannedWorkout)
        XCTAssertEqual(restored.generatedReason, plannedReason)
        XCTAssertNil(store.overrides.customRoutineId(for: today))
    }

    /// Showcase 2.2. Planned, showcase, saved, samples, cut at the cap. With
    /// the cap reached, samples are the group that loses its slots.
    func test_wheelOrderPlannedShowcaseSavedSamples() {
        func stop(_ id: String) -> WorkoutWheelOption {
            WorkoutWheelOption(id: id, title: id, subtitle: nil, routineId: nil)
        }
        let showcase = ShowcaseRoutines.ids.map { stop(WorkoutWheelOption.showcaseId($0)) }
        let samples = [SeasonPhase.offSeason, .preSeason, .inSeason].map { stop(WorkoutWheelOption.sampleId($0)) }

        let fewSaved = WorkoutWheelOption.ordered(
            planned: stop(WorkoutWheelOption.plannedId), showcase: showcase,
            saved: [stop("a"), stop("b")], samples: samples, cap: TodayScreen.wheelCap)
        XCTAssertEqual(fewSaved.map(\.id), [
            "__planned__", "showcase:573", "showcase:574", "showcase:575", "showcase:576",
            "a", "b", "sample:off_season", "sample:pre_season", "sample:in_season",
        ])

        let manySaved = WorkoutWheelOption.ordered(
            planned: stop(WorkoutWheelOption.plannedId), showcase: showcase,
            saved: (1...6).map { stop("s\($0)") }, samples: samples, cap: TodayScreen.wheelCap)
        XCTAssertEqual(manySaved.count, 10)
        XCTAssertEqual(manySaved.map(\.id).suffix(5), ["s1", "s2", "s3", "s4", "s5"])
        XCTAssertFalse(manySaved.contains { $0.id.hasPrefix(WorkoutWheelOption.samplePrefix) })
    }

    /// Item 6. The wheel's promise is that a new user can swipe through what
    /// each season's training looks like. Generated raw, that promise was false
    /// for every authored sport: a bodyweight thru-hiker got "Thru Hike
    /// Durability Circuit" for all five seasons, and even a full-gym user gets
    /// the same routine for two seasons whose coach.db phase labels overlap.
    /// The wheel now runs candidates through `distinctSamples`; this pins that
    /// what survives is pairwise distinct, for every plannable sport and for
    /// both a full gym and a bodyweight-only profile, and that at least one
    /// sample survives.
    func test_wheelSamplesAreDistinctForEveryPlannableSport() {
        let sports = SportCatalog.outdoorAuthoredSlugs.sorted() + ["alpine-skiing", "snowboarding", "climbing"]
        for slug in sports where SportCatalog.isPlannable(slug) {
            for gear in [[Equipment.fullGym], [.bodyweight]] {
                var mem = TrainingMemory()
                mem.primarySport = Sport.resolve(slug: slug)
                mem.equipment = gear
                let sport = mem.primarySport!
                let candidates: [(SeasonPhase, GeneratedWorkout)] = SeasonPhase.allCases.map { season in
                    var m = mem; m.seasonsBySport[sport] = season; m.defaultSeason = season
                    // Reads no clock: no phase start, onboarding date or season months set.
                    return (season, WorkoutGenerator.generateLift(
                        liftIndex: 0, totalLifts: max(1, m.liftDaysPerWeek), memory: m,
                        profile: DemographicProfile.from(m), hashSeed: "sample-\(sport.slug)-\(season.rawValue)"))
                }
                let distinct = WorkoutWheelOption.distinctSamples(candidates, excluding: nil)
                let ctx = "[\(slug)/\(gear.map(\.rawValue).joined(separator: "+"))]"
                XCTAssertGreaterThanOrEqual(distinct.count, 1, "\(ctx) no sample survives")
                let sigs = distinct.map { WorkoutWheelOption.sampleSignature($0.1) }
                XCTAssertEqual(Set(sigs).count, sigs.count, "\(ctx) distinctSamples left duplicates")
                print("WHEEL-SAMPLES \(ctx) \(distinct.count) of \(candidates.count) seasons are distinct sessions")
            }
        }
    }

    func test_distinctSamplesDropsCopiesAndThePlannedStop() {
        var mem = TrainingMemory()
        mem.primarySport = Sport.resolve(slug: "climbing")
        mem.equipment = [.fullGym]
        let sport = mem.primarySport!
        func gen(_ s: SeasonPhase) -> GeneratedWorkout {
            var m = mem; m.seasonsBySport[sport] = s; m.defaultSeason = s
            // Reads no clock: no phase start, onboarding date or season months set.
            return WorkoutGenerator.generateLift(liftIndex: 0, totalLifts: 3, memory: m,
                                                 profile: DemographicProfile.from(m), hashSeed: "sample-climbing-\(s.rawValue)")
        }
        let off = gen(.offSeason), inS = gen(.inSeason)
        // a duplicate candidate collapses to one; the planned stop is never offered as a sample
        let kept = WorkoutWheelOption.distinctSamples([(.offSeason, off), (.preSeason, off), (.inSeason, inS)], excluding: inS)
        XCTAssertEqual(kept.map(\.0), [.offSeason])
    }

    func test_sampleIsDeterministicPerSeason() {
        var mem = TrainingMemory()
        mem.primarySport = Sport.resolve(slug: "climbing")
        let sport = mem.primarySport!
        func gen(_ s: SeasonPhase) -> GeneratedWorkout {
            var m = mem; m.seasonsBySport[sport] = s; m.defaultSeason = s
            // Reads no clock: no phase start, onboarding date or season months set.
            return WorkoutGenerator.generateLift(liftIndex: 0, totalLifts: 3, memory: m,
                                                 profile: DemographicProfile.from(m),
                                                 hashSeed: "sample-climbing-\(s.rawValue)")
        }
        XCTAssertEqual(gen(.offSeason), gen(.offSeason), "same season, same sample")
        XCTAssertNotEqual(gen(.offSeason).exercises.map(\.name), gen(.inSeason).exercises.map(\.name),
                          "different seasons should read as different training")
    }
}
