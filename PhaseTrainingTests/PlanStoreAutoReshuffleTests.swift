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

        // A check-in accept carries no auto record.
        let diff = store.proposeMissedReshuffle(missedDate: day(1), now: thu)!
        store.applyMissedReshuffle(diff, missedDate: day(1), now: thu)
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
        let diff = manualStore.proposeMissedReshuffle(missedDate: day(1), now: thu)!
        manualStore.applyMissedReshuffle(diff, missedDate: day(1), now: thu)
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
        let diff = manual.proposeMissedReshuffle(missedDate: day(1), now: thu)!
        manual.applyMissedReshuffle(diff, missedDate: day(1), now: thu)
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
