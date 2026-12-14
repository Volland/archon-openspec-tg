#!/usr/bin/env bash
# Checks a drafted change and records what the person is about to be shown. Always exits
# 0 and prints {"pass": bool, "details": "...", "hash": "<draft hash>"}.
#
#   proposal    proposal.md has a title ("# ..."), "## Why" and "## What Changes"
#   specs       at least one delta spec; a capability new to openspec/specs has a
#               "## Purpose" of 50+ characters (archive copies it into the living spec,
#               and strict spec validation refuses a shorter one)
#   tasks       tasks.md has at least one task; "[operator]" only as the marker that
#               starts a task ("- [ ] 1.3 [operator] ..."), where the gate can read it
#   openspec    openspec validate <id> --strict
#
#   $1  artifacts dir    INPUTS_CHANGE
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

change="${INPUTS_CHANGE:?}"
dir="openspec/changes/$change"
gate_init "${1:-.}" propose

if [ ! -d "$dir" ]; then
  fail "no draft: $dir does not exist"
else
  p="$dir/proposal.md"
  if [ ! -f "$p" ]; then
    fail "proposal: $p is missing"
  else
    missing=""
    grep -qE '^# [^[:space:]]' "$p" || missing="$missing title"
    grep -qE '^## Why' "$p" || missing="$missing 'Why'"
    grep -qE '^## What Changes' "$p" || missing="$missing 'What Changes'"
    if [ -n "$missing" ]; then fail "proposal: missing$missing"; else note "PASS proposal"; fi
  fi

  caps=()
  while IFS= read -r c; do [ -n "$c" ] && caps+=("$c"); done < <(change_caps "$dir")
  if [ "${#caps[@]}" -eq 0 ]; then
    fail "specs: no delta spec under $dir/specs/"
  else
    short=""
    for c in "${caps[@]}"; do
      [ -d "openspec/specs/$c" ] && continue
      len=$(awk '/^## /{p = ($0 ~ /^## Purpose/); next} p' "$dir/specs/$c/spec.md" 2>/dev/null | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//' | wc -c | tr -d ' ')
      [ "${len:-0}" -ge 51 ] || short="$short $c"
    done
    if [ -n "$short" ]; then
      fail "specs: new capability without a '## Purpose' of 50+ characters:$short"
    else
      note "PASS specs (${caps[*]})"
    fi
  fi

  t="$dir/tasks.md"
  if [ ! -f "$t" ] || ! grep -qE '^[[:space:]]*- \[[ xX]\]' "$t"; then
    fail "tasks: $t has no tasks"
  else
    bad=$(grep -n '\[operator\]' "$t" \
          | grep -vE '^[0-9]+:[[:space:]]*- \[[ xX]\] ([0-9][0-9.]*[[:space:]]+)?\[operator\]' || true)
    if [ -n "$bad" ]; then
      fail "tasks: [operator] must start the task, after its number: - [ ] 1.3 [operator] <task>"
      note "$bad"
    else
      note "PASS tasks"
    fi
  fi

  run "openspec validate $change --strict" openspec validate "$change" --strict --no-interactive
fi

gate_json "{\"hash\":\"$(draft_hash "$dir")\"}"
