// SessionTextExporter.swift — logged workouts as plain text, one line per set.
//
// For pasting a session into a notes app or an LLM chat. The CSV export
// (WorkoutCSVExporter) is for other lifting apps; this one is for reading.
// The user picks the destination in the share sheet; nothing leaves the
// device on its own.

import Foundation

enum SessionTextExporter {

    /// One session's worth of input. Built from a saved record, or from the
    /// live session on CompleteScreen before the feel and note are saved.
    struct Session {
        var name: String
        var date: Date
        var durationSeconds: Int
        var exercises: [LoggedExercise]
        var feel: String?
        var note: String?

        init(name: String, date: Date, durationSeconds: Int,
             exercises: [LoggedExercise], feel: String?, note: String?) {
            self.name = name
            self.date = date
            self.durationSeconds = durationSeconds
            self.exercises = exercises
            self.feel = feel
            self.note = note
        }

        init(_ saved: SavedSession) {
            self.init(name: saved.name, date: saved.startTime, durationSeconds: saved.duration,
                      exercises: saved.exercises, feel: saved.feel, note: saved.note)
        }
    }

    /// Sessions that started within the last `weeks` weeks of `now`.
    static func lastWeeks(_ weeks: Int, of sessions: [SavedSession], now: Date = Date(),
                          calendar: Calendar = .current) -> [SavedSession] {
        guard let cutoff = calendar.date(byAdding: .day, value: -7 * weeks, to: now) else { return sessions }
        return sessions.filter { $0.startTime >= cutoff }
    }

    /// Oldest session first, a blank line between sessions. `prs` marks the
    /// set that set each record: a record matches a done set of the same
    /// exercise, rep count and weight in the session that started at its date.
    static func text(sessions: [Session], prs: [PersonalRecord] = [], usesImperial: Bool,
                     timeZone: TimeZone = .current) -> String {
        sessions.sorted { $0.date < $1.date }
            .map { block($0, prs: prs, usesImperial: usesImperial, timeZone: timeZone) }
            .joined(separator: "\n\n") + "\n"
    }

    private static func block(_ s: Session, prs: [PersonalRecord], usesImperial: Bool,
                              timeZone: TimeZone) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone
        df.dateFormat = "EEE yyyy-MM-dd"

        var header = [s.name, df.string(from: s.date), duration(s.durationSeconds)]
        if let feel = trimmed(s.feel) { header.append("Feel: \(feel)") }
        var lines = [header.joined(separator: " · ")]
        if let note = trimmed(s.note) { lines.append("Note: \(note)") }

        // Records for this session, consumed as their set is found so a
        // record marks one set even when a later set repeats the load.
        var open = prs.filter { abs($0.date.timeIntervalSince(s.date)) < 1 }

        for ex in s.exercises {
            let done = ex.sets.filter(\.done)
            guard !done.isEmpty else { continue }
            lines.append(ex.name)
            if let note = trimmed(ex.note) { lines.append("  Note: \(note)") }
            var working = 0
            for set in done {
                let label: String
                switch set.setType {
                case .warmup: label = "W"
                case .drop: label = "D"
                case .failure: label = "F"
                case .normal: working += 1; label = "\(working)"
                }
                var parts = ["  \(label).", load(set, ex: ex, usesImperial: usesImperial)]
                if let reps = trimmed(set.reps) { parts.append("x \(reps)") }
                if let rpe = trimmed(set.rpe) { parts.append("@ RPE \(rpe)") }
                if let rir = trimmed(set.rir) { parts.append("RIR \(rir)") }
                if let i = open.firstIndex(where: { isRecord($0, set: set, exercise: ex.name) }) {
                    open.remove(at: i)
                    parts.append("PR")
                }
                lines.append(parts.joined(separator: " "))
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func isRecord(_ r: PersonalRecord, set: LoggedSet, exercise: String) -> Bool {
        guard set.countsForStrength, r.exerciseName == exercise,
              let reps = set.repsValue, reps == r.reps,
              let w = set.weightValue else { return false }
        return abs(w - r.weight) < 0.001
    }

    /// The load in the lifter's unit. A bodyweight row reads "BW", or
    /// "BW +25 lb" with added load; a load in the other unit is converted.
    private static func load(_ set: LoggedSet, ex: LoggedExercise, usesImperial: Bool) -> String {
        let unit = usesImperial ? "lb" : "kg"
        guard let w = set.weightValue, w > 0 else { return ex.isBodyweight ? "BW" : "-" }
        let isKg = ex.unit.lowercased() == "kg"
        let value: Double
        switch (isKg, usesImperial) {
        case (true, true): value = w / ImportUnitCorrection.kgPerLb
        case (false, false): value = w * ImportUnitCorrection.kgPerLb
        default: value = w
        }
        let r = (value * 10).rounded() / 10
        let n = r.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(r)) : String(r)
        return ex.isBodyweight ? "BW +\(n) \(unit)" : "\(n) \(unit)"
    }

    private static func duration(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    private static func trimmed(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// Writes the file the Profile share sheet hands on, named for today.
    static func writeTempFile(_ text: String, now: Date = Date()) throws -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase-training-workouts-\(f.string(from: now)).txt")
        try Data(text.utf8).write(to: url, options: [.atomic])
        return url
    }
}
