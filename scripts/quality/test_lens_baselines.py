import re
from pathlib import Path

from lens_baselines import LENSES, competitive

REPO = Path(__file__).resolve().parents[2]


def test_every_lens_prints_key_value_pairs():
    for name, fn in LENSES.items():
        line = competitive(REPO, net=False) if name == "competitive" else fn(REPO)
        assert re.match(r"^\w+=\S+( \w+=\S+)*$", line), (name, line)


def test_reach_counts_both_widgets():
    assert "widgets=0" not in LENSES["reach"](REPO)
