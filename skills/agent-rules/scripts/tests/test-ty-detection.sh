#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# Regression test: ty (Astral's Python type checker) is recognised next to mypy.
#
# ty counts as configured when pyproject.toml has a [tool.ty] table, a ty.toml
# file exists, or ty is listed as a dependency. The patterns must be anchored:
# a bare 'ty' matches "type", "pretty", "typer" and "[tool.typos]", which would
# put `ty check` into the AGENTS.md of nearly every Python project.
# When mypy and ty are both configured, ty is the type-check command.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(dirname "$SCRIPT_DIR")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "❌ FAIL: $1"; exit 1; }
pass() { echo "✅ PASS: $1"; }

# shellcheck source=../lib/python-tools.sh
# shellcheck disable=SC1091
source "$SCRIPTS_DIR/lib/python-tools.sh"

# fixture <name> <pyproject.toml content>
fixture() {
    mkdir -p "$WORK/$1"
    printf '%s\n' "$2" > "$WORK/$1/pyproject.toml"
}

has_ty_tool() {
    bash "$SCRIPTS_DIR/detect-project.sh" "$1" 2>/dev/null | jq -e '.quality_tools | index("ty")' >/dev/null
}
typecheck_of() {
    bash "$SCRIPTS_DIR/extract-commands.sh" "$1" 2>/dev/null | jq -r '.typecheck'
}

# --- Positive fixtures: each way of configuring ty
fixture tool-table '[project]
name = "acme"
requires-python = ">=3.12"

[tool.ty]'
fixture tool-subtable '[project]
name = "acme"

[tool.ty.rules]
possibly-unresolved-reference = "warn"'
fixture overrides '[project]
name = "acme"

[[tool.ty.overrides]]
include = ["tests/**"]'
fixture dep-group '[project]
name = "acme"

[dependency-groups]
dev = ["pytest>=8", "ty>=0.0.1"]'
fixture dep-extras '[project]
name = "acme"
optional-dependencies = { dev = ["ty[foo] >= 0.0.1"] }'
fixture dep-paren '[project]
name = "acme"

[dependency-groups]
dev = ["ty (>=0.0.1,<0.1)"]'
fixture dep-direct '[project]
name = "acme"
dependencies = ["ty @ git+https://github.com/astral-sh/ty"]'
fixture poetry '[tool.poetry]
name = "acme"

[tool.poetry.group.dev.dependencies]
ty = "^0.0.1"'
fixture ty-toml '[project]
name = "acme"'
printf '[rules]\npossibly-unresolved-reference = "warn"\n' > "$WORK/ty-toml/ty.toml"

for fx in tool-table tool-subtable overrides dep-group dep-extras dep-paren dep-direct poetry ty-toml; do
    python_ty_configured "$WORK/$fx" || fail "python_ty_configured missed ty in fixture '$fx'"
    has_ty_tool "$WORK/$fx" || fail "detect-project.sh did not list ty in quality_tools for '$fx'"
    got=$(typecheck_of "$WORK/$fx")
    [ "$got" = "ty check" ] || fail "extract-commands.sh typecheck for '$fx': expected 'ty check', got '$got'"
done
pass "every documented way of configuring ty is detected, and the type check is 'ty check'"

# --- Negative fixture: words that contain 'ty' but are not ty
fixture near-miss '[project]
name = "pretty-printer"
description = "A pretty type-safe library; nothing here is ty-related"
dependencies = [
    "typing-extensions>=4",
    "types-requests",
    "typer",
    "pytype",
    "pyty>=1",
]

[tool.typos]
default.extend-words = { teh = "teh" }

[tool.something]
type = "library"
property = true'

python_ty_configured "$WORK/near-miss" && fail "python_ty_configured reported ty for a project without ty"
has_ty_tool "$WORK/near-miss" && fail "detect-project.sh listed ty for a project without ty"
got=$(typecheck_of "$WORK/near-miss")
[ "$got" = "mypy ." ] || fail "near-miss typecheck: expected the default 'mypy .', got '$got'"
bash "$SCRIPTS_DIR/extract-quality-configs.sh" "$WORK/near-miss" 2>/dev/null \
    | jq -e '.detected_tools | index("ty")' >/dev/null \
    && fail "extract-quality-configs.sh listed ty for a project without ty"
