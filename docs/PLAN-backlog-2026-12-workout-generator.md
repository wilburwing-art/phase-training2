# Backlog: workout generator (December 2026)

Spec: `PLAN-workout-generator.md`. Written 2026-12-16 against commit 9bdc70bf.
Line numbers come from a static read on that date; re-measure before building.

Test command for every item below (one class at a time, full log to a file):

```
xcodebuild test -project PhaseTraining.xcodeproj -scheme PhaseTraining \
  -destination 'id=<UDID from xcrun simctl list devices available>' \
  -only-testing:PhaseTrainingTests/<Class> > /tmp/wg.log 2>&1
grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" /tmp/wg.log   # expect no output
```

27 build items, 57 h, plus one owner review (5.2). Hour tags
compare item size. Measured pace: the program quality backlog's 45 items
landed in 63 h from first to last commit, about 1.4 h each, which puts this
one near 35 h of continuous `/next` time.

Until 5.2 passes, all new serving code sits behind `slot_generator_enabled`,
default off. The written-programs-first rule does not block these items: the
owner approved building this path on 2026-12-16.

## Phase 0: owner decisions

- [x] **Sport days (owner decision).** Stay written. The generator covers complement days and no-sport weeks. Answered 2026-12-16: A.
- [x] **People with no sport (owner decision).** Let them in with General Fitness as the main sport, served full body and upper/lower weeks. Answered 2026-12-16: A.
- [x] **Blind review (owner decision).** The owner alone. Answered 2026-12-16: B.

Defaults recorded without asking: a no-sport user has no season months and
deloads on the `PlanArc` clock; a sport focus on a no-sport user means the
general version of a template; double progression applies to generated rows
only, inside `LoadRule`, so every screen still shows one number.

## Phase 1: data the engine can be judged on

- [x] **1.1 Weekly drift check builds again (1 h, logic, builder).** The 2026-12-14 run failed: `scripts/eval/weekly_checks.sh` deletes every test file except `GeneratorWeekInvariantTests.swift`, which now calls `ArcPosition.sweep(week:)`, defined in `MesocycleProgressionTests.swift`. Keep that file in the `find` exclusion for both worktrees. Done: a run of the script writes an "N of M grid days changed" line under Generator drift. Done 2026-12-16 (no test: verified by a full run of the script, exit 0, which wrote "18337 of 48824 grid days changed" for `c78888f6` to `74e45536`).
- [x] **1.2 Weekly set ledger (2 h, logic, builder-heavy).** New pure `Data/SetLedger.swift`: hard sets per `MuscleBucket` and per pattern group (knee, hinge, push, pull, core and carry) for a `WeekPlan` and for logged sessions. Primary counts 1, secondary 0.5, stabilizer 0. Take the highest role per bucket, so an overhead press tagged `shoulders` and `delt-anterior` counts once. A planned row under RPE 7 does not count; a logged set with no RPE does. Covers the ledger part of ROADMAP tiers 3 and 4. Load: `phase-training-generator-context-dead-and-broken-signals`. Done: new `SetLedgerTests` (bench gives triceps half credit, overhead press counts once, warm-ups excluded). Done 2026-12-17: SetLedgerTests 12/12. Only strength and power movements count, a "6-7" range counts, and a logged set with more than 3 reps in reserve does not. Brief: `docs/briefs/workout-generator-1.2-set-ledger.md`.
- [ ] **1.3 Vetted movements per slot (3 h, logic, builder-heavy).** New `db/source/slot_movements.json` and a `slot_movements` table in `_schema.sql` and `build_db.py`: exercise id, slot kind, tier (lead, main, accessory), minimum experience. Slot kinds: squat, hinge, horizontal push, incline push, horizontal pull, vertical push, vertical pull, single leg, hamstring isolation, quad isolation, glute, lateral delt, rear delt, biceps, triceps, calf, core, carry. Draw on all 600 exercises, starting from the 70 `general-fitness` rows of `sport_movements`. Leave out sport drills, rehab and elite movements. Load: `phase-training-coachdb-add-exercise-source-pipeline`, `phase-training-staples-broad-vs-canonical`. Done: `scripts/db/test_build_db.py` covers the table, and new `SlotMovementTests` finds every kind non-empty for a full gym at every experience level.
- [ ] **1.4 Muscle tag audit on the vetted list (2 h, logic, builder-heavy, after 1.3).** New `scripts/db/audit_slot_muscles.py` flags rows with no primary, three or more primaries, or a primary that does not match the slot kind. Fix in `exercise_muscles.json` or record the exception with a reason. Done: the script exits 0 and `SetLedgerTests` passes.
- [ ] **1.5 Thin slots for little equipment (3 h, logic, builder-heavy, after 1.3).** A rough query on 2026-12-16 found no bodyweight beginner option for vertical push, vertical pull, biceps or triceps, and one squat; dumbbells plus a bench had no beginner vertical pull. Add real catalog exercises where they exist. Where none can exist without a bar, name the fallback kind in `slot_movements.json`. Invent no exercise to fill a cell. Done: `SlotMovementTests` covers bodyweight, dumbbells plus bench, bands and full gym at three levels; each cell has two options or a declared fallback.
- [ ] **1.6 Weekly set bands (1 h, logic, builder-heavy, after 1.2).** New `Data/WeeklySetBands.swift`: floor and ceiling per bucket for strength, size and general, scaled by experience. Start from the owner's 2026-12-16 ranges for size (chest 8 to 14, back 10 to 16, quads 8 to 14, hamstrings, glutes and shoulders 6 to 12, arms and calves 4 to 10), and cite a published source for each change or for the strength values. Done: new `WeeklySetBandsTests`.
- [ ] **1.7 Schema docs match the code (1 h, docs, builder).** Found in 1.1: `bash scripts/schema/gen_docs.sh --check` exits 1 in the 2026-12-16 weekly report because `docs/schema/codable-models.md` is stale (`planClock` is one missing row). Run `bash scripts/schema/gen_docs.sh` and commit the regenerated docs. Done: the `--check` run exits 0 (no test class: docs only).
- [ ] **1.8 The sync guard leaves coach.db as it found it (1 h, logic, builder).** Found in 1.2: `scripts/db/verify_coachdb_sync.sh` rebuilds `PhaseTraining/Resources/coach.db` in place, so a passing run leaves the tracked file modified (same content, different bytes). `/next` reads a modified file under `PhaseTraining/` as an unfinished item. When the digests match, put the committed bytes back, but only if the file was clean before the run; a mismatch keeps the rebuilt file. Done: on a clean tree the script exits 0 and `git status --short -- PhaseTraining` prints nothing; with an uncommitted `coach.db` the script never discards it (no test class: check both by running it).

