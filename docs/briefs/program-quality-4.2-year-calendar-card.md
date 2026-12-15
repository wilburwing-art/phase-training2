# Brief: program quality 4.2, year calendar card on Progress

Backlog item: `docs/PLAN-backlog-2026-12-program-quality.md` 4.2.

Agent: builder. Slot A: simulator `3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2`,
`-derivedDataPath /Users/wilburpyn/Library/Developer/Xcode/DerivedData-A`. Run
`xcrun simctl bootstatus 3CF80E1F-2A07-4F8E-9BA9-DD0A021241B2 -b` before the first
xcodebuild. You add Swift files and own `xcodegen generate`. Do not commit.

Load first: `.claude/skills/phase-training-tab-time-horizon-rule`,
`.claude/skills/phase-training-xcuitest-recipe`.

## Today (measured 2026-12-15 on 3f1ceb7c)

- `ProgressScreen.swift:237` shows `SeasonPhaseBadge(style: .full, surface: "progress")`
  inside the "This week" group. It is the only non-preview use of `.full`.
- `SeasonTimeline.blocks(from:months:peakDate:count:calendar:)` gives phase blocks.
  `TrainingMemory.focus(for:)` gives a phase's focus.
- `PlanArc.project` is called only from `PlanStore+Generation.swift` (2 and 3 weeks ahead).

## Design

1. `Data/PlanStore+Generation.swift`: `func projectedArc(weeks: Int, today: Date = Date()) -> [ArcWeek]`.
   Same inputs as the `project` call in `arcPosition` (stored last deload, stored
   `overrides.arcDeload`, `[overrides.weekTone]`). `[]` when `sessionStore` is nil.
   `arcPosition` calls it for its two weeks instead of repeating the call.
2. New `Data/YearCalendarModel.swift`, pure, no stores:
   `init(memory: TrainingMemory, arc: [ArcWeek], today: Date, calendar: Calendar = .current)`.
   `arc[i]` is the training week `i * 7` days after `today.startOfTrainingWeek(calendar:)`.
   - `windowStart` is the first day of today's month; `windowEnd` is 12 months later
     (exclusive). `monthStarts`: the 12 month starts.
   - `blocks: [Block]`. `Block`: `phase`, `focus`, `start`, `end` (exclusive, clipped to
     the window), `isCurrent` (contains today), `endsAfterWindow`, `deloadWeeks: Int`.
     From `SeasonTimeline.blocks` for the primary sport's months, with `memory.peakDate`.
     `endsAfterWindow` is true for the last block only when the phase on `windowEnd` equals
     its phase: a block that really ends at the window edge has a real end date.
   - No primary sport, or no months for it: `hasSeasonMonths == false` and one block over
     the whole window with `memory.seasonForPlanner(weekOf: today, calendar:)`, current,
     `endsAfterWindow` true.
   - `deloadWeekStarts: [Date]`: starts of the weeks with `deloadWeek` true that
     overlap the window. A deload week belongs to the block holding its
     Monday (the first block when the Monday is before the window).
   - `fraction(of: Date) -> Double`, clamped 0...1 across the window, counted in calendar
     days so a DST change does not shift it. `todayFraction` uses it.
   - `dateLine(for: Block) -> String`:
     current with an end: "Now until Mar 31 · 15 weeks left"; later with an end:
     "Apr 1 to Oct 5 · 27 weeks"; later, `endsAfterWindow`: "From Dec 1"; current and
     `endsAfterWindow`: "Now, no end date" without months, "Now, past <MMM yyyy of the
     window's last month>" with them. The last day shown is `end` minus one day. Weeks are days / 7 rounded to nearest, minimum 1, counted from
     today for the current block; "1 week" singular. Month and day come from a
     `DateFormatter` template ("MMMd") using the calendar's locale and time zone.
   - `accessibilityLabel(for: Block) -> String`: "<phase label>, <focus label> focus,
     <date line with the dot as a comma>" plus ", 4 deload weeks" when any.
   The calendar shows season dates. The planner applies a flip at the next week start
   (1.7), so the two can differ for up to six days. That is accepted; do not snap dates.
