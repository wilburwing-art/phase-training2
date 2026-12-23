import XCTest
@testable import PhaseTraining

/// What a day or a week does to a generated session: soreness, low energy, a
/// time chip and the deload change the rows they are about and no others.
final class SlotWeekTests: XCTestCase {

    private let templates = CoachDatabase.shared.sessionTemplates()
    private static let gears: [Set<Equipment>] = [[.fullGym], [.dumbbells], [.bands]]

    private func athlete(_ gear: Set<Equipment> = [.fullGym], week: Int = 1, recent: Set<Int> = [],
                         deloadAfter weekBefore: [Int]? = nil, injured: Set<Int> = [],
                         experience: ExperienceLevel = .intermediate) -> AthleteState {
        var state = AthleteState(
            sportSlug: "general-fitness", variant: .inbounds, experience: experience,
            season: .offSeason, availableEquipmentSlugs: Equipment.allowedCoachDbSlugs(gear),
            sessionsPerWeek: 3, targetObjectiveDate: nil, weekNumber: week, recentMovementIDs: recent,
            contraindicatedExerciseIDs: injured, flaggedDemands: [],
            profile: DemographicProfile.from(TrainingMemory()))
        if let weekBefore {
            state.arc = .deload
            state.weekBeforeMovementIDs = weekBefore
        }
        return state
    }

    private func rows(_ template: SessionTemplate, _ athlete: AthleteState, minutes: Int = 60,
                      lowEnergy: Bool = false) throws -> [SlotSessionFit.Row] {
        guard case .built(let rows) = SlotSessionDay.build(
            template, for: athlete, minutes: minutes, lowEnergy: lowEnergy)
        else { return try XCTUnwrap(nil, "\(template.id) did not build") }
        return rows
    }

    private func id(_ row: SlotSessionFit.Row) -> Int { row.result.movement?.exerciseId ?? -1 }
    private func ids(_ rows: [SlotSessionFit.Row]) -> Set<Int> { Set(rows.map(id)) }

    private func loads(_ row: SlotSessionFit.Row, _ bucket: MuscleBucket) -> Bool {
        WorkoutGenerator.primaryMuscleBuckets(exerciseId: id(row)).contains(bucket.rawValue)
    }

    // MARK: - Weekly balance (item 3.5)

    private func split(_ days: Int, _ focus: TrainingGoal) throws -> [SessionTemplate] {
        try (0..<days).map { index in
            let id = try XCTUnwrap(SplitPlan.templateId(daysPerWeek: days, focus: focus, liftIndex: index))
            return try XCTUnwrap(templates.first { $0.id == id }, id)
        }
    }

    private func balanced(_ week: [SessionTemplate], _ state: AthleteState, minutes: Int = 60) throws
        -> [[SlotSessionFit.Row]] {
        let outcomes = SlotWeek.build(week.map { .generated($0) }, for: state, minutes: minutes,
                                      emphasis: .init(week[0].objective), press: .none)
        return try zip(week, outcomes).map { template, outcome in
            guard case .built(_, let rows) = outcome else { return try XCTUnwrap(nil, "\(template.id) did not build") }
            return rows
        }
    }

    private func ledger(_ week: [[SlotSessionFit.Row]]) -> SetLedger {
        SetLedger.planned(rows: week.joined().enumerated().map { index, row in
            GeneratedExercise(id: "r\(index)", exerciseId: id(row), name: "", isCompound: true, sets: row.sets,
                              reps: "8", restSeconds: 90, rpe: String(row.rpe))
        })
    }

