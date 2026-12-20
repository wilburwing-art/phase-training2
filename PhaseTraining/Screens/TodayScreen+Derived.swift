// TodayScreen+Derived.swift — read-only derived state + stateless helpers.
//
// Pure extraction from TodayScreen.swift (architecture item 12): every member
// here is a side-effect-free computed property or pure function over the
// stores / today's plan. No presentation state, no mutations. Members the
// main file (body, pills, buttons) or the template editor reads are internal;
// helpers consumed only within this file stay private.

import SwiftUI

extension TodayScreen {

    // MARK: - Derived state

    var todayPlan: DayPlan? { planStore.plan?.today() }

    /// Effective DayKind for rendering. Active session forces a workout
    /// hero. Otherwise, follow today's plan; default to lift if no plan.
    var effectiveKind: DayKind {
        if store.active != nil { return .lift }
        return todayPlan?.kind ?? .lift
    }

    /// Template for the workout hero. nil on sport/rest/event days when
    /// there's no active session.
    var template: WorkoutTemplate? {
        if let active = store.active, !active.exercises.isEmpty {
            return WorkoutTemplate(
                id: active.templateId,
                name: active.name,
                category: active.category,
                exercises: active.exercises.map { ex in
                    ExerciseTemplate(
                        id: ex.id, name: ex.name, type: ex.type, unit: ex.unit,
                        targetSets: ex.targetSets, targetReps: ex.targetReps, rest: ex.rest,
                        repBand: ex.repBand
                    )
                }
            )
        }
        // Generated workout (the default for lift / mobility days) or the
        // routine a day-override picked. GeneratedWorkout.stableTemplateId
        // means same exercises, same id, so SessionStore.getPreviousSession
        // finds last week's same-shape workout for the autofill column.
        if let planned = todayPlan?.workoutTemplate(planWeek: memoryStore.memory.weeksInCurrentPhase) {
            return planned
        }
        // No plan yet → upper-1 fallback. Guarantees TodayScreen always has
        // a usable template before onboarding runs.
        if planStore.plan == nil {
            return WorkoutTemplate.upper1
        }
        return nil
    }

    /// Why Start is disabled, or nil when it is enabled. Plan exists, today
    /// is a lift day and no workout is planned for it.
    var startDisabledReason: String? {
        Self.startDisabledReason(
            hasPlan: planStore.plan != nil,
            kind: effectiveKind,
            hasTemplate: template != nil,
            hasActive: store.active != nil
        )
    }

    static func startDisabledReason(
        hasPlan: Bool, kind: DayKind, hasTemplate: Bool, hasActive: Bool
    ) -> String? {
        guard hasPlan, !hasActive, kind == .lift, !hasTemplate else { return nil }
        return "No workout planned for today. Open Week to pick one."
    }

    private var totalSets: Int {
        template?.exercises.reduce(0) { $0 + $1.targetSets } ?? 0
    }

    var previous: SavedSession? {
        guard let template else { return nil }
        return store.getPreviousSession(templateId: template.id)
    }

    var dateLabel: String {
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d"
        return f.string(from: Date()).uppercased()
    }

    var heroTitle: String {
        switch effectiveKind {
        case .lift:
            return template?.name.replacingOccurrences(of: " Day ", with: "\nDay ")
                ?? (todayPlan?.title ?? "Train")
        case .sport:
            return todayPlan?.sport.map { "\($0.name)\nday" } ?? "Sport day"
        case .rest:
            return "Rest day"
        case .event:
            return "Event day"
        }
    }

    /// Phase 13e: coach-written observation when present, otherwise the static
    /// Phase-11 rules. Picks first matching source.
    private var insightCopy: String? {
        let cal = Calendar.current
        // Same entitlement gate `isCoachPolished` applies, for the same reason.
        // coachInsights is LLM-authored free text (InsightGenerator), and it fed
        // straight into heroCaption — the most prominent copy on the screen —
        // with no consent or Pro check at all. Nothing prunes the array on
        // revocation, so a user who turned the coach OFF kept reading
        // coach-written text in the header. Gating the READ is what matters;
        // pruning stored insights isn't needed once nothing surfaces them.
        if CoachEntitlement.unlocked(consent: consentGranted, pro: proEntitled),
           let coach = memoryStore.memory.coachInsights.last(where: {
               $0.surface == "today" && cal.isDate($0.date, inSameDayAs: Date())
           }) {
            return coach.body
        }
        guard let plan = planStore.plan else { return nil }
        if let day = plan.today() {
            // Recovery reshaped today (MuscleRecovery): say so, or the
            // changed exercises read as a random reroll.
            if let areas = day.generatedWorkout?.skippedAreas, !areas.isEmpty {
                let names = areas.compactMap { MuscleBucket(rawValue: $0)?.label.lowercased() }
                return "Skipped \(ListFormatter.localizedString(byJoining: names)), still recovering."
            }
            if let areas = day.generatedWorkout?.soreAreas, !areas.isEmpty {
                let names = areas.compactMap { MuscleBucket(rawValue: $0)?.label.lowercased() }
                return "Eased for sore \(ListFormatter.localizedString(byJoining: names))."
            }
            if day.protected {
                return "Today is protected. I won't shuffle it without asking."
            }
            if let mins = day.durationMinutes {
                return "Today's session is shortened to \(mins) min."
            }
        }
        return nil
    }

    private var heroSubtitle: String {
        switch effectiveKind {
        case .lift:
            return template?.category ?? ""
        case .sport:
            if let log = todaySportLog {
                return "Logged · \(log.durationMinutes) min · \(log.intensity.label.lowercased())"
            }
            return todayPlan?.sport != nil ? "Log it when you're done." : "Sport day."
        case .rest:
            return "Sleep, food, walk. The work is in recovery."
        case .event:
            return todayPlan?.title ?? "Today's event."
        }
    }

