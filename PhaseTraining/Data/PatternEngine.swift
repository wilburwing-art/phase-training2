// PatternEngine.swift — A4 of PLAN-predictive-recommendations.md.
//
// The first reader of the behavior the app records: DayOutcome (A2),
// ExploreSession (A3), and the abandonment log. It turns repeated behavior
// into at most three suggestions for the weekly check-in, each with its
// evidence and one concrete action. The app asks and the user decides;
// nothing here changes anything on its own.
//
// Rules are elimination-style counts over a 28-day window, learnable from a
// handful of events. Per-user volume is a few sessions a week, which is far
// too little for weights (see the scorer-outcome-feedback-loop skill).
//
// Pure: every input is passed in, `now` included. PlanStore+Suggestions
// gathers the inputs and performs accepted actions.

import Foundation

enum SuggestionRule: String, Codable, CaseIterable {
    /// Sessions keep overrunning the declared length, or get stopped for time.
    case sessionLength
    /// The same planned exercise keeps getting dropped.
    case droppedExercise
    /// The same bundled routine keeps getting opened and is not saved.
    case viewedRoutine
    /// Workouts keep getting stopped because equipment was not there.
    case equipmentUnavailable
    /// The same saved workout keeps replacing the planned session.
    case switchedRoutine
}

enum SuggestionAction: Codable, Hashable {
    /// Set `TrainingMemory.sessionMinutes`.
    case setSessionMinutes(Int)
    /// Set the exercise's affinity to the sink threshold (A1): the engine stops
    /// picking it but still covers a demand only it serves. Reversible.
    case sinkExercise(name: String)
    /// Copy a bundled coach.db routine into the user's saved workouts.
    case saveRoutine(routineId: Int, name: String)
    /// Open the saved equipment for review. Writes nothing: the user edits
    /// the list in `EquipmentEditorSheet`, so no workout is changed here.
    case reviewEquipment
    /// Put a saved workout first in Today's wheel and the override sheet.
    /// Writes no workout: the accepted decision is the pin
    /// (`PatternEngine.pinnedRoutineIds`).
    case pinRoutine(id: String, name: String)
}

struct Suggestion: Identifiable, Hashable {
    /// `rule:subject`, stable across runs so a decision sticks to it.
    var id: String
    var rule: SuggestionRule
    var title: String
    /// One line of evidence: counts and the window.
    var evidence: String
    var acceptLabel: String
    var action: SuggestionAction
    /// Dates of the events that qualified it, newest first.
    var eventDates: [Date]
}

struct SuggestionDecision: Codable, Hashable {
    var suggestionId: String
    var accepted: Bool
    var at: Date

    /// 26 weeks, the same window as weeklyCheckIns. An accepted
    /// `droppedExercise:` stop outlives the window while its exercise is
    /// still sunk in `affinities`: it is the row
    /// `PatternEngine.stoppedExercises` lists for undo. An accepted
    /// `switchedRoutine:` pin also outlives it, but only while it is the newest
    /// `switchedRoutine:` decision for its workout: the decision is the pin's
    /// only record, and an older accept followed by an unpin falls to the
    /// window rule so pruning the unpin later cannot bring the pin back. When
    /// `savedRoutineIds` is non-nil, every `switchedRoutine:` decision for a
    /// workout that is no longer saved is dropped; nil means unknown and keeps
    /// the existence check out of it.
    static func prune(_ decisions: [SuggestionDecision],
                      affinities: [String: Int] = [:],
                      savedRoutineIds: Set<String>? = nil,
                      now: Date = Date()) -> [SuggestionDecision] {
        let cutoff = now.addingTimeInterval(-26 * 7 * 86_400)
        let prefix = "\(SuggestionRule.droppedExercise.rawValue):"
        let pinPrefix = "\(SuggestionRule.switchedRoutine.rawValue):"
        let folded = AthleteState.lowercasedAffinities(affinities)
        var newestSwitch: [String: Date] = [:]
        for d in decisions where d.suggestionId.hasPrefix(pinPrefix) {
            if let seen = newestSwitch[d.suggestionId], seen >= d.at { continue }
            newestSwitch[d.suggestionId] = d.at
        }
        return decisions.filter { d in
            if d.suggestionId.hasPrefix(pinPrefix), let saved = savedRoutineIds,
               !saved.contains(String(d.suggestionId.dropFirst(pinPrefix.count))) {
                return false
            }
            if d.at >= cutoff { return true }
            if d.accepted, d.suggestionId.hasPrefix(pinPrefix) {
                return newestSwitch[d.suggestionId] == d.at
            }
            guard d.accepted, d.suggestionId.hasPrefix(prefix) else { return false }
            let subject = String(d.suggestionId.dropFirst(prefix.count))
            guard let score = folded[subject] else { return false }
            return score <= AthleteState.affinitySinkThreshold
        }
    }
}

