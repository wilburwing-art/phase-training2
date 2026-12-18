# Brief: workout generator 2.2, full body and upper/lower content

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 2.2.
Spec: `PLAN-workout-generator.md` (Templates in the first release).
Built by the lead without a builder. Skill: `phase-training-coachdb-add-exercise-source-pipeline`.

## Data

`db/source/session_templates.json` and `session_template_slots.json`: Full body A
(squat lead), B (hinge lead), C (horizontal push lead), Upper A, B, Lower A, B, each
as `-general`, `-size` and `-strength`. 21 templates, 149 slots. Names are shared
across objectives; the objective column carries the version.

Prescription by slot role (sets x reps, rest s, RPE):

| Role | Strength | Size | General |
|---|---|---|---|
| lead | 3 x 3-5, 180, 8 | 3 x 6-10, 120, 8 | 3 x 6-8, 150, 7.5 |
| main | 3 x 5-8, 120, 8 | 3 x 8-12, 120, 8 | 3 x 8-10, 120, 7.5 |
| compound accessory | 2 x 8-10, 90, 8 | 3 x 10-12, 90, 8.5 | 2 x 10-12, 90, 8 |
| isolation | 2 x 10-12, 60, 8 | 3 x 12-15, 60, 9 | 2 x 12-15, 60, 8 |
| core, carry | 2 x 8-12, 45, 7 | 2 x 10-12, 45, 7.5 | 2 x 10-15, 45, 7 |

Size changes from the table: Full body A lateral delt 2 sets, Full body B gets a
2-set horizontal push accessory and 2-set rear delt, Full body C gets a calf
slot (size only), Upper A lead 4 sets, Upper B incline main 4 sets. These keep the 3-day size
week under the shoulder and triceps ceilings and lift the 4-day chest to its floor.

Every template ends on a required core (or carry, Lower B) slot: fit to time drops
optional slots from the end, and trunk work would otherwise be the first cut.

## Swift

- `SessionTemplate.Slot.estimatedSeconds`: sets x (3 s x top rep + 15 s + rest).
  `SessionTemplate.estimatedMinutes(_:)` and `requiredSlots`.
- `SetLedger.credit(of:)`: the per-bucket credit of one set, pulled out of `add`
  unchanged so the template check and the ledger count the same way.

## Done

`SessionTemplateTests`: 21 ids, required slots within 30 minutes, whole template
within 75, a required core or carry slot, no leg slots on upper days and no upper
press or pull on lower days, the 3-day split inside every 1.6 band at 60 minutes
(intermediate) for each objective, every split reaching every floor. Ceilings for
4 to 6 days print as `SET_BANDS` lines and wait on the Phase 0 owner line.
