# /// script
# requires-python = ">=3.11"
# dependencies = ["pyjwt[crypto]>=2.8", "requests>=2.31"]
# ///
"""Pull App Store reviews and TestFlight feedback newer than the last run.

    uv run scripts/asc/pull_feedback.py                     # since the cursor
    uv run scripts/asc/pull_feedback.py --since 2026-11-01  # ignore the cursor

Sources:
  review      GET /v1/apps/{id}/customerReviews
  screenshot  GET /v1/apps/{id}/betaFeedbackScreenshotSubmissions
  crash       GET /v1/apps/{id}/betaFeedbackCrashSubmissions

Writes feedback/raw/<YYYY-MM-DD>.json, a list of items with source, date,
app_version, rating, title and text, and moves the cursor in
feedback/raw/.cursor.json to the run time. feedback/raw/ is gitignored: review
text is user content. Tester email addresses are not copied.

Auth: ASC_API_KEY_ISSUER_ID, plus ASC_API_KEY_ID or the single
~/.appstoreconnect/private_keys/AuthKey_<id>.p8 on this Mac.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

import jwt
import requests

API = "https://api.appstoreconnect.apple.com"
BUNDLE_ID = "com.phasetraining.app"
KEY_DIR = Path.home() / ".appstoreconnect/private_keys"
OUT_DIR = Path(__file__).resolve().parents[2] / "feedback/raw"
CURSOR = OUT_DIR / ".cursor.json"


def key_id() -> str:
    if os.environ.get("ASC_API_KEY_ID"):
        return os.environ["ASC_API_KEY_ID"]
    keys = sorted(KEY_DIR.glob("AuthKey_*.p8"))
    if len(keys) != 1:
        sys.exit(f"set ASC_API_KEY_ID: found {len(keys)} AuthKey_*.p8 files in {KEY_DIR}")
    return keys[0].stem.removeprefix("AuthKey_")


def token() -> str:
    issuer = os.environ.get("ASC_API_KEY_ISSUER_ID")
    if not issuer:
        sys.exit("set ASC_API_KEY_ISSUER_ID (App Store Connect > Users and Access > Integrations)")
    kid = key_id()
    key = (KEY_DIR / f"AuthKey_{kid}.p8").read_text()
    now = int(time.time())
    return jwt.encode({"iss": issuer, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})


class Client:
    def __init__(self) -> None:
        self.headers = {"Authorization": f"Bearer {token()}"}

    def get(self, url: str, params: dict | None = None) -> dict:
        if url.startswith("/"):
            url = API + url
        r = requests.get(url, headers=self.headers, params=params, timeout=30)
        if r.status_code >= 400:
            sys.exit(f"GET {url} -> {r.status_code}: {r.text[:500]}")
        return r.json()

    def pages(self, path: str, params: dict):
        """Yield (resource, included-by-id) for every resource across pages."""
        url, p = path, params
        while url:
            body = self.get(url, p)
            included = {(i["type"], i["id"]): i for i in body.get("included", [])}
            for item in body["data"]:
                yield item, included
            url, p = body.get("links", {}).get("next"), None


def parse_date(s: str) -> datetime:
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def build_version(item: dict, included: dict) -> str | None:
    rel = (item.get("relationships", {}).get("build") or {}).get("data")
    if not rel:
        return None
    build = included.get((rel["type"], rel["id"]))
    return build["attributes"].get("version") if build else None


def reviews(c: Client, app: str, since: datetime) -> list[dict]:
    out = []
    params = {"limit": 200, "sort": "-createdDate"}
    for item, _ in c.pages(f"/v1/apps/{app}/customerReviews", params):
        a = item["attributes"]
        when = parse_date(a["createdDate"])
        if when <= since:
            break  # newest first, so everything after is older
        out.append({"source": "review", "id": item["id"], "date": a["createdDate"],
                    "app_version": None, "rating": a.get("rating"), "title": a.get("title"),
                    "text": a.get("body"), "territory": a.get("territory")})
    return out


def beta(c: Client, app: str, kind: str, since: datetime) -> list[dict]:
    path = {"screenshot": "betaFeedbackScreenshotSubmissions",
            "crash": "betaFeedbackCrashSubmissions"}[kind]
    out = []
    params = {"limit": 200, "include": "build", "fields[builds]": "version"}
    for item, included in c.pages(f"/v1/apps/{app}/{path}", params):
        a = item["attributes"]
        if parse_date(a["createdDate"]) <= since:
            continue
        out.append({"source": kind, "id": item["id"], "date": a["createdDate"],
                    "app_version": build_version(item, included), "rating": None, "title": None,
                    "text": a.get("comment"), "device": a.get("deviceModel"),
                    "os_version": a.get("osVersion")})
    return out


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--since", help="YYYY-MM-DD; overrides the cursor (needed on the first run)")
    a = p.parse_args()

    if a.since:
        since = datetime.fromisoformat(a.since).replace(tzinfo=timezone.utc)
    elif CURSOR.exists():
        since = parse_date(json.loads(CURSOR.read_text())["since"])
    else:
        sys.exit(f"no cursor at {CURSOR}; pass --since YYYY-MM-DD for the first run")

    run_at = datetime.now(timezone.utc).replace(microsecond=0)
    c = Client()
    apps = c.get("/v1/apps", {"filter[bundleId]": BUNDLE_ID})["data"]
    if not apps:
        sys.exit(f"no app with bundle id {BUNDLE_ID}")
    app = apps[0]["id"]

    items = reviews(c, app, since) + beta(c, app, "screenshot", since) + beta(c, app, "crash", since)
    items.sort(key=lambda i: i["date"])
    counts = {s: sum(1 for i in items if i["source"] == s) for s in ("review", "screenshot", "crash")}

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out = OUT_DIR / f"{run_at.date().isoformat()}.json"
    if out.exists():  # a second run on the same day keeps the first run's items
        seen = json.loads(out.read_text())
        ids = {(i["source"], i["id"]) for i in seen}
        items = seen + [i for i in items if (i["source"], i["id"]) not in ids]
    out.write_text(json.dumps(items, indent=2, ensure_ascii=False) + "\n")
    CURSOR.write_text(json.dumps({"since": run_at.isoformat()}) + "\n")

    for source, n in counts.items():
        print(f"{source}: {n} new")
    print(f"wrote {out.relative_to(OUT_DIR.parents[1])} (since {since.isoformat()})")


if __name__ == "__main__":
    main()
