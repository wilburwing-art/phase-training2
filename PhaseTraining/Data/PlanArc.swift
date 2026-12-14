// PlanArc.swift — PR 10A of the weekly-coach roadmap: auto-arc periodization.
//
// The planner used to be week-by-week static: every regen was computed from
// the same inputs, so a user who trained hard for a month got four identical
// hard weeks. This module closes that loop. It reads the plan-history
// snapshots (PR 4) joined against saved sessions, classifies each past week
// as a build week or not, and when enough build weeks stack up, tells the
// planner to generate a deload week.
//
// Spec: PLAN-weekly-coach.md §6.1: no "Week 3 of 4" indicator. The deload
// expresses itself through lighter prescriptions (fewer sets) and, with three
// or more lift days, one demoted recovery day. The week is labelled DELOAD on
// Today and carries a notice on Week, and the lifter can decline it (decided
// 2026-11-13). The per-week fact is stored as WeekOverrides.arcDeload.
//
// Pure logic — no persistence, no PlanStore dependency. The caller
// (PlanStore+Generation) supplies snapshots + sessions and persists the
// last-deload marker so the cooldown survives restarts.

import Foundation

/// What the arc tracker tells the planner for the week being generated.
enum PlanArcSignal: Equatable {
    /// Train normally.
    case none
    /// Accumulated load crossed the threshold — generate a deload week.
    case deload
}

/// How the arc deload resolves for one week.
struct ArcWeek: Equatable {
    /// Pass `deloadWeek: true` to Planner.generate.
    var deloadWeek: Bool
    /// This week counts as the deload for the four-week cooldown.
    var startsCooldown: Bool
    /// The deload week serves the test-week routines on its main-lift days
    /// (user model 3.2).
    var testWeek: Bool = false
}

enum PlanArc {

    /// Resolve the stored choice and the week tone into what generate does.
    /// A nil tone is Typical.
    ///
    /// Recovery tone already cuts sets by 0.7; stacking the arc deload on top
    /// gave about 0.49. The lifter's Recovery week is the deload, so the arc
    /// adds nothing and the cooldown starts.
    ///
    /// Build tone is the lifter saying the week is hard. The arc stands down
    /// while the tone is Build and the cooldown does not start. Picking another
    /// tone later brings the deload back, because `applied` is still stored.
    ///
    /// A test week resolves like an applied deload, and serves the tests only
    /// when the deload itself stands: a Recovery week asked for a light week
    /// and a Build week stands the arc down, so neither tests.
    static func resolve(choice: ArcDeloadChoice?, tone: WeekTone?) -> ArcWeek {
        guard choice == .applied || choice == .testWeek else {
            return ArcWeek(deloadWeek: false, startsCooldown: false)
        }
        switch tone {
        case .recovery:
            return ArcWeek(deloadWeek: false, startsCooldown: true)
        case .build:
            return ArcWeek(deloadWeek: false, startsCooldown: false)
        case .typical, .busy, nil:
            return ArcWeek(deloadWeek: true, startsCooldown: true, testWeek: choice == .testWeek)
        }
    }

    /// A week counts as a BUILD week when the user both showed up and did
    /// meaningful work. The bar is deliberately modest — the goal is to
    /// detect sustained load, not to punish an imperfect week:
    ///   - completion ratio ≥ 0.6 against planned lift+sport days
    ///   - at least 2 distinct completed training days
    /// (mirrors WeekPlanSnapshot.completionRatio's clamped 0...1.5 scale)
    static let buildWeekMinCompletion: Double = 0.6
    static let buildWeekMinSessions = 2

    /// 3 consecutive build weeks → deload. Spec §6.1.
    static let buildWeeksBeforeDeload = 3

    /// After a deload week, at least this many weeks must pass before
    /// another can fire. Prevents the arc from re-triggering on the
    /// first post-deload build week (a deloaded athlete rebounds fast,
    /// but 2 weeks of training between deloads is too little to matter).
    static let deloadCooldownWeeks = 4

    // MARK: - Week classification

