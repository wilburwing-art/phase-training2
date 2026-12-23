import XCTest
@testable import PhaseTraining

/// The slot generator over whole training blocks: three build weeks and the
/// deload, each week rotated off the ones before. Every session is checked
/// again from the finished workout, so a session `SlotServing` should have
/// refused fails here (PLAN-workout-generator.md, Proof).
final class SlotSweepTests: XCTestCase {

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

    // MARK: - The grid

    private static let goals: [TrainingGoal] = [.sportPerformance, .strength, .size]
    private static let kits: [(name: String, gear: [Equipment], counts: Bool)] = [
        ("bodyweight", [.bodyweight], false),
        ("bands", [.bands], false),
        ("dumbbells", [.dumbbells, .bench], true),
        ("barbell", [.barbell, .dumbbells, .bench, .pullUpBar], true),
        ("gym", [.fullGym], true),
    ]
    private static let lengths = [30, 45, 60, 75]

    private struct Cell {
        /// Nil, or one sport for each `SessionMix.Family`.
        var sport: String?
        var season = SeasonPhase.offSeason
        var focus = TrainingGoal.sportPerformance
        var days = 3
        var minutes = 60
        var kit = 0
        var experience = ExperienceLevel.intermediate
        var injury: String?

        var who: String { sport ?? "no sport" }
        var label: String {
            "\(who) \(season) \(focus) \(days)d \(minutes)min \(SlotSweepTests.kits[kit].name) \(experience) \(injury ?? "uninjured")"
        }

        func memory(week: Int) -> TrainingMemory {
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
            m.equipment = SlotSweepTests.kits[kit].gear
            m.liftDaysPerWeek = days
            m.sessionMinutes = minutes
            m.userInjuries = injury.map { [UserInjury(slug: $0)] } ?? []
            m.phaseStartedAt = SlotSweepTests.monday
            m.planClock = Calendar.current.date(byAdding: .day, value: 7 * (week - 1), to: SlotSweepTests.monday)
            return m
        }
    }

    // MARK: - The tally

    private struct Share {
        var generated = 0, written = 0
        var percent: Double { generated + written == 0 ? 0 : 100 * Double(written) / Double(generated + written) }
    }

    private struct Tally {
        var cells = 0, unserved = 0
        var shares: [String: Share] = [:]
        var reasons: [String: Int] = [:]
        /// Check name to the sessions that failed it.
        var failures: [String: [String]] = [:]
        /// Cells with a full kit and more than 5% of their days written.
        var over: [(cell: Cell, share: Share)] = []
        /// The same, where the injury empties a slot (`emptiesASlot`).
        var unfillable: [String: Int] = [:]

        var generated: Int { shares.values.reduce(0) { $0 + $1.generated } }
    }

    private func ids(_ w: GeneratedWorkout) -> Set<Int> { Set(w.exercises.map(\.exerciseId)) }

    /// A deload day has last week's movements in last week's order. It can lose
    /// one to a ceiling and never gains one (backlog 4.12).
    private func repeats(_ deload: GeneratedWorkout, _ last: GeneratedWorkout) -> Bool {
        let now = deload.exercises.map(\.exerciseId)
        return last.exercises.map(\.exerciseId).filter(now.contains) == now
    }

    private func isGenerated(_ w: GeneratedWorkout) -> Bool { w.provenance.contains(" · template ") }

