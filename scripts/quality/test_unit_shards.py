import json

from unit_shards import BUNDLE, FILE, NIGHTLY, OTHER, arguments, measure, merge, plan

SECONDS = {"A": 50, "A/test_slow": 60, "B": 40, "C": 5, OTHER: 30}


def runs_in(args: list[str], name: str) -> bool:
    """xcodebuild's rule: inside an -only-testing entry and no -skip-testing one."""
    def hit(flag: str) -> bool:
        entries = [a.split(":", 1)[1] for a in args if a.startswith(flag)]
        return any(f"{BUNDLE}/{name}" == e or f"{BUNDLE}/{name}".startswith(e + "/") for e in entries)
    return hit("-only-testing") and not hit("-skip-testing")


def times_run(seconds: dict, name: str, count: int) -> int:
    return sum(runs_in(arguments(seconds, s, count), name) for s in range(1, count + 1))


def test_every_case_runs_in_exactly_one_shard():
    for seconds in (SECONDS, json.loads(FILE.read_text())):
        names = [n if "/" in n else n + "/test_x" for n in seconds if n != OTHER]
        for count in (1, 2, 4, 5):
            for name in names + ["ClassNobodyListed/test_x"]:
                assert times_run(seconds, name, count) == 1, (name, count)


def test_nightly_cases_run_in_no_shard():
    seconds = json.loads(FILE.read_text())
    assert [times_run(seconds, n, 4) for n in NIGHTLY] == [0, 0]


def test_plan_balances_slowest_first():
    assert plan(SECONDS, 3) == [["B"], ["A/test_slow"], ["A", "C"]]


def test_measure_splits_out_listed_cases():
    log = ("Test Case '-[T.A test_slow]' passed (2.000 seconds).\nTest Case '-[T.A test_x]' passed (0.500 seconds).\n"
           "Test Case '-[T.A test_y]' failed (0.250 seconds).\n")
    assert measure(log, {"A/test_slow"}) == {"A/test_slow": 2.0, "A": 0.75}


def test_merge_takes_medians_and_folds_fast_classes():
    runs = [{"A": 10, "B": 1}, {"A": 30, "B": 1}, {"A": 20, "B": 1.2}]
    assert merge(runs, set()) == {"A": 20, OTHER: 1}
