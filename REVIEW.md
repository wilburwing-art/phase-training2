# What a review looks for in this repo

Failure here means one of three things: a user's training history is lost or
comes back after an erase, a plan serves work the athlete should not do, or two
paths that should agree show different workouts.

## Check these

- **Two paths, one answer.** Generating, rebuilding, previewing and logging a
  day must read the same inputs. A new input on one path needs the others.
- **Clocks.** Plan logic reads the plan's own date. A wall-clock read in it is
  a bug.
- **Whole week.** A new exercise, routine or day is judged with the days around
  it: muscle load, recovery time and repeated movements.
- **Stored fields.** A new Codable field, database column or defaults key needs
  old data to load, and needs backup, restore and erase to cover it.
- **Background work.** A save that outlives its caller must not land after an
  erase or a restore.
- **Tests that move.** A change to what gets picked or hashed can break a test
  class nobody ran. Name the class.
- **Catalog.** `coach.db` changes only with its JSON in `db/source/`.
- **Stale docs.** A change that makes a line in `CLAUDE.md` untrue.

## Skip these

- `docs/briefs/`, `docs/schema/`, both `coach.db` files, `scripts/eval/review/`
- Fonts and tokens: `verify_font_tokens.sh` covers them
- Style, naming and cleanup

## Evidence

Give a file and line you read, and the input that fails. A guess from a name is
not a finding. Start the summary with the count, and say plainly when there is
nothing to fix.
