#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# Python tool detection shared by the detect/extract scripts

# Succeeds when ty (Astral's Python type checker) is configured in <dir>:
# a [tool.ty] table or sub-table in pyproject.toml, a ty.toml file, or ty
# listed as a dependency. Every pattern is anchored, because a bare 'ty'
# matches "type", "pretty", "typer", "[tool.typos]" and most other lines of a
# pyproject.toml.
# Usage: python_ty_configured [dir]
python_ty_configured() {
    local dir="${1:-.}"
    local pyproject="$dir/pyproject.toml"

    [ -f "$dir/ty.toml" ] && return 0
    [ -f "$pyproject" ] || return 1

    # [tool.ty], [tool.ty.rules], [[tool.ty.overrides]]; not [tool.typos]
    grep -Eq '^[[:space:]]*\[\[?tool\.ty[].]' "$pyproject" && return 0
    # PEP 508 entry: "ty", "ty>=0.0.1", "ty[x]", 'ty; ...', "ty (>=0.0.1)", "ty @ url"
    grep -Eq "[\"']ty[[:space:]]*[\"'<>=!~;[(@]" "$pyproject" && return 0
    # Poetry dependency table entry: ty = "^0.0.1"
    grep -Eq '^[[:space:]]*ty[[:space:]]*=' "$pyproject"
}
