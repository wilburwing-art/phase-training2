// SessionModels.swift — Session-shaped models for active + saved workouts.
// Ports `handoff/proto/data.jsx` session-object shape to Swift Codable structs.
//
// Compiled into BOTH the iOS app and the watch app (PLAN-watch.md), so this
// file is Foundation only. Anything that needs an app type lives in
// PhaseTraining/Data/Session.swift as an extension.
//
// Numeric fields on LoggedSet are intentionally `String` to match the prototype's
// TextField binding semantics (raw text in, blank-allowed).

import Foundation

/// What kind of set a row is. Raw values are persisted (session_sets.set_type,
/// session JSON, backups, watch messages): never rename one.
enum SetType: String, CaseIterable, Hashable {
    case normal, warmup, drop, failure

    /// Counts as work done: volume, set counts, muscle exposure, "did any work".
    var isWorkingSet: Bool { self != .warmup }

    /// Feeds strength reads: PRs, e1RM, strength standards, progression input,
    /// last-weight autofill. Drop sets are excluded from PRs (owner, 2026-11-12)
    /// and from the rest because a reduced load under fatigue understates strength.
    var countsForStrength: Bool { self == .normal || self == .failure }

    var label: String {
        switch self {
        case .normal: "Normal"
        case .warmup: "Warmup"
        case .drop: "Drop"
        case .failure: "Failure"
        }
    }

    /// Letter shown in place of the set number. Nil for a normal set.
    var badge: String? {
        switch self {
        case .normal: nil
        case .warmup: "W"
        case .drop: "D"
        case .failure: "F"
        }
    }

    /// SF Symbol for menus.
    var symbol: String {
        switch self {
        case .normal: "circle"
        case .warmup: "flame"
        case .drop: "arrow.down.right"
        case .failure: "bolt.fill"
        }
    }
}

struct LoggedSet: Codable, Equatable {
    var num: Int
    var weight: String
    var reps: String
    var rpe: String
    var done: Bool
    /// Normal, warmup, drop or failure. See `SetType` for which reads count each.
    var setType: SetType = .normal
    /// Reps-in-reserve (build 103). Distinct from RPE: RIR records how many
    /// reps the user had left in the tank ("3 RIR" = could have done 3
    /// more). RIR is the vocabulary hypertrophy autoregulation is written
    /// in, and the data flows directly into it. Stored as raw
    /// String to match the rest of the row (TextField-friendly, "blank =
    /// unspecified" sentinel). Optional on decode so pre-build-103 sessions
    /// round-trip cleanly without migrating the JSON.
    var rir: String = ""

    enum CodingKeys: String, CodingKey {
        case num, weight, reps, rpe, done, setType, rir
        /// Wire compatibility. Builds before set types read and write only this
        /// Bool. Decoded as the fallback when `setType` is absent or unknown, and
        /// written on encode so an older watch or phone that echoes a session
        /// back (watch `sessionStarted`, backup restore) keeps its warmups.
        case legacyIsWarmup = "isWarmup"
    }

    init(num: Int, weight: String, reps: String, rpe: String, done: Bool, setType: SetType = .normal, rir: String = "") {
        self.num = num
        self.weight = weight
        self.reps = reps
        self.rpe = rpe
        self.done = done
        self.setType = setType
        self.rir = rir
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.num = try c.decode(Int.self, forKey: .num)
        self.weight = try c.decode(String.self, forKey: .weight)
        self.reps = try c.decode(String.self, forKey: .reps)
        self.rpe = try c.decode(String.self, forKey: .rpe)
        self.done = try c.decode(Bool.self, forKey: .done)
        let legacyWarmup = (try? c.decode(Bool.self, forKey: .legacyIsWarmup)) ?? false
        let raw = try? c.decode(String.self, forKey: .setType)
        self.setType = raw.flatMap(SetType.init(rawValue:)) ?? (legacyWarmup ? .warmup : .normal)
        self.rir = (try? c.decode(String.self, forKey: .rir)) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(num, forKey: .num)
        try c.encode(weight, forKey: .weight)
        try c.encode(reps, forKey: .reps)
        try c.encode(rpe, forKey: .rpe)
        try c.encode(done, forKey: .done)
        try c.encode(setType.rawValue, forKey: .setType)
        try c.encode(setType == .warmup, forKey: .legacyIsWarmup)
        try c.encode(rir, forKey: .rir)
    }
}