## Phase 2: templates

- [ ] **2.1 Template model and storage (2 h, logic, builder-heavy, after 1.3).** `db/source/session_templates.json`, its tables, and `Data/SessionTemplate.swift` (id, objective, ordered slots with kind, tier, sets, reps, rest, RPE, required, fallback kinds). `build_db.py` rejects an unknown slot kind, an out-of-order template or one with no required slot. Done: `test_build_db.py` and new `SessionTemplateTests`.
- [ ] **2.2 Full body and upper/lower content (3 h, logic, builder-heavy, after 2.1).** Full body A, B, C, Upper A, B, Lower A, B, each in strength, size and general. Required slots fit 30 minutes; optional slots fill to 75. Done: `SessionTemplateTests` checks each template's minutes and that each split lands inside the 1.6 bands at 60 minutes for an intermediate.
- [ ] **2.3 Complement templates (2 h, logic, builder-heavy, after 2.1).** One per `ComplementFocus` (`SessionMix.swift:151`), keeping its muscle emphasis and title. Done: `SessionTemplateTests` finds a template for every case; leg slots appear only in the focuses that train legs today.
- [ ] **2.4 Split chooser (1 h, logic, builder-heavy, after 2.2).** New `Data/SplitPlan.swift`: days per week, focus and lift index to a template id, per the spec's table. Pure, so a moved day keeps its template. `WorkoutFocus.lift` stays for sport users. Done: new `SplitPlanTests` for 1 to 6 days.

## Phase 3: selection and prescription

- [ ] **3.1 Slot filler, filters (2 h, logic, builder-heavy, after 1.5, after 2.1).** New `Data/SlotFiller.swift`: the spec's hard filters, returning for each dropped candidate the filter that dropped it. An empty slot tries its fallback kinds, then drops if optional or fails the session if required. Done: new `SlotFillerTests`, one per filter, plus injury and equipment together.
- [ ] **3.2 Score and seeded top three (3 h, logic, builder-heavy, after 3.1).** The spec's weights in one table. Lead slots pick once per training block; accessory slots pick per week. Each row stores its slot kind and its highest scoring factor. Load: `phase-training-generator-bias-weight-pool-not-reorder`. Done: `SlotFillerTests` (same inputs give the same session, lead lifts hold for weeks 1 to 3, a disliked or sunk movement never beats a neutral one).
- [ ] **3.3 Fit to time (2 h, logic, builder-heavy, after 3.2).** Drop optional slots from the end, then trim sets to the template floor. Required slots never drop. Load: `phase-training-duration-budget-drop-logic`. Done: new `SlotSessionFitTests` for 30, 45, 60 and 75 minutes; a shorter session never adds a movement.
- [ ] **3.4 Double progression inside the load rule (3 h, logic, builder-heavy).** `LoadRule.target` takes an optional rep band. With one, hold the load until every working set reaches the top of the band, then step up and return to the bottom. `LastAttempt` (`GeneratorContext.swift:191`) keeps only the best reps, so add the lowest reps across working sets. Written rows pass no band and are unchanged. Load: `phase-training-prescription-precedence-and-dual-path`. Done: `LoadRuleAgreementTests` cases where 10, 10, 9 holds and 12, 12, 12 steps up; `ProgressionSuggestionTests` and `ProgressionDecisionTests` pass.
- [ ] **3.5 Weekly balance (3 h, logic, builder-heavy, after 1.6, after 3.3).** Build the week, read `SetLedger`, then add or trim accessory sets toward the bands. Keep the climber push to pull balance and `SessionMix.pushFloor`. Written sport sets count and are never edited. Done: new `SlotWeekTests`, plus `GeneratorWeekInvariantTests` push floor and climbing ratio cases run on the new path.
- [ ] **3.6 Same-day changes and deload (2 h, logic, builder-heavy, after 3.3).** Soreness, low energy, a time chip and the `PlanArc` deload adjust a filled session without refilling unaffected slots. A deload week repeats the week before's movements. Done: `SlotWeekTests` for each, and `RecoveryWeekProbeTests` passes.

