#!/usr/bin/env python3
"""Replaces "Firefox" with "FireGecko" in the localized strings of a built app.

Usage: rebrand_strings.py <path/to/App.app>
Only values change, never keys. "Mozilla Firefox" becomes "FireGecko";
"Firefox Suggest", "Firefox account" and the like follow the same rule.
"""
import os
import plistlib
import re
import subprocess
import sys

PATTERN = re.compile(r"(Mozilla\s+)?Firefox(?!\.com|\.app|-)")


def rebrand(value):
    if isinstance(value, str):
        return PATTERN.sub("FireGecko", value)
    if isinstance(value, dict):
        return {key: rebrand(item) for key, item in value.items()}
    if isinstance(value, list):
        return [rebrand(item) for item in value]
    return value


def process(path):
    xml = subprocess.run(["plutil", "-convert", "xml1", "-o", "-", path], capture_output=True)
    if xml.returncode != 0:
        return False
    data = plistlib.loads(xml.stdout)
    updated = rebrand(data)
    if updated == data:
        return False
    with open(path, "wb") as handle:
        plistlib.dump(updated, handle, fmt=plistlib.FMT_BINARY)
    return True


def main():
    app = sys.argv[1]
    changed = 0
    for directory, _, files in os.walk(app):
        for name in files:
            if name.endswith((".strings", ".stringsdict")) and process(os.path.join(directory, name)):
                changed += 1
    print(f"Rebranded {changed} strings files")


if __name__ == "__main__":
    main()
