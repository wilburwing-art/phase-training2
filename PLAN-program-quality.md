# Program quality: objective and overload (tiers 1 and 2)

Specced 2026-12-13 against commit b1788298. Backlog:
`docs/PLAN-backlog-2026-12-program-quality.md`. Tiers 3 to 8 stay in
ROADMAP.md, unspecced.

Owner decisions (Phase 0 there): one focus per phase, held for the phase;
size routines are authored before size can be picked; the plan-note load
math wins; a year calendar at the top of Progress replaces the per-lift
"next 4 weeks" line; the 7 goal templates stay; the user sets the months
their sport's season runs and the app derives the rest.

## Problem

The app is called Phase Training because gains come from months of steady
work in one direction. The app does not show that direction, and it does not
hold it steady.

- The app stores one phase per sport and no dates (`TrainingMemory.swift:27`,
  `seasonsBySport`; `:46`, one `peakDate`). It cannot say when the current
  phase ends or what comes next.
- The focus (`TrainingGoal`: sport, strength, size, endurance,
  `TrainingMemory.swift:809`) is one global setting. It re-bands 8 strength
  demands in the season engine (`DemandScheme.swift:99-134`) and picks no
  routines. A size focus serves the same routines as a sport focus. The
  catalog holds 2 hypertrophy routines and none of them is a full session.
- Goal templates (`GoalTemplate.swift:17`, 7 of them) show on Progress and
  reach no planner code.
- Two load rules: the plan note ("target: X lb",
  `WorkoutGenerator+Prescription.swift:63`, e1RM with a rep-band remap and
  autoregulation) and the log pill ("SUGGESTED · X",
  `LogScreenHelpers.swift:39` into `ProgressionSuggestion.suggest`, last
  session plus a 5 lb or personal step) can show different numbers for one
  lift.
- Two deload clocks: `SeasonPhaseBadge` (`SeasonPhaseBadge.swift:192`) and
  the season generator (`SportSeasonGenerator.swift:726`,
  `WorkoutGenerator.swift:219`) read calendar math
  (`MesocycleProgression.status`, week of phase mod 4 or 6), while the
  planner deloads through `PlanArc` (`PlanStore+Generation.swift:20-61`).

Done means: Progress opens on a 12-month calendar that shows each phase, its
focus, its deload weeks and where the user is; the focus picks which authored
routines serve; one load number per lift everywhere; one deload clock.

## Parts

1. **Season months.** Per sport, the months the season runs (for example
   December to March). In-season is those months; pre-season is the 8 weeks
   before; off-season is the rest. `peakDate` still drives event prep and
   taper. A sport with no months set keeps today's manual phase.
2. **Season timeline.** A pure function from season months, peak date and a
   date to a phase, and from a start date to 12 months of phase blocks.
   `seasonForPlanner` reads it when months are set.
3. **Focus per phase.** Each phase carries one focus (sport, strength, size,
   endurance), defaulting to sport. The current phase's focus replaces the
   global `trainingGoal` everywhere it is read today. Changing a focus takes
   effect at the next plan build.
4. **Focus picks routines.** The authored selector ranks the user's sport
   routines whose `routines.goal` matches the focus first, then general-fitness
   routines with that goal. Sport focus is today's behavior. Sport practice
   days stay as written. A focus with no servable routine for the user's
   equipment is not offered.
5. **Size routines.** At least 8 authored hypertrophy routines (25 minutes or
   more, all phase labels, general-fitness) and at least 4 general-fitness
   endurance routines, through `db/source`.
6. **Goal lifts get priority.** On complement days, a movement that trains an
   active `UserGoal`'s lift is weighted up in the pool.
7. **One load rule.** The log pill calls the plan-note core. The personal step
   only rounds the result. Hangboard keeps its own path.
8. **One deload clock.** `PlanArc` gains a forward projection. The badge, the
   season generator and the calendar read it. The calendar cycle in
   `MesocycleProgression` goes; taper and peak math stays.
9. **Year calendar.** First card on Progress, replacing the full
   `SeasonPhaseBadge` at `ProgressScreen.swift:236`. Twelve months of phase
   blocks with focus labels, deload weeks and a "you are here" mark. Tapping a
   block opens its dates, its focus (changeable there) and what it builds.
   The compact badge on Week shows phase and focus and opens the calendar.
   Today keeps its sport and phase eyebrow and gains nothing (tab horizon
   rule, 2026-08-29).

## Data and update cadence

| Part | Source | Updates |
|---|---|---|
| Season months, focus per phase | `TrainingMemory`, set in the season editor, onboarding and the phase sheet | when the user edits them |
| Phase for a date, 12-month blocks | season months plus `peakDate` | computed on read |
| Deload weeks ahead | `PlanArc` projection over `WeekPlanSnapshot` history | each plan build and each Progress open |
| Routine ranking by focus | `routines.goal` in coach.db | each plan build |
| Goal lift priority | `TrainingMemory.userGoals` | each plan build |
| Load target | top sets, `ProgressionDecision`, autoregulation | each saved set |

All of it stays on device, joins the backup envelope and the erase.

## Gates

- Size is selectable only after part 5 lands and at least one size routine
  is servable for the user's equipment.
- A sport with no season months set shows today's phase on the calendar as
  one open-ended block, with a link to set the months.
- The deload switch (part 8) ships only with `SeasonInvariantTests`,
  `GeneratorWeekInvariantTests` and `SeasonFidelityTest` green.

## Out of scope

Tiers 3 to 8 (volume ledger, pattern ledger, cardio, recovery, adaptability
tests, tracking cards); new goal templates; a second focus at the same time;
the user-model lift-trend chart (stays behind its 30-pair gate); anything on
Today; goals rewriting written sport rows (ruled out 2026-12-03).
