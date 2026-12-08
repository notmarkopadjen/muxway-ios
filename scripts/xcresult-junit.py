#!/usr/bin/env python3
"""Turns `xcrun xcresulttool get test-results tests` JSON into JUnit XML.

    scripts/xcresult-junit.py <suite name> <tests.json> <out.xml>

The class name gets the suite name in front (`duo.FlowTests`), so one run's results tell the
simulators apart.
"""
import json
import sys
import xml.etree.ElementTree as ET


def walk(node, classname, out):
    kind = node.get("nodeType", "")
    name = node.get("name", "")
    if kind == "Test Suite":
        classname = name
    if kind == "Test Case":
        out.append((classname, name, node.get("result", ""), node.get("durationInSeconds", 0) or 0, node))
        return
    for child in node.get("children", []):
        walk(child, classname, out)


def messages(node):
    found = []
    for child in node.get("children", []):
        if child.get("nodeType") == "Failure Message":
            found.append(child.get("name", ""))
        found += messages(child)
    return found


def main():
    suite, source, target = sys.argv[1:4]
    with open(source) as f:
        data = json.load(f)
    cases = []
    for node in data.get("testNodes", []):
        walk(node, "", cases)
    root = ET.Element("testsuite", name=suite, tests=str(len(cases)))
    failures = skipped = 0
    for classname, name, result, seconds, node in cases:
        case = ET.SubElement(root, "testcase", classname=f"{suite}.{classname}", name=name.rstrip("()"), time=str(seconds))
        if result == "Skipped":
            skipped += 1
            ET.SubElement(case, "skipped")
        elif result not in ("Passed", "Expected Failure"):
            failures += 1
            ET.SubElement(case, "failure", message="; ".join(messages(node))[:2000] or result)
    root.set("failures", str(failures))
    root.set("skipped", str(skipped))
    ET.ElementTree(root).write(target, encoding="unicode", xml_declaration=True)


if __name__ == "__main__":
    main()