extension Array where Element == LoggedSet {
    /// Forward-fill one column after the user edits a set: copy `newValue` into
    /// every later set that is either still blank or still carrying the value
    /// this edit replaced.
    ///
    /// This is what lets straight-sets lifters type a number once into set 1
    /// and have the rest of the sets follow, while pyramid lifters can break
    /// the chain at any row — a set the user has already customized doesn't
    /// match `oldValue`, so it is left alone, and so is everything they'd have
    /// to re-type below it. Sets already marked done are never rewritten: that
    /// work is logged history, not a prediction.
    ///
    /// Column-agnostic (weight, reps) so both behave identically — the only
    /// difference between the two is which key path comes in.
    mutating func propagateForward(_ column: WritableKeyPath<LoggedSet, String>,
                                   from index: Int,
                                   replacing oldValue: String,
                                   with newValue: String) {
        guard indices.contains(index) else { return }
        for i in (index + 1)..<count where !self[i].done {
            let current = self[i][keyPath: column]
            if current.isEmpty || current == oldValue {
                self[i][keyPath: column] = newValue
            }
        }
    }
}

extension LoggedSet {
    var isWorkingSet: Bool { setType.isWorkingSet }
    var countsForStrength: Bool { setType.countsForStrength }

    /// Best-effort numeric load from the free-text `weight` field. The logger
    /// accepts raw text, so values arrive as "135", " 135 ", "+25", "60kg",
    /// "1,250", or "BW". `Double(weight)` rejects everything but a bare number,
    /// which silently drops padded/suffixed/comma'd sets from volume, PRs, and
    /// trend math. This tolerates a leading "+", surrounding whitespace,
    /// thousands separators, and a trailing unit; returns nil only when there's
    /// no number ("", "BW", "bodyweight") — callers using `?? 0` treat those as
    /// zero external load, which is correct for bodyweight movements.
    var weightValue: Double? { Self.leadingNumber(weight) }

    /// Best-effort rep count from the free-text `reps` field. Same tolerance as
    /// `weightValue`; a logged range like "8-10" yields the first number.
    /// `Int(exactly:)` (not trapping `Int(Double)`) so a pathologically long
    /// entry — stuck key, paste, bad CSV — yields nil instead of crashing the
    /// getter and every read path that calls it.
    var repsValue: Int? { Self.leadingNumber(reps).flatMap { Int(exactly: $0.rounded()) } }

    /// Reps in reserve: the logged RIR, else 10 minus a logged RPE (1-10).
    /// Nil when neither was logged. Feeds the next-weight suggestion.
    var effortRIR: Double? {
        if let r = Self.leadingNumber(rir), r >= 0 { return r }
        if let p = Self.leadingNumber(rpe), p > 0, p <= 10 { return 10 - p }
        if setType == .failure { return 0 }
        return nil
    }

    private static func leadingNumber(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("+") { s.removeFirst() }
        // Comma handling: with BOTH separators present, "," is a thousands
        // grouping ("1,250.5" -> "1250.5"). A lone "," is the decimal separator
        // on European keypads ("60,5" -> "60.5"), NOT a thousands mark —
        // stripping it would 10x the value.
        if s.contains(",") {
            s = s.contains(".")
                ? s.replacingOccurrences(of: ",", with: "")
                : s.replacingOccurrences(of: ",", with: ".")
        }
        let numeric = s.prefix { $0.isNumber || $0 == "." }
        return Double(numeric)
    }
}

