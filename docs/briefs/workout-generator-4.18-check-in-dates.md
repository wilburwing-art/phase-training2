# Workout generator 4.18: the check-ins test compares weeks of one width

Item: docs/PLAN-backlog-2026-12-workout-generator.md 4.18. Built by the lead without a builder.

## Finding

The CI screenshots of run 51384876725 show no broken word. "WEEK OF DEC 7" fits on one line at the largest text size
and "WEEK OF DEC 14" takes two, so the rated row stands one line (56 pt) taller than the bare one. The seed counted its
weeks back from today, so the test failed from 2026-12-21, when the bare row became Dec 7. The card needs no change.

## Design

`--seed-past-weeks-demo` gives its five check-ins set Mondays, 2026-11-02 to 2026-11-30. The four the card lists have
two-digit days. The past week plans still count back from today. No other test uses the flag.

## Done

`ProgressLargeTextUITests` passes in a UI run on a date when the old seed failed.