    /// True when the week covered by `snapshot` was a build week.
    /// `sessions` is the full saved-session list; the snapshot joins it
    /// by the week's date window.
    static func isBuildWeek(_ snapshot: WeekPlanSnapshot,
                            sessions: [SavedSession],
                            calendar: Calendar = .current) -> Bool {
        let done = snapshot.completedSessionCount(in: sessions, calendar: calendar)
        guard done >= buildWeekMinSessions else { return false }
        return snapshot.completionRatio(in: sessions, calendar: calendar) >= buildWeekMinCompletion
    }

    /// Count consecutive build weeks ending at the most recent PAST week.
    ///
    /// Walks snapshots newest-first (any order input is normalized). The
    /// CURRENT week is excluded — an in-progress week shouldn't count
    /// toward the streak (a Monday regen on a fresh week would otherwise
    /// look like zero completion and break a real streak, or worse, count
    /// last Monday's partial data twice). The streak counts the weeks
    /// BEFORE the one being planned: 3 prior hard weeks means THIS week
    /// is the deload.
    ///
    /// A gap in snapshots (a week with no plan at all, e.g. the user
    /// didn't open the app) breaks the streak — absence of evidence is
    /// evidence of interruption.
    static func consecutiveBuildWeeks(snapshots: [WeekPlanSnapshot],
                                      sessions: [SavedSession],
                                      currentWeekStart: Date,
                                      calendar: Calendar = .current) -> Int {
        let mondayCal = calendar.mondayFirst
        let byWeek = Self.bestByWeek(snapshots, calendar: mondayCal)
        // Most recent snapshot strictly before the current week.
        var cursor = previousWeekStart(currentWeekStart, calendar: mondayCal)
        var streak = 0
        while let snap = byWeek[cursor] {
            guard isBuildWeek(snap, sessions: sessions, calendar: mondayCal) else { break }
            streak += 1
            cursor = previousWeekStart(cursor, calendar: mondayCal)
        }
        return streak
    }

    // MARK: - Decision

    /// The full decision: should the week starting `currentWeekStart`
    /// be a deload?
    ///
    /// Conditions, all of which must hold:
    ///   1. ≥ `buildWeeksBeforeDeload` consecutive build weeks precede it.
    ///   2. No deload within the last `deloadCooldownWeeks` weeks
    ///      (lastDeloadWeekStart persisted by the caller).
    ///   3. There IS enough history to judge — fewer than 2 past weeks of
    ///      snapshots means we don't know enough; never deload a new user.
    static func signal(snapshots: [WeekPlanSnapshot],
                       sessions: [SavedSession],
                       currentWeekStart: Date,
                       lastDeloadWeekStart: Date? = nil,
                       calendar: Calendar = .current) -> PlanArcSignal {
        let mondayCal = calendar.mondayFirst
        // Condition 3 — need at least the deload candidate + its 3 build
        // weeks... realistically: fewer than 3 snapshots can't produce a
        // 3-streak anyway, but state the guard so the intent is explicit.
        guard Self.bestByWeek(snapshots, calendar: mondayCal).count >= buildWeeksBeforeDeload else {
            return .none
        }
        // Condition 2 — cooldown.
        if let last = lastDeloadWeekStart {
            let weeksSince = mondayCal.dateComponents([.weekOfYear],
                from: mondayCal.startOfDay(for: last),
                to: mondayCal.startOfDay(for: currentWeekStart)).weekOfYear ?? 0
            guard weeksSince >= deloadCooldownWeeks else { return .none }
        }
        // Condition 1 — the streak.
        let streak = consecutiveBuildWeeks(snapshots: snapshots,
                                           sessions: sessions,
                                           currentWeekStart: currentWeekStart,
                                           calendar: mondayCal)
        return streak >= buildWeeksBeforeDeload ? .deload : .none
    }

    // MARK: - Forward projection

