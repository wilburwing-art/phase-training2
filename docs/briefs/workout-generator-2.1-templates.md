# Brief: workout generator 2.1, template model and storage

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 2.1.
Spec: `PLAN-workout-generator.md` (Pipeline step 3, Hard checks item 3).
Skill to load first: `phase-training-coachdb-add-exercise-source-pipeline` (source JSON, build_db, both coach.db copies).

## What to build

### Data (two source files, the routines/routine_exercises pattern)

- `db/source/session_templates.json`: `{"id": "full-body-a-general", "name": "Full body A", "objective": "general"}`. `id` TEXT primary key, `objective` one of `strength`, `size`, `general`.
- `db/source/session_template_slots.json`: one row per slot:
  `template_id, position, slot_kind, tier, sets, reps_min, reps_max, rest_seconds, rpe, required, fallback_kinds`.
  `tier` is `lead|main|accessory` (the template slot's role). `required` 0/1. `rpe` REAL. `fallback_kinds` a JSON array of slot kinds (add `("session_template_slots", "fallback_kinds")` to `JSON_ARRAY_COLUMNS`). Primary key `(template_id, position)`.
- `_schema.sql`: both tables with CHECK constraints (slot kind list identical to `slot_movements`, tier, objective, required in (0,1), sets >= 1, reps_min >= 1, reps_max >= reps_min, rest_seconds >= 0). Index on `session_template_slots(template_id)`.
- Add both to `TABLES` in `build_db.py` after `slot_fallbacks` (`extract_to_source.py` imports that list; confirm its round trip test still passes).
- Seed exactly one template so the path is proved end to end: Full body A, general (squat lead). Slots in order:
  1. squat, lead, 3 x 6-8, rest 150, rpe 7.5, required, fallbacks [single-leg]
  2. horizontal-push, main, 3 x 8-10, rest 120, rpe 7.5, required, fallbacks [incline-push]
  3. horizontal-pull, main, 3 x 8-10, rest 120, rpe 7.5, required, fallbacks [vertical-pull]
  4. hamstring-isolation, accessory, 2 x 10-12, rest 90, rpe 8, optional, fallbacks [hinge]
  5. lateral-delt, accessory, 2 x 12-15, rest 60, rpe 8, optional, fallbacks []
  6. core, accessory, 2 x 10-15, rest 60, rpe 7, optional, fallbacks []
  Item 2.2 writes the other templates and may revise this one.

### build_db.py guard

New `session_template_problems(source_dir=None)` returning strings, called in `build()` beside the slot guards with the same "Refusing to build" shape. Reports:
- template: duplicate id, unknown objective, no slots, no required slot.
- slot: unknown template id, unknown slot kind, unknown tier, unknown fallback kind, falls back to itself, fallback listed twice, positions not 1..n, sets/reps/rest/rpe out of range (rpe 5..10).
- out of order: rank each slot lead=0, main=1, accessory=2, and kind `core` or `carry` = 3 regardless of tier; ranks must not decrease by position. Message names the template and both positions.
- unfillable: the slot's kind has no `slot_movements` row at a tier the slot accepts with `min_experience` beginner. Accepted tiers: lead slot accepts lead and main (1.3 has no beginner lead for vertical pull and no lead at all for single-leg or isolation kinds); main accepts lead and main; accessory accepts main and accessory.

### Swift

- New `PhaseTraining/Data/SessionTemplate.swift`: `enum TemplateObjective: String, CaseIterable { strength, size, general }`; `struct SessionTemplate: Equatable { id, name, objective, slots: [Slot] }` with nested `struct Slot: Equatable { position, kind: SlotKind, tier: SlotTier, sets: Int, reps: ClosedRange<Int>, restSeconds: Int, rpe: Double, isRequired: Bool, fallbackKinds: [SlotKind] }`. On `SlotTier` add `acceptedMovementTiers: [SlotTier]` with the table above (single source for selection in 3.1; keep the Python list in step and say so in both comments).
- `CoachDatabase`: `sessionTemplates() -> [SessionTemplate]` (ordered by id, slots by position, cached like `slotMovements()`, a row with an unknown token is skipped) and `sessionTemplate(id:) -> SessionTemplate?`. Nothing else calls them yet; the generator stays untouched.
- `xcodegen generate` after adding the files (this builder runs it).

## Tests (done criteria)

- `scripts/db/test_build_db.py`: new `SessionTemplateTests` class in the style of `SlotMovementTests` there: valid fixture passes; one test per reported problem family (unknown kind/tier/objective, no required slot, positions gap, out of order, unfillable lead with only accessory movements, lead slot passes with only a main movement, fallback self/twice); shipped source clean and every row in `PhaseTraining/Resources/coach.db`. Run `python3 -m unittest scripts/db/test_build_db.py`, all green.
- New `PhaseTrainingTests/SessionTemplateTests.swift`: stored template and slot row counts equal what `sessionTemplates()` decodes; `full-body-a-general` has six slots in position order with the values above; every slot of every template has a beginner movement at `acceptedMovementTiers` from `slotMovements(kind)`; `SlotTier.lead.acceptedMovementTiers` contains `.main`.
- `-only-testing:PhaseTrainingTests/SessionTemplateTests` and `-only-testing:PhaseTrainingTests/SlotMovementTests` pass.
- `bash scripts/db/verify_coachdb_sync.sh` and `bash scripts/quality/verify_font_tokens.sh` exit 0; `bash scripts/schema/gen_docs.sh --check` exits 0 (regenerate the docs if it reports the new types).

## Slot

Slot A: UDID 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2, `-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run `xcrun simctl bootstatus <UDID> -b` before the first xcodebuild. Full log to a file, grep per CLAUDE.md.

Do not commit. One final report: files changed, classes run with counts, decisions on anything left open.
