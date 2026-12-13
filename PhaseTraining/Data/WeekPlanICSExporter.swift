// WeekPlanICSExporter.swift — the week plan as an iCalendar (.ics) file.
//
// One all-day event per planned day, so the week shows up in Calendar,
// Google Calendar or Outlook next to everything else. The file goes out
// through the share sheet; the app asks for no calendar permission and
// writes nothing to EventKit.

import Foundation

enum WeekPlanICSExporter {

    /// RFC 5545 text for `plan`. `defaultMinutes` stands in for days with no
    /// own length (TrainingMemory.sessionMinutes). Lines end in CRLF and are
    /// folded at 75 octets.
    static func ics(plan: WeekPlan, defaultMinutes: Int, now: Date = Date(),
                    calendar: Calendar = .current) -> String {
        var lines = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Phase Training//Week Plan//EN",
            "CALSCALE:GREGORIAN",
            "METHOD:PUBLISH",
        ]
        let stamp = utcStamp(now)
        for day in plan.days {
            let start = calendar.startOfDay(for: day.date)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            lines += [
                "BEGIN:VEVENT",
                "UID:\(day.id.uuidString)@phasetraining",
                "DTSTAMP:\(stamp)",
                "DTSTART;VALUE=DATE:\(dateValue(start, calendar: calendar))",
                "DTEND;VALUE=DATE:\(dateValue(end, calendar: calendar))",
                "SUMMARY:\(escape(summary(day)))",
                "DESCRIPTION:\(escape(description(day, defaultMinutes: defaultMinutes)))",
                "TRANSP:TRANSPARENT",
                "END:VEVENT",
            ]
        }
        lines.append("END:VCALENDAR")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    /// Writes the file to the temporary directory for the share sheet.
    static func writeFile(plan: WeekPlan, defaultMinutes: Int, now: Date = Date(),
                          calendar: Calendar = .current) throws -> URL {
        let first = plan.days.first.map { dateValue(calendar.startOfDay(for: $0.date), calendar: calendar) } ?? "week"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase-training-week-\(first).ics")
        try ics(plan: plan, defaultMinutes: defaultMinutes, now: now, calendar: calendar)
            .write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// "LIFT: Push day", "REST".
    static func summary(_ day: DayPlan) -> String {
        let focus = focus(day)
        return focus.isEmpty ? day.kind.label : "\(day.kind.label): \(focus)"
    }

    /// Planned minutes for workout days, plus the day's note. Rest days carry
    /// no minutes.
    static func description(_ day: DayPlan, defaultMinutes: Int) -> String {
        var parts: [String] = []
        if day.kind != .rest {
            let minutes = day.durationMinutes ?? day.generatedWorkout?.estimatedMinutes ?? defaultMinutes
            parts.append("Planned: \(minutes) min")
        }
        if let summary = day.generatedWorkout?.summary, !summary.isEmpty { parts.append(summary) }
        if let notes = day.notes, !notes.isEmpty { parts.append(notes) }
        return parts.joined(separator: "\n")
    }

    private static func focus(_ day: DayPlan) -> String {
        let title = day.generatedWorkout?.title ?? day.title
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.caseInsensitiveCompare(day.kind.label) == .orderedSame ? "" : trimmed
    }

    private static func dateValue(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func utcStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f.string(from: date)
    }

    /// RFC 5545 3.3.11 TEXT escaping.
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    /// RFC 5545 3.1: lines over 75 octets continue on the next line after a
    /// space. Splits on character boundaries so UTF-8 stays whole.
    static func fold(_ line: String) -> String {
        guard line.utf8.count > 75 else { return line }
        var out: [String] = []
        var current = ""
        var limit = 75
        for ch in line {
            if current.utf8.count + String(ch).utf8.count > limit {
                out.append(current)
                current = ""
                limit = 74   // the leading space takes one octet
            }
            current.append(ch)
        }
        out.append(current)
        return out.joined(separator: "\r\n ")
    }
}
