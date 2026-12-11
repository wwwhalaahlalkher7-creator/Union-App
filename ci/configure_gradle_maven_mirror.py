#!/usr/bin/env python3
"""Prefer Google's Maven Central mirror in generated Android Gradle projects.

Maven Central can rate-limit shared GitHub Actions runners (HTTP 429). This
keeps the official Central repository as a fallback while trying the GCS
mirror first for dependencies normally resolved from Maven Central.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

MIRROR_URL = "https://maven-central.storage-download.googleapis.com/maven2/"


def _matching_brace(text: str, opening: int) -> int:
    """Return the matching closing brace, ignoring braces in comments/strings."""
    depth = 0
    quote: str | None = None
    escaped = False
    line_comment = False
    block_comment = False
    index = opening

    while index < len(text):
        char = text[index]
        next_char = text[index + 1] if index + 1 < len(text) else ""

        if line_comment:
            if char == "\n":
                line_comment = False
        elif block_comment:
            if char == "*" and next_char == "/":
                block_comment = False
                index += 1
        elif quote:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == quote:
                quote = None
        elif char in ("'", '"'):
            quote = char
        elif char == "/" and next_char == "/":
            line_comment = True
            index += 1
        elif char == "/" and next_char == "*":
            block_comment = True
            index += 1
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return index
        index += 1

    raise ValueError("Unbalanced Gradle block: matching '}' was not found.")


def _block_range(text: str, pattern: str, start_at: int = 0) -> tuple[int, int] | None:
    match = re.search(pattern, text[start_at:])
    if not match:
        return None
    absolute_start = start_at + match.start()
    opening = text.find("{", absolute_start, start_at + match.end())
    if opening < 0:
        raise ValueError(f"Block opener matched without '{{': {pattern}")
    return opening, _matching_brace(text, opening)


def _add_mirror_to_repository_block(
    text: str,
    outer_pattern: str,
    is_kotlin_dsl: bool,
    description: str,
) -> tuple[str, bool]:
    outer = _block_range(text, outer_pattern)
    if outer is None:
        raise ValueError(f"Could not find {description} in generated Gradle files.")

    outer_open, outer_close = outer
    repository = _block_range(text, r"\brepositories\s*\{", outer_open)
    if repository is None or repository[1] > outer_close:
        raise ValueError(f"Could not find repositories block inside {description}.")

    repository_open, repository_close = repository
    body = text[repository_open + 1 : repository_close]
    if MIRROR_URL in body:
        return text, False

    lines = body.splitlines(keepends=True)
    insertion_offset: int | None = None
    indentation = ""
    local_offset = 0

    # Add the mirror immediately after Google's repository, before Central or
    # the Gradle Plugin Portal can redirect Maven Central requests.
    for line in lines:
        if re.match(r"^\s*google\(\)\s*(?://.*)?(?:\r?\n)?$", line):
            indentation = re.match(r"^\s*", line).group(0)  # type: ignore[union-attr]
            insertion_offset = local_offset + len(line)
            break
        local_offset += len(line)

    if insertion_offset is None:
        local_offset = 0
        for line in lines:
            if re.match(r"^\s*mavenCentral\(\)\s*(?://.*)?(?:\r?\n)?$", line):
                indentation = re.match(r"^\s*", line).group(0)  # type: ignore[union-attr]
                insertion_offset = local_offset
                break
            local_offset += len(line)

    if insertion_offset is None:
        raise ValueError(f"No google() or mavenCentral() repository found inside {description}.")

    statement = (
        f'maven {{ url = uri("{MIRROR_URL}") }}'
        if is_kotlin_dsl
        else f"maven {{ url '{MIRROR_URL}' }}"
    )
    insertion = f"{indentation}{statement}\n"
    body = body[:insertion_offset] + insertion + body[insertion_offset:]
    updated = text[: repository_open + 1] + body + text[repository_close:]
    return updated, True


def configure_android_project(android_dir: Path) -> list[str]:
    if not android_dir.is_dir():
        raise SystemExit(f"Android Gradle directory does not exist: {android_dir}")

    results: list[str] = []
    settings = next(
        (path for path in (android_dir / "settings.gradle.kts", android_dir / "settings.gradle") if path.exists()),
        None,
    )
    if settings is None:
        raise SystemExit(f"No settings.gradle(.kts) found in {android_dir}")

    is_kotlin = settings.suffix == ".kts"
    text = settings.read_text()
    text, changed = _add_mirror_to_repository_block(
        text,
        r"\bpluginManagement\s*\{",
        is_kotlin,
        "pluginManagement",
    )
    if changed:
        results.append(f"Updated {settings}")

    # Some Android templates centralize app repositories in settings.gradle.
    if re.search(r"\bdependencyResolutionManagement\s*\{", text):
        text, changed = _add_mirror_to_repository_block(
            text,
            r"\bdependencyResolutionManagement\s*\{",
            is_kotlin,
            "dependencyResolutionManagement",
        )
        if changed:
            results.append(f"Updated dependencyResolutionManagement in {settings}")
    settings.write_text(text)

    build = next(
        (path for path in (android_dir / "build.gradle.kts", android_dir / "build.gradle") if path.exists()),
        None,
    )
    if build is None:
        raise SystemExit(f"No build.gradle(.kts) found in {android_dir}")

    is_kotlin = build.suffix == ".kts"
    text = build.read_text()
    text, changed = _add_mirror_to_repository_block(
        text,
        r"\ballprojects\s*\{",
        is_kotlin,
        "allprojects",
    )
    if changed:
        results.append(f"Updated {build}")
    build.write_text(text)

    # Verify the mirror is now present in the settings and project repositories.
    if MIRROR_URL not in settings.read_text() or MIRROR_URL not in build.read_text():
        raise SystemExit("Maven Central mirror was not added to all required Gradle repository blocks.")
    return results or [f"Maven Central mirror already configured in {android_dir}"]


def main() -> None:
    android_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("android")
    for result in configure_android_project(android_dir):
        print(result)
    print("Google-hosted Maven Central mirror is configured before Maven Central fallback.")


if __name__ == "__main__":
    main()
