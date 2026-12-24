from ci_time import PIN_MARK, clock, percentile, phases, pin, wall_seconds

QUEUE = "# Work queue\n\n## Pinned\n\nAt most three.\n\n{pins}\n## Backlogs\n\n1. docs/a.md\n"
STEP = {"name": "Build", "conclusion": "success", "started_at": "2026-12-24T00:00:10Z", "completed_at": "2026-12-24T00:01:00Z"}
JOB = {"name": "unit", "conclusion": "success", "completed_at": "2026-12-24T00:04:00Z", "steps": [STEP]}


def test_percentile_is_nearest_rank():
    assert percentile(list(range(1, 21)), 0.9) == 18
    assert percentile([7], 0.9) == 7


def test_clock():
    assert clock(299.6) == "5:00" and clock(-61) == "-1:01"


def test_wall_runs_to_the_last_job_and_ignores_skipped_ones():
    late = {"name": "ui", "conclusion": "skipped", "completed_at": "2026-12-24T00:09:00Z", "steps": []}
    assert wall_seconds({"run_started_at": "2026-12-24T00:00:00Z"}, [JOB, late]) == 240


def test_phases_collects_step_seconds():
    assert phases([[JOB], [JOB]]) == {("unit", "Build"): [50, 50]}


def test_pin_lands_in_the_pinned_section_once():
    out = pin(QUEUE.format(pins=""), 400, 300, "unit / Build")
    assert out.index("## Pinned") < out.index(PIN_MARK) < out.index("## Backlogs")
    assert out.endswith("## Backlogs\n\n1. docs/a.md\n")
    assert pin(out, 400, 300, "unit / Build") is None


def test_pin_respects_the_three_pin_cap():
    assert pin(QUEUE.format(pins="- a\n- b\n- c\n"), 400, 300, "x") is None
