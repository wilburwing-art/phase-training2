#!/usr/bin/env python3
"""Add 14 ski and snowboard strength, plyometric and balance exercises from the owner's saved Instagram posts.

Source inventory: docs/research/instagram-fitness-saves.md (the "fitness" saved collection, captured 2026-12-13).
Each row names the post it came from in source_name and source_url. Owner decisions 2026-12-14:
- strength, plyometric and balance moves only; the three mobility moves the posts also name (Hip 90/90,
  belt ankle dorsiflexion lunge, hip flexor march) stay out, per the 2026-12-11 decision to keep mobility rows
  retired (backlog 2026-11e #7);
- no generated images yet, like 1204 to 1210;
- catalog only: no authored routine changes. Each row gets exercise_sport_relevance links so the ski and
  snowboard sports can find it.

Doses come from the caption when it gives one; otherwise default_sets and default_reps copy the template row the
exercise is cloned from, and the description says so.

Idempotent: an existing exercise id is left alone.
"""

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "db" / "source"
STAMP = "2026-12-14 00:00:00"

POSTS = {
    "daboardpt": ("@daboardpt (physical therapist, snowboarding), Instagram reel 2026-12-09",
                  "https://www.instagram.com/daboardpt/reel/DgwAwBdBaF-/"),
    "ski_pt_airplane": ("@the_ski_pt (physical therapist, skiing), Instagram reel 2024-08-29",
                        "https://www.instagram.com/the_ski_pt/reel/C_Q54tbylwL/"),
    "ski_pt_balance": ("@the_ski_pt (physical therapist, skiing), Instagram reel 2024-08-27",
                       "https://www.instagram.com/the_ski_pt/reel/C_LlEtVPqtR/"),
    "ski_pt_edge": ("@the_ski_pt (physical therapist, skiing), Instagram reel 2024-08-25",
                    "https://www.instagram.com/the_ski_pt/reel/C_GcHxJPGRB/"),
    "ski_pt_home": ("@the_ski_pt (physical therapist, skiing), Instagram reel 2024-08-22",
                    "https://www.instagram.com/the_ski_pt/reel/C--YCnNOpMK/"),
    "ski_pt_plyo": ("@the_ski_pt (physical therapist, skiing), Instagram reel 2024-08-21",
                    "https://www.instagram.com/the_ski_pt/reel/C-7lvm4OIMh/"),
    "ianosby": ("@ianosby (ski coach), Instagram reel 2024-06-07",
                "https://www.instagram.com/ianosby/reel/C76lgJWuFXh/"),
    "mtnedge": ("@mtnedgeperformance (mountain athlete coach), Instagram reel 2024-04-17",
                "https://www.instagram.com/mtnedgeperformance/reel/C54XWVHvixH/"),
}

# muscle_groups ids
QUADS, VMO, HAMS, GLUTES, GMAX, GMED, GMIN, TFL, ADD, HIPROT = 65, 68, 70, 74, 75, 76, 77, 80, 82, 59
CALVES, SOLEUS, FOOT, CORE, EOBL, IOBL = 83, 85, 88, 3, 51, 52
# movement_patterns ids
SQUAT, SL_SQUAT, ABD, ADDP, TKE, STEP_UP, HINGE, ANTI_LAT, ROT, JUMP, DECEL = 2, 3, 4, 5, 7, 8, 1, 22, 23, 34, 50
# equipment ids
BW, BAND_LIGHT, BAND_MED, BOX, BENCH, CHAIR = 1, 20, 21, 50, 95, 98
# sport_categories ids
SNOW, ALPINE, SNOWBOARD = 200, 201, 221

