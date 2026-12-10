#!/usr/bin/env python3
"""Merges the hosted Mac jobs' run directories into one run, and prints its summary.

    scripts/merge-shards.py <downloaded artifacts> <merged run directory> [smoke|full]

The build job and each shard of .github/workflows/mac.yml keep a run directory of their own
(already searched for secrets and the machine's paths before they were kept). Here their JUnit
files, timings and XCUITest counts go into one run, whose summary has every configuration's
tests in one table, the configurations one after the other, as a single job's had. A job that
left no run directory, or whose script ended badly, is a failed row of its own.
"""
import pathlib
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

# The jobs of .github/workflows/mac.yml, as the run's layout has them: the smoke run of a pull
# request or a push to main, or every test in shards (the nightly run, or by hand).
LAYOUTS = {
    "smoke": ["build", "iphone-1", "duo-1"],
    "full": ["build", "iphone-1", "duo-1", "duo-2", "duo-3"],
}


def main() -> None:
    src, run = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    expected = LAYOUTS[sys.argv[3] if len(sys.argv) > 3 else "full"]
    xunit = run / "xunit"
    xunit.mkdir(parents=True, exist_ok=True)
    timings, runner, missing, statuses = [], [], [], []
    found = {}
    for d in sorted(src.glob("*/ci-*")):
        job = d.name.split("-", 2)[-1]  # ci-<run id>-<job>
        found[job] = d
    for job in expected:
        d = found.get(job)
        if d is None:
            missing.append(job)
            continue
        for f in sorted((d / "xunit").glob("*.xml")):
            shutil.copy(f, xunit / f"{job}--{f.name}")
        if (d / "timings.txt").exists():
            timings += [f"{job}:"] + ["  " + line for line in (d / "timings.txt").read_text().splitlines()]
        if (d / "xcuitest.txt").exists():
            runner += (d / "xcuitest.txt").read_text().splitlines()
        status = (d / "status").read_text().strip() if (d / "status").exists() else ""
        if status not in ("", "0"):
            errors = [e.name for e in (d / "logs").glob("*build-errors*.txt") if e.stat().st_size > 0]
            statuses.append(f"{job} ended with status {status}" + (f" ({', '.join(errors)})" if errors else ""))
    if timings:
        (run / "timings.txt").write_text("\n".join(timings) + "\n")
    if runner:
        (run / "xcuitest.txt").write_text("\n".join(runner) + "\n")
    # The rows a single job's summary had for a missing run or a bad status.
    checks = ET.Element("testsuite", name="mac-jobs")
    for job in missing:
        case = ET.SubElement(checks, "testcase", classname="mac.RunChecks", name=f"the job {job} left no run directory", time="0")
        ET.SubElement(case, "error", message="no artifact")
    for line in statuses:
        case = ET.SubElement(checks, "testcase", classname="mac.RunChecks", name=line, time="0")
        ET.SubElement(case, "error", message=line)
    if len(checks):
        ET.ElementTree(checks).write(xunit / "mac-jobs.xml", encoding="unicode", xml_declaration=True)
    subprocess.run([sys.executable, "-I", str(pathlib.Path(__file__).with_name("junit-report.py")), str(run), str(xunit)], check=False)  # it ends with 1 for a failed run
    summary = (run / "summary.md").read_text()
    # Each configuration's count, above the one table.
    per = {}
    for f in xunit.glob("*.xml"):
        for case in ET.parse(f).getroot().iter("testcase"):
            cls = case.get("classname", "")
            if not cls.endswith("FlowTests"):
                continue
            config = cls.split(".")[-2] if "." in cls else cls
            ok = per.setdefault(config, [0, 0, 0])
            ok[0] += 1
            if case.find("failure") is not None or case.find("error") is not None:
                ok[1] += 1
            elif case.find("skipped") is not None:
                ok[2] += 1
    lines = ["Per configuration (UI tests, every shard): " + "; ".join(
        f"{c} {n} tests, {bad} failed, {sk} skipped" for c, (n, bad, sk) in sorted(per.items()))]
    title, verdict, rest = (summary.split("\n\n", 2) + ["", ""])[:3]
    merged = "\n\n".join([title, verdict, "\n".join(lines), rest])
    (run / "summary.md").write_text(merged)
    print(merged)


if __name__ == "__main__":
    main()
