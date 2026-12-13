# Gap backlog, December 2026 (first round)

From eight gap lenses run 2026-12-11 against commit 4bcf0f65: feature,
signals, competitive, reach, screens, accessibility, generator and coverage.
Scouts read the code. The generator lens also ran its four test classes on a
simulator, and accessibility used `scripts/quality/contrast_check.py`. Every
finding was re-opened at its cited line or re-grepped before listing, and
checked against every earlier `docs/PLAN-gap-backlog-*.md` and
`docs/PLAN-backlog-*.md`.

The largest result is outside this doc. The signals scout found the 11d
"stop motion recording" decision unapplied, and the 11d item behind it was
missing from the file. Commit 2f333676 (2026-11-21) had cut 11d Phases 3 to
9 and its Not scheduled list, so 22 open items were lost and 11d moved to
Done. This run restored them to `docs/PLAN-gap-backlog-2026-11d.md` from
a47c8622 and returned 11d to the Backlogs list in `docs/QUEUE.md`. Three of
this run's findings duplicate restored items and are dropped below.

Open-item cap: 11e holds 1 open item and the restored 11d holds 22, so this
doc queues 7 lines (one Phase 0 line and six build items). Every other
survivor is under Not scheduled.

## Finding counts

| Lens | Produced | Survived | Dropped, and why |
|---|---|---|---|
| Feature | 4 | 1 | readiness breakdown with no release screen (11b Readiness under Progress); TwinScorecardSheet DEBUG-only (11c, 12-user-model); `WeeklyPlanOverride` "no reader" (read by `PlanOverrideSuppression.suppressedKeys`, `PlanStore+Validation.swift:14`) |
| Signals | 3 | 2 | nightly physiology with no planner reader (capture-first, PLAN-next-gen.md decision 1 and 1c, settled) |
| Competitive | 5 | 2 | annual PRs and per-hand dumbbell logging (Hevy lists both as planned, nothing shipped); mark a set incomplete (`ActiveWorkoutController.toggleSet`, `ActiveWorkoutController.swift:65`, already toggles) |
| Reach | 4 | 3 | "Still training?" push with no switch and no `NotificationBudget` check (restored 11d 4.1) |
| Screens | 4 | 3 | Health-detected confirm on Today (kept on purpose, comment at `TodayScreen.swift:124-129`) |
| Accessibility | 5 | 4 | "Delete set" with no confirm (restored 11d 3.1) |
| Generator | 0 | 0 | 61/61 pass (FilterCompositionTests 4, GeneratorWeekInvariantTests 13, SeasonFidelityTest 28, SeasonInvariantTests 16); drift 0/48824 in `docs/retro/2026-12-08-checks.md` |
| Coverage | 3 | 2 | `MotionWindow` (codec and `window(previousDoneAt:)` covered in `MotionStoreTests.swift:25-49`) |
| Total | 28 | 17 | Signals also matched the motion gate (restored 11d 4.5) and hand-built routines as preference (restored 11d 6.2); the scout dropped those before counting |

Baselines this run (first recorded run, no earlier cell to compare):
`signals_with_no_reader=3` counts only the SKILL table and ignores stale
prose at SKILL lines 120-124 (RIR, feel and hurtAreas are read now). The
screens `tap_budget_total_taps=58` reads a baseline JSON last edited
2026-09-18; the test code's references sum to 61. Item 2.2 fixes both.

Test check used below, written once. `T(Class)` means
`xcodebuild test -project PhaseTraining.xcodeproj -scheme PhaseTraining -destination 'platform=iOS Simulator,id=<booted udid>' -only-testing:PhaseTrainingTests/Class > /tmp/t.log 2>&1; grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" /tmp/t.log`
with no output expected (`PhaseTrainingUITests/Class` for UI classes). Boot
the simulator first (`xcrun simctl bootstatus <UDID> -b`), and run
`xcodegen generate` first whenever an item adds a Swift file.

Item sizing: each box is one /next session. "Logic" goes to builder-heavy,
"UI" and "Tests" to builder.

## Phase 0: owner decisions (no code until settled)

- [x] **#1 Progress card grouping (decided 2026-12-11: fixed section headers).** Section headers in a fixed order: This week, Strength, Body, Recovery, History (recommended, 5 h, item 3.1). Or collapsible groups that remember their open state (7 h, item 3.1 grows). Either answer unblocks 3.1.

## Phase 1: VoiceOver and low-vision fixes on the Log and picker screens (UI)

