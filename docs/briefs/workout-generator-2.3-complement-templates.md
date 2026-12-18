# Brief: workout generator 2.3, complement templates

Backlog item: `docs/PLAN-backlog-2026-12-workout-generator.md` 2.3.
Spec: `PLAN-workout-generator.md` (Templates in the first release: one template per `ComplementFocus`).
Built by the lead without a builder. Skill: `phase-training-coachdb-add-exercise-source-pipeline`.

## Data

`db/source/session_templates.json` and `session_template_slots.json`: 11 templates,
`complement-<focus in kebab case>-general`, named with `ComplementFocus.title`, 61 slots.
One objective (general) per focus: the phase rule already sets a complement day's
minutes and volume cap, and 3.x picks the prescription per phase. Prescriptions use the
general column of the 2.2 table.

Slot kind to demand, for keeping each focus's emphasis:

| Demand | Slot kinds |
|---|---|
| upperPush | horizontal-push, incline-push, vertical-push, lateral-delt |
| upperPull | horizontal-pull, vertical-pull, rear-delt |
| arms | biceps, triceps |
| core | core, carry |
| legStrength | squat, hinge, single-leg, hamstring-isolation, quad-isolation, glute, calf |

Sets per demand rank the same way as the focus's weights. Core + arms runs 3 sets a slot
and holds two core slots (the only template with a repeated kind) so core outweighs arms;
it is the shortest template, about 28 minutes. Pull + arms, Upper push and Upper pull have
no core weight and so no core slot; the 2.2 rule of a required core slot covers the 2.2
templates only.

## Swift

`ComplementFocus.templateId` (in `SessionTemplate.swift`).

## Done

`SessionTemplateTests`: a template for every focus under its title, general objective,
required slots within 30 minutes and the whole within 75; leg slots only where the focus
has a `legStrength` weight; every weighted demand has a slot, no other demand does, and a
heavier weight gets more sets. `test_build_db.py` passes.
