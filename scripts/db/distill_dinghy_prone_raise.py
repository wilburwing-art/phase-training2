#!/usr/bin/env python3
"""Serve the dinghy circuit's face-down alternate arm and leg raise as written.

Backlog 2026-11e 4.44. Routine 463 "Dinghy Sailing: Bodyweight and Bungee Circuit" row 2242 notes the Blackburn
movement as a face-down alternate arm and leg raise with a 2 s hold, but served Superman Hold (220), which lifts the
chest, arms and legs together for 15 to 45 s and carries contraindicated rows for lumbar strain (21) and pars
defect (23). The catalog had no prone alternating raise: Bird Dog (1201) is the same opposite-limb pattern on hands
and knees, which the source did not write.

- New exercise 1210 "Prone Alternating Arm and Leg Raise": face-down, lift one arm and the opposite leg a few
  centimetres, hold 2 s, lower, switch. Bodyweight, beginner. Source: Blackburn M (PhD Human Movement Studies,
  2006 Laser world champion, author of Sail Fitter), Simple strength training for sailing, Sail Magazine, the
  routine 463 source. No injury rows: no source read for this item rates it for or against a back injury, so the
  catalog says nothing either way. No image yet, like 1204 to 1209.
- Row 2242 serves 1210. Sets and reps stay as they were (2 x 8-10).

Idempotent: an existing exercise id is left alone.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"

EX_ID = 1210
ROW_ID = 2242
BLACKBURN_NAME = ("Blackburn M (PhD Human Movement Studies, 2006 Laser world champion, author of Sail Fitter). "
                  "Simple strength training for sailing, Sail Magazine")
BLACKBURN_URL = "https://sailmagazine.com/?p=18587"

EXERCISE = {
    "id": EX_ID,
    "name": "Prone Alternating Arm and Leg Raise",
    "slug": "prone-alternating-arm-and-leg-raise",
    "description": ("Face-down opposite arm and leg lift with a short hold. A low-load back extensor and glute "
                    "exercise from a dinghy sailing circuit."),
    "instructions": ("Lie face-down, arms extended overhead, forehead resting on the floor or a folded towel. "
                     "Lift the right arm and the left leg a few centimetres off the floor, hold for 2 seconds, "
                     "lower, then lift the left arm and the right leg. Each lift is one rep."),
    "cues": ["lift low, a few centimetres is enough", "hips stay on the floor", "long neck, look at the floor",
             "breathe"],
    "difficulty": "beginner",
    "modality": "strength",
    "movement_plane": "sagittal",
    "energy_system": "oxidative",
    "contraction_type": "isometric",
    "is_unilateral": 1,
    "is_compound": 0,
    "environment": "home",
    "default_sets": 2,
    "default_reps": "8-10 per side, 2 sec hold",
    "default_rest": "30 sec",
    "default_tempo": None,
    "default_duration": None,
    "time_efficient_variation": None,
    "home_variation": None,
    "age_considerations": None,
    "desk_worker_notes": None,
    "recovery_demand": 1,
    "cns_load": 1,
    "intensity_category": "low",
    "fatigue_type": "[\"posterior_chain\",\"glutes\"]",
    "swap_group": "core_unilateral_bodyweight",
    "low_energy_suitable": 1,
    "pre_event_safe": 1,
    "warmup_compatible": 1,
    "injury_prevention_notes": None,
    "contraindications": None,
    "pt_rehab_relevance": None,
    "common_compensations": "Lifting the limbs high and arching the low back; rolling the hips off the floor.",
    "regression": "Arm only or leg only.",
    "progression": "Superman Hold (all four limbs together).",
    "video_url": None,
    "image_url": None,
    "thumbnail_url": None,
    "source_video_attribution": None,
    "image_source": None,
    "image_license": None,
    "image_attribution": None,
    "source_name": BLACKBURN_NAME,
    "source_url": BLACKBURN_URL,
    "source_type": "coaching",
    "source_year": None,
    "tags": "[\"prone\",\"alternating\",\"arm and leg raise\",\"sailing\",\"posterior chain\"]",
    "created_at": "2026-12-09 00:00:00",
    "updated_at": "2026-12-09 00:00:00",
}
PATTERNS = [{"exercise_id": EX_ID, "movement_pattern_id": 20}]
MUSCLES = [
    {"exercise_id": EX_ID, "muscle_group_id": 54, "role": "primary"},
    {"exercise_id": EX_ID, "muscle_group_id": 74, "role": "primary"},
    {"exercise_id": EX_ID, "muscle_group_id": 32, "role": "secondary"},
]
EQUIPMENT = [{"exercise_id": EX_ID, "equipment_id": 1, "is_required": 1}]
ROW_NOTES = ("Effort: steady. Note: Source: face-down alternate arm and leg raise, hold each 2 s. Served as "
             "Prone Alternating Arm and Leg Raise (Superman Hold until 2026-12-09, which lifts all four limbs at "
             "once).")


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    exercises = load("exercises")
    template = next(e for e in exercises if e["id"] == 220)
    if set(EXERCISE) != set(template):
        raise SystemExit(f"key mismatch: {set(EXERCISE) ^ set(template)}")
    if any(e["id"] == EX_ID for e in exercises):
        print(f"exercise {EX_ID} exists, skipped")
    else:
        if any(e["slug"] == EXERCISE["slug"] for e in exercises):
            raise SystemExit(f"slug {EXERCISE['slug']} already used")
        exercises.append(EXERCISE)
        save("exercises", exercises)
        for name, rows in (("exercise_movement_patterns", PATTERNS), ("exercise_muscles", MUSCLES),
                           ("exercise_equipment", EQUIPMENT)):
            save(name, load(name) + rows)
        print(f"added exercise {EX_ID}")

    routine_rows = load("routine_exercises")
    row = next(r for r in routine_rows if r["id"] == ROW_ID)
    row["exercise_id"] = EX_ID
    row["notes"] = ROW_NOTES
    save("routine_exercises", routine_rows)
    print(f"row {ROW_ID} serves {EX_ID}")


if __name__ == "__main__":
    main()
