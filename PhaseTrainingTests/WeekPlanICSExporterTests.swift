import XCTest
@testable import PhaseTraining

/// The week plan as an .ics file: one all-day VEVENT per day with kind,
/// focus and planned minutes, RFC 5545 escaping, folding and CRLF endings.
final class WeekPlanICSExporterTests: XCTestCase {

    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Denver")!
        return c
    }()

    private func plan() -> WeekPlan {
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 14))!  // Monday
        let kinds: [DayKind] = [.lift, .sport, .rest, .lift, .event, .rest, .sport]
        let days = kinds.enumerated().map { i, k -> DayPlan in
            var d = DayPlan(date: cal.date(byAdding: .day, value: i, to: start)!, kind: k, title: k.label,
                            routineId: nil, generatedWorkout: nil, sport: nil)
            if i == 0 {
                d.generatedWorkout = GeneratedWorkout(title: "Push day", summary: "5 movements", exercises: [],
                                                      estimatedMinutes: 50, provenance: "test")
            }
            if i == 1 { d.title = "Skiing, groomers"; d.notes = "Lift line; bring water" }
            if i == 3 { d.title = "Pull day"; d.durationMinutes = 30 }
            return d
        }
        return WeekPlan(days: days, generatedAt: start, inputsHash: "h")
    }

    private func ics() -> String {
        WeekPlanICSExporter.ics(plan: plan(), defaultMinutes: 45,
                                now: Date(timeIntervalSince1970: 1_765_000_000), calendar: cal)
    }

    func test_sevenAllDayEventsInOneCalendar() {
        let text = ics()
        let lines = text.components(separatedBy: "\r\n")
        XCTAssertEqual(lines.first, "BEGIN:VCALENDAR")
        XCTAssertTrue(text.hasSuffix("END:VCALENDAR\r\n"))
        XCTAssertEqual(lines.filter { $0 == "BEGIN:VEVENT" }.count, 7)
        XCTAssertEqual(lines.filter { $0 == "END:VEVENT" }.count, 7)
        let starts = lines.filter { $0.hasPrefix("DTSTART;VALUE=DATE:") }
        XCTAssertEqual(starts, (14...20).map { "DTSTART;VALUE=DATE:202612\($0)" })
        XCTAssertTrue(lines.contains("DTEND;VALUE=DATE:20261221"), "Sunday ends the next day")
        XCTAssertEqual(Set(lines.filter { $0.hasPrefix("UID:") }).count, 7)
        XCTAssertFalse(text.replacingOccurrences(of: "\r\n", with: "").contains("\n"), "bare LF")
    }

    func test_kindFocusAndPlannedMinutes() {
        let lines = ics().components(separatedBy: "\r\n")
        XCTAssertTrue(lines.contains("SUMMARY:LIFT: Push day"))
        XCTAssertTrue(lines.contains("DESCRIPTION:Planned: 50 min\\n5 movements"), "workout estimate")
        XCTAssertTrue(lines.contains("SUMMARY:LIFT: Pull day"))
        XCTAssertTrue(lines.contains("DESCRIPTION:Planned: 30 min"), "day override beats default")
        XCTAssertTrue(lines.contains("SUMMARY:REST"), "no focus when the title is the kind")
        XCTAssertTrue(lines.contains("DESCRIPTION:"), "rest day carries no minutes")
        XCTAssertTrue(lines.contains("DESCRIPTION:Planned: 45 min"), "falls back to session minutes")
    }

    func test_textIsEscaped() {
        let lines = ics().components(separatedBy: "\r\n")
        XCTAssertTrue(lines.contains("SUMMARY:SPORT: Skiing\\, groomers"))
        XCTAssertTrue(lines.contains("DESCRIPTION:Planned: 45 min\\nLift line\\; bring water"))
    }

    func test_longLinesFoldAt75Octets() {
        let long = "SUMMARY:" + String(repeating: "é", count: 60)
        let folded = WeekPlanICSExporter.fold(long)
        let parts = folded.components(separatedBy: "\r\n")
        XCTAssertGreaterThan(parts.count, 1)
        for (i, p) in parts.enumerated() {
            XCTAssertLessThanOrEqual(p.utf8.count, 75)
            if i > 0 { XCTAssertTrue(p.hasPrefix(" ")) }
        }
        XCTAssertEqual(parts.enumerated().map { $0 == 0 ? $1 : String($1.dropFirst()) }.joined(), long)
    }

    func test_writeFileSharesAnICSURL() throws {
        let url = try WeekPlanICSExporter.writeFile(plan: plan(), defaultMinutes: 45, calendar: cal)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(url.pathExtension, "ics")
        XCTAssertTrue(url.lastPathComponent.contains("20261214"))
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).hasPrefix("BEGIN:VCALENDAR"))
    }
}
