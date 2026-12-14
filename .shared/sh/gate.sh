#!/usr/bin/env bash
# The round gate. Always exits 0 and prints one JSON object: {"pass": bool, "details": "..."}.
#
# Checks, in order (later checks run even when earlier ones fail, so one round
# gets the whole list):
#   tasks       every task in openspec/changes/<id>/tasks.md is ticked, except tasks
#               only a person can check, written "- [ ] 1.3 [operator] <task>": those are
#               listed (OPERATOR) and left for the pull request
#   openspec    openspec validate <id> --strict
#   tg check    every @tg link resolves (openspec:<cap>#<Requirement> resolves
#               against the open change's delta specs before archive)
#   tg trace    every requirement of the change's capabilities is implemented
#               and every one verified (--gaps --strict)
#   tg drift    no code newer than its intent since the base
#   tests       the project's test command (test_cmd: none skips them)
set -uo pipefail

. "$PACK_DIR/.shared/sh/lib.sh"

change="${INPUTS_CHANGE:?}"
base="${INPUTS_BASE:-main}"
dir="openspec/changes/$change"
gate_init "${1:-.}" gate

if [ ! -d "$dir" ]; then
  fail "change folder $dir is missing (archived already, or wrong id)"
else
  open=$(grep -E '^[[:space:]]*- \[ \]' "$dir/tasks.md" | grep -cvE "$OPERATOR_RE" || true)
  if [ "$open" = "0" ]; then
    note "PASS tasks"
  else
    fail "tasks: $open open in $dir/tasks.md"
    note "$(grep -nE '^[[:space:]]*- \[ \]' "$dir/tasks.md" | cut -d: -f2- | grep -vE "$OPERATOR_RE")"
  fi
  while IFS= read -r t; do
    [ -n "$t" ] && note "OPERATOR $t (left for a person; listed in the pull request)"
  done < <(operator_tasks "$dir/tasks.md")

  run "openspec validate --strict" openspec validate "$change" --strict --no-interactive

  caps=()
  while IFS= read -r c; do [ -n "$c" ] && caps+=("$c"); done < <(change_caps "$dir")

  run "tg check" tg check
  if [ "${#caps[@]}" -gt 0 ]; then
    run "tg trace ${caps[*]} --gaps --strict" tg trace "${caps[@]}" --gaps --strict
  else
    note "SKIP tg trace (the change has no delta specs)"
  fi
  run "tg drift --since $base" tg drift --since "$base"
fi

run_tests

gate_json
