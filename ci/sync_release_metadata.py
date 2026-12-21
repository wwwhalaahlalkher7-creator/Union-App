#!/usr/bin/env python3
"""Synchronize only APP_VERSION in the local Wrangler config for production release.

This intentionally leaves every other Worker variable, secrets, D1 migrations,
and backend source unchanged.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
VERSION_FILE = ROOT / "apps/student" / "VERSION"
WRANGLER = ROOT / "services/api" / "wrangler.toml"
VERSION_RE = re.compile(r"^\s*(\d+\.\d+\.\d+)\+(\d+)(?:\s+#.*)?\s*$")

values = []
for line in VERSION_FILE.read_text(encoding="utf-8").splitlines():
    stripped = line.strip()
    if not stripped or stripped.startswith("#"):
        continue
    match = VERSION_RE.fullmatch(line)
    if not match:
        raise SystemExit(f"Invalid apps/student/VERSION value: {stripped!r}")
    values.append((match.group(1), match.group(2)))

if len(values) != 1:
    raise SystemExit("apps/student/VERSION must contain exactly one version value")

version, build = values[0]
text = WRANGLER.read_text(encoding="utf-8")
updated, count = re.subn(
    r'^APP_VERSION\s*=\s*".*?"$',
    f'APP_VERSION = "{version}"',
    text,
    count=1,
    flags=re.M,
)
if count != 1:
    raise SystemExit("APP_VERSION entry not found in services/api/wrangler.toml")

WRANGLER.write_text(updated, encoding="utf-8")
print(f"Synchronized APP_VERSION only: {version} (Android build {build}); all other backend settings unchanged.")
