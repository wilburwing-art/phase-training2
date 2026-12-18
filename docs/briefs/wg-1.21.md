# Brief: workout generator 1.21, variant rows describe a different lift

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.21 (line 58). Read it first.

## Skill to load

`phase-training-coachdb-add-exercise-source-pipeline` (edit the source JSON, rebuild, never touch `Resources/coach.db` by hand).

## Problem

Rows 1112 to 1182 in `db/source/exercises.json` (71 rows) were made by swapping an equipment word into another exercise's text. The text fields can describe the wrong movement or the wrong implement.

## Fields to read and fix per row

`description`, `instructions`, `cues` (a JSON list), `regression`, `progression`, `home_variation`, `time_efficient_variation`, `common_compensations`, `injury_prevention_notes`. Leave every other field alone. Names and slugs stay as they are (history is keyed by name).

## Method

1. For each of the 71 rows, read the text against the name and its rows in `exercise_equipment.json` (join `equipment.json` for names).
2. Rewrite what is wrong. Where a base exercise exists (same movement with another implement, e.g. 1160 Barbell Bulgarian Split Squat against the dumbbell or bodyweight Bulgarian split squat), take the movement facts from it and adapt the implement.
3. Start with the rows referenced in `db/source/slot_movements.json`.
4. Known cases from the item (all must be fixed):
   - Wrong lift: 1160, 1161, 1162 (Bulgarian split squat: rear foot on bench); 1128 (straight-arm pulldown: arms stay near straight, hinge at shoulders); 1177, 1178 (glute bridge: weight across the hips, lying on the floor; progression must stay in the bridge or hip thrust family, never a deadlift).
   - Wrong implement: 1115, 1122, 1152, 1159, 1165, 1167, 1170, 1171 tell a dumbbell or kettlebell user to hold or place a bar; 1163, 1164 cue "DBs at sides"; 1119 says "do not bang dumbbells"; machine rows 1132, 1136, 1148, 1175 say to hold the machine or put it over the hips.
   - Broken joins such as "Smith Machineshoulder press" (1117). Grep all 71 for `[a-z][A-Z]` joins and lowercase-glued equipment words.
   - Self-referencing regression (1112's regression is "Smith Machine bench press", i.e. itself). Fix any row whose regression or progression names the row itself.
5. Keep text short and in the same voice as the base rows. Plain cues, lowercase, 3 to 5 items.

## Tests to add

- `scripts/db/test_build_db.py`: a case that loads `db/source/exercises.json` plus `exercise_equipment.json` / `equipment.json`, and for every exercise (all 600+, not only the 71) whose equipment holds no bar (Barbell, EZ-Bar, Trap Bar, Smith Machine, Squat Rack with barbell, any equipment name containing "Bar"), asserts that `instructions`, `cues` and `description` do not match `grip the bar`, `hold the bar`, `the bar` used as a held object, or `Bar on back` (case-insensitive). Exempt rows whose equipment includes Cable Machine or a machine with a bar attachment (lat pulldown, cable attachments). If the case flags rows outside 1112 to 1182, fix those rows too if they are plain text errors; otherwise list them in the final report.
- `PhaseTrainingTests/CoachDatabaseTests.swift`: a case that loads exercises 1160, 1161, 1162 from `CoachDatabase` and asserts each one's instructions mention the rear foot (`rear foot` case-insensitive).

## Done

- `python3 scripts/db/build_db.py` rebuilt `db/coach.db` and `PhaseTraining/Resources/coach.db`.
- `python3 -m unittest scripts/db/test_build_db.py` (or however the file runs; check its header) passes.
- `bash scripts/db/verify_coachdb_sync.sh` exits 0.
- `CoachDatabaseTests` and `ExerciseEmbeddingsTests` pass, one class per run, full log to a file, grepped per CLAUDE.md.

## Slot

Slot A: iPhone 17 Pro, UDID `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first xcodebuild. Pass `-destination 'platform=iOS Simulator,id=3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2'`.

## xcodegen

You run `xcodegen generate` once before building (no new Swift files expected, but the project file may be stale).

## Files to touch

`db/source/exercises.json`, `db/coach.db`, `PhaseTraining/Resources/coach.db` (both by build_db only), `scripts/db/test_build_db.py`, `PhaseTrainingTests/CoachDatabaseTests.swift`. Nothing else. Do not commit.

## Final report

One message: rows changed (id list), the test cases added, test classes run with pass/fail counts, any row outside 1112 to 1182 the new check flagged, and any judgment call you made.
