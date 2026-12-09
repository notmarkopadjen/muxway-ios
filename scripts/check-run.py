#!/usr/bin/env python3
"""The run's two searches, before a run may be recorded.

    scripts/check-run.py <run directory>

s14: every secret the run made (tokens of the throwaway hubs, their keys: the end-to-end suite
writes them to <run>/secrets/, the test hub to <run>/hub-state/secrets) appears in no file of
the run directory. s16: nothing from the local deny-list (.denylist: the owner's hosts, names,
the Mac's account) and no home path of a Mac appears there either, and no workflow names the
pull_request_target trigger or a self-hosted runner but the owner's Mac's one job: exactly one
`runs-on: [self-hosted, muxway-mac]`, in mac.yml (the owner's decision of 2026-12-09, AGENTS.md
section 6; which runs reach it is ci.yml's `where` job's to decide). Writes secrets-check.txt and
privacy-check.txt and results as JUnit XML; exits 1 when anything was found.
"""
import pathlib
import re
import sys

# The one self-hosted runner a workflow may name, in mac.yml alone.
OWNER_MAC_RUNNER = "runs-on: [self-hosted, muxway-mac]"
import xml.etree.ElementTree as ET


def main():
    run = pathlib.Path(sys.argv[1])
    secrets = set()
    sources = list((run / "secrets").glob("*")) if (run / "secrets").is_dir() else []
    if (run / "hub-state" / "secrets").exists():
        sources.append(run / "hub-state" / "secrets")
    for src in sources:
        for line in src.read_text(errors="replace").splitlines():
            if len(line.strip()) >= 8:
                secrets.add(line.strip())
    deny = []
    denylist = pathlib.Path(".denylist")
    if denylist.exists():
        for line in denylist.read_text().splitlines():
            if line.strip() and not line.lstrip().startswith("#"):
                deny.append(re.compile(line.strip(), re.I))
    home = re.compile(r"/Users/(?!Shared\b)[A-Za-z0-9._-]+")
    skip = {run / "secrets", run / "hub-state"}
    files = [f for f in run.rglob("*") if f.is_file() and not any(s in f.parents for s in skip)
             and f.name not in ("secrets-check.txt", "privacy-check.txt")]
    leaked, private = [], []
    for f in files:
        data = f.read_bytes()
        for s in secrets:
            if s.encode() in data:
                leaked.append(str(f.relative_to(run)))
                break
        if f.suffix in (".png", ".jpg"):
            continue
        text = data.decode("utf-8", errors="replace")
        if home.search(text) or any(d.search(text) for d in deny):
            private.append(str(f.relative_to(run)))
    workflows = []
    for wf in pathlib.Path(".github/workflows").glob("*.y*ml"):
        text = wf.read_text()
        allowed = OWNER_MAC_RUNNER if wf.name == "mac.yml" else ""
        rest = text.replace(allowed, "", 1) if allowed and text.count(allowed) == 1 else text
        if "self-hosted" in rest or "pull_request_target" in text:
            workflows.append(str(wf))
    (run / "secrets-check.txt").write_text(
        f"{len(secrets)} secrets searched in {len(files)} files: {'none found' if not leaked else 'FOUND in ' + ', '.join(leaked)}\n")
    found = private + workflows
    (run / "privacy-check.txt").write_text(
        f"{len(deny)} deny-list patterns and Mac home paths searched in {len(files)} files, {len(workflows)} workflow findings: "
        f"{'none found' if not found else 'FOUND in ' + ', '.join(found)}\n")
    suite = ET.Element("testsuite", name="checks", tests="2", failures=str(int(bool(leaked)) + int(bool(found))))
    for name, bad in (("s14_noSecretInAnyFileOfTheRun", leaked), ("s16_nothingOfTheMacOrTheDenyListInTheRun", found)):
        case = ET.SubElement(suite, "testcase", classname="e2e.RunChecks", name=name, time="0")
        if bad:
            ET.SubElement(case, "failure", message=", ".join(bad)[:2000])
    (run / "xunit").mkdir(exist_ok=True)
    ET.ElementTree(suite).write(run / "xunit" / "checks.xml", encoding="unicode", xml_declaration=True)
    # The secrets themselves do not stay in the run directory.
    for s in skip:
        if s.is_dir():
            for f in s.rglob("*"):
                if f.is_file():
                    f.unlink()
    return 1 if leaked or found else 0


if __name__ == "__main__":
    sys.exit(main())
