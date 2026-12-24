---
description: Read the last /next, /gaps and /spec sessions and propose edits to this repo's commands
argument-hint: [number of sessions, default 5; add "scheduled" for the weekly unattended run]
---

Review how the one-item-per-session loop has been running in this repo and
propose fixes to the commands themselves. Write no product code.

INPUT
$ARGUMENTS: a session count (default 5), optionally followed by
"scheduled". A scheduled run is unattended: write the report to
docs/retro/<YYYY-MM-DD>.md and file proposals (STEP 4), edit nothing
else, commit nothing.

STEP 1: MEASURE
One call each, from the repo root:
- `python3 ~/.claude/scripts/next-transcripts.py . <N> /next`
- `python3 ~/.claude/scripts/next-transcripts.py . 3 /gaps`
- `python3 ~/.claude/scripts/next-transcripts.py . 3 /spec`
- `python3 ~/.claude/scripts/next-ledger.py scan`
- `python3 ~/.claude/scripts/proposals.py list` (past proposals; do not
  re-propose a rejected one without new evidence)
- `python3 ~/.claude/scripts/next-ledger.py report` (before and after numbers
  for each past edit to `next.md`; "too few to judge" settles nothing, and
  edits listed together cannot be told apart)
- `git log -<N*2> --format='%h %ad %s%n%b' --date=format:'%m-%d %H:%M'`
- `gh run list -b main -L 10`
- `grep -cE '^\s*- \[ \]' docs/PLAN-gap-backlog-*.md docs/PLAN-backlog-*.md docs/PLAN-feedback-*.md`
- `python3 scripts/review/review_stats.py` (review rounds, declined findings,
  reverts and commits waiting at the release gate)
- `python3 scripts/quality/lens_yield.py` (per-lens yield from
  docs/gap-lens-yield.md and the `lens <name>` tags on gap items)
Read `.claude/commands/next.md`, `gaps.md`, `spec.md`, `roadmap.md`,
docs/QUEUE.md and the `## Workflow` block in CLAUDE.md. Do not open the
raw transcripts unless a summary line needs it to settle a finding.

STEP 2: CHECK EACH OF THESE AGAINST THE EVIDENCE
1. Lost findings: every "not fixed", "separately", "left it", "also found"
   or new failure named in a final message. Grep the backlog files for it.
   A finding with no backlog item is lost.
2. Waiting on the owner: every Phase 0 or "(owner decision)" line still
   open in a queued backlog, with the date its doc was added
   (`git log --diff-filter=A --format=%ad --date=short -- <doc>`) and how
   many build items it blocks. Also final messages that end on a question.
3. Queue drift: did each /next commit take the item docs/QUEUE.md order
   says it should? Name any commit that skipped ahead.
4. Test gate: did each ticked item's commit list the test classes run and
   their pass counts? Did any tick land while main CI was red?
5. Gap load: open gap items against the cap of 30 in gaps.md.
6. Rule leaks: commit trailers (`Claude-Session:`, `Co-Authored-By:`),
   em or en dashes in commit text, `git add -A`, a commit holding paths
   outside its item.
7. Cost outliers: sessions far above the median in turns, cache reads or
   minutes. Name what they spent the extra turns on, and whether a
   Sonnet lead would have done (UI or wiring item, no design).
8. Command drift: anything a session did that contradicts the repo
   commands, or that they leave unstated.
9. Quality, three counts for the window:
   - Rework: for each tick commit, a later commit in the window that
     changes one of its non-doc files and names its item id or says fix
     or regression (`git log <hash>.. --format='%h %s' -- <its files>`).
     Name each pair.
   - Red main: `test` runs on main that ended failure or cancelled, and
     the commit each ran on.
   - Report drift: sessions where the lead sent a follow-up brief because
     the builder's report did not match the diff. Open a raw transcript
     only for sessions whose tool counts show 3 or more Agent calls or any
     SendMessage.
   A count above zero is a finding when the cause is a command gap (a
   missing required class, a brief that left the file list open).
10. Lens yield, from lens_yield.py. For each /gaps lens: survival
   (survived / produced) and held (ticked items with no rework). A lens
   whose survival sits under 50% across its last runs is producing noise:
   name the finding class its verifier dropped most (the "Dropped, and
   why" column of its backlogs) and propose the edit to that lens's line in
   `.claude/commands/gaps.md` or its skill that stops it. A lens with 100%
   survival over 10+ findings and any rework is passing its verifier too
   easily: propose a check for the rework's cause. A lens whose BASELINE
   line reads "too few to judge" settles nothing; say so and move on.
   Compare against the lens_yield lines in the last report in docs/retro/.
   At most one lens edit per retro, so its effect can be read next time.
11. Review, from review_stats.py. Commits with no `Review:` line since the
   step was added skipped it: name them. More declined than fixed means the
   reviewer is noisy: propose one line for `REVIEW.md` or
   `.claude/agents/reviewer.md`. For each rework or red main pair from check
   9, say which layer should have caught it (tests, reviewer, CI) and check
   that its cause is in `scripts/review/cases.json`. An edit to the reviewer
   is kept only if `python3 scripts/review/replay.py` scores no lower than
   before; name that command in the proposal's `watch`. Do not run the replay
   in a scheduled retro: it spends usage.
Drop any finding you cannot point at with a session id, a commit hash or
a `file:line`. If nothing changed since the last report in docs/retro/,
say "no change" with the baseline line and stop.

STEP 3: REPORT
Ranked by cost to the owner, at most five findings. Each: what happened,
the evidence, and the exact edit that fixes it (which file and the text to
add or change). Name any past edit the ledger report shows made runs worse, and propose
reversing it as a finding. Then one baseline line: median minutes, turns, output
tokens and cache reads per /next session, plus the rework, red main and
report drift counts from check 9, so the next retro can compare. Fewer
minutes with more rework counts as slower. Then copy the eight
`BASELINE lens_yield` lines from check 10 as they printed, and the
`BASELINE review` line from check 11.
Then the owner-decision list from check 2, oldest first, one line each.

Apply nothing in this step.

STEP 4: FILE THE EDITS
Write `~/.claude/proposals/inbox/<YYYY-MM-DD>-<repo>.json`: a JSON list,
one entry per finding whose fix is a text edit to a file. Owner actions
(reboot, a device check) stay in the report only. Each entry:
`{"title", "finding", "file", "old_text", "new_text", "evidence", "watch",
"report"}`. `file` is an absolute path. `old_text` is copied from the file
as it is now and occurs exactly once in it, so take a whole line or two.
`watch` names the baseline number expected to move. `report` is the retro
file's path, if one was written.
Then run `python3 ~/.claude/scripts/proposals.py add <that file>`. Fix and
re-add any entry it marks invalid, once. Put the printed ids beside their
findings in the report.

Interactive runs end with: run `/approve <id>` for each edit you want, or
`/reject <id> <reason>`. A scheduled run writes the same line at the end of
its report.
