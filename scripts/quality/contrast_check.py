#!/usr/bin/env python3
"""WCAG 2.x contrast for the accessibility lens of /gaps.

Reads the hex comments on the color tokens in PhaseTraining/Theme/Theme.swift,
grades every text token and border token against each background, then finds
every `<token>.opacity(x)` used as a foreground color (foregroundStyle,
foregroundColor) under PhaseTraining/ and grades the blended color against
each background. Opacity used as a fill or stroke is counted and not graded:
a fill is a background, and the text on it is a separate pair. The app is dark only, so there is no
light-mode pass.

Usage: python3 scripts/quality/contrast_check.py [--repo PATH] [--strict]
Prints a markdown report. The last line is the baseline a later run compares
against. --strict exits 1 when any pair fails.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

BACKGROUNDS = ["bg", "surface", "elevated"]
TEXT_TOKENS = ["ink", "ink2", "ink3", "accent", "accentDim", "ok", "danger"]
BORDER_TOKENS = ["line", "lineSoft", "lineStrong"]
TEXT_MIN = 4.5   # WCAG 1.4.3 AA, body text
UI_MIN = 3.0     # WCAG 1.4.11 AA, borders and glyphs

TOKEN_RE = re.compile(r"static let (\w+)\s*=\s*Color\(.*?//\s*#([0-9A-Fa-f]{6})")
OPACITY_RE = re.compile(r"\b(?:Color)?\.?(" + "|".join(TEXT_TOKENS) + r")\.opacity\(\s*([0-9.]+)\s*\)")


def hex_to_rgb(h: str) -> tuple[float, float, float]:
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))  # type: ignore[return-value]


def luminance(rgb: tuple[float, float, float]) -> float:
    def lin(c: float) -> float:
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def ratio(a: tuple[float, float, float], b: tuple[float, float, float]) -> float:
    la, lb = sorted((luminance(a), luminance(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def blend(fg, bg, alpha: float):
    return tuple(alpha * f + (1 - alpha) * b for f, b in zip(fg, bg))


def load_tokens(theme: Path) -> dict[str, tuple[float, float, float]]:
    return {name: hex_to_rgb(h) for name, h in TOKEN_RE.findall(theme.read_text())}


def opacity_sites(src: Path) -> list[tuple[str, int, str, float, bool]]:
    sites = []
    for f in sorted(src.rglob("*.swift")):
        if f.name == "Theme.swift":
            continue
        lines = f.read_text().splitlines()
        for n, line in enumerate(lines, 1):
            # A chart AreaMark or RectangleMark styled a few lines up is a filled region.
            in_area = any(m in "".join(lines[max(0, n - 5):n]) for m in ("AreaMark", "RectangleMark"))
            fg = ("foregroundStyle" in line or "foregroundColor" in line) and not in_area
            for tok, a in OPACITY_RE.findall(line):
                sites.append((str(f.relative_to(src.parent)), n, tok, float(a), fg))
    return sites


def report(repo: Path) -> tuple[str, int]:
    tokens = load_tokens(repo / "PhaseTraining/Theme/Theme.swift")
    missing = [t for t in BACKGROUNDS + TEXT_TOKENS + BORDER_TOKENS if t not in tokens]
    if missing:
        raise SystemExit(f"tokens not found in Theme.swift: {', '.join(missing)}")
    out, fails = [], {"text": 0, "border": 0, "opacity": 0}

    out += ["## Text tokens (4.5:1)", "", "| Token | " + " | ".join(BACKGROUNDS) + " |", "|---" * (len(BACKGROUNDS) + 1) + "|"]
    for t in TEXT_TOKENS:
        cells = []
        for b in BACKGROUNDS:
            r = ratio(tokens[t], tokens[b])
            fails["text"] += r < TEXT_MIN
            cells.append(f"{r:.2f}{'' if r >= TEXT_MIN else ' FAIL'}")
        out.append(f"| {t} | " + " | ".join(cells) + " |")

    out += ["", "## Border tokens (3:1, applies where the border is the only boundary)", "", "| Token | " + " | ".join(BACKGROUNDS) + " |", "|---" * (len(BACKGROUNDS) + 1) + "|"]
    for t in BORDER_TOKENS:
        cells = []
        for b in BACKGROUNDS:
            r = ratio(tokens[t], tokens[b])
            fails["border"] += r < UI_MIN
            cells.append(f"{r:.2f}{'' if r >= UI_MIN else ' below'}")
        out.append(f"| {t} | " + " | ".join(cells) + " |")

    sites = opacity_sites(repo / "PhaseTraining")
    fg_sites = [s for s in sites if s[4]]
    out += ["", "## Token x opacity as a foreground color (worst background, 4.5:1 text / 3:1 glyph)", ""]
    failing = []
    for path, n, tok, a, _ in fg_sites:
        worst = min(ratio(blend(tokens[tok], tokens[b], a), tokens[b]) for b in BACKGROUNDS)
        if worst < TEXT_MIN:
            failing.append((worst, path, n, tok, a))
    fails["opacity"] = len(failing)
    if failing:
        out += ["| Ratio | Site | Token |", "|---|---|---|"]
        out += [f"| {w:.2f}{'' if w >= UI_MIN else ' (under 3)'} | `{p}:{n}` | {t} x {a} |" for w, p, n, t, a in sorted(failing)]
    else:
        out.append("None under 4.5.")

    out += ["", f"BASELINE contrast: text_pairs_failing={fails['text']} border_pairs_below={fails['border']} "
                f"fg_opacity_sites_under_4.5={fails['opacity']} fg_opacity_sites={len(fg_sites)} fill_opacity_sites={len(sites) - len(fg_sites)}"]
    return "\n".join(out), fails["text"] + fails["opacity"]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[2])
    ap.add_argument("--strict", action="store_true")
    args = ap.parse_args()
    text, failures = report(args.repo)
    print(text)
    return 1 if args.strict and failures else 0


if __name__ == "__main__":
    sys.exit(main())
