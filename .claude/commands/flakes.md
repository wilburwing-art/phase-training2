---
description: Find the flaky tests in the last week of CI and fix their root causes
argument-hint: [days, default 7; add "scheduled" for the weekly unattended run]
---

Find every test that CI saw flake and fix why. A flake absorbed by a retry
counts: the shard ends green and nobody sees it.

INPUT
$ARGUMENTS: days of CI history (default 7), optionally "scheduled". A
scheduled run is unattended and starts in its own worktree of origin/main:
ask nothing, and write anything left open under REPORT.

1. FIND
`python3 scripts/quality/flake_report.py --days <days>`. A line that says run
logs could not be read means the list may be short: say so in the report.
- Listed in the table: a flake, fix it.
- "Only red": read each one. Same commit never passed, so it is usually a
  regression that a later commit fixed. If the next green run holds no fix
  for it, treat it as a flake.
Also `grep -rnE "XCTSkip|XCTExpectFailure|FLAKE" PhaseTrainingTests PhaseTrainingUITests`:
a case skipped as flaky is on the list too.

2. DIAGNOSE from evidence
- `gh run download <run> -n flake-evidence-<shard>`: activities.txt has every
  step of each try with seconds, plus screenshots and the recording. Compare
  the failed try with the one that passed. Kept 30 days.
- Red shards also upload the full result bundle.
- `gh run view <run> --log` shows where in the shard the case ran. Several
  flakes in the first cases of a shard point at the simulator, not the test.
Name the race: which two things ran in an unlucky order. Then decide whether
the test or the app loses it. An app race a user can hit is an app bug: fix
the app, and keep the test as it is.
If the evidence does not settle it, add what would (a better failure message,
an attachment) and leave the case under REPORT. Do not guess a fix.

3. FIX
UITestSupport.swift lists the known shapes and has a helper for each. When
a new shape turns up, fix every test that has it and add it to that header.
Unit tests: a wall-clock read, a shared defaults key or a yield count.
Never hide a flake: no added retry, no skip, no looser assertion, no
`sleep`, no deleted check.

4. PROVE
- Unit cases: run the class 20 times on the weekly checks simulator
  (`CHECKS_SIM` in scripts/eval/weekly_checks.sh), booted first, one test run
  at a time.
- UI cases run on CI, where they flake. Push to the branch `flakes`, then
  `gh workflow run test.yml --ref flakes -f ui=true`. Wait for the run with
  an until-loop in the turn. Then read flake_report.py: a case that needed a
  retry is not fixed even when the shard is green.
- A flake at a few percent can pass by luck. Report the number of passes and
  leave "fixed" for next week's report to confirm.

5. SHIP
Send the diff to the `reviewer` agent and answer each important finding, as
/next does under REVIEW. `scripts/review/risk_tier.py` sets the tier. Commit
by named path, rebase on origin/main, push to `main`, delete the remote branch
`flakes`. Push nothing when CI on the branch is red because of the change.
Never run `scripts/review/release_gate.py approve`.

REPORT
Write docs/retro/<YYYY-MM-DD>-flakes.md in the main checkout
(~/repos/phase-training2) and do not commit it: one line per case with the
race, the fix commit or what is still missing, and passes on CI. Compare with
last week's file: a case in both came back, so its first fix missed the cause.
