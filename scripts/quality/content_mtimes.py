#!/usr/bin/env python3
"""Give every tracked file and folder an mtime taken from its git object hash.

A fresh checkout stamps every file "now", so a restored DerivedData rebuilds
everything. With these stamps an unchanged file keeps its mtime across
runners and a changed file gets a different one.
"""
import os
import subprocess

EPOCH, SPAN = 1_000_000_000, 500_000_000  # 2001 to 2017: always in the past


def stamp(sha: str) -> int:
    return EPOCH + int(sha[:12], 16) % SPAN


def main() -> None:
    out = subprocess.run(["git", "ls-tree", "-r", "-t", "-z", "HEAD"], capture_output=True, text=True, check=True).stdout
    entries = [e.split("\t", 1) for e in out.split("\0") if e]
    for meta, path in entries:
        t = stamp(meta.split()[2])
        if os.path.lexists(path):
            os.utime(path, (t, t), follow_symlinks=False)
    print(f"Stamped {len(entries)} paths")


if __name__ == "__main__":
    main()
