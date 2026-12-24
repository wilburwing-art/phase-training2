import XCTest
@testable import PhaseTraining

/// `generateLift` with the slot generator switched on: complement days and
/// no-sport days come from a template, pass every check, or are served written.
final class SlotServingTests: XCTestCase {

    private static let monday: Date = {
        var cal = Calendar.current; cal.firstWeekday = 2
        return cal.date(from: DateComponents(year: 2026, month: 11, day: 9))!
    }()

    override func setUp() {
        super.setUp()
        SlotServing.override = true
    }

    override func tearDown() {
        SlotServing.override = nil
        super.tearDown()
    }

    // MARK: - Fixtures

    private func memory(_ sport: String? = nil, season: SeasonPhase = .offSeason, focus: TrainingGoal = .sportPerformance,
                        gear: [Equipment] = [.fullGym], experience: ExperienceLevel = .intermediate,
                        days: Int = 3, minutes: Int = 60) -> TrainingMemory {
        var m = TrainingMemory()
        if let sport {
            let resolved = Sport.resolve(slug: sport)
            m.primarySport = resolved
            m.sports = [resolved]
            m.seasonsBySport = [resolved: season]
        }
        m.defaultSeason = season
        if focus != .sportPerformance { m.focusByPhase[m.seasonForPlanner] = focus }
        m.experience = experience
        m.equipment = gear
        m.liftDaysPerWeek = days
        m.sessionMinutes = minutes
        m.phaseStartedAt = Self.monday
        m.planClock = Self.monday
        return m
    }

    private func lift(_ m: TrainingMemory, _ index: Int, context: GeneratorContext = .empty, date: Date? = nil,
                      dayMinutes: Int? = nil, recent: Set<Int> = [],
                      strategy: GeneratorStrategy = .auto) -> GeneratedWorkout {
        WorkoutGenerator.generateLift(
            liftIndex: index, totalLifts: m.liftDaysPerWeek, memory: m, profile: DemographicProfile.from(m),
            hashSeed: "slots", recentlyPicked: recent, context: context,
            strategy: strategy, date: date, dayMinutes: dayMinutes)
    }

    private func week(_ m: TrainingMemory, context: GeneratorContext = .empty,
                      recent: Set<Int> = [], strategy: GeneratorStrategy = .auto) -> [GeneratedWorkout] {
        (0..<m.liftDaysPerWeek).map { lift(m, $0, context: context, recent: recent, strategy: strategy) }
    }

    /// Hard check-in soreness on the day itself.
    private func sore(_ m: TrainingMemory, _ buckets: [MuscleBucket], on date: Date) -> TrainingMemory {
        var m = m
        m.soreness = [SorenessEntry(date: date, soreness: "high", areas: buckets.map(\.rawValue))]
        return m
    }

    private func isGenerated(_ w: GeneratedWorkout) -> Bool { !w.exercises.isEmpty && w.exercises.allSatisfy { $0.slotReason != nil } }
    private func isWritten(_ w: GeneratedWorkout) -> Bool { w.authoredRoutineId != nil }
    private func ids(_ w: GeneratedWorkout) -> [Int] { w.exercises.map(\.exerciseId) }

    // MARK: - The switch

    func test_offByDefault_andNothingChanges() {
        SlotServing.override = nil
        XCTAssertFalse(SlotServing.isEnabled)
        let climber = week(memory("climbing", days: 4))
        XCTAssertTrue(climber.allSatisfy { $0.exercises.allSatisfy { $0.slotReason == nil && $0.repBand == nil } })
        XCTAssertEqual(lift(memory(), 0).provenance, "no-supported-sport")
    }

    // MARK: - What is served

    func test_noSportWeek_followsTheSplit() {
        for (focus, days, titles) in [
            (TrainingGoal.strength, 3, ["Full body A", "Full body B", "Full body C"]),
            (.size, 4, ["Upper A", "Lower A", "Upper B", "Lower B"]),
            (.sportPerformance, 2, ["Full body A", "Full body B"]),
        ] {
            let served = week(memory(focus: focus, days: days))
            XCTAssertEqual(served.map(\.title), titles)
            XCTAssertTrue(served.allSatisfy(isGenerated), "\(focus)")
            XCTAssertTrue(served.allSatisfy { $0.fallbackChecks == nil && $0.estimatedMinutes <= 60 })
        }
        let named = lift(memory("general-fitness"), 0)
        XCTAssertEqual(ids(named), ids(lift(memory(), 0)), "General Fitness as the sport is the same week")
    }