NEW = [
    dict(id=1211, template=108, post="ski_pt_airplane", name="Hip Airplane",
         description=("Single-leg hinge with the pelvis rotating open and closed over the standing hip. Builds "
                      "the hip control a skier needs to roll onto the outside edge so the inside ski does not "
                      "catch when learning to ski parallel."),
         instructions=("Stand on one leg with a soft knee and hinge forward until the torso is near horizontal, "
                       "free leg reaching back. Keeping the standing knee still, rotate the pelvis open toward "
                       "the ceiling, then close it back down toward the standing leg. Slow and controlled. Hold "
                       "a wall or post at first if balance limits you."),
         cues=["knee stays pointed forward", "turn from the hip, not the low back", "slow both ways"],
         difficulty="intermediate", movement_plane="transverse", contraction_type="concentric",
         is_unilateral=1, environment="anywhere", default_sets=3, default_reps="5 per side",
         default_rest="45 sec", recovery_demand=2, cns_load=3, intensity_category="moderate",
         fatigue_type=["glute_med", "hip_rotators", "balance"], swap_group="hinge_unilateral_bodyweight",
         low_energy_suitable=1, pre_event_safe=1, warmup_compatible=1,
         regression="Hand on a wall; smaller rotation.", progression="Hold a light dumbbell on the free side.",
         common_compensations="Twisting through the low back; standing knee caving in.",
         tags=["hip airplane", "skiing", "snowboarding", "hip control", "balance"],
         patterns=[HINGE, ROT], muscles=[(GMED, "primary"), (HIPROT, "primary"), (GMAX, "secondary"),
                                         (HAMS, "secondary")],
         equipment=[(BW, 1)], sports=[(ALPINE, "prehab"), (SNOWBOARD, "prehab")],
         dose_note="Dose not given in the caption; sets and reps follow the template row."),
    dict(id=1212, template=1200, post="daboardpt", name="Resisted Hip Internal Rotation (Band)",
         description=("Seated band-resisted hip internal rotation. Snowboarding in freestyle, freeride and "
                      "racing all need hip internal rotation; training it under control is meant to keep the "
                      "knees out of trouble."),
         instructions=("Sit tall on a bench or chair, knees bent at 90 degrees. Loop a light band around one "
                       "ankle and anchor it to the inside. Keeping the thigh still, swing the foot out to the "
                       "side against the band, which turns the hip inward, then return slowly."),
         cues=["thigh stays still", "move from the hip", "control the return"],
         difficulty="beginner", movement_plane="transverse", contraction_type="concentric",
         is_unilateral=1, environment="home", default_sets=3, default_reps="30 sec per side",
         default_rest="30 sec", recovery_demand=1, cns_load=1, intensity_category="low",
         fatigue_type=["hip_rotators"], swap_group="hip_abduction_sidelying",
         low_energy_suitable=1, pre_event_safe=1, warmup_compatible=1,
         regression="No band; move through the range only.", progression="Heavier band; slower return.",
         common_compensations="Hiking the hip or sliding the thigh instead of turning it.",
         tags=["hip internal rotation", "band", "snowboarding", "knee health"],
         patterns=[ROT], muscles=[(HIPROT, "primary"), (GMIN, "primary"), (TFL, "secondary")],
         equipment=[(BAND_LIGHT, 1), (CHAIR, 0)], sports=[(SNOWBOARD, "prehab")],
         dose_note="Dose from the caption: 3 x 30 seconds."),
    dict(id=1213, template=329, post="daboardpt", name="Skater Jump",
         description=("Continuous side-to-side single-leg bounds, landing softly on the outside leg each time. "
                      "Trains lateral power and landing control for snowboarding."),
         instructions=("Stand on the right leg. Push off sideways and land softly on the left leg, letting the "
                       "right foot swing behind. Rebound straight back to the right. Keep going for the set "
                       "time."),
         cues=["land soft and quiet", "knee over the toes", "chest up"],
         difficulty="intermediate", movement_plane="frontal", contraction_type="plyometric",
         is_unilateral=1, environment="anywhere", default_sets=3, default_reps="30 sec",
         default_rest="60 sec", recovery_demand=5, cns_load=5, intensity_category="high",
         fatigue_type=["glutes", "adductors", "calves", "cns"], swap_group="jump_unilateral_bodyweight",
         low_energy_suitable=0, pre_event_safe=0, warmup_compatible=0,
         regression="Lateral Bound to Stick, pausing on each landing.", progression="Longer bounds.",
         common_compensations="Knee caving in on landing; landing stiff-legged.",
         tags=["skater jump", "plyo", "lateral", "snowboarding", "skiing"],
         patterns=[JUMP, DECEL], muscles=[(GMED, "primary"), (GMAX, "primary"), (ADD, "secondary"),
                                          (QUADS, "secondary"), (CALVES, "secondary")],
         equipment=[(BW, 1)], sports=[(SNOWBOARD, "power"), (ALPINE, "power")],
         dose_note="Dose from the caption: 3 x 30 seconds."),
    dict(id=1214, template=238, post="ski_pt_balance", name="Lateral Step-Up",
         description=("Step up sideways onto a bench or step and stand tall on the top leg. Part of an intro "
                      "single-leg dynamic balance program for skiing."),
         instructions=("Stand side-on to a bench, step or stair. Place the near foot on top and drive through "
                       "it to stand up, bringing the other foot up beside it. Step back down with control. "
                       "Finish all reps on one side, then switch."),
         cues=["push through the top heel", "hips level", "lower slowly"],
         difficulty="beginner", movement_plane="frontal", contraction_type="concentric",
         is_unilateral=1, environment="home", default_sets=4, default_reps="25 sec per side",
         default_rest="35 sec", recovery_demand=3, cns_load=3, intensity_category="moderate",
         fatigue_type=["quads", "glutes"], swap_group="squat_unilateral_bodyweight",
         low_energy_suitable=1, pre_event_safe=1, warmup_compatible=0,
         regression="Lower step.", progression="Hold dumbbells; higher step.",
         common_compensations="Pushing off the bottom foot; knee caving in.",
         tags=["lateral step-up", "skiing", "single leg", "balance"],
         patterns=[STEP_UP, SL_SQUAT], muscles=[(QUADS, "primary"), (GMED, "primary"), (GMAX, "secondary")],
         equipment=[(BENCH, 1)], sports=[(ALPINE, "direct_strength")],
         dose_note="Dose from the caption: 4-5 rounds, 20-35 s work and 40-25 s rest by level (moderate shown)."),
    dict(id=1215, template=128, post="ski_pt_edge", name="Single-Leg Sit to Stand",
         description=("Stand up from a chair on one leg and sit back down under control. Trains balance and "
                      "concentric leg extension on the outside ski."),
         instructions=("Sit on the front half of a chair. Lift one foot. Lean forward and stand up on the other "
                       "leg, then lower slowly back to the chair. Use a higher seat to make it easier."),
         cues=["nose over the toes to stand", "knee tracks over the foot", "sit down slowly"],
         difficulty="intermediate", movement_plane="sagittal", contraction_type="concentric",
         is_unilateral=1, environment="home", default_sets=3, default_reps="6-10 per side",
         default_rest="60 sec", recovery_demand=4, cns_load=4, intensity_category="moderate",
         fatigue_type=["quads", "glutes"], swap_group="squat_unilateral_bodyweight",
         low_energy_suitable=0, pre_event_safe=1, warmup_compatible=0,
         regression="Higher seat; light hand assist.", progression="Lower seat; hold a weight.",
         common_compensations="Rocking to build momentum; knee caving in.",
         tags=["sit to stand", "single leg", "skiing", "carving", "balance"],
         patterns=[SL_SQUAT], muscles=[(QUADS, "primary"), (GMAX, "primary"), (GMED, "secondary")],
         equipment=[(CHAIR, 1)], sports=[(ALPINE, "direct_strength")],
         dose_note="Dose not given in the caption; sets and reps follow the template row."),
    dict(id=1216, template=237, post="mtnedge", name="Copenhagen Plank (Isometric)",
         description=("Side plank with the top leg on a bench, holding the body up through the inner thigh. "
                      "Adductor strength for lateral control on skis, snowboards and trails."),
         instructions=("Lie on your side, forearm under the shoulder, top foot or knee on a bench and bottom leg "
                       "under the bench. Lift the hips into a straight line and hold. Knee on the bench is "
                       "easier, foot on the bench is harder."),
         cues=["straight line head to feet", "squeeze the top leg down", "breathe"],
         difficulty="intermediate", movement_plane="frontal", contraction_type="isometric",
         is_unilateral=1, environment="home", default_sets=3, default_reps="15-30 sec per side",
         default_rest="45 sec", recovery_demand=3, cns_load=3, intensity_category="moderate",
         fatigue_type=["adductors", "core"], swap_group="adductor_unilateral_bodyweight",
         low_energy_suitable=1, pre_event_safe=1, warmup_compatible=0,
         regression="Knee on the bench.", progression="Copenhagen Adductor Lift (Dynamic).",
         common_compensations="Hips sagging; rolling forward.",
         tags=["copenhagen", "isometric", "adductor", "skiing", "snowboarding", "hiking"],
         patterns=[ADDP, ANTI_LAT], muscles=[(ADD, "primary"), (EOBL, "secondary"), (IOBL, "secondary")],
         equipment=[(BENCH, 1)], sports=[(ALPINE, "prehab"), (SNOWBOARD, "prehab")],
         dose_note="Dose not given in the caption; the hold follows the isometric Copenhagen convention."),
    dict(id=1217, template=132, post="ski_pt_edge", name="Side Plank with Leg Lift",
         description=("Side plank with the top leg lifting and lowering. Works the hip abductors that hold the "
                      "outside ski, plus the lateral core."),
         instructions=("Set up a side plank on the forearm with the hips lifted. Raise the top leg toward the "
                       "ceiling, lower it with control and repeat without dropping the hips."),
         cues=["hips stay up", "toes point forward", "slow lower"],
         difficulty="intermediate", movement_plane="frontal", contraction_type="concentric",
         is_unilateral=1, environment="anywhere", default_sets=3, default_reps="8-12 per side",
         default_rest="45 sec", recovery_demand=2, cns_load=2, intensity_category="moderate",
         fatigue_type=["glute_med", "obliques"], swap_group="core_unilateral_bodyweight",
         low_energy_suitable=1, pre_event_safe=1, warmup_compatible=1,
         regression="Side Plank, no leg lift; or bottom knee down.", progression="Ankle weight or mini band.",
         common_compensations="Hips dropping; top leg drifting forward.",
         tags=["side plank", "hip abduction", "skiing", "carving", "core"],
         patterns=[ABD, ANTI_LAT], muscles=[(GMED, "primary"), (EOBL, "primary"), (IOBL, "secondary"),
                                            (TFL, "secondary")],
         equipment=[(BW, 1)], sports=[(ALPINE, "direct_strength")],
         dose_note="Dose not given in the caption; sets and reps follow the template row."),
    dict(id=1218, template=511, post="ski_pt_home", name="Single-Leg Balance with 3-Way Reach",
         description=("Stand on one leg and reach the free foot forward, sideways and behind. Single-leg "
                      "balance from an at-home intro ski program."),
         instructions=("Stand on one leg with a soft knee. Reach the free foot forward and tap lightly, return; "
                       "reach out to the side, return; reach behind, return. That is one rep. Keep the standing "
                       "knee over the foot."),
         cues=["soft standing knee", "tap lightly, no weight on the reaching foot", "hips level"],
         difficulty="beginner", movement_plane="multi_plane", contraction_type="isometric",
         is_unilateral=1, environment="anywhere", default_sets=4, default_reps="25 sec per side",
         default_rest="35 sec", recovery_demand=2, cns_load=2, intensity_category="low",
         fatigue_type=["glute_med", "intrinsic_foot"], swap_group="squat_unilateral_bodyweight",
         low_energy_suitable=1, pre_event_safe=1, warmup_compatible=1,
         regression="Shorter reaches.", progression="Reach farther and sink lower; eyes closed.",
         common_compensations="Leaning on the reaching foot; standing knee caving in.",
         tags=["balance", "single leg", "reach", "skiing", "no equipment"],
         patterns=[SL_SQUAT], muscles=[(GMED, "primary"), (QUADS, "secondary"), (FOOT, "secondary")],
         equipment=[(BW, 1)], sports=[(ALPINE, "prehab")],
         dose_note="Dose from the caption: 4-5 rounds, 20-35 s work and 40-25 s rest by level (moderate shown)."),
    dict(id=1219, template=49, post="ski_pt_plyo", name="Crossover Hop (Double-Leg)",
         description=("Fast two-footed hops side to side over a line, feet together. Short ground contact "
                      "for quick reactions on the ski hill."),
         instructions=("Stand with feet together beside a line. Hop sideways over it and straight back, "
                       "spending as little time on the ground as you can. Stay on the balls of the feet."),
         cues=["quick, light contacts", "feet together", "upper body quiet"],
         difficulty="beginner", movement_plane="frontal", contraction_type="plyometric",
         is_unilateral=0, environment="anywhere", default_sets=3, default_reps="6-10",
         default_rest="60 sec", recovery_demand=3, cns_load=4, intensity_category="moderate",
         fatigue_type=["calves", "neurological"], swap_group="agility_lateral_bodyweight",
         low_energy_suitable=0, pre_event_safe=0, warmup_compatible=1,
         regression="Smaller hops.", progression="Single-leg version.",
         common_compensations="Landing flat-footed; upper body swinging.",
         tags=["crossover hop", "plyo", "lateral", "skiing", "reactive"],
         patterns=[JUMP], muscles=[(CALVES, "primary"), (QUADS, "secondary"), (GMED, "secondary")],
         equipment=[(BW, 1)], sports=[(ALPINE, "power")],
         dose_note="Dose from the caption: 2-3 x 6-10, 1-3 times a week, 48-72 h between sessions."),
    dict(id=1220, template=130, post="ski_pt_plyo", name="Squat Jump with Rotation",
         description=("Squat jump that turns in the air and lands facing a new direction. Trains power and "
                      "landing control when the body has to turn quickly."),
         instructions=("Squat down and jump up explosively, rotating 90 degrees in the air. Land softly in a "
                       "squat facing the new direction. Jump back the other way."),
         cues=["land soft in a squat", "knees track over toes", "turn from the hips"],
         difficulty="intermediate", movement_plane="transverse", contraction_type="plyometric",
         is_unilateral=0, environment="anywhere", default_sets=3, default_reps="6-10",
         default_rest="90 sec", recovery_demand=5, cns_load=6, intensity_category="high",
         fatigue_type=["lower_body", "neurological"], swap_group="jump_bilateral_bodyweight",
         low_energy_suitable=0, pre_event_safe=0, warmup_compatible=0,
         regression="Squat jump without the turn.", progression="180-degree turn.",
         common_compensations="Knees caving on landing; landing stiff.",
         tags=["squat jump", "rotation", "plyo", "skiing"],
         patterns=[JUMP, SQUAT, ROT], muscles=[(QUADS, "primary"), (GMAX, "primary"), (CALVES, "secondary"),
                                               (EOBL, "secondary")],
         equipment=[(BW, 1)], sports=[(ALPINE, "power")],
         dose_note="Dose from the caption: 2-3 x 6-10, 1-3 times a week, 48-72 h between sessions."),
    dict(id=1221, template=232, post="ski_pt_plyo", name="Lateral Depth Drop with Rebound",
         description=("Step sideways off a low box, land on both feet and jump straight back up. Reactive "
                      "lateral power for sudden changes on the hill."),
         instructions=("Stand side-on on a low box. Step off sideways, land on both feet and immediately jump "
                       "up and sideways, keeping ground contact as short as you can. Walk back and repeat, "
                       "alternating sides."),
         cues=["step off, do not jump off", "short ground contact", "knees over toes on landing"],
         difficulty="advanced", movement_plane="frontal", contraction_type="plyometric",
         is_unilateral=0, environment="gym", default_sets=3, default_reps="6-10",
         default_rest="2 min", recovery_demand=6, cns_load=7, intensity_category="high",
         fatigue_type=["lower_body", "cns"], swap_group="jump_bilateral_bodyweight",
         low_energy_suitable=0, pre_event_safe=0, warmup_compatible=0,
         regression="Depth Landing (No Rebound), sideways.", progression="Higher box.",
         common_compensations="Long, sinking ground contact; knees caving in.",
         tags=["depth drop", "lateral", "reactive", "plyo", "skiing"],
         patterns=[JUMP, DECEL], muscles=[(QUADS, "primary"), (GMED, "primary"), (GMAX, "secondary"),
                                          (CALVES, "secondary")],
         equipment=[(BOX, 1)], sports=[(ALPINE, "power")],
         dose_note="Dose from the caption: 2-3 x 6-10, 1-3 times a week, 48-72 h between sessions."),
    dict(id=1222, template=130, post="ski_pt_plyo", name="Bulgarian Split Squat Jump",
         description=("Rear foot on a bench, jump explosively off the front leg and land back in the split "
                      "squat. Single-leg power for skiing."),
         instructions=("Set up a Bulgarian split squat with the back foot on a bench. Lower, then drive up "
                       "through the front leg hard enough to leave the floor. Land softly on the same foot and "
                       "sink straight into the next rep. Finish one side, then switch."),
         cues=["drive through the front foot", "soft landing", "torso tall"],
         difficulty="advanced", movement_plane="sagittal", contraction_type="plyometric",
         is_unilateral=1, environment="gym", default_sets=3, default_reps="6-10 per side",
         default_rest="90 sec", recovery_demand=6, cns_load=7, intensity_category="high",
         fatigue_type=["lower_body", "neurological"], swap_group="jump_unilateral_bodyweight",
         low_energy_suitable=0, pre_event_safe=0, warmup_compatible=0,
         regression="Bulgarian Split Squat, fast up.", progression="Light dumbbells.",
         common_compensations="Pushing off the back foot; front knee caving in.",
         tags=["bulgarian split squat jump", "plyo", "single leg", "skiing"],
         patterns=[JUMP, SL_SQUAT], muscles=[(QUADS, "primary"), (GMAX, "primary"), (CALVES, "secondary")],
         equipment=[(BENCH, 1)], sports=[(ALPINE, "power")],
         dose_note="Dose from the caption: 2-3 x 6-10, 1-3 times a week, 48-72 h between sessions."),
    dict(id=1223, template=1202, post="ianosby", name="Banded Terminal Knee Extension",
         description=("Standing knee straightening against a band behind the knee. Quad and knee control work "
                      "for ski season."),
         instructions=("Anchor a band at knee height and loop it behind one knee. Step back until the band pulls "
                       "the knee forward into a slight bend. Straighten the knee fully against the band, "
                       "squeeze the thigh, then let it bend slowly. Pick a band that makes you work but does "
                       "not hurt the knee."),
         cues=["full lockout", "squeeze the quad", "control every part of the rep"],
         difficulty="beginner", movement_plane="sagittal", contraction_type="concentric",
         is_unilateral=1, environment="home", default_sets=3, default_reps="12-15 per side",
         default_rest="30 sec", recovery_demand=1, cns_load=1, intensity_category="low",
         fatigue_type=["quads"], swap_group="isolation_knee_extension",
         low_energy_suitable=1, pre_event_safe=1, warmup_compatible=1,
         regression="Lighter band.", progression="Heavier band; pause at lockout.",
         common_compensations="Hinging at the hip instead of straightening the knee.",
         tags=["tke", "terminal knee extension", "band", "knee", "skiing"],
         patterns=[TKE], muscles=[(QUADS, "primary"), (VMO, "primary")],
         equipment=[(BAND_MED, 1)], sports=[(ALPINE, "prehab")],
         dose_note="Dose not given in the caption; sets and reps follow common TKE practice."),
    dict(id=1224, template=49, post="ianosby", name="Single-Leg Rotational Box Jump",
         description=("Jump from one leg onto a low box while turning, and stick the landing on one leg. "
                      "Balance and soft landings for skiing."),
         instructions=("Stand on one leg beside a low box. Jump up onto the box, turning 90 degrees in the air, "
                       "and land on the same leg. Find your balance before stepping down. Start with a low "
                       "box."),
         cues=["land as softly as you can", "stick it before stepping down", "knee over the foot"],
         difficulty="advanced", movement_plane="transverse", contraction_type="plyometric",
         is_unilateral=1, environment="gym", default_sets=3, default_reps="3-5 per side",
         default_rest="90 sec", recovery_demand=5, cns_load=6, intensity_category="high",
         fatigue_type=["lower_body", "neurological"], swap_group="jump_unilateral_bodyweight",
         low_energy_suitable=0, pre_event_safe=0, warmup_compatible=0,
         regression="Box Jump to Stick (Soft Landing) on two legs.", progression="Higher box.",
         common_compensations="Hard landing; knee caving in.",
         tags=["box jump", "single leg", "rotation", "landing", "skiing"],
         patterns=[JUMP, ROT], muscles=[(QUADS, "primary"), (GMED, "primary"), (GMAX, "secondary"),
                                        (CALVES, "secondary")],
         equipment=[(BOX, 1)], sports=[(ALPINE, "power")],
         dose_note="Dose not given in the caption; sets and reps follow the template row."),
]