- [x] **1.1 Announce set logged and rest started (2.5 h, UI, builder, lens accessibility).** The check dot (`LogSetRow.swift:304-334`) flips its label from "Mark set done" to "Set done" and posts nothing. The only phone announcements are `RestTimerState.swift:354` ("Rest done"), `HoldTimerSheet.swift:265`, `CustomExerciseCreateSheet.swift:167` and `VoiceMicButton.swift:146`. Post `AccessibilityNotification.Announcement` on set done ("Set 2 logged, rest 90 seconds") and on undo, reusing the 11c 1.2 helper. Load: `phase-training-xcuitest-recipe`. Done: `grep -rn "AccessibilityNotification.Announcement" PhaseTraining | wc -l` rises by at least 2; `T(RestTimerStateTests)` and `T(ActiveWorkoutControllerTests)` print nothing. Shipped 2026-12-12: ActiveWorkoutControllerTests 34/34, RestTimerStateTests 16/16 on slot A. `ActiveWorkoutController.toggleSet` posts "Set N logged, rest S seconds", "Set N logged" (no rest) or "Set N not done" through an injectable `announce` closure; `logSet` stays quiet because the voice card and Siri intent speak their own line. The grep count went 7 to 8, one shared posting site in place of the planned two (the item measured 8 by counting a `UIAccessibility.post` line too); the five new cases cover set done and undo.
- [x] **1.2 Control outlines at 3:1 and 44 pt targets (4 h, UI, builder, lens accessibility).** The `line` token measures 1.21 to 1.44:1 and is the only outline on the 36x36 info buttons (`ExercisePickerSheet.swift:329-331`, `SubstituteExerciseSheet.swift:179-181,240-242`), the pencil (`OverrideTodaySheet.swift:219-227`), and Regenerate and Save (`CoachRequestScreen.swift:315-331`). Switch them to `lineStrong` (3.14 to 3.74:1). Grow hit areas to 44 pt with `.contentShape` and frame and keep the drawn size: the info and pencil buttons above, the check-in event trash (32x32, `CheckInEventsScreen.swift:198-203`), the injury remove (`InjuriesEditorSheet.swift:211-216`, about 23 pt), the favorites remove (`FavoritesEditorSheet.swift:88-92`), the belief control (`Progress/BeliefScreen.swift:298-303`), and the watch set toggle (`PhaseTrainingWatchApp.swift:139-146`, glyph-sized under `.plain`). Load: `watchos-companion-build-and-sim-verify` for the watch build. Done: `grep -n "stroke(Color.line," PhaseTraining/Screens/ExercisePickerSheet.swift PhaseTraining/Screens/SubstituteExerciseSheet.swift PhaseTraining/Screens/OverrideTodaySheet.swift PhaseTraining/Screens/CoachRequestScreen.swift` prints nothing; `snapshot_ui` on the picker shows the info button frame at 44 or more; the watch scheme builds; `T(TapBudgetTests)` prints nothing. Built 2026-12-12. Ticked 2026-12-12 after UI runs on 3a5207a8: TapBudgetTests 14/14 (run 49055342334), CustomExerciseUITests 1/1 (run 49057067140); both had passed locally on slot A. Every control outline in the four files is `lineStrong` now (the info buttons, pencil, Regenerate, Save, and the tappable row cards beside them); the done grep still prints `ExercisePickerSheet.swift:213`, the broadened-results banner, which is not a control and keeps `line`. Info and pencil buttons draw at 36 inside a 44x44 frame with `.contentShape`; the check-in trash, injury remove, belief trash and watch set toggle get a 44 pt min frame; the favorites remove gets 44x44 with negative padding so the chip keeps its size. `CustomExerciseUITests` now asserts the picker info button frame is at least 44x44 (no tap tool in XcodeBuildMCP here, so `snapshot_ui` could not reach the picker). iOS and watch schemes build.

## Phase 2: signals, reach and doc drift

