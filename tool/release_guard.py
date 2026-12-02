#!/usr/bin/env python3
"""Every release must carry one version everywhere and its own release notes.

Checks pubspec.yaml (MAJOR.FEATURE.FIX+BUILD), kAppVersionLabel in
lib/src/config.dart (MAJOR.FEATURE.FIX.WEBSITE) and the release workflow.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


def main():
    errors = []
    label = re.search(r"kAppVersionLabel = '(\d+)\.(\d+)\.(\d+)\.(\d+)'", read("lib/src/config.dart"))
    website = re.search(r"kWebsiteVersion = (\d+);", read("lib/src/config.dart"))
    pub = re.search(r"^version: (\d+)\.(\d+)\.(\d+)\+(\d+)\s*$", read("pubspec.yaml"), re.M)
    if not label or not pub or not website:
        sys.exit("version not found in config.dart / pubspec.yaml")
    full = ".".join(label.groups())
    if label.groups()[:3] != pub.groups()[:3]:
        errors.append(f"pubspec version {'.'.join(pub.groups()[:3])} does not match {full}")
    if label.group(4) != website.group(1):
        errors.append(f"kWebsiteVersion {website.group(1)} does not match the label's website number {label.group(4)}")
    wf = read(".github/workflows/release.yml")
    tag = f"valowish-app-v{full}"
    for needle in (f"APP_VERSION: {full}", f"TAG: {tag}", f"app_version: {full}"):
        if needle not in wf:
            errors.append(f"release.yml is missing '{needle}'")
    if not (ROOT / f"docs/releases/{tag}.md").exists():
        errors.append(f"docs/releases/{tag}.md is missing")
    if errors:
        for e in errors:
            print("::error::" + e)
        sys.exit(1)
    print(f"Release contract OK: {full} (build {pub.group(4)})")


if __name__ == "__main__":
    main()
