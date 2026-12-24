# How work moves through this repo

Three levels of detail on `/roadmap`, `/spec`, `/gaps`, `/feedback`, `/next` and `/retro`.
The command files in `.claude/commands/` are the source of truth and win over
the copies in `~/.claude/commands/`. Update this doc when they change.

## Level 1: one sentence each

- **`/roadmap`**: writes an idea into `ROADMAP.md`.
- **`/spec`**: turns one roadmap section into a plan plus a list of tasks.
- **`/gaps`**: audits the app and writes a list of tasks to fix what it finds.
- **`/feedback`**: reads App Store reviews, TestFlight feedback and pasted email and writes a list of tasks for what survives.
- **`/next`**: does the next task on the list, commits it, and stops.
- **`/retro`**: reviews recent sessions and proposes fixes to the commands themselves. Runs weekly, Monday 08:00.
- **`/flakes`**: finds the tests that flaked in the last week of CI, including ones a retry turned green, and fixes the causes. Runs weekly, Monday 09:00.

```
idea ──/roadmap──> ROADMAP.md ──/spec──> PLAN-<track>.md + backlog ─┐
                                                                    ├─> docs/QUEUE.md ──/next──> commit
app code ──/gaps──────────────────────────> gap backlog ────────────┘
```

## Level 2: the files each command touches

| Command | Reads | Writes | Commits |
|---|---|---|---|
| `/roadmap <idea>` | ROADMAP.md, PLAN files, backlogs (to catch duplicates) | A `## Name (not specced)` section, or one added bullet | `ROADMAP.md` only |
| `/spec <section>` | The roadmap section, PLAN-next-gen.md, project skills | `PLAN-<track>.md`, `docs/PLAN-backlog-<YYYY-MM>-<track>.md`, a pointer line in ROADMAP, a line added to QUEUE | All 4 together |
| `/gaps [lens]` | The code, through 8 lenses (feature, signals, competitive, reach, screens, accessibility, generator, coverage) | `docs/PLAN-gap-backlog-<YYYY-MM>[b,c..].md`, a line added to QUEUE | Both |
| `/feedback [raw=<file>] [out=<dir>]` | `feedback/raw/*.json` from `scripts/asc/pull_feedback.py`, pasted email, the code, every backlog | `docs/PLAN-feedback-<YYYY-MM>[b,c..].md` (paraphrases, no review text), a line added to QUEUE | Both |
| `/flakes [days]` | `test` workflow logs (`scripts/quality/flake_report.py`), `flake-evidence-*` artifacts | Test or app code, `docs/retro/<date>-flakes.md` | Code only, to `main`, after a UI run on branch `flakes` |
| `/next` | `docs/QUEUE.md` | Code, `docs/briefs/<item>.md`, the item's checkbox, queue upkeep | Item, tick and queue together |
| `/retro` | The last `/next`, `/gaps` and `/spec` transcripts, git history | `docs/retro/<date>.md` | Edits nothing else |

**How `/next` picks from `docs/QUEUE.md`:**
1. A red main CI run is the item.
2. Otherwise, a **Pinned** item (3 max) that is not waiting on the owner.
3. Otherwise, the first open item in the first doc under **Backlogs**, phases in order.
4. A backlog doc missing from QUEUE is ignored and reported as `not queued: <path>`.

The current order lives in `docs/QUEUE.md`. Reorder it by hand.

## Level 3: the rules inside each step

**`/roadmap` (Sonnet, scribe)**
- Gives each idea one outcome: COVERED, EXTENDS, NEW or SHELVED. A keyword match alone does not count as a duplicate; it reads each hit.
- Asks the owner nothing. Missing detail goes under "Open questions", 3 max. Numbers the owner did not give are marked unverified.
- A conflict with a standing rule (written programs first, readiness under Progress) becomes the section's first open question.
- With no argument, lists every section and recommends "spec next: <name>".

