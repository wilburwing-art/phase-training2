// PlanStoreAutoReshuffleTests.swift — user model 2.2.
//
// The foreground autopilot resolves missed lift days without a tap, and an
// auto move can be undone from the entry it logged.

import XCTest
@testable import PhaseTraining

final class PlanStoreAutoReshuffleTests: XCTestCase {

    private let cal = Calendar.current

    private func monday() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11
        return cal.date(from: c)!
    }

    private func day(_ offset: Int) -> Date {
        cal.date(byAdding: .day, value: offset, to: monday())!
    }

    private func freshStore(today: Date) -> PlanStore {
        let suite = "auto-reshuffle-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = PlanStore(defaults: defaults, today: today)
        store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "auto-stub-\(UUID())")!)
        return store
    }

    private func makePlan(_ kinds: [DayKind]) -> WeekPlan {
        precondition(kinds.count == 7)
        let days = (0..<7).map { i -> DayPlan in
            let kind = kinds[i]
            let title = kind == .lift ? "Push day" : kind == .sport ? "Climb" : "Rest"
            return DayPlan(
                date: day(i), kind: kind, title: title, routineId: nil,
                generatedWorkout: kind == .lift ? GeneratedWorkout(
                    title: title, summary: "", exercises: [],
                    estimatedMinutes: 60, provenance: "") : nil
            )
        }
        return WeekPlan(days: days, generatedAt: Date(), inputsHash: "test")
    }

    private func dayOn(_ date: Date, in store: PlanStore) -> DayPlan? {
        store.plan?.days.first { cal.isDate($0.date, inSameDayAs: date) }
    }

    /// Kind per weekday, Monday first. Coverage of the week, independent of ids.
    private func kinds(_ store: PlanStore) -> [DayKind] {
        (store.plan?.days ?? []).sorted { $0.date < $1.date }.map(\.kind)
    }

    // MARK: - 1. Move

    func test_missedLift_movesToFreeRestDay() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let liftId = dayOn(day(1), in: store)!.id

        let written = store.autoApplyMissedReshuffles(now: thu)

        XCTAssertEqual(written.count, 1)
        XCTAssertEqual(dayOn(thu, in: store)?.id, liftId, "the missed lift now sits on Thursday")
        XCTAssertEqual(dayOn(day(1), in: store)?.kind, .rest, "the rest day took Tuesday")
        XCTAssertEqual(store.plan?.days.filter { $0.kind == .lift }.count, 1, "no lift day added or lost")
        XCTAssertEqual(store.missedWorkouts.count, 1)
        let entry = store.missedWorkouts[0]
        XCTAssertTrue(cal.isDate(entry.date, inSameDayAs: day(1)))
        guard case .reshuffledTo(let to) = entry.resolution else {
            return XCTFail("expected reshuffledTo, got \(entry.resolution)")
        }
        XCTAssertTrue(cal.isDate(to, inSameDayAs: thu))
        XCTAssertEqual(entry.auto?.movedDayId, liftId)
        XCTAssertNil(entry.auto?.undoneAt)
        XCTAssertEqual(store.midWeekReshuffleCount, 1)
        XCTAssertEqual(written.first?.id, entry.id)
    }

    // MARK: - 2. No valid target

    func test_noValidTarget_logsDroppedAndLeavesPlan() {
        let wed = day(2)
        let store = freshStore(today: wed)
        // Four lift days trips the drop rule.
        store.setPlan(makePlan([.lift, .rest, .lift, .rest, .lift, .lift, .rest]))
        let before = store.plan

        store.autoApplyMissedReshuffles(now: wed)

        XCTAssertEqual(store.plan, before, "a drop changes nothing in the plan")
        XCTAssertEqual(store.missedWorkouts.count, 1)
        XCTAssertEqual(store.missedWorkouts[0].resolution, .dropped)
        XCTAssertNotNil(store.missedWorkouts[0].auto)
        XCTAssertNil(store.missedWorkouts[0].auto?.movedDayId)
        XCTAssertEqual(store.midWeekReshuffleCount, 0, "a drop uses no reshuffle")
    }

    func test_noFutureRestDay_logsDropped() {
        let fri = day(4)
        let store = freshStore(today: fri)
        // Every day from Friday on is a sport day or protected, so no rest
        // slot can host the missed lift.
        var plan = makePlan([.rest, .lift, .rest, .rest, .sport, .sport, .rest])
        plan.days[6].protected = true
        store.setPlan(plan)
        let before = store.plan

        store.autoApplyMissedReshuffles(now: fri)

        XCTAssertEqual(store.plan, before)
        XCTAssertEqual(store.missedWorkouts.first?.resolution, .dropped)
        XCTAssertNotNil(store.missedWorkouts.first?.auto)
        XCTAssertNil(store.missedWorkouts.first?.auto?.movedDayId)
    }

    // MARK: - 3. Weekly cap

    func test_atWeeklyCap_logsDropped() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        store.midWeekReshuffleCount = PlanStore.weeklyReshuffleCap
        let before = store.plan

        store.autoApplyMissedReshuffles(now: thu)

        XCTAssertEqual(store.plan, before)
        XCTAssertEqual(store.missedWorkouts.first?.resolution, .dropped)
        XCTAssertNil(store.missedWorkouts.first?.auto?.movedDayId)
        XCTAssertEqual(store.midWeekReshuffleCount, PlanStore.weeklyReshuffleCap,
                       "the counter never passes the cap")
    }

    // MARK: - 4. Two misses

    func test_twoMisses_resolvedOldestFirstAgainstUpdatedPlan() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.lift, .lift, .rest, .rest, .rest, .rest, .rest]))
        let monId = dayOn(day(0), in: store)!.id
        let tueId = dayOn(day(1), in: store)!.id

        let written = store.autoApplyMissedReshuffles(now: thu)

        XCTAssertEqual(written.count, 2)
        XCTAssertTrue(cal.isDate(written[0].date, inSameDayAs: day(0)), "Monday is resolved first")
        XCTAssertTrue(cal.isDate(written[1].date, inSameDayAs: day(1)))
        // Monday takes Thursday. Friday is then next to a lift, so Tuesday
        // skips it and lands on Saturday: proof it saw the updated plan.
        XCTAssertEqual(dayOn(thu, in: store)?.id, monId)
        XCTAssertEqual(dayOn(day(5), in: store)?.id, tueId)
        XCTAssertEqual(written[0].auto?.movedDayId, monId)
        XCTAssertEqual(written[1].auto?.movedDayId, tueId)
        XCTAssertEqual(kinds(store), [.rest, .rest, .rest, .lift, .rest, .lift, .rest])
        XCTAssertEqual(store.midWeekReshuffleCount, 2)
        // No two lift days stacked back to back after the moves.
        let k = kinds(store)
        for i in 1..<k.count { XCTAssertFalse(k[i] == .lift && k[i - 1] == .lift) }
    }

    func test_threeMisses_thirdHitsTheCapAndDrops() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.lift, .lift, .lift, .rest, .rest, .rest, .rest]))

        let written = store.autoApplyMissedReshuffles(now: thu)

        XCTAssertEqual(written.count, 3)
        XCTAssertEqual(store.midWeekReshuffleCount, PlanStore.weeklyReshuffleCap)
        let moved = written.filter { if case .reshuffledTo = $0.resolution { return true }; return false }
        XCTAssertEqual(moved.count, PlanStore.weeklyReshuffleCap)
        XCTAssertTrue(cal.isDate(written[2].date, inSameDayAs: day(2)))
        XCTAssertEqual(written[2].resolution, .dropped)
        XCTAssertNil(written[2].auto?.movedDayId)
        // Wednesday still had a slot (Thursday follows the missed day), so the
        // drop came from the cap.
        XCTAssertFalse(MissedWorkoutAutopilot.proposeReshuffle(
            missedDate: day(2), plan: store.plan!, overrides: store.overrides,
            remainingBudget: 1, now: thu).isEmpty)
        XCTAssertEqual(store.plan?.days.filter { $0.kind == .lift }.count, 3,
                       "moves never add or remove lift days")
    }

    // MARK: - 5. Idempotent

    func test_secondCall_writesNothing() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        store.autoApplyMissedReshuffles(now: thu)
        let plan = store.plan
        let log = store.missedWorkouts

        XCTAssertTrue(store.autoApplyMissedReshuffles(now: thu).isEmpty)
        XCTAssertEqual(store.plan, plan)
        XCTAssertEqual(store.missedWorkouts, log)
        XCTAssertEqual(store.midWeekReshuffleCount, 1)
    }

    // MARK: - 6. Sport day

    func test_missedSportDay_staysPending() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .sport, .rest, .rest, .rest, .rest, .rest]))
        let before = store.plan

        XCTAssertTrue(store.autoApplyMissedReshuffles(now: thu).isEmpty)
        XCTAssertTrue(store.missedWorkouts.isEmpty)
        XCTAssertEqual(store.plan, before)
        XCTAssertEqual(store.pendingMissedWorkouts(now: thu).count, 1,
                       "the sport miss is still offered in the check-in")
    }

    // MARK: - 7. Active session

    func test_activeSession_doesNothing() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        store.sessionStore?.active = ActiveSession(templateId: "t", name: "Lower A", category: "lift",
                                                   startTime: thu, exercises: [])
        let before = store.plan

        XCTAssertTrue(store.autoApplyMissedReshuffles(now: thu).isEmpty)
        XCTAssertTrue(store.missedWorkouts.isEmpty)
        XCTAssertEqual(store.plan, before)
        XCTAssertEqual(store.midWeekReshuffleCount, 0)
    }

    // MARK: - 8. Undo

    func test_undo_restoresPlanAndRefundsReshuffle() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let liftId = dayOn(day(1), in: store)!.id
        let restId = dayOn(thu, in: store)!.id
        guard let entry = store.autoApplyMissedReshuffles(now: thu).first else {
            return XCTFail("expected an auto move")
        }

        let undoAt = thu.addingTimeInterval(3_600)
        XCTAssertTrue(store.undoAutoReshuffle(entryId: entry.id, now: undoAt))

        XCTAssertEqual(dayOn(day(1), in: store)?.id, liftId, "lift back on the missed date")
        XCTAssertEqual(dayOn(thu, in: store)?.id, restId, "rest back on the target")
        XCTAssertEqual(kinds(store), [.rest, .lift, .rest, .rest, .rest, .rest, .rest])
        XCTAssertEqual(store.missedWorkouts.count, 1)
        let undone = store.missedWorkouts[0]
        XCTAssertEqual(undone.id, entry.id)
        XCTAssertEqual(undone.date, entry.date)
        XCTAssertEqual(undone.loggedAt, entry.loggedAt)
        XCTAssertEqual(undone.resolution, .userDismissed)
        XCTAssertEqual(undone.auto?.movedDayId, liftId)
        XCTAssertEqual(undone.auto?.undoneAt, undoAt)
        XCTAssertEqual(store.midWeekReshuffleCount, 0)

        let plan = store.plan
        XCTAssertTrue(store.autoApplyMissedReshuffles(now: undoAt).isEmpty,
                      "an undone date is not moved again")
        XCTAssertEqual(store.plan, plan)
        XCTAssertFalse(store.undoAutoReshuffle(entryId: entry.id, now: undoAt), "undo runs once")
    }

    func test_undoRefund_isPersisted() {
        let suite = "auto-reshuffle-persist-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let thu = day(3)
        do {
            let store = PlanStore(defaults: defaults, today: thu)
            store.sessionStore = SessionStore(defaults: UserDefaults(suiteName: "auto-stub-\(UUID())")!)
            store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
            let entry = store.autoApplyMissedReshuffles(now: thu)[0]
            XCTAssertTrue(store.undoAutoReshuffle(entryId: entry.id, now: thu))
        }
        let reopened = PlanStore(defaults: defaults, today: thu)
        XCTAssertEqual(reopened.midWeekReshuffleCount, 0)
        XCTAssertEqual(reopened.missedWorkouts.first?.resolution, .userDismissed)
        XCTAssertNotNil(reopened.missedWorkouts.first?.auto?.undoneAt)
    }

    // MARK: - 9. Undo refused

    func test_undo_refusedOncePassedTarget() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let entry = store.autoApplyMissedReshuffles(now: thu)[0]
        let plan = store.plan

        XCTAssertFalse(store.undoAutoReshuffle(entryId: entry.id, now: day(4)))
        XCTAssertEqual(store.plan, plan)
        XCTAssertEqual(store.missedWorkouts, [entry])
        XCTAssertEqual(store.midWeekReshuffleCount, 1)
    }

    func test_undo_refusedWhenMovedDayIsGone() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let entry = store.autoApplyMissedReshuffles(now: thu)[0]
        // A rebuilt week carries fresh day ids.
        store.setPlan(makePlan([.rest, .rest, .rest, .lift, .rest, .rest, .rest]))
        let plan = store.plan

        XCTAssertFalse(store.undoAutoReshuffle(entryId: entry.id, now: thu))
        XCTAssertEqual(store.plan, plan)
        XCTAssertEqual(store.missedWorkouts, [entry])
        XCTAssertEqual(store.midWeekReshuffleCount, 1)
    }

    func test_undo_refusedForDropsAndCheckInEntriesAndActiveSession() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))

        // A check-in accept from an older build carries no auto record.
        store.autoApplyMissedReshuffles(now: thu)
        store.missedWorkouts[0].auto = nil
        let manual = store.missedWorkouts[0]
        XCTAssertNil(manual.auto)
        XCTAssertFalse(store.undoAutoReshuffle(entryId: manual.id, now: thu))

        // An auto drop has nothing to undo.
        let dropStore = freshStore(today: thu)
        dropStore.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        dropStore.midWeekReshuffleCount = PlanStore.weeklyReshuffleCap
        let drop = dropStore.autoApplyMissedReshuffles(now: thu)[0]
        XCTAssertFalse(dropStore.undoAutoReshuffle(entryId: drop.id, now: thu))

        // An auto move is held while a session is active.
        let activeStore = freshStore(today: thu)
        activeStore.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let moved = activeStore.autoApplyMissedReshuffles(now: thu)[0]
        activeStore.sessionStore?.active = ActiveSession(templateId: "t", name: "Lower A", category: "lift",
                                                         startTime: thu, exercises: [])
        let plan = activeStore.plan
        XCTAssertFalse(activeStore.undoAutoReshuffle(entryId: moved.id, now: thu))
        XCTAssertEqual(activeStore.plan, plan)

        XCTAssertFalse(store.undoAutoReshuffle(entryId: UUID(), now: thu), "unknown entry id")
    }

    // MARK: - 2.3 Read helpers

    func test_autoMoves_mapsMovedDay_andFollowsUndoAndTargetPassing() {
        let thu = day(3)
        let store = freshStore(today: thu)
        store.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let liftId = dayOn(day(1), in: store)!.id
        let entry = store.autoApplyMissedReshuffles(now: thu)[0]

        let moves = store.autoMoves(now: thu)
        XCTAssertEqual(moves.count, 1)
        let move = moves[liftId]
        XCTAssertEqual(move?.entryId, entry.id)
        XCTAssertEqual(move?.movedDayId, liftId)
        XCTAssertTrue(cal.isDate(move!.from, inSameDayAs: day(1)))
        XCTAssertTrue(cal.isDate(move!.to, inSameDayAs: thu))
        XCTAssertEqual(move?.canUndo, true)

        XCTAssertEqual(store.autoMoves(now: day(4))[liftId]?.canUndo, false,
                       "no undo once the target has passed")

        XCTAssertTrue(store.undoAutoReshuffle(entryId: entry.id, now: thu))
        XCTAssertTrue(store.autoMoves(now: thu).isEmpty)
    }

    func test_autoMoves_ignoresCheckInEntryAndAutoDrop() {
        let thu = day(3)
        let manualStore = freshStore(today: thu)
        manualStore.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        manualStore.autoApplyMissedReshuffles(now: thu)
        manualStore.missedWorkouts[0].auto = nil
        XCTAssertEqual(manualStore.missedWorkouts.count, 1)
        XCTAssertTrue(manualStore.autoMoves(now: thu).isEmpty)

        let dropStore = freshStore(today: thu)
        dropStore.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        dropStore.midWeekReshuffleCount = PlanStore.weeklyReshuffleCap
        XCTAssertEqual(dropStore.autoApplyMissedReshuffles(now: thu).count, 1)
        XCTAssertTrue(dropStore.autoMoves(now: thu).isEmpty)
    }

    func test_checkInMisses_listsAutoEntriesInPlanWeek_oldestFirst() {
        let fri = day(4)
        let store = freshStore(today: fri)
        store.setPlan(makePlan([.rest, .lift, .lift, .sport, .rest, .rest, .rest]))
        let movedId = dayOn(day(1), in: store)!.id
        func entry(_ offset: Int, _ resolution: MissResolution,
                   auto: MissedWorkoutEntry.AutoResolution?) -> MissedWorkoutEntry {
            MissedWorkoutEntry(date: day(offset), plannedKind: .lift, plannedTitle: "Push day",
                               resolution: resolution, loggedAt: fri, auto: auto)
        }
        let drop = entry(2, .dropped, auto: .init(movedDayId: nil))
        let undone = entry(1, .userDismissed,
                           auto: .init(movedDayId: movedId, undoneAt: fri, movedTo: day(4)))
        let moved = entry(0, .reshuffledTo(day(4)), auto: .init(movedDayId: UUID()))
        let manual = entry(2, .dropped, auto: nil)
        let before = entry(-3, .dropped, auto: .init(movedDayId: nil))
        store.missedWorkouts = [drop, undone, moved, manual, before]

        let misses = store.checkInMisses(now: fri)

        XCTAssertEqual(misses.resolved.map(\.id), [moved.id, undone.id, drop.id],
                       "auto entries inside the plan week, oldest first; the check-in entry and the earlier-week entry are left out")
        XCTAssertEqual(misses.pending.map(\.kind), [.sport])
        XCTAssertFalse(misses.isEmpty)
    }

    func test_canUndoAutoReshuffle_agreesWithUndoOnEachRefusal() {
        let thu = day(3)

        let passed = freshStore(today: thu)
        passed.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let passedEntry = passed.autoApplyMissedReshuffles(now: thu)[0]
        XCTAssertTrue(passed.canUndoAutoReshuffle(entryId: passedEntry.id, now: thu))
        XCTAssertFalse(passed.canUndoAutoReshuffle(entryId: passedEntry.id, now: day(4)))
        XCTAssertFalse(passed.undoAutoReshuffle(entryId: passedEntry.id, now: day(4)))

        let gone = freshStore(today: thu)
        gone.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let goneEntry = gone.autoApplyMissedReshuffles(now: thu)[0]
        gone.setPlan(makePlan([.rest, .rest, .rest, .lift, .rest, .rest, .rest]))
        XCTAssertFalse(gone.canUndoAutoReshuffle(entryId: goneEntry.id, now: thu))
        XCTAssertFalse(gone.undoAutoReshuffle(entryId: goneEntry.id, now: thu))

        let manual = freshStore(today: thu)
        manual.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        manual.autoApplyMissedReshuffles(now: thu)
        manual.missedWorkouts[0].auto = nil
        let manualId = manual.missedWorkouts[0].id
        XCTAssertFalse(manual.canUndoAutoReshuffle(entryId: manualId, now: thu))
        XCTAssertFalse(manual.undoAutoReshuffle(entryId: manualId, now: thu))

        let drop = freshStore(today: thu)
        drop.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        drop.midWeekReshuffleCount = PlanStore.weeklyReshuffleCap
        let dropId = drop.autoApplyMissedReshuffles(now: thu)[0].id
        XCTAssertFalse(drop.canUndoAutoReshuffle(entryId: dropId, now: thu))
        XCTAssertFalse(drop.undoAutoReshuffle(entryId: dropId, now: thu))

        let active = freshStore(today: thu)
        active.setPlan(makePlan([.rest, .lift, .rest, .rest, .rest, .rest, .rest]))
        let activeId = active.autoApplyMissedReshuffles(now: thu)[0].id
        active.sessionStore?.active = ActiveSession(templateId: "t", name: "Lower A", category: "lift",
                                                    startTime: thu, exercises: [])
        XCTAssertFalse(active.canUndoAutoReshuffle(entryId: activeId, now: thu))
        XCTAssertFalse(active.undoAutoReshuffle(entryId: activeId, now: thu))

        XCTAssertFalse(passed.canUndoAutoReshuffle(entryId: UUID(), now: thu))
        XCTAssertFalse(passed.undoAutoReshuffle(entryId: UUID(), now: thu))

        XCTAssertTrue(passed.undoAutoReshuffle(entryId: passedEntry.id, now: thu))
        XCTAssertFalse(passed.canUndoAutoReshuffle(entryId: passedEntry.id, now: thu), "already undone")
    }

    // MARK: - 2.10 A rebuild keeps the move

    private func rebuildMemory() -> TrainingMemory {
        var memory = TrainingMemory()
        memory.equipment = [.fullGym]
        memory.experience = .intermediate
        memory.sessionMinutes = 60
        memory.liftDaysPerWeek = 3
        memory.onboardedAt = monday()
        memory.phaseStartedAt = monday()
        return memory
    }

    /// A generated week whose first lift was missed and moved the day after.
    private func movedWeek() throws -> (store: PlanStore, memory: TrainingMemory, now: Date,
                                        entry: MissedWorkoutEntry, to: Date) {
        let memory = rebuildMemory()
        let store = freshStore(today: monday())
        let week = store.generate(from: memory, today: monday())
        let lift = try XCTUnwrap(week.days.first { $0.kind == .lift })
        let now = cal.date(byAdding: .day, value: 1, to: lift.date)!
        let written = store.autoApplyMissedReshuffles(now: now)
        XCTAssertEqual(written.count, 1)
        let entry = try XCTUnwrap(written.first)
        guard case .reshuffledTo(let to) = entry.resolution else {
            throw NSError(domain: "fixture: expected a move, got \(entry.resolution)", code: 1)
        }
        return (store, memory, now, entry, to)
    }

    func test_rebuild_keepsTheMove_andUndoStillWorks() throws {
        var w = try movedWeek()
        let store = w.store
        let before = kinds(store)
        let liftIndex = dayOn(w.to, in: store)?.liftIndex

        w.memory.sessionMinutes = 45
        store.generate(from: w.memory, today: w.now)

        XCTAssertEqual(kinds(store), before, "the rebuilt week keeps the move")
        XCTAssertEqual(dayOn(w.to, in: store)?.kind, .lift)
        XCTAssertEqual(dayOn(w.to, in: store)?.id, w.entry.auto?.movedDayId)
        XCTAssertEqual(dayOn(w.to, in: store)?.liftIndex, liftIndex, "same session")
        XCTAssertEqual(dayOn(w.entry.date, in: store)?.kind, .rest)
        XCTAssertEqual(store.midWeekReshuffleCount, 1, "a replay uses no reshuffle")
        XCTAssertEqual(store.autoMoves(now: w.now).values.first?.canUndo, true)

        // Once the target has passed the lift stays there.
        let later = cal.date(byAdding: .day, value: 1, to: w.to)!
        store.generate(from: w.memory, today: later)
        XCTAssertEqual(kinds(store), before)

        XCTAssertTrue(store.undoAutoReshuffle(entryId: w.entry.id, now: w.now))
        XCTAssertEqual(dayOn(w.entry.date, in: store)?.kind, .lift)
        XCTAssertEqual(dayOn(w.to, in: store)?.kind, .rest)
        store.generate(from: w.memory, today: w.now)
        XCTAssertEqual(dayOn(w.entry.date, in: store)?.kind, .lift, "an undone move does not replay")
        XCTAssertEqual(dayOn(w.to, in: store)?.kind, .rest)
    }

    func test_rebuild_moveYieldsToTheUsersTargetDay() throws {
        let off = try movedWeek()
        off.store.updateOverrides(memory: off.memory, today: off.now) {
            $0.unavailableDays.insert(Weekday.from(date: off.to))
        }
        XCTAssertEqual(dayOn(off.to, in: off.store)?.kind, .rest, "a day marked off stays off")

        let pinned = try movedWeek()
        pinned.store.updateOverrides(memory: pinned.memory, today: pinned.now) {
            $0.dayOverrides[self.cal.startOfDay(for: pinned.to)] = .rest
        }
        XCTAssertEqual(dayOn(pinned.to, in: pinned.store)?.kind, .rest, "a day set to rest stays rest")

        let race = try movedWeek()
        race.store.updateOverrides(memory: race.memory, today: race.now) {
            $0.events.append(WeekEvent(date: self.cal.date(byAdding: .day, value: 1, to: race.to)!,
                                       title: "Race", kind: .race, intensity: .hard))
        }
        XCTAssertEqual(dayOn(race.to, in: race.store)?.kind, .rest, "a race taper wins")
    }

    func test_rebuild_liftMovedTwice_endsOnItsSecondTarget() throws {
        let w = try movedWeek()
        let later = cal.date(byAdding: .day, value: 1, to: w.to)!
        let second = w.store.autoApplyMissedReshuffles(now: later)
        let entry = try XCTUnwrap(second.first { cal.isDate($0.date, inSameDayAs: w.to) })
        guard case .reshuffledTo(let to) = entry.resolution else {
            return XCTFail("expected a second move, got \(entry.resolution)")
        }
        let before = kinds(w.store)

        w.store.generate(from: w.memory, today: later)

        XCTAssertEqual(kinds(w.store), before)
        XCTAssertEqual(dayOn(to, in: w.store)?.id, entry.auto?.movedDayId)
    }

    // MARK: - 2.12 Dragging a moved lift

    /// Lifts on `now` or later.
    private func liftsAhead(_ store: PlanStore, _ now: Date) -> Int {
        (store.plan?.days ?? []).filter { $0.kind == .lift && $0.date >= cal.startOfDay(for: now) }.count
    }

    func test_draggingAMovedLift_keepsTheMissedDayAtRest() throws {
        var drags = 0
        for slug in [nil, "alpine-skiing", "climbing", "trail-running"] {
            for season in [SeasonPhase.offSeason, .preSeason, .inSeason] where slug != nil || season == .offSeason {
                for liftCount in [2, 3] {
                    var memory = rebuildMemory()
                    memory.liftDaysPerWeek = liftCount
                    if let slug {
                        let sport = Sport.resolve(slug: slug)
                        memory.primarySport = sport
                        memory.sports = [sport]
                        memory.seasonsBySport = [sport: season]
                        memory.defaultSeason = season
                    }
                    // Each lift of the week missed in turn.
                    for missed in 0..<7 {
                        func moved() -> (store: PlanStore, now: Date, to: Date)? {
                            let store = freshStore(today: monday())
                            store.generate(from: memory, today: monday())
                            guard dayOn(day(missed), in: store)?.kind == .lift else { return nil }
                            // Earlier lifts count as resolved.
                            store.missedWorkouts = (0..<missed).map {
                                MissedWorkoutEntry(date: day($0), plannedKind: .lift, plannedTitle: "",
                                                   resolution: .userDismissed)
                            }
                            let now = day(missed + 1)
                            guard let entry = store.autoApplyMissedReshuffles(now: now).first,
                                  case .reshuffledTo(let to) = entry.resolution else { return nil }
                            return (store, now, to)
                        }
                        guard let first = moved() else { continue }
                        let targets = (first.store.plan?.days ?? []).filter {
                            $0.kind == .rest && $0.date >= first.now && !cal.isDate($0.date, inSameDayAs: first.to)
                        }.map(\.date)
                        for target in targets {
                            let w = try XCTUnwrap(moved())
                            let ahead = liftsAhead(w.store, w.now)
                            w.store.swap(sourceDate: w.to, targetDate: target, memory: memory, today: w.now)
                            drags += 1
                            let l = "\(slug ?? "none") \(season) \(liftCount) lifts, missed \(missed), \(w.to) dragged to \(target): \(kinds(w.store))"
                            XCTAssertEqual(dayOn(day(missed), in: w.store)?.kind, .rest, l)
                            XCTAssertEqual(dayOn(target, in: w.store)?.kind, .lift, l)
                            XCTAssertEqual(liftsAhead(w.store, w.now), ahead, l)
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(drags, 0, "no moved lift to drag")
    }

    func test_draggingALiftMovedTwice_keepsBothMissedDaysAtRest() throws {
        let w = try movedWeek()
        let later = cal.date(byAdding: .day, value: 1, to: w.to)!
        let second = w.store.autoApplyMissedReshuffles(now: later)
        let entry = try XCTUnwrap(second.first { cal.isDate($0.date, inSameDayAs: w.to) })
        guard case .reshuffledTo(let to) = entry.resolution else {
            return XCTFail("expected a second move, got \(entry.resolution)")
        }
        XCTAssertEqual(dayOn(w.entry.date, in: w.store)?.kind, .rest, "fixture")
        let target = try XCTUnwrap(w.store.plan?.days.last {
            $0.kind == .rest && $0.date >= later && !cal.isDate($0.date, inSameDayAs: to)
        }).date

        w.store.swap(sourceDate: to, targetDate: target, memory: w.memory, today: later)

        XCTAssertEqual(dayOn(w.entry.date, in: w.store)?.kind, .rest, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .rest, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(target, in: w.store)?.kind, .lift, "\(kinds(w.store))")
    }

    /// The user dragged a lift onto a day, missed it there, and drags it
    /// again after it moved by itself.
    func test_draggingAMovedLift_theUserHadPinned_keepsTheMissedDayAtRest() throws {
        let memory = rebuildMemory()
        let store = freshStore(today: monday())
        let week = store.generate(from: memory, today: monday())
        let lift = try XCTUnwrap(week.days.first { $0.kind == .lift })
        let rest = try XCTUnwrap(week.days.first { $0.kind == .rest && $0.date > lift.date })
        store.swap(sourceDate: lift.date, targetDate: rest.date, memory: memory, today: monday())
        XCTAssertEqual(store.overrides.override(on: rest.date)?.asKind, .lift, "fixture: pinned")
        let now = cal.date(byAdding: .day, value: 1, to: rest.date)!
        let written = store.autoApplyMissedReshuffles(now: now)
        let entry = try XCTUnwrap(written.first { cal.isDate($0.date, inSameDayAs: rest.date) })
        guard case .reshuffledTo(let to) = entry.resolution else {
            return XCTFail("fixture: expected a move, got \(entry.resolution)")
        }
        let target = try XCTUnwrap(store.plan?.days.last {
            $0.kind == .rest && $0.date >= now && !cal.isDate($0.date, inSameDayAs: to)
                && store.overrides.override(on: $0.date) == nil
        }).date

        store.swap(sourceDate: to, targetDate: target, memory: memory, today: now)

        XCTAssertEqual(dayOn(rest.date, in: store)?.kind, .rest, "\(kinds(store))")
        XCTAssertEqual(dayOn(target, in: store)?.kind, .lift, "\(kinds(store))")
    }

    /// The focus pin is still on the missed day (user model 2.17).
    func test_draggingAMovedLift_takesItsFocusToTheNewDay() throws {
        let memory = rebuildMemory()
        let store = freshStore(today: monday())
        let lift = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift })
        store.updateOverrides(memory: memory, today: monday()) { $0.dayOverrides[lift.date] = .lift(focus: .push) }
        let now = cal.date(byAdding: .day, value: 1, to: lift.date)!
        let entry = try XCTUnwrap(store.autoApplyMissedReshuffles(now: now).first {
            cal.isDate($0.date, inSameDayAs: lift.date)
        })
        guard case .reshuffledTo(let to) = entry.resolution else {
            return XCTFail("fixture: expected a move, got \(entry.resolution)")
        }
        let target = try XCTUnwrap(store.plan?.days.last {
            $0.kind == .rest && $0.date >= now && !cal.isDate($0.date, inSameDayAs: to)
        }).date

        store.swap(sourceDate: to, targetDate: target, memory: memory, today: now)

        XCTAssertEqual(store.overrides.override(on: target)?.liftFocus, .push, "\(kinds(store))")
        XCTAssertEqual(store.overrides.override(on: lift.date), .rest, "\(kinds(store))")
        XCTAssertEqual(store.overrides.override(on: to), .rest, "\(kinds(store))")
    }

    /// The minutes sit on the missed day, then on the day it moved to (2.18).
    func test_aMovedLift_keepsItsMinutesThroughARebuildAndADrag() throws {
        let memory = rebuildMemory()
        let store = freshStore(today: monday())
        let lift = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift })
        store.applyAccepted(try XCTUnwrap(store.propose([.shorten(dayId: lift.id, toMinutes: 30)])))
        let now = cal.date(byAdding: .day, value: 1, to: lift.date)!
        let entry = try XCTUnwrap(store.autoApplyMissedReshuffles(now: now).first {
            cal.isDate($0.date, inSameDayAs: lift.date)
        })
        guard case .reshuffledTo(let to) = entry.resolution else {
            return XCTFail("fixture: expected a move, got \(entry.resolution)")
        }

        _ = store.generate(from: memory, today: now)
        XCTAssertEqual(dayOn(to, in: store)?.kind, .lift, "\(kinds(store))")
        XCTAssertEqual(dayOn(to, in: store)?.durationMinutes, 30, "\(kinds(store))")

        let movedId = try XCTUnwrap(dayOn(to, in: store)).id
        store.applyAccepted(try XCTUnwrap(store.propose([.shorten(dayId: movedId, toMinutes: 20)])))
        _ = store.generate(from: memory, today: now)
        XCTAssertEqual(dayOn(to, in: store)?.durationMinutes, 20, "\(kinds(store))")

        let target = try XCTUnwrap(store.plan?.days.last {
            $0.kind == .rest && $0.date >= now && !cal.isDate($0.date, inSameDayAs: to)
        }).date
        store.swap(sourceDate: to, targetDate: target, memory: memory, today: now)
        XCTAssertEqual(dayOn(target, in: store)?.durationMinutes, 20, "\(kinds(store))")
        XCTAssertEqual(dayOn(lift.date, in: store)?.kind, .rest, "\(kinds(store))")
        XCTAssertNil(store.overrides.details(on: lift.date))
        XCTAssertNil(store.overrides.details(on: to))
    }

    /// A week whose first lift held a saved workout, was missed, and moved by
    /// itself, plus a later rest day to drag it to (user model 2.15).
    private func movedSavedWeek() throws -> (store: PlanStore, missed: Date, now: Date, to: Date, target: Date) {
        let memory = rebuildMemory()
        let store = freshStore(today: monday())
        let routines = CustomRoutineStore(defaults: UserDefaults(suiteName: "auto-saved-\(UUID())")!,
                                          userDB: UserDatabase(path: ":memory:"))
        routines.routines = [CustomRoutine(
            id: "a", name: "Saved a",
            exercises: [CustomRoutineExercise(id: "x", exerciseId: 101, name: "X", position: 0, sets: 3,
                                              reps: "8", rest: "90s", notes: nil, supersetGroup: nil)],
            createdAt: monday())]
        store.customStore = routines
        let week = store.generate(from: memory, today: monday())
        let missed = try XCTUnwrap(week.days.first { $0.kind == .lift }).date
        store.updateOverrides(memory: memory, today: monday()) { $0.customRoutineByDate[missed] = "a" }
        let now = cal.date(byAdding: .day, value: 1, to: missed)!
        let entry = try XCTUnwrap(store.autoApplyMissedReshuffles(now: now).first)
        guard case .reshuffledTo(let to) = entry.resolution else {
            throw NSError(domain: "fixture: expected a move, got \(entry.resolution)", code: 1)
        }
        XCTAssertEqual(dayOn(to, in: store)?.title, "Saved a", "fixture")
        let target = try XCTUnwrap(store.plan?.days.last {
            $0.kind == .rest && $0.date >= now && !cal.isDate($0.date, inSameDayAs: to)
        }).date
        return (store, missed, now, to, target)
    }

    func test_draggingAMovedSavedWorkout_takesItToTheNewDay() throws {
        let w = try movedSavedWeek()

        w.store.swap(sourceDate: w.to, targetDate: w.target, memory: rebuildMemory(), today: w.now)

        XCTAssertEqual(dayOn(w.missed, in: w.store)?.kind, .rest, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .rest, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.target, in: w.store)?.kind, .lift, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.target, in: w.store)?.title, "Saved a")
    }

    /// The missed day still holds the routine id while the plan shows it at
    /// rest, so dragging that rest day must leave the moved workout alone.
    func test_draggingTheMissedRestDay_leavesTheMovedSavedWorkout() throws {
        let w = try movedSavedWeek()

        w.store.swap(sourceDate: w.missed, targetDate: w.target, memory: rebuildMemory(), today: w.now)

        XCTAssertEqual(dayOn(w.to, in: w.store)?.title, "Saved a", "\(kinds(w.store))")
    }

    func test_draggingAMovedSavedWorkoutBack_landsOnTheMissedDay() throws {
        let w = try movedSavedWeek()

        w.store.swap(sourceDate: w.to, targetDate: w.missed, memory: rebuildMemory(), today: w.now)

        XCTAssertEqual(dayOn(w.missed, in: w.store)?.title, "Saved a", "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .rest, "\(kinds(w.store))")
    }

    // MARK: - 2.20 A focus on a moved lift

    func test_focusOnAMovedLift_keepsTheMissedDayAtRest() throws {
        let w = try movedWeek()
        let before = kinds(w.store)

        w.store.setLiftFocus(.push, on: w.to, memory: w.memory, today: w.now)

        XCTAssertEqual(kinds(w.store), before)
        XCTAssertEqual(w.store.overrides.override(on: w.to)?.liftFocus, .push)
    }

    func test_focusOnAMovedSavedWorkout_keepsItOnItsNewDay() throws {
        let w = try movedSavedWeek()
        let before = kinds(w.store)

        w.store.setLiftFocus(.push, on: w.to, memory: rebuildMemory(), today: w.now)

        XCTAssertEqual(kinds(w.store), before)
        XCTAssertEqual(dayOn(w.to, in: w.store)?.title, "Saved a")
    }

    // MARK: - 2.16 Coach edits on a moved lift

    /// Removing a saved workout that had moved by itself must not bring it
    /// back, on its new day or on the missed one.
    func test_acceptedRemovalOfAMovedSavedWorkout_staysRemoved() throws {
        let w = try movedSavedWeek()
        let moved = try XCTUnwrap(dayOn(w.to, in: w.store))
        let diff = try XCTUnwrap(w.store.propose([.removeSession(dayId: moved.id)]))

        w.store.applyAccepted(diff)
        w.store.generate(from: rebuildMemory(), today: w.now)

        XCTAssertEqual(dayOn(w.missed, in: w.store)?.kind, .rest, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .rest, "\(kinds(w.store))")
    }

    func test_acceptedMoveOfAMovedSavedWorkout_takesItToTheNewDay() throws {
        let w = try movedSavedWeek()
        let moved = try XCTUnwrap(dayOn(w.to, in: w.store))
        let diff = try XCTUnwrap(w.store.propose([.move(dayId: moved.id, toDate: w.target)]))

        w.store.applyAccepted(diff)
        w.store.generate(from: rebuildMemory(), today: w.now)

        XCTAssertEqual(dayOn(w.missed, in: w.store)?.kind, .rest, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.target, in: w.store)?.title, "Saved a")
    }

    // MARK: - 2.24 Booking the missed day

    func test_bookingTheMissedDay_keepsTheMovedLift() throws {
        func check(_ name: String, _ act: (PlanStore, TrainingMemory, Date, Date) throws -> Void) throws {
            let w = try movedWeek()
            let index = dayOn(w.to, in: w.store)?.liftIndex
            let before = kinds(w.store)
            try act(w.store, w.memory, w.entry.date, w.now)
            XCTAssertFalse(w.store.canUndoAutoReshuffle(entryId: w.entry.id, now: w.now),
                           "\(name): a rebuild would reverse the undo")
            w.store.generate(from: w.memory, today: w.now)
            XCTAssertNotEqual(dayOn(w.entry.date, in: w.store)?.kind, .rest, name)
            XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .lift, "\(name): \(kinds(w.store))")
            XCTAssertEqual(dayOn(w.to, in: w.store)?.liftIndex, index, name)
            XCTAssertEqual(dayOn(w.to, in: w.store)?.generatedReason, missedNote(w.entry.date), name)
            // The fixture's lifts sit next to each other, so a third in a row
            // lets the CNS budget move one of the others.
            let after = kinds(w.store)
            XCTAssertEqual(after.filter { $0 == .lift }.count,
                           before.filter { $0 == .lift }.count + (dayOn(w.entry.date, in: w.store)?.kind == .lift ? 1 : 0),
                           "\(name): \(before) \(after)")
        }
        try check("sheet lift") { store, memory, missed, now in
            store.setLiftFocus(.push, on: missed, memory: memory, today: now)
        }
        for kind in [DayKind.lift, .sport] {
            try check("coach \(kind)") { store, _, missed, _ in
                store.applyAccepted(try XCTUnwrap(store.propose([
                    .addSession(date: missed, kind: kind, title: "Session", routineId: nil, sport: nil, note: nil)])))
            }
        }
    }

    func test_draggingALiftOntoTheMissedDay_keepsTheMovedLift() throws {
        let w = try movedWeek()
        let other = try XCTUnwrap(w.store.plan?.days.last {
            $0.kind == .lift && !cal.isDate($0.date, inSameDayAs: w.to)
        })
        let index = dayOn(w.to, in: w.store)?.liftIndex

        w.store.swap(sourceDate: other.date, targetDate: w.entry.date, memory: w.memory, today: w.now)

        XCTAssertEqual(dayOn(w.entry.date, in: w.store)?.kind, .lift, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.entry.date, in: w.store)?.liftIndex, other.liftIndex)
        XCTAssertEqual(dayOn(other.date, in: w.store)?.kind, .rest, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .lift, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.liftIndex, index)
        // 2.28: the app moved the lift on `to`; the user moved the one on the missed day.
        XCTAssertEqual(dayOn(w.to, in: w.store)?.generatedReason, missedNote(w.entry.date))
        XCTAssertEqual(dayOn(w.entry.date, in: w.store)?.generatedReason, "You moved this workout here")
    }

    /// What a lift the autopilot moved off `missed` says on its new day.
    private func missedNote(_ missed: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE"
        return "Moved from \(f.string(from: missed)), missed"
    }

    /// The missed day still holds the saved workout, so it must not come back
    /// over the session booked there.
    func test_bookingTheMissedDay_leavesTheSavedWorkoutOnItsNewDay() throws {
        let w = try movedSavedWeek()

        w.store.applyAccepted(try XCTUnwrap(w.store.propose([
            .addSession(date: w.missed, kind: .sport, title: "Climb", routineId: nil,
                        sport: Sport.resolve(slug: "climbing"), note: nil)])))
        w.store.generate(from: rebuildMemory(), today: w.now)

        XCTAssertEqual(dayOn(w.missed, in: w.store)?.kind, .sport, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.title, "Saved a", "\(kinds(w.store))")
    }

    /// The coach's minutes sit on the missed day, which the edit clears.
    func test_bookingTheMissedDay_keepsTheMovedLiftsMinutes() throws {
        let memory = rebuildMemory()
        let store = freshStore(today: monday())
        let lift = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift })
        store.applyAccepted(try XCTUnwrap(store.propose([.shorten(dayId: lift.id, toMinutes: 30)])))
        let now = cal.date(byAdding: .day, value: 1, to: lift.date)!
        let entry = try XCTUnwrap(store.autoApplyMissedReshuffles(now: now).first {
            cal.isDate($0.date, inSameDayAs: lift.date)
        })
        guard case .reshuffledTo(let to) = entry.resolution else {
            return XCTFail("fixture: expected a move, got \(entry.resolution)")
        }

        store.setLiftFocus(.pull, on: lift.date, memory: memory, today: now)

        XCTAssertEqual(dayOn(to, in: store)?.durationMinutes, 30, "\(kinds(store))")
        XCTAssertNil(dayOn(lift.date, in: store)?.durationMinutes)
    }

    func test_bookingEitherMissedDay_ofALiftMovedTwice_restsTheOther() throws {
        for bookSecond in [false, true] {
            let w = try movedWeek()
            let later = cal.date(byAdding: .day, value: 1, to: w.to)!
            let entry = try XCTUnwrap(w.store.autoApplyMissedReshuffles(now: later).first {
                cal.isDate($0.date, inSameDayAs: w.to)
            })
            guard case .reshuffledTo(let to) = entry.resolution else {
                return XCTFail("expected a second move, got \(entry.resolution)")
            }
            let booked = bookSecond ? w.to : w.entry.date
            let other = bookSecond ? w.entry.date : w.to

            w.store.setLiftFocus(.push, on: booked, memory: w.memory, today: later)

            let l = "second \(bookSecond): \(kinds(w.store))"
            XCTAssertEqual(dayOn(booked, in: w.store)?.kind, .lift, l)
            XCTAssertEqual(dayOn(other, in: w.store)?.kind, .rest, l)
            XCTAssertEqual(dayOn(to, in: w.store)?.kind, .lift, l)
        }
    }

    // MARK: - 2.27 A saved workout on the missed day

    /// A saved workout put on the missed day stays there, and the lift that
    /// moved by itself keeps its new day through a rebuild.
    func test_savedWorkoutOnTheMissedDay_keepsTheMovedLift() throws {
        let w = try movedWeek()
        let routines = CustomRoutineStore(defaults: UserDefaults(suiteName: "auto-saved-\(UUID())")!,
                                          userDB: UserDatabase(path: ":memory:"))
        routines.routines = [CustomRoutine(
            id: "a", name: "Saved a",
            exercises: [CustomRoutineExercise(id: "x", exerciseId: 101, name: "X", position: 0, sets: 3,
                                              reps: "8", rest: "90s", notes: nil, supersetGroup: nil)],
            createdAt: monday())]
        w.store.customStore = routines
        let index = dayOn(w.to, in: w.store)?.liftIndex

        w.store.scheduleSavedWorkout("a", on: w.entry.date, memory: w.memory, today: w.now)
        w.store.generate(from: w.memory, today: w.now)

        XCTAssertEqual(dayOn(w.entry.date, in: w.store)?.title, "Saved a", "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .lift, "\(kinds(w.store))")
        XCTAssertNotEqual(dayOn(w.to, in: w.store)?.title, "Saved a", "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.liftIndex, index)
        XCTAssertEqual(dayOn(w.to, in: w.store)?.generatedReason, missedNote(w.entry.date))
    }

    /// Workout generator 4.30: a focus set on the moved lift's new day while
    /// the wheel shows a saved workout on the missed day outlives the return to
    /// the planned stop, and the lift does not come back on the missed day.
    func test_focusOnTheMovedLift_survivesTheWheelsReturn() throws {
        let w = try movedWeek()
        let routines = CustomRoutineStore(defaults: UserDefaults(suiteName: "auto-return-\(UUID())")!,
                                          userDB: UserDatabase(path: ":memory:"))
        routines.routines = [CustomRoutine(
            id: "a", name: "Saved a",
            exercises: [CustomRoutineExercise(id: "x", exerciseId: 101, name: "X", position: 0, sets: 3,
                                              reps: "8", rest: "90s", notes: nil, supersetGroup: nil)],
            createdAt: monday())]
        w.store.customStore = routines

        XCTAssertTrue(w.store.switchWorkout(on: w.entry.date, to: "a"))
        w.store.setLiftFocus(.push, on: w.to, memory: w.memory, today: w.now)
        let edited = kinds(w.store)
        XCTAssertTrue(w.store.switchWorkout(on: w.entry.date, to: nil))
        let returned = kinds(w.store)
        w.store.generate(from: w.memory, today: w.now)

        XCTAssertEqual(w.store.overrides.override(on: w.to)?.liftFocus, .push)
        XCTAssertEqual(dayOn(w.entry.date, in: w.store)?.kind, .rest)
        XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .lift)
        // The rebuild gives the week the user was looking at.
        XCTAssertEqual(kinds(w.store), returned)
        XCTAssertEqual(returned.dropFirst(), edited.dropFirst(), "only the missed Monday changes")
    }

    /// Workout generator 4.33: a focus set on another day while the wheel is
    /// away holds the week with the missed day's lift and the pin both counted.
    /// The return and a rebuild give the week the user was looking at.
    func test_focusOnAnotherDay_leavesNoExtraLiftAfterTheWheelsReturn() throws {
        let w = try movedWeek()
        let routines = CustomRoutineStore(defaults: UserDefaults(suiteName: "auto-other-\(UUID())")!,
                                          userDB: UserDatabase(path: ":memory:"))
        routines.routines = [CustomRoutine(
            id: "a", name: "Saved a",
            exercises: [CustomRoutineExercise(id: "x", exerciseId: 101, name: "X", position: 0, sets: 3,
                                              reps: "8", rest: "90s", notes: nil, supersetGroup: nil)],
            createdAt: monday())]
        w.store.customStore = routines
        let before = kinds(w.store)
        let other = try XCTUnwrap(w.store.plan?.days.first {
            $0.kind == .lift && !cal.isDate($0.date, inSameDayAs: w.to)
        }).date

        XCTAssertTrue(w.store.switchWorkout(on: w.entry.date, to: "a"))
        w.store.setLiftFocus(.push, on: other, memory: w.memory, today: w.now)
        XCTAssertTrue(w.store.switchWorkout(on: w.entry.date, to: nil))
        w.store.generate(from: w.memory, today: w.now)

        XCTAssertEqual(kinds(w.store), before)
        XCTAssertEqual(w.store.overrides.override(on: other)?.liftFocus, .push)
        XCTAssertEqual(dayOn(w.to, in: w.store)?.generatedReason, missedNote(w.entry.date))
    }

    /// Workout generator 4.33: while the wheel is away the planner can deal the
    /// week again, with the pin counted in its lift target. The return leaves
    /// the week its planned lifts, with or without another edit after that.
    func test_weekDealtAnewWhileTheWheelIsAway_keepsItsLiftsAfterTheReturn() throws {
        enum Step { case focus, tone, profile, reset }
        let orders: [[Step]] = [
            [.focus, .profile], [.focus, .focus, .reset],
            [.tone, .focus], [.focus, .profile, .focus], [.focus, .focus, .reset, .focus],
            [.focus, .focus], [.focus, .tone, .focus],
        ]
        for before in [false, true] {
            for steps in orders {
                var w = try movedWeek()
                let routines = CustomRoutineStore(defaults: UserDefaults(suiteName: "auto-dealt-\(UUID())")!,
                                                  userDB: UserDatabase(path: ":memory:"))
                routines.routines = [CustomRoutine(
                    id: "a", name: "Saved a",
                    exercises: [CustomRoutineExercise(id: "x", exerciseId: 101, name: "X", position: 0, sets: 3,
                                                      reps: "8", rest: "90s", notes: nil, supersetGroup: nil)],
                    createdAt: monday())]
                w.store.customStore = routines
                let planned = kinds(w.store).filter { $0 == .lift }.count
                let other = try XCTUnwrap(w.store.plan?.days.first {
                    $0.kind == .lift && !cal.isDate($0.date, inSameDayAs: w.to)
                }).date
                func focus() { w.store.setLiftFocus(.push, on: other, memory: w.memory, today: w.now) }

                if before { focus() }
                XCTAssertTrue(w.store.switchWorkout(on: w.entry.date, to: "a"))
                for step in steps {
                    switch step {
                    case .focus: focus()
                    case .tone: w.store.updateOverrides(memory: w.memory, today: w.now) { $0.weekTone = .busy }
                    case .profile:
                        w.memory.sessionMinutes = 45
                        w.store.generate(from: w.memory, today: w.now)
                    case .reset: w.store.updateOverrides(memory: w.memory, today: w.now) { $0.clearDate(other) }
                    }
                }
                XCTAssertTrue(w.store.switchWorkout(on: w.entry.date, to: nil))
                w.store.generate(from: w.memory, today: w.now)

                XCTAssertEqual(kinds(w.store).filter { $0 == .lift }.count, planned,
                               "case before=\(before) \(steps): \(kinds(w.store))")
            }
        }
    }

    /// Workout generator 4.32: a lift with a focus that was missed and moved
    /// twice. A saved workout tried on either day it left and taken back leaves
    /// the week as it was, focus included.
    func test_focusOnADayTheLiftLeft_survivesTheWheelsReturn() throws {
        for wheelOnSecond in [false, true] {
            let memory = rebuildMemory()
            let store = freshStore(today: monday())
            let routines = CustomRoutineStore(defaults: UserDefaults(suiteName: "auto-left-\(UUID())")!,
                                              userDB: UserDatabase(path: ":memory:"))
            routines.routines = [CustomRoutine(
                id: "a", name: "Saved a",
                exercises: [CustomRoutineExercise(id: "x", exerciseId: 101, name: "X", position: 0, sets: 3,
                                                  reps: "8", rest: "90s", notes: nil, supersetGroup: nil)],
                createdAt: monday())]
            store.customStore = routines
            let first = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift }).date
            store.setLiftFocus(.push, on: first, memory: memory, today: monday())
            func move(_ missed: Date) throws -> (to: Date, now: Date) {
                let now = cal.date(byAdding: .day, value: 1, to: missed)!
                let entry = try XCTUnwrap(store.autoApplyMissedReshuffles(now: now).first {
                    cal.isDate($0.date, inSameDayAs: missed)
                })
                guard case .reshuffledTo(let to) = entry.resolution else {
                    throw NSError(domain: "fixture: expected a move, got \(entry.resolution)", code: 1)
                }
                return (to, now)
            }
            let second = try move(first).to
            let (last, now) = try move(second)
            let l = "wheel on second \(wheelOnSecond)"
            let before = kinds(store)
            let title = dayOn(last, in: store)?.title
            let overrides = store.overrides
            let wheel = wheelOnSecond ? second : first

            XCTAssertTrue(store.switchWorkout(on: wheel, to: "a"))
            XCTAssertEqual(store.overrides.override(on: last)?.liftFocus, .push, "\(l): fixture, the wheel pins it")
            XCTAssertTrue(store.switchWorkout(on: wheel, to: nil))

            XCTAssertEqual(store.overrides.dayOverrides, overrides.dayOverrides, l)
            XCTAssertEqual(store.overrides.keptLiftIndexByDate, overrides.keptLiftIndexByDate, l)
            store.generate(from: memory, today: now)
            XCTAssertEqual(kinds(store), before, l)
            XCTAssertEqual(dayOn(last, in: store)?.title, title, l)
        }
    }

    /// Workout generator 4.34: the wheel's saved workout, dragged off the missed
    /// day, takes that day's rest with it. The planned stop shows the rest day
    /// and a rebuild adds no lift, also when the week was dealt anew in between
    /// or the missed lift had a focus.
    func test_savedWorkoutDraggedOffTheMissedDay_leavesNoExtraLiftAfterTheWheelsReturn() throws {
        var drags = 0
        for focus in [false, true] {
            // An edit after the profile change holds the week dealt anew.
            for (profile, edit, later) in [(false, false, false), (true, false, false), (true, true, false),
                                           (false, false, true), (true, false, true)] {
                for offset in 0..<7 {
                    var memory = rebuildMemory()
                    let store = freshStore(today: monday())
                    store.customStore = savedA()
                    let missed = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift }).date
                    if focus { store.setLiftFocus(.push, on: missed, memory: memory, today: monday()) }
                    let now = cal.date(byAdding: .day, value: 1, to: missed)!
                    XCTAssertEqual(store.autoApplyMissedReshuffles(now: now).count, 1, "fixture")
                    let planned = kinds(store).filter { $0 == .lift }.count
                    let target = try XCTUnwrap(store.plan).days[offset].date
                    guard target >= cal.startOfDay(for: now) else { continue }

                    XCTAssertTrue(store.switchWorkout(on: missed, to: "a"))
                    store.swap(sourceDate: missed, targetDate: target, memory: memory, today: now)
                    if profile {
                        memory.sessionMinutes = 45
                        store.generate(from: memory, today: now)
                    }
                    func focusAnotherLift() throws {
                        let other = try XCTUnwrap(store.plan?.days.last {
                            $0.kind == .lift && !cal.isDate($0.date, inSameDayAs: target)
                        }).date
                        store.setLiftFocus(.pull, on: other, memory: memory, today: now)
                    }
                    if edit { try focusAnotherLift() }
                    let l = "focus \(focus), profile \(profile), edit \(edit), later \(later), dragged to \(offset)"
                    XCTAssertEqual(dayOn(target, in: store)?.title, "Saved a", "\(l): fixture")
                    XCTAssertTrue(store.switchWorkout(on: target, to: nil))
                    let returned = kinds(store)
                    if later { try focusAnotherLift() }
                    store.generate(from: memory, today: now)

                    XCTAssertEqual(returned[offset], .rest, l)
                    XCTAssertEqual(kinds(store)[offset], .rest, "\(l): \(kinds(store))")
                    XCTAssertEqual(kinds(store).filter { $0 == .lift }.count, planned, "\(l): \(returned) -> \(kinds(store))")
                    if !profile { XCTAssertEqual(kinds(store), returned, l) }
                    drags += 1
                }
            }
        }
        XCTAssertGreaterThan(drags, 0, "nothing to drag")
    }

    /// Workout generator 4.34: a focus on the missed day, and another on the
    /// moved lift while the wheel is away. The return keeps the moved lift, so
    /// the missed day rests.
    func test_focusOnBothDays_leavesNoExtraLiftAfterTheWheelsReturn() throws {
        let memory = rebuildMemory()
        let store = freshStore(today: monday())
        store.customStore = savedA()
        let missed = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift }).date
        store.setLiftFocus(.push, on: missed, memory: memory, today: monday())
        let now = cal.date(byAdding: .day, value: 1, to: missed)!
        guard case .reshuffledTo(let to)? = store.autoApplyMissedReshuffles(now: now).first?.resolution else {
            return XCTFail("fixture: expected a move")
        }
        let planned = kinds(store).filter { $0 == .lift }.count

        XCTAssertTrue(store.switchWorkout(on: missed, to: "a"))
        store.setLiftFocus(.pull, on: to, memory: memory, today: now)
        XCTAssertTrue(store.switchWorkout(on: missed, to: nil))
        let returned = kinds(store)
        store.generate(from: memory, today: now)

        XCTAssertEqual(kinds(store), returned)
        XCTAssertEqual(returned.filter { $0 == .lift }.count, planned)
        XCTAssertEqual(store.overrides.override(on: to)?.liftFocus, .pull)
    }

    /// Workout generator 4.39: a focus set on the missed day while the wheel
    /// shows a saved workout there. The return rests that day, and a rebuild
    /// changes nothing. A focus the missed lift already had stays its own.
    func test_focusOnTheWheelsMissedDay_leavesNoExtraLiftAfterTheReturn() throws {
        for ownFocus in [false, true] {
            // An own focus and a profile change bring the lift back on the
            // missed day with no edit at all (workout generator 4.48).
            for profile in ownFocus ? [false] : [false, true] {
                var memory = rebuildMemory()
                let store = freshStore(today: monday())
                store.customStore = savedA()
                let missed = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift }).date
                if ownFocus { store.setLiftFocus(.push, on: missed, memory: memory, today: monday()) }
                let now = cal.date(byAdding: .day, value: 1, to: missed)!
                XCTAssertEqual(store.autoApplyMissedReshuffles(now: now).count, 1, "fixture")
                let before = kinds(store)

                XCTAssertTrue(store.switchWorkout(on: missed, to: "a"))
                store.setLiftFocus(.pull, on: missed, memory: memory, today: now)
                if profile {
                    memory.sessionMinutes = 45
                    store.generate(from: memory, today: now)
                }
                XCTAssertTrue(store.switchWorkout(on: missed, to: nil))
                let returned = kinds(store)
                store.generate(from: memory, today: now)

                let l = "own focus \(ownFocus), profile \(profile): \(before) -> \(returned) -> \(kinds(store))"
                XCTAssertEqual(dayOn(missed, in: store)?.kind, .rest, l)
                XCTAssertEqual(kinds(store).filter { $0 == .lift }.count, before.filter { $0 == .lift }.count, l)
                if !profile {
                    XCTAssertEqual(kinds(store), returned, l)
                }
            }
        }
    }

    private func savedA() -> CustomRoutineStore {
        let routines = CustomRoutineStore(defaults: UserDefaults(suiteName: "auto-drag-\(UUID())")!,
                                          userDB: UserDatabase(path: ":memory:"))
        routines.routines = [CustomRoutine(
            id: "a", name: "Saved a",
            exercises: [CustomRoutineExercise(id: "x", exerciseId: 101, name: "X", position: 0, sets: 3,
                                              reps: "8", rest: "90s", notes: nil, supersetGroup: nil)],
            createdAt: monday())]
        return routines
    }

    // MARK: - 4.37 The wheel's return when the moved lift was a saved workout

    private struct MovedSavedLift {
        var store: PlanStore
        var memory: TrainingMemory
        /// The days the lift left, oldest first.
        var left: [Date]
        var to: Date
        var now: Date
        var entryId: UUID
    }

    /// A week whose first lift held "Saved a", with a coach's length when
    /// `minutes` is set, and was missed and moved by itself once or twice.
    private func movedSavedLift(twice: Bool, minutes: Int?) throws -> MovedSavedLift {
        let memory = rebuildMemory()
        let store = freshStore(today: monday())
        let routines = savedA()
        routines.routines += ["b", "c"].map { id in
            CustomRoutine(id: id, name: "Saved \(id)", exercises: routines.routines[0].exercises, createdAt: monday())
        }
        store.customStore = routines
        let first = try XCTUnwrap(store.generate(from: memory, today: monday()).days.first { $0.kind == .lift }).date
        store.updateOverrides(memory: memory, today: monday()) { $0.customRoutineByDate[first] = "a" }
        if let minutes {
            let id = try XCTUnwrap(dayOn(first, in: store)).id
            store.applyAccepted(try XCTUnwrap(store.propose([.shorten(dayId: id, toMinutes: minutes)])))
        }
        var w = MovedSavedLift(store: store, memory: memory, left: [], to: first, now: monday(), entryId: UUID())
        for _ in 0..<(twice ? 2 : 1) {
            w.left.append(w.to)
            w.now = cal.date(byAdding: .day, value: 1, to: w.to)!
            let entry = try XCTUnwrap(store.autoApplyMissedReshuffles(now: w.now).first {
                cal.isDate($0.date, inSameDayAs: w.to)
            })
            guard case .reshuffledTo(let to) = entry.resolution else {
                throw NSError(domain: "fixture: expected a move, got \(entry.resolution)", code: 1)
            }
            w.to = to
            w.entryId = entry.id
        }
        XCTAssertEqual(dayOn(w.to, in: store)?.title, "Saved a", "fixture")
        return w
    }

    private func titles(_ store: PlanStore) -> [String] {
        (store.plan?.days ?? []).sorted { $0.date < $1.date }.map(\.title)
    }

    private func lifts(_ store: PlanStore) -> Int { kinds(store).filter { $0 == .lift }.count }

    func test_wheelsReturn_putsTheMovedSavedWorkoutBack() throws {
        for minutes in [nil, 30] {
            for (twice, wheel) in [(false, 0), (true, 0), (true, 1)] {
                for rebuildAway in [false, true] {
                    let w = try movedSavedLift(twice: twice, minutes: minutes)
                    let l = "minutes \(minutes ?? 0), twice \(twice), wheel \(wheel), rebuilt \(rebuildAway)"
                    let kindsBefore = kinds(w.store), titlesBefore = titles(w.store), before = w.store.overrides

                    XCTAssertTrue(w.store.switchWorkout(on: w.left[wheel], to: "b"))
                    if rebuildAway { w.store.generate(from: w.memory, today: w.now) }
                    XCTAssertEqual(dayOn(w.left[wheel], in: w.store)?.title, "Saved b", l)
                    XCTAssertEqual(dayOn(w.to, in: w.store)?.title, "Saved a", l)
                    XCTAssertTrue(w.store.switchWorkout(on: w.left[wheel], to: nil))

                    for step in ["return", "rebuild"] {
                        // A rebuild while the wheel is away deals the other days
                        // around its workout, which the next rebuild undoes.
                        if !rebuildAway || step == "rebuild" {
                            XCTAssertEqual(kinds(w.store), kindsBefore, "\(l), \(step)")
                            XCTAssertEqual(titles(w.store), titlesBefore, "\(l), \(step)")
                        }
                        XCTAssertEqual(dayOn(w.to, in: w.store)?.durationMinutes, minutes, "\(l), \(step)")
                        XCTAssertEqual(w.store.overrides.customRoutineByDate, before.customRoutineByDate, "\(l), \(step)")
                        XCTAssertEqual(w.store.overrides.dayOverrides, before.dayOverrides, "\(l), \(step)")
                        XCTAssertEqual(w.store.overrides.detailsByDate, before.detailsByDate, "\(l), \(step)")
                        w.store.generate(from: w.memory, today: w.now)
                    }
                }
            }
        }
    }

    func test_undoAfterTheWheelsReturn_keepsTheLengthOnTheMissedDay() throws {
        let w = try movedSavedLift(twice: false, minutes: 30)
        let missed = w.left[0]
        XCTAssertTrue(w.store.switchWorkout(on: missed, to: "b"))
        XCTAssertTrue(w.store.switchWorkout(on: missed, to: nil))

        XCTAssertTrue(w.store.undoAutoReshuffle(entryId: w.entryId, now: w.now))
        w.store.generate(from: w.memory, today: w.now)

        XCTAssertEqual(dayOn(missed, in: w.store)?.title, "Saved a", "\(kinds(w.store))")
        XCTAssertEqual(dayOn(missed, in: w.store)?.durationMinutes, 30)
        XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .rest, "\(kinds(w.store))")
    }

    func test_editWhileTheWheelIsAway_keepsTheMovedSavedWorkoutAndTheLiftCount() throws {
        enum Edit: CaseIterable { case focusElsewhere, focusMoved, otherSaved, savedRemoved }
        enum Profile: CaseIterable { case same, changedBefore, changedAfter }
        for edit in Edit.allCases {
            for (twice, wheel) in [(false, 0), (true, 0), (true, 1)] {
                for profile in Profile.allCases {
                    var w = try movedSavedLift(twice: twice, minutes: nil)
                    let planned = lifts(w.store)
                    let l = "\(edit), twice \(twice), wheel \(wheel), profile \(profile)"
                    func changeProfile() {
                        w.memory.sessionMinutes = 45
                        w.store.generate(from: w.memory, today: w.now)
                    }

                    XCTAssertTrue(w.store.switchWorkout(on: w.left[wheel], to: "b"))
                    if profile == .changedBefore { changeProfile() }
                    switch edit {
                    case .focusElsewhere:
                        let other = try XCTUnwrap(w.store.plan?.days.last {
                            $0.kind == .lift && $0.date >= cal.startOfDay(for: w.now) && !cal.isDate($0.date, inSameDayAs: w.to)
                        }).date
                        w.store.setLiftFocus(.push, on: other, memory: w.memory, today: w.now)
                    case .focusMoved:
                        w.store.setLiftFocus(.push, on: w.to, memory: w.memory, today: w.now)
                    case .otherSaved:
                        w.store.scheduleSavedWorkout("c", on: w.to, memory: w.memory, today: w.now)
                    case .savedRemoved:
                        w.store.updateOverrides(memory: w.memory, today: w.now) { $0.setSavedWorkout(nil, for: w.to) }
                    }
                    if profile == .changedAfter { changeProfile() }
                    XCTAssertTrue(w.store.switchWorkout(on: w.left[wheel], to: nil))
                    w.store.generate(from: w.memory, today: w.now)

                    XCTAssertEqual(lifts(w.store), planned, "\(l): \(kinds(w.store))")
                    XCTAssertEqual(dayOn(w.left[wheel], in: w.store)?.kind, .rest, "\(l): \(kinds(w.store))")
                    let expected: String? = switch edit {
                    case .focusElsewhere, .focusMoved: "Saved a"
                    case .otherSaved: "Saved c"
                    case .savedRemoved: nil
                    }
                    XCTAssertEqual(titles(w.store).filter { $0.hasPrefix("Saved") }, expected.map { [$0] } ?? [], l)
                    XCTAssertEqual(dayOn(w.to, in: w.store)?.kind, .lift, "\(l): \(kinds(w.store))")
                }
            }
        }
    }

    /// A rebuild while the wheel is away gives the moved lift's day a new id.
    /// Dragging it right after the return still takes the saved workout along.
    func test_dragAfterTheWheelsReturn_takesTheMovedSavedWorkout() throws {
        for (twice, wheel) in [(false, 0), (true, 0), (true, 1)] {
            let w = try movedSavedLift(twice: twice, minutes: 30)
            let l = "twice \(twice), wheel \(wheel)"
            XCTAssertTrue(w.store.switchWorkout(on: w.left[wheel], to: "b"))
            w.store.generate(from: w.memory, today: w.now)
            XCTAssertTrue(w.store.switchWorkout(on: w.left[wheel], to: nil))
            let target = try XCTUnwrap(w.store.plan?.days.last {
                $0.kind == .rest && $0.date >= cal.startOfDay(for: w.now)
            }).date

            w.store.swap(sourceDate: w.to, targetDate: target, memory: w.memory, today: w.now)

            XCTAssertEqual(dayOn(target, in: w.store)?.title, "Saved a", "\(l): \(titles(w.store))")
            XCTAssertEqual(dayOn(target, in: w.store)?.durationMinutes, 30, l)
            for day in w.left { XCTAssertEqual(dayOn(day, in: w.store)?.kind, .rest, "\(l): \(kinds(w.store))") }
        }
    }

    /// The wheel's workout dragged off the day it was put on, and back to it.
    func test_wheelsWorkoutDragged_keepsTheMovedSavedWorkoutAndTheLiftCount() throws {
        var drags = 0
        for (twice, wheel) in [(false, 0), (true, 0), (true, 1)] {
            for minutes in [nil, 30] {
                for (rebuildFirst, profile, back) in [
                    (false, false, false), (false, true, false), (false, false, true), (false, true, true),
                    (true, false, false), (true, true, false), (true, false, true), (true, true, true),
                ] {
                    for offset in 0..<7 {
                        var w = try movedSavedLift(twice: twice, minutes: minutes)
                        let planned = lifts(w.store)
                        let target = try XCTUnwrap(w.store.plan).days[offset].date
                        guard target >= cal.startOfDay(for: w.now) else { continue }
                        let l = "twice \(twice), wheel \(wheel), minutes \(minutes ?? 0), rebuilt first \(rebuildFirst), profile \(profile), back \(back), to \(offset)"

                        XCTAssertTrue(w.store.switchWorkout(on: w.left[wheel], to: "b"))
                        if rebuildFirst { w.store.generate(from: w.memory, today: w.now) }
                        w.store.swap(sourceDate: w.left[wheel], targetDate: target, memory: w.memory, today: w.now)
                        if back {
                            w.store.swap(sourceDate: target, targetDate: w.left[wheel], memory: w.memory, today: w.now)
                        }
                        if profile {
                            w.memory.sessionMinutes = 45
                            w.store.generate(from: w.memory, today: w.now)
                        }
                        let shown = back ? w.left[wheel] : target
                        XCTAssertEqual(dayOn(shown, in: w.store)?.title, "Saved b", "\(l): fixture")
                        XCTAssertTrue(w.store.switchWorkout(on: shown, to: nil))
                        w.store.generate(from: w.memory, today: w.now)

                        XCTAssertEqual(lifts(w.store), planned, "\(l): \(kinds(w.store))")
                        XCTAssertEqual(titles(w.store).filter { $0.hasPrefix("Saved") }, ["Saved a"], l)
                        XCTAssertEqual(w.store.plan?.days.first { $0.title == "Saved a" }?.durationMinutes, minutes, l)
                        drags += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(drags, 0, "nothing to drag")
    }

    /// A stash written before 4.37 has neither new key. It decodes, and its
    /// return keeps the moved saved workout where it is.
    func test_stashFromBeforeTheMovedSavedWorkout_decodes() throws {
        let w = try movedSavedLift(twice: false, minutes: nil)
        let planned = lifts(w.store)
        XCTAssertTrue(w.store.switchWorkout(on: w.left[0], to: "b"))

        var dropped: Set<String> = []
        func strip(_ json: Any) -> Any {
            if let list = json as? [Any] { return list.map(strip) }
            guard let dict = json as? [String: Any] else { return json }
            let new: Set = ["movedLiftOrigins", "savedWorkoutId"]
            dropped.formUnion(new.intersection(dict.keys))
            return dict.filter { !new.contains($0.key) }.mapValues(strip)
        }
        let json = try JSONSerialization.jsonObject(with: PlanStore.encoder().encode(w.store.overrides))
        let old = try PlanStore.decoder().decode(WeekOverrides.self, from: JSONSerialization.data(withJSONObject: strip(json)))
        XCTAssertEqual(dropped, ["movedLiftOrigins", "savedWorkoutId"], "fixture")
        XCTAssertEqual(old.customRoutineByDate, w.store.overrides.customRoutineByDate)
        XCTAssertEqual(old.displacedPlanByDate?.values.first?.movedLiftPins?.count, 1)

        w.store.overrides = old
        XCTAssertTrue(w.store.switchWorkout(on: w.left[0], to: nil))
        w.store.generate(from: w.memory, today: w.now)
        XCTAssertEqual(lifts(w.store), planned, "\(kinds(w.store))")
        XCTAssertEqual(dayOn(w.to, in: w.store)?.title, "Saved a")
    }

    // MARK: - 10. Old payloads

    /// The bytes an earlier build wrote under `pt_missed_workouts`, with no
    /// `auto` key, in PlanStore's own date encoding.
    private let oldPayload = """
    [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":1778457600,"plannedKind":"lift",\
    "plannedTitle":"Push day","resolution":{"reshuffledTo":{"_0":1778630400}},"loggedAt":1778544000},
    {"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","date":1778371200,"plannedKind":"lift",\
    "plannedTitle":"Pull day","resolution":{"dropped":{}},"loggedAt":1778457600}]
    """

    func test_oldFormatEntry_decodesWithNilAuto() throws {
        let decoded = try PlanStore.decoder().decode([MissedWorkoutEntry].self,
                                                     from: Data(oldPayload.utf8))
        XCTAssertEqual(decoded.count, 2)
        XCTAssertTrue(decoded.allSatisfy { $0.auto == nil })
        XCTAssertEqual(decoded[1].resolution, .dropped)
        guard case .reshuffledTo = decoded[0].resolution else {
            return XCTFail("expected reshuffledTo, got \(decoded[0].resolution)")
        }
    }

    func test_oldFormatLog_loadsIntoPlanStore() {
        let suite = "auto-reshuffle-old-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(oldPayload.utf8), forKey: PlanStore.missedWorkoutsKey)

        let store = PlanStore(defaults: defaults, today: day(3))
        XCTAssertEqual(store.missedWorkouts.count, 2, "an old log is kept, not discarded")
        XCTAssertTrue(store.missedWorkouts.allSatisfy { $0.auto == nil })
    }

    func test_autoRecord_roundTrips() throws {
        let undoneAt = Date(timeIntervalSinceReferenceDate: 1_000)
        let entry = MissedWorkoutEntry(date: monday(), plannedKind: .lift, plannedTitle: "Push",
                                       resolution: .userDismissed,
                                       auto: .init(movedDayId: UUID(), undoneAt: undoneAt))
        let back = try JSONDecoder().decode(MissedWorkoutEntry.self, from: JSONEncoder().encode(entry))
        XCTAssertEqual(back, entry)
    }
}
