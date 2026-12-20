# Brief: workout generator 2.4, split chooser

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 2.4.
Spec: `PLAN-workout-generator.md` (Templates in the first release).
Built by the lead without a builder. Skill: none needed (no planner or catalog change).

## Files

- `PhaseTraining/Data/SplitPlan.swift` (new)
- `PhaseTrainingTests/SplitPlanTests.swift` (new)

`xcodegen generate` runs once, for the two new files.

## Design

`SplitPlan.templateId(daysPerWeek:focus:liftIndex:) -> String?`, with no dates and no
stored state. `Planner` already keeps a moved day's lift index (`keptLiftIndex`), so the
same index gives the same template.

| Focus (`TrainingGoal`) | Template version |
|---|---|
| strength | strength |
| size | size |
| sport performance (the default, no pick made) | general |
| endurance | nil: the four written endurance circuits serve it |

Days outside 1 to 6 use the nearest week. A lift index past the week starts it again.
Nothing calls it yet. `WorkoutFocus.lift` is unchanged and stays for sport users.

## Done

`SplitPlanTests`: the spec table for 1 to 6 days in all three versions, every id found in
coach.db with the matching objective, endurance nil, values outside the table.
Slot A, `-derivedDataPath ~/Library/Developer/Xcode/DerivedData-A`.
