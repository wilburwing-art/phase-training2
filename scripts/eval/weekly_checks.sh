#!/bin/zsh -l
# Weekly checks on the last 7 days of main. Writes docs/retro/<date>-checks.md and screenshots under
# ~/Library/Logs/claude-retro/shots/<date>/. Commits nothing. Runs before /retro (launchd, Monday 07:00).
#
# 1. Generator drift: Planner.generate over the GeneratorWeekInvariantTests grid at last week's main and at HEAD,
#    both against HEAD's coach.db, so only code changes show. A diff is expected when the week changed the
#    generator on purpose; the report lists how many grid days changed and the first few.
# 2. coach.db checks: validate_coverage, verify_coachdb_sync, audit_inherited_injury_fit, audit_slot_muscles,
#    test_build_db, and gen_docs.sh --check (tbls docs, codable-models.md, userdefaults-keys.md against the code).
# 3. Today screenshots at default and AX5 text size from the HEAD build.
# 4. Gap lens baselines (scripts/quality/lens_baselines.py) on the working tree, for /retro to diff.
set -u
REPO="$HOME/repos/phase-training2"
SIM="${CHECKS_SIM:-87E0E3A5-E510-4B51-A555-4014497E1BB0}"   # iPhone 17 Pro, kept out of /next's two slots
DATE=$(date +%F)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pt-checks.XXXXXX")
OUT="$REPO/docs/retro/$DATE-checks.md"
SHOTS="$HOME/Library/Logs/claude-retro/shots/$DATE"
cd "$REPO" || exit 1
git fetch -q origin main
HEAD_SHA=$(git rev-parse origin/main)
BASE_SHA=$(git rev-list -1 --before="7 days ago" origin/main)

cleanup() {
  git -C "$REPO" worktree remove --force "$WORK/base" 2>/dev/null
  git -C "$REPO" worktree remove --force "$WORK/head" 2>/dev/null
  rm -rf "$WORK"
}
trap cleanup EXIT

{
echo "# Weekly checks $DATE"
echo
echo "Range: \`$(git log -1 --format='%h %ad' --date=short $BASE_SHA)\` to \`$(git log -1 --format='%h %ad' --date=short $HEAD_SHA)\`, $(git rev-list --count $BASE_SHA..$HEAD_SHA) commits."
echo
echo "## 1. Generator drift"
echo
} > "$OUT"

xcrun simctl bootstatus "$SIM" -b >/dev/null 2>&1
dump() {  # $1 = name, $2 = sha
  local wt="$WORK/$1"
  [[ -d "$wt" ]] || git worktree add -q --detach "$wt" "$2" || return 1
  git show "${HEAD_SHA}:PhaseTraining/Resources/coach.db" > "$wt/PhaseTraining/Resources/coach.db" || return 1
  # Only the grid source and the dump compile: faster, and an older commit's unrelated test files can hit
  # compiler crashes the newer toolchain no longer tolerates (SeasonInvariantTests on Xcode 27.2, 2026-12-08).
  # MesocycleProgressionTests.swift defines ArcPosition.sweep(week:), which the grid source calls.
  find "$wt/PhaseTrainingTests" -name '*.swift' ! -name GeneratorWeekInvariantTests.swift \
    ! -name MesocycleProgressionTests.swift -delete
  cp "$REPO/scripts/eval/GridFingerprintTests.swift" "$wt/PhaseTrainingTests/"
  (cd "$wt" && xcodegen generate -q) || return 1
  (cd "$wt" && TEST_RUNNER_FP_OUT="$WORK/fp-$1.txt" xcodebuild test -project PhaseTraining.xcodeproj \
     -scheme PhaseTraining -destination "id=$SIM" -derivedDataPath "$WORK/dd-$1" \
     -only-testing:PhaseTrainingTests/GridFingerprintTests > "$WORK/$1.log" 2>&1)
  # A dump with no exercises means the run read an empty or missing coach.db: fail rather than compare.
  grep -q '"exerciseId"' "$WORK/fp-$1.txt" 2>/dev/null
}

