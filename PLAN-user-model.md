# User model

Specced 2026-12-02. Backlog: `docs/PLAN-backlog-2026-12-user-model.md`.
Owner decisions (Phase 0 there): build now, alongside the hand-sold $100
test; three qualities; strength rates fitted per user, the rest on priors; a
separate lift-trend model shown only once it beats last value; opt-in test
weeks; the planner adapts the week on its own; the belief page sits behind
Pro.

Background: the product discussion (pricing thesis, the four layers,
projections, hard parts) lived in ROADMAP.md under "Premium tier: a full
model of the user" up to commit c878c9f8. This file replaces it.

## Problem

The app holds months of sessions, missed days, outcomes and (since
2026-11-15) nightly HRV, resting HR and sleep, and turns almost none of it
into a belief about the person. `FormModel` (`Data/FormModel.swift`) runs one
fitness-fatigue curve on total minutes with fixed constants and feeds only the
counterfactual and a DEBUG sheet. `SessionLikelihoodEngine`
(`Data/SessionLikelihood.swift:48`) knows attendance by weekday and feeds
the coach and the check-in, never the plan. A missed day is reshuffled only
when the user opens the weekly check-in and taps a card there
(`CheckInMissedScreen.swift:51`, the only caller of `applyMissedReshuffle`),
so a Tuesday miss leaves the rest of the week as planned. Progress shows
a current 1RM and a delta (`ProgressScreen+BodyCards.swift:317`), with no
trend and no forecast. The 2026-11-15 decision to show readiness on its own
page under Progress is unbuilt.

Done means: the planned week bends to how this person actually trains, with
no taps, and a Progress page states what the app believes about them, how
sure it is, and how its past calls scored.

## Parts

1. **Quality load.** Each day's load split into strength, aerobic and tissue
   minutes. Lift sessions count to strength and tissue; sport and Health
   workouts by a per-sport weight table (endurance sports to aerobic, climbing
   and skiing to tissue and aerobic). Extends `buildLoadEvents`
   (`GeneratorContext.swift:358`, max of three sources per day).
2. **Per-quality form.** `FormModel` takes parameters; one fitness and one
   fatigue curve per quality. Literature priors (42/7 days, gain 3) for all
   three on day one, labeled "default" on the page.
3. **Strength rates fitted per user.** Fitness and fatigue time constants for
   strength, fitted against top-set e1RM on the `CanonicalLift` main lifts
   (Epley, `StrengthStandards.swift:110`), shrunk toward the priors, reported
   with a range. Aerobic and tissue stay on priors until an outcome for them
   exists.
4. **Lift trend.** A per-lift trend with a band, separate from the shelved
   twin. Each week it freezes a prediction for each main lift; when the lift
   is logged the pair is scored against last value. The chart appears for a
   lift once the trend beats last value on 30 scored pairs.
5. **Adherence.** Attendance rate by weekday, session length (under 45, 45
   to 70, over 70 minutes) and day kind, plus a week-of-block fade, each a
   Beta rate shrunk toward the person's pooled rate. Built on
   `SessionLikelihoodEngine.History`.
6. **The planner adapts on its own.** A placement pass puts long sessions on
   the weekdays this person keeps, replacing the binary skip-streak bias
   (`Planner.applySkipStreakBias`). A missed lift day is reshuffled
   automatically through `MissedWorkoutAutopilot.proposeReshuffle`, with a
   reason line on Week and an undo there; Today opens on the session for
   today with no banner. The engine still moves, ranks and scales authored
   sessions only; protected days and the 2-per-week reshuffle cap stand.
7. **Test weeks.** Opt-in. When `PlanArc` signals a deload, an opted-in user
   gets a test week instead: one lift day per main lift becomes an authored
   test routine (work up to a top set of 3 at RPE 8 to 9). Logged top sets
   become calibration points and score the lift-trend forecast.
8. **"What I believe about you"** under Progress, behind Pro through a new
   entitlement on the `SupportEntitlement` pattern. Sections: form per quality
   (fitted or default), recovery speed with its range, the days and lengths
   the person keeps and fades, lift trends (where the gate passed), and the
   scorecard of test weeks. Corrections: exclude a date range for a fixed
   reason (illness, injury, travel, logging error); excluded days leave every
   fit.

## Data sources and update cadence

| Parameter | Source | Updates |
|---|---|---|
| Quality load | `SavedSession`, `ImportedWorkout`, `SportLogEntry` | each saved session or import |
| Form per quality | quality load, 120-day window | on Progress open and each plan build |
| Strength time constants | main-lift top sets, quality load | weekly, at plan rollover |
| Lift trend and frozen predictions | top sets per `CanonicalLift` | weekly freeze; scored when the lift is logged |
| Adherence rates | `DayOutcome`, `MissedWorkoutEntry`, planned day length | at each plan build |
| Test results | logged test-routine sessions | when a test session is saved |
| Corrections | the belief page | when the user edits one |

All of it stays on device in UserDefaults (`pt_user_model_*`), joins the
backup envelope and the erase, and stays out of the coach snapshot.

## Gates

- Strength constants read "learned" only after 8 weeks with 2+ sessions a
  week and 6+ main-lift e1RM points; before that the page shows the prior.
- Lift-trend chart per lift: beats last value on 30 scored pairs.
- Adherence moves a session only when the weekday-length rate has 6+ samples
  and sits 15+ points under the pooled rate.
- Placement pass and auto-reshuffle ship after the fleet replay recovers the
  planted weekday rates within 0.10 and the planner tests pass.
- Physiology (HRV, sleep) joins the model through Track 1c in
  `PLAN-next-gen.md`, under that track's gate.

## Out of scope

Season-length projections with probabilities; goals and values (what wins
when two goals collide); life context beyond calendar travel (3a) and places
(3c); power and per-tissue qualities (knees, fingers, low back); fitting
aerobic or tissue rates; population priors from other users (Track 5); the
human-coach tier and its sales test; anything on Today beyond the reshuffled
session itself.
