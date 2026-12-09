#!/usr/bin/env python3
"""Splits the UI tests into shards of about equal time, for the hosted Mac jobs.

  scripts/ui-shards.py <shard> <count>     prints the tests of shard <shard> (1-based), one a line

Every test of FlowTests is in exactly one shard: the names are read from the test file itself,
so a new test is never left out. They are dealt longest first, each to the shard with the least
time so far, by the seconds in scripts/ui-durations.txt (30 for a test not listed there). The
split depends on nothing but those two files, so every job of a run computes the same one.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TESTS = ROOT / "App/MuxwayUITests/FlowTests.swift"
DURATIONS = ROOT / "scripts/ui-durations.txt"
UNKNOWN = 30.0


def names() -> list[str]:
    found = re.findall(r"^\s*func (test[A-Za-z0-9_]+)\(\)", TESTS.read_text(), re.M)
    if len(found) != len(set(found)):
        raise SystemExit("a test name appears twice in FlowTests.swift")
    return found


def durations() -> dict[str, float]:
    out = {}
    for line in DURATIONS.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, seconds = line.split()
        out[name] = float(seconds)
    return out


def split(count: int) -> list[list[str]]:
    took = durations()
    shards: list[list[str]] = [[] for _ in range(count)]
    totals = [0.0] * count
    for name in sorted(names(), key=lambda n: (-took.get(n, UNKNOWN), n)):
        i = min(range(count), key=lambda k: (totals[k], k))
        shards[i].append(name)
        totals[i] += took.get(name, UNKNOWN)
    return shards


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("usage: ui-shards.py <shard> <count>")
    shard, count = int(sys.argv[1]), int(sys.argv[2])
    if not 1 <= shard <= count <= 16:
        raise SystemExit("the shard is 1 to the count, the count at most 16")
    for name in sorted(split(count)[shard - 1]):
        print(name)


if __name__ == "__main__":
    main()
