#!/usr/bin/env bash
# Shared helpers for the gate scripts. Source it; do not run it.
#   gate_init <artifacts-dir> <log-name>
#   run <label> <command...>     PASS/FAIL line, last 40 lines of a failure kept
#   note <text> / fail <text> / warn <text>
#   run_tests                    the project's tests, or SKIP with test_cmd none
#   gate_json [extra-json-fields]   prints {"pass":…,"details":…,…}
#   json_get <json> <field>      a scalar, or an array one item per line
#   scope_caps <merged-json>     the capabilities in scope, one per line
#                                (INPUTS_VERIFY_SCOPE=all: every capability in openspec/specs)
# Arrays are read with while-read loops, not mapfile: macOS ships bash 3.2.

gate_init() {
  GATE_ART="${1:-.}"
  GATE_LOG="$GATE_ART/${2:-gate}.log"
  mkdir -p "$GATE_ART"
  : > "$GATE_LOG"
  GATE_PASS=true
  GATE_DETAILS=""
}

note() { GATE_DETAILS+="$1"$'\n'; }
fail() { GATE_PASS=false; note "FAIL $1"; }
warn() { note "WARN $1"; }

run() {
  local label="$1"; shift
  local out
  if out=$("$@" 2>&1); then
    note "PASS $label"
  else
    GATE_PASS=false
    note "FAIL $label"
    note "$(printf '%s\n' "$out" | tail -n 40)"
  fi
  printf '== %s\n%s\n' "$label" "$out" >> "$GATE_LOG"
}

# The capabilities a change touches: the folders under its specs/.
change_caps() {
  local dir="$1" d
  [ -d "$dir/specs" ] || return 0
  for d in "$dir"/specs/*/; do [ -d "$d" ] && basename "$d"; done
}

# The folder of a change: open, else the newest archived copy.
change_dir() {
  local id="$1"
  if [ -d "openspec/changes/$id" ]; then echo "openspec/changes/$id"; return; fi
  ls -d openspec/changes/archive/*-"$id" 2>/dev/null | sort | tail -n 1 || true
}

# Requirements of the given capabilities that no lat.md file documents.
undocumented() {
  [ "$#" -gt 0 ] || return 0
  tg trace "$@" --json 2>/dev/null | node -e '
    let s=""; process.stdin.on("data",d=>s+=d).on("end",()=>{
      let rows=[]; try { rows=JSON.parse(s) } catch { process.exit(0) }
      for (const r of rows) if (!r.documented && r.requirement.status !== "removed")
        console.log(r.requirement.id) })'
}

gate_json() {
  local extra="${1:-}"
  PASS="$GATE_PASS" DETAILS="$GATE_DETAILS" EXTRA="$extra" node -e '
    const o = {pass: process.env.PASS === "true", details: process.env.DETAILS};
    if (process.env.EXTRA) Object.assign(o, JSON.parse(process.env.EXTRA));
    process.stdout.write(JSON.stringify(o))'
}

# A JSON array from lines on stdin.
json_lines() { node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>process.stdout.write(JSON.stringify(s.split("\n").filter(Boolean))))'; }

json_get() {
  J="$1" node -e '
    const v = JSON.parse(process.env.J)[process.argv[1]];
    if (Array.isArray(v)) { for (const x of v) console.log(x) } else if (v != null) console.log(v)' "$2"
}

scope_caps() {
  local d
  if [ "${INPUTS_VERIFY_SCOPE:-change}" = all ]; then
    [ -d openspec/specs ] || return 0
    for d in openspec/specs/*/; do [ -d "$d" ] && basename "$d"; done
  else
    json_get "$1" capabilities
  fi
}

# The project's tests (INPUTS_TEST_CMD, default npm test); "none" skips them.
run_tests() {
  local cmd="${INPUTS_TEST_CMD:-npm test}"
  if [ "$cmd" = none ]; then note "SKIP tests (test_cmd: none)"; else run "tests: $cmd" bash -c "$cmd"; fi
}