3. New `Components/YearCalendarCard.swift`, its own `View` reading `MemoryStore` and
   `PlanStore` from the environment, building the model once per body with 53 arc weeks.
   Match `ProgressScreen.card` chrome (padding 14, surface, 12 pt radius, 0.5 line). Top to bottom:
   - Micro title "YOUR YEAR" (header trait) and, trailing, the sport's `shortName` when
     months are set.
   - The strip, full width, fixed height, `accessibilityHidden`: phase blocks in one
     bar about 22 pt high with 2 pt gaps; a lane under it with one small mark per deload
     week; a "today" line crossing bar and lane in `Color.ink` with a `Color.bg`
     outline so it reads on the lime fill; month initials (`veryShortStandaloneMonthSymbols`)
     under that, each at its month's fraction. Positions come from `fraction(of:)`.
   - Fills: in-season `accent`, pre-season `accentDim`, off-season `elevated` with a
     `lineStrong` border, event prep `ink2`, maintenance `lineStrong`. Color never
     stands alone: the rows below name each block in order with the same swatch.
   - One row per block: swatch, phase `compactLabel`, focus label, and the date line under
     them. The current row carries a small "NOW" pill. Minimum height 44 (4.3 makes the row a
     button; leave it static now). One combined accessibility element per row with the model's label and
     identifier `year-calendar-block-<index>`. Text wraps at large Dynamic Type.
   - When any deload mark exists, a legend line with the mark: "Deload week, if you keep
     each planned week". The projection assumes that, so the card says it.
   - A button, min height 44, identifier `year-calendar-edit-months`, opening
     `SeasonsEditorSheet`: "Set your season months" with no months, "Edit season months" with
     them, "Set your season phase" with no primary sport (the sheet has no month picker then).
   - Card container identifier `year-calendar-card` that keeps its children reachable
     (`.accessibilityElement(children: .contain)`).
   - Previews: months set, no months.
4. `ProgressScreen.swift`: remove the badge from "This week" and put `YearCalendarCard()` as
   the first card, between `TabHeader` and the "This week" group: a year does not sit under
   a "This week" heading. `hasNonWorkoutData` also returns true when the primary sport
   has season months. Update the card stack list in the file header.
5. `SeasonPhaseBadge.swift`: `.full` has no caller left. Delete the `Style` enum, `fullBody` and
   everything only it used, its previews, and the `style:` argument at `WeekScreen.swift:304`.
   Keep the compact pill, its identifier and its tap as they are (4.4 changes those). Fix the file header.
   Leave `MesocycleProgression` alone.

Copy has no dashes used as punctuation. "Off-season" style hyphens are fine.

## Tests

- New `PhaseTrainingTests/YearCalendarModelTests`, fixed dates, explicit Gregorian
  calendar with a DST-observing zone: 12 month starts; a Dec to Mar season seen from
  Dec 15 and from Jul 1 (block phases, starts and ends); an exact end at the window edge
  (months Dec to Mar, today Dec 15: the last block is pre-season and ends Nov 30,
  `endsAfterWindow` false); deload marks equal to the weeks `PlanArc.project` marks, built from a real `project`
  call; a deload week that starts before the window; per-block deload counts sum to the mark
  count; focus per block from `focusByPhase`; a peak date gives an event prep block; the
  no-months and no-sport states; each `dateLine` form and one accessibility label; `fraction` at
  both edges, outside them and across a DST change.
- `ProgressScreenUITests`: one new test with `--seed-progress-demo`: `year-calendar-card`
  exists, `year-calendar-block-0` exists and sits above the `progress-group-this-week` header,
  tapping `year-calendar-edit-months` opens the seasons sheet. Screenshot with `keepAlways`.

## Done

On slot A, one class at a time, all pass: `YearCalendarModelTests`, `PlanArcProjectionTests`,
`SeasonTimelineTests`, every class that references `arcPosition` (grep), then UI
`ProgressScreenUITests`, `SkiCardsUITests`, `YourLiftsUITests`, `BeliefScreenUITests`,
`SorenessReachabilityUITests`, `SeasonMonthsUITests` (the first five scroll Progress, which is now taller).
`python3 scripts/quality/contrast_check.py` reports no new failure. Send each full log to a
file under /tmp and report its path. Export screenshots of the card in both states
(months set, no months) to /tmp/pq42/ and report the paths.