struct StoppedExercise: Hashable {
    var name: String
    var stoppedAt: Date
}

enum PatternEngine {

    /// Exercises the user stopped from a weekly check-in and that are still
    /// sunk. Newest stop first.
    static func stoppedExercises(decisions: [SuggestionDecision],
                                 affinities: [String: Int]) -> [StoppedExercise] {
        let prefix = "\(SuggestionRule.droppedExercise.rawValue):"
        var newest: [String: Date] = [:]
        for d in decisions where d.accepted && d.suggestionId.hasPrefix(prefix) {
            let subject = String(d.suggestionId.dropFirst(prefix.count))
            if let seen = newest[subject], seen >= d.at { continue }
            newest[subject] = d.at
        }
        let folded = AthleteState.lowercasedAffinities(affinities)
        return newest
            .filter { (folded[$0.key] ?? 0) <= AthleteState.affinitySinkThreshold }
            .map { subject, at in
                let raw = affinities.keys.first { $0.lowercased() == subject }
                return StoppedExercise(name: raw ?? subject, stoppedAt: at)
            }
            .sorted { $0.stoppedAt != $1.stoppedAt ? $0.stoppedAt > $1.stoppedAt : $0.name < $1.name }
    }

    static let windowDays = 28
    static let maxSuggestions = 3
    /// A dismissed suggestion stays quiet this long.
    static let dismissCooldownDays = 56

    // Thresholds, named so tests and copy agree.
    static let overrunMinutes = 15
    static let overrunSessionsNeeded = 3
    static let overrunLookback = 5
    static let timeOutAbandonsNeeded = 2
    static let equipmentAbandonsNeeded = 2
    static let dropsNeeded = 3
    static let routineVisitsNeeded = 3
    static let switchesNeeded = 3

    struct Inputs {
        var outcomes: [DayOutcome]
        var abandoned: [AbandonedWorkoutEntry]
        var explore: [ExploreSession]
        var sessionMinutes: Int
        var affinities: [String: Int]
        var savedRoutineNames: Set<String>
        /// Saved workouts, id to name. Only these count as switch targets:
        /// sample and showcase stops are demos.
        var savedRoutines: [String: String] = [:]
        var decisions: [SuggestionDecision]
    }

    static func suggestions(_ input: Inputs, now: Date = Date()) -> [Suggestion] {
        let cutoff = now.addingTimeInterval(-Double(windowDays) * 86_400)
        var out: [Suggestion] = []

        // Each candidate carries a qualifier over its own events so an
        // accepted suggestion can be re-tested on events after the accept.
        for (candidate, qualifies) in sessionLengthCandidates(input, cutoff: cutoff)
            + equipmentCandidates(input, cutoff: cutoff)
            + droppedCandidates(input, cutoff: cutoff)
            + routineCandidates(input, cutoff: cutoff)
            + switchedCandidates(input, cutoff: cutoff) {
            guard allowed(candidate, qualifies: qualifies, decisions: input.decisions, now: now) else { continue }
            out.append(candidate)
            if out.count == maxSuggestions { break }
        }
        return out
    }

    // MARK: - Decisions

    private static func allowed(_ s: Suggestion, qualifies: ([Date]) -> Bool,
                                decisions: [SuggestionDecision], now: Date) -> Bool {
        guard let last = decisions.filter({ $0.suggestionId == s.id }).max(by: { $0.at < $1.at })
        else { return true }
        if last.accepted {
            // Only back if the evidence rebuilt from events after the accept.
            return qualifies(s.eventDates.filter { $0 > last.at })
        }
        return now.timeIntervalSince(last.at) > Double(dismissCooldownDays) * 86_400
    }

    typealias Candidate = (Suggestion, ([Date]) -> Bool)

    // MARK: - Rule: sessions run long