**`/spec` (Fable, architect)**
- Asks every owner decision first, as one-line either/or questions in one message, and waits for the answers before writing the spec.
- Phase 0 of the backlog records the answers with the date.
- Build items run 2 to 10 h each, in dependency order. Each names:
  - its files and types (traced by a Haiku scout)
  - the skill to load
  - the test classes that prove it done
  - builder or builder-heavy
- Replaces the ROADMAP section body with a pointer and marks the heading `(specced)`.

**`/gaps` (Fable, lead)**
- One Haiku scout per lens, at most 2 simulator users at once.
- Every finding is checked at the cited code (`verify-audit-claim-before-implementing`, `ios-audit-finding-false-positives`).
- Drops anything shipped or already in an earlier gap backlog, ticked or open.
- Open gap items cap at 30 across queued gap backlogs. Survivors past the cap go under `## Not scheduled`.
- Reports produced and surviving counts per lens. Blocked items carry "(owner decision)" in their own text so `/next` skips them.

**`/next` (Fable, lead, one item per session)**
1. Checks main CI, then picks from QUEUE. If every item is blocked on the owner, lists the one action each needs and stops.
2. Reads the item, its PLAN and the area skill; a scout traces the code.
3. Writes `docs/briefs/<item>.md`: files (no overlap with other running builders), skill, done criteria, simulator slot, and who runs `xcodegen`.
4. Delegates:
   - **builder** (Sonnet) for UI and wiring.
   - **builder-heavy** (Opus, sparingly) for the generator, overload math, migrations and sync.

   Each builder runs its own tests, does not commit, and sends one final report. It stops after the same test fails the same way three times.
5. Simulator slots: A `3CF80E1F…` with `DerivedData-A`, B `0929A7A4…` with `DerivedData-B`. At most 2 builds at once.
   A diff touching user.db migrations, Erase All Data, background writers or backup adds that area's required test classes to done (list in `next.md`, REQUIRED CLASSES BY AREA).
6. Reviews the diff (logic files read in full), then `scripts/review/risk_tier.py` sets the tier from the files:

   | Tier | What | Review | Before a release |
   |---|---|---|---|
   | low | Docs only | None | Nothing |
   | normal | Everything else | `reviewer` agent, fresh context | Nothing |
   | high | CI and signing, billing, user data, coach proxy, the loop's own rules | `reviewer` agent and the security review | Owner approval |

   Every important finding is fixed or answered. Later rounds see only the new diff, and three rounds is the cap: then the item is stashed and becomes an owner decision.
   Then it runs the item's named test classes itself, ticks the checkbox only when they pass, and pushes to main.
7. Queue upkeep goes in the same commit:
   - removes the pin
   - moves a fully ticked backlog to Done
   - for a backlog from `/spec`, changes the ROADMAP heading to `(shipped <date>)` and runs `/retro`
8. The session's last line is `NEXT_STATUS: done | waiting_ci | uncommitted | red | blocked | empty`, which `~/.claude/scripts/next-loop.py` reads to decide whether to run again.

**Release gate:** `release.yml` stops before the build while a high-risk commit waits. The owner lists them with `python3 scripts/review/release_gate.py`, clears them with `python3 scripts/review/release_gate.py approve`, commits `docs/release/approvals.json`, then tags.

**Testing the reviewer:** `python3 scripts/review/replay.py` replays past breakages (`scripts/review/cases.json`) through the reviewer. Run it after any edit to `REVIEW.md` or `.claude/agents/reviewer.md`, and keep the edit only if the score holds. A new breakage adds a case. First score, 2026-12-24 on Opus: 4 of 4 bugs, 4 of 4 stale tests, 1 of 3 quiet commits left alone, about $13 of usage. `REVIEW.md` was written after reading these cases, so new cases are the fairer test.

**`/retro`** looks for:
- lost findings
- questions the owner never answered
- rule leaks (trailers, dashes, `git add -A`)
- skipped verification
- expensive sessions
- drift between what sessions did and what the commands say
- rework, red main runs and builder reports that did not match the diff, counted per window next to the cost baseline
