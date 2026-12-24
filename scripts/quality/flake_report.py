#!/usr/bin/env python3
"""List the flaky tests in this repo's CI history, from the `test` workflow's logs.

A test is flaky when the same commit gave it both results. Two sources show that:
- absorbed: a case failed and then passed inside one job. The UI shards retry a
  case up to twice, and re-run crashed cases once, so the job can end green.
- split: a case ended red in one run and green in another run of the same commit
  (nightly against push, or a re-run attempt).
A case that only ever ended red on its commit is listed as `red` and is not
counted as a flake: a real regression looks the same.

Logs come from `gh api .../attempts/N/logs` (GitHub keeps 90 days) and are
cached, so a repeat run downloads only new ones.

Usage:
  python3 scripts/quality/flake_report.py [--days 7] [--cache DIR] [--json OUT]

Exit codes: 0 report printed, 2 the CI data could not be read.
"""

import argparse
import collections
import concurrent.futures
import datetime
import io
import json
import os
import re
import subprocess
import sys
import zipfile

ANSI = re.compile(r"\x1b\[[0-9;]*m")
SUITE = re.compile(r"^Test Suite '([A-Za-z0-9_]+)' started")
PASS = re.compile(r"^\s+✔\S*\s+(\S+) \((\d+(?:\.\d+)?) seconds\)")
FAIL = re.compile(r"^##\[error\]\s{2,}([A-Za-z_]\w*),? (.*)")
RED = re.compile(r"^\s+(?:\w+\.)?(\w+)\.(\w+)\(\)")
INFRA = re.compile(
    r"Failed to (launch|terminate|get background assertion|get launch progress|get screenshot)"
    r"|Timed out while (launching|requesting)|Test crashed|execution time allowance"
    r"|Stall on main|preflight|Lost connection|Failed to synthesize event"
)
JOBS = re.compile(r"^\d+_(.*)\.txt$")
WORKFLOW = "test.yml"


def gh(*args):
    return subprocess.run(["gh", *args], check=True, capture_output=True).stdout


def parse_job(text):
    """Return {Suite.case: {"passed": n, "errors": [...], "red": bool, "seconds": max}}."""
    cases = collections.defaultdict(lambda: {"passed": 0, "errors": [], "red": False, "seconds": 0.0})
    suite, in_red = None, False
    for raw in ANSI.sub("", text).splitlines():
        line = raw[29:]  # drop the timestamp
        if line.startswith("Failing tests:"):
            in_red = True
            continue
        if in_red:
            m = RED.match(line)
            if m:
                cases[f"{m[1]}.{m[2]}"]["red"] = True
                continue
            in_red = False
        if m := SUITE.match(line):
            suite = m[1]
        elif suite and (m := PASS.match(line)):
            case = cases[f"{suite}.{m[1]}"]
            case["passed"] += 1
            case["seconds"] = max(case["seconds"], float(m[2]))
        elif suite and (m := FAIL.match(line)):
            cases[f"{suite}.{m[1]}"]["errors"].append(m[2].strip())
    return dict(cases)


def parse_zip(data):
    jobs = {}
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for name in z.namelist():
            if m := JOBS.match(name):
                cases = parse_job(z.read(name).decode("utf-8", "replace"))
                if cases:
                    jobs[m[1]] = cases
    return jobs


def fetch(run, attempt, cache):
    path = os.path.join(cache, f"{run['databaseId']}-{attempt}.zip")
    if not os.path.exists(path):
        data = gh("api", f"repos/{{owner}}/{{repo}}/actions/runs/{run['databaseId']}/attempts/{attempt}/logs")
        with open(path + ".tmp", "wb") as f:
            f.write(data)
        os.replace(path + ".tmp", path)
    with open(path, "rb") as f:
        return parse_zip(f.read())


