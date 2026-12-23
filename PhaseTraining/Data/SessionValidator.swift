// SessionValidator.swift: the hard checks a generated session passes before it
// is shown (PLAN-workout-generator.md, Hard checks). `SlotServing` calls it.
//
// It judges the finished rows and looks every movement up again. It shares no
// code with `SlotFiller`, `SlotSessionFit` or `SlotWeek`'s balancing: where a
// rule is stated in both places, a bug in one shows up as a failure here.

import Foundation

enum SessionValidator {

    /// In the spec's order. The raw value is what a failure is recorded under.
    enum Check: String, CaseIterable {
        case requiredSlots, repeats, order, athlete, recovery
        case prescription, minutes, weeklySets, pushPull
    }

    struct Failure: Equatable {
        let check: Check
        let detail: String
    }

    /// One exercise as it would be shown.
    struct Row: Equatable {
        /// The template slot it stands in.
        let position: Int
        var exerciseId: Int
        var sets: Int
        var reps: ClosedRange<Int>
        var restSeconds: Int
        var rpe: Double
    }

    struct Session {
        let template: SessionTemplate
        /// In the order shown.
        var rows: [Row]
        /// The day before soreness, a time chip, a deload or low energy changed
        /// it (`SlotWeek`'s rows). Nil when nothing did.
        var rested: [Row]?
        let minutes: Int
        var lowEnergy = false
    }

    /// The lift days around the session. Pass a generated day's rested rows,
    /// and a written day's sets from before a deload cut.
    struct Week {
        enum Day {
            case generated([Row])
            case written([GeneratedExercise])
        }
        var otherDays: [Day]
        let emphasis: WeeklySetBands.Emphasis
        let press: SlotWeek.PressRule

        var liftDays: Int { otherDays.count + 1 }
    }

    /// Every failed check, in the spec's order. Empty means the session may be
    /// shown.
    static func failures(_ session: Session, for athlete: AthleteState, in week: Week) -> [Failure] {
        let facts = Facts(session, athlete, week)
        return Check.allCases.flatMap { check in
            facts.problems(check).map { Failure(check: check, detail: $0) }
        }
    }
}

private struct Facts {
    typealias Row = SessionValidator.Row

    let session: SessionValidator.Session
    let athlete: AthleteState
    let week: SessionValidator.Week
    let slots: [Int: SessionTemplate.Slot]
    /// The vetted list entries of each exercise in the session.
    let vetted: [Int: [SlotMovement]]
    let movements: [Int: SetLedger.Movement]
    /// What one hard set of each movement adds per muscle.
    let credits: [Int: [MuscleBucket: Double]]

    init(_ session: SessionValidator.Session, _ athlete: AthleteState, _ week: SessionValidator.Week) {
        (self.session, self.athlete, self.week) = (session, athlete, week)
        slots = Dictionary(session.template.slots.map { ($0.position, $0) }, uniquingKeysWith: { first, _ in first })
        var ids = Set((session.rows + (session.rested ?? [])).map(\.exerciseId))
        vetted = Dictionary(grouping: CoachDatabase.shared.slotMovements().filter { ids.contains($0.exerciseId) },
                            by: \.exerciseId)
        for case .generated(let rows) in week.otherDays { ids.formUnion(rows.map(\.exerciseId)) }
        movements = ids.reduce(into: [:]) { $0[$1] = SetLedger.movement(id: $1) }
        credits = movements.filter { SetLedger.isCounted($0.value) }.mapValues(SetLedger.credit(of:))
    }

    func problems(_ check: SessionValidator.Check) -> [String] {
        switch check {
        case .requiredSlots: return requiredSlots()
        case .repeats:       return repeats()
        case .order:         return order()
        case .athlete:       return athleteLimits()
        case .recovery:      return recovery()
        case .prescription:  return prescription()
        case .minutes:       return minutes()
        case .weeklySets:    return weeklySets()
        case .pushPull:      return pushPull()
        }
    }

    private func name(_ row: Row) -> String {
        vetted[row.exerciseId]?.first?.slug ?? "exercise \(row.exerciseId)"
    }

