# Roadmap — phase-training2

Forward-looking items beyond the current phase plans (`PLAN.md`, `PLAN-routines.md`, `PLAN-coach-prereqs.md`, `PLAN-coach.md`). Entries here are not yet specced; they're load-bearing context for future plan files.

---

## Next-gen recommendations (specced)

Specced in `PLAN-next-gen.md` (2026-09-26): the twin, counterfactual planner,
context pre-adaptation, sensor logging, and cross-user learning, ordered by
dependency with gates and the owner decisions each one waits on. Status of the
shipped foundations is in `PLAN-predictive-recommendations.md`.

---

## Premium tier: a full model of the user (shipped 2026-12-13)

Specced in `PLAN-user-model.md` (2026-12-02); build steps in `docs/PLAN-backlog-2026-12-user-model.md`.

---

## Voice mode (specced)

Specced in `docs/PLAN-voice.md` (2026-11-18); build steps in `docs/PLAN-backlog-2026-11-voice.md`.

---

## Showcase routines (shipped 2026-12-11)

Specced in `docs/PLAN-showcase.md` (2026-12-02); build steps in `docs/PLAN-backlog-2026-12-showcase.md`.

---

## Program quality: the eight characteristics (not specced)

Added 2026-12-02 from an audit of the app against eight characteristics of a
good program, ranked by importance: (1) clear objective, (2) progressive
overload, (3) volume and intensity, (4) whole body, (5) cardio, (6) recovery,
(7) adaptability, (8) tracking. When two conflict, the lower number wins.
Written sport days stay as authored throughout (see the written-programs-first
rule); every tier below acts on complement days, the plan's notes, or new
surfaces.

**Audit result.** Adaptability (7) is the most complete part of the app and
cardio (5) the least. Order of work follows the ranking.

### Tier 1. Objective

- One stated objective per block on Today and Week: primary sport, phase, goal.
- Measurable goals (`GoalTemplate`) raise their lift's priority on complement
  days. Today they show on Progress and reach no planner code.
- Add goal templates for size, endurance and longevity (7 templates today:
  5 lifts, a 5k, a climb count).
- **Owner decision, open.** `TrainingGoal` re-bands 8 strength demands in the
  season engine only (`DemandScheme.swift:115`). A: goal shapes complement
  days, written days stay as authored. B: goal also re-bands written strength
  rows.

### Tier 2. Progressive overload

- One load rule. The plan note ("target: X lb", best-ever e1RM +2.5% plus
  autoregulation, `WorkoutGenerator+Prescription.swift:15`) and the log pill
  ("SUGGESTED · X", last session +5 lb, `LogScreenHelpers.swift:50`) use
  different math and can show different numbers for the same lift.
- One deload clock. `SeasonPhaseBadge` reads calendar math
  (`MesocycleProgression.status`, week-of-phase mod 4) on Week and Progress,
  while the planner deloads through `PlanArc`. The badge reads `PlanArc` and
  the calendar cycle goes.
- A per-lift "next 4 weeks" line on the exercise detail.

### Tier 3. Volume and intensity

- Weekly hard-set ledger per muscle (sets at RIR 3 or less, primary muscle
  counts 1, secondary 0.5). `MuscleVolume` today is tonnage for the top 5
  muscles, display only.
- A band per goal (size about 10 to 20, strength lower). Shown on Week.
  Complement days trim or add sets to stay in band.

### Tier 4. Whole body

- Weekly pattern ledger over five groups: knee, hinge, push, pull, core/carry.
- A complement day fills any group the week is missing.
- Measured 2026-12-02 in `coach.db`: 223 of 348 sport/phase routine groups
  have no routine for at least one group (pull missing in 122, push 101,
  hinge 96, core 76, knee 60). All 1,932 routine exercises carry a pattern tag.

### Tier 5. Cardio (strategy decided 2026-12-02: follow the competitors)

