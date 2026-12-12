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
| 2026-12-11 | 4bcf0f6 | feature | 4 | 1 | 1 | 2026-12 | until_ui_lands_markers=3 screens_with_debug_only_code=5 |
| 2026-12-11 | 4bcf0f6 | signals | 3 | 2 | 1 | 2026-12 | signals_in_inventory=9 signals_with_no_reader=3 |
| 2026-12-11 | 4bcf0f6 | competitive | 5 | 2 | 0 | 2026-12 | rivals=16 report=2026-11-10-gap-round rivals_found=16 newest_rival_release=2026-12-12 |
| 2026-12-11 | 4bcf0f6 | reach | 4 | 3 | 1 | 2026-12 | usage_keys=7 keys_with_no_request_call=0 app_shortcuts=7 widgets=2 |
| 2026-12-11 | 4bcf0f6 | screens | 4 | 3 | 3 | 2026-12 | tap_budget_flows=14 tap_budget_total_taps=58 screen_files=108 |
| 2026-12-11 | 4bcf0f6 | accessibility | 5 | 4 | 4 | 2026-12 | text_pairs_failing=0 border_pairs_below=6 fg_opacity_sites_under_aa=0 fg_opacity_sites=0 fill_opacity_sites=23 fixed_size_fonts=1 reduce_motion_reads=9 animation_sites=5 labels_phone=111 labels_watch=4 |
| 2026-12-11 | 4bcf0f6 | generator | 0 | 0 | 0 | 2026-12 | invariant_tests=61 weekly_grid_drift=0/48824@2026-12-08 |
| 2026-12-11 | 4bcf0f6 | coverage | 3 | 2 | 0 | 2026-12 | types=789 types_with_no_test_reference=327 untested_share=41% |
