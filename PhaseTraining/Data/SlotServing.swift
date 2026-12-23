// SlotServing.swift: serves a lift day from a session template, or from a
// written routine when the generated session fails (PLAN-workout-generator.md,
// Pipeline steps 2 to 6). Off until the owner's blind review passes.
//
// The whole week is planned rested first, the same way whichever day asks, so
// every day of a week is balanced against the same neighbours. The day asked
// for is then changed for its soreness, energy and minutes, and checked.

import Foundation

enum SlotServing {

    /// Development switch. A release build has no way to turn it on.
    static let enabledKey = "slot_generator_enabled"

    static var isEnabled: Bool {
        if let override { return override }
        #if DEBUG
        return underTests ? false : UserDefaults.standard.bool(forKey: enabledKey)
        #else
        return false
        #endif
    }

    /// In-memory switch for tests, which ignore the saved key.
    static var override: Bool?

    private static let underTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Opens the provenance of a written routine served on a complement day.
    static let writtenComplementProvenance = "Authored program · complement"

    /// The day asked for and what the week around it is built from.
    struct Request {
        let liftIndex: Int
        let totalLifts: Int
        let memory: TrainingMemory
        let profile: DemographicProfile
        let context: GeneratorContext
        /// The day's recovery, with its time chip and energy answer.
        let recovery: RecoveryStatus
        /// The same as a written day reads it (`MuscleRecovery.writtenDayStatus`).
        let writtenRecovery: RecoveryStatus
        /// Carries `recovery`.
        let athlete: AthleteState
        /// The coach's changes and the week's tone.
        let strategy: GeneratorStrategy
        /// Builds the day for this focus, in place of its own part in the week.
        var picked: ComplementFocus? = nil
        /// The sport session at a lift index: rested, before any cut.
        let sportDay: (Int) -> GeneratedWorkout
    }

    /// The workout for the day, or nil for a sport session, which keeps its own
    /// path.
    static func workout(_ request: Request) -> GeneratedWorkout? {
        Server(request)?.serve()
    }
}

private struct Server {

    /// What a day that is not a sport session is built from.
    struct Plan {
        /// Nil for an endurance focus, which has only written circuits.
        var template: SessionTemplate?
        /// What it changes to when an injury empties too much of it.
        var withCore: SessionTemplate?
        var easing: SessionTemplate?
        var pressing: SessionTemplate?
        var repeatNumber = 1
    }

    enum Day {
        case sport(GeneratedWorkout)
        case generated(Plan)
        /// A written routine in the plan's place, nil when none fits, and the
        /// checks the generated session failed.
        case written(GeneratedWorkout?, Plan, [SessionValidator.Check])
    }

    let request: SlotServing.Request
    let index: Int
    /// A sport's complement day, as opposed to a week with no sport.
    let isComplement: Bool
    let emphasis: WeeklySetBands.Emphasis
    var press: SlotWeek.PressRule
    /// What the validator holds the week to. In season and in maintenance the
    /// wall carries a climber's pulling, which lift sets do not count, so the
    /// week is still balanced toward the rule and not failed on it. The same
    /// goes for a week whose press slots an injury empties.
    var judgedPress: SlotWeek.PressRule
    let athlete: AthleteState
    let rested: AthleteState
    var days: [Day]

