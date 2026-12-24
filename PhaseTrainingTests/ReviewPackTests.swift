import XCTest
@testable import PhaseTraining

/// The sessions behind the owner's blind review (backlog 5.1): every written
/// general-fitness strength or size session, each next to a generated one for
/// the same athlete. `scripts/eval/review_pack.py` shuffles them into the pack.
///
/// `TEST_RUNNER_REVIEW_PACK_OUT=/tmp/sessions.json` writes them out. The file
/// says which are which, so the reviewer must not open it.
///
/// A generated session is chosen by body region and length alone, never by how
/// it reads, so the pack cannot flatter the generator.
final class ReviewPackTests: XCTestCase {

    private struct Row: Encodable {
        let name: String, sets: Int, reps: String, rest: Int
    }

    private struct Session: Encodable {
        let pair: Int, source: String, origin: String
        let goal: String, level: String, equipment: String, minutes: Int
        let exercises: [Row]
    }

    private struct Candidate {
        let workout: GeneratedWorkout, template: String, days: Int, index: Int
    }

    private enum Region { case upper, lower, full }

    /// Smallest first: a session belongs to the first kit that holds all of it.
    private static let kits: [(name: String, gear: [Equipment])] = [
        ("Bodyweight", [.bodyweight]),
        ("Bodyweight and bands", [.bands]),
        ("Dumbbells and a bench", [.dumbbells, .bench]),
        ("Barbell, dumbbells, bench and pull-up bar", [.barbell, .dumbbells, .bench, .pullUpBar]),
        ("Full gym", [.fullGym]),
    ]

    override func setUp() {
        super.setUp()
        SlotServing.override = true
    }

    override func tearDown() {
        SlotServing.override = nil
        super.tearDown()
    }

    func test_everyWrittenSessionHasAGeneratedMatch() throws {
        let db = CoachDatabase.shared
        let written = db.authoredRoutineIds(sportSlug: AuthoredRoutineSelector.genericBaseSlug,
                                            phaseLabels: AuthoredRoutineSelector.allPhaseLabels)
            .filter { ["strength", "direct_strength", "hypertrophy"].contains(db.routineGoal(id: $0) ?? "") }
            .sorted()
        XCTAssertEqual(written.count, 10, "the pack holds ten written sessions")

        var sessions: [Session] = []
        var templatesUsed: [String: Int] = [:]
        var served: Set<[Int]> = []
        for (number, id) in written.enumerated() {
            let focus: TrainingGoal = db.routineGoal(id: id) == "hypertrophy" ? .size : .strength
            let level = try XCTUnwrap(db.routineDifficulty(forIds: [id])[id].flatMap(ExperienceLevel.init(rawValue:)))
            let asWritten = db.exercises(forRoutineId: id).map(\.exerciseId)
            let fit = Self.kits.lazy.compactMap { kit -> (kit: String, memory: TrainingMemory, workout: GeneratedWorkout)? in
                let memory = self.memory(focus, level, kit.gear)
                guard let workout = AuthoredRoutine.workout(
                    forRoutineId: id, memory: memory, context: .empty, focus: .fullBodyA,
                    profile: .from(memory), planWeek: 1),
                    workout.exercises.map(\.exerciseId) == asWritten else { return nil }
                return (kit.name, memory, workout)
            }.first
            var (kit, memory, routine) = try XCTUnwrap(fit, "no kit holds routine \(id) as written")
            let length = minutes(routine)
            memory.sessionMinutes = length

            let options = candidates(memory).filter {
                region($0.workout) == region(routine) && !served.contains($0.workout.exercises.map(\.exerciseId))
            }
            func rank(_ c: Candidate) -> [Int] {
                [templatesUsed[c.template] ?? 0, abs(minutes(c.workout) - length), c.days, c.index]
            }
            let match = try XCTUnwrap(options.min { rank($0).lexicographicallyPrecedes(rank($1)) },
                                      "no generated match for routine \(id)")
            templatesUsed[match.template, default: 0] += 1
            served.insert(match.workout.exercises.map(\.exerciseId))
            // The weekly ceilings keep a generated lower day near 45 minutes,
            // so the long written one has no closer match.
            XCTAssertLessThanOrEqual(abs(minutes(match.workout) - length), 20, "\(routine.title) and \(match.template)")

            for (source, origin, workout) in [("written", routine.title, routine),
                                              ("generated", "\(match.template), day \(match.index + 1) of \(match.days)", match.workout)] {
                sessions.append(Session(
                    pair: number + 1, source: source, origin: origin, goal: focus == .size ? "Size" : "Strength",
                    level: level.label, equipment: kit, minutes: minutes(workout),
                    exercises: workout.exercises.map { Row(name: $0.name, sets: $0.sets, reps: $0.reps, rest: $0.restSeconds) }))
            }
            print("REVIEW_PACK \(id) \(kit), \(length) min: \(match.template) \(minutes(match.workout)) min")
        }
        XCTAssertEqual(sessions.count, 20)

        guard let path = ProcessInfo.processInfo.environment["REVIEW_PACK_OUT"] else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(sessions).write(to: URL(fileURLWithPath: path))
    }

    /// An athlete with no sport, in the first week of a block.
    private func memory(_ focus: TrainingGoal, _ level: ExperienceLevel, _ gear: [Equipment]) -> TrainingMemory {
        var m = TrainingMemory()
        m.focusByPhase[m.seasonForPlanner] = focus
        m.experience = level
        m.equipment = gear
        return m
    }

    /// Every day of every week length, where the generator served its own.
    private func candidates(_ memory: TrainingMemory) -> [Candidate] {
        var context = GeneratorContext.empty
        context.arcPosition = .build(week: 1, deloadNext: false)
        return (1...6).flatMap { days in
            (0..<days).compactMap { index in
                var memory = memory
                memory.liftDaysPerWeek = days
                let workout = WorkoutGenerator.generateLift(
                    liftIndex: index, totalLifts: days, memory: memory, profile: .from(memory),
                    hashSeed: "review", recentlyPicked: [], context: context)
                let parts = workout.provenance.components(separatedBy: " · template ")
                return parts.count == 2 ? Candidate(workout: workout, template: parts[1], days: days, index: index) : nil
            }
        }
    }

    private func region(_ workout: GeneratedWorkout) -> Region {
        let sets = SetLedger.planned(rows: workout.exercises).muscleSets
        let legs = [.quads, .hamstrings, .glutes, .calves].reduce(0) { $0 + (sets[$1] ?? 0) }
        let share = legs / max(1, sets.values.reduce(0, +))
        return share < 0.2 ? .upper : share > 0.7 ? .lower : .full
    }

    /// One clock for both sources (`SessionTemplate.Slot.estimatedSeconds`):
    /// the app's own estimates count a written set and a generated set
    /// differently.
    private func minutes(_ workout: GeneratedWorkout) -> Int {
        let seconds = workout.exercises.reduce(0) { total, row in
            let top = row.reps.prefix { $0.isNumber || $0 == "-" }.split(separator: "-").last.flatMap { Int($0) } ?? 10
            let isTimedOrDistance = row.reps.range(of: #"^\d+(-\d+)?\s*(s|m|ft)"#, options: .regularExpression) != nil
            return total + row.sets * ((isTimedOrDistance ? top : 3 * top) + 15 + row.restSeconds)
        }
        return Int((Double(seconds) / 60).rounded())
    }
}
