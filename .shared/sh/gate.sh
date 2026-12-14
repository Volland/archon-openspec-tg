#!/usr/bin/env bash
# The round gate. Always exits 0 and prints one JSON object: {"pass": bool, "details": "..."}.
#
# Checks, in order (later checks run even when earlier ones fail, so one round
# gets the whole list):
#   tasks       every task in openspec/changes/<id>/tasks.md is ticked
#   openspec    openspec validate <id> --strict
#   tg check    every @tg link resolves (openspec:<cap>#<Requirement> resolves
#               against the open change's delta specs before archive)
#   tg trace    every requirement of the change's capabilities is implemented
#               and every one verified (--gaps --strict)
#   tg drift    no code newer than its intent since the base
#   tests       the project's test command
set -uo pipefail

artifacts="${1:-.}"
change="${INPUTS_CHANGE:?}"
base="${INPUTS_BASE:-main}"
test_cmd="${INPUTS_TEST_CMD:-npm test}"
dir="openspec/changes/$change"
log="$artifacts/gate.log"
mkdir -p "$artifacts"
: > "$log"

pass=true
details=""
note() { details+="$1"$'\n'; }

# run <label> <command...>: keeps the last 40 lines of a failure in details
run() {
  local label="$1"; shift
  local out
  if out=$("$@" 2>&1); then
    note "PASS $label"
  else
    pass=false
    note "FAIL $label"
    note "$(printf '%s\n' "$out" | tail -n 40)"
  fi
  printf '== %s\n%s\n' "$label" "$out" >> "$log"
}

if [ ! -d "$dir" ]; then
  pass=false
  note "FAIL change folder $dir is missing (archived already, or wrong id)"
else
  open=$(grep -cE '^[[:space:]]*- \[ \]' "$dir/tasks.md" || true)
  if [ "$open" = "0" ]; then
    note "PASS tasks"
  else
    pass=false
    note "FAIL tasks: $open open in $dir/tasks.md"
    note "$(grep -nE '^[[:space:]]*- \[ \]' "$dir/tasks.md")"
  fi

  run "openspec validate --strict" openspec validate "$change" --strict --no-interactive

  # The capabilities this change touches are the folders under its specs/.
  caps=()
  if [ -d "$dir/specs" ]; then
    for d in "$dir"/specs/*/; do [ -d "$d" ] && caps+=("$(basename "$d")"); done
  fi

  run "tg check" tg check
  if [ "${#caps[@]}" -gt 0 ]; then
    run "tg trace ${caps[*]} --gaps --strict" tg trace "${caps[@]}" --gaps --strict
  else
    note "SKIP tg trace (the change has no delta specs)"
  fi
  run "tg drift --since $base" tg drift --since "$base"
fi

run "tests: $test_cmd" bash -c "$test_cmd"

PASS="$pass" DETAILS="$details" node -e \
  'process.stdout.write(JSON.stringify({pass: process.env.PASS === "true", details: process.env.DETAILS}))'