    private static func sessionLengthCandidates(_ input: Inputs, cutoff: Date) -> [Candidate] {
        let target = input.sessionMinutes
        guard target > 0 else { return [] }

        let finished = input.outcomes
            // Only sessions the planner sized. A switched or unplanned day ran
            // the user's own workout, so its length says nothing about ours.
            .filter { $0.date >= cutoff && ($0.kind == .asPlanned || $0.kind == .modified) }
            .sorted { $0.date > $1.date }
            .prefix(overrunLookback)
        let overruns = finished.filter { $0.durationMinutes >= ($0.targetMinutes ?? target) + overrunMinutes }

        let timeOuts = input.abandoned
            .filter { $0.date >= cutoff && $0.reason == .timeOut }
            .sorted { $0.date > $1.date }

        let byOverrun = overruns.count >= overrunSessionsNeeded
        let byTimeOut = timeOuts.count >= timeOutAbandonsNeeded
        guard byOverrun || byTimeOut else { return [] }

        let suggested: Int
        let evidence: String
        let dates: [Date]
        if byOverrun {
            // Keep the user's real time: plan sessions whose real duration
            // lands near the stated length, scaling by the observed overrun.
            let median = medianMinutes(overruns.map(\.durationMinutes))
            suggested = roundTo5(Double(target) * Double(target) / Double(max(median, 1)))
            evidence = "\(overruns.count) of your last \(finished.count) sessions ran long, typically \(median - target) minutes past \(target)."
            dates = overruns.map(\.date)
        } else {
            suggested = roundTo5(Double(target - 10))
            evidence = "\(timeOuts.count) workouts in the last 4 weeks stopped because time ran out."
            dates = timeOuts.map(\.date)
        }
        let minutes = min(max(suggested, 20), target - 5)
        guard minutes < target else { return [] }

        let s = Suggestion(
            // No subject: one session-length question at a time. The id must
            // not include the target, or accepting would mint a new id and the
            // same old sessions would re-fire it against the new length.
            id: SuggestionRule.sessionLength.rawValue,
            rule: .sessionLength,
            title: "Your workouts don't fit in \(target) minutes.",
            evidence: evidence,
            acceptLabel: "Plan \(minutes)-minute sessions",
            action: .setSessionMinutes(minutes),
            eventDates: dates)
        let needed = byOverrun ? overrunSessionsNeeded : timeOutAbandonsNeeded
        return [(s, { $0.count >= needed })]
    }

    // MARK: - Rule: equipment keeps not being there

    private static func equipmentCandidates(_ input: Inputs, cutoff: Date) -> [Candidate] {
        let stops = input.abandoned
            .filter { $0.date >= cutoff && $0.reason == .equipmentUnavailable }
            .sorted { $0.date > $1.date }
        guard stops.count >= equipmentAbandonsNeeded else { return [] }
        let s = Suggestion(
            // No subject: the saved equipment is one list.
            id: SuggestionRule.equipmentUnavailable.rawValue,
            rule: .equipmentUnavailable,
            title: "Your plan keeps asking for equipment you don't have.",
            evidence: "\(stops.count) workouts in the last 4 weeks stopped because equipment was unavailable.",
            acceptLabel: "Review my equipment",
            action: .reviewEquipment,
            eventDates: stops.map(\.date))
        return [(s, { $0.count >= equipmentAbandonsNeeded })]
    }

    // MARK: - Rule: a planned exercise keeps getting dropped

    private static func droppedCandidates(_ input: Inputs, cutoff: Date) -> [Candidate] {
        // Abandoned sessions drop everything after the stop, which says
        // nothing about any one exercise.
        var byName: [String: (display: String, dates: [Date])] = [:]
        for o in input.outcomes where o.date >= cutoff && o.kind != .abandoned {
            for name in Set(o.dropped.map { $0.lowercased() }) {
                let display = o.dropped.first { $0.lowercased() == name } ?? name
                byName[name, default: (display, [])].dates.append(o.date)
            }
        }
        let sink = AthleteState.affinitySinkThreshold
        let folded = AthleteState.lowercasedAffinities(input.affinities)
        return byName
            .filter { $0.value.dates.count >= dropsNeeded && (folded[$0.key] ?? 0) > sink }
            .sorted { $0.value.dates.count != $1.value.dates.count
                ? $0.value.dates.count > $1.value.dates.count : $0.key < $1.key }
            .map { key, value in
                let s = Suggestion(
                    id: "\(SuggestionRule.droppedExercise.rawValue):\(key)",
                    rule: .droppedExercise,
                    title: "You keep skipping \(value.display).",
                    evidence: "Dropped from \(value.dates.count) planned sessions in the last 4 weeks.",
                    acceptLabel: "Stop planning it",
                    action: .sinkExercise(name: value.display),
                    eventDates: value.dates.sorted(by: >))
                return (s, { $0.count >= dropsNeeded })
            }
    }

    // MARK: - Rule: a routine keeps getting opened