pass "'type', 'pretty', 'typer', 'pytype', 'types-*' and [tool.typos] do not count as ty"

# --- Negative fixtures: a key or a value that reads "ty" but declares no dependency
fixture unrelated-key '[project]
name = "acme"

[tool.other]
ty = "label"'
fixture unrelated-value '[project]
name = "acme"
description = "ty"'
for fx in unrelated-key unrelated-value; do
    python_ty_configured "$WORK/$fx" && fail "python_ty_configured reported ty for fixture '$fx'"
    got=$(typecheck_of "$WORK/$fx")
    [ "$got" = "mypy ." ] || fail "$fx typecheck: expected the default 'mypy .', got '$got'"
done
pass "a key 'ty' in another table and the value \"ty\" do not count as ty"

# --- ty.toml without pyproject.toml still selects ty
mkdir -p "$WORK/ty-toml-only"
printf '[rules]\npossibly-unresolved-reference = "warn"\n' > "$WORK/ty-toml-only/ty.toml"
got=$(typecheck_of "$WORK/ty-toml-only")
[ "$got" = "ty check" ] || fail "ty.toml-only typecheck: expected 'ty check', got '$got'"
pass "a ty.toml without pyproject.toml gives 'ty check'"

# --- mypy only: unchanged
fixture mypy-only '[project]
name = "acme"

[tool.mypy]
strict = true'
has_ty_tool "$WORK/mypy-only" && fail "detect-project.sh listed ty for a mypy-only project"
got=$(typecheck_of "$WORK/mypy-only")
[ "$got" = "mypy ." ] || fail "mypy-only typecheck: expected 'mypy .', got '$got'"
pass "a mypy-only project keeps 'mypy .'"

# --- mypy and ty: ty wins
fixture both '[project]
name = "acme"

[tool.mypy]
strict = true

[tool.ty]'
got=$(typecheck_of "$WORK/both")
[ "$got" = "ty check" ] || fail "mypy+ty typecheck: expected 'ty check', got '$got'"
bash "$SCRIPTS_DIR/detect-project.sh" "$WORK/both" 2>/dev/null \
    | jq -e '(.quality_tools | index("mypy")) and (.quality_tools | index("ty"))' >/dev/null \
    || fail "detect-project.sh must list both mypy and ty when both are configured"
bash "$SCRIPTS_DIR/extract-quality-configs.sh" "$WORK/both" 2>/dev/null \
    | jq -e '(.detected_tools | index("mypy")) and (.detected_tools | index("ty"))' >/dev/null \
    || fail "extract-quality-configs.sh must list both mypy and ty when both are configured"
pass "with mypy and ty configured, both are listed and ty is the type-check command"

# --- extract-ci-rules.sh lists ty.toml among the linter configs.
# The workflow fixture uses a job-level `uses:` line on purpose: on origin/main
# the script exits silently under pipefail for a workflow without one.
FX="$WORK/ci"
mkdir -p "$FX/.github/workflows"
printf 'name: CI\non: push\njobs:\n  a:\n    uses: acme/actions-x@v1\n' > "$FX/.github/workflows/ci.yml"
touch "$FX/ty.toml"
(cd "$FX" && bash "$SCRIPTS_DIR/extract-ci-rules.sh" .) 2>/dev/null \
    | jq -e '.linter_configs | index("ty.toml")' >/dev/null \
    || fail "extract-ci-rules.sh did not list ty.toml"
pass "extract-ci-rules.sh lists ty.toml as a linter config"

# --- End to end: a ty-only project gets the python-modern scope, and the
# generated scoped AGENTS.md names ty in the command table and the checklist.
# The pyproject mentions neither ruff nor mypy, so only ty selects the template.
FX="$WORK/e2e"
fixture e2e '[project]
name = "acme"
requires-python = ">=3.12"

