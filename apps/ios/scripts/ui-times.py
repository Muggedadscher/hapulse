#!/usr/bin/env python3
"""Where the time of a UI test run goes, read from the xcodebuild logs of mac-check.sh (iphone.log, ipad.log).

  python3 apps/ios/scripts/ui-times.py apps/ios/screenshots/mac/<commit>/iphone.log [more.log ...]

XCTest writes a line with its time (`t =  12.34s`) for every step. The time from one line to the next counts for the
first of the two; what a test does itself without a line (its own sleeps, comparing screenshots) therefore counts for
the step before it. Reads only, also while a run is still writing."""
import collections
import re
import sys

START = re.compile(r"Test Case '-\[\S+ (\w+)\]' started")
END = re.compile(r"Test Case '-\[\S+ (\w+)\]' (passed|failed|skipped) \(([\d.]+) seconds\)")
STEP = re.compile(r"^\s*t =\s+([\d.]+)s(\s+)(.*\S)")
LONG = 8.0  # seconds: a single step worth a look


def kind(text):
    """The step without names, numbers and identifiers, so that equal steps add up."""
    text = re.sub(r"\b[a-z]+(\.[\w-]+){2,}", "APP", text)
    text = re.sub(r"[\"'`“][^\"'`”]*[\"'`”]", "…", text)
    text = re.sub(r"[\d.]+", "#", text)
    return " ".join(text.split()[:5])


def read(path):
    tests, kinds, counts, longs = {}, collections.Counter(), collections.Counter(), []
    name = last = None
    with open(path, errors="replace") as log:
        for line in log:
            if m := START.search(line):
                name, last = m[1], None
            elif m := END.search(line):
                if last and name == m[1]:
                    add(kinds, counts, longs, name, last, float(m[3]))
                tests[m[1]] = (float(m[3]), m[2])
                name = last = None
            elif name and (m := STEP.match(line)):
                now = float(m[1])
                if last:
                    add(kinds, counts, longs, name, last, now)
                last = (now, m[3])
    return tests, kinds, counts, longs


def add(kinds, counts, longs, name, last, now):
    spent = now - last[0]
    kinds[kind(last[1])] += spent
    counts[kind(last[1])] += 1
    if spent >= LONG:
        longs.append((spent, name, last[1][:90]))


for path in sys.argv[1:]:
    tests, kinds, counts, longs = read(path)
    total = sum(s for s, _ in tests.values())
    print(f"== {path}: {len(tests)} tests, {total:.0f} s")
    print("-- tests")
    for name, (seconds, result) in sorted(tests.items(), key=lambda t: -t[1][0]):
        print(f"{seconds:7.1f} {name}{'' if result == 'passed' else ' ' + result}")
    print("-- steps (seconds, count, step)")
    for step, seconds in kinds.most_common(22):
        print(f"{seconds:7.0f} {counts[step]:6} {step}")
    print(f"-- single steps from {LONG:.0f} s: {len(longs)}, {sum(l[0] for l in longs):.0f} s")
    for spent, name, text in sorted(longs, reverse=True)[:25]:
        print(f"{spent:7.1f} {name}: {text}")