if [[ "$BASE_SHA" == "$HEAD_SHA" ]]; then
  echo "No commits this week; skipped." >> "$OUT"
elif ! git diff --quiet "$BASE_SHA" "$HEAD_SHA" -- PhaseTraining Shared && dump base "$BASE_SHA" && dump head "$HEAD_SHA"; then
  n=$(wc -l < "$WORK/fp-head.txt" | tr -d ' ')
  changed=$(diff "$WORK/fp-base.txt" "$WORK/fp-head.txt" | grep -c '^>')
  echo "$changed of $n grid days changed." >> "$OUT"
  if (( changed > 0 )); then
    echo >> "$OUT"
    echo "Generator commits in range:" >> "$OUT"
    git log --format='- %h %s' "$BASE_SHA..$HEAD_SHA" -- PhaseTraining/Data PhaseTraining/Workout Shared >> "$OUT"
    echo >> "$OUT"; echo "First changed days (cell, day, kind, title):" >> "$OUT"; echo '```' >> "$OUT"
    diff "$WORK/fp-base.txt" "$WORK/fp-head.txt" | grep '^>' | cut -d' ' -f2-5 | head -10 >> "$OUT"
    echo '```' >> "$OUT"
  fi
else
  if git diff --quiet "$BASE_SHA" "$HEAD_SHA" -- PhaseTraining Shared; then
    echo "No app code changed; skipped." >> "$OUT"
  else
    echo "**FAILED** to build or run the dump. Last errors:" >> "$OUT"; echo '```' >> "$OUT"
    grep -hE "error:|failed \(|hung" "$WORK"/base.log "$WORK"/head.log 2>/dev/null | head -8 >> "$OUT"
    echo '```' >> "$OUT"
  fi
fi

{
echo
echo "## 2. coach.db checks"
echo
echo "Run in a clean worktree at HEAD, so uncommitted edits in the main tree are neither read nor touched."
echo
[[ -d "$WORK/head" ]] || git worktree add -q --detach "$WORK/head" "$HEAD_SHA"
cd "$WORK/head"
for cmd in "python3 scripts/db/validate_coverage.py" "bash scripts/db/verify_coachdb_sync.sh" \
           "python3 scripts/db/audit_inherited_injury_fit.py" "python3 scripts/db/audit_slot_muscles.py" \
           "uv run -q --with pytest pytest -q scripts/db/test_build_db.py" "bash scripts/schema/gen_docs.sh --check"; do
  res=$(eval "$cmd" 2>&1); rc=$?
  echo "### \`$cmd\` exit $rc"; echo '```'
  if [[ "$cmd" == *audit_inherited* ]]; then echo "$res" | grep -E "^[0-9]|!!|-- .*\(common\)"; else echo "$res" | tail -12; fi
  echo '```'; echo
done
cd "$REPO"
} >> "$OUT"

echo "## 3. Today screenshots" >> "$OUT"
APP="$WORK/dd-head/Build/Products/Debug-iphonesimulator/PhaseTraining.app"
if [[ -d "$APP" ]]; then
  mkdir -p "$SHOTS"
  xcrun simctl install "$SIM" "$APP"
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$SIM" content_size "$size"
    xcrun simctl terminate "$SIM" com.phasetraining.app 2>/dev/null
    xcrun simctl launch "$SIM" com.phasetraining.app --ui-test-onboarded --ui-test-reset --seed-plan-demo >/dev/null
    sleep 6
    xcrun simctl io "$SIM" screenshot "$SHOTS/today-$size.png" >/dev/null 2>&1
  done
  xcrun simctl ui "$SIM" content_size large
  echo "\n\`$SHOTS\`" >> "$OUT"
else
  echo "\nNo HEAD build this week (no app code changed or the build failed); none taken." >> "$OUT"
fi

echo "\n## 4. Gap lens baselines\n" >> "$OUT"
echo '```' >> "$OUT"
python3 "$REPO/scripts/quality/lens_baselines.py" --repo "$REPO" --net >> "$OUT" 2>&1 || echo "lens_baselines.py exit $?" >> "$OUT"
echo '```' >> "$OUT"