    private func sweep(_ cell: Cell, into tally: inout Tally) {
        var share = Share()
        var recent: Set<Int> = [], last: [GeneratedWorkout] = []
        for week in 1...4 {
            let memory = cell.memory(week: week)
            let profile = DemographicProfile.from(memory)
            var context = GeneratorContext.empty
            context.arcPosition = week == 4 ? .deload : .build(week: week, deloadNext: week == 3)
            context.weekBeforeLiftIds = Dictionary(uniqueKeysWithValues: last.enumerated().map { ($0.offset, $0.element.exercises.map(\.exerciseId)) })
            let served = (0..<cell.days).map {
                WorkoutGenerator.generateLift(
                    liftIndex: $0, totalLifts: cell.days, memory: memory, profile: profile, hashSeed: "sweep",
                    recentlyPicked: recent, context: context)
            }
            for (index, workout) in served.enumerated() {
                let label = "\(cell.label) week \(week) day \(index + 1)"
                if isGenerated(workout) {
                    share.generated += 1
                    if week == 4, workout.provenance == last[index].provenance, !repeats(workout, last[index]) {
                        tally.failures["deload repeats", default: []].append(
                            "\(label): \(last[index].exercises.map(\.name)) then \(workout.exercises.map(\.name))")
                    }
                    for (check, detail) in problems(index, in: served, memory, profile, context) {
                        tally.failures[check, default: []].append("\(label): \(detail)")
                    }
                } else if let checks = workout.fallbackChecks {
                    share.written += 1
                    checks.forEach { tally.reasons["\(cell.who) \(Self.kits[cell.kit].name) \($0)", default: 0] += 1 }
                    for (check, detail) in problems(standIn: workout, profile) {
                        tally.failures[check, default: []].append("\(label): \(detail)")
                    }
                }
            }
            recent.formUnion(served.flatMap(ids))
            last = served
        }
        // A sport week can hold no complement day.
        guard share.generated + share.written > 0 else { tally.unserved += 1; return }
        tally.cells += 1
        let key = "\(cell.who) \(Self.kits[cell.kit].name)"
        tally.shares[key, default: Share()].generated += share.generated
        tally.shares[key, default: Share()].written += share.written
        guard Self.kits[cell.kit].counts, share.percent > 5 else { return }
        if let injury = cell.injury, Self.emptiesASlot(injury) {
            tally.unfillable[injury, default: 0] += 1
        } else {
            tally.over.append((cell, share))
        }
    }

    /// The injury leaves some template short: its required slots cannot each
    /// take a movement of their own, whatever the equipment and level. Only a
    /// written day can be served there.
    private static func emptiesASlot(_ injury: String) -> Bool {
        if let known = emptied[injury] { return known }
        var memory = TrainingMemory()
        memory.userInjuries = [UserInjury(slug: injury)]
        let excluded = DemographicProfile.from(memory).excludedExerciseIds
        let db = CoachDatabase.shared
        func fills(_ slots: ArraySlice<Set<Int>>, _ used: Set<Int> = []) -> Bool {
            guard let next = slots.first else { return true }
            // No slot can need more spare movements than there are slots.
            return next.subtracting(used).sorted().prefix(slots.count + used.count)
                .contains { fills(slots.dropFirst(), used.union([$0])) }
        }
        let empties = db.sessionTemplates().contains { template in
            !fills(template.requiredSlots.map { slot in
                Set(SlotFiller.kindsToTry(slot).flatMap(db.slotMovements).map(\.exerciseId)).subtracting(excluded)
            }.sorted { $0.count < $1.count }[...])
        }
        emptied[injury] = empties
        return empties
    }
    private static var emptied: [String: Bool] = [:]

    /// The hard checks a served session fails, read off what the user is shown.
    private func problems(_ index: Int, in week: [GeneratedWorkout], _ memory: TrainingMemory,
                          _ profile: DemographicProfile, _ context: GeneratorContext) -> [(String, String)] {
        let workout = week[index]
        guard let template = template(of: workout) else { return [("template", workout.provenance)] }
        let rows = workout.exercises.compactMap { row($0, template) }
        guard rows.count == workout.exercises.count, !rows.isEmpty else { return [("rows", "\(workout.exercises.map(\.id))")] }
        var athlete = AthleteState.from(memory)
        athlete.arc = context.arcPosition
        let isDeload = context.arcPosition == .deload
        let hasSport = memory.primarySport != nil
        let family = SessionMix.family(forSport: memory.primarySport?.slug)
        // The wall carries a climber's pulling in season. A deload's cut sets
        // say nothing about the balance, which is judged before the cut.
        let wall = family == .upperDominant && [.inSeason, .maintenance].contains(memory.seasonForPlanner)
        let press: SlotWeek.PressRule = !hasSport || wall || isDeload ? .none
            : .init(family: family, liftDays: week.count, equipment: profile.allowedEquipmentSlugs)
        let others = week.enumerated().filter { $0.offset != index }.map { _, other -> SessionValidator.Week.Day in
            guard isGenerated(other), let template = self.template(of: other) else { return .written(other.exercises) }
            return .generated(other.exercises.compactMap { row($0, template) })
        }
        let emphasis: WeeklySetBands.Emphasis = hasSport ? .general
            : TemplateObjective(focus: memory.currentFocus).map(WeeklySetBands.Emphasis.init) ?? .general
        return SessionValidator.failures(
            .init(template: template, rows: rows, minutes: memory.sessionMinutes), for: athlete,
            in: .init(otherDays: others, emphasis: emphasis, press: press)).map { ($0.check.rawValue, $0.detail) }
    }

