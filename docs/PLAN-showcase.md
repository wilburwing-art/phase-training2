# Showcase routines on Today's wheel

Specced 2026-12-02 against commit cf712c00 (build 172). Backlog:
`docs/PLAN-backlog-2026-12-showcase.md`.

## Problem

Today's title wheel (`PhaseTraining/Components/WorkoutTitleWheel.swift`,
options in `PhaseTraining/Screens/TodayScreen+Wheel.swift`) shows the planned
session, saved workouts and season samples for the primary sport. A new user
with no saved workouts sees only their own sport's samples, so they never see a
plain, well built gym session. The wheel is also a 2-line title with small pips,
and nothing about it says "swipe me".

The goal: four authored gym routines a coach would sign off on, on the wheel
for every user, shown on a large card that invites a swipe.

## The routines

New rows in `db/source/routines.json` and `routine_exercises.json`. Single
finished sessions: authored sets, reps, rest and RPE, plus the per-user
"target: X lb" hint that `AuthoredRoutine.workout` already adds. No week-indexed
progression. Environment `gym`, phase `base`, no `routine_sports` row.

| Routine | Goal | Exercises (coach.db id) |
|---|---|---|
| Upper Body Strength | strength | Barbell Bench Press 900, Pull-Up 922, Barbell Overhead Press 904, Barbell Bent-Over Row 8 (swap: Seated Cable Row 9), Pallof Press 63 + Hanging Knee Raise 976 |
| Lower Body Strength | strength | Barbell Back Squat 57, Romanian Deadlift 58, Bulgarian Split Squat 62, Lying Leg Curl 934, Standing Calf Raise 112 |
| Upper Body Hypertrophy | hypertrophy | Incline Dumbbell Bench Press 907, Lat Pulldown (Cable) 1045, Dumbbell Lateral Raise 546, Seated Cable Row 9, Barbell Curl 946 + Overhead Cable Triceps Extension 955 |
| Lower Body Hypertrophy | hypertrophy | Front Squat 450 (swap: Leg Press 931), Barbell Hip Thrust 101, Walking Lunge 943, Seated Leg Curl 935, Cable Crunch 973 + Dead Bug 1205 |

An "X or Y" slot ships X as the authored row and Y as an
`exercise_substitutions` row, so the existing swap button offers it. The row
already exists for row 8 → 9. The 450 → 931 row is new. The core and arm picks
were made by the planner and get reviewed in item 1.1.

## Parts

1. **Data.** The four routines, the new substitution row, and a `hypertrophy`
   goal. Source: `db/source/*.json` → `scripts/db/build_db.py` →
   `db/coach.db` and `PhaseTraining/Resources/coach.db`. Updates only when the
   JSON changes.
2. **Library goal tile.** `WorkoutGoalTile` (`Data/ExerciseFilters.swift:317`)
   gains "Muscle growth" over `hypertrophy`. Otherwise the two hypertrophy
   routines land in "Mobility & Recovery" through the `.other` catch-all.
3. **Showcase stops.** A fixed id list in a new `Data/ShowcaseRoutines.swift`.
   Each stop builds its session with `AuthoredRoutine.workout(forRoutineId:…)`
   (`Data/AuthoredRoutine.swift:408`) against the user's own profile, so
   equipment swaps, excluded exercises and load hints apply. A stop is left out
   only when the resolver returns nil. Built when the wheel renders, and
   deterministic per routine and profile.
4. **Wheel order and cap.** Planned, then the 4 showcase routines, then saved
   workouts, then season samples. `wheelCap` goes from 5 to 10. Every user has
   at least 5 stops, so the wheel always renders.
5. **Commit.** Reuses `PlanStore.switchWorkout(on:toSampleId:workout:title:)`
   (`Data/PlanStore+TodayWorkoutSwitch.swift:39`) with a `showcase:<id>` key and
   a reason parameter ("A showcase session" in place of the season sample text).
   It uses the same stash and restore path, so swiping back to Planned restores
   the planner's day exactly. Like samples, a later full regeneration drops the
   override and the day reverts to the plan.
6. **Card pager.** A new `Components/WorkoutCardPager.swift` replaces the title
   wheel inside `TabHeader`. Each card is about 60% of the screen height and
   shows the title, goal chip, minutes and the first 5 exercise names. It keeps
   the pips, SEE ALL, the `.adjustable` VoiceOver action and the
   `today-workout-wheel` identifier. The old `WorkoutTitleWheel` view is
   deleted in the same item. `WorkoutWheelOption` moves with the pager.

## Gates

- `build_db.py` refuses a repeated exercise in a routine (11e 4.13), dashes in
  user text and renames without an alias. All four routines pass it.
- Written programs first holds. The engine never picks these routines because
  they have no sport tag, so `CoachDatabase.authoredRoutineIds` never returns
  them. They reach a day only through the user's own swipe.
- Today's one-screen rule was relaxed on 2026-09-11, so a taller header is
  allowed. Rows stay 84 pt.

## Out of scope

- Abs and Hang training from the 2026-11-17 starting set. Parked under
  "Not scheduled" in the backlog.
- Multi-week progressions, and variants per "X or Y" slot.
- Tagging the routines to `general-fitness` or any sport, or serving them on
  planned days.
- Filtering stops by the user's equipment. Every user sees all four, and rows
  swap through the resolver.
- A full-screen pager with its own Start button, and an onboarding surface.
- Keeping a showcase override through a full plan regeneration.
