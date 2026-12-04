#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# extract-ci-rules.sh reads GitHub workflows whose steps use the common
# `- uses: owner/action@ref` form, and workflows without a top-level `name:`.
# Both used to end the script with status 1 and no output (issue #187): a
# grep that matched nothing ended the script under pipefail.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXTRACT="$(dirname "$SCRIPT_DIR")/extract-ci-rules.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "❌ FAIL: $1"; exit 1; }
pass() { echo "✅ PASS: $1"; }

# run_case NAME WORKFLOW: extract from a repository holding one workflow, print the JSON.
run_case() {
    local dir="$WORK/$1"
    mkdir -p "$dir/.github/workflows"
    printf '%s' "$2" > "$dir/.github/workflows/ci.yml"
    git -C "$dir" init -q
    local out rc
    out=$(bash "$EXTRACT" "$dir" 2>&1)
    rc=$?
    [ "$rc" = "0" ] || fail "$1: exit status $rc, output: $out"
    printf '%s' "$out"
}

out=$(run_case unpinned $'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n')
[[ "$out" == *'"pinned_actions": false'* ]] || fail "unpinned: a tag-pinned '- uses:' step not reported: $out"
pass "a '- uses:' step pinned to a tag reports pinned_actions false"

out=$(run_case pinned $'name: CI\non: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567 # v4\n')
[[ "$out" == *'"pinned_actions": true'* ]] || fail "pinned: a SHA-pinned '- uses:' step reported unpinned: $out"
[[ "$out" == *'"CI"'* ]] || fail "pinned: workflow name not among required checks: $out"
pass "a SHA-pinned '- uses:' step reports pinned_actions true"

out=$(run_case no-uses $'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo hi\n')
[[ "$out" == *'"pinned_actions": true'* ]] || fail "no-uses: output lacks pinned_actions: $out"
pass "a workflow without uses: and without name: exits 0"
