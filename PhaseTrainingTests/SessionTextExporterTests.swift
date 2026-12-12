import XCTest
@testable import PhaseTraining

/// The plain-text session export: a header with name, date, duration and
/// feel; one line per done set with load, reps, RPE or RIR and a PR marker;
/// exercise and session notes; the lifter's unit; the last-N-weeks filter.
final class SessionTextExporterTests: XCTestCase {

    private let t = Date(timeIntervalSince1970: 1_750_000_000) // Sun 2025-06-15 UTC
    private let utc = TimeZone(identifier: "UTC")!

    private func s(_ n: Int, _ w: String, _ r: String, done: Bool = true, type: SetType = .normal,
                   rpe: String = "", rir: String = "") -> LoggedSet {
        var set = LoggedSet(num: n, weight: w, reps: r, rpe: rpe, done: done, setType: type)
        set.rir = rir
        return set
    }

    private func ex(_ name: String, unit: String = "lbs", note: String? = nil, _ sets: [LoggedSet]) -> LoggedExercise {
        LoggedExercise(id: name, name: name, type: nil, unit: unit, targetSets: sets.count, targetReps: 5,
                       rest: 120, sets: sets, prevSets: [], note: note)
    }

    private func saved(_ exercises: [LoggedExercise], start: Date? = nil, feel: String? = nil,
                       note: String? = nil) -> SavedSession {
        let start = start ?? t
        return SavedSession(templateId: "t", name: "Legs", category: "lift", startTime: start, exercises: exercises,
                            feel: feel, note: note, endTime: start.addingTimeInterval(3120), duration: 3120)
    }

    private func text(_ sessions: [SavedSession], prs: [PersonalRecord] = [], imperial: Bool = true) -> [String] {
        SessionTextExporter.text(sessions: sessions.map { .init($0) }, prs: prs, usesImperial: imperial, timeZone: utc)
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    func test_headerNoteAndOneLinePerDoneSet() {
        let lines = text([saved([
            ex("Back Squat", note: "belt on", [
                s(1, "135", "8", type: .warmup),
                s(2, "225", "5", rpe: "8"),
                s(3, "225", "5", rir: "2"),
                s(4, "225", "5", done: false),
            ]),
        ], feel: "Hard", note: "slept badly")])
        XCTAssertEqual(lines, [
            "Legs · Sun 2025-06-15 · 52m · Feel: Hard",
            "Note: slept badly",
            "Back Squat",
            "  Note: belt on",
            "  W. 135 lb x 8",
            "  1. 225 lb x 5 @ RPE 8",
            "  2. 225 lb x 5 RIR 2",
            "",
        ], "the undone set is left out and the warm-up takes no number")
    }

    func test_prMarksOnlyTheSetThatSetTheRecord() {
        let pr = PersonalRecord(exerciseName: "Bench Press", reps: 5, weight: 200, previousBest: 195, date: t)
        let older = PersonalRecord(exerciseName: "Bench Press", reps: 5, weight: 200, previousBest: nil,
                                   date: t.addingTimeInterval(-86_400 * 30))
        let lines = text([saved([
            ex("Bench Press", [s(1, "200", "5"), s(2, "200", "5"), s(3, "190", "5")]),
        ])], prs: [pr, older])
        XCTAssertEqual(lines.filter { $0.hasSuffix(" PR") }, ["  1. 200 lb x 5 PR"],
                       "one record marks one set, and a record from another session marks none")
    }

    func test_bodyweightAndKgConvertForAPoundUser() {
        let lines = text([saved([
            ex("Push-Up", unit: LoggedExercise.bodyweightUnit, [s(1, "", "20"), s(2, "25", "12")]),
            ex("Deadlift", unit: "kg", [s(1, "100", "5")]),
        ])])
        XCTAssertTrue(lines.contains("  1. BW x 20"))
        XCTAssertTrue(lines.contains("  2. BW +25 lb x 12"))
        XCTAssertTrue(lines.contains("  1. 220.5 lb x 5"), "100 kg reads in the lifter's pounds")
    }

    func test_sessionsOldestFirst_separatedByABlankLine_andEmptyExercisesSkipped() {
        let later = saved([ex("Row", [s(1, "135", "10")])], start: t.addingTimeInterval(86_400))
        let first = saved([ex("Squat", [s(1, "185", "5")]), ex("Curl", [s(1, "30", "10", done: false)])])
        let joined = text([later, first]).joined(separator: "\n")
        XCTAssertEqual(joined, """
        Legs · Sun 2025-06-15 · 52m
        Squat
          1. 185 lb x 5

        Legs · Mon 2025-06-16 · 52m
        Row
          1. 135 lb x 10

        """)
    }

    func test_lastWeeksKeepsOnlyRecentSessions() {
        let now = t
        let recent = saved([], start: now.addingTimeInterval(-86_400 * 27))
        let old = saved([], start: now.addingTimeInterval(-86_400 * 29))
        let kept = SessionTextExporter.lastWeeks(4, of: [recent, old], now: now)
        XCTAssertEqual(kept.map(\.startTime), [recent.startTime])
    }
}