- [x] **2.1 Exercises added to Today feed affinity (5 h, logic, builder-heavy, lens signals).** `appendExercise` (`TodayScreen+TemplateEditor.swift:266-279`, also `DayWorkoutPreviewSheet.swift:447`) changes the template and records no intent. Only logged ad-hoc picks reach rotation (`PlanStore+LoggedSession.swift:28-36`). Add `MemoryStore.recordAdd(name:)` next to `recordSwap` (`MemoryStore.swift:123`), giving +1 affinity on the third add of the same exercise, so the existing affinity read ranks it higher in swap and accessory pools. Authored sessions stay as written (written programs first). Update the inventory row in `.claude/skills/phase-training-behavior-signal-inventory/SKILL.md`. Load: that skill, `phase-training-generator-bias-weight-pool-not-reorder`. Done: new `AddExerciseAffinityTests` passes; `T(ExerciseSwapMemoryTests)` and `T(PatternEngineTests)` print nothing. Done 2026-12-12: `MemoryStore.recordAdd(name:)` with `TrainingMemory.addCounts` (threshold `addPromoteThreshold` = 3), called from both `appendExercise` sites; AddExerciseAffinityTests 6/6, ExerciseSwapMemoryTests 14/14, PatternEngineTests 50/50, ProfileFieldCoverageTests 2/2, BackupManagerTests 22/22, BackupCoordinatorTests 17/17, CloudBackupTests 9/9.
- [x] **2.2 Tap baseline, stale comments, signal inventory prose (2 h, Tests, builder, lens screens+feature).** `PhaseTrainingUITests/tap-budget-baseline.json` (last edited 2026-09-18) has log-workout-in-workout 2, log-workout-full 3 and log-workout-planned-full 3 where `TapBudgetTests.swift:116,130,159` reference 3, 4 and 4. Take the taps from the latest green main CI taps shard (`TAP-BUDGET-JSON` lines) and commit them. Delete the stale "until the M4 variant UI lands" comments (`AthleteState.swift:139-140`, `SportSeasonGenerator.swift:715`; the picker ships at `ProfileScreen.swift:312`) and the "SorenessCheckInSheet is now unreachable" note (`TodayScreen.swift:144-146`; Progress opens it at `ProgressScreen.swift:153,235`). Rewrite the inventory SKILL prose at lines 120-124 to say RIR, feel and hurtAreas have readers. Done: `python3 scripts/quality/lens_baselines.py --lens screens` prints `tap_budget_total_taps=61`, or the CI-measured sum; `grep -rn "M4 variant UI\|now unreachable until" PhaseTraining` prints nothing. Done 2026-12-12: taps from the taps shards of runs 49050087893 and 49004461687 (both agree): log-workout-in-workout 3, log-workout-full 4, log-workout-planned-full 4, onboarding-to-first-plan 6 (was 8); seconds left as they were (see 2.5). `lens_baselines.py --lens screens` prints `tap_budget_total_taps=59`; the M4/unreachable grep prints nothing; `test_tap_budget_diff.py` OK. No test class: the Swift diff is comment-only (checked with `git diff PhaseTraining/`). Inventory SKILL now lists RIR (`ProgressionSuggestion`), feel (`Planner.applyRecentSignalBias`) and hurtAreas (`MuscleRecovery.status`) as read.
- [x] **2.3 A tip for the Siri shortcuts (3 h, UI, builder, lens reach).** Six release App Shortcuts (`PhaseShortcuts.swift:17-80`) have no in-app mention: no TipKit and no donation anywhere (`grep -rlE "TipKit|IntentDonationManager"` is empty). Show one TipKit tip on `CompleteScreen` after the third completed session ("Say 'Log a set in Phase Training'"), dismissed for good once closed. Deployment target 17.0 has TipKit. Done: new `ShortcutTipRuleTests` passes (shows on the third session, never after dismissal). Done 2026-12-12: `ShortcutTipRule` and `ShortcutTip` (`PhaseTraining/Data/ShortcutTip.swift`), `Tips.configure()` in `PhaseTrainingApp.init`, `TipView` on `CompleteScreen` (`complete-shortcut-tip`) from 3 saved sessions on, hidden while the reminders card shows; the close button invalidates the tip and `statusUpdates` sets `pt_tip_siri_shortcut_dismissed`. ShortcutTipRuleTests 5/5. Not checked: the tip on a running Complete screen (no UI test drives it). Erase All Data clears the flag but leaves the TipKit datastore, so an erased install keeps the tip invalidated.
- [ ] **2.4 Swaps in the day preview sheet record no preference (1 h, UI wiring, builder, lens signals).** Found in 2.1: `DayWorkoutPreviewSheet.swapExercise` (`DayWorkoutPreviewSheet.swift:494`) replaces the exercise and never calls `memoryStore.recordSwap(out:in:)`, while the Today editor's swap does (`TodayScreen+TemplateEditor.swift`, `recordSwap` after the template write). The sheet already has `@EnvironmentObject memoryStore` since 2.1. Call `recordSwap(out: old.name, in: picked.name)` there and add the sheet to the writers column of the swap row in `.claude/skills/phase-training-behavior-signal-inventory/SKILL.md`. Done: `grep -n recordSwap PhaseTraining/Screens/DayWorkoutPreviewSheet.swift` prints a line; `T(ExerciseSwapMemoryTests)` prints nothing.
- [ ] **2.5 Tap-budget seconds are stale (1.5 h, Tests, builder, found in 2.2).** `tap-budget-baseline.json` seconds date from 2026-09-18 and three flows have gained a tap since. The taps shard of nightly run 49050087893 flags log-workout-in-workout CRITICAL (baseline 6.8 s, test 14.2 s; run 49004461687 had 15.3 s) and five flows SLOW (log-workout-full 27.2 s vs 13.6, log-workout-planned-full 23.6 vs 13.5, log-workout-per-set 99.1 vs 53.2, swap-exercise 15.7 vs 9.7, edit-then-start 13.0 vs 8.3). First compare the per-step gaps in the shard log (max-gap 4.0 s on log-workout-in-workout) to decide whether the time is the added tap or an app stall; if it is the tap, take the larger seconds of the two newest green taps shards into the baseline. Done: the `Tap budget drift` step of the next taps shard prints no CRITICAL line, and the item text records which cause it was.
- [ ] **2.6 Erase All Data keeps the pre-prompt answers (1 h, logic, builder, found in 2.3).** `NotificationPrePrompt.answeredKey` and `RecoveryCapturePrePrompt.answeredKey` (`PermissionPrePrompt.swift:10,26`) are `pt.prePrompt.*`, and `MemoryStore.wipeAllUserData` sweeps only keys with the `pt_` prefix plus `unprefixedKeys` (`MemoryStore.swift:206-212`). After an erase both offers stay answered, so a fresh start never shows the reminders or recovery card. Rename them to `pt_`-prefixed keys (or list them in `unprefixedKeys`) and move any stored answer once. Done: a new `EraseAllDataTests` case sets both keys, wipes, and finds them gone; `T(EraseAllDataTests)`, `T(StoreResetTests)` and `T(RemindersEditorTests)` print nothing.