struct LoggedExercise: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var type: String?
    var unit: String
    var targetSets: Int
    var targetReps: Int
    var rest: Int
    var sets: [LoggedSet]
    var prevSets: [LoggedSet]
    /// Coaching hints — propagated from ExerciseTemplate. Both optional so
    /// pre-build-70 saved sessions decode cleanly without a migration.
    var rpe: String?
    var tempo: String?
    /// Superset grouping — propagated from routine_exercises.superset_group
    /// (or CustomRoutineExercise.supersetGroup). Exercises sharing a value
    /// render adjacently with a colored band + "A1"/"A2" labels in the
    /// LogScreen + DayWorkoutPreviewSheet, and round-robin during rest
    /// navigation. Optional so pre-superset saved sessions decode cleanly.
    var supersetGroup: Int?
    /// The lifter's own note for this exercise in this session ("seat 4",
    /// "left knee fine"). Saved with the exercise row (user.db v6). Optional
    /// so every earlier payload decodes.
    var note: String? = nil
    /// The most recent earlier note for this exercise, shown read-only in Log
    /// as "Last time: …". Set by buildSession; never saved.
    var lastNote: String? = nil
    /// The prescription text when it is more than a rep count ("8s hold"),
    /// from `ExerciseTemplate.repsLabel`. Drives the hold timer.
    var repsLabel: String? = nil
    /// The rep band a generated row asks for. `targetReps` is the count asked
    /// today inside it. Lives on the active session only; saved sessions keep
    /// `targetReps` and the sets.
    var repBand: ClosedRange<Int>? = nil
}

extension LoggedExercise {
    /// Sentinel `unit` value marking a reps-only / bodyweight exercise
    /// (bird dog, dead bug, plank-to-row, ...). The LogScreen reads this to
    /// collapse the weight input to a "BW" label so the user logs reps + done
    /// without tapping a 0 into every set. Weight stays addable for the rare
    /// weighted case (weight vest, holding a plate).
    static let bodyweightUnit = "bw"

    /// True when this row should hide the weight input by default.
    var isBodyweight: Bool { unit == Self.bodyweightUnit }

    /// Unit to show beside an actual numeric weight. The bodyweight sentinel
    /// is a logging-mode marker, not a real unit, so any load the user *did*
    /// log (weight vest, plate) reads in lbs rather than "bw".
    var displayUnit: String { isBodyweight ? "lbs" : unit }
}

struct ActiveSession: Codable, Equatable {
    var templateId: String
    var name: String
    var category: String
    var startTime: Date
    var exercises: [LoggedExercise]
    var feel: String?
    var note: String?
    /// Who saves this session's workout to Apple Health. Optional so every
    /// session saved before build 146 decodes; nil reads as the phone.
    var healthWriter: HealthWriter? = nil
    /// Set when the workout is logged after the fact: when it happened and
    /// how long it took. Applied at save time; nil means now. Optional so
    /// older payloads and the watch decode it.
    var loggedFor: LoggedFor? = nil
}

/// A workout logged after the fact: its real start and length.
struct LoggedFor: Codable, Equatable {
    var start: Date
    var minutes: Int

    /// How far back a workout can be logged.
    static let maxDaysBack = 14
}

struct SavedSession: Codable, Identifiable, Equatable {
    var templateId: String
    var name: String
    var category: String
    var startTime: Date
    var exercises: [LoggedExercise]
    var feel: String?
    var note: String?
    /// Mood after the session: "worse" | "same" | "better". Captured by the
    /// Complete screen's MOOD AFTER row; nil on sessions saved before it
    /// existed, on watch-saved sessions, and when the user skipped the row.
    var mood: String? = nil
    var endTime: Date
    var duration: Int // seconds
    var healthWriter: HealthWriter? = nil
    /// User-applied tags (`SessionTag` raw values). Anchor points on the
    /// strength charts. Empty on sessions saved before goals shipped and on
    /// watch-saved sessions.
    var sessionTags: [String] = []

    var id: TimeInterval { startTime.timeIntervalSince1970 }
}

extension SavedSession {
    /// Tolerant decode. Synthesized Codable throws on a missing non-optional
    /// key, and saves made before `sessionTags` existed carry none. Declared
    /// in an extension so the memberwise init stays available.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        templateId = try c.decode(String.self, forKey: .templateId)
        name = try c.decode(String.self, forKey: .name)
        category = try c.decode(String.self, forKey: .category)
        startTime = try c.decode(Date.self, forKey: .startTime)
        exercises = try c.decode([LoggedExercise].self, forKey: .exercises)
        feel = try c.decodeIfPresent(String.self, forKey: .feel)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        mood = try c.decodeIfPresent(String.self, forKey: .mood)
        endTime = try c.decode(Date.self, forKey: .endTime)
        duration = try c.decode(Int.self, forKey: .duration)
        healthWriter = try c.decodeIfPresent(HealthWriter.self, forKey: .healthWriter)
        sessionTags = (try? c.decode([String].self, forKey: .sessionTags)) ?? []
    }
}
