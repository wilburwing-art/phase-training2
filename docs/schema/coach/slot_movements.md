# slot_movements

## Description

Movements vetted for each slot of a generated session. Hand-curated, so an exercise absent here is never picked for a slot whatever its tags say. `slug` repeats exercises.slug and build_db.py checks it.

<details>
<summary><strong>Table Definition</strong></summary>

```sql
CREATE TABLE slot_movements (
  exercise_id       INTEGER NOT NULL REFERENCES exercises(id) ON DELETE CASCADE,
  slug              TEXT NOT NULL,            -- exercises.slug, checked by build_db.py
  slot_kind         TEXT NOT NULL CHECK (slot_kind IN (
                      'squat','hinge','horizontal-push','incline-push','horizontal-pull',
                      'vertical-push','vertical-pull','single-leg','hamstring-isolation',
                      'quad-isolation','glute','lateral-delt','rear-delt','biceps','triceps',
                      'calf','core','carry')),
  -- lead: barbell-class lift that can open a session and be progressed for a
  -- block. main: compound that can carry the slot when no lead fits.
  -- accessory: isolation, or a light or bodyweight variation.
  tier              TEXT NOT NULL CHECK (tier IN ('lead','main','accessory')),
  min_experience    TEXT NOT NULL CHECK (min_experience IN ('beginner','intermediate','advanced')),
  PRIMARY KEY (exercise_id, slot_kind)
)
```

</details>

## Columns

| Name           | Type    | Default | Nullable | Children | Parents                   | Comment |
| -------------- | ------- | ------- | -------- | -------- | ------------------------- | ------- |
| exercise_id    | INTEGER |         | false    |          | [exercises](exercises.md) |         |
| slug           | TEXT    |         | false    |          |                           |         |
| slot_kind      | TEXT    |         | false    |          |                           |         |
| tier           | TEXT    |         | false    |          |                           |         |
| min_experience | TEXT    |         | false    |          |                           |         |

## Constraints

| Name                              | Type        | Definition                                                                                                                                                                                                                                                    |
| --------------------------------- | ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| exercise_id                       | PRIMARY KEY | PRIMARY KEY (exercise_id)                                                                                                                                                                                                                                     |
| slot_kind                         | PRIMARY KEY | PRIMARY KEY (slot_kind)                                                                                                                                                                                                                                       |
| - (Foreign key ID: 0)             | FOREIGN KEY | FOREIGN KEY (exercise_id) REFERENCES exercises (id) ON UPDATE NO ACTION ON DELETE CASCADE MATCH NONE                                                                                                                                                          |
| sqlite_autoindex_slot_movements_1 | PRIMARY KEY | PRIMARY KEY (exercise_id, slot_kind)                                                                                                                                                                                                                          |
| -                                 | CHECK       | CHECK (slot_kind IN ( 'squat','hinge','horizontal-push','incline-push','horizontal-pull', 'vertical-push','vertical-pull','single-leg','hamstring-isolation', 'quad-isolation','glute','lateral-delt','rear-delt','biceps','triceps', 'calf','core','carry')) |
| -                                 | CHECK       | CHECK (tier IN ('lead','main','accessory'))                                                                                                                                                                                                                   |
| -                                 | CHECK       | CHECK (min_experience IN ('beginner','intermediate','advanced'))                                                                                                                                                                                              |

## Indexes

| Name                              | Definition                                                                  |
| --------------------------------- | --------------------------------------------------------------------------- |
| idx_slot_movements_kind           | CREATE INDEX idx_slot_movements_kind           ON slot_movements(slot_kind) |
| sqlite_autoindex_slot_movements_1 | PRIMARY KEY (exercise_id, slot_kind)                                        |

## Relations

```mermaid
erDiagram

"slot_movements" |o--|| "exercises" : "FOREIGN KEY (exercise_id) REFERENCES exercises (id) ON UPDATE NO ACTION ON DELETE CASCADE MATCH NONE"

"slot_movements" {
  INTEGER exercise_id PK
  TEXT slug
  TEXT slot_kind PK
  TEXT tier
  TEXT min_experience
}
"exercises" {
  INTEGER id
  TEXT name
  TEXT slug
  TEXT description
  TEXT instructions
  TEXT cues
  TEXT difficulty
  TEXT modality
  TEXT movement_plane
  TEXT energy_system
  TEXT contraction_type
  INTEGER is_unilateral
  INTEGER is_compound
  TEXT environment
  INTEGER default_sets
  TEXT default_reps
  TEXT default_rest
  TEXT default_tempo
  TEXT default_duration
  TEXT time_efficient_variation
  TEXT home_variation
  TEXT age_considerations
  TEXT desk_worker_notes
  INTEGER recovery_demand
  INTEGER cns_load
  TEXT intensity_category
  TEXT fatigue_type
  TEXT swap_group
  INTEGER low_energy_suitable
  INTEGER pre_event_safe
  INTEGER warmup_compatible
  TEXT injury_prevention_notes
  TEXT contraindications
  TEXT pt_rehab_relevance
  TEXT common_compensations
  TEXT regression
  TEXT progression
  TEXT video_url
  TEXT image_url
  TEXT thumbnail_url
  TEXT source_video_attribution
  TEXT image_source
  TEXT image_license
  TEXT image_attribution
  TEXT source_name
  TEXT source_url
  TEXT source_type
  INTEGER source_year
  TEXT tags
  TEXT created_at
  TEXT updated_at
}
```

---

> Generated by [tbls](https://github.com/k1LoW/tbls)