    private func tier(_ row: Row) -> SlotTier? { slots[row.position]?.tier }

    // MARK: - 1. Required slots

    /// Optional rows are held to the vetted lists too.
    private func requiredSlots() -> [String] {
        var out = session.template.requiredSlots
            .filter { slot in !session.rows.contains { $0.position == slot.position } && !isRuledOut(slot) }
            .map { "slot \($0.position) \($0.kind.rawValue) is empty" }
        var seen: Set<Int> = []
        for row in session.rows {
            guard let slot = slots[row.position] else {
                out.append("\(name(row)) has no slot \(row.position) in \(session.template.id)")
                continue
            }
            if !seen.insert(row.position).inserted { out.append("slot \(row.position) is filled twice") }
            let kinds = Set([slot.kind] + slot.fallbackKinds + CoachDatabase.shared.slotFallbacks(slot.kind))
            if !(vetted[row.exerciseId] ?? []).contains(where: { kinds.contains($0.kind) }) {
                out.append("\(name(row)) is not vetted for \(slot.kind.rawValue)")
            }
        }
        return out
    }

    /// The fewest movements a session shows with a required slot empty.
    private static let fewestMovements = 3

    /// The slot may be empty: every movement the athlete could still do there
    /// is contraindicated, and there is one. Soreness is no excuse.
    private func isRuledOut(_ slot: SessionTemplate.Slot) -> Bool {
        guard session.rows.count >= Self.fewestMovements else { return false }
        let kinds = Set([slot.kind] + slot.fallbackKinds + CoachDatabase.shared.slotFallbacks(slot.kind))
        let listed = CoachDatabase.shared.slotMovements().filter { kinds.contains($0.kind) }
        let required = CoachDatabase.shared.requiredEquipmentSlugs(forExerciseIds: Set(listed.map(\.exerciseId)))
        let shown = Set(session.rows.map(\.exerciseId))
        let doable = listed.filter { movement in
            let title = (CoachDatabase.shared.exercise(id: movement.exerciseId)?.name ?? "").lowercased()
            return !shown.contains(movement.exerciseId)
                && movement.minExperience.seasonRank <= athlete.experience.seasonRank
                && !athlete.dislikedNameKeywords.contains { title.contains($0.lowercased()) }
                && (athlete.availableEquipmentSlugs.isEmpty
                    || (required[movement.exerciseId] ?? []).isSubset(of: athlete.availableEquipmentSlugs))
        }
        return !doable.isEmpty && doable.allSatisfy { athlete.contraindicatedExerciseIDs.contains($0.exerciseId) }
    }

    // MARK: - 2. Repeats

    private func repeats() -> [String] {
        let twice = Dictionary(grouping: session.rows, by: \.exerciseId).values
            .filter { $0.count > 1 }.map { "\(name($0[0])) appears \($0.count) times" }
        let heavy = [SlotKind.hinge, .squat].compactMap { kind -> String? in
            let rows = session.rows.filter { isHeavy($0, kind) }
            return rows.count > 1 ? "two heavy \(kind.rawValue)s: \(rows.map(name).joined(separator: ", "))" : nil
        }
        return twice.sorted() + heavy
    }

    /// A lead lift is heavy wherever it stands. A main one is heavy in a lead
    /// or main slot, and light work in an accessory one.
    private func isHeavy(_ row: Row, _ kind: SlotKind) -> Bool {
        (vetted[row.exerciseId] ?? []).contains {
            $0.kind == kind && ($0.tier == .lead || ($0.tier == .main && tier(row) != .accessory))
        }
    }

    // MARK: - 3. Order

    /// Lead, main, accessory, with core and carries last. No template holds a
    /// power slot yet.
    private func order() -> [String] {
        func rank(_ row: Row) -> Int {
            let kinds = (vetted[row.exerciseId] ?? []).map(\.kind)
            if !kinds.isEmpty, kinds.allSatisfy({ $0 == .core || $0 == .carry }) { return 3 }
            switch tier(row) {
            case .lead:            return 0
            case .main:            return 1
            case .accessory, nil:  return 2
            }
        }
        return zip(session.rows, session.rows.dropFirst()).filter { rank($1) < rank($0) }
            .map { "\(name($1)) comes after \(name($0))" }
    }