[tool.uv]
package = true

[tool.ty]'
mkdir -p "$FX/src"
for i in 1 2 3 4 5 6; do printf 'X = %d\n' "$i" > "$FX/src/m$i.py"; done
git -C "$FX" init -q
bash "$SCRIPTS_DIR/detect-scopes.sh" "$FX" 2>/dev/null \
    | jq -e '.scopes[] | select(.path == "src" and .type == "python-modern")' >/dev/null \
    || fail "detect-scopes.sh did not pick python-modern for a ty-only project"
bash "$SCRIPTS_DIR/generate-agents.sh" "$FX" >/dev/null 2>&1 || fail "generate-agents.sh errored"
[ -f "$FX/src/AGENTS.md" ] || fail "no scoped src/AGENTS.md was generated"
# shellcheck disable=SC2016  # literal backticks of the Markdown, not a substitution
grep -qF '| `ty check` | Type check (ty) |' "$FX/src/AGENTS.md" \
    || fail "command table does not name ty: $(grep -n 'Type check' "$FX/src/AGENTS.md")"
# shellcheck disable=SC2016  # literal backticks of the Markdown, not a substitution
grep -qF -- '- [ ] `ty check` passes (no type errors)' "$FX/src/AGENTS.md" \
    || fail "checklist does not name ty"
grep -qF 'mypy .' "$FX/src/AGENTS.md" && fail "a ty-only project's AGENTS.md still tells agents to run mypy"
pass "generated python-modern AGENTS.md names ty, not mypy, in the table and the checklist"

# Companion: a mypy project still gets the mypy label (guards against a label
# that says ty for everything).
FX="$WORK/e2e-mypy"
fixture e2e-mypy '[project]
name = "acme"
requires-python = ">=3.12"

[tool.mypy]
strict = true'
mkdir -p "$FX/src"
for i in 1 2 3 4 5 6; do printf 'X = %d\n' "$i" > "$FX/src/m$i.py"; done
git -C "$FX" init -q
bash "$SCRIPTS_DIR/generate-agents.sh" "$FX" >/dev/null 2>&1 || fail "generate-agents.sh errored (mypy)"
# shellcheck disable=SC2016  # literal backticks of the Markdown, not a substitution
grep -qF '| `mypy .` | Type check (mypy) |' "$FX/src/AGENTS.md" \
    || fail "mypy project lost its mypy label: $(grep -n 'Type check' "$FX/src/AGENTS.md")"
# shellcheck disable=SC2016  # literal backticks of the Markdown, not a substitution
grep -qF -- '- [ ] `mypy .` passes (no type errors)' "$FX/src/AGENTS.md" \
    || fail "mypy project lost its mypy checklist line"
pass "a mypy project keeps the mypy label and checklist line"

# Scope-local configuration wins: the root configures only ty, src/ configures mypy.
FX="$WORK/e2e-scope"
fixture e2e-scope '[project]
name = "acme"
requires-python = ">=3.12"

[tool.ty]'
mkdir -p "$FX/src"
printf '[project]\nname = "acme-src"\n\n[tool.mypy]\nstrict = true\n' > "$FX/src/pyproject.toml"
for i in 1 2 3 4 5 6; do printf 'X = %d\n' "$i" > "$FX/src/m$i.py"; done
git -C "$FX" init -q
bash "$SCRIPTS_DIR/generate-agents.sh" "$FX" >/dev/null 2>&1 || fail "generate-agents.sh errored (scope)"
[ -f "$FX/src/AGENTS.md" ] || fail "no scoped src/AGENTS.md was generated (scope)"
# shellcheck disable=SC2016  # literal backticks of the Markdown, not a substitution
grep -qF '| `mypy .` | Type check (mypy) |' "$FX/src/AGENTS.md" \
    || fail "scope-local mypy lost to the root's ty: $(grep -n 'Type check' "$FX/src/AGENTS.md")"
pass "a scope with its own mypy configuration keeps 'mypy .' under a ty-only root"

echo ""
echo "All ty detection tests passed."
