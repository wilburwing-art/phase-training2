# Brief: program quality 2.2, size and general endurance routines

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 2.2. Spec part 5 in
`PLAN-program-quality.md`.

## Problem

A size or endurance focus (2.1) has nothing to serve. Measured 2026-12-14:

```
sqlite3 db/coach.db "select r.goal,count(*) from routines r join routine_sports rs on rs.routine_id=r.id join sport_categories s on s.id=rs.sport_id where s.slug='general-fitness' and r.duration_minutes>=25 group by 1"
strength|2
```

No hypertrophy and no endurance routine is tagged to `general-fitness`.

## Skills to load first

- `phase-training-coachdb-add-exercise-source-pipeline` (source JSON, `tags` is a JSON string, build_db)
- `phase-training-authored-routine-serving` (the three serving gates)
- `validate-new-rows-against-schema-checks`
- `phase-training-accessory-layer-slug-and-difficulty-traps`

## Files to touch

- New script `scripts/db/distill_general_size_endurance.py`, modelled on
  `scripts/db/distill_easy_strength.py`. Idempotent: it removes its own
  routine ids (and their `routine_exercises` / `routine_sports` rows) before
  appending, so a second run changes nothing.
- `db/source/routines.json`, `db/source/routine_exercises.json`,
  `db/source/routine_sports.json` (written by the script)
- `db/coach.db`, `PhaseTraining/Resources/coach.db` (written by `python3 scripts/db/build_db.py`)
- No Swift files. No new exercises: use existing `exercises.json` rows only.
  No `xcodegen generate` needed.

## Content

Ids: routines from `max(id)+1` (585 today), `routine_exercises` from
`max(id)+1` (2980 today). Tag every routine to `general-fitness` only
(`sport_categories.id` 755). Do not tag them to other sports.

Every routine must clear the serving filter in `CoachDatabase.authoredRoutineIds`:
`duration_minutes >= 25`, 3 or more exercises, goal `hypertrophy` or `endurance`.

**8 hypertrophy routines** (goal `hypertrophy`):
- phases: 2 each of `off_season`, `base`, `build`, `maintenance`
- difficulty: at least 2 each of beginner, intermediate, advanced
- equipment: at least 5 gym (barbell/cable/machine), at least 2 dumbbell-only
  (environment `home`), at least 1 bodyweight-only (bands allowed)
- method: standard hypertrophy programming. Full-body and upper/lower or
  push/pull/legs splits, 6 to 8 exercises, compound first then isolation,
  3-4 sets, 6-12 reps on compounds, 10-20 on isolation, 60-120 s rest,
  RIR 1-3 in notes. A `build` routine can use `sets_by_week` to add a set
  across weeks (volume ramp); `maintenance` routines carry lower volume
  (2-3 sets) since they serve in-season.
- `source_name`: name the method, app-voiced, e.g. "Hypertrophy, upper/lower
  split: compound then isolation, 6-12 and 10-20 rep bands, 1-3 RIR (Phase
  Training distillation of standard bodybuilding programming, 2026-12-14)".
  No third-party program names or author names in `name` or `description`.

**4 endurance routines** (goal `endurance`), strength-endurance and circuits:
- phases: one each of `off_season`, `base`, `build`, `maintenance`
- difficulty: one beginner, two intermediate, one advanced
- equipment: at least 1 bodyweight-only, at least 1 gym
- method: circuits or supersets (`superset_group`), 12-20 reps or timed
  work (`duration`), short rest (30-60 s), 25-40 minutes.
  `source_name` names the method in the same style.

Every routine: a real `name`, `slug` (unique, check against existing), a
`description` in plain English, `frequency`, `environment` in the CHECK set,
`time_commitment`, `tags` as a JSON string including "general-fitness" plus
"hypertrophy" or "endurance", `created_at`/`updated_at` "2026-12-14 00:00:00".
Keep every key the existing rows carry.

Check the duration you set against the work: sets x (work + rest) summed
should land within 10 minutes of `duration_minutes` (the selector narrows by
estimated minutes, `durationTolerance`).

## Behaviour change to record, not fix

A user whose primary sport is General Fitness rotates through every
`general-fitness` routine for the phase. After this item their rotation
includes these 12 until 2.3 ranks by focus. Report it; do not gate it.

## Done

1. `python3 scripts/db/build_db.py` succeeds; `scripts/db/verify_coachdb_sync.sh` passes.
2. The query above prints hypertrophy 8 or more and endurance 4 or more.
3. Running the distill script twice leaves `git diff --stat db/source` unchanged after the second run.
4. `python3 scripts/db/audit_inherited_injury_fit.py` run, output reported (general-fitness lines).
5. `AuthoredRoutineTests` and `SportCatalogSlugTests` pass on slot A.
   If an `AuthoredRoutineTests` case pins the general-fitness rotation to
   specific ids and fails, report it with the assertion; do not edit the test.

## Slot

Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`.
Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` first.
Run `xcodegen generate` only if `PhaseTraining.xcodeproj` is missing.
Log to a file and grep:
`grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" <log>`

Do not commit. Final report: files changed, routine ids with goal/phase/
difficulty/environment/duration, test classes with pass counts, the audit
output, and any decision you made on something this brief left open.