    // MARK: - 4. The athlete's limits

    private func athleteLimits() -> [String] {
        let required = CoachDatabase.shared.requiredEquipmentSlugs(forExerciseIds: Set(session.rows.map(\.exerciseId)))
        return session.rows.flatMap { row -> [String] in
            var out: [String] = []
            let title = (CoachDatabase.shared.exercise(id: row.exerciseId)?.name ?? "").lowercased()
            if athlete.contraindicatedExerciseIDs.contains(row.exerciseId) { out.append("contraindicated") }
            if athlete.dislikedNameKeywords.contains(where: { title.contains($0.lowercased()) }) { out.append("disliked") }
            // An empty set is a full gym.
            let missing = (required[row.exerciseId] ?? []).subtracting(athlete.availableEquipmentSlugs)
            if !athlete.availableEquipmentSlugs.isEmpty, !missing.isEmpty {
                out.append("needs \(missing.sorted().joined(separator: ", "))")
            }
            if let entries = vetted[row.exerciseId],
               entries.allSatisfy({ $0.minExperience.seasonRank > athlete.experience.seasonRank }) {
                out.append("too advanced")
            }
            return out.map { "\(name(row)): \($0)" }
        }
    }

    // MARK: - 5. Recovery

    /// An exercise with no prime mover tagged counts for every muscle it has.
    private func recovery() -> [String] {
        session.rows.compactMap { row in
            let muscles = movements[row.exerciseId]?.muscles ?? []
            let primary = muscles.filter { $0.role == "primary" }
            let blocked = (primary.isEmpty ? muscles : primary)
                .compactMap { MuscleBucket.bucket(forSlug: $0.slug)?.rawValue }
                .filter(athlete.blockedBuckets.contains)
            return blocked.isEmpty ? nil : "\(name(row)) trains blocked \(Set(blocked).sorted().joined(separator: ", "))"
        }
    }

    // MARK: - 6. Prescription

    /// The fewest sets of a normal day. A deload and low energy go to one.
    private static let fewestSets = 2

    private func prescription() -> [String] {
        let isDeload = SportSeasonGenerator.cycleStatus(athlete).state == .deload
        let fewest = isDeload || session.lowEnergy ? 1 : Self.fewestSets
        return session.rows.flatMap { row -> [String] in
            guard let slot = slots[row.position] else { return [] }
            var out: [String] = []
            // The week's balance adds sets up to these.
            let most = max(slot.sets, slot.tier == .accessory ? 4 : 5)
            if row.sets < fewest || row.sets > most { out.append("\(row.sets) sets, allowed \(fewest) to \(most)") }
            if row.reps.lowerBound < slot.reps.lowerBound || row.reps.upperBound > slot.reps.upperBound {
                out.append("\(row.reps) reps, allowed \(slot.reps)")
            }
            if row.restSeconds != slot.restSeconds { out.append("\(row.restSeconds) s rest, allowed \(slot.restSeconds)") }
            return out.map { "\(name(row)): \($0)" }
        }
    }

    // MARK: - 7. Minutes

    /// 3 s a rep at the top of the range, 15 s to set up, then the rest.
    private func minutes() -> [String] {
        let seconds = session.rows.reduce(0) { $0 + $1.sets * (3 * $1.reps.upperBound + 15 + $1.restSeconds) }
        return seconds > session.minutes * 60 ? ["\(seconds / 60) min in a \(session.minutes) min session"] : []
    }

    // MARK: - 8. Weekly sets

    /// What each set of a row adds to the week.
    private func credit(_ row: Row, _ bucket: MuscleBucket) -> Double {
        row.rpe >= SetLedger.minimumRPE ? credits[row.exerciseId]?[bucket] ?? 0 : 0
    }

    private func total(_ rows: [Row], _ bucket: MuscleBucket) -> Double {
        rows.reduce(0) { $0 + credit($1, bucket) * Double($1.sets) }
    }

    private var otherGenerated: [Row] {
        week.otherDays.flatMap { day -> [Row] in if case .generated(let rows) = day { return rows } else { return [] } }
    }

