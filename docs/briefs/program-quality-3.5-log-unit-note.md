# Program quality 3.5: tell a metric lifter the Log screen takes pounds

Built by the lead. Slot A. Runs `xcodegen generate` (new test file).

- `LogUnitNote.shows(exercises:weightEntry:usesImperial:)` in `Screens/LogScreenHelpers.swift`: pure rule. True when the setting is metric and a row's weight column reads lbs.
- An empty unit counts as lbs, matching `weightColumnLabel`. A bodyweight row counts once its weight field is open or a set carries a weight, because its header then reads "+lbs".
- `Screens/LogScreen.swift`, title block: one text line, `log-unit-note`. Imperial lifters see no change.
- No change to rows, prefill, templates or the watch.

Done: `LogUnitNoteTests` passes (imperial, metric with an lbs row, metric with only kg rows, metric with only bodyweight rows), and a screenshot of the metric case.
