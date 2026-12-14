//
//  TodayScreen+Wheel.swift
//  PhaseTraining
//
//  The option list behind Today's card pager, and the commit that switches
//  today's workout.
//
//  The commit does NOT mutate the plan directly. `overrides.customRoutineByDate`
//  is the existing seam for "use this saved workout on this day", and
//  PlanStore's generate() post-processes it into the day's generatedWorkout on
//  every regeneration — which is what makes the choice survive a replan.
//  Direct mutation (the regenerateToday pattern) would be overwritten by the
//  next generate. Same seam OverrideTodaySheet and the Week day editor use.
//

import SwiftUI

extension TodayScreen {

    /// Cap. The wheel is a shortcut to the few workouts you would plausibly
    /// swap to, not a library. "See all" opens OverrideTodaySheet for the rest.
    static var wheelCap: Int { 10 }

    /// Planned session first, then the showcase routines, then saved workouts
    /// (pinned from the weekly check-in first, then most recent first), then
    /// season samples, cut at `wheelCap`.
    var wheelOptions: [WorkoutWheelOption] {
        var planned = WorkoutWheelOption(
            id: WorkoutWheelOption.plannedId,
            title: plannedTitle,
            subtitle: nil,
            routineId: nil
        )
        if let workout = plannedWorkout {
            planned.fillCard(from: workout)
            planned.goalLabel = workout.authoredRoutineId.map(WorkoutWheelOption.goalLabel(forRoutineId:))
        } else if planStore.plan == nil {
            // No plan yet: Today runs the upper-1 fallback, so the card lists
            // its movements instead of showing an empty box.
            planned.exerciseNames = Array(WorkoutTemplate.upper1.exercises.map(\.name)
                .prefix(WorkoutWheelOption.cardExerciseLimit))
        }
        // Showcase stops need no primary sport. An id the user's equipment
        // and injuries leave empty is skipped.
        let showcase = ShowcaseRoutines.ids.compactMap { id in
            showcaseWorkout(routineId: id).map { WorkoutWheelOption.showcase(routineId: id, workout: $0) }
        }
        let saved = PatternEngine.rankedSavedRoutines(customStore.routines,
                                                      decisions: memoryStore.memory.suggestionDecisions)
            .prefix(max(0, Self.wheelCap - 1 - showcase.count))
            .map(WorkoutWheelOption.saved)
        let fixed = 1 + showcase.count + saved.count
        return WorkoutWheelOption.ordered(planned: planned, showcase: showcase, saved: saved,
                                          samples: fixed < Self.wheelCap ? sampleOptions() : [],
                                          cap: Self.wheelCap)
    }

    /// One sample per season for the user's sport, skipping the current
    /// season (the planned stop already shows it). Swiping through them is
    /// the fastest tour of what each phase's training looks like.
    private func sampleOptions() -> [WorkoutWheelOption] {
        guard let sport = memoryStore.memory.primarySport else { return [] }
        let current = memoryStore.memory.season(for: sport)
        // Generate first, then keep only the seasons that are genuinely
        // different sessions from each other and from today's planned stop.
        // Deterministic and cheap; the alternative was showing a bodyweight
        // hiker five copies of the one routine they can equip.
        let candidates: [(SeasonPhase, GeneratedWorkout)] = SeasonPhase.allCases
            .filter { $0 != current }
            .compactMap { season in sampleWorkout(for: season).map { (season, $0) } }
        return WorkoutWheelOption.distinctSamples(candidates, excluding: todayPlan?.generatedWorkout)
            .map { season, workout in
                var sample = WorkoutWheelOption(
                    id: WorkoutWheelOption.sampleId(season),
                    title: "\(season.label) sample",
                    subtitle: sport.name,
                    routineId: nil,
                    sampleSeason: season
                )
                sample.fillCard(from: workout)
                return sample
            }
    }