    private var otherWritten: [GeneratedExercise] {
        week.otherDays.flatMap { day -> [GeneratedExercise] in
            if case .written(let rows) = day { return rows } else { return [] }
        }
    }

    /// A muscle this session trains is over its ceiling, except where cutting
    /// the session could not settle it:
    /// - A written day shares the week. Written sets alone can pass a ceiling,
    ///   so only an accessory row over the fewest sets fails.
    /// - A required slot refilled for soreness holds it over. A lead keeps its
    ///   sets, and any other counts at the fewest.
    private func weeklySets() -> [String] {
        let written = SetLedger.planned(rows: otherWritten)
        let hasWrittenDay = week.otherDays.contains { if case .written = $0 { return true } else { return false } }
        let restedIds = Dictionary((session.rested ?? []).map { ($0.position, $0.exerciseId) },
                                   uniquingKeysWith: { first, _ in first })
        func isRefilled(_ row: Row) -> Bool { restedIds[row.position].map { $0 != row.exerciseId } ?? false }

        return MuscleBucket.allCases.compactMap { bucket in
            let training = session.rows.filter { credit($0, bucket) > 0 }
            let ceiling = WeeklySetBands.band(bucket, week.emphasis, experience: athlete.experience,
                                              liftDays: week.liftDays).upperBound
            func isOver(_ sets: Double) -> Bool { sets > ceiling + 1e-9 }
            let others = written.sets(bucket) + total(otherGenerated, bucket)
            let sum = others + total(session.rows, bucket)
            guard !training.isEmpty, isOver(sum) else { return nil }

            func canGive(_ row: Row) -> Bool { tier(row) == .accessory && row.sets > Self.fewestSets }
            if hasWrittenDay, !training.contains(where: canGive) { return nil }

            let kept = others + total(session.rows.filter { !isRefilled($0) }, bucket)
            let forced = session.rows.filter { isRefilled($0) && slots[$0.position]?.isRequired == true }.map { row in
                var row = row
                if tier(row) != .lead { row.sets = min(row.sets, Self.fewestSets) }
                return row
            }
            if !isOver(kept), isOver(kept + total(forced, bucket)),
               !training.contains(where: { isRefilled($0) && canGive($0) }) { return nil }
            return "\(bucket.rawValue) at \(sum) sets, ceiling \(ceiling)"
        }
    }

    // MARK: - 9. Push to pull

    /// Read on the rested week. A sore chest or a deload may cost the day its
    /// presses, and a written routine could not put them back.
    ///
    /// Written days alone can press more than they pull. No generated day can
    /// take those presses back, so a session fails there only when it presses
    /// more than it pulls itself.
    private func pushPull() -> [String] {
        let own = session.rested ?? session.rows
        func written(_ group: SetLedger.PatternGroup) -> Int {
            WorkoutGenerator.patternSets(otherWritten, group.patterns)
        }
        func sets(_ rows: [Row], _ group: SetLedger.PatternGroup) -> Int {
            rows.filter { !(movements[$0.exerciseId]?.patterns ?? []).isDisjoint(with: group.patterns) }
                .reduce(0) { $0 + $1.sets }
        }
        let push = sets(own + otherGenerated, .push) + written(.push)
        let pull = sets(own + otherGenerated, .pull) + written(.pull)
        switch week.press {
        case .none:
            return []
        case .atLeast(let floor):
            return push < floor ? ["\(push) push sets, floor \(floor)"] : []
        case .matchesPulling:
            guard pull > 0, push > pull || 2 * push < pull else { return [] }
            if push > pull, written(.push) > written(.pull), sets(own, .push) <= sets(own, .pull) { return [] }
            return ["\(push) push sets to \(pull) pull, allowed half to all"]
        }
    }
}

extension SessionValidator.Row {
    /// A generated row with its slot's reps and rest.
    init(_ row: SlotSessionFit.Row) {
        let slot = row.result.slot
        self.init(position: slot.position, exerciseId: row.result.movement?.exerciseId ?? 0, sets: row.sets,
                  reps: slot.reps, restSeconds: slot.restSeconds, rpe: row.rpe)
    }
}
