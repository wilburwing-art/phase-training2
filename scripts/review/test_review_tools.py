from replay import parse_report, score_case
from risk_tier import classify, only_version_lines


def tier(*paths, diff=""):
    return classify(list(paths), diff)[0]


def test_high_paths():
    for p in (".github/workflows/test.yml", "PhaseTraining/Data/UserDatabase+Sessions.swift",
              "PhaseTraining/Data/BackupManager.swift", "PhaseTraining/Data/MemoryStore.swift", "PhaseTraining/Data/SportLog.swift",
              "PhaseTraining/Coach/CoachConversationStore.swift", "scripts/review/risk_tier.py", "PhaseTraining/Screens/PaywallView.swift",
              "proxy/coach-token/src/token.ts", ".claude/commands/next.md", "PhaseTraining/Info.plist"):
        assert tier(p) == "high", p


def test_one_risky_file_sets_the_tier():
    assert tier("docs/a.md", "PhaseTraining/X.swift", "PhaseTraining/Data/CloudBackup.swift") == "high"


def test_tests_and_look_alikes_are_normal():
    assert tier("PhaseTrainingTests/BackupManagerTests.swift") == "normal"
    assert tier("PhaseTraining/Data/SportSeason/SupportEntitlement.swift") == "normal"


def test_a_new_replay_case_does_not_raise_a_fix():
    assert tier("PhaseTraining/Data/Planner.swift", "scripts/review/cases.json") == "normal"


def test_docs_only_is_low():
    assert tier("docs/QUEUE.md", "ROADMAP.md") == "low"


def test_build_bump_is_not_high_but_a_setting_is():
    bump = "--- a/Project.yml\n+++ b/Project.yml\n-    CURRENT_PROJECT_VERSION: 172\n+    CURRENT_PROJECT_VERSION: 173\n"
    assert only_version_lines(bump)
    assert tier("Project.yml", diff=bump) == "normal"
    assert tier("Project.yml", diff=bump + "+    ENABLE_BITCODE: NO\n") == "high"


REPORT = 'text\n```json\n{"findings": [{"severity": "important", "file": "A/Planner.swift", "line": 3, "claim": "rebuildLift never sets planClock", "failure": "wrong phase"}]}\n```\n'
CASE = {"kind": "bug", "files": ["Planner.swift"], "terms": ["planClock"]}


def test_a_match_needs_the_file_and_the_term():
    f = parse_report(REPORT)
    assert score_case(CASE, f) == "caught"
    assert score_case({**CASE, "terms": ["erase"]}, f) == "missed"
    assert score_case({**CASE, "files": ["Other.swift"]}, f) == "missed"


def test_a_missing_report_is_an_error():
    assert parse_report("no json here") is None
    assert score_case(CASE, None) == "error"


def test_quiet_cases_count_important_findings():
    assert score_case({"kind": "quiet"}, []) == "quiet"
    assert score_case({"kind": "quiet"}, parse_report(REPORT)) == "flagged"
