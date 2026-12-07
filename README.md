# phase-training2

![CI](https://github.com/wilburwing-art/phase-training2/actions/workflows/test.yml/badge.svg)

Phase Training: an iOS training app that plans and logs workouts around the sports you do, with a watchOS companion. Data stays on the device. On TestFlight.

The app has five tabs: Today, Week, Library, Progress and Profile. Sport days are served as written from the authored routines in `coach.db`. The planner and season engine fill the complement days around them. An optional AI Coach (off by default) runs through a Cloudflare AI Gateway.

## Targets

| Target | Platform | What it is |
|---|---|---|
| `PhaseTraining` | iOS 17+ | The app |
| `PhaseTrainingWatch` | watchOS 10+ | Watch companion |
| `PhaseTrainingWidgets` | iOS 17+ | Widgets and the rest-timer Live Activity |
| `PhaseTrainingTests` | iOS | Unit tests |
| `PhaseTrainingUITests` | iOS | XCUITest suite and tap-budget report |
| `Shared` | both | Code compiled into the app, watch and widgets |

## Build

Requires Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open PhaseTraining.xcodeproj
```

`Project.yml` is the source of truth. `PhaseTraining.xcodeproj` is generated and gitignored, so re-run `xcodegen generate` after adding a Swift file, switching branches, or a fresh clone.

The build number is `CURRENT_PROJECT_VERSION` in `Project.yml`.

### Coach token (optional)

A pre-build script, `scripts/generate-coach-secrets.sh`, writes `PhaseTraining/Generated/CoachSecrets.swift` from `~/.config/phase-training/cf-aigateway-tokens.env`:

```sh
PHASETRAINING_CF_AIG_DEV_TOKEN=...   # Debug builds
PHASETRAINING_CF_AIG_PROD_TOKEN=...  # Release builds
```

Without the file the build still succeeds and the coach reports that no token is configured. Builds made with `PHASETRAINING_BETA=1` ship no token.

## Test

Run one test class at a time:

```sh
xcodebuild test -project PhaseTraining.xcodeproj -scheme PhaseTraining \
  -destination 'platform=iOS Simulator,name=<device>' \
  -only-testing:PhaseTrainingTests/<ClassName> > /tmp/test.log 2>&1
grep -nE "failed \(|with [1-9][0-9]* (test )?failure|error:" /tmp/test.log
```

Pick `<device>` from `xcrun simctl list devices available`. Grep the full log: its tail shows only the UI test target. Run one test at a time per simulator.

`SubscriptionStoreFlowTests` runs only on the iPhone 17 Pro iOS 26.2 simulator and skips on 26.3 to 26.5 (FB22237318).

## Exercise catalog

`db/coach.db` and `PhaseTraining/Resources/coach.db` are build outputs. To change exercises or routines:

1. Edit `db/source/*.json`
2. Run `python3 scripts/db/build_db.py`
3. Commit the JSON and both regenerated databases together

## CI and release

| Workflow | Trigger | Does |
|---|---|---|
| `test.yml` | push to `main` or `claude/**`, PRs, nightly | Unit tests on every code push; UI tests on PRs, `main` and nightly. Docs-only pushes skip. |
| `release.yml` | tag `v*` | Archives, signs and uploads to TestFlight |
| `notify-testers.yml` | manual | Notifies testers for one build: `gh workflow run notify-testers -f build=<n>` |
| `fleet.yml` | manual | Synthetic-athlete fleet run against the private eval-rig repo |

The secrets `release.yml` needs are listed at the top of that file.

## Docs

- `ROADMAP.md`: what is next and which parts are specced
- `PLAN-*.md` and `docs/PLAN-*.md`: specs per feature
- `docs/QUEUE.md`: the build queue `/next` works from
- `docs/WORKFLOW.md`: how `/roadmap`, `/spec`, `/gaps`, `/next` and `/retro` fit together
- `docs/privacy.md`, `docs/support.md`: the published privacy and support pages
- `PLAN.md` and `handoff/`: the original 4-screen slice plan and its JSX prototype
- `CLAUDE.md`: working rules for agent sessions
