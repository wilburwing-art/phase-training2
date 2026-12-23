# Workout generator: slot templates with proof

Specced 2026-12-16 against commit 9bdc70bf. Backlog:
`docs/PLAN-backlog-2026-12-workout-generator.md`.

Owner decisions (Phase 0 there): sport days stay written; people with no
sport can use the app, with generated full body and upper/lower weeks; the
owner alone runs the blind review that decides the release.

## Problem

The standing rule says the engine never writes a workout. It exists because
trust breaks when a session looks like something no coach would write. The
owner wants to lift it, and only once there is proof the output is good.

- The engine already builds complement days (the gym days between sport
  sessions). It fills weighted demands (`SessionMix.swift:174`), orders the
  candidates by a few tiers, then breaks ties with a hash
  (`SportSeasonGenerator.swift:295`). No step scores how well a movement
  fits the job.
- Complement days draw on 70 of the 600 exercises.
- Hard sets per muscle are counted for recovery (`MuscleFreshness.swift:87`),
  and no weekly total or target exists.
- `PlanValidator` raises six week-level warnings. Nothing inspects a single
  workout, and nothing can reject one.
- `General Fitness` is not plannable (`AuthoredRoutine.swift:364`), so a
  person with no sport is sent back to onboarding (`MemoryStore.swift:79`).

Done means: every complement day and every no-sport day comes from a named
template, each movement is there for a reason the app can state, a workout
that fails any check is never shown, and the owner scored generated sessions
at least as high as written ones without knowing which was which.

## The rule after release

"Sport days are served as written. On other days the engine may fill a
session template, and every filled session must pass `SessionValidator`.
A failed session is replaced by a written routine." The old rule stays in
force in the app until backlog item 5.2 passes; the new path is built behind
a flag that is off.

## Pipeline

1. **Profile.** Goal, experience, equipment, days, minutes, injuries.
   Exists: `TrainingMemory`, `DemographicProfile`, `AthleteState`.
2. **Split.** Days per week to a list of template ids.
3. **Template.** Ordered slots. Each has a slot kind, sets, reps, rest, RPE,
   required or optional, and an ordered list of fallback slot kinds.
4. **Selection.** Filter, score, then a seeded pick from the top three.
5. **Validation.** Hard checks. Any failure serves a written routine.
6. **Serve.** Loads from `LoadRule`, plus one stored reason per row.

Structure never depends on selection: changing which exercise fills a slot
cannot change the slots, their order or their prescription.

## Templates in the first release

| Lift days, no sport | Week |
|---|---|
| 1 to 3 | Full body A (squat lead), B (hinge lead), C (upper lead) |
| 4 | Upper A, Lower A, Upper B, Lower B |
| 5 | Upper A, Lower A, Upper B, Lower B, Full body C |
| 6 | Upper A, Lower A, Upper B, Lower B, Upper A, Lower A |

Each comes in a strength, size and general version. Sport users get one
template per `ComplementFocus` (11 today). An endurance focus keeps serving
the four written endurance circuits.

## Selection

**Hard filters:** on the vetted list for the slot, equipment owned, no
contraindicated injury, not disliked, within experience, muscle not blocked
by recovery, not already in the session.

**Score over what is left** (starting weights, tuned by the sweep):

| Factor | Weight | Source |
|---|---|---|
| Fits the objective (loadable for strength, stable for size) | 30 | slot list tier, required equipment |
| Experience fit | 20 | `exercises.difficulty` |
| Recovery fit | 20 | `MuscleRecovery.status` |
| Preference | 20 | exercise affinities, goal lifts |
| Variety against last week | 10 | `recentlyPicked` |

Lead lifts are held for the whole training block so progress can be
measured. Only accessory slots rotate. The same inputs always give the same
workout.

## Hard checks (`SessionValidator`)

1. Every required slot is filled by a movement vetted for that slot kind. One
   an injury empties may stay empty while three movements remain.
2. No repeated exercise, and no two heavy hinges or two heavy squats.
3. Order: power, lead compound, secondary compound, isolation, core.
4. No contraindicated, disliked, unowned-equipment or too-advanced movement.
5. No prime mover that recovery has blocked.
6. Sets, reps and rest inside the template's band after all adjustments.
7. Estimated minutes within the user's session length.
8. Weekly hard sets per muscle at or under the band's ceiling, scaled by lift
   days / 3 past three lift days (owner, 2026-12-22).
9. Weekly push to pull balance kept, with the existing climber and push
   floor rules. Where a climber's written days alone press more than they
   pull, a generated day fails only if it presses more than it pulls too. A
   week whose press slots an injury empties is balanced toward the rule and
   not failed on it.

A weekly muscle total under its band is reported and topped up where time
allows. It does not block: a 30-minute, two-day user cannot reach every band.

## Data and update cadence

| Part | Source | Updates |
|---|---|---|
| Templates | `db/source/session_templates.json` | catalog build |
| Vetted movements per slot | `db/source/slot_movements.json` | catalog build |
| Weekly set bands per goal | Swift table beside `DemandScheme` | code change |
| Weekly set ledger | the week plan and logged sessions | each plan build, each saved session |
| Load target | `LoadRule` | each saved set |

Everything stays on device.

## Gates

- Nothing generated by the new path reaches a user before 5.2 passes.
- 5.2 passes when the generated sessions' mean score is at least the written
  sessions' mean, and no generated session is marked "no coach would write
  this". One marked session sends the work back to phase 2 or 3.
- The sweep (4.3) has zero hard failures, and it fails if it covered no cells.

**Limit of the proof.** One reviewer who has seen the written routines is
weaker evidence than an outside coach, because some routines may be
recognized. The pack removes titles and evens out the formatting to reduce
that.

## Out of scope

Generated sport days; push/pull/legs and body-part splits; HIIT, circuits,
endurance, power and mobility templates; supersets; a language model choosing
exercises; showing the weekly set ledger on the Week tab (roadmap tier 3).
