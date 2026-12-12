from lens_yield import is_rework, parse_items, parse_ledger

LEDGER = """
| Date | Commit | Lens | Produced | Survived | Queued | Backlog | Baseline |
|---|---|---|---|---|---|---|---|
| 2026-11-17 | 7ba285a | feature | 11 | 11 | n/a | 2026-11c | none |
| 2026-12-14 | abc1234 | reach | 6 | 4 | 3 | 2026-12 | BASELINE reach: x=1 |
"""

BACKLOG = """
- [x] **1.1 Weekly shape tests (3 h, Tests, builder, lens coverage).** body
- [ ] **2.3 Rest timer label (1 h, UI, builder, lens screens+accessibility).** body
- [x] **3.1 Old item without a tag (2 h, UI, builder).** body
"""


def test_ledger_rows_parse_and_skip_headers():
    rows = parse_ledger(LEDGER)
    assert [r["lens"] for r in rows] == ["feature", "reach"]
    assert rows[0]["queued"] is None and rows[1]["queued"] == 3


def test_items_need_a_lens_tag():
    items = parse_items("2026-11c", BACKLOG)
    assert [(i.item_id, i.ticked, i.lenses) for i in items] == [
        ("1.1", True, ["coverage"]),
        ("2.3", False, ["screens", "accessibility"]),
    ]
    assert items[0].ref == "11c 1.1"


def test_rework_needs_the_exact_ref_and_a_fix_word():
    assert is_rework("Fix main CI red from 11c 7.1: shortcut count", "11c 7.1")
    assert not is_rework("Fix main CI red from 11c 7.11", "11c 7.1")
    assert not is_rework("Shortcut count lands (11c 7.1)", "11c 7.1")
    assert not is_rework("backlog: fix note for 11c 7.1", "11c 7.1")
