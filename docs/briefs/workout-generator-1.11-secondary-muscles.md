# Workout generator 1.11: secondary muscle tags on the vetted list

Backlog: `docs/PLAN-backlog-2026-12-workout-generator.md` 1.11.

Files: `scripts/db/audit_slot_muscles.py`, `scripts/db/test_audit_slot_muscles.py`, `db/source/exercise_muscles.json`, `PhaseTraining/Resources/coach.db`, `PhaseTrainingTests/WeeklySetBandsTests.swift`.
Skill: `phase-training-coachdb-add-exercise-source-pipeline`.
Slot A, built by the lead. Must pass: the audit, its Python tests, `SetLedgerTests`, `MuscleFreshnessTests`, `AuthoredRoutineTests`, and the other classes that read muscle tags.

## Measured 2026-12-17

49 of 204 rows flagged by the new check. Missing helper: biceps on 3 of 22 horizontal pulls, lower back on 6 of 20 hinges, hamstrings on 17 of 22 single-leg rows and 2 of 12 glute rows.

## Rulings

- `KIND_HELPERS` names the helpers every movement of a kind must credit, as a primary or a secondary, and the other secondaries it may have.
- A muscle that only braces is a stabilizer, which the ledger does not count. This moves core on squats, glute bridges, the knee push-up and the handstand push-up, the abdominals on front squats, the back on the safety-bar squat, upper traps on five overhead presses, traps on two lateral raises, obliques on the single-arm landmine row, and hip flexors on the reverse Nordic curl. Their near twins already had it that way or had no tag.
- Hamstrings become a secondary on every lunge, split squat, step-up and single-leg squat. Cossack squat and lateral lunge are recorded exceptions.
- Hamstrings stay optional on squats: upright and machine squats leave them out.
- Cable Straight-Arm Pulldown loses biceps and is a recorded exception. If the tag comes back, the exception goes stale and the audit fails.
- Diamond Push-Up gains the front delt to match Close-Grip Push-Up. The check does not flag this one.
- Secondary exceptions sit in their own table, so a reason for a row's primaries cannot hide a secondary flag.
- The sample upper/lower size week in `WeeklySetBandsTests` rose to 13 hamstring sets, over the owner's ceiling of 12, once split squats counted. The ceiling stays and the sample week drops one leg curl set. Templates in 2.2 meet the same limit.

Differences the check allows are in 1.17.