    /// Weeks of 1 to 6 days: inside the scaled ceilings, inside the minutes, and
    /// no lead slot touched. Main slots give sets in beginner weeks only.
    func test_balancedWeek_endsInsideTheScaledCeilings() throws {
        var weeks = 0, trimmed = 0, added = 0, over: [String] = [], under: [String: Int] = [:], mainCuts: [String: Int] = [:]
        for gear in Self.gears {
            for experience in ExperienceLevel.allCases {
                for days in 1...6 {
                    for focus in [TrainingGoal.strength, .size, .sportPerformance] {
                        for week in 1...3 {
                            for minutes in [30, 60, 75] {
                                let state = athlete(gear, week: week, experience: experience)
                                let split = try split(days, focus)
                                let label = "\(gear.map(\.rawValue)) \(experience) \(days)d \(focus) wk\(week) \(minutes)min"
                                let after = try balanced(split, state, minutes: minutes)
                                let before = try split.map { try rows($0, state, minutes: minutes) }
                                weeks += 1
                                for (old, new) in zip(before, after) {
                                    XCTAssertLessThanOrEqual(SlotSessionFit.estimatedMinutes(new), Double(minutes), label)
                                    for row in old {
                                        let now = new.first { $0.result == row.result }?.sets ?? 0
                                        switch row.result.slot.tier {
                                        case .lead: XCTAssertEqual(now, row.sets, label)
                                        case .main:
                                            XCTAssertLessThanOrEqual(now, row.sets, label)
                                            if now < row.sets { mainCuts["\(experience)", default: 0] += row.sets - now }
                                        case .accessory: break
                                        }
                                        if row.result.slot.isRequired { XCTAssertGreaterThanOrEqual(now, 2, label) }
                                        XCTAssertLessThanOrEqual(now, 4, label)
                                        trimmed += max(0, row.sets - now)
                                        added += max(0, now - row.sets)
                                    }
                                    XCTAssertTrue(new.allSatisfy { row in old.contains { $0.result == row.result } }, label)
                                }
                                let sets = ledger(after)
                                for bucket in MuscleBucket.allCases {
                                    let band = WeeklySetBands.band(bucket, .init(split[0].objective),
                                                                   experience: experience, liftDays: days)
                                    if sets.sets(bucket) > band.upperBound {
                                        over.append("\(label) \(bucket.rawValue) \(sets.sets(bucket))/\(band.upperBound)")
                                    }
                                    if sets.sets(bucket) < band.lowerBound {
                                        under["\(days)d \(minutes)min", default: 0] += 1
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        print("SLOT_WEEK \(weeks) weeks, \(trimmed) sets trimmed, \(added) added, \(over.count) over, under \(under), main cuts \(mainCuts)")
        over.prefix(40).forEach { print("SLOT_WEEK over \($0)") }
        XCTAssertEqual(weeks, 3 * 3 * 6 * 3 * 3 * 3)
        XCTAssertGreaterThan(trimmed, 0)
        XCTAssertGreaterThan(added, 0)
        XCTAssertEqual(Set(mainCuts.keys), ["\(ExperienceLevel.beginner)"])
        XCTAssertTrue(over.isEmpty, "\(over.count) muscle weeks over: \(over.prefix(5))")
    }

    /// A written day counts toward the week and comes back untouched. Two days
    /// of written triceps work leave the generated days no room for their own.
    func test_writtenDays_countAndAreNotEdited() throws {
        let state = athlete()
        let upper = try XCTUnwrap(templates.first { $0.id == "complement-upper-push-general" })
        let pushdown = try XCTUnwrap(CoachDatabase.shared.slotMovements(.triceps)
            .first { $0.slug == "tricep-pushdown" }).exerciseId
        func written(_ sets: Int) -> SlotWeek.Day {
            .written([GeneratedExercise(id: "w", exerciseId: pushdown, name: "", isCompound: false, sets: sets,
                                        reps: "10", restSeconds: 60, rpe: "8")])
        }
        func triceps(_ days: [SlotWeek.Day]) throws -> Int {
            let outcomes = SlotWeek.build(days, for: state, minutes: 60, emphasis: .general, press: .atLeast(6))
            XCTAssertEqual(outcomes.dropFirst(), [.written, .written])
            guard case .built(_, let rows) = outcomes[0] else { return try XCTUnwrap(nil, "did not build") }
            XCTAssertGreaterThanOrEqual(ledger([rows]).sets(.push), 6)
            return rows.filter { $0.result.slot.kind == .triceps }.reduce(0) { $0 + $1.sets }
        }
        let light = try triceps([.generated(upper), written(1), written(0)])
        XCTAssertGreaterThanOrEqual(try triceps([.generated(upper), written(0), written(0)]), light)
        // 8 is the ceiling: 7 written leaves one set for presses worth 4.5.
        XCTAssertEqual(try triceps([.generated(upper), written(4), written(3)]), 2)
    }

    /// Too much pressing changes one day's template, only when one is offered.
    func test_climberWeek_changesTheDayThatCannotBeSettled() throws {
        let push = try XCTUnwrap(templates.first { $0.id == ComplementFocus.upperPush.templateId })
        let upper = try XCTUnwrap(templates.first { $0.id == ComplementFocus.upperBody.templateId })
        let row = try XCTUnwrap(CoachDatabase.shared.slotMovements(.horizontalPull).first).exerciseId
        let written = SlotWeek.Day.written([GeneratedExercise(
            id: "w", exerciseId: row, name: "", isCompound: true, sets: 2, reps: "8", restSeconds: 90, rpe: "8")])
        func served(_ day: SlotWeek.Day) -> String? {
            guard case .built(let template, _) = SlotWeek.build(
                [day, written], for: athlete(), minutes: 60, emphasis: .general, press: .matchesPulling)[0]
            else { return nil }
            return template.id
        }
        XCTAssertEqual(served(.generated(push)), push.id)
        XCTAssertEqual(served(.generated(push, easing: upper)), upper.id)
    }

    /// The day's own changes run on the balanced sets: a time chip and a deload
    /// only take away, and an unchanged day serves them as they are.
    func test_balancedDay_takesTheDaysChanges() throws {
        func user(week: Int = 1, after: [Int]? = nil) -> AthleteState {
            athlete([.dumbbells], week: week, deloadAfter: after, experience: .beginner)
        }
        let split = try split(4, .strength)
        let week = try balanced(split, user())
        var moved = 0
        for (template, rows) in zip(split, week) {
            func day(_ state: AthleteState, _ minutes: Int) throws -> [SlotSessionFit.Row] {
                guard case .built(let out) = SlotSessionDay.build(template, for: state, minutes: minutes, balanced: rows)
                else { return try XCTUnwrap(nil, template.id) }
                return out
            }
            XCTAssertEqual(try day(user(), 60), rows)
            if try rows != self.rows(template, user()) { moved += 1 }
            let short = try day(user(), 30)
            XCTAssertLessThanOrEqual(SlotSessionFit.estimatedMinutes(short), 30)
            for row in short {
                XCTAssertLessThanOrEqual(row.sets, try XCTUnwrap(rows.first { $0.result == row.result }).sets)
            }
            let deload = try day(user(week: 4, after: rows.map(id)), 60)
            XCTAssertEqual(deload.map(\.sets), rows.map { max(1, Int((Double($0.sets) * 0.7).rounded())) })
        }
        XCTAssertGreaterThan(moved, 0)
    }

    /// One sore muscle on one day of a balanced week. The refilled rows stay
    /// inside what the other days leave; every other row is served as it was. A
    /// week can stay over only when its required refills pass the ceiling at the
    /// fewest sets they can take: a lead keeps its own, any other goes to 2.
    func test_soreDay_keepsTheWeekInsideTheCeilings() throws {
        var cells = 0, failed = 0, overBefore = 0, overAfter = 0, trimmed = 0, dropped = 0, over: [String] = [], unexplained: [String] = []
        for experience in ExperienceLevel.allCases {
            for days in 3...6 {
                for focus in [TrainingGoal.strength, .size, .sportPerformance] {
                    let state = athlete(experience: experience)
                    let templates = try split(days, focus)
                    let week = templates.map { SlotWeek.Day.generated($0) }
                    let emphasis = WeeklySetBands.Emphasis(templates[0].objective)
                    let outcomes = SlotWeek.build(week, for: state, minutes: 60, emphasis: emphasis, press: .none)
                    let rested = try outcomes.map { outcome -> [SlotSessionFit.Row] in
                        guard case .built(_, let rows) = outcome else { return try XCTUnwrap(nil, "did not build") }
                        return rows
                    }
                    for day in 0..<days {
                        let room = SlotWeek.room(on: day, of: week, balanced: outcomes, for: state, emphasis: emphasis)
                        for sore in MuscleBucket.allCases where rested[day].contains(where: { loads($0, sore) }) {
                            let label = "\(experience) \(days)d \(focus) day \(day + 1) sore \(sore.rawValue)"
                            var blocked = state
                            blocked.blockedBuckets = [sore.rawValue]
                            func build(_ room: [MuscleBucket: Double]) -> [SlotSessionFit.Row]? {
                                guard case .built(let rows) = SlotSessionDay.build(
                                    templates[day], for: blocked, minutes: 60, balanced: rested[day], room: room)
                                else { return nil }
                                return rows
                            }
                            cells += 1
                            guard let free = build([:]), let kept = build(room) else { failed += 1; continue }
                            func overs(_ rows: [SlotSessionFit.Row]) -> [(line: String, isForced: Bool)] {
                                var served = rested
                                served[day] = rows
                                let sets = ledger(served)
                                let same = rows.filter { rested[day].contains($0) }
                                let forced = rows.filter { !rested[day].contains($0) && $0.result.slot.isRequired }
                                served[day] = same + forced.map { row in
                                    var row = row
                                    if row.result.slot.tier != .lead { row.sets = 2 }
                                    return row
                                }
                                let least = ledger(served)
                                return MuscleBucket.allCases.compactMap { bucket -> (line: String, isForced: Bool)? in
                                    let ceiling = WeeklySetBands.band(bucket, emphasis, experience: experience,
                                                                      liftDays: days).upperBound
                                    guard sets.sets(bucket) > ceiling else { return nil }
                                    let line = "\(label): \(bucket.rawValue) \(sets.sets(bucket))/\(ceiling)"
                                    return (line + " \(forced.map { "\($0.result.slot.kind) \($0.result.slot.tier)" })",
                                            least.sets(bucket) > ceiling)
                                }
                            }
                            if !overs(free).isEmpty { overBefore += 1 }
                            let left = overs(kept)
                            if !left.isEmpty { overAfter += 1 }
                            over += left.map(\.line)
                            unexplained += left.filter { !$0.isForced }.map(\.line)
                            for row in free {
                                let now = kept.first { $0.result == row.result }?.sets ?? 0
                                if rested[day].contains(row) { XCTAssertEqual(now, row.sets, label); continue }
                                XCTAssertLessThanOrEqual(now, row.sets, label)
                                if now == 0 { XCTAssertFalse(row.result.slot.isRequired, label); dropped += 1 }
                                else { XCTAssertGreaterThanOrEqual(now, 2, label); trimmed += row.sets - now }
                            }
                        }
                    }
                }
            }
        }
        print("SORE_WEEK \(cells) cells, \(failed) failed, \(overBefore) over before, \(overAfter) over after, \(trimmed) sets trimmed, \(dropped) dropped")
        over.forEach { print("SORE_WEEK over \($0)") }
        XCTAssertGreaterThan(cells, 900)
        XCTAssertGreaterThan(overBefore, 4 * overAfter)
        XCTAssertTrue(unexplained.isEmpty, "\(unexplained.count) over: \(unexplained.prefix(5))")
    }

    // MARK: - Soreness

    func test_blockedMuscle_refillsOnlyTheSlotsThatLoadIt() throws {
        var replaced = 0
        for template in templates {
            let before = try rows(template, athlete())
            for bucket in MuscleBucket.allCases {
                var sore = athlete()
                sore.blockedBuckets = [bucket.rawValue]
                let label = "\(template.id) \(bucket.rawValue)"
                switch SlotSessionDay.build(template, for: sore, minutes: 60) {
                case .failed(let result):
                    XCTAssertTrue(result.slot.isRequired, label)
                    XCTAssertTrue(before.contains { $0.result.slot == result.slot && loads($0, bucket) }, label)
                case .built(let after):
                    XCTAssertEqual(ids(after).count, after.count, "\(label) repeats a movement")
                    XCTAssertFalse(after.contains { loads($0, bucket) }, label)
                    for old in before {
                        let new = after.first { $0.result.slot == old.result.slot }
                        if !loads(old, bucket) {
                            XCTAssertEqual(new, old, label)
                        } else if let new {
                            XCTAssertEqual(new.sets, old.sets, label)
                            replaced += 1
                        } else {
                            XCTAssertFalse(old.result.slot.isRequired, label)
                        }
                    }
                    XCTAssertLessThanOrEqual(after.count, before.count, label)
                }
            }
        }
        XCTAssertGreaterThan(replaced, 0)
    }

    func test_easedMuscle_capsItsRowsAndKeepsTheSession() throws {
        var capped = 0
        for template in templates {
            let before = try rows(template, athlete())
            for bucket in MuscleBucket.allCases {
                var sore = athlete()
                sore.easedBuckets = [bucket.rawValue]
                let after = try rows(template, sore)
                XCTAssertEqual(after.map(\.result), before.map(\.result), template.id)
                XCTAssertEqual(after.map(\.sets), before.map(\.sets), template.id)
                for (old, new) in zip(before, after) {
                    XCTAssertEqual(new.rpe, loads(old, bucket) ? min(old.rpe, 7) : old.rpe, template.id)
                    if new.rpe < old.rpe { capped += 1 }
                }
            }
        }
        XCTAssertGreaterThan(capped, 0)
    }

    // MARK: - Low energy and time

    func test_lowEnergy_takesASetFromAllButTheLead() throws {
        for template in templates {
            let before = try rows(template, athlete())
            let after = try rows(template, athlete(), lowEnergy: true)
            XCTAssertEqual(after.map(\.result), before.map(\.result), template.id)
            XCTAssertEqual(after.map(\.sets), before.enumerated().map { $0 == 0 ? $1.sets : max(1, $1.sets - 1) },
                           template.id)
            XCTAssertEqual(after.map(\.rpe), before.map { min($0.rpe, 7) }, template.id)
        }
    }

    func test_timeChip_onlyTakesAway() throws {
        var dropped = 0
        for template in templates {
            let before = try rows(template, athlete())
            for minutes in [45, 30, 20] {
                let after = try rows(template, athlete(), minutes: minutes)
                for row in after {
                    let old = try XCTUnwrap(before.first { $0.result == row.result }, "\(template.id) at \(minutes)")
                    XCTAssertLessThanOrEqual(row.sets, old.sets, "\(template.id) at \(minutes)")
                }
                dropped += before.count - after.count
            }
        }
        XCTAssertGreaterThan(dropped, 0)
    }

    // MARK: - Deload

    /// Weeks one after another, each with the weeks before it recent, then the
    /// deload. A deload in week 5 falls in a new seed block, and a sore week
    /// before it served movements the seed alone would not give.
    func test_deloadWeek_repeatsTheWeekBefore() throws {
        var normalWeekDiffers = 0, cut = 0, sessions = 0
        for gear in Self.gears {
            for template in templates {
                for (deloadWeek, sore, minutes) in [(4, false, 60), (5, false, 60), (5, true, 60), (4, false, 30)] {
                    let label = "\(template.id) \(gear.map(\.rawValue)) week \(deloadWeek) sore \(sore) at \(minutes)"
                    var recent: Set<Int> = []
                    var last: [SlotSessionFit.Row] = []
                    for week in 1..<deloadWeek {
                        var state = athlete(gear, week: week, recent: recent)
                        if sore && week == deloadWeek - 1 { state.blockedBuckets = [MuscleBucket.biceps.rawValue] }
                        last = try rows(template, state, minutes: minutes)
                        recent.formUnion(ids(last))
                    }
                    let deload = try rows(template, athlete(gear, week: deloadWeek, recent: recent,
                                                            deloadAfter: last.map(id)), minutes: minutes)
                    XCTAssertEqual(deload.map(id), last.map(id), label)
                    XCTAssertEqual(deload.map(\.result.slot), last.map(\.result.slot), label)
                    for (was, now) in zip(last, deload) {
                        if SlotScore.isHeld(was.result.slot), !sore { XCTAssertEqual(id(now), id(was), label) }
                        XCTAssertEqual(now.sets, max(1, Int((Double(was.sets) * 0.7).rounded())), label)
                        XCTAssertEqual(now.rpe, was.rpe, label)
                        if now.sets < was.sets { cut += 1 }
                    }
                    let normal = try rows(template, athlete(gear, week: deloadWeek, recent: recent), minutes: minutes)
                    if ids(normal) != ids(last) { normalWeekDiffers += 1 }
                    sessions += 1
                }
            }
        }
        XCTAssertEqual(sessions, 3 * 32 * 4)
        XCTAssertGreaterThan(cut, 0)
        XCTAssertGreaterThan(normalWeekDiffers, 0)
    }

    /// A movement injured since last week is replaced, and the rest repeats.
    func test_deloadWeek_dropsWhatTheAthleteCanNoLongerDo() throws {
        for template in templates {
            let last = try rows(template, athlete(week: 3))
            let hurt = id(try XCTUnwrap(last.last))
            let deload = try rows(template, athlete(week: 4, deloadAfter: last.map(id), injured: [hurt]))
            XCTAssertFalse(ids(deload).contains(hurt), template.id)
            XCTAssertEqual(ids(last).subtracting(ids(deload)), [hurt], template.id)
        }
    }

    func test_deloadWeek_withNoWeekBefore_keepsTheHeldLifts() throws {
        for template in templates {
            let last = try rows(template, athlete(week: 4))
            let deload = try rows(template, athlete(week: 5, deloadAfter: []))
            XCTAssertEqual(deload.map(\.result.movement), last.map(\.result.movement), template.id)
        }
    }

    /// Changes stack: the deload cuts first, then low energy takes its set.
    func test_deloadAndLowEnergy_stack() throws {
        let template = try XCTUnwrap(templates.first)
        let last = try rows(template, athlete(week: 3))
        let state = athlete(week: 4, deloadAfter: last.map(id))
        let deload = try rows(template, state)
        let tired = try rows(template, state, lowEnergy: true)
        XCTAssertEqual(tired.map(\.sets), deload.enumerated().map { $0 == 0 ? $1.sets : max(1, $1.sets - 1) })
    }
}