    init?(_ request: SlotServing.Request) {
        let memory = request.memory
        let total = max(1, request.totalLifts)
        let index = ((request.liftIndex % total) + total) % total
        let slug = memory.primarySport?.slug ?? AuthoredRoutineSelector.genericBaseSlug
        let hasSport = slug != AuthoredRoutineSelector.genericBaseSlug
        let season = memory.seasonForPlanner
        let family = SessionMix.family(forSport: slug)
        let objective = TemplateObjective(focus: memory.currentFocus)
        let wallSeason = family == .upperDominant && (season == .inSeason || season == .maintenance)

        func template(_ id: String) -> SessionTemplate? { Self.template(id, for: request) }
        /// Nil for a sport session.
        func plan(_ day: Int) -> Plan? {
            guard hasSport else {
                return Plan(template: SplitPlan.templateId(daysPerWeek: total, focus: memory.currentFocus,
                                                           liftIndex: day).flatMap(template))
            }
            guard case .complement(let slot) = SessionMix.role(liftIndex: day, totalLifts: total,
                                                               phase: season, family: family) else { return nil }
            guard objective != nil else { return Plan(template: nil) }
            return Plan(template: template(slot.focus.templateId),
                        withCore: slot.focus.withCore.flatMap { template($0.templateId) },
                        easing: wallSeason ? nil : slot.focus.easingPressing.flatMap { template($0.templateId) },
                        pressing: wallSeason ? nil : slot.focus.addingPressing.flatMap { template($0.templateId) },
                        repeatNumber: slot.repeatNumber)
        }

        guard plan(index) != nil || request.picked != nil else { return nil }
        self.request = request
        self.index = index
        isComplement = hasSport
        emphasis = hasSport ? .general : objective.map(WeeklySetBands.Emphasis.init) ?? .general
        press = hasSport ? .init(family: family, liftDays: total, equipment: request.profile.allowedEquipmentSlugs) : .none
        judgedPress = press == .matchesPulling && wallSeason ? .none : press
        var athlete = request.athlete
        // Each day of the week reads its own (`SlotWeek.build(servedBefore:)`).
        athlete.weekBeforeMovementIDs = []
        self.athlete = athlete
        athlete.blockedBuckets = []
        athlete.easedBuckets = []
        rested = athlete
        let plans = (0..<total).map(plan)
        days = plans.indices.map { day in plans[day].map { .generated($0) } ?? .sport(request.sportDay(day)) }

        let presses = plans.compactMap { $0 }.flatMap { [$0.template, $0.easing, $0.pressing].compactMap { $0 } }
            .flatMap { template in
                template.slots.filter { [.horizontalPush, .inclinePush, .verticalPush].contains($0.kind) }
                    .map { SlotFiller.context($0, template) }
            }
        let emptied = presses.filter { SlotFiller.isEmptiedByInjury($0, for: rested) }
        if !emptied.isEmpty {
            judgedPress = .none
            // Nothing left to press with, so no change of day can help.
            if emptied.count == presses.count { press = .none }
        }
    }

    private static func template(_ id: String, for request: SlotServing.Request) -> SessionTemplate? {
        CoachDatabase.shared.sessionTemplate(id: id)?
            .adjusted(experience: request.athlete.experience, age: request.athlete.age)
    }

    // MARK: - The day asked for

    func serve() -> GeneratedWorkout {
        request.picked.map { picking($0).serveDay() } ?? serveDay()
    }

    /// The week as it is served without the pick, with the day replaced by the
    /// picked focus. The other days are fixed: nothing rebuilds them for it. A
    /// pick outranks the week's push to pull balance.
    private func picking(_ focus: ComplementFocus) -> Server {
        let (settled, outcomes) = settledWeek()
        var server = self
        server.press = .none
        server.judgedPress = .none
        server.days = settled.indices.map { day in
            if day == index { return .generated(Plan(template: Self.template(focus.templateId, for: request))) }
            guard case .generated(let plan) = settled[day], case .built(let template, let rows) = outcomes[day]
            else { return settled[day] }
            return .sport(generated(rows, from: rows, template: template, plan: plan))
        }
        return server
    }

    private func serveDay() -> GeneratedWorkout {
        let (days, outcomes) = settledWeek()
        switch days[index] {
        case .sport(let workout):
            return workout
        case .written(let restedDay, let plan, let checks):
            return written(plan, checks, in: days, keeping: restedDay?.authoredRoutineId)
        case .generated(let plan):
            guard case .built(let template, let balanced) = outcomes[index] else {
                return written(plan, [.requiredSlots], in: days)
            }
            let week = slotDays(days)
            let built = SlotSessionDay.build(
                template, for: athlete, minutes: minutes, lowEnergy: request.recovery.lowEnergy, balanced: balanced,
                room: SlotWeek.room(on: index, of: week, balanced: outcomes, for: rested, emphasis: emphasis),
                strategy: request.strategy)
            guard case .built(let rows) = built else { return written(plan, [.requiredSlots], in: days) }
            let session = SessionValidator.Session(
                template: template, rows: rows.map(SessionValidator.Row.init),
                rested: rows == balanced ? nil : balanced.map(SessionValidator.Row.init),
                minutes: minutes, lowEnergy: request.recovery.lowEnergy)
            let failed = checks(session, for: athlete, on: index, days, outcomes)
            return failed.isEmpty ? generated(rows, from: balanced, template: template, plan: plan)
                : written(plan, failed, in: days)
        }
    }