    /// Today's most recent sport log, if any. Drives the subtitle swap
    /// and the "edit log" sheet pre-fill. Only meaningful on .sport days
    /// but read defensively (anyone could tap a stale link).
    var todaySportLog: SportLogEntry? {
        sportLogStore.entry(on: Date())
    }

    /// True when memory has a soreness entry stamped today.
    var todaysSorenessLogged: Bool {
        let cal = Calendar.current
        return memoryStore.memory.soreness.contains { cal.isDate($0.date, inSameDayAs: Date()) }
    }

    /// Trailing eyebrow text — the periodization phase. This is the app's
    /// namesake context (off-/pre-/in-season, event prep, maintenance), which
    /// previously surfaced only in Profile and the season editor. Appends
    /// DELOAD for a Recovery-tone week and for a week the arc made lighter
    /// (three build weeks in a row, see PlanArc).
    var phaseEyebrow: String {
        Self.eyebrow(
            seasonLabel: memoryStore.memory.seasonForPlanner.compactLabel,
            sportShortName: memoryStore.memory.primarySport?.shortName,
            showsDeload: planStore.overrides.weekTone == .recovery || planStore.isArcDeloadWeek)
    }

    static func eyebrow(seasonLabel: String, sportShortName: String?, showsDeload: Bool) -> String {
        var s = seasonLabel.uppercased()
        // Identity first: "SKIING · PRE-SEASON" says who is training before
        // what phase they are in (2026-10-13). `shortName` keeps "Skiing /
        // Snowboarding" to one word so the row stays beside the date.
        if let sportShortName {
            s = sportShortName.uppercased() + " · " + s
        }
        if showsDeload { s += " · DELOAD" }
        return s
    }

    /// Days until `peakDate` in a phase that counts down to it (event prep's
    /// peak, or the season opener in off-/pre-season). nil when the phase has
    /// no target, no date is set, or the date has passed. Plan output is
    /// unaffected outside event prep; see `SeasonPhase.countsDownToTarget`.
    private var daysToPeak: Int? {
        guard memoryStore.memory.seasonForPlanner.countsDownToTarget,
              let peak = memoryStore.memory.peakDate else { return nil }
        let cal = Calendar.current
        let days = cal.dateComponents([.day],
                                      from: cal.startOfDay(for: Date()),
                                      to: cal.startOfDay(for: peak)).day ?? 0
        return days >= 0 ? days : nil
    }

    /// Subtitle line. The EX·SETS summary moved here from the eyebrow (which
    /// now carries the phase); non-workout days keep their kind-specific copy.
    /// An event-prep peak countdown appends on any day kind.
    var headerSubtitle: String? {
        var parts: [String] = []
        if effectiveKind.isWorkout, let template {
            parts.append("\(template.exercises.count) ex · \(totalSets) sets")
        } else if !heroSubtitle.isEmpty {
            parts.append(heroSubtitle)
        }
        if let countdown = PlanBlurb.countdown(phase: memoryStore.memory.seasonForPlanner,
                                               daysToTarget: daysToPeak) {
            parts.append(countdown)
        }
        let joined = parts.joined(separator: " · ")
        return joined.isEmpty ? nil : joined
    }

    /// Single source of truth for the small caption rendered under the hero
    /// subtitle. Coach insight wins if present; otherwise we fall back to
    /// the planner's static generatedReason.
    var heroCaption: String? {
        // insightCopy is coach-written (gated on consent + Pro) and always
        // wins. The fallback used to be `todayPlan?.generatedReason`, which
        // PlanStore fills from the generator's provenance string — a machine
        // trace rendered as the most prominent copy on the screen. PlanBlurb
        // writes a sentence from the same facts instead; provenance stays in
        // the data for the coach prompt and the explanation sheet.
        if let insight = insightCopy { return insight }
        guard let day = todayPlan else { return nil }
        return PlanBlurb.sentence(
            kind: day.kind,
            phase: memoryStore.memory.seasonForPlanner,
            // A lift day carries no `sport`; the season it serves is the
            // athlete's primary. Sport days name their own.
            sportLabel: day.sport?.name ?? memoryStore.memory.primarySport?.name,
            weekInPhase: memoryStore.memory.weeksInCurrentPhase
        )
    }

    var daysAgoShort: String {
        guard let prev = previous else { return "-" }
        let days = Calendar.current.dateComponents([.day], from: prev.startTime, to: Date()).day ?? 0
        return "\(days)d ago"
    }

    var lastSessionDetail: String {
        guard let prev = previous else { return "First time, so weights start empty" }
        let stats = computeStats(prev)
        return "\(formatDuration(prev.duration)) · \(stats.doneSets) sets · avg rpe \(stats.avgRpe)"
    }

    func parseRepsLeading(_ s: String?) -> Int? {
        guard let s else { return nil }
        let digits = s.prefix(while: { $0.isNumber })
        return Int(digits)
    }

    // MARK: - Helpers

    private func computeStats(_ session: SavedSession) -> (doneSets: Int, avgRpe: String) {
        var doneSets = 0
        var totalRpe: Double = 0
        var rpeCount = 0
        for ex in session.exercises {
            for s in ex.sets where s.done {
                doneSets += 1
                if !s.rpe.isEmpty, let v = Double(s.rpe), !v.isNaN {
                    totalRpe += v
                    rpeCount += 1
                }
            }
        }
        let avgRpe = rpeCount > 0 ? String(format: "%.1f", totalRpe / Double(rpeCount)) : "-"
        return (doneSets, avgRpe)
    }

    private func formatDuration(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }
}