## Phase 4: nothing bad gets through

- [ ] **4.1 Session validator (3 h, logic, builder-heavy, after 3.5).** New `Data/SessionValidator.swift` with the spec's nine hard checks, sharing no code with `SlotFiller`, so a filler bug cannot hide itself. Done: new `SessionValidatorTests` with one hand-broken session per check, each caught by that check.
- [ ] **4.2 Flagged serving with a written fallback (2 h, logic, builder-heavy, after 4.1).** In `WorkoutGenerator.buildLift`, behind `slot_generator_enabled` (default off, off in release): template, fill, validate, serve. A failure serves the best fitting written `general-fitness` routine, checked for the same equipment and injuries, and records the failed check for the sweep. If no routine fits either, show the existing "No session fits" day. Load: `phase-training-authored-routine-serving`. Done: new `SlotServingTests`; `WorkoutGeneratorTests` and `GeneratorWeekInvariantTests` unchanged with the flag off.
- [ ] **4.3 Full sweep (3 h, logic, builder-heavy, after 4.2).** New `SlotSweepTests`: focus by days by minutes by equipment by experience by injury by sport family by weeks 1 to 4. Prints cells covered, hard failures by check, and fallback share per cell. Fails on any hard failure in a served session, on zero cells, or on a fallback share over 5% where equipment is at least dumbbells and a bench. Load: `phase-training-generator-sweep-harness-silent-exhaustion`. Done: it passes and its summary is in the item's brief.
- [ ] **4.4 Why this exercise (2 h, UI, builder, after 3.2).** Tapping a generated row's detail shows one line from the stored slot kind and factor, for example "Main squat for today, held for this block so you can track it". Fixed strings, no language model. Done: new `SlotReasonTests` covers every kind and factor.

## Phase 5: proof

- [ ] **5.1 Blind review pack (2 h, logic, builder, after 4.3).** New `scripts/eval/review_pack.py` plus a test that dumps sessions: 10 generated and 10 written strength or size sessions matched on focus, equipment and length, shuffled, in one format with no titles or sources. One page per session: score 1 to 5, and "no coach would write this" yes or no. The answer key goes in a separate file. `--score` prints both means and any marked session. Done: a Python test for shuffling, title removal and scoring.
- [ ] **5.2 Owner scores the pack (owner decision, owner action, after 5.1).** About 2 minutes a session, 40 minutes in all (estimate). Pass: generated mean at least the written mean, and no generated session marked. A fail adds items to phase 2 or 3 and needs a fresh pack.

## Phase 6: release

- [ ] **6.1 Turn it on for complement days (2 h, logic, builder-heavy, after 5.2).** Remove the flag and the demand-weight complement path it replaces in `SportSeasonGenerator` and `WorkoutGenerator.buildLift`, including the climber rebuild loop. The engine's sport-session path stays for beginners and unfilled seasons. Done: `SeasonInvariantTests`, `SeasonFidelityTest`, `GeneratorWeekInvariantTests` and `SlotSweepTests` pass.
- [ ] **6.2 General Fitness can be planned (3 h, logic, builder-heavy, after 6.1).** `SportCatalog.isPlannable` accepts `general-fitness`; every lift day reads `SplitPlan` and none is a sport session; `migrateToSupportedSportGate` stops sending those users back to onboarding. Load: `phase-training-season-engine-wire-into-app`. Done: `PlannerTests` cases for 2, 3 and 4 days, `FilterCompositionTests`, and `SeasonFidelityTest` migration cases updated.
- [ ] **6.3 Onboarding and Profile for no sport (2 h, UI, builder, after 6.2).** A "No sport, general fitness" choice first on `OnboardingSportsScreen` and in `SportsEditorSheet`. Season months and sport day questions are skipped for it. Done: `OnboardingSportGateUITests` picks it and reaches a planned week.
- [ ] **6.4 Rewrite the standing rule (1 h, docs, builder, after 6.1).** Put the spec's new wording in `.claude/commands/roadmap.md`, `gaps.md` and `spec.md`, ROADMAP.md's program quality section and `docs/WORKFLOW.md`. Done: a grep for "never writes a workout" returns only this backlog, the spec and dated records.
