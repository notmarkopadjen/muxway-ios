#!/usr/bin/env python3
"""Turns the text `swift test` prints for XCTest into JUnit XML.

    scripts/xctest-log-junit.py <suite name> <log> <out.xml>

This toolchain's `--xunit-output` writes only the Swift Testing results, so the XCTest ones
are read from the log: lines like
    Test Case '-[MuxwayProtocolTests.KeysTests testAKeyNamesItsHub]' passed (0.001 seconds).
"""
import re
import sys
import xml.etree.ElementTree as ET

# macOS writes '-[Module.Class name]', Linux 'Class.name'.
CASE = re.compile(r"^Test Case '(?:-\[(\S+) (\S+)\]|([^.'\s]+)\.(\S+))' (passed|failed|skipped) \(([0-9.]+) seconds\)")
FAIL = re.compile(r"^(.*?): error: (?:-\[(\S+) (\S+)\]|([^.\s]+)\.(\S+)) : (.*)$")


def main():
    suite, source, target = sys.argv[1:4]
    cases, why = [], {}
    with open(source, errors="replace") as f:
        for line in f:
            m = CASE.match(line)
            if m:
                cases.append((m.group(1) or m.group(3), m.group(2) or m.group(4), m.group(5), m.group(6)))
                continue
            m = FAIL.match(line)
            if m:
                why.setdefault((m.group(2) or m.group(4), m.group(3) or m.group(5)), []).append(m.group(6).strip())
    root = ET.Element("testsuite", name=suite, tests=str(len(cases)))
    failures = skipped = 0
    for cls, name, result, seconds in cases:
        case = ET.SubElement(root, "testcase", classname=f"{suite}.{cls}", name=name, time=seconds)
        if result == "skipped":
            skipped += 1
            ET.SubElement(case, "skipped")
        elif result == "failed":
            failures += 1
            ET.SubElement(case, "failure", message="; ".join(why.get((cls, name), []))[:2000] or "failed")
    root.set("failures", str(failures))
    root.set("skipped", str(skipped))
    ET.ElementTree(root).write(target, encoding="unicode", xml_declaration=True)
    return 0 if cases else 1


if __name__ == "__main__":
    sys.exit(main())
