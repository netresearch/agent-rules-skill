#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# Python tool detection shared by the detect/extract scripts

# Succeeds when ty (Astral's Python type checker) is configured in <dir>:
# a ty.toml file, a [tool.ty] table in pyproject.toml, or ty declared as a
# dependency (project dependencies and extras, dependency groups, uv
# dev-dependencies, Poetry dependency tables).
# pyproject.toml is read with Python's tomllib, because a line pattern cannot
# tell a dependency from an unrelated key or value that happens to read "ty".
# Without python3 >= 3.11 only the [tool.ty] table header is recognised.
# Usage: python_ty_configured [dir]
python_ty_configured() {
    local dir="${1:-.}"
    local pyproject="$dir/pyproject.toml"

    [ -f "$dir/ty.toml" ] && return 0
    [ -f "$pyproject" ] || return 1

    if command -v python3 >/dev/null 2>&1 && python3 -c 'import tomllib' 2>/dev/null; then
        python3 - "$pyproject" <<'PY'
import re
import sys
import tomllib

try:
    with open(sys.argv[1], "rb") as handle:
        data = tomllib.load(handle)
except (OSError, tomllib.TOMLDecodeError):
    sys.exit(1)

tool = data.get("tool", {})
if "ty" in tool:
    sys.exit(0)

# A PEP 508 requirement whose distribution name is ty
requirement = re.compile(r"^\s*ty\s*(?:[\[<>=!~;(@]|$)", re.IGNORECASE)
project = data.get("project", {})
requirements = list(project.get("dependencies", []))
for extra in project.get("optional-dependencies", {}).values():
    requirements += extra
for group in data.get("dependency-groups", {}).values():
    requirements += group
requirements += tool.get("uv", {}).get("dev-dependencies", [])
if any(isinstance(entry, str) and requirement.match(entry) for entry in requirements):
    sys.exit(0)

poetry = tool.get("poetry", {})
tables = [poetry.get("dependencies", {}), poetry.get("dev-dependencies", {})]
tables += [group.get("dependencies", {}) for group in poetry.get("group", {}).values()]
sys.exit(0 if any("ty" in table for table in tables) else 1)
PY
        return
    fi

    # [tool.ty], [tool.ty.rules], [[tool.ty.overrides]]; not [tool.typos]
    grep -Eq '^[[:space:]]*\[\[?tool\.ty[].]' "$pyproject"
}
