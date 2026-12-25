//
//  PlanStore+TodayWorkoutSwitch.swift
//  PhaseTraining
//
//  Switching which workout a single day runs, without regenerating the week.
//
//  Why not updateOverrides: it calls generate(from:), which rebuilds every day
//  in the plan AND calls kickOffLLMRefinementIfConsented. That is the right
//  cost for the Week editor's one deliberate edit; it is the wrong cost for
//  Today's card pager, where a user scrolling through stops would reroll the
//  week and fire a refinement per landing.
//
//  So this writes the SAME persisted seam (overrides.customRoutineByDate, so
//  the choice still survives a later regeneration) and then applies the change
//  to the one day directly, per the direct-mutation pattern (mutate plan.days, then savePlan).
//
//  Restoring is why DisplacedPlan exists. Clearing the override and
//  re-deriving the day gives a DIFFERENT workout, which from the outside looks
//  like the app rerolled your session because you scrolled back.
//

import Foundation

extension PlanStore {

    /// Point `date` at a saved routine, or back at the planner's own session
    /// when `routineId` is nil. Returns false when there is no plan or the
    /// date is not in it.
    /// Put a SAMPLE session on a day (Today's wheel, for a user with few or no
    /// saved workouts). Same stash-and-override shape as the saved-workout
    /// switch: the planner's day is displaced once, the id is written through
    /// `customRoutineByDate` so `wheelSelection` and the restore path see it,
    /// and selecting the planned stop clears it via `switchWorkout(on:to: nil)`.
    ///
    /// `applyCustomRoutineOverrides` skips ids it cannot find in the saved
    /// routines, so a regeneration simply drops the sample and the day reverts
    /// to the planner's session, which is the right outcome for a demo.
    ///
    /// Showcase stops (`showcase:<routineId>`) use this same path with their
    /// own `reason`; a regeneration drops them the same way.
    static let sampleReason = "A sample of this season's training"
    static let showcaseReason = "A showcase session"

    @discardableResult
    func switchWorkout(on date: Date, toSampleId sampleId: String,
                       workout: GeneratedWorkout, title: String,
                       reason: String = PlanStore.sampleReason) -> Bool {
        guard var plan else { return false }
        let cal = Calendar.current
        guard let idx = plan.days.firstIndex(where: { cal.isDate($0.date, inSameDayAs: date) })
        else { return false }
        let key = cal.startOfDay(for: date)
        displace(plan.days[idx], key: key)
        overrides.customRoutineByDate[key] = sampleId
        plan.days[idx].generatedWorkout = workout
        plan.days[idx].title = title
        plan.days[idx].routineId = nil
        plan.days[idx].generatedReason = reason
        if plan.days[idx].kind != .lift { plan.days[idx].kind = .lift }
        self.plan = plan
        savePlan()
        saveOverrides()
        return true
    }

    @discardableResult
    func switchWorkout(on date: Date, to routineId: String?) -> Bool {
        guard var plan else { return false }
        let cal = Calendar.current
        guard let idx = plan.days.firstIndex(where: { cal.isDate($0.date, inSameDayAs: date) })
        else { return false }
        let key = cal.startOfDay(for: date)

        if let routineId {
            guard let custom = customStore?.routines.first(where: { $0.id == routineId })
            else { return false }
            displace(plan.days[idx], key: key)
            overrides.customRoutineByDate[key] = routineId
            plan.days[idx].generatedWorkout = composeWorkout(fromCustom: custom)
            plan.days[idx].title = custom.name.isEmpty ? "Custom workout" : custom.name
            plan.days[idx].routineId = nil
            plan.days[idx].generatedReason = "Your saved workout"
            if plan.days[idx].kind != .lift { plan.days[idx].kind = .lift }
        } else {
            overrides.customRoutineByDate.removeValue(forKey: key)
            overrides.prescriptionRefreshByDate?.removeValue(forKey: key)
            if let displaced = overrides.displacedPlanByDate?[key] {
                plan.days[idx].kind = displaced.kind
                plan.days[idx].title = displaced.title
                plan.days[idx].generatedWorkout = displaced.workout
                plan.days[idx].generatedReason = displaced.reason
                plan.days[idx].routineId = displaced.routineId
                // Before the drop, which can put a saved workout and its own
                // stash back on this day.
                overrides.displacedPlanByDate?.removeValue(forKey: key)
                dropMovedLiftPins(of: displaced, restoring: date, in: &plan, to: &overrides)
            }
            // No stash means nothing was displaced through this path, so the
            // day is already the planner's. Leave it alone rather than
            // re-deriving it.
        }

        self.plan = plan
        savePlan()
        saveOverrides()
        return true
    }

    /// Stash the planner's day the FIRST time it is displaced. Switching
    /// between two saved workouts must not overwrite the stash with another
    /// saved workout, or the planned stop is lost. A lift that left the day by
    /// itself is pinned on its new day, or a rebuild would lose it (user model
    /// 2.27), and the stash keeps those pins, what they replaced, and where the
    /// lift's saved workout and details were, so the planned stop can take
    /// them back.
    private func displace(_ day: DayPlan, key: Date) {
        guard overrides.displacedPlanByDate?[key] == nil else { return }
        let before = overrides
        let (pinned, origins) = keepMovedLifts(off: day.date, to: &overrides)
        let replaced = pinned.compactMap { before.movedLiftPin(on: $0.date) }
        var stash = overrides.displacedPlanByDate ?? [:]
        stash[key] = DisplacedPlan(kind: day.kind, title: day.title,
                                   workout: day.generatedWorkout,
                                   reason: day.generatedReason,
                                   routineId: day.routineId,
                                   movedLiftPins: pinned.isEmpty ? nil : pinned,
                                   replacedPins: replaced.isEmpty ? nil : replaced,
                                   movedLiftOrigins: origins.isEmpty ? nil : origins)
        overrides.displacedPlanByDate = stash
    }
}
