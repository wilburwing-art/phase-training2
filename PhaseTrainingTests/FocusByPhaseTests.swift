import XCTest
@testable import PhaseTraining

/// Program quality 2.1: one training focus per season phase replaces the
/// single stored goal.
final class FocusByPhaseTests: XCTestCase {

    private let ski = Sport.resolve(slug: "alpine-skiing")

    /// A memory whose planner phase is `phase`, set by hand (no months).
    private func memory(in phase: SeasonPhase) -> TrainingMemory {
        var m = TrainingMemory()
        m.sports = [ski]
        m.primarySport = ski
        m.seasonsBySport = [ski: phase]
        m.defaultSeason = phase
        return m
    }

    /// Encode `m`, then rewrite the payload the way a pre-2.1 build wrote it:
    /// a `trainingGoal` key and no `focusByPhase` key.
    private func legacyPayload(_ m: TrainingMemory, goal: String) throws -> Data {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as! [String: Any]
        json.removeValue(forKey: "focusByPhase")
        json["trainingGoal"] = goal
        return try JSONSerialization.data(withJSONObject: json)
    }

    func test_oldPayloadWithSize_migratesToSizeInEveryPhase() throws {
        var m = memory(in: .inSeason)
        m.statedFields = []
        let old = try JSONDecoder().decode(TrainingMemory.self, from: legacyPayload(m, goal: "size"))
        for phase in SeasonPhase.allCases {
            XCTAssertEqual(old.focus(for: phase), .size, "\(phase)")
        }
        XCTAssertTrue(old.isStated(.goal))

        let reencoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        XCTAssertNil(reencoded["trainingGoal"], "the legacy key is no longer written")
        let again = try JSONDecoder().decode(TrainingMemory.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(again.focusByPhase, old.focusByPhase)
    }

    func test_oldPayloadWithSportPerformance_leavesTheMapEmpty() throws {
        let old = try JSONDecoder().decode(TrainingMemory.self,
                                           from: legacyPayload(memory(in: .offSeason), goal: "sport_performance"))
        XCTAssertTrue(old.focusByPhase.isEmpty)
        XCTAssertEqual(old.currentFocus, .sportPerformance)
    }

    /// A migrated single goal hashes as the current phase's focus alone, so
    /// the week built before 2.1 with that goal keeps its hash.
    func test_migratedGoal_hashesAsTheCurrentFocusAlone() throws {
        let m = memory(in: .preSeason)
        let old = try JSONDecoder().decode(TrainingMemory.self, from: legacyPayload(m, goal: "strength"))
        var onlyCurrent = m
        onlyCurrent.setFocus(.strength, for: .preSeason)
        XCTAssertEqual(old.planInputsHash, onlyCurrent.planInputsHash)
    }

    func test_changingOffSeasonFocus_leavesInSeasonUntouched() {
        var m = memory(in: .inSeason)
        m.setFocus(.strength, for: .inSeason)
        let hashBefore = m.planInputsHash

        m.setFocus(.size, for: .offSeason)

        XCTAssertEqual(m.focus(for: .inSeason), .strength)
        XCTAssertEqual(m.focus(for: .offSeason), .size)
        XCTAssertEqual(m.currentFocus, .strength)
        XCTAssertEqual(m.planInputsHash, hashBefore,
                       "another phase's focus does not rebuild this week")
    }

    func test_planHashChangesWithTheCurrentFocus() {
        var m = memory(in: .offSeason)
        let base = m.planInputsHash
        m.setFocus(.size, for: .offSeason)
        let size = m.planInputsHash
        XCTAssertNotEqual(size, base)
        m.setFocus(.endurance, for: .offSeason)
        XCTAssertNotEqual(m.planInputsHash, size)
        m.setFocus(.sportPerformance, for: .offSeason)
        XCTAssertEqual(m.planInputsHash, base)
    }

    func test_sportPerformanceClearsTheEntry() {
        var m = memory(in: .offSeason)
        m.setFocus(.size, for: .offSeason)
        m.setFocus(.sportPerformance, for: .offSeason)
        XCTAssertTrue(m.focusByPhase.isEmpty)
    }

    func test_athleteStateReadsTheCurrentPhasesFocus() {
        var m = memory(in: .inSeason)
        m.setFocus(.size, for: .offSeason)
        m.setFocus(.endurance, for: .inSeason)
        XCTAssertEqual(AthleteState.from(m).goal, .endurance)
    }
}