    private static func routineCandidates(_ input: Inputs, cutoff: Date) -> [Candidate] {
        var visits: [Int: (name: String, dates: [Date])] = [:]
        for session in input.explore where session.startedAt >= cutoff {
            // Count visits, not taps: opening one routine twice in a visit is one look.
            var seen = Set<Int>()
            for open in session.opens where open.kind == .routine {
                guard let id = Int(open.id), seen.insert(id).inserted else { continue }
                visits[id, default: (open.name, [])].dates.append(session.startedAt)
            }
        }
        let saved = Set(input.savedRoutineNames.map { $0.lowercased() })
        return visits
            .filter { $0.value.dates.count >= routineVisitsNeeded && !saved.contains($0.value.name.lowercased()) }
            .sorted { $0.value.dates.count != $1.value.dates.count
                ? $0.value.dates.count > $1.value.dates.count : $0.key < $1.key }
            .map { id, value in
                let s = Suggestion(
                    id: "\(SuggestionRule.viewedRoutine.rawValue):\(id)",
                    rule: .viewedRoutine,
                    title: "You keep coming back to \(value.name).",
                    evidence: "Opened on \(value.dates.count) separate visits in the last 4 weeks.",
                    acceptLabel: "Save to my workouts",
                    action: .saveRoutine(routineId: id, name: value.name),
                    eventDates: value.dates.sorted(by: >))
                return (s, { $0.count >= routineVisitsNeeded })
            }
    }

    // MARK: - Rule: the same saved workout keeps replacing the plan

    private static func switchedCandidates(_ input: Inputs, cutoff: Date) -> [Candidate] {
        // Trained switches only: a stop scrolled to and never logged leaves no outcome.
        let pinned = Set(pinnedRoutineIds(decisions: input.decisions))
        var sessions: [String: [TimeInterval: Date]] = [:]
        for o in input.outcomes where o.date >= cutoff && o.kind == .switched {
            guard let id = o.switchedRoutineId, input.savedRoutines[id] != nil,
                  !pinned.contains(id) else { continue }
            sessions[id, default: [:]][o.sessionId] = o.date
        }
        return sessions
            .filter { $0.value.count >= switchesNeeded }
            .sorted { $0.value.count != $1.value.count
                ? $0.value.count > $1.value.count : $0.key < $1.key }
            .compactMap { id, bySession in
                guard let name = input.savedRoutines[id] else { return nil }
                let s = Suggestion(
                    id: "\(SuggestionRule.switchedRoutine.rawValue):\(id)",
                    rule: .switchedRoutine,
                    title: "You keep switching to \(name).",
                    evidence: "Picked over the planned session \(bySession.count) times in the last 4 weeks.",
                    acceptLabel: "Put it first in my workouts",
                    action: .pinRoutine(id: id, name: name),
                    eventDates: bySession.values.sorted(by: >))
                return (s, { $0.count >= switchesNeeded })
            }
    }

    // MARK: - Pinned saved workouts

    /// Saved workouts whose newest `switchedRoutine:` decision is an accept,
    /// with the accept date, newest accept first. A later dismissal is an
    /// unpin.
    static func pinnedRoutines(decisions: [SuggestionDecision]) -> [(id: String, pinnedAt: Date)] {
        let prefix = "\(SuggestionRule.switchedRoutine.rawValue):"
        var newest: [String: SuggestionDecision] = [:]
        for d in decisions where d.suggestionId.hasPrefix(prefix) {
            let id = String(d.suggestionId.dropFirst(prefix.count))
            if let seen = newest[id], seen.at >= d.at { continue }
            newest[id] = d
        }
        return newest
            .filter { $0.value.accepted }
            .map { (id: $0.key, pinnedAt: $0.value.at) }
            .sorted { $0.pinnedAt != $1.pinnedAt ? $0.pinnedAt > $1.pinnedAt : $0.id < $1.id }
    }

    /// Saved-workout ids that are pinned, newest accept first.
    static func pinnedRoutineIds(decisions: [SuggestionDecision]) -> [String] {
        pinnedRoutines(decisions: decisions).map(\.id)
    }

    /// Pinned saved workouts first in pin order (only those still saved),
    /// then the rest newest first.
    static func rankedSavedRoutines(_ routines: [CustomRoutine],
                                    decisions: [SuggestionDecision]) -> [CustomRoutine] {
        let byId = Dictionary(routines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pinned = pinnedRoutineIds(decisions: decisions).compactMap { byId[$0] }
        let pinnedIds = Set(pinned.map(\.id))
        let rest = routines
            .filter { !pinnedIds.contains($0.id) }
            .sorted { $0.createdAt > $1.createdAt }
        return pinned + rest
    }

    // MARK: - Helpers

    static func medianMinutes(_ values: [Int]) -> Int {
        let s = values.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    static func roundTo5(_ v: Double) -> Int { Int((v / 5).rounded()) * 5 }
}
