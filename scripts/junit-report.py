#!/usr/bin/env python3
"""Merges the run's JUnit XML files into one results.xml and writes summary.md.

    scripts/junit-report.py <run directory> <xml file or directory>...

Tests are classified by their class and name: the end-to-end class's s* security, f* feature,
the rest of it and the run's own checks "check"; the XCUITest class UI; the rest unit. Whether
the Mac half and iPhone Duo's poses ran is read from <run>/mac-status.txt (scripts/e2e.sh
writes it in every run), else from <run>/ui-skipped.txt and <run>/duo-open-skipped.txt.
"""

import datetime
import pathlib
import subprocess
import sys
import xml.etree.ElementTree as ET


def kind(classname, name):
    short = classname.rsplit(".", 1)[-1]
    bare = name[4:] if name.startswith("test") else name
    if short in ("E2ETests", "RunChecks"):
        if bare[:1] in ("s", "S") and bare[1:2].isdigit():
            return "e2e-security"
        if bare[:1] in ("f", "F") and bare[1:2].isdigit():
            return "e2e"
        return "check"
    if short == "FlowTests":
        return "UI"
    return "unit"


def main():
    run = pathlib.Path(sys.argv[1])
    files, missing = [], []
    for arg in sys.argv[2:]:
        p = pathlib.Path(arg)
        if p.is_dir():
            files += sorted(p.glob("*.xml"))
        elif p.exists():
            files.append(p)
        else:
            missing.append(arg)
    suites = ET.Element("testsuites")
    rows = []
    totals = dict(tests=0, failures=0, errors=0, skipped=0)
    for f in files:
        root = ET.parse(f).getroot()
        for suite in [root] if root.tag == "testsuite" else root.iter("testsuite"):
            suites.append(suite)
            for case in suite.iter("testcase"):
                name, cls = case.get("name", ""), case.get("classname", "")
                if case.find("failure") is not None:
                    result = "failed"
                elif case.find("error") is not None:
                    result = "error"
                elif case.find("skipped") is not None:
                    result = "skipped"
                else:
                    result = "passed"
                totals["tests"] += 1
                if result == "failed":
                    totals["failures"] += 1
                if result == "error":
                    totals["errors"] += 1
                if result == "skipped":
                    totals["skipped"] += 1
                rows.append((kind(cls, name), ".".join(cls.split(".")[-2:]), name, result, float(case.get("time") or 0)))
    # Results that were never written, because the build stopped before them, fail the run too.
    for m in missing:
        totals["tests"] += 1
        totals["errors"] += 1
        rows.append(("check", "results", m, "missing", 0.0))
    # A Mac half whose script ended with a failure fails the run even when no result says so:
    # a build that failed writes no result for the tests it never ran (seen on 2026-12-08,
    # when a UI test did not compile and the summary still said "passed").
    # A Mac half that was started and left no status at all (its SSH session dropped, seen on
    # 2026-12-08) is no pass either.
    if (run / "mac").is_dir() and not (run / "mac" / "status").exists():
        totals["tests"] += 1
        totals["errors"] += 1
        rows.append(("check", "results", "the Mac half left no status (see logs/mac-run.log)", "error", 0.0))
    for status in (run / "status", run / "mac" / "status"):
        if status.exists() and status.read_text().strip() not in ("", "0"):
            totals["tests"] += 1
            totals["errors"] += 1
            errors = [e for e in ("build-errors.txt", "watch-build-errors.txt", "build-errors-beta.txt")
                      if (status.parent / "logs" / e).exists() and (status.parent / "logs" / e).stat().st_size > 0]
            why = "the Mac script ended with status " + status.read_text().strip()
            if errors:
                why += " (" + ", ".join(errors) + ")"
            rows.append(("check", "results", why, "error", 0.0))
    for k, v in totals.items():
        suites.set(k, str(v))
    ET.ElementTree(suites).write(run / "results.xml", encoding="unicode", xml_declaration=True)

    bad = totals["failures"] + totals["errors"]
    verdict = "passed" if bad == 0 else "failed"
    commit = subprocess.run(["git", "rev-parse", "--short", "HEAD"], capture_output=True, text=True).stdout.strip()
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    order = {"e2e-security": 0, "e2e": 1, "check": 2, "unit": 3, "UI": 4}
    rows.sort(key=lambda r: (order.get(r[0], 9), r[1], r[2]))
    out = [f"# Run {run.name}", "",
           f"**{verdict}**: {totals['tests']} tests, {bad} failed, {totals['skipped']} skipped · commit `{commit}` · {now}", ""]
    env = run / "environment.txt"
    if env.exists():
        out += ["## Environment", "", "```", env.read_text().strip(), "```", ""]
    mac = run / "mac-status.txt"
    ui = run / "ui-skipped.txt"
    poses = run / "duo-open-skipped.txt"
    if mac.exists():
        out += ["## The Mac", ""] + [f"- {line}" for line in mac.read_text().splitlines() if line.strip()] + [""]
    else:
        if ui.exists():
            out += [f"The Mac half: {ui.read_text().strip()}", ""]
        if poses.exists():
            out += [f"iPhone Duo in a pose: {poses.read_text().strip()}", ""]
    # What XCUITest itself spent and redid per configuration (scripts/mac-tests.sh, xcuitest.txt):
    # neither fails a run, and both stay in sight.
    for runner in (run / "xcuitest.txt", run / "mac" / "xcuitest.txt"):
        if runner.exists():
            out += ["XCUITest's own waits and retries:", ""] + [f"- {line}" for line in runner.read_text().splitlines() if line.strip()] + [""]
    # Where the Mac half's time went, step by step (scripts/mac-tests.sh, timings.txt).
    for timings in (run / "timings.txt", run / "mac" / "timings.txt"):
        if timings.exists():
            out += ["Where the Mac's time went (UTC, seconds since the start):", "", "```"] + timings.read_text().splitlines() + ["```", ""]
    for label, name in (("Secrets", "secrets-check.txt"), ("Privacy", "privacy-check.txt")):
        check = run / name
        if check.exists():
            out += [f"{label}: {check.read_text().strip()}", ""]
    out += ["## Results", "", "| Kind | Class | Test | Result | s |", "|---|---|---|---|---|"]
    for k, cls, name, result, t in rows:
        mark = {"passed": "ok", "skipped": "skipped"}.get(result, f"**{result}**")
        out.append(f"| {k} | {cls} | {name} | {mark} | {t:.1f} |")
    (run / "summary.md").write_text("\n".join(out) + "\n")
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