## Phase 3: Progress structure (UI)

- [ ] **3.1 Group the Progress cards (5 h, UI, builder, lens screens).** Phase 0 #1 decided 2026-12-11: fixed section headers. `ProgressScreen.swift:230-254` stacks 21 cards in one column with no headers, and recovery sits about 13th. Group them under fixed headers in this order: This week, Strength, Body, Recovery, History, with recovery and readiness under one header (readiness stays on Progress). Use `.isHeader` on the group titles, as 11d 3.2 does for card titles. Load: `phase-training-tab-time-horizon-rule`, `app-part-by-part-critique`. Done: `T(ProgressScreenUITests)` prints nothing; `snapshot_ui` on seeded Progress lists the group headers in order.

## Not scheduled

Survivors past the cap, ranked. Promote one by moving it into a phase.

- Tests for `CommonInjury` and `SupersetGrouping.letter` (2 h, Tests, lens coverage): `CommonInjury.swift` (104 lines, 21 switch branches, `label(forToken:)` at :70) has no test reference outside one `CoachDatabaseTests` hit; `SupersetGrouping.letter` (`:144`) has zero calls in `SupersetGroupingTests` and `SupersetEditingTests`. New `CommonInjuryTests`, extend `SupersetGroupingTests`.
- Pinned exercise notes (5 h, logic and UI, lens competitive): Hevy 3.2.2 (2026-10-22) pins a note to an exercise or routine. `ExerciseNoteSheet.swift:1` keeps one note per exercise per session and shows it once as "Last time". A pinned note needs a per-exercise user.db column (Codable added-field rule applies).
- Equipment sets per gym (6 h, lens competitive, owner decision): Lattice "Switch Workout" (2026-04) and Hevy gyms (planned). `TrainingMemory.equipment` (`:71`) is one list. Decide between a manual switch in Plan setup (recommended) and switching by session location, which reuses the location grant.
- Watch session with no phone plan (lens reach, owner decision): `PhaseTrainingWatchApp.swift:82-90` says "Start a session on your iPhone". The Health workout starts only inside a mirrored session (`:45-49`). Decide between keeping the watch a mirror (recommended, since written programs come from the phone) and a free watch session.
- More Today widget sizes (3 h, lens reach): `TodayWidget.swift:128` supports `.systemSmall` and `.accessoryRectangular` only. Medium and circular would fit the same content.
