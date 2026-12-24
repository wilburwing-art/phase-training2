#!/bin/zsh -l
# Weekly flake pass (launchd com.wilburwing.phase-training-flakes, Monday 09:00,
# after the weekly checks and /retro). Lists the last 7 days of flaky tests from
# CI and, when there are any, runs `/flakes 7 scheduled` in a throwaway worktree
# of origin/main. Report: docs/retro/<date>-flakes.md.
set -u
REPO="$HOME/repos/phase-training2"
DATE=$(date +%F)
OUT="$REPO/docs/retro/$DATE-flakes.md"
LOG="$HOME/Library/Logs/claude-retro/$DATE-flakes.log"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pt-flakes.XXXXXX")
cd "$REPO" || exit 1

cleanup() {
  # Keep the worktree when it holds work that never reached main.
  if [ -d "$WORK/wt" ] && { [ -n "$(git -C "$WORK/wt" status --porcelain)" ] ||
       [ -n "$(git -C "$WORK/wt" log --oneline origin/main..HEAD)" ]; }; then
    echo "\nUnpushed work left in \`$WORK/wt\`." >> "$OUT"
    return
  fi
  git worktree remove --force "$WORK/wt" 2>/dev/null
  rmdir "$WORK" 2>/dev/null
}
trap cleanup EXIT

git fetch -q origin main && git worktree add -q --detach "$WORK/wt" origin/main || exit 1
cd "$WORK/wt" || exit 1

echo "# Flaky tests $DATE\n" > "$OUT"
if ! python3 scripts/quality/flake_report.py --days 7 >> "$OUT" 2>&1; then
  echo "\nCI could not be read. Nothing was checked." >> "$OUT"
  exit 1
fi
if grep -q " 0 flaky cases" "$OUT"; then exit 0; fi

"$HOME/.local/bin/claude" -p "/flakes 7 scheduled" --add-dir "$REPO/docs/retro" > "$LOG" 2>&1 &
pid=$!
# Two CI runs of the UI suite fit in 5 hours.
( sleep 18000; kill $pid 2>/dev/null ) & watchdog=$!
wait $pid; code=$?
pkill -P $watchdog 2>/dev/null; kill $watchdog 2>/dev/null
[ $code -eq 0 ] || echo "\n/flakes exited $code. Log: \`$LOG\`" >> "$OUT"