    /// A written stand-in has to fit the athlete as well.
    private func problems(standIn workout: GeneratedWorkout, _ profile: DemographicProfile) -> [(String, String)] {
        guard !workout.exercises.isEmpty else { return [("nothing served", "\(workout.fallbackChecks ?? [])")] }
        var out: [(String, String)] = []
        let hurt = ids(workout).intersection(profile.excludedExerciseIds)
        if !hurt.isEmpty { out.append(("stand-in injury", "\(workout.title) \(hurt.sorted())")) }
        let required = CoachDatabase.shared.requiredEquipmentSlugs(forExerciseIds: ids(workout))
        if !profile.allowedEquipmentSlugs.isEmpty,
           !required.values.allSatisfy({ $0.isSubset(of: profile.allowedEquipmentSlugs) }) {
            out.append(("stand-in equipment", workout.title))
        }
        return out
    }

    private func template(of workout: GeneratedWorkout) -> SessionTemplate? {
        workout.provenance.components(separatedBy: " · template ").last.flatMap(CoachDatabase.shared.sessionTemplate(id:))
    }

    /// Row ids read "slot-<position>-<exercise>".
    private func row(_ shown: GeneratedExercise, _ template: SessionTemplate) -> SessionValidator.Row? {
        let parts = shown.id.split(separator: "-")
        guard parts.count == 3, let position = Int(parts[1]),
              let slot = template.slots.first(where: { $0.position == position }) else { return nil }
        // A timed movement shows its own time and takes no rep band.
        return .init(position: position, exerciseId: shown.exerciseId, sets: shown.sets, reps: shown.repBand ?? slot.reps,
                     restSeconds: shown.restSeconds, rpe: Double(shown.rpe ?? "") ?? 8)
    }

    // MARK: - The verdict

    private func report(_ tally: Tally, _ name: String, of asked: Int, _ start: Date) {
        print("SLOT_SWEEP \(name): \(tally.cells) cells, \(tally.unserved) with no day to generate, "
              + "\(tally.generated) sessions generated, \(Int(Date().timeIntervalSince(start))) s")
        for (key, share) in tally.shares.sorted(by: { $0.key < $1.key }) {
            print("SLOT_SWEEP \(name) share \(key): \(share.written) of \(share.generated + share.written) written, "
                  + String(format: "%.1f%%", share.percent))
        }
        tally.reasons.sorted { $0.key < $1.key }.forEach { print("SLOT_SWEEP \(name) reason \($0.key): \($0.value)") }
        for (check, found) in tally.failures.sorted(by: { $0.key < $1.key }) {
            print("SLOT_SWEEP \(name) FAILED \(check): \(found.count)")
            found.prefix(10).forEach { print("SLOT_SWEEP \(name)   \($0)") }
        }
        print("SLOT_SWEEP \(name) over 5%: \(tally.over.count) cells")
        tally.over.forEach { print("SLOT_SWEEP \(name) over \($0.cell.label): \($0.share.written) of \($0.share.generated + $0.share.written)") }
        tally.unfillable.sorted { $0.key < $1.key }.forEach {
            print("SLOT_SWEEP \(name) too few movements left, \($0.key): \($0.value) cells")
        }

        XCTAssertGreaterThan(tally.cells, 0, "the grid was not covered")
        XCTAssertEqual(tally.cells + tally.unserved, asked)
        XCTAssertGreaterThan(tally.generated, 0)
        for (check, found) in tally.failures { XCTFail("\(found.count) sessions fail \(check), first: \(found[0])") }
        XCTAssertTrue(tally.over.isEmpty, "\(tally.over.count) cells over 5%, first: \(tally.over.first?.cell.label ?? "")")
    }