    private var usualMinutes: Int { request.memory.sessionMinutes }
    private var minutes: Int { request.recovery.timeBudget ?? usualMinutes }

    // MARK: - The rested week

    /// The week with every generated day passing its checks while nothing is
    /// sore. A day an injury leaves too short changes to its core version once.
    /// A day that still fails is served written, and the week is balanced again
    /// around it: all unfillable days at once, then one failed check at a time,
    /// since moving one day can settle another.
    ///
    /// A deload keeps last week's sets where it repeats a session. When this
    /// week's written days leave no room for them, the week is balanced afresh.
    private func settledWeek() -> ([Day], [SlotWeek.Outcome]) {
        var days = days
        var setsBefore = request.context.weekBeforeLiftSets
        for day in days.indices {
            if case .generated(let plan) = days[day], plan.template == nil {
                days[day] = .written(restedRoutine(plan, in: days, on: day), plan, [])
            }
        }
        while true {
            let outcomes = SlotWeek.build(slotDays(days), for: rested, minutes: usualMinutes, emphasis: emphasis,
                                          press: press, servedBefore: request.context.weekBeforeLiftIds, setsBefore: setsBefore,
                                          strategy: request.strategy)
            func replace(_ day: Int, _ checks: [SessionValidator.Check], isInjury: Bool) {
                guard case .generated(var plan) = days[day] else { return }
                if isInjury, let withCore = plan.withCore {
                    (plan.template, plan.withCore) = (withCore, nil)
                    days[day] = .generated(plan)
                    return
                }
                days[day] = .written(restedRoutine(plan, in: days, on: day), plan, checks)
            }
            let empty = outcomes.indices.filter { if case .failed = outcomes[$0] { return true } else { return false } }
            guard empty.isEmpty else {
                for day in empty { replace(day, [.requiredSlots], isInjury: isInjury(outcomes[day], on: days[day])) }
                continue
            }
            let failing = outcomes.indices.lazy.compactMap { day -> (Int, [SessionValidator.Check])? in
                guard case .built(let template, let rows) = outcomes[day] else { return nil }
                let session = SessionValidator.Session(template: template, rows: rows.map(SessionValidator.Row.init),
                                                       minutes: usualMinutes)
                let failed = checks(session, for: rested, on: day, days, outcomes)
                return failed.isEmpty ? nil : (day, failed)
            }.first
            guard let failing else { return (days, outcomes) }
            if !setsBefore.isEmpty, SlotScore.isDeload(rested),
               !Set(failing.1).isDisjoint(with: [.weeklySets, .pushPull]) {
                setsBefore = [:]
                continue
            }
            // The rows are vetted and only an injury drops a required one, so the
            // day failed because balancing left it under three movements.
            replace(failing.0, failing.1, isInjury: failing.1.contains(.requiredSlots))
        }
    }

    /// The slot that failed the day is one an injury emptied.
    private func isInjury(_ outcome: SlotWeek.Outcome, on day: Day) -> Bool {
        guard case .failed(let result) = outcome, case .generated(let plan) = day,
              let template = plan.template else { return false }
        let used = result.pools.flatMap(\.dropped).filter { $0.filter == .alreadyUsed }.map(\.exerciseId)
        return SlotFiller.isEmptiedByInjury(SlotFiller.context(result.slot, template), for: rested, excluding: Set(used))
    }