How the competition handles it:
- Fitbod: a cardio block added to the start or end of a lift session, length
  set by goal (most for weight loss, least for powerlifting).
- Garmin: counts intensity minutes against 150 moderate or 75 vigorous a week,
  vigorous minutes counted double.
- WHOOP: separate weekly targets for time in zones 1 to 3 and zones 4 to 5;
  higher zones on high-recovery days, zones 1 and 2 on low-recovery days.
- Ladder: conditioning days written into the program itself.
- Uphill Athlete: aerobic base is the sport plan; zones come from the
  athlete's own training data.

Plan, in build order:
1. **Aerobic ledger.** Weekly minutes from sport logs, HealthKit workouts and
   native sessions, split moderate and vigorous by activity type (HR zones
   later, from watch HR and resting HR). Target 150 moderate or 75 vigorous,
   vigorous counted double. Aerobic sport days (run, ride, tour, splitboard)
   count, so endurance-sport users often meet it with no added work.
2. **Goal scaling.** The target scales by goal and phase: endurance and
   sport-performance in base phases highest, strength and size lowest.
3. **Fill the shortfall.** A cardio finisher on a lift or complement day
   first; a standalone conditioning day when the week has room. Never on a
   written sport day.
4. **Intensity by recovery.** Zone 2 by default; intervals only on a good
   recovery day (reads Tier 6).
5. **Tracking.** A weekly minutes bar on Progress; pace, distance and HR
   trends per activity.

### Tier 6. Recovery (decided 2026-12-02: wire in now)

- Sleep, HRV and resting HR are captured nightly (`PhysiologyReader`, build
  145) with no reader. Short sleep or resting HR well above baseline eases the
  day through the same path as the low-energy check-in, and the row says why.
- Same signal picks zone 2 over intervals in Tier 5.
- Deload badge fix lands in Tier 2.

### Tier 7. Adaptability

- No new features. Tests that swaps, low-energy eases and reshuffles leave the
  load rule and the Tier 3 to 5 ledgers correct.

### Tier 8. Tracking

- "Is it working" card: 4, 8 and 12 week trend of the metric tied to the
  stated objective.
- Endurance and resting-HR trend cards. Mobility and recovery trends after.

---

## Flexibility tracking (not specced)

Added 2026-12-11. Nothing here is specced or scheduled.

**Goal.** Stretch and mobility come back to the app, and a user can see their flexibility gains over time, measured from the phone camera.

**Starting set.**
- Bring stretch and mobility work back to the catalog. The 15 routines retired in 11e 4.29 and 4.30 stay retired until this track lands (owner decision 2026-12-11, `docs/PLAN-gap-backlog-2026-11e.md:50`).
- Measure range of motion from phone camera video with on-device pose estimation: body keypoints and joint angles per rep or per hold.
- Model reference: a post showing a MediaPipe-style pipeline that tracked 33 body points, joint angles and bar speed per rep from 15 s of gym footage (unverified, from pasted source).
- Track the measured range of motion over time, so the user sees flexibility gains.

**Overlaps.** PLAN-next-gen.md Track 4d (camera bar speed, `PLAN-next-gen.md:199-202`) plans a Vision-framework camera pipeline on the phone, and the two could share capture and on-device processing. Program quality Tier 8 (`ROADMAP.md`, "Mobility and recovery trends after") wants a mobility trend card. The privacy stance in PLAN-next-gen.md keeps video and keypoints on the device.

**Open questions before a spec.**
- Standing rule check: written programs first means stretch and mobility sessions must come from authored sources, and 11e recorded that the app dropped mobility days. Do they return as authored routines, as warm-up blocks inside lift days, or only as standalone range-of-motion tests?
- Which joints and positions are measured first (for example hip flexion, hamstring reach, shoulder flexion), and is a measurement a dedicated test session or taken during normal stretching?
- Does this build on 4d's camera pipeline, so 4d goes first, or does it ship on its own?