    /// A showcase routine resolved for this user. Built with an empty
    /// generator context so the card and the session it commits list the
    /// same rows; the routines carry no week progression to adapt.
    func showcaseWorkout(routineId: Int) -> GeneratedWorkout? {
        let mem = memoryStore.memory
        return ShowcaseRoutines.workout(routineId: routineId, memory: mem,
                                        profile: DemographicProfile.from(mem))
    }

    /// A sample session: today's generator run against a copy of the user's
    /// profile with only the season changed. Deterministic per (sport, season),
    /// so swiping away and back shows the same workout. Injury and equipment
    /// filters apply exactly as they would to a real plan.
    func sampleWorkout(for season: SeasonPhase) -> GeneratedWorkout? {
        var mem = memoryStore.memory
        guard let sport = mem.primarySport else { return nil }
        mem.seasonsBySport[sport] = season
        mem.defaultSeason = season
        // Season months win over the manual entry; drop them on this copy so
        // the sample serves the season asked for.
        mem.seasonMonthsBySport[sport] = nil
        let profile = DemographicProfile.from(mem)
        let workout = WorkoutGenerator.generateLift(
            liftIndex: 0, totalLifts: max(1, mem.liftDaysPerWeek),
            memory: mem, profile: profile,
            hashSeed: "sample-\(sport.slug)-\(season.rawValue)")
        return workout.exercises.isEmpty ? nil : workout
    }

    /// The planner's own session for today, for the planned stop's card. While
    /// an override is in force the day holds the chosen workout, so this reads
    /// the displaced stash instead; nil when the stash holds no workout.
    var plannedWorkout: GeneratedWorkout? {
        guard let day = todayPlan else { return nil }
        if planStore.overrides.customRoutineId(for: day.date) != nil {
            let key = Calendar.current.startOfDay(for: day.date)
            return planStore.overrides.displacedPlanByDate?[key]?.workout
        }
        return day.generatedWorkout
    }

    /// The generator's own title for today, independent of any override, so
    /// the first stop always reads as "what the plan says" even while an
    /// override is active.
    var plannedTitle: String {
        guard let day = todayPlan else { return heroTitle }
        if planStore.overrides.customRoutineId(for: day.date) != nil {
            // An override is in force, so `day.title` is the saved workout's.
            // The displaced stash holds the planner's own title, so the first
            // stop keeps reading as the real session rather than a placeholder.
            let key = Calendar.current.startOfDay(for: day.date)
            if let displaced = planStore.overrides.displacedPlanByDate?[key] {
                return displaced.title
            }
            return day.kind == .rest ? "Rest" : "Today's plan"
        }
        return heroTitle
    }

    /// Which stop is showing.
    var wheelSelection: String {
        guard let day = todayPlan,
              let id = planStore.overrides.customRoutineId(for: day.date) else {
            return WorkoutWheelOption.plannedId
        }
        return id
    }

    /// Write the choice through the override seam. Selecting the planned stop
    /// clears the override rather than writing a competing one.
    func commitWheel(_ option: WorkoutWheelOption) {
        guard let day = todayPlan else { return }
        if let season = option.sampleSeason {
            guard let workout = sampleWorkout(for: season) else { return }
            planStore.switchWorkout(on: day.date, toSampleId: option.id, workout: workout,
                                    title: option.title)
            return
        }
        if let routineId = option.showcaseRoutineId {
            guard let workout = showcaseWorkout(routineId: routineId) else { return }
            planStore.switchWorkout(on: day.date, toSampleId: option.id, workout: workout,
                                    title: option.title, reason: PlanStore.showcaseReason)
            return
        }
        // NOT updateOverrides: that regenerates the whole week and kicks off
        // LLM refinement, which is the wrong cost for a control you scroll.
        // switchWorkout writes the same persisted override and applies it to
        // this one day, restoring the displaced planned session on the way
        // back rather than re-deriving a different one.
        planStore.switchWorkout(on: day.date, to: option.routineId)
    }
}
