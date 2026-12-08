import XCTest
@testable import PhaseTraining

/// Dumps Planner.generate output for every GeneratorWeekInvariantTests grid cell to FP_OUT, one line per day.
/// Lives outside the test target; scripts/eval/weekly_checks.sh copies it into a worktree per run.
final class GridFingerprintTests: XCTestCase {
    func test_dumpGrid() throws {
        guard let out = ProcessInfo.processInfo.environment["FP_OUT"] else { throw XCTSkip("FP_OUT not set") }
        let routines = CoachDatabase.shared.listRoutines()
        var cal = Calendar.current; cal.firstWeekday = 2
        var comps = DateComponents(); comps.year = 2026; comps.month = 11; comps.day = 9
        let monday = cal.date(from: comps)!
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        let uuid = try NSRegularExpression(pattern: "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}")
        var lines: [String] = []
        for c in GeneratorWeekInvariantTests.weekGrid + GeneratorWeekInvariantTests.blockGrid {
            var m = TrainingMemory()
            let sport = Sport.catalog.first { $0.slug == c.sport } ?? Sport(slug: c.sport, name: c.sport)
            m.primarySport = sport; m.sports = [sport]
            m.seasonsBySport = [sport: c.season]; m.defaultSeason = c.season
            m.experience = c.exp; m.equipment = c.equip
            m.liftDaysPerWeek = c.days; m.sessionMinutes = c.minutes
            m.phaseStartedAt = Calendar.current.date(byAdding: .day, value: -7 * (c.week - 1), to: monday)
            if c.season == .eventPrep { m.peakDate = Calendar.current.date(byAdding: .day, value: 40, to: monday) }
            let plan = Planner.generate(memory: m, routines: routines, recentlyPicked: [], today: monday,
                                        context: .empty)
            for (i, d) in plan.days.enumerated() {
                let g = d.generatedWorkout.flatMap { try? enc.encode($0) }.map { String(decoding: $0, as: UTF8.self) } ?? "-"
                var s = "\(c) d\(i) \(d.kind) \(d.title) r=\(d.routineId.map(String.init) ?? "-") \(g)"
                s = uuid.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "U")
                lines.append(s)
            }
        }
        try lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        print("[FP] \(lines.count) lines -> \(out)")
    }
}
