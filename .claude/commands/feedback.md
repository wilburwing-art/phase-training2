---
description: Turn App Store reviews, TestFlight feedback and pasted email into a backlog doc that /next can run
argument-hint: [raw=<file.json> ...] [out=<dir>] [pasted email text]
---

You (Fable) are the lead. Read user feedback, group it by theme, verify
each theme against the code and the backlogs, and write a backlog doc that
/next can run item by item. Write no app code.

INPUT
Arguments: $ARGUMENTS
- `raw=<path>` (repeatable): read these raw files and skip the pull.
- `out=<dir>`: a dry run. Write the doc into <dir> (STEP 4 still writes
  none when no theme survives), leave docs/QUEUE.md alone, and commit
  nothing. Use it for fixtures.
- Any other text, and any email the owner pastes into this session, counts
  as feedback: one item per message.

STEP 1: PULL
Without `raw=`, run `uv run scripts/asc/pull_feedback.py` once. With no
cursor yet it exits asking for `--since`; rerun it with
`--since <first day of last month>`. A non-zero exit for any other reason
stops the run: post the error line and stop.
New raw files are the `feedback/raw/*.json` files not named on the
`Raw files read:` line of any earlier `docs/PLAN-feedback-*.md`. Each file
is a JSON list of items with `source` (review, screenshot, crash), `date`,
`app_version`, `rating`, `title` and `text`. App Store reviews carry no app
version (`null`); write "version unknown" for them.

STEP 2: GROUP
Read every item. An item with no text (a crash with no comment, a rating
alone) counts as read and joins a theme only through its crash report or
device. Group the rest by the change they ask for, one theme per change.
Two items asking for the same change are one theme.

STEP 3: VERIFY
For each theme, open the code it points at. Skills
verify-audit-claim-before-implementing and ios-audit-finding-false-positives
apply. Drop the theme when it is:
- shipped (name the file and line that does it),
- already in any `docs/PLAN-*backlog*.md` or earlier `docs/PLAN-feedback-*.md`,
  ticked or open, or parked under any heading with "not scheduled" in it
  (name the doc and the item number, or the line when the entry has no
  number),
- contradicted by the code, or against a standing rule: written programs
  first (the engine never writes a sport day), readiness under Progress,
  and the decisions in ROADMAP.md and PLAN-next-gen.md.
Grep the backlogs with the theme's nouns and the type names its code uses
(through `ls docs/PLAN-*backlog*.md docs/PLAN-feedback-*.md 2>/dev/null |
xargs grep`, since zsh aborts on a glob that matches nothing).
A keyword hit alone does not drop a theme: read the item it hits.

STEP 4: WRITE
If no theme survives, write no doc and commit nothing. Post the counts
line and the reason each theme dropped, then stop.
Otherwise write `docs/PLAN-feedback-<YYYY-MM>.md` (suffix `b`, `c`, `d`
for later runs in the month; check `ls docs/PLAN-feedback-*`), or
`<out>/PLAN-feedback-<YYYY-MM>.md` on a dry run:
1. Header: `# Feedback backlog <YYYY-MM-DD>` and one paragraph naming the
   sources.
2. `Raw files read: <file names, comma separated, or none>` and
   `Pasted messages read: <n>`.
3. The count line, exactly:
   `Counts: <n> read, <t> themes, <s> survived.`
   Read counts every item from the raw files plus every pasted message.
4. A `## Dropped` list: one line per dropped theme with its reason and the
   file, line or backlog item that settles it.
5. `## Phase 0: owner decisions` when a theme needs a product call: one
   checkbox per decision, numbered `#1`, `#2` in the doc, with two named
   options, recommendation first. The item it gates carries
   `owner decision, after #N` in its bold title.
6. `## Phase 1: fixes` with one checkbox item per surviving theme, in the
   gap backlog item format: bold title `**1.N <title> (<h> h, logic|UI,
   builder|builder-heavy, <k> reports).**`, then the evidence (the
   paraphrase, the app versions, the code it points at with file and
   line), the files and types to touch, the skill to load, and the test
   classes that show it done (`new <Name>` for a class the item creates;
   check existing names with
   `grep -rlE "(class|struct) <Name>\b" PhaseTrainingTests PhaseTrainingUITests`).
   An item that needs an owner decision, device action, account or
   entitlement says so in its bold title so /next skips it. A dependency
   goes in the bold title as `after 1.2`.
Quote no review, tester or email text. The doc is committed and the raw
files are gitignored, so write a paraphrase and the count of reports
behind it. Copy no reviewer name, nickname, territory or email address.

STEP 5: QUEUE AND COMMIT (skip on a dry run)
Add the doc to the bottom of `## Backlogs` in docs/QUEUE.md. Run
`git status --short`, stage the doc and docs/QUEUE.md by path, commit with
subject `feedback: <s> items from <n> reports` and no trailer, check
`git log -1 --format=%B`, and push to main.

POST
Three lines at most: the counts line, the doc path, and the first item
/next will pick from it. With no doc: the counts line, "no doc", and one
line per dropped theme with its reason.
