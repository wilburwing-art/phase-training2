# user-model 2.18: a rebuild keeps the coach's session details

Built by the lead. Files: `WeekOverrides.swift`, `PlanStore+EditOverrides.swift`,
`PlanStore+Generation.swift`, `PlanStore.swift`, `WeekDayEditSheet.swift`,
`PlanStoreSeamsTests`, `PlanStoreAutoReshuffleTests`, `WeekOverridesClearTests`.
Slot A. No new Swift file, so no `xcodegen generate`.

- `WeekOverrides.detailsByDate: [Date: DayDetails]?` holds the kind, sport,
  minutes, title and note. Optional, so an old payload decodes.
- `record` writes it: `shorten` the minutes, a sport edit the title and note
  (also when the day already was that sport, which changes no kind).
- `generate` applies it last, after `replayAutoMoves`, and only to a day with
  the same kind and sport. A lift that moved by itself reads the missed day's
  details too, the way 2.17 reads its focus.
- `recordSwap` trades the two days' details. `clearDate` and a coach kind
  change drop them. `PlanStore.applyEdit` also drops the minutes on a kind
  change, so the saved plan and the rebuild agree.
- A shortened day holds nothing: the minutes do not change any day's kind.
- `hasAnythingFor` leaves details out, because `restDaysLeft` reads it and a
  missed day with minutes must still rest. The day sheet checks both.

Done: the new cases fail with the apply step removed; PlanStoreSeamsTests,
PlanStoreAutoReshuffleTests, WeekOverridesClearTests, PlannerTests,
BackupManagerTests, BackupCoordinatorTests, CloudBackupTests pass.