    /// Item 4.4: every served generated row says why it is there, and a plank
    /// or a carry keeps its time or distance.
    func test_everyGeneratedRowHasAReasonAndReadableReps() throws {
        var rows = 0, timed = 0
        for m in [memory(), memory(focus: .size, days: 6), memory("climbing", days: 6), memory("alpine-skiing", days: 6)] {
            for workout in week(m) where workout.fallbackChecks == nil && !isWritten(workout) {
                guard workout.provenance.contains("template") else { continue }
                for row in workout.exercises {
                    rows += 1
                    XCTAssertNotNil(row.slotReason, row.name)
                    let catalog = try XCTUnwrap(CoachDatabase.shared.exercise(id: row.exerciseId)?.defaultReps)
                    if catalog.contains("sec") || catalog.contains("ft") {
                        timed += 1
                        XCTAssertEqual(row.reps, catalog)
                        XCTAssertNil(row.repBand, row.name)
                    } else {
                        let band = try XCTUnwrap(row.repBand, "\(row.name) \(row.reps)")
                        XCTAssertTrue(row.reps.hasPrefix("\(band.lowerBound)"), "\(row.name) \(row.reps)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(rows, 60)
        XCTAssertGreaterThan(timed, 0, "no timed row was served, so its reps were not checked")
    }

    func test_sportDaysAreUntouched_andComplementDaysComeFromTemplates() {
        for sport in ["climbing", "alpine-skiing", "mountaineering"] {
            let m = memory(sport, days: 4)
            let on = week(m)
            SlotServing.override = false
            let off = week(m)
            SlotServing.override = true
            let family = SessionMix.family(forSport: sport)
            for index in 0..<4 {
                if case .complement = SessionMix.role(liftIndex: index, totalLifts: 4, phase: .offSeason, family: family) {
                    XCTAssertTrue(isGenerated(on[index]), "\(sport) \(index): \(on[index].provenance) \(on[index].fallbackChecks ?? [])")
                    XCTAssertTrue(on[index].provenance.hasPrefix("complement"))
                } else {
                    XCTAssertEqual(on[index], off[index], "\(sport) \(index)")
                }
            }
        }
    }

    func test_enduranceFocus_isServedTheCircuits() {
        for sport in [nil, "climbing"] {
            let served = week(memory(sport, focus: .endurance, days: 4))
            for workout in served where sport == nil || workout.provenance.contains("complement") {
                XCTAssertEqual(CoachDatabase.shared.routineGoal(id: workout.authoredRoutineId ?? 0), "endurance", workout.title)
                XCTAssertNil(workout.fallbackChecks)
            }
        }
    }

    // MARK: - One cut per change

    /// The day is cut by `SlotSessionDay`; the planner and the check-in must
    /// not cut it again. Each day repeats its own movements from last week,
    /// which rotation had moved off the week's own seed.
    func test_deload_isCutOnce_andRepeatsLastWeek() {
        for m in [memory(focus: .size, days: 4), memory("climbing", days: 6)] {
            let (last, deload) = deloadWeek(after: m)
            var checked = 0
            for (before, workout) in zip(last, deload) where isGenerated(workout) {
                checked += 1
                XCTAssertEqual(workout.deloadScaled, true)
                XCTAssertEqual(ids(workout), ids(before), workout.title)
                XCTAssertEqual(workout.exercises.map(\.sets), before.exercises.map { Self.cut($0.sets) }, workout.title)
                let day = DayPlan(date: Self.monday, kind: .lift, title: workout.title, generatedWorkout: workout)
                let plan = WeekPlan(days: [day], generatedAt: Self.monday, inputsHash: "")
                XCTAssertEqual(Planner.scaleForDeload(plan: plan).days[0].generatedWorkout, workout)
            }
            XCTAssertGreaterThan(checked, 0)
        }
    }

    /// Beginners' sport days come from the engine, which cuts its own deload.
    /// Counting them cut would leave the generated days sets to add.
    func test_deload_besideEngineSportDays_isTheSameCut() {
        var checked = 0
        for sport in ["alpine-skiing", "climbing"] {
            for season in [SeasonPhase.offSeason, .preSeason] {
                for days in 4...6 {
                    let (last, deload) = deloadWeek(after: memory(sport, season: season, experience: .beginner, days: days))
                    for (before, workout) in zip(last, deload) where isGenerated(workout) {
                        XCTAssertEqual(ids(workout), ids(before), "\(sport) \(season) \(days)d \(workout.title)")
                        checked += 1
                        XCTAssertEqual(workout.exercises.map(\.sets), before.exercises.map { Self.cut($0.sets) },
                                       "\(sport) \(season) \(days)d \(workout.title)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 20)
    }

    /// Backlog 4.19: last week's own cut (low energy, readiness, less time) is
    /// not cut again.
    func test_deload_afterADayAlreadyCut_isCutFromItsFullSets() {
        let m = memory(focus: .size, days: 4)
        var building = GeneratorContext.empty
        building.arcPosition = .build(week: 3, deloadNext: true)
        var unready = building
        (unready.readinessScore, unready.hasReadinessData) = (0.2, true)
        var tired = m
        tired.soreness = [SorenessEntry(date: Self.monday, energy: "low", soreness: "none")]
        let full = week(m, context: building)
        let cutWeeks = [
            "readiness": week(m, context: unready),
            "low energy": (0..<4).map { lift(tired, $0, context: building, date: Self.monday) },
        ]
        func deload(after last: [GeneratedWorkout]) -> [GeneratedWorkout] {
            var next = m
            next.planClock = Calendar.current.date(byAdding: .day, value: 7, to: Self.monday)
            var context = GeneratorContext.empty
            context.arcPosition = .deload
            context.weekBeforeLiftIds = Dictionary(uniqueKeysWithValues: last.enumerated().map { ($0.offset, ids($0.element)) })
            context.weekBeforeLiftSets = Dictionary(uniqueKeysWithValues: last.enumerated().map { ($0.offset, GeneratorContext.uncutSets(of: $0.element)) })
            return week(next, context: context, recent: Set(last.flatMap(ids)))
        }
        XCTAssertTrue(full.allSatisfy { $0.exercises.allSatisfy { $0.uncutSets == nil } }, "nothing was cut")
        for (why, last) in cutWeeks {
            XCTAssertEqual(last.map(ids), full.map(ids), "fixture: \(why)")
            XCTAssertNotEqual(last.map { $0.exercises.map(\.sets) }, full.map { $0.exercises.map(\.sets) }, "fixture: \(why) cut nothing")
            for (day, workout) in deload(after: last).enumerated() {
                XCTAssertEqual(ids(workout), ids(full[day]), "\(why) \(workout.title)")
                XCTAssertEqual(workout.exercises.map(\.sets), full[day].exercises.map { Self.cut($0.sets) }, "\(why) \(workout.title)")
                XCTAssertEqual(workout.exercises.map { $0.uncutSets ?? $0.sets }, full[day].exercises.map(\.sets),
                               "\(why): a second deload would start from the full sets too")
            }
        }
    }

    private static func cut(_ sets: Int) -> Int { max(1, Int((Double(sets) * 0.7).rounded())) }

    /// Week 3 of a block, rotated by the picks of the weeks before, and the
    /// deload after it.
    private func deloadWeek(after m: TrainingMemory) -> (last: [GeneratedWorkout], deload: [GeneratedWorkout]) {
        var building = GeneratorContext.empty
        building.arcPosition = .build(week: 3, deloadNext: true)
        let recent = Set(week(m, context: building).flatMap(ids))
        let last = week(m, context: building, recent: recent)
        XCTAssertNotEqual(recent, Set(last.flatMap(ids)), "fixture: rotation changed nothing")
        var next = m
        next.planClock = Calendar.current.date(byAdding: .day, value: 7, to: Self.monday)
        var context = GeneratorContext.empty
        context.arcPosition = .deload
        context.weekBeforeLiftIds = Dictionary(uniqueKeysWithValues: last.enumerated().map { ($0.offset, ids($0.element)) })
        context.weekBeforeLiftSets = Dictionary(uniqueKeysWithValues: last.enumerated().map { ($0.offset, GeneratorContext.uncutSets(of: $0.element)) })
        return (last, week(next, context: context, recent: recent.union(last.flatMap(ids))))
    }

    /// A generated day's sets are uncut while the week is balanced, so an
    /// engine sport day beside it is counted uncut too.
    func test_engineSportDay_canKeepItsFullSets() {
        var state = AthleteState.from(memory("alpine-skiing", experience: .beginner))
        state.arc = .deload
        let cut = SportSeasonGenerator.generateSession(state, sessionIndex: 0)
        state.keepsFullSets = true
        let full = SportSeasonGenerator.generateSession(state, sessionIndex: 0)
        XCTAssertEqual(ids(cut), ids(full))
        XCTAssertEqual(cut.deloadScaled, true)
        XCTAssertNil(full.deloadScaled)
        XCTAssertLessThan(cut.exercises.reduce(0) { $0 + $1.sets }, full.exercises.reduce(0) { $0 + $1.sets })
    }

    func test_lowEnergy_isCutOnce() {
        var m = memory(focus: .size, days: 4)
        let today = Date()
        let normal = lift(m, 0, date: today)
        m.soreness = [SorenessEntry(date: today, energy: "low", soreness: "none")]
        let easy = lift(m, 0, date: today)
        XCTAssertNil(normal.easedForLowEnergy)
        XCTAssertEqual(easy.easedForLowEnergy, true)
        XCTAssertEqual(ids(easy), ids(normal))
        XCTAssertEqual(easy.exercises.map(\.sets), normal.exercises.enumerated().map { $0.offset == 0 ? $0.element.sets : max(1, $0.element.sets - 1) })
        XCTAssertTrue(easy.exercises.allSatisfy { Double($0.rpe ?? "") ?? 9 <= 7 })
    }

    func test_shorterDay_fitsAndKeepsTheRest() {
        let m = memory(days: 3)
        let usual = lift(m, 0, date: Self.monday), short = lift(m, 0, date: Self.monday, dayMinutes: 35)
        XCTAssertTrue(isGenerated(short))
        XCTAssertLessThanOrEqual(short.estimatedMinutes, 35)
        XCTAssertEqual(short.timeBudgetMinutes == nil, true, "a shortened day is not a check-in chip")
        XCTAssertTrue(Set(ids(short)).isStrictSubset(of: Set(ids(usual))))
    }

    // MARK: - Tone, readiness, age and the coach (item 4.13)

    private func toned(_ tone: WeekTone, _ m: TrainingMemory) -> GeneratorStrategy {
        Planner.applyWeekTone(base: .auto, tone: tone, sessionMinutes: m.sessionMinutes)
    }

    private func sets(_ week: [GeneratedWorkout]) -> [[Int]] { week.map { $0.exercises.map(\.sets) } }

    private static let mixedWeeks: [(sport: String?, days: Int, experience: ExperienceLevel)] = [
        (nil, 3, .intermediate), (nil, 4, .advanced), ("climbing", 4, .intermediate), ("alpine-skiing", 5, .beginner),
        ("mountaineering", 4, .advanced), ("running", 4, .intermediate),
    ]

    /// A recovery week takes sets off what the day would have had, down to two.
    /// A beginner's sport days are cut by the engine and must not leave the
    /// generated days sets to add.
    func test_recoveryTone_cutsTheSameSession() {
        var cut = 0
        for (sport, days, experience) in Self.mixedWeeks {
            let m = memory(sport, experience: experience, days: days)
            let usual = week(m), easy = week(m, strategy: toned(.recovery, m))
            for (before, after) in zip(usual, easy) where isGenerated(before) {
                XCTAssertEqual(ids(after), ids(before), before.title)
                XCTAssertEqual(after.exercises.map(\.sets), before.exercises.map { max(2, Int(Double($0.sets) * 0.7)) }, before.title)
                cut += zip(before.exercises, after.exercises).filter { $0.sets > $1.sets }.count
            }
        }
        XCTAssertGreaterThan(cut, 20)
    }

    /// A build week adds sets where the week has room: no day is written for
    /// it, and a muscle over its ceiling gets no set it did not have. The
    /// engine pushes a beginner's sport days too, which moves the ceilings and
    /// can change one optional movement.
    func test_buildTone_addsSetsInsideTheWeek() {
        var added = 0, generated = 0
        for (sport, days, experience) in Self.mixedWeeks {
            for minutes in [45, 75] {
                let m = memory(sport, experience: experience, days: days, minutes: minutes)
                let usual = week(m), hard = week(m, strategy: toned(.build, m))
                let cell = "\(sport ?? "none") \(days)d \(minutes)min"
                XCTAssertEqual(hard.map(\.fallbackChecks), usual.map(\.fallbackChecks), cell)
                for (before, after) in zip(usual, hard) where isGenerated(before) {
                    generated += 1
                    XCTAssertLessThanOrEqual(after.estimatedMinutes, minutes, cell)
                    if experience == .beginner {
                        XCTAssertLessThanOrEqual(Set(ids(after)).symmetricDifference(ids(before)).count, 1, cell)
                        continue
                    }
                    XCTAssertEqual(ids(after), ids(before), cell)
                    XCTAssertTrue(zip(before.exercises, after.exercises).allSatisfy { $0.sets <= $1.sets && $1.sets <= $0.sets + 1 }, cell)
                    added += zip(before.exercises, after.exercises).reduce(0) { $0 + $1.1.sets - $1.0.sets }
                }
                let all = SetLedger.planned(rows: hard.flatMap(\.exercises))
                func ownSets(_ week: [GeneratedWorkout], _ muscle: MuscleBucket) -> Double {
                    SetLedger.planned(rows: week.filter(isGenerated).flatMap(\.exercises)).sets(muscle)
                }
                for muscle in MuscleBucket.allCases where experience != .beginner {
                    let ceiling = WeeklySetBands.band(muscle, .general, experience: experience, liftDays: days).upperBound
                    guard all.sets(muscle) > ceiling else { continue }
                    XCTAssertLessThanOrEqual(ownSets(hard, muscle), ownSets(usual, muscle), "\(cell) \(muscle)")
                }
            }
        }
        print("SLOT_SERVING build tone: \(added) sets over \(generated) days")
        XCTAssertGreaterThan(added, 20)
    }

    func test_lowReadiness_takesSets_andFullReadinessNone() {
        var cut = 0
        for (sport, days, experience) in Self.mixedWeeks {
            let m = memory(sport, experience: experience, days: days)
            var context = GeneratorContext.empty
            context.hasReadinessData = true
            context.readinessScore = 1
            let usual = week(m)
            XCTAssertEqual(sets(week(m, context: context)), sets(usual))
            context.readinessScore = 0
            for (before, after) in zip(usual, week(m, context: context)) where isGenerated(before) {
                XCTAssertEqual(ids(after), ids(before), before.title)
                XCTAssertEqual(after.exercises.map(\.sets),
                               before.exercises.map { max(2, Int((Double($0.sets) * 0.6).rounded())) }, before.title)
                cut += zip(before.exercises, after.exercises).filter { $0.sets > $1.sets }.count
            }
        }
        XCTAssertGreaterThan(cut, 20)
    }

    /// 60 and over: 30 s more rest, effort no higher than 8, still on time.
    func test_sixtyAndOver_restsLonger() throws {
        var rows = 0, written: [String] = []
        for focus in [TrainingGoal.sportPerformance, .strength, .size] {
            for (sport, days, experience) in Self.mixedWeeks {
                for minutes in [30, 45, 60] {
                    var m = memory(sport, focus: focus, experience: experience, days: days, minutes: minutes)
                    m.age = 59
                    let younger = week(m)
                    m.age = 60
                    for (before, after) in zip(younger, week(m)) where isGenerated(before) {
                        guard isGenerated(after) else {
                            written.append("\(focus) \(sport ?? "none") \(minutes)min \(before.title) \(after.fallbackChecks ?? [])")
                            continue
                        }
                        let id = try XCTUnwrap(after.provenance.components(separatedBy: " · template ").last)
                        let slots = try XCTUnwrap(CoachDatabase.shared.sessionTemplate(id: id)).slots
                        XCTAssertLessThanOrEqual(after.estimatedMinutes, minutes)
                        for row in after.exercises {
                            rows += 1
                            let slot = try XCTUnwrap(slots.first { row.id.hasPrefix("slot-\($0.position)-") })
                            XCTAssertEqual(row.restSeconds, slot.restSeconds + 30, row.name)
                            XCTAssertLessThanOrEqual(try XCTUnwrap(Double(row.rpe ?? "")), 8, row.name)
                        }
                    }
                }
            }
        }
        print("SLOT_SERVING 60+: \(rows) rows, \(written.count) days written")
        written.forEach { print("SLOT_SERVING 60+ written \($0)") }
        XCTAssertGreaterThan(rows, 500)
        XCTAssertTrue(written.isEmpty, "\(written.count) days, first: \(written.prefix(3))")
    }

    /// Backlog 4.20: a beginner's generated rows keep the limits their other
    /// sessions have. The week's balance can still add a set past the template's.
    func test_beginner_keepsTheirLimits() throws {
        var rows = 0, raised = 0, overThree = 0, written: [String] = []
        for focus in [TrainingGoal.sportPerformance, .strength, .size] {
            for (sport, days, _) in Self.mixedWeeks {
                for minutes in [30, 45, 60, 75] {
                    let m = memory(sport, focus: focus, experience: .beginner, days: days, minutes: minutes)
                    for workout in week(m) {
                        if let checks = workout.fallbackChecks {
                            written.append("\(focus) \(sport ?? "none") \(days)d \(minutes)min \(workout.title) \(checks)")
                        }
                        guard isGenerated(workout) else { continue }
                        XCTAssertLessThanOrEqual(workout.estimatedMinutes, minutes)
                        let id = try XCTUnwrap(workout.provenance.components(separatedBy: " · template ").last)
                        let stored = try XCTUnwrap(CoachDatabase.shared.sessionTemplate(id: id))
                        let slots = stored.adjusted(experience: .beginner, age: nil).slots
                        XCTAssertTrue(slots.allSatisfy { $0.sets <= 3 && $0.rpe <= 7 && $0.reps.lowerBound >= 6 }, id)
                        for row in workout.exercises {
                            rows += 1
                            let slot = try XCTUnwrap(slots.first { row.id.hasPrefix("slot-\($0.position)-") })
                            XCTAssertLessThanOrEqual(try XCTUnwrap(Double(row.rpe ?? "")), 7, row.name)
                            if row.sets > 3 { overThree += 1 }
                            // A timed movement shows its own time.
                            guard let band = row.repBand else { continue }
                            XCTAssertEqual(band, slot.reps, row.name)
                            XCTAssertGreaterThanOrEqual(band.lowerBound, 6, row.name)
                            if stored.slots[slot.position - 1].reps != band { raised += 1 }
                        }
                    }
                }
            }
        }
        print("SLOT_SERVING beginner: \(rows) rows, \(raised) with raised reps, \(overThree) over 3 sets, \(written.count) days written")
        written.forEach { print("SLOT_SERVING beginner written \($0)") }
        XCTAssertGreaterThan(rows, 500)
        XCTAssertGreaterThan(raised, 20, "no low-rep slot was served, so the rep floor was not checked")
        XCTAssertTrue(written.isEmpty, "\(written.count) days, first: \(written.prefix(3))")
    }

    /// Only a beginner's template changes: an advanced athlete's extra sets are
    /// the week's to give, and age 60 stacks on a beginner's limits.
    func test_adjustedTemplate_byExperienceAndAge() throws {
        let stored = try XCTUnwrap(CoachDatabase.shared.sessionTemplate(id: "full-body-a-strength"))
        XCTAssertEqual(stored.slots[0].reps, 3...5)
        XCTAssertEqual(stored.adjusted(experience: .intermediate, age: 59), stored)
        XCTAssertEqual(stored.adjusted(experience: .advanced, age: nil), stored)
        let lead = stored.adjusted(experience: .beginner, age: 60).slots[0]
        XCTAssertEqual(lead.reps, 6...8)
        XCTAssertEqual(lead.rpe, 7)
        XCTAssertEqual(lead.restSeconds, stored.slots[0].restSeconds + 30)
        for template in CoachDatabase.shared.sessionTemplates() {
            let beginner = template.adjusted(experience: .beginner, age: nil)
            for (slot, own) in zip(template.slots, beginner.slots) {
                XCTAssertEqual(own.sets, min(slot.sets, 3), template.id)
                XCTAssertEqual(own.rpe, min(slot.rpe, 7), template.id)
                XCTAssertEqual(own.restSeconds, slot.restSeconds, template.id)
                XCTAssertEqual(own.reps, slot.reps.lowerBound < 6 ? 6...8 : slot.reps, template.id)
            }
        }
    }

    func test_coachOverrides_reachTheRow_andAnEasyDayCapsThem() throws {
        var m = memory("climbing", days: 4)
        let index = try XCTUnwrap(week(m).firstIndex(where: isGenerated))
        let lead = lift(m, index).exercises[0]
        var strategy = GeneratorStrategy.auto
        strategy.rpeOverrides[lead.name.lowercased()] = "9"
        strategy.tempoOverrides[lead.name.lowercased()] = "3-1-1-0"
        strategy.targetWeightOverrides[lead.name.lowercased()] = 185
        let asked = lift(m, index, strategy: strategy)
        XCTAssertEqual(asked.exercises[0].exerciseId, lead.exerciseId)
        XCTAssertEqual(asked.exercises[0].rpe, "9")
        XCTAssertEqual(asked.exercises[0].tempo, "3-1-1-0")
        XCTAssertEqual(asked.exercises[0].notes, "target: 185 lb")
        XCTAssertEqual(Array(asked.exercises.dropFirst()), Array(lift(m, index).exercises.dropFirst()))
        let today = Date()
        m.soreness = [SorenessEntry(date: today, energy: "low", soreness: "none")]
        XCTAssertEqual(lift(m, index, date: today, strategy: strategy).exercises[0].rpe, "7")
    }

    // MARK: - A focus outside the week's rotation (item 4.13)

    /// A focus picked on Week is built from its template on any lift day, a
    /// sport day included, and stays inside the week's ceilings.
    func test_pickedFocus_isBuiltFromItsTemplate() throws {
        var served = 0, written: [String] = []
        for sport in ["climbing", "alpine-skiing", "mountaineering", "running"] {
            for goal in [TrainingGoal.sportPerformance, .endurance] {
                let m = memory(sport, focus: goal, days: 4)
                for focus in [WorkoutFocus.push, .pull, .legs, .upper, .lower] {
                    var strategy = GeneratorStrategy.auto
                    strategy.focus = focus
                    let complement = try XCTUnwrap(focus.pickedComplement)
                    for index in 0..<4 {
                        let workout = lift(m, index, strategy: strategy)
                        guard isGenerated(workout) else {
                            written.append("\(sport) \(goal) \(focus) \(index) \(workout.fallbackChecks ?? [])")
                            continue
                        }
                        served += 1
                        XCTAssertEqual(workout.provenance, "complement · template \(complement.templateId)")
                        XCTAssertEqual(workout.title, complement.title)
                        XCTAssertEqual(workout.focus, complement.workoutFocus)
                    }
                }
            }
        }
        print("SLOT_SERVING picked: \(served) generated, \(written.count) written")
        written.forEach { print("SLOT_SERVING picked written \($0)") }
        XCTAssertGreaterThan(served, 100)
        XCTAssertLessThanOrEqual(written.count * 20, served, "\(written)")
        // Full body has no focus of its own and keeps the day's session.
        var full = GeneratorStrategy.auto
        full.focus = .fullBodyA
        let m = memory("climbing", days: 4)
        XCTAssertEqual(week(m, strategy: full), week(m))
    }

    /// The focus chip reaches the day the way the planner rebuilds it.
    func test_pickedFocus_throughThePlanner() throws {
        let m = memory("climbing", days: 4)
        let plan = Planner.generate(memory: m, routines: CoachDatabase.shared.listRoutines(), today: Self.monday)
        let day = try XCTUnwrap(plan.days.first { $0.kind == .lift && !$0.isComplementSession })
        var strategy = GeneratorStrategy.auto
        strategy.focus = .push
        let rebuilt = try XCTUnwrap(Planner.rebuildLift(day, in: plan, minutes: nil, memory: m, tone: nil, deloadWeek: false,
                                                        recentlyPicked: [], context: .empty, base: strategy))
        XCTAssertEqual(rebuilt.provenance, "complement · template \(ComplementFocus.upperPush.templateId)")
    }

    /// A sport with only written days, sore where they train: the day trains
    /// what the sport leaves out, from a template.
    func test_blockedAuthoredOnlySport_isServedATemplate() {
        let today = Date()
        var generated = 0
        for sport in Sport.catalog.map(\.slug) where !SportSeasonGenerator.supports(sport)
            && AuthoredRoutineSelector.shouldServeAuthored(sportSlug: sport) {
            let family = SessionMix.family(forSport: sport)
            let areas: [MuscleBucket] = family == .upperDominant ? [.back, .biceps, .forearms] : [.quads, .hamstrings, .glutes]
            let m = sore(memory(sport, days: 3), areas, on: today)
            for index in 0..<3 {
                guard case .sport = SessionMix.role(liftIndex: index, totalLifts: 3, phase: .offSeason, family: family)
                else { continue }
                let workout = lift(m, index, date: today)
                // A routine that trains nothing sore is still served.
                guard !isWritten(workout) else { continue }
                XCTAssertTrue(isGenerated(workout), "\(sport): \(workout.provenance)")
                generated += 1
                let focus = SessionMix.complementRotation(family: family, count: 1)[0]
                XCTAssertEqual(workout.provenance, "complement · template \(focus.templateId)")
                XCTAssertFalse(workout.exercises.contains {
                    !WorkoutGenerator.primaryMuscleBuckets(exerciseId: $0.exerciseId).isDisjoint(with: areas.map(\.rawValue))
                }, workout.title)
            }
        }
        print("SLOT_SERVING blocked: \(generated) generated")
        XCTAssertGreaterThan(generated, 0)
    }

    // MARK: - Soreness

    /// Item 3.18: a refill is held to what the week's other days leave. On this
    /// day the swap put a beginner's triceps over their ceiling without it.
    func test_soreRefill_staysInsideTheWeek() {
        let today = Date()
        let beginner = sore(memory(focus: .size, experience: .beginner), [.shoulders], on: today)
        let cell = lift(beginner, 0, date: today)
        XCTAssertTrue(isGenerated(cell), "served written for \(cell.fallbackChecks ?? [])")
        var refilled = 0, over: [String] = []
        for focus in [TrainingGoal.size, .strength, .sportPerformance] {
            for experience in ExperienceLevel.allCases {
                let m = memory(focus: focus, experience: experience, days: 3)
                let rested = week(m)
                guard let objective = TemplateObjective(focus: focus) else { continue }
                for index in 0..<3 {
                    for bucket in MuscleBucket.allCases {
                        let served = lift(sore(m, [bucket], on: today), index, date: today)
                        guard isGenerated(served), Set(ids(served)) != Set(ids(rested[index])) else { continue }
                        refilled += 1
                        XCTAssertFalse(served.exercises.contains {
                            WorkoutGenerator.primaryMuscleBuckets(exerciseId: $0.exerciseId).contains(bucket.rawValue)
                        }, "\(served.title) trains sore \(bucket)")
                        var days = rested
                        days[index] = served
                        let ledger = SetLedger.planned(rows: days.flatMap(\.exercises))
                        for muscle in MuscleBucket.allCases {
                            let ceiling = WeeklySetBands.band(muscle, .init(objective), experience: experience).upperBound
                            if ledger.sets(muscle) > ceiling {
                                over.append("\(focus) \(experience) day \(index + 1) sore \(bucket): \(muscle) \(ledger.sets(muscle))/\(ceiling)")
                            }
                        }
                    }
                }
            }
        }
        print("SLOT_SERVING \(refilled) refilled days, \(over.count) over")
        over.forEach { print("SLOT_SERVING over \($0)") }
        XCTAssertGreaterThan(refilled, 30)
        XCTAssertFalse(over.contains { $0.contains("triceps") }, "\(over)")
        // The rest are held over by a required lead (3.18 lists them).
        XCTAssertLessThanOrEqual(over.count, 4, "\(over)")
    }

    // MARK: - The written fallback

    func test_soreDayNothingFits_isServedWritten() throws {
        let today = Date()
        var written = 0
        for m in [memory(focus: .size, days: 4), memory("climbing", days: 4)] {
            for index in 0..<4 {
                for bucket in MuscleBucket.allCases {
                    let served = lift(sore(m, [bucket], on: today), index, date: today)
                    guard let checks = served.fallbackChecks else { continue }
                    XCTAssertFalse(checks.isEmpty)
                    XCTAssertTrue(checks.allSatisfy { SessionValidator.Check(rawValue: $0) != nil }, "\(checks)")
                    guard isWritten(served) else { XCTFail("nothing served for \(bucket)"); continue }
                    written += 1
                    XCTAssertGreaterThanOrEqual(served.exercises.count, 3)
                    XCTAssertNotEqual(CoachDatabase.shared.routineGoal(id: served.authoredRoutineId ?? 0), "endurance")
                    XCTAssertFalse(served.exercises.contains {
                        WorkoutGenerator.primaryMuscleBuckets(exerciseId: $0.exerciseId).contains(bucket.rawValue)
                    }, "\(served.title) trains sore \(bucket)")
                }
            }
        }
        XCTAssertGreaterThan(written, 5)
    }

    /// Ten minutes fit no template, so every day fails the minutes check.
    func test_tooLittleTime_isServedWritten_withTheFailedCheck() {
        for m in [memory(minutes: 10), memory("climbing", days: 3, minutes: 10)] {
            let failed = week(m).filter { $0.fallbackChecks != nil }
            XCTAssertFalse(failed.isEmpty)
            for workout in failed {
                XCTAssertTrue(isWritten(workout))
                XCTAssertTrue(workout.fallbackChecks?.contains("minutes") ?? false, "\(workout.fallbackChecks ?? [])")
            }
        }
        let complement = week(memory("climbing", days: 3, minutes: 10)).first { $0.fallbackChecks != nil }
        XCTAssertTrue(DayPlan(date: Self.monday, kind: .lift, title: "", generatedWorkout: complement).isComplementSession)
    }

    func test_fallback_keepsToEquipmentAndInjuries() {
        var checked = 0
        for gear in [[Equipment.bodyweight], [.bands], [.dumbbells]] {
            var m = memory(gear: gear, minutes: 10)
            m.userInjuries = CoachDatabase.shared.listInjuries().prefix(3).map { UserInjury(slug: $0.slug) }
            let profile = DemographicProfile.from(m)
            for workout in week(m) where isWritten(workout) {
                checked += 1
                let required = CoachDatabase.shared.requiredEquipmentSlugs(forExerciseIds: Set(ids(workout)))
                XCTAssertTrue(required.values.allSatisfy { $0.isSubset(of: profile.allowedEquipmentSlugs) }, workout.title)
                XCTAssertTrue(profile.excludedExerciseIds.isDisjoint(with: ids(workout)), workout.title)
            }
        }
        XCTAssertGreaterThan(checked, 0)
    }

    func test_nothingFitsAtAll_saysSo() {
        let today = Date()
        let served = lift(sore(memory(), MuscleBucket.allCases, on: today), 0, date: today)
        XCTAssertTrue(served.exercises.isEmpty)
        XCTAssertEqual(served.title, "Rest")
        XCTAssertTrue(served.summary.hasPrefix("No session fits"), served.summary)
        XCTAssertEqual(served.fallbackChecks, ["requiredSlots"])
    }

    // MARK: - Whole weeks

    /// The wall carries a climber's pulling in season, so a week that presses
    /// more than it pulls in the gym is not a reason to drop the session.
    func test_climberInSeason_isNotFailedOnPressing() {
        for season in [SeasonPhase.inSeason, .maintenance] {
            for days in [3, 5] {
                let failed = week(memory("climbing", season: season, days: days, minutes: 45)).compactMap(\.fallbackChecks)
                XCTAssertTrue(failed.isEmpty, "\(season) \(days)d: \(failed)")
            }
        }
    }

    /// The weeks backlog 4.17 found served all written, and a climber's.
    func test_injuryThatEmptiesASlot_stillBuildsTheDay() {
        let skier = memory("alpine-skiing", season: .inSeason, days: 4, minutes: 75)
        let mountaineer = memory("mountaineering", season: .inSeason, days: 4, minutes: 75)
        let climber = memory("climbing", days: 4)
        // Upper pull keeps two movements, so the day changes to Pull + core.
        let puller = memory("alpine-skiing", season: .inSeason, focus: .size, gear: [.dumbbells, .bench],
                            experience: .beginner, days: 4, minutes: 30)
        let lifter = memory(focus: .strength)
        for (injury, m) in [("pec-strain", skier), ("pec-strain", mountaineer), ("pec-strain", climber),
                            ("biceps-tendinopathy", lifter), ("biceps-tendinopathy", puller)] {
            var hurt = m
            hurt.userInjuries = [UserInjury(slug: injury)]
            let excluded = DemographicProfile.from(hurt).excludedExerciseIds
            let served = week(hurt)
            let label = "\(m.primarySport?.slug ?? "no sport") \(injury)"
            XCTAssertTrue(served.contains(where: isGenerated), label)
            for workout in served {
                XCTAssertNil(workout.fallbackChecks, "\(label): \(workout.title)")
                XCTAssertGreaterThanOrEqual(workout.exercises.count, 3, label)
                XCTAssertTrue(excluded.isDisjoint(with: ids(workout)), label)
            }
        }
    }

    /// Item 4.24: an AC sprain or a dislocation leaves one press, which fills
    /// one of a day's press slots and cannot carry the week's push floor.
    func test_injuryThatLeavesOnePress_stillBuildsTheDay() {
        let home: [Equipment] = [.dumbbells, .bench]
        let weeks = [
            memory("mountaineering", season: .inSeason, days: 4, minutes: 45),
            memory("mountaineering", season: .preSeason, gear: home, experience: .beginner, days: 3, minutes: 30),
            memory("alpine-skiing", season: .maintenance, focus: .size, days: 2),
            memory(focus: .strength, gear: home, experience: .beginner, days: 3, minutes: 75),
            memory(gear: home, experience: .beginner, days: 3, minutes: 30),
        ]
        for injury in ["ac-joint-sprain", "shoulder-dislocation"] {
            for m in weeks {
                var hurt = m
                hurt.userInjuries = [UserInjury(slug: injury)]
                let excluded = DemographicProfile.from(hurt).excludedExerciseIds
                let presses = Set([SlotKind.horizontalPush, .inclinePush, .verticalPush]
                    .flatMap { CoachDatabase.shared.slotMovements($0) }.map(\.exerciseId))
                XCTAssertEqual(presses.subtracting(excluded).count, 1, injury)
                let served = week(hurt)
                let label = "\(m.primarySport?.slug ?? "no sport") \(m.sessionMinutes)min \(injury)"
                XCTAssertTrue(served.contains(where: isGenerated), label)
                for workout in served {
                    XCTAssertNil(workout.fallbackChecks, "\(label): \(workout.title)")
                    XCTAssertTrue(excluded.isDisjoint(with: ids(workout)), label)
                }
            }
        }
    }

    /// Item 4.22: no biceps movement works without equipment, so a pull day that
    /// requires one changes to Pull + core.
    func test_bodyweightSkier_pullDayChangesToPullAndCore() {
        var changed = 0
        for season in SeasonPhase.allCases {
            for days in 2...6 {
                let m = memory("alpine-skiing", season: season, gear: [.bodyweight], days: days)
                let allowed = DemographicProfile.from(m).allowedEquipmentSlugs
                for workout in week(m) {
                    let label = "\(season) \(days)d \(workout.title)"
                    XCTAssertNil(workout.fallbackChecks, label)
                    guard workout.provenance.hasSuffix(ComplementFocus.pullCore.templateId) else { continue }
                    changed += 1
                    XCTAssertGreaterThanOrEqual(workout.exercises.count, 3, label)
                    let required = CoachDatabase.shared.requiredEquipmentSlugs(forExerciseIds: Set(ids(workout)))
                    XCTAssertTrue(required.values.allSatisfy { $0.isSubset(of: allowed) }, label)
                }
            }
        }
        XCTAssertGreaterThan(changed, 0)
    }

    /// Item 4.11: a pack sport has one complement day that presses, with one
    /// press slot. Where the written sport days press too little for the floor,
    /// that day changes to one with two.
    func test_mountaineeringWeek_reachesThePushFloor() {
        var weeks = 0, changed = 0, bad: [String] = []
        for season in SeasonPhase.allCases {
            for experience in ExperienceLevel.allCases {
                for (kit, gear) in [("gym", [Equipment.fullGym]), ("home", [.dumbbells, .pullUpBar, .bands])] {
                    for days in 2...6 {
                        for minutes in [30, 45, 60, 75] {
                            let served = week(memory("mountaineering", season: season, gear: gear, experience: experience,
                                                     days: days, minutes: minutes))
                            guard served.contains(where: isGenerated) || served.contains(where: { $0.fallbackChecks != nil })
                            else { continue }
                            weeks += 1
                            if served.contains(where: { $0.title.hasPrefix("Upper body") }) { changed += 1 }
                            for (index, workout) in served.enumerated() {
                                guard let checks = workout.fallbackChecks else { continue }
                                bad.append("\(season) \(experience) \(kit) \(days)d \(minutes)min \(index): \(checks)")
                            }
                        }
                    }
                }
            }
        }
        print("SLOT_SERVING mountaineering \(weeks) weeks, \(changed) with a changed day, \(bad.count) days written")
        bad.forEach { print("SLOT_SERVING mountaineering written \($0)") }
        XCTAssertGreaterThan(weeks, 400)
        XCTAssertFalse(bad.contains { $0.contains("pushPull") }, "\(bad.count) days, first: \(bad.prefix(5))")
    }

    /// A day changed for the floor stays changed in the deload that repeats it,
    /// and the planner shows it under the name it was built as.
    func test_mountaineeringChangedDay_repeatsInTheDeload_andKeepsItsName() {
        var changed = 0
        for season in [SeasonPhase.preSeason, .inSeason] {
            for experience in ExperienceLevel.allCases {
                for days in 3...5 {
                    for minutes in [30, 60] {
                        let m = memory("mountaineering", season: season, experience: experience, days: days, minutes: minutes)
                        let (last, deload) = deloadWeek(after: m)
                        let cell = "\(season) \(experience) \(days)d \(minutes)min"
                        XCTAssertEqual(deload.map(\.fallbackChecks), last.map { _ in nil }, cell)
                        for (before, workout) in zip(last, deload) where before.title.hasPrefix("Upper body") {
                            changed += 1
                            XCTAssertEqual(workout.title, before.title, cell)
                            XCTAssertEqual(ids(workout), ids(before), cell)
                        }
                    }
                }
            }
        }
        print("SLOT_SERVING mountaineering \(changed) changed days repeat in the deload")
        XCTAssertGreaterThan(changed, 10)

        let plan = Planner.generate(memory: memory("mountaineering", season: .preSeason),
                                    routines: CoachDatabase.shared.listRoutines(), today: Self.monday)
        let complement = plan.days.filter(\.isComplementSession)
        XCTAssertEqual(complement.map(\.title), ["Upper body"])
        XCTAssertEqual(complement.map { $0.generatedWorkout?.title }, ["Upper body"])
    }

    /// The path the app takes: the week the planner builds serves templates, and
    /// a day rebuilt for a check-in that changes nothing is the same day.
    func test_plannerBuildAndRebuildAgree() {
        var checked = 0
        for m in [memory("climbing", days: 4), memory("mountaineering", days: 4)] {
            let plan = Planner.generate(memory: m, routines: CoachDatabase.shared.listRoutines(), today: Self.monday)
            for day in plan.days where day.isComplementSession {
                checked += 1
                XCTAssertTrue(day.generatedWorkout.map(isGenerated) ?? false, day.title)
                let rebuilt = Planner.rebuildLift(day, in: plan, minutes: nil, memory: m, tone: nil, deloadWeek: false,
                                                  recentlyPicked: [], context: .empty)
                XCTAssertEqual(rebuilt, day.generatedWorkout, day.title)
            }
        }
        XCTAssertGreaterThan(checked, 1)
    }

    /// Weeks across sports, seasons, levels and kits. Prints how often a day
    /// falls back, which 4.3 sweeps in full.
    func test_weeksAcrossTheGrid_areBuiltOrWritten() {
        var generated = 0, fallback: [String: Int] = [:], reasons: [String: Int] = [:], empty: [String] = []
        let sports: [String?] = [nil, "climbing", "alpine-skiing", "mountaineering", "running"]
        for sport in sports {
            for season in SeasonPhase.allCases {
                for experience in ExperienceLevel.allCases {
                    for (kit, gear) in [("gym", [Equipment.fullGym]), ("home", [.dumbbells, .pullUpBar, .bands]), ("bw", [.bodyweight])] {
                        for days in [3, 5] {
                            let m = memory(sport, season: season, gear: gear, experience: experience, days: days, minutes: 45)
                            for (index, workout) in week(m).enumerated() {
                                let cell = "\(sport ?? "none") \(season) \(experience) \(kit) \(days)d \(index)"
                                if let checks = workout.fallbackChecks {
                                    fallback["\(sport ?? "none") \(kit)", default: 0] += 1
                                    checks.forEach { reasons["\(sport ?? "none") \(season) \(kit) \(days)d \($0)", default: 0] += 1 }
                                    if workout.exercises.isEmpty { empty.append(cell) }
                                } else if isGenerated(workout) { generated += 1 }
                            }
                        }
                    }
                }
            }
        }
        print("SLOT_SERVING \(generated) generated, fallback \(fallback.sorted { $0.key < $1.key })")
        reasons.sorted { $0.key < $1.key }.forEach { print("SLOT_SERVING reason \($0.key): \($0.value)") }
        XCTAssertGreaterThan(generated, 500)
        XCTAssertTrue(empty.isEmpty, "\(empty.count) empty: \(empty.prefix(5))")
    }
}