    private func slotDays(_ days: [Day]) -> [SlotWeek.Day] {
        days.map { day in
            switch day {
            case .sport(let workout):         return .written(workout.exercises)
            case .written(let workout, _, _): return .written(workout?.exercises ?? [])
            case .generated(let plan):
                guard let template = plan.template else { return .written([]) }
                return .generated(template, easing: plan.easing, pressing: plan.pressing)
            }
        }
    }

    /// The checks a session fails, each once, in the spec's order.
    private func checks(_ session: SessionValidator.Session, for athlete: AthleteState, on day: Int,
                        _ days: [Day], _ outcomes: [SlotWeek.Outcome]) -> [SessionValidator.Check] {
        let others = zip(slotDays(days), outcomes).enumerated().filter { $0.offset != day }
            .map { _, pair -> SessionValidator.Week.Day in
                if case .built(_, let rows) = pair.1 { return .generated(rows.map(SessionValidator.Row.init)) }
                if case .written(let rows) = pair.0 { return .written(rows) }
                return .generated([])
            }
        let failed = Set(SessionValidator.failures(
            session, for: athlete, in: .init(otherDays: others, emphasis: emphasis, press: judgedPress)).map(\.check))
        return SessionValidator.Check.allCases.filter(failed.contains)
    }

    // MARK: - Generated rows

    private func generated(_ rows: [SlotSessionFit.Row], from balanced: [SlotSessionFit.Row],
                           template: SessionTemplate, plan: Plan) -> GeneratedWorkout {
        let db = CoachDatabase.shared
        let ids = Set(rows.compactMap { $0.result.movement?.exerciseId })
        let categories = db.equipmentCategory(forExerciseIds: ids)
        func loads(_ row: SlotSessionFit.Row, _ buckets: Set<String>) -> Set<String> {
            guard !buckets.isEmpty, let id = row.result.movement?.exerciseId else { return [] }
            return WorkoutGenerator.primaryMuscleBuckets(exerciseId: id).intersection(buckets)
        }
        let exercises = rows.compactMap { row -> GeneratedExercise? in
            guard let id = row.result.movement?.exerciseId, let exercise = db.exercise(id: id) else { return nil }
            let slot = row.result.slot
            let uncut = balanced.first { $0.result.slot.position == slot.position }?.sets
            // The slot says how many reps, the catalog what a rep is: a plank
            // or a carry keeps its own time or distance and takes no rep band.
            let band = SetScheme(setsLow: row.sets, setsHigh: row.sets, repsLow: slot.reps.lowerBound,
                                 repsHigh: slot.reps.upperBound, restSeconds: slot.restSeconds)
            let reps = band.reps(forCatalog: exercise.defaultReps)
            let isCounted = reps == band.repsString || reps.hasPrefix(band.repsString + " per ")
            let isLoaded = LoggedExercise.unit(for: categories[id]) != LoggedExercise.bodyweightUnit
            let isEased = !loads(row, athlete.easedBuckets).isEmpty
            let key = exercise.name.lowercased()
            // The coach's effort replaces the slot's, and an easy day caps it.
            var rpe = request.strategy.rpeOverrides[key] ?? String(row.rpe)
            rpe = capRPE(rpe, to: isEased || request.recovery.lowEnergy ? SlotSessionDay.easedRPE : 10)
            var out = GeneratedExercise(
                id: "slot-\(slot.position)-\(id)", exerciseId: id, name: exercise.name,
                isCompound: exercise.isCompound, sets: row.sets, reps: reps, restSeconds: slot.restSeconds,
                rpe: rpe, tempo: request.strategy.tempoOverrides[key],
                warmUpSets: slot.tier == .lead && exercise.isCompound && isLoaded
                    && !isEased ? WarmUpSet.standardRamp : nil,
                repBand: isCounted ? slot.reps : nil, slotReason: SlotReason(row.result),
                uncutSets: uncut == row.sets ? nil : uncut)
            out.notes = WorkoutGenerator.overloadHint(for: out, exercise: exercise, context: request.context,
                                                      memory: request.memory, strategy: request.strategy)
            return out
        }

        let minutes = Int(SlotSessionFit.estimatedMinutes(rows).rounded(.up))
        let skipped = areas(balanced.reduce(into: []) { $0.formUnion(loads($1, athlete.blockedBuckets)) })
        let eased = areas(rows.reduce(into: []) { $0.formUnion(loads($1, athlete.easedBuckets)) })
        var summary = "\(exercises.count) movements · ~\(minutes) min"
        if !skipped.isEmpty { summary += " · no \(Self.names(skipped)) work, still recovering" }
        if !eased.isEmpty { summary += " · eased for sore \(Self.names(eased))" }
        var workout = GeneratedWorkout(
            title: plan.repeatNumber > 1 ? "\(template.name) \(plan.repeatNumber)" : template.name,
            summary: summary, exercises: exercises, estimatedMinutes: minutes,
            provenance: "\(isComplement ? "complement" : "general") · template \(template.id)",
            focus: Self.focus(of: template))
        workout.skippedAreas = skipped.isEmpty ? nil : skipped
        workout.deloadScaled = SlotScore.isDeload(athlete) ? true : nil
        workout.easedForLowEnergy = request.recovery.lowEnergy ? true : nil
        stamp(&workout, request.recovery)
        return workout
    }

