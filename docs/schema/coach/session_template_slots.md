# session_template_slots

## Description

One slot of a session template with its role (tier) and prescription. lead and main slots accept lead and main movements, accessory slots accept main and accessory. `fallback_kinds` is a JSON array of slot kinds. build_db.py checks order and that each slot can be filled.

<details>
<summary><strong>Table Definition</strong></summary>

```sql
CREATE TABLE session_template_slots (
  template_id       TEXT NOT NULL REFERENCES session_templates(id) ON DELETE CASCADE,
  position          INTEGER NOT NULL CHECK (position >= 1),
  slot_kind         TEXT NOT NULL CHECK (slot_kind IN (
                      'squat','hinge','horizontal-push','incline-push','horizontal-pull',
                      'vertical-push','vertical-pull','single-leg','hamstring-isolation',
                      'quad-isolation','glute','lateral-delt','rear-delt','biceps','triceps',
                      'calf','core','carry')),
  tier              TEXT NOT NULL CHECK (tier IN ('lead','main','accessory')),
  sets              INTEGER NOT NULL CHECK (sets >= 1),
  reps_min          INTEGER NOT NULL CHECK (reps_min >= 1),
  reps_max          INTEGER NOT NULL CHECK (reps_max >= reps_min),
  rest_seconds      INTEGER NOT NULL CHECK (rest_seconds >= 0),
  rpe               REAL NOT NULL,
  required          INTEGER NOT NULL CHECK (required IN (0,1)),
  fallback_kinds    TEXT NOT NULL DEFAULT '[]',
  PRIMARY KEY (template_id, position)
)
```

</details>

## Columns

| Name           | Type    | Default | Nullable | Children | Parents                                   | Comment |
| -------------- | ------- | ------- | -------- | -------- | ----------------------------------------- | ------- |
| template_id    | TEXT    |         | false    |          | [session_templates](session_templates.md) |         |
| position       | INTEGER |         | false    |          |                                           |         |
| slot_kind      | TEXT    |         | false    |          |                                           |         |
| tier           | TEXT    |         | false    |          |                                           |         |
| sets           | INTEGER |         | false    |          |                                           |         |
| reps_min       | INTEGER |         | false    |          |                                           |         |
| reps_max       | INTEGER |         | false    |          |                                           |         |
| rest_seconds   | INTEGER |         | false    |          |                                           |         |
| rpe            | REAL    |         | false    |          |                                           |         |
| required       | INTEGER |         | false    |          |                                           |         |
| fallback_kinds | TEXT    | '[]'    | false    |          |                                           |         |

## Constraints

| Name                                      | Type        | Definition                                                                                                                                                                                                                                                    |
| ----------------------------------------- | ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| template_id                               | PRIMARY KEY | PRIMARY KEY (template_id)                                                                                                                                                                                                                                     |
| position                                  | PRIMARY KEY | PRIMARY KEY (position)                                                                                                                                                                                                                                        |
| - (Foreign key ID: 0)                     | FOREIGN KEY | FOREIGN KEY (template_id) REFERENCES session_templates (id) ON UPDATE NO ACTION ON DELETE CASCADE MATCH NONE                                                                                                                                                  |
| sqlite_autoindex_session_template_slots_1 | PRIMARY KEY | PRIMARY KEY (template_id, position)                                                                                                                                                                                                                           |
| -                                         | CHECK       | CHECK (position >= 1)                                                                                                                                                                                                                                         |
| -                                         | CHECK       | CHECK (slot_kind IN ( 'squat','hinge','horizontal-push','incline-push','horizontal-pull', 'vertical-push','vertical-pull','single-leg','hamstring-isolation', 'quad-isolation','glute','lateral-delt','rear-delt','biceps','triceps', 'calf','core','carry')) |
| -                                         | CHECK       | CHECK (tier IN ('lead','main','accessory'))                                                                                                                                                                                                                   |
| -                                         | CHECK       | CHECK (sets >= 1)                                                                                                                                                                                                                                             |
| -                                         | CHECK       | CHECK (reps_min >= 1)                                                                                                                                                                                                                                         |
| -                                         | CHECK       | CHECK (reps_max >= reps_min)                                                                                                                                                                                                                                  |
| -                                         | CHECK       | CHECK (rest_seconds >= 0)                                                                                                                                                                                                                                     |
| -                                         | CHECK       | CHECK (required IN (0,1))                                                                                                                                                                                                                                     |

## Indexes

| Name                                      | Definition                                                                              |
| ----------------------------------------- | --------------------------------------------------------------------------------------- |
| idx_session_template_slots_template       | CREATE INDEX idx_session_template_slots_template ON session_template_slots(template_id) |
| sqlite_autoindex_session_template_slots_1 | PRIMARY KEY (template_id, position)                                                     |

## Relations

```mermaid
erDiagram

"session_template_slots" |o--|| "session_templates" : "FOREIGN KEY (template_id) REFERENCES session_templates (id) ON UPDATE NO ACTION ON DELETE CASCADE MATCH NONE"

"session_template_slots" {
  TEXT template_id PK
  INTEGER position PK
  TEXT slot_kind
  TEXT tier
  INTEGER sets
  INTEGER reps_min
  INTEGER reps_max
  INTEGER rest_seconds
  REAL rpe
  INTEGER required
  TEXT fallback_kinds
}
"session_templates" {
  TEXT id PK
  TEXT name
  TEXT objective
}
```

---

> Generated by [tbls](https://github.com/k1LoW/tbls)