    /// The arc for `weeks` weeks starting at `currentWeekStart`, one entry per
    /// week in order (entry `i` covers the week `i * 7` days after it).
    ///
    /// Week 0 is what `generate` does this week: the stored `currentChoice`
    /// when there is one, otherwise today's `signal`, resolved against the
    /// week's tone. Later weeks assume each planned week is kept: a week that
    /// is neither a deload nor Recovery-toned counts as a build week. So with
    /// no tones the arc deloads after every `buildWeeksBeforeDeload` build
    /// weeks, and the cooldown (`deloadCooldownWeeks`) holds the gap at that.
    ///
    /// `tones[i]` is week `i`'s tone (missing or nil is Typical). A Recovery
    /// week ends the build streak; on a deload week it is the deload and also
    /// starts the cooldown, as `resolve` says. A Build week on a deload week
    /// stands the arc down, the streak keeps growing, and the next week asks
    /// again, as does a declined week 0.
    static func project(snapshots: [WeekPlanSnapshot],
                        sessions: [SavedSession],
                        from currentWeekStart: Date,
                        lastDeloadWeekStart: Date? = nil,
                        currentChoice: ArcDeloadChoice? = nil,
                        tones: [WeekTone?] = [],
                        testWeeks: Bool = false,
                        weeks: Int,
                        calendar: Calendar = .current) -> [ArcWeek] {
        guard weeks > 0 else { return [] }
        let mondayCal = calendar.mondayFirst
        let firedChoice: ArcDeloadChoice = testWeeks ? .testWeek : .applied
        func tone(_ i: Int) -> WeekTone? { i < tones.count ? tones[i] : nil }

        var streak = consecutiveBuildWeeks(snapshots: snapshots, sessions: sessions,
                                           currentWeekStart: currentWeekStart,
                                           calendar: mondayCal)
        var weeksSinceDeload: Int? = lastDeloadWeekStart.map { last in
            mondayCal.dateComponents([.weekOfYear],
                from: mondayCal.startOfDay(for: last),
                to: mondayCal.startOfDay(for: currentWeekStart)).weekOfYear ?? 0
        }
        let pastWeeks = bestByWeek(snapshots, calendar: mondayCal).count

        var out: [ArcWeek] = []
        out.reserveCapacity(weeks)
        for i in 0..<weeks {
            let choice: ArcDeloadChoice?
            if i == 0 {
                let fired = signal(snapshots: snapshots, sessions: sessions,
                                   currentWeekStart: currentWeekStart,
                                   lastDeloadWeekStart: lastDeloadWeekStart,
                                   calendar: mondayCal) == .deload
                choice = currentChoice ?? (fired ? firedChoice : nil)
            } else {
                let cooled = weeksSinceDeload.map { $0 >= deloadCooldownWeeks } ?? true
                let fires = pastWeeks + i >= buildWeeksBeforeDeload
                    && cooled && streak >= buildWeeksBeforeDeload
                choice = fires ? firedChoice : nil
            }
            let week = resolve(choice: choice, tone: tone(i))
            out.append(week)

            if week.startsCooldown {
                streak = 0
                weeksSinceDeload = 0
            } else if tone(i) == .recovery {
                streak = 0
            } else {
                streak += 1
            }
            weeksSinceDeload = weeksSinceDeload.map { $0 + 1 }
        }
        return out
    }

    // MARK: - Helpers

    /// Dedupe snapshots by weekStart (latest capturedAt wins), keyed by
    /// weekStart normalized to start-of-day in `calendar`, the same calendar
    /// the caller looks the keys up with.
    static func bestByWeek(_ snapshots: [WeekPlanSnapshot],
                           calendar: Calendar) -> [Date: WeekPlanSnapshot] {
        var out: [Date: WeekPlanSnapshot] = [:]
        for snap in snapshots {
            let key = calendar.startOfDay(for: snap.weekStart)
            if let existing = out[key], existing.capturedAt >= snap.capturedAt { continue }
            out[key] = snap
        }
        return out
    }

    static func previousWeekStart(_ of: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: of))
            ?? calendar.startOfDay(for: of).addingTimeInterval(-7 * 86_400)
    }
}

extension Calendar {
    /// A Monday-first copy — the training-week convention used across
    /// PlanHistory / Planner. Callers pass `.current` freely.
    var mondayFirst: Calendar {
        var c = self
        c.firstWeekday = 2
        return c
    }
}