    /// What `PlanStore.applyRecovery` compares to decide on a rebuild.
    private func stamp(_ workout: inout GeneratedWorkout, _ recovery: RecoveryStatus) {
        workout.soreAreas = recovery.eased.isEmpty ? nil : areas(recovery.eased)
        workout.blockedAreas = recovery.blocked.isEmpty ? nil : areas(recovery.blocked)
    }

    private func areas(_ buckets: Set<String>) -> [String] {
        MuscleBucket.allCases.map(\.rawValue).filter(buckets.contains)
    }

    private static func names(_ areas: [String]) -> String {
        ListFormatter.localizedString(byJoining: areas.compactMap { MuscleBucket(rawValue: $0)?.label.lowercased() })
    }

    private static func focus(of template: SessionTemplate?) -> WorkoutFocus {
        guard let id = template?.id else { return .fullBodyA }
        if let complement = ComplementFocus.allCases.first(where: { $0.templateId == id }) { return complement.workoutFocus }
        if id.hasPrefix("upper") { return .upper }
        if id.hasPrefix("lower") { return .lower }
        return id.hasPrefix("full-body-b") ? .fullBodyB : .fullBodyA
    }

    // MARK: - Written routines

    private func restedRoutine(_ plan: Plan, in days: [Day], on day: Int) -> GeneratedWorkout? {
        routine(plan, avoiding: served(in: days, except: day), recovery: .none)
    }

    /// The written routine for the day as its recovery and minutes leave it,
    /// `keeping` the one the rested week holds while it still fits.
    private func written(_ plan: Plan, _ checks: [SessionValidator.Check], in days: [Day],
                         keeping id: Int? = nil) -> GeneratedWorkout {
        var recovery = request.writtenRecovery
        recovery.timeBudget = request.recovery.timeBudget
        let kept = id.flatMap { build($0, plan, recovery) }
        guard var workout = kept ?? routine(plan, avoiding: served(in: days, except: index), recovery: recovery) else {
            var rest = WorkoutGenerator.noSessionFits(
                focus: Self.focus(of: plan.template), isRecovering: !recovery.blocked.isEmpty)
            stamp(&rest, request.recovery)
            rest.fallbackChecks = checks.isEmpty ? nil : checks.map(\.rawValue)
            return rest
        }
        if isComplement { workout.provenance = SlotServing.writtenComplementProvenance }
        workout.fallbackChecks = checks.isEmpty ? nil : checks.map(\.rawValue)
        return workout
    }

    /// Routines the week's other days already serve.
    private func served(in days: [Day], except day: Int) -> Set<Int> {
        Set(days.enumerated().compactMap { index, other in
            guard index != day else { return nil }
            switch other {
            case .sport(let workout):         return workout.authoredRoutineId
            case .written(let workout, _, _): return workout?.authoredRoutineId
            case .generated:                  return nil
            }
        })
    }

