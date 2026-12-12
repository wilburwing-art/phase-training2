#!/usr/bin/env python3
"""One numeric BASELINE line per /gaps lens, for docs/gap-lens-yield.md.

Every number is a count a script can take without judgment, so two runs can
be diffed. A lens report still needs reading; these lines say whether the
thing it measures moved since the last run.

Usage: python3 scripts/quality/lens_baselines.py [--repo PATH] [--lens NAME] [--net]
--net lets the competitive lens query the public iTunes Lookup API for the
rival apps' current versions (app ids only). Without it that part prints
`skipped`.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from contrast_check import report as contrast_report  # noqa: E402

TYPE_RE = re.compile(r"^\s*(?:public |internal |private |fileprivate )?(?:final )?(?:class|struct|enum|actor) ([A-Z]\w+)", re.M)

# Usage-description key -> the call that raises its system prompt.
PERMISSION_CALLS = {
    "NSHealthShareUsageDescription": r"requestAuthorization\(toShare",
    "NSHealthUpdateUsageDescription": r"requestAuthorization\(toShare",
    "NSLocationWhenInUseUsageDescription": r"requestWhenInUseAuthorization",
    "NSCalendarsFullAccessUsageDescription": r"requestFullAccessToEvents",
    "NSMicrophoneUsageDescription": r"requestRecordPermission|AVAudioApplication\.requestRecordPermission",
    "NSSpeechRecognitionUsageDescription": r"SFSpeechRecognizer\.requestAuthorization",
    "NSAppleMusicUsageDescription": r"MPMediaLibrary\.requestAuthorization|MusicAuthorization\.request",
}


def swift_text(*dirs: Path) -> dict[Path, str]:
    return {f: f.read_text() for d in dirs if d.exists() for f in d.rglob("*.swift")}


def count(pattern: str, texts) -> int:
    rx = re.compile(pattern)
    return sum(len(rx.findall(t)) for t in texts)


def feature(repo: Path) -> str:
    src = swift_text(repo / "PhaseTraining", repo / "Shared")
    markers = count(r"until the .* lands|defaults to .* until", src.values())
    debug_entry = sum(1 for f, t in src.items() if "/Screens/" in str(f) and "#if DEBUG" in t)
    return f"until_ui_lands_markers={markers} screens_with_debug_only_code={debug_entry}"


def signals(repo: Path) -> str:
    skill = (repo / ".claude/skills/phase-training-behavior-signal-inventory/SKILL.md").read_text()
    rows = [r for r in skill.splitlines() if re.match(r"\|\s*(Did|Chose|Looked)\s*\|", r)]
    unread = [r for r in rows if re.search(r"\b(nothing|none|no reader|never read|not read)\b", r.split("|")[-2], re.I)]
    return f"signals_in_inventory={len(rows)} signals_with_no_reader={len(unread)}"


def competitive(repo: Path, net: bool) -> str:
    reports = sorted(repo.glob("audits/*/competitive.md"))
    if not reports:
        return "rivals=0 (no competitive report)"
    ids = sorted(set(re.findall(r"apps\.apple\.com/[^)\s]*/id(\d{9,10})", reports[-1].read_text())))
    line = f"rivals={len(ids)} report={reports[-1].parent.name}"
    if not net:
        return line + " newest_rival_release=skipped"
    url = "https://itunes.apple.com/lookup?id=" + ",".join(ids)
    with urllib.request.urlopen(url, timeout=20) as r:
        results = json.load(r)["results"]
    dates = sorted(x.get("currentVersionReleaseDate", "")[:10] for x in results if x.get("currentVersionReleaseDate"))
    return line + f" rivals_found={len(results)} newest_rival_release={dates[-1] if dates else 'none'}"


def reach(repo: Path) -> str:
    plist = (repo / "PhaseTraining/Info.plist").read_text()
    keys = sorted(set(re.findall(r"NS\w+UsageDescription", plist)))
    src = swift_text(repo / "PhaseTraining", repo / "Shared").values()
    never_asked = [k for k in keys if k in PERMISSION_CALLS and count(PERMISSION_CALLS[k], src) == 0]
    unmapped = [k for k in keys if k not in PERMISSION_CALLS]
    shortcuts = count(r"AppShortcut\(", src)
    widgets = count(r"(?m)^\s*struct \w+\s*:\s*Widget\b", swift_text(repo / "PhaseTrainingWidgets").values())
    out = (f"usage_keys={len(keys)} keys_with_no_request_call={len(never_asked)} app_shortcuts={shortcuts} "
           f"widgets={widgets}")
    if never_asked:
        out += f" never_asked={','.join(k.removeprefix('NS').removesuffix('UsageDescription') for k in never_asked)}"
    if unmapped:
        out += f" unmapped_keys={','.join(unmapped)}"
    return out


def screens(repo: Path) -> str:
    base = json.loads((repo / "PhaseTrainingUITests/tap-budget-baseline.json").read_text())
    taps = sum(v["taps"] if isinstance(v, dict) else v for v in base.values())
    n_screens = sum(1 for _ in (repo / "PhaseTraining/Screens").rglob("*.swift"))
    return f"tap_budget_flows={len(base)} tap_budget_total_taps={taps} screen_files={n_screens}"


def accessibility(repo: Path) -> str:
    src = swift_text(repo / "PhaseTraining").values()
    watch = swift_text(repo / "PhaseTrainingWatch").values()
    contrast = contrast_report(repo)[0].splitlines()[-1].removeprefix("BASELINE contrast: ")
    fixed = count(r"\.font\(\.system\(size:", src)
    motion = count(r"accessibilityReduceMotion", src)
    anims = count(r"withAnimation|\.animation\(", src)
    label_rx = r"\.accessibilityLabel\("
    return (f"{contrast} fixed_size_fonts={fixed} reduce_motion_reads={motion} animation_sites={anims} "
            f"labels_phone={count(label_rx, src)} labels_watch={count(label_rx, watch)}")


def generator(repo: Path) -> str:
    classes = ["SeasonInvariantTests", "GeneratorWeekInvariantTests", "FilterCompositionTests", "SeasonFidelityTest"]
    tests = sum(count(r"func test\w*\(", [(repo / f"PhaseTrainingTests/{c}.swift").read_text()]) for c in classes)
    checks = sorted((repo / "docs/retro").glob("*-checks.md"))
    drift = "none"
    if checks:
        m = re.search(r"(\d+) of (\d+) grid days changed", checks[-1].read_text())
        drift = f"{m.group(1)}/{m.group(2)}@{checks[-1].name[:10]}" if m else f"no_count@{checks[-1].name[:10]}"
    return f"invariant_tests={tests} weekly_grid_drift={drift}"


def coverage(repo: Path) -> str:
    src = swift_text(repo / "PhaseTraining", repo / "Shared")
    types = {name for t in src.values() for name in TYPE_RE.findall(t)}
    test_words = set(re.findall(r"\b[A-Z]\w+\b", "\n".join(swift_text(repo / "PhaseTrainingTests").values())))
    untested = types - test_words
    return f"types={len(types)} types_with_no_test_reference={len(untested)} untested_share={len(untested) / len(types):.0%}"


LENSES = {
    "feature": feature, "signals": signals, "competitive": None, "reach": reach,
    "screens": screens, "accessibility": accessibility, "generator": generator, "coverage": coverage,
}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[2])
    ap.add_argument("--lens", choices=list(LENSES))
    ap.add_argument("--net", action="store_true")
    args = ap.parse_args()
    for name in [args.lens] if args.lens else LENSES:
        value = competitive(args.repo, args.net) if name == "competitive" else LENSES[name](args.repo)
        print(f"BASELINE {name}: {value}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
