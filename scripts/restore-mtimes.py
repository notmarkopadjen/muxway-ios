#!/usr/bin/env python3
"""Sets every tracked file's modification time to its last commit's time.

A fresh checkout gives every file the time of the checkout, so a build restored from the cache
(.github/workflows/mac.yml) would find every source newer than its products and build them all
again. With the times of the commits, a file the cache's build already saw keeps its time and
only what changed since is built. Needs the history (a checkout with fetch-depth 0).
  scripts/restore-mtimes.py
"""
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main() -> None:
    tracked = set(subprocess.run(["git", "ls-files", "-z"], cwd=ROOT, check=True, capture_output=True).stdout.decode().split("\0"))
    tracked.discard("")
    log = subprocess.run(["git", "log", "--format=%x00%ct", "--name-only", "--no-renames"], cwd=ROOT, check=True,
                         capture_output=True).stdout.decode()
    when: dict[str, int] = {}
    stamp = 0
    for line in log.splitlines():
        if line.startswith("\0"):
            stamp = int(line[1:])
        elif line and line in tracked and line not in when:
            when[line] = stamp
    for name, t in when.items():
        path = ROOT / name
        if path.is_file() and not path.is_symlink():
            os.utime(path, (t, t))
    print(f"{len(when)} of {len(tracked)} tracked files given their last commit's time")


if __name__ == "__main__":
    main()