    /// 1 runs every cell. `TEST_RUNNER_SLOT_SWEEP_STRIDE=37` runs every 37th; a
    /// prime takes every value of every axis in turn.
    private static let stride = ProcessInfo.processInfo.environment["SLOT_SWEEP_STRIDE"].flatMap(Int.init) ?? 1

    private func run(_ cells: [Cell], _ name: String) {
        let start = Date()
        var tally = Tally()
        let chosen = Swift.stride(from: 0, to: cells.count, by: Self.stride).map { cells[$0] }
        for cell in chosen { autoreleasepool { sweep(cell, into: &tally) } }
        report(tally, name, of: chosen.count, start)
    }

    /// Every day count, length, kit and level together, with nothing hurt.
    /// Sport weeks take the seasons and goals in turn.
    private func uninjured(_ sport: String?) -> [Cell] {
        var out: [Cell] = []
        for goal in sport == nil ? Self.goals : [.sportPerformance] {
            for days in 1...6 {
                for minutes in Self.lengths {
                    for kit in Self.kits.indices {
                        for experience in ExperienceLevel.allCases {
                            let turn = out.count
                            out.append(Cell(sport: sport, season: sport == nil ? .offSeason : SeasonPhase.allCases[(turn + turn / 15) % 5],
                                            focus: sport == nil ? goal : Self.goals[turn / 5 % 3], days: days,
                                            minutes: minutes, kit: kit, experience: experience))
                        }
                    }
                }
            }
        }
        return out
    }

    /// Every injury with every kit and level. Days, length, goal and season
    /// take turns.
    private func injured(_ sport: String?) -> [Cell] {
        var out: [Cell] = []
        for (number, injury) in CoachDatabase.shared.listInjuries().enumerated() {
            for kit in Self.kits.indices {
                for (step, experience) in ExperienceLevel.allCases.enumerated() {
                    out.append(Cell(sport: sport, season: sport == nil ? .offSeason : SeasonPhase.allCases[(number + kit + step) % 5],
                                    focus: Self.goals[(number + step) % 3], days: 2 + (number + kit + 2 * step) % 5,
                                    minutes: Self.lengths[(number + kit + step) % 4], kit: kit,
                                    experience: experience, injury: injury.slug))
                }
            }
        }
        return out
    }

    /// The injuries the 5% limit does not hold: a pec strain rules out every
    /// horizontal press, and biceps tendinopathy leaves one pull for days with
    /// two. One more here means the catalog lost movements for a slot.
    func test_injuriesThatEmptyASlot() {
        XCTAssertEqual(CoachDatabase.shared.listInjuries().map(\.slug).filter(Self.emptiesASlot).sorted(),
                       ["biceps-tendinopathy", "pec-strain"])
    }

    func test_noSport() { run(uninjured(nil), "no sport") }
    func test_skiing() { run(uninjured("alpine-skiing"), "skiing") }
    func test_climbing() { run(uninjured("climbing"), "climbing") }
    func test_mountaineering() { run(uninjured("mountaineering"), "mountaineering") }
    func test_noSport_injured() { run(injured(nil), "no sport injured") }
    func test_skiing_injured() { run(injured("alpine-skiing"), "skiing injured") }
    func test_climbing_injured() { run(injured("climbing"), "climbing injured") }
    func test_mountaineering_injured() { run(injured("mountaineering"), "mountaineering injured") }
}