def outcomes(runs_jobs):
    """Flatten [(run, attempt, jobs)] into one record per case and job."""
    out = []
    for run, attempt, jobs in runs_jobs:
        for job, cases in jobs.items():
            # "Failing tests" also names a case that failed and then passed on
            # its retry, so a pass decides (nightly 51115789101).
            for case, r in cases.items():
                if r["passed"]:
                    kind = "absorbed" if r["errors"] or r["red"] else "pass"
                else:
                    kind = "red"
                out.append({
                    "case": case, "job": job, "kind": kind, "run": run["databaseId"],
                    "attempt": attempt, "sha": run["headSha"], "date": run["createdAt"],
                    "event": run["event"], "errors": r["errors"], "seconds": r["seconds"],
                })
    return out


def classify(records):
    """Return {case: summary} for every case with at least one failure."""
    green = collections.defaultdict(set)
    for r in records:
        if r["kind"] == "pass":
            green[r["case"]].add(r["sha"])
    cases = {}
    for r in records:
        c = cases.setdefault(r["case"], {"runs": 0, "absorbed": [], "split": [], "red": []})
        c["runs"] += 1
        if r["kind"] == "absorbed":
            c["absorbed"].append(r)
        elif r["kind"] == "red":
            c["split" if r["sha"] in green[r["case"]] else "red"].append(r)
    return {k: v for k, v in cases.items() if v["absorbed"] or v["split"] or v["red"]}


def first_error(rec):
    msg = rec["errors"][0] if rec["errors"] else "(no message in the log)"
    infra = [e for e in rec["errors"] if INFRA.search(e)]
    return ("[simulator] " + infra[0]) if infra else msg


def markdown(cases, days, n_runs, missing):
    flaky = {k: v for k, v in cases.items() if v["absorbed"] or v["split"]}
    red = {k: v for k, v in cases.items() if k not in flaky}
    lines = [f"{n_runs} runs in {days} days. {len(flaky)} flaky cases, {len(red)} cases only ever red on their commit."]
    if missing:
        lines.append(f"**{missing} run logs could not be read**, so this list may be short.")
    if flaky:
        lines += ["", "| Case | Flaked / jobs | Last | Run | Message |", "|---|---|---|---|---|"]
        for k, v in sorted(flaky.items(), key=lambda kv: -len(kv[1]["absorbed"] + kv[1]["split"])):
            hits = sorted(v["absorbed"] + v["split"], key=lambda r: r["date"])
            msg = first_error(hits[-1]).replace("|", "/").replace("\n", " ")[:140]
            lines.append(f"| {k} | {len(hits)} / {v['runs']} | {hits[-1]['date'][:10]} | {hits[-1]['run']} | {msg} |")
    if red:
        lines += ["", "Only red: " + ", ".join(f"{k} ({len(v['red'])})" for k, v in sorted(red.items()))]
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--days", type=int, default=7)
    ap.add_argument("--cache", default=os.path.expanduser("~/Library/Caches/phase-training-ci-logs"))
    ap.add_argument("--json")
    a = ap.parse_args(argv)
    os.makedirs(a.cache, exist_ok=True)
    since = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=a.days)).strftime("%Y-%m-%dT%H:%M:%SZ")
    try:
        runs = json.loads(gh("run", "list", "--workflow", WORKFLOW, "--limit", "2000", "--created", f">={since}", "--json",
                             "databaseId,attempt,conclusion,createdAt,event,headSha,status"))
    except (OSError, subprocess.CalledProcessError, ValueError) as e:
        print(f"flake_report: cannot list runs: {getattr(e, 'stderr', b'') or e}", file=sys.stderr)
        return 2
    todo = [(r, n) for r in runs if r["status"] == "completed" for n in range(1, r["attempt"] + 1)]
    got, missing = [], 0

    def one(item):
        try:
            return item[0], item[1], fetch(item[0], item[1], a.cache)
        except (OSError, subprocess.CalledProcessError, zipfile.BadZipFile):
            return None

    with concurrent.futures.ThreadPoolExecutor(12) as pool:
        for res in pool.map(one, todo):
            if res is None:
                missing += 1
            else:
                got.append(res)
    if todo and not got:
        print("flake_report: no run log could be read", file=sys.stderr)
        return 2
    cases = classify(outcomes(got))
    if a.json:
        with open(a.json, "w") as f:
            json.dump(cases, f, indent=1)
    print(markdown(cases, a.days, len(got), missing))
    return 0


if __name__ == "__main__":
    sys.exit(main())
