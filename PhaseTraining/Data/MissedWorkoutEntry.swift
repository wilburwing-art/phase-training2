// MissedWorkoutEntry.swift — PR 8 of the weekly-coach roadmap.
//
// One log entry per detected missed workout. Captured the morning after
// a planned lift/sport day passed without a matching SavedSession, with
// the day flagged as either reshuffled-to-another-date, dropped (drop-
// rule fired), or user-dismissed (banner dismiss tap).
//
// Persisted on PlanStore under `pt_missed_workouts`. Rolling 90-day
// window — entries older than that drop off so the coach context doesn't
// keep referencing a missed workout from 8 months ago.
//
// Spec: PLAN-weekly-coach.md §2.4, §3, §11.1.

import Foundation

/// What happened with the miss — either we successfully shifted it
/// somewhere, or we couldn't / chose not to, or the user manually
/// closed the banner.
enum MissResolution: Codable, Hashable {
    /// Autopilot found a target date and proposed/applied a move.
    /// The `Date` is the new home of the workout.
    case reshuffledTo(Date)
    /// Drop-rule fired (≥4 lift days/week → don't crowd) OR no valid
    /// target slot existed (every remaining day was already busy or
    /// user-locked). The workout is gone for this week.
    case dropped
    /// User saw the banner and tapped dismiss. Same effective behavior
    /// as `dropped` for plan state, but logged separately so the coach
    /// can tell "user chose to skip" from "autopilot couldn't fit it".
    case userDismissed
    /// The missed session's work was folded into the week's remaining lift
    /// days (`PlanStore.consolidateWeekDetailed`). Until 2026-09-26 this was
    /// logged as `.dropped`, so the coach could not tell "folded in" from
    /// "could not fit". Older builds cannot decode this case; it only exists
    /// in logs written by this build onward.
    case consolidated
}

extension MissResolution {
    /// Short label for the coach context / debug surfaces.
    var summary: String {
        switch self {
        case .reshuffledTo(let date):
            return "moved to \(Self.shortWeekday(date))"
        case .dropped:        return "dropped"
        case .userDismissed:  return "dismissed by user"
        case .consolidated:   return "folded into the rest of the week"
        }
    }

    static func shortWeekday(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f.string(from: date)
    }
}

struct MissedWorkoutEntry: Codable, Identifiable, Hashable {
    var id: UUID
    /// Start-of-day of the missed planned day.
    var date: Date
    var plannedKind: DayKind
    /// Title the user would have seen (e.g. "Push day"). Nullable
    /// because some plans don't carry titles on every day.
    var plannedTitle: String?
    var resolution: MissResolution
    var loggedAt: Date

    /// Set when the foreground autopilot resolved this miss without a tap
    /// (user model 2.2). nil on entries the user resolved in the check-in and on
    /// every entry written before this build.
    struct AutoResolution: Codable, Hashable {
        /// The moved DayPlan's id. nil when the autopilot logged a drop.
        var movedDayId: UUID?
        /// Set when the user undid the move. The entry's resolution then reads
        /// `.userDismissed`.
        var undoneAt: Date?
        /// Where the move landed. Kept because undo rewrites the resolution to
        /// `.userDismissed`, which drops the target the check-in still names.
        var movedTo: Date?
    }
    var auto: AutoResolution?

    init(date: Date, plannedKind: DayKind, plannedTitle: String?,
         resolution: MissResolution, loggedAt: Date = Date(),
         auto: AutoResolution? = nil) {
        self.id = UUID()
        self.date = date
        self.plannedKind = plannedKind
        self.plannedTitle = plannedTitle
        self.resolution = resolution
        self.loggedAt = loggedAt
        self.auto = auto
    }
}

extension MissedWorkoutEntry {
    /// The coach's line for this miss. Names the app as the actor when the
    /// autopilot resolved it (user model 2.5), so the coach does not credit the
    /// user with a choice the app made. The undo check comes first: undo
    /// rewrites `resolution` to `.userDismissed`.
    var coachSummary: String {
        guard let auto else { return resolution.summary }
        if auto.undoneAt != nil { return "auto move undone by user" }
        switch resolution {
        case .reshuffledTo(let date):
            return "moved automatically to \(MissResolution.shortWeekday(date))"
        case .dropped:
            return "dropped automatically"
        case .userDismissed, .consolidated:
            return resolution.summary
        }
    }
}
