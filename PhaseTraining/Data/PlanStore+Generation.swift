// PlanStore+Generation.swift
//
// Extracted from PlanStore.swift (Tier-3 god-object split). Plan generation: weekly generate, custom-routine composition, generator-context build.
// Lifecycle (init/reload), generation-context plumbing, PlanEdit/regeneration,
// and persistence stay in PlanStore.swift.

import Foundation

extension PlanStore {
    // MARK: - PR 10A — auto-arc signal
    //
    // The deload decision is computed fresh on every generate() from the
    // plan-history snapshots (PR 4) + saved sessions. The last-deload
    // marker is persisted by generate() so PlanArc's cooldown survives
    // restarts.

    /// The arc signal for the week containing `today`. `.none` when
    /// sessionStore isn't wired (tests/previews) — the same degradation
    /// contract as buildGeneratorContext.
    func planArcSignal(today: Date) -> PlanArcSignal {
        guard let sessionStore else { return .none }
        let weekStart = today.startOfTrainingWeek()
        let lastDeload = (defaults.object(forKey: Self.lastDeloadWeekKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        return PlanArc.signal(
            snapshots: pastPlans,
            sessions: sessionStore.savedSessions,
            currentWeekStart: weekStart,
            lastDeloadWeekStart: lastDeload
        )
    }

    /// True when the arc deload is what makes this week lighter.
    var isArcDeloadWeek: Bool {
        PlanArc.resolve(choice: overrides.arcDeload, tone: overrides.weekTone).deloadWeek
    }

    /// This week's place in the arc, the one deload clock (program quality
    /// 1.4): the season engine and the planner read it. nil
    /// when sessionStore isn't wired, as `planArcSignal`. A build week counts
    /// the kept build weeks before it; `deloadNext` is the arc's projection
    /// of the week after this one.
    func arcPosition(today: Date = Date()) -> MesocycleProgression.ArcPosition? {
        guard let sessionStore else { return nil }
        if isArcDeloadWeek { return .deload }
        let weekStart = today.startOfTrainingWeek()
        let lastDeload = (defaults.object(forKey: Self.lastDeloadWeekKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        var streak = PlanArc.consecutiveBuildWeeks(
            snapshots: pastPlans,
            sessions: sessionStore.savedSessions,
            currentWeekStart: weekStart)
        // A kept deload week classifies as a build week, so the streak runs
        // through it. The build restarts after the last deload, as
        // `PlanArc.project` resets its streak there.
        if let lastDeload {
            let cal = Calendar.current.mondayFirst
            let since = cal.dateComponents([.weekOfYear], from: cal.startOfDay(for: lastDeload),
                                           to: cal.startOfDay(for: weekStart)).weekOfYear ?? 0
            if since >= 1 { streak = min(streak, since - 1) }
        }
        let ahead = projectedArc(weeks: 2, today: today)
        return .build(week: streak + 1, deloadNext: ahead.count > 1 && ahead[1].deloadWeek)
    }

    /// The arc for `weeks` weeks from the one holding `today`, as
    /// `PlanArc.project` resolves it from the stored last deload, this week's
    /// stored choice and tone. Entry `i` is the week `i * 7` days after
    /// `today.startOfTrainingWeek()`. Empty when sessionStore isn't wired.
    func projectedArc(weeks: Int, today: Date = Date()) -> [ArcWeek] {
        guard let sessionStore else { return [] }
        let lastDeload = (defaults.object(forKey: Self.lastDeloadWeekKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        return PlanArc.project(
            snapshots: pastPlans,
            sessions: sessionStore.savedSessions,
            from: today.startOfTrainingWeek(),
            lastDeloadWeekStart: lastDeload,
            currentChoice: overrides.arcDeload,
            tones: [overrides.weekTone],
            weeks: weeks)
    }

    /// The week after `today`'s, as the arc projects it (program quality
    /// 1.8): the weekly check-in previews next week, and `arcPosition` and
    /// `isArcDeloadWeek` answer for this one. Assumes this week is kept, as
    /// `PlanArc.project` does. `nextTone` is the tone the check-in will store
    /// for next week. nil when sessionStore isn't wired.
    func nextWeekArc(nextTone: WeekTone?, today: Date = Date())
        -> (position: MesocycleProgression.ArcPosition, deloadWeek: Bool)? {
        guard let sessionStore, let thisWeek = arcPosition(today: today) else { return nil }
        let weekStart = today.startOfTrainingWeek()
        let lastDeload = (defaults.object(forKey: Self.lastDeloadWeekKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        let ahead = PlanArc.project(
            snapshots: pastPlans,
            sessions: sessionStore.savedSessions,
            from: weekStart,
            lastDeloadWeekStart: lastDeload,
            currentChoice: overrides.arcDeload,
            tones: [overrides.weekTone, nextTone],
            weeks: 3)
        guard ahead.count == 3 else { return nil }
        if ahead[1].deloadWeek { return (.deload, true) }
        // The build restarts after this week when it is the deload or a
        // Recovery week, as `project` resets its streak.
        let week: Int
        if case .build(let w, _) = thisWeek, !ahead[0].startsCooldown, overrides.weekTone != .recovery {
            week = w + 1
        } else {
            week = 1
        }
        return (.build(week: week, deloadNext: ahead[2].deloadWeek), false)
    }

    /// "Train normally this week": regenerate without the arc deload.
    func declineArcDeload(memory: TrainingMemory, today: Date = Date()) {
        updateOverrides(memory: memory, today: today) { $0.arcDeload = .declined }
    }

    /// Switches the arc week between the light week and the test week.
    func chooseArcDeload(_ choice: ArcDeloadChoice, memory: TrainingMemory, today: Date = Date()) {
        updateOverrides(memory: memory, today: today) { $0.arcDeload = choice }
    }

    func generate(from memory: TrainingMemory, today: Date = Date()) -> WeekPlan {
        let routines = CoachDatabase.shared.listRoutines()
        // PR 10A: decide the arc for this regen BEFORE generating, and
        // before the context is built so it carries this week's answer. The
        // first generate of a week records the arc's verdict on the week's
        // overrides; a stored choice is never re-evaluated, so later regens
        // that week (tone, swaps, memory changes) keep the same answer.
        let weekStart = today.startOfTrainingWeek()
        // User model 3.2: an opted-in lifter's arc week is a test week.
        if overrides.arcDeload == nil, planArcSignal(today: today) == .deload {
            overrides.arcDeload = memory.testWeeksOptIn ? .testWeek : .applied
            saveOverrides()
        }
        let arc = PlanArc.resolve(choice: overrides.arcDeload, tone: overrides.weekTone)
        let context = buildGeneratorContext(memory: memory, today: today)
        // User model 2.1: the slots this person keeps, for the placement
        // pass. Built fresh on every generate; it is not a plan input, so it
        // stays out of planInputsHash and never triggers a regen by itself.
        let correctionStore = UserModelStore(defaults: defaults)
        let adherence = AdherenceModel(history: sessionLikelihoodHistory(), travel: overrides.events,
                                       isExcluded: { correctionStore.isExcluded($0) },
                                       snapshots: pastPlans, sessions: sessionStore?.savedSessions ?? [],
                                       defaultMinutes: memory.sessionMinutes, now: today)
        let p = Planner.generate(
            memory: memory,
            overrides: overrides,
            routines: routines,
            // Build 99: auto-regen paths used to drop feedback bias on the
            // floor — only WeeklyCheckInFlow passed it. So "marked 3
            // workouts too hard, planner kept handing me the same volume"
            // was a real complaint. Surfacing it here means every regen
            // (profile drift, overrides change, sport-log change) honors
            // the same ±1 lift-day nudge that the check-in flow already
            // honored.
            previousFeedback: memory.feedback,
            recentSportLogs: sportLogStore?.entries ?? [],
            recentSessions: sessionStore?.savedSessions ?? [],
            recentlyPicked: recentPicks?.recentlyPickedIds() ?? [],
            today: today,
            context: context,
            deloadWeek: arc.deloadWeek,
            adherence: adherence,
            heldMoves: plan?.attendanceMoves ?? []
        )
        // Workout generator 4.33 and 4.34: a week the planner dealt anew counts
        // the pins under a saved workout, the wheel's and a drag's, in its
        // lift target.
        if overrides.displacedPlanByDate?.values.contains(where: { $0.heldWithPins == true || $0.dragPinOnTop == true }) == true {
            var clocked = memory
            clocked.planClock = today
            if Planner.heldDeal(overrides: overrides, memory: clocked, deloadWeek: arc.deloadWeek,
                                today: today, calendar: .current) == nil {
                overrides.displacedPlanByDate = overrides.displacedPlanByDate?.mapValues { stash in
                    var stash = stash
                    stash.heldWithPins = nil
                    if stash.dragPinOnTop == true { stash.dragPinOnTop = false }
                    return stash
                }
                saveOverrides()
            }
        }
        // User model 3.2: a test week serves the test routines on its
        // main-lift days; the rest of the week stays the deload.
        let tested = arc.testWeek
            ? applyTestWeek(to: p, overrides: overrides, memory: memory, context: context, today: today) : p
        // Build 105: apply CustomRoutine overrides AFTER Planner.generate()
        // so the user's "use my saved leg workout for Thursday" pick
        // survives plan regens. Done as post-processing because the
        // Planner is stateless and doesn't know about CustomRoutineStore.
        let pWithCustoms = applyCustomRoutineOverrides(to: tested, memory: memory, context: context)
        // User model 2.10: then this week's automatic missed-lift moves, so a
        // saved workout the user missed moves with its day.
        let moved = replayAutoMoves(in: pWithCustoms, memory: memory, today: today)
        // User model 2.18: last, because a moved day reads its missed day's.
        let detailed = applyDetails(to: moved)
        // User model 2.22: and a shortened lift gets a workout that fits.
        var built = detailed
        for i in built.days.indices where built.days[i].durationMinutes != nil {
            built.days[i] = fit(detailed.days[i], in: detailed, from: nil, memory: memory, context: context)
        }
        self.plan = built
        savePlan()
        // PR 4: snapshot every generated plan into history (idempotent by
        // weekStart — a same-week regen replaces the prior entry).
        snapshotCurrentPlan(now: today)
        // PR 10A: remember the deload week (by its week start) so PlanArc's
        // cooldown can't fire two deloads within 4 weeks. When this week does
        // not count as the deload (declined, or Build tone), drop a marker
        // this week wrote: the arc could only fire because the earlier marker
        // was absent or at least four weeks old. Cleared by resetAll.
        if arc.startsCooldown {
            defaults.set(weekStart.timeIntervalSince1970,
                         forKey: Self.lastDeloadWeekKey)
        } else if let stored = defaults.object(forKey: Self.lastDeloadWeekKey) as? Double,
                  Calendar.current.isDate(Date(timeIntervalSince1970: stored),
                                          inSameDayAs: weekStart) {
            defaults.removeObject(forKey: Self.lastDeloadWeekKey)
        }
        // Build 98: kick off background LLM refinement for consent-on
        // users. Deterministic plan above renders immediately; the
        // refinement task progressively replaces each lift/mobility day
        // with an LLM-personalized version. No-op without consent.
        kickOffLLMRefinementIfConsented(memory: memory)
        return built
    }

    /// The test routines on a test week's main-lift days. `overrides` is the
    /// week's own: this week's from `generate`, the staged week's from the
    /// check-in preview (program quality 1.12).
    func applyTestWeek(to plan: WeekPlan, overrides: WeekOverrides, memory: TrainingMemory,
                       context: GeneratorContext, today: Date) -> WeekPlan {
        let profile = DemographicProfile.from(memory)
        return TestWeek.apply(to: plan, overrides: overrides,
                              sessions: sessionStore?.savedSessions ?? [],
                              trapBarServable: TestWeek.canServeTrapBar(memory: memory, profile: profile)
        ) { routineId, day in
            // User model 3.6: the day's recovery, as the deload build saw it.
            // A blocked prime mover drops the lift row, so `apply` keeps the
            // deload workout and the lift stays open for a later day.
            let blocked = MuscleRecovery.status(on: day.date, exposures: context.muscleExposures,
                                                soreness: memory.soreness, feedback: memory.feedback,
                                                now: today).blocked
            // The phase of the day served, so a preview of next week reads
            // next week's (program quality 1.11).
            var dayMemory = memory
            dayMemory.planClock = day.date
            return TestWeek.workout(routineId: routineId, memory: dayMemory, context: context,
                                    focus: day.generatedWorkout?.focus ?? .fullBodyA, profile: profile,
                                    blockedBuckets: blocked)
        }
    }

    /// Walk the plan and replace any day's generatedWorkout with one
    /// composed from a CustomRoutine when `overrides.customRoutineByDate`
    /// has an entry for that date. No-op if customStore isn't wired or
    /// the referenced routine has been deleted.
    private func applyCustomRoutineOverrides(to plan: WeekPlan,
                                             memory: TrainingMemory,
                                             context: GeneratorContext) -> WeekPlan {
        guard let customStore else { return plan }
        guard !overrides.customRoutineByDate.isEmpty else { return plan }
        var updated = plan
        for idx in updated.days.indices {
            let day = updated.days[idx]
            guard let customId = overrides.customRoutineId(for: day.date) else { continue }
            guard let custom = customStore.routines.first(where: { $0.id == customId }) else { continue }
            // Build a workout shape from the custom routine. Mark it as
            // lift kind if it isn't already (rest days could also carry an
            // override if the user manually scheduled a custom workout on
            // a planned rest day from the Week tab).
            updated.days[idx].generatedWorkout = composeWorkout(fromCustom: custom)
            updated.days[idx].title = custom.name.isEmpty ? "Custom workout" : custom.name
            updated.days[idx].routineId = nil
            if day.kind == .rest || day.kind == .sport || day.kind == .event {
                updated.days[idx].kind = .lift
            }
            updated.days[idx].generatedReason = "Your saved workout"
        }
        // Prescription refresh (shape B of the saved-workout load options):
        // a SECOND pass, after every kind flip above, so the focus
        // derivation sees the final lift-day layout. Re-derived from the
        // persisted intent on every generate() — that's what makes the
        // refresh survive plan regeneration. refinedByLLMAt stays nil and
        // the customRoutineId exclusion in refinementCandidates is keyed on
        // the override dict, so LLM-refinement protection is untouched.
        if overrides.prescriptionRefreshByDate?.isEmpty == false {
            let cal = Calendar.current
            let liftDays = updated.days.filter { $0.kind == .lift }
            for idx in updated.days.indices {
                let day = updated.days[idx]
                guard overrides.customRoutineId(for: day.date) != nil,
                      let mode = overrides.prescriptionRefreshMode(for: day.date),
                      let workout = day.generatedWorkout else { continue }
                // Focus: the user's focus chip if they set one, else the
                // day's position in the week's lift rotation (the same
                // derivation LLM refinement anchors on), else full body.
                let focus: WorkoutFocus
                if let chip = overrides.override(on: day.date)?.liftFocus {
                    focus = chip.asWorkoutFocus
                } else if let liftIndex = liftDays.firstIndex(where: { cal.isDate($0.date, inSameDayAs: day.date) }) {
                    focus = WorkoutFocus.lift(liftIndex: liftIndex, totalLifts: liftDays.count)
                } else {
                    focus = .fullBodyA
                }
                updated.days[idx].generatedWorkout = WorkoutGenerator.represcribe(
                    workout: workout, mode: mode, focus: focus,
                    memory: memory, context: context)
            }
        }
        return updated
    }

    /// Convert a CustomRoutine's exercise list into a GeneratedWorkout so
    /// the Today / Week surfaces can render it the same way they render
    /// planner output. Uses sensible fallback prescriptions when the
    /// routine doesn't carry them (older saves predate the per-exercise
    /// sets/reps/rest fields).
    /// Not private: PlanStore+TodayWorkoutSwitch composes the same workout for
    /// a wheel switch, and the two paths must agree for the same routine.
    func composeWorkout(fromCustom custom: CustomRoutine) -> GeneratedWorkout {
        let exercises = custom.exercises.enumerated().map { idx, ex in
            GeneratedExercise(
                id: "custom-\(custom.id)-\(idx)",
                exerciseId: ex.exerciseId,
                name: ex.name,
                pattern: nil,
                isCompound: false,
                sets: ex.sets ?? 3,
                reps: ex.reps ?? "8-12",
                restSeconds: AuthoredRoutine.parseRest(ex.rest) ?? 90,
                notes: ex.notes,
                rpe: nil,
                tempo: nil,
                source: .recipe
            )
        }
        let movements = exercises.count == 1 ? "1 movement" : "\(exercises.count) movements"
        let estMin = max(15, exercises.reduce(0) { $0 + $1.sets * 90 } / 60)
        return GeneratedWorkout(
            title: custom.name.isEmpty ? "Custom workout" : custom.name,
            summary: "\(movements) · ~\(estMin) min",
            exercises: exercises,
            estimatedMinutes: estMin,
            provenance: "From your saved workouts",
            refinedByLLMAt: nil
        )
    }

    /// Derive the runtime-history context for the planner. Returns `.empty`
    /// when sessionStore isn't wired (tests / previews) — same shape as
    /// pre-build-66 so the planner output stays unchanged in those paths.
    ///
    /// Phase 2: also unions HealthKit-imported workouts (read via
    /// `UserDatabase.shared.recentImportedWorkouts`) into the readiness
    /// window. When no HK auth has been granted, the imported list is empty
    /// and the readiness signal still works off native sessions + sport
    /// logs alone.
    func buildGeneratorContext(memory: TrainingMemory, today: Date,
                               includeParkedSignals: Bool = false) -> GeneratorContext {
        guard let sessionStore else { return .empty }
        let imported = UserDatabase.shared.recentImportedWorkouts(within: 28)
        // Imported strength history pools with native sessions in
        // ProvenStrength (priorBest).
        let importedSets = UserDatabase.shared.allImportedSets()
        var context = GeneratorContext.from(
            sessions: sessionStore.savedSessions,
            soreness: memory.soreness,
            feedback: memory.feedback,
            sportLogs: sportLogStore?.entries ?? [],
            importedWorkouts: imported,
            importedSets: importedSets,
            exerciseAffinities: memory.exerciseAffinities,
            now: today,
            includeParkedSignals: includeParkedSignals
        )
        // The week before's sessions, as last captured, for the deload week
        // (11e 1.14). Only the calendar week right before this one counts.
        let thisWeek = today.startOfTrainingWeek()
        if let lastWeek = Calendar.current.date(byAdding: .day, value: -7, to: thisWeek),
           let snap = pastPlans.first(where: { Calendar.current.isDate($0.weekStart, inSameDayAs: lastWeek) }) {
            context.weekBeforeLiftIds = GeneratorContext.liftIds(of: snap.plan)
            context.weekBeforeLiftSets = GeneratorContext.liftSets(of: snap.plan)
            context.writtenTemplateIds = GeneratorContext.writtenTemplateIds(of: snap.plan)
        }
        if let plan {
            context.writtenTemplateIds.formUnion(GeneratorContext.writtenTemplateIds(of: plan))
        }
        context.arcPosition = arcPosition(today: today)
        return context
    }

    /// Public seam: build the same GeneratorContext the auto-regen path uses,
    /// for flows that generate a CANDIDATE plan against local overrides and
    /// call `Planner.generate` directly (WeeklyCheckInFlow). Without it the
    /// check-in regen ran with `context: .empty`, silently skipping the
    /// Phase-2 readiness lift-day floor that every other regen path honors.
    /// - Parameter includeParkedSignals: forwarded to `GeneratorContext.from`.
    ///   Production leaves it off (T2-11 — nothing reads those fields and they
    ///   are the expensive half of the build); tests that assert on them opt in.
    func makeGeneratorContext(memory: TrainingMemory, today: Date = Date(),
                              includeParkedSignals: Bool = false) -> GeneratorContext {
        buildGeneratorContext(memory: memory, today: today,
                              includeParkedSignals: includeParkedSignals)
    }

    /// The check-in's seam for next week (program quality 1.8): this week's
    /// context with next week's arc position, and whether the planner should
    /// lighten next week. Without it the preview carried this week's arc, so
    /// a deload week previewed a cut next week and the week before a deload
    /// previewed a full one.
    /// `testWeek` is true when next week's arc deload will be a test week:
    /// `generate` records `.testWeek` for an opted-in lifter (program quality
    /// 1.12).
    func makeNextWeekGeneratorContext(memory: TrainingMemory, nextTone: WeekTone?, today: Date = Date())
        -> (context: GeneratorContext, deloadWeek: Bool, testWeek: Bool) {
        var context = buildGeneratorContext(memory: memory, today: today)
        let next = nextWeekArc(nextTone: nextTone, today: today)
        context.arcPosition = next?.position
        let deload = next?.deloadWeek ?? false
        let testWeek = deload && PlanArc.resolve(choice: memory.testWeeksOptIn ? .testWeek : .applied,
                                                 tone: nextTone).testWeek
        return (context, deload, testWeek)
    }

    /// Replace the current plan wholesale. Onboarding used to call this when
    /// the user accepted the plan-preview step; that step is gone, so this is
    /// now a test/preview seam for installing a fixture plan.
    func setPlan(_ p: WeekPlan) {
        self.plan = p
        savePlan()
        // PR 4: snapshot the plan we just installed. Idempotent — repeated
        // setPlan calls for the same week replace rather than append.
        snapshotCurrentPlan()
    }

    /// The workout for a day a coach edit turned into a lift, anchored in the
    /// surrounding `plan` (the lift index picks the push/pull/legs rotation).
    /// Built with the week's tone and deload answer, so the new day carries
    /// the same set cut as the week's other lifts (user model 2.29). The
    /// salted seed keeps it from repeating the week build's picks. Returns nil
    /// for a day that is not a lift.
    func composeLift(for day: DayPlan,
                     in plan: WeekPlan,
                     memory: TrainingMemory) -> GeneratedWorkout? {
        let salt = String(Int(Date().timeIntervalSince1970))
        return Planner.rebuildLift(
            day, in: plan, minutes: day.durationMinutes, memory: memory,
            tone: overrides.weekTone, deloadWeek: isArcDeloadWeek,
            recentlyPicked: recentPicks?.recentlyPickedIds() ?? [],
            context: buildGeneratorContext(memory: memory, today: day.date),
            base: chipStrategy(on: day.date),
            hashSeed: "\(memory.planInputsHash)-regen-\(salt)"
        )
    }

    /// The strategy a rebuilt lift day starts from: the day's focus chip, if
    /// it has one, so a rebuild keeps the session the chip built (user model
    /// 2.31).
    func chipStrategy(on date: Date) -> GeneratorStrategy {
        var strategy = GeneratorStrategy.auto
        strategy.focus = overrides.override(on: date)?.liftFocus?.asWorkoutFocus
        return strategy
    }
}
