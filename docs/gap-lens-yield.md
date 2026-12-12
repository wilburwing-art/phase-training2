# Gap lens yield

One row per lens per `/gaps` run, appended by `/gaps` and read by `/retro`.
Produced: findings the lens returned. Survived: findings left after
verification and dedupe. Queued: survivors written as build items (the rest
went under Not scheduled). Baseline: the lens's numeric baseline line for
that run, or `none`. Rows before 2026-12-11 come from the count tables in
the 11c and 11d backlogs; their Queued and Baseline columns were not recorded.

| Date | Commit | Lens | Produced | Survived | Queued | Backlog | Baseline |
|---|---|---|---|---|---|---|---|
| 2026-11-17 | 7ba285a | feature | 11 | 11 | n/a | 2026-11c | none |
| 2026-11-17 | 7ba285a | signals | 10 | 8 | n/a | 2026-11c | none |
| 2026-11-17 | 7ba285a | competitive | 6 | 2 | n/a | 2026-11c | none |
| 2026-11-17 | 7ba285a | reach | 9 | 8 | n/a | 2026-11c | none |
| 2026-11-17 | 7ba285a | screens | 12 | 12 | n/a | 2026-11c | none |
| 2026-11-17 | 7ba285a | accessibility | 8 | 8 | n/a | 2026-11c | none |
| 2026-11-17 | 7ba285a | generator | 10 | 9 | n/a | 2026-11c | none |
| 2026-11-17 | 7ba285a | coverage | 9 | 7 | n/a | 2026-11c | none |
| 2026-11-18 | 396da6b | feature | 5 | 5 | n/a | 2026-11d | none |
| 2026-11-18 | 396da6b | signals | 4 | 3 | n/a | 2026-11d | none |
| 2026-11-18 | 396da6b | competitive | 4 | 2 | n/a | 2026-11d | none |
| 2026-11-18 | 396da6b | reach | 6 | 6 | n/a | 2026-11d | none |
| 2026-11-18 | 396da6b | screens | 7 | 6 | n/a | 2026-11d | none |
| 2026-11-18 | 396da6b | accessibility | 4 | 4 | n/a | 2026-11d | none |
| 2026-11-18 | 396da6b | generator | 8 | 7 | n/a | 2026-11d | none |
| 2026-11-18 | 396da6b | coverage | 7 | 6 | n/a | 2026-11d | none |
