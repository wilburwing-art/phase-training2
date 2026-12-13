---
name: phase-training-behavior-signal-inventory
description: Map of every user-behavior signal phase-training2 captures (did / chose / looked), where each lives, and which are consumed by anything. Trigger when scoping recommendations, personalization, "predict what the user wants", "learn from what they search or swap", or any feature that reads user behavior into the planner or coach. Records that the explore tier is captured per browse visit as ExploreSession (A3), the affinity tier feeds the season engine comparator (A1), planned-vs-actual is frozen per session as DayOutcome (A2), and PatternEngine (A4) reads them into weekly-check-in suggestions. Skip for generator inertness questions (phase-training-season-engine-sidelines-adaptive-layer) or how to bias the slot picker (phase-training-generator-bias-weight-pool-not-reorder).
when-to-use: Before designing any behavior-driven recommendation or ranking in phase-training2, so the scan of what is already captured is not redone from scratch.
---

# Behavior signals in phase-training2 (surveyed 2026-09-25)

Three tiers by strength. Read the "consumed" column before proposing capture: most of the
work is wiring, and the one tier with no capture is the weakest signal.

| Tier | Signal | Lives in | Consumed by |
|---|---|---|---|
| Did | Completed sessions, sets, loads | `SavedSession` (SQLite via `UserDatabase+Sessions`) | priorBest / lastAttempt, coach context |
| Did | Abandoned workout + typed `AbandonReason` | `pt_abandoned_workouts`, 90-day window | by reason (re-checked 2026-12-12): `timeOut` and `equipmentUnavailable` feed `PatternEngine` rules; `pain` pre-fills a coach check-in (`LogScreen.abandonWorkout`); `feltOff`, `motivation`, `other` reach only the coach context line (`CoachContext.swift:390`) |
| Did | Planned vs actual per saved session (`DayOutcome`: asPlanned / modified / switched / unplanned / abandoned, swap pairs, drops, sets) | `pt_day_outcomes` on PlanStore, 90-day window, since 2026-09-25 | `PatternEngine` (A4): session-length and dropped-exercise rules; coach PATTERNS block |
| Did | Missed workout + `MissResolution` | `pt_missed_workouts`; `SkipStreakDetector` | Planner softens rotation; coach |
| Chose | Swap away X into Y | `TrainingMemory.exerciseAffinities`, `swapAwayCounts` (writers: `LogScreen`, `TodayScreen+TemplateEditor`, `DayWorkoutPreviewSheet`, `ExerciseActionSheet`) | season engine, via `AthleteState.exerciseAffinities`, read straight from memory (re-checked 2026-10-28). The parked `GeneratorContext` copy stays zeroed. |
| Chose | Wheel / override switch to saved or sample workout | `overrides.customRoutineByDate` (resets Mondays); frozen per trained session as `DayOutcome.switchedRoutineId` since 2026-12-12 | plan application; `PatternEngine` `switchedRoutine` rule (3+ trained switches to one saved workout in 28 days offers a pin that orders Today's wheel and the override sheet). Sample and showcase stops never count |
| Chose | Add an exercise to a planned workout (`appendExercise`, Today editor and `DayWorkoutPreviewSheet`) | `TrainingMemory.addCounts` via `MemoryStore.recordAdd(name:)` since 2026-12-12; every third add of one name gives +1 `exerciseAffinities`. LogScreen adds record nothing here; they reach rotation once logged | through `exerciseAffinities`: season engine comparator, swap picker order. Authored sessions stay as written |
| Chose | Hand-built routines | `pt_custom_routines` | wheel options; never read as a preference |
| Looked | Search terms, library browse, detail opens, routine previews, and what converted | `explore_sessions` in `UserDatabase` (A3, 2026-09-26): one `ExploreSession` per surface visit via `ExploreRecorder` | `PatternEngine` viewed-routine rule (A4); never sent to the coach |

## Facts that change the design

- **Only the context copy of affinities is parked; the engine reads them from memory.** `GeneratorContext.from(... includeParkedSignals:)`
  zeroes `exerciseAffinities`, `recentSoreAreas`, `stagnantExercises` unless true, and no
  production caller passes true (grep `includeParkedSignals: true` hits tests only). Comment
  T2-11 at `GeneratorContext.swift:244` says why: `buildStagnantExercises` walks four weeks of
  sessions computing Epley 1RMs per regen. Unparking costs regen time; measure before flipping.
- **Planned-vs-actual is persisted as `DayOutcome` (A2, 2026-09-25)**, frozen at save time.
  Do not rebuild it from `pastPlans`: `snapshotCurrentPlan` replaces the week's snapshot on every
  capture and `overrides.displacedPlanByDate` resets every Monday, so a read-time derivation
  loses the switched days. Logged rows keep the planned id (`gex-<GeneratedExercise.id>`)
  through a mid-session swap, which is how swaps are paired.
- **`feltOff` and `motivation` abandons stay coach-only (owner decision 2026-11-18, 11d Phase 0 #3).**
  No PatternEngine rule reads them. A rule for them was offered (a candidate beside the
  `.timeOut` rule, accepted through `acceptSuggestion`) and turned down; reopen it only with a
  new owner decision.
- **Sample sessions on the wheel are demos.** A switch onto one is plan rejection, never a
  preference for that sample's contents. Filter them before counting wheel switches.
- **Explore intent converts or it does not count.** A search while swapping may be a
  library-existence check. `ExploreSession.conversions` carries the conversion with the query
  in force; weight those, and treat zero-result or partial-tier queries as catalog-gap reports.
  A new browse surface adds one `@State ExploreRecorder`, calls it at reload / open / pick,
  and flushes in `.onDisappear`; `ExercisePickerSheet` REQUIRES a `conversion:` kind so a new
  caller cannot mislabel picks. Under XCTest and Previews the default sink is nil.
- **Privacy posture forbids fan-out.** `MemoryStore.swift` header: no backend, no analytics
  SDK, SENSITIVE fields never logged. Any event log is on-device with a rolling window
  (match the 90-day missed/abandoned convention).
- **Direction constraint.** Owner's recorded decision is authored spines, engine as
  within-program assist. Recommendations rank authored routines (118 in coach.db) and
  re-rank `SubstituteExerciseSheet`'s 1,795 curated rows; they never generate. Default the
  coach to asking rather than the planner acting.

Pairs with [[phase-training-generator-bias-weight-pool-not-reorder]] (how to consume affinities),
[[phase-training-personalization-two-axes]] (never derive experience from behavior),
[[scorer-outcome-feedback-loop]] (at personal N, rules and counts beat weights).

Full plan and the next-gen idea list: `PLAN-predictive-recommendations.md` (Part A grounded, Part B unlimited-resources). Iteration order A1 to A4 lives there; do not restate it here.

## Adding a suggestion rule (A4)

Add a candidate builder in `PatternEngine` returning `(Suggestion, qualifier)`. The id must be
stable and must NOT include a value the accept changes (the session-length id once carried the
target, so accepting minted a new id and the same old sessions re-fired it). The qualifier is
re-run on events after an accept, so give each suggestion its event dates. Accept goes through
`PlanStore.acceptSuggestion` using an existing seam. Anything browse-derived stays out of
`CoachContext.patternsSection` unless docs/privacy.md is changed first.

## Shadow twin (B1a, 2026-09-26): built, and NO-GO

`Data/Twin/TrainingLoadModel.swift` (Banister fitness/fatigue per movement pattern) freezes a
`TwinPrediction` on every `DayOutcome.twin`; a DEBUG-only Profile row shows the scorecard.
`TrainingLoadModelTests.test_replay_realFitbodHistory` replays `workout-plan/data/fitbod-history.csv`
walk-forward: last-value baseline 12.20 lb MAE, twin 12.36 (defaults) / 13.41 (fitted, grid
corner) on 39 holdout pairs. By the pre-registered rule B1b (twin-driven readiness) does not
start. Before proposing readiness or "predictive load" work: re-run that replay on a NEWER
export or on accrued in-app `DayOutcome.twin` pairs. Do not re-tune the grid against the same
export until it says GO; that is fitting the test.

**Diagnosed 2026-09-26 (`TwinDiagnosisTests`, defaults, 811 walk-forward pairs):** a tie on
size (37.91 vs 38.04 lb), real signal on DIRECTION (58.1% over 752 moved pairs, ~4.4 SE). The
39-pair holdout could not decide either way, so "NO-GO" meant "undecided on a thin sample".
Two criteria are registered for the 2026-10-24 review (size, and direction on 100+ in-app
pairs with gap <= 7 d); if only direction passes, 1b is a direction signal, never a load.
Lesson for any small-sample verdict here: slice the full walk-forward history and test
direction before calling a model dead, and register any new criterion BEFORE the data that
will judge it exists.

## Imported history as a strength signal (measured 2026-10-29)

`WorkoutCSVImporter` on the real Fitbod export (Desktop `WorkoutExport.csv`, 2016-05 to 2026-03):
5,013 sets and 129 timed workouts in, 235 warm-ups skipped, 57 zero-rep hold rows rejected. Two
facts before touching weight suggestions:
- **Only 1,604 of 5,013 sets (32%) resolve to a catalog id**, and unresolved sets never reach
  `priorBest`. Back Squat, Deadlift, Lat Pulldown, Dumbbell Row and Dumbbell Fly are among the misses.
- **`importedSetsLifetimePeaks()` is the heaviest set EVER**, with no recency, and
  `buildPriorBest` uses it for any exercise never logged natively. That suggests bench 365 lb for 6-10
  reps from a 2017 397x4 when the last 6 months top out at 135x10, and leg press 610 lb against a
  recent 160x4. Natively, `priorBest` is the top set of the most recent session (one set, no decay).
Re-measure with a temporary test that calls `WorkoutCSVImporter.import(url:db:)` on a temp
`UserDatabase`: the simulator can read the host path directly. `FitbodRealCSVSmokeTests` already
exists with the `FITBOD_CSV_PATH` + XCTSkip guard; extend that instead of writing a new probe.

**Resolved in the working tree 2026-10-29 (ship as build 158):** 80 Fitbod aliases plus punctuation
folding take weighted-set match to 93.8%. `ImportUnitCorrection` converts the 2016-2017
pounds-typed-in-kg-mode era (1,472 sets; see the global `unit-era-from-decimal-residue` skill).
`ProvenStrength` (median of the last 3 workouts, discounted for age) replaces both the lifetime-peak
fill and "most recent session top set" in `priorBest`. It also backs the Log/Today pill for
imported-only exercises. `importedSetsLifetimePeaks()` is deleted. `ImportMaintenance` re-applies
names and units to stored imports at launch.


## Recheck 2026-10-31 (after builds 162-166)

- **Post-workout difficulty IS consumed by the planner**, and that is easy to miss
  because the table above lists only coach context for feedback:
  `Planner.applyRecentSignalBias` (`Data/Planner.swift:236`, called at :61) drops one
  lift day after 2+ "too_hard" in 7 days (or 3+ hard sport days) and adds one after
  2+ "too_easy". A gap pass on 2026-10-30 proposed "ease volume after hard days" as
  new work; it was already shipped at day grain. Grep this before proposing any
  fatigue-driven volume change.
- **Captured and read by nothing that changes a plan or a suggestion:** logged RPE
  (not read by `ProgressionSuggestion` or `HistoryProfile`), imported Hevy RPE in
  `imported_sets`, session mood (coach and display).
- **Readers added since (rechecked 2026-12-12):** logged RIR feeds the next load in
  `ProgressionSuggestion.fromHistory` and `suggest` (`easyRIR`); session feel feeds
  `Planner.applyRecentSignalBias` through `feelWeight`; post-workout `hurtAreas`
  ease those muscles in `MuscleRecovery.status`, which `PlanStore` uses for the
  plan's recovery pass (the parked `GeneratorContext.recentSoreAreas` still reads
  it too). Since 2026-12-13 the eased tier (mild soreness, part-recovered, a hurt
  joint) also reaches written days: `AuthoredRoutine.workout(easedBuckets:)` caps
  those rows at RPE 7 and stamps `soreAreas`; before that only engine days read it.
- New signals from 162-166 are all consumed: imported history, `import_name_map`,
  `trainingGoal`, and the personal detraining rate (`HistoryProfile.detraining`).