    private func build(_ id: Int, _ plan: Plan, _ recovery: RecoveryStatus) -> GeneratedWorkout? {
        guard let workout = AuthoredRoutine.workout(
            forRoutineId: id, memory: request.memory, context: request.context,
            focus: Self.focus(of: plan.template), profile: request.profile,
            blockedBuckets: recovery.blocked, easedBuckets: recovery.eased, timeBudget: recovery.timeBudget,
            planWeek: request.memory.weeksInCurrentPhase ?? 1),
            workout.exercises.count >= AuthoredRoutineSelector.minimumMovements else { return nil }
        return workout
    }

    /// The general-fitness routine nearest to the day, among those the athlete
    /// has the level and equipment for and no injury against: one written for
    /// the goal, then one the week does not serve yet, then the closest mix of
    /// muscles, then the closest length.
    private func routine(_ plan: Plan, avoiding served: Set<Int>, recovery: RecoveryStatus) -> GeneratedWorkout? {
        let db = CoachDatabase.shared
        let memory = request.memory
        let ids = AuthoredRoutineSelector.genericRoutines(
            phaseLabels: AuthoredRoutineSelector.allPhaseLabels, experience: memory.experience,
            excluded: request.profile.excludedExerciseIds, allowed: request.profile.allowedEquipmentSlugs,
            preferences: RoutinePreferences.from(memory))
        let goals = goals(for: plan)
        let wanted = Self.muscles(of: plan.template).filter { !recovery.blocked.contains($0.key.rawValue) }
        let budget = recovery.timeBudget ?? usualMinutes
        return ids.compactMap { id -> (workout: GeneratedWorkout, rank: [Double])? in
            guard let workout = build(id, plan, recovery) else { return nil }
            return (workout, [
                goals.contains(db.routineGoal(id: id) ?? "") ? 0 : 1,
                served.contains(id) ? 1 : 0,
                -Self.likeness(wanted, SetLedger.planned(rows: workout.exercises).muscleSets),
                Double(abs(workout.estimatedMinutes - budget)), Double(id),
            ])
        }.min { $0.rank.lexicographicallyPrecedes($1.rank) }?.workout
    }

    /// `routines.goal` values that suit the day. A general template takes
    /// strength or size work.
    private func goals(for plan: Plan) -> Set<String> {
        func goals(_ focus: TrainingGoal) -> Set<String> { AuthoredRoutineSelector.routineGoals(for: focus) ?? [] }
        switch plan.template?.objective {
        case .strength: return goals(.strength)
        case .size:     return goals(.size)
        case .general:  return goals(.strength).union(goals(.size))
        case nil:       return goals(.endurance)
        }
    }

    /// Hard sets a template asks of each muscle, by the average movement
    /// vetted for each slot.
    private static func muscles(of template: SessionTemplate?) -> [MuscleBucket: Double] {
        (template?.slots ?? []).reduce(into: [:]) { out, slot in
            let vetted = CoachDatabase.shared.slotMovements(slot.kind)
                .filter { slot.tier.acceptedMovementTiers.contains($0.tier) }
            for movement in vetted.compactMap({ SetLedger.movement(id: $0.exerciseId) }) {
                for (bucket, value) in SetLedger.credit(of: movement) {
                    out[bucket, default: 0] += value * Double(slot.sets) / Double(vetted.count)
                }
            }
        }
    }

    /// Cosine of two muscle mixes: 1 for the same shares, 0 for none in common.
    /// Summed in a fixed order and rounded, so a tie is a tie on every run.
    private static func likeness(_ a: [MuscleBucket: Double], _ b: [MuscleBucket: Double]) -> Double {
        func dot(_ x: [MuscleBucket: Double], _ y: [MuscleBucket: Double]) -> Double {
            MuscleBucket.allCases.reduce(0) { $0 + (x[$1] ?? 0) * (y[$1] ?? 0) }
        }
        let size = (dot(a, a) * dot(b, b)).squareRoot()
        return size > 0 ? (dot(a, b) / size * 1000).rounded() / 1000 : 0
    }
}