ROW_KEYS = {"name", "description", "instructions", "cues", "difficulty", "movement_plane", "contraction_type",
            "is_unilateral", "environment", "default_sets", "default_reps", "default_rest", "recovery_demand",
            "cns_load", "intensity_category", "swap_group", "low_energy_suitable", "pre_event_safe",
            "warmup_compatible", "regression", "progression", "common_compensations"}
MODALITY = {"plyometric": "power"}


def load(n):
    return json.load((SOURCE / f"{n}.json").open())


def save(n, rows):
    with (SOURCE / f"{n}.json").open("w") as f:
        json.dump(rows, f, indent=2, ensure_ascii=False)
        f.write("\n")


def slugify(name):
    s = "".join(c.lower() if c.isalnum() else "-" for c in name)
    return "-".join(p for p in s.split("-") if p)


def build_row(spec, template):
    row = dict(template)
    row.update({k: spec[k] for k in ROW_KEYS})
    src_name, src_url = POSTS[spec["post"]]
    row.update({
        "id": spec["id"],
        "slug": slugify(spec["name"]),
        "description": f"{spec['description']} {spec['dose_note']}",
        "modality": MODALITY.get(spec["contraction_type"], "strength"),
        "energy_system": "phosphagen",
        "is_compound": 1 if len(spec["muscles"]) > 2 else 0,
        "default_tempo": None, "default_duration": None, "time_efficient_variation": None,
        "home_variation": None, "age_considerations": None, "desk_worker_notes": None,
        "injury_prevention_notes": None, "contraindications": None, "pt_rehab_relevance": None,
        "fatigue_type": json.dumps(spec["fatigue_type"]),
        "tags": json.dumps(spec["tags"]),
        "video_url": None, "image_url": None, "thumbnail_url": None, "source_video_attribution": None,
        "image_source": None, "image_license": None, "image_attribution": None,
        "source_name": src_name, "source_url": src_url, "source_type": "coaching", "source_year": None,
        "created_at": STAMP, "updated_at": STAMP,
    })
    if set(row) != set(template):
        raise SystemExit(f"{spec['name']}: key mismatch {set(row) ^ set(template)}")
    return row


