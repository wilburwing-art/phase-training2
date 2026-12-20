import XCTest
@testable import PhaseTraining

/// What a day or a week does to a generated session: soreness, low energy, a
/// time chip and the deload change the rows they are about and no others.
final class SlotWeekTests: XCTestCase {

    private let templates = CoachDatabase.shared.sessionTemplates()
    private static let gears: [Set<Equipment>] = [[.fullGym], [.dumbbells], [.bands]]

    private func athlete(_ gear: Set<Equipment> = [.fullGym], week: Int = 1, recent: Set<Int> = [],
                         deloadAfter weekBefore: Set<Int>? = nil, injured: Set<Int> = []) -> AthleteState {
        var state = AthleteState(
            sportSlug: "general-fitness", variant: .inbounds, experience: .intermediate,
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
                                                            deloadAfter: ids(last)), minutes: minutes)
                    XCTAssertEqual(ids(deload), ids(last), label)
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
            let deload = try rows(template, athlete(week: 4, deloadAfter: ids(last), injured: [hurt]))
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
        let state = athlete(week: 4, deloadAfter: ids(last))
        let deload = try rows(template, state)
        let tired = try rows(template, state, lowEnergy: true)
        XCTAssertEqual(tired.map(\.sets), deload.enumerated().map { $0 == 0 ? $1.sets : max(1, $1.sets - 1) })
    }
}