def main():
    exercises = load("exercises")
    by_id = {e["id"]: e for e in exercises}
    slugs = {e["slug"] for e in exercises}
    names = {e["name"].lower() for e in exercises}
    links = {n: load(n) for n in ("exercise_movement_patterns", "exercise_muscles", "exercise_equipment",
                                  "exercise_sport_relevance")}
    added = 0
    for spec in NEW:
        if spec["id"] in by_id:
            print(f"exercise {spec['id']} exists, skipped")
            continue
        row = build_row(spec, by_id[spec["template"]])
        if row["slug"] in slugs or row["name"].lower() in names:
            raise SystemExit(f"{row['name']}: slug or name already in the catalog")
        exercises.append(row)
        slugs.add(row["slug"])
        names.add(row["name"].lower())
        i = spec["id"]
        links["exercise_movement_patterns"] += [{"exercise_id": i, "movement_pattern_id": p}
                                                for p in spec["patterns"]]
        links["exercise_muscles"] += [{"exercise_id": i, "muscle_group_id": m, "role": r}
                                      for m, r in spec["muscles"]]
        links["exercise_equipment"] += [{"exercise_id": i, "equipment_id": q, "is_required": req}
                                        for q, req in spec["equipment"]]
        links["exercise_sport_relevance"] += [
            {"exercise_id": i, "sport_id": s, "relevance_score": 0.8, "specificity": "related",
             "support_role": role, "season_emphasis": ["pre_season", "off_season"],
             "in_season_volume_modifier": 0.6, "off_season_volume_modifier": 1.2,
             "notes": f"From {POSTS[spec['post']][0]}."}
            for s, role in spec["sports"]]
        added += 1
    if added:
        save("exercises", exercises)
        for n, rows in links.items():
            save(n, rows)
    print(f"added {added} exercises")


if __name__ == "__main__":
    main()
