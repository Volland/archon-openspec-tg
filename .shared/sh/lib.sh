#!/usr/bin/env bash
# Shared helpers for the gate scripts. Source it; do not run it.
#   gate_init <artifacts-dir> <log-name>
#   run <label> <command...>     PASS/FAIL line, last 40 lines of a failure kept. Each
#                                command runs under a time limit (check_minutes); the
#                                record (<log-name>.log) names the running command.
#   run_retry <label> <command...>  run, and a command that fails (not by timing out)
#                                runs once more: a pass then counts, marked FLAKY and
#                                listed in <artifacts>/flaky.md
#   note <text> / fail <text> / warn <text>
#   run_tests                    the project's tests, or SKIP with test_cmd none
#   gate_json [extra-json-fields]   prints {"pass":…,"details":…,…}
#   json_get <json> <field>      a scalar, or an array one item per line
#   operator_tasks <tasks.md>    open tasks marked "- [ ] [operator] …", one per line
#   scope_caps <merged-json>     the capabilities in scope, one per line
#                                (INPUTS_VERIFY_SCOPE=all: every capability in openspec/specs)
# Arrays are read with while-read loops, not mapfile: macOS ships bash 3.2.

# Time limits. One command: check_timeout_minutes (INPUTS_CHECK_TIMEOUT_MINUTES, default
# 20). A whole gate: GATE_BUDGET_MINUTES (55), below the one-hour timeout its node
# declares, so a gate with many slow checks returns a verdict instead of being killed.
GATE_BUDGET_MINUTES=55

# Seconds for one command, or nothing when the setting is not a valid number of minutes.
check_seconds() {
  node -e 'const m=Number(process.argv[1]);
    if (m>0 && m<=Number(process.argv[2])) console.log(Math.round(m*60))' \
    "${INPUTS_CHECK_TIMEOUT_MINUTES:-20}" "$GATE_BUDGET_MINUTES" 2>/dev/null || true
}

gate_init() {
  GATE_ART="${1:-.}"
  GATE_LOG="$GATE_ART/${2:-gate}.log"
  mkdir -p "$GATE_ART"
  : > "$GATE_LOG"
  GATE_PASS=true
  GATE_DETAILS=""
  GATE_CHECK_SECS=$(check_seconds)
  if [ -z "$GATE_CHECK_SECS" ]; then
    warn "check_timeout_minutes '${INPUTS_CHECK_TIMEOUT_MINUTES:-}' is not a number of minutes above 0 and at most $GATE_BUDGET_MINUTES; using 20"
    GATE_CHECK_SECS=1200
  fi
  GATE_DEADLINE=$(( $(date +%s) + GATE_BUDGET_MINUTES * 60 ))
}

note() { GATE_DETAILS+="$1"$'\n'; }
fail() { GATE_PASS=false; note "FAIL $1"; }
warn() { note "WARN $1"; }

# _attempt <label> <command...>: one timed run. Sets RUN_OUT and RUN_CODE (124: timed out).
_attempt() {
  local label="$1"; shift
  local left=$(( GATE_DEADLINE - $(date +%s) )) secs="$GATE_CHECK_SECS"
  if [ "$left" -le 0 ]; then
    RUN_OUT="not run: the gate's ${GATE_BUDGET_MINUTES}-minute budget is spent"; RUN_CODE=125
    return
  fi
  [ "$left" -lt "$secs" ] && secs="$left"
  RUN_SECS="$secs"
  printf '== %s: running (limit %ss, started %s)\n' "$label" "$secs" "$(date +%H:%M:%S)" >> "$GATE_LOG"
  RUN_CODE=0
  RUN_OUT=$(node "$PACK_DIR/.shared/sh/limit.cjs" "$secs" "$@" 2>&1) || RUN_CODE=$?
  printf '== %s: exit %s\n%s\n' "$label" "$RUN_CODE" "$RUN_OUT" >> "$GATE_LOG"
}

_dur() { if [ "$1" -ge 60 ]; then echo "$(( $1 / 60 )) min"; else echo "$1 s"; fi; }

_failed() {
  local label="$1"
  GATE_PASS=false
  case "$RUN_CODE" in
    124) note "FAIL $label (timed out after $(_dur "$RUN_SECS"); stopped with everything it started, not run again)" ;;
    125) note "FAIL $label ($RUN_OUT)"; return ;;
    *)   note "FAIL $label" ;;
  esac
  note "$(printf '%s\n' "$RUN_OUT" | tail -n 40)"
}

run() {
  local label="$1"; shift
  _attempt "$label" "$@"
  if [ "$RUN_CODE" = 0 ]; then note "PASS $label"; else _failed "$label"; fi
}

run_retry() {
  local label="$1"; shift
  _attempt "$label" "$@"
  if [ "$RUN_CODE" = 0 ]; then note "PASS $label"; return; fi
  case "$RUN_CODE" in 124|125) _failed "$label"; return ;; esac
  local first="$RUN_OUT"
  _attempt "$label (run again)" "$@"
  if [ "$RUN_CODE" = 0 ]; then
    note "PASS $label (FLAKY: failed, then passed when run again)"
    {
      printf -- '- `%s`: failed, then passed when run again (%s). First run, last lines:\n\n' "$label" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      printf '%s\n' "$first" | tail -n 15 | sed 's/^/    /'
      echo
    } >> "$GATE_ART/flaky.md"
  else
    _failed "$label"
  fi
}

# Open tasks a person has to check: "- [ ] 1.3 [operator] <task>" (the number is
# optional). They don't fail a gate.
OPERATOR_RE='^[[:space:]]*- \[ \] ([0-9][0-9.]*[[:space:]]+)?\[operator\]'
operator_tasks() {
  [ -f "$1" ] || return 0
  grep -E "$OPERATOR_RE" "$1" | sed -E 's/^[[:space:]]*- \[ \] ([0-9][0-9.]*[[:space:]]+)?\[operator\][[:space:]]*/\1/' || true
}

# openspec validate --archived, where an archived change whose only problem is open
# [operator] tasks is a WARN: a person checks those after the merge and ticks them.
archived_check() {
  _attempt "openspec validate --archived" openspec validate --archived --json --no-interactive
  local verdict
  verdict=$(OUT="$RUN_OUT" node -e '
    const fs = require("fs"), path = require("path");
    let r; try { r = JSON.parse(process.env.OUT.slice(process.env.OUT.indexOf("{"))) }
    catch { console.log("ERROR openspec validate --archived gave no JSON"); process.exit(0) }
    for (const it of r.items || []) {
      if (it.valid) continue;
      const issues = it.issues || [];
      const onlyTasks = issues.length && issues.every(i => i.path === "tasks.md" && /incomplete task/.test(i.message));
      const file = path.join("openspec/changes/archive", it.id, "tasks.md");
      const open = onlyTasks && fs.existsSync(file)
        ? fs.readFileSync(file, "utf8").split(/\r?\n/).filter(l => /^\s*- \[ \]/.test(l)) : [];
      if (onlyTasks && open.length && open.every(l => /^\s*- \[ \] (\d[\d.]*\s+)?\[operator\]/.test(l)))
        console.log("WARN " + it.id + ": operator checks still open: " +
          open.map(l => l.replace(/^\s*- \[ \] (\d[\d.]*\s+)?\[operator\]\s*/, "$1")).join("; "));
      else
        console.log("ERROR " + it.id + ": " + issues.map(i => i.path + ": " + i.message).join("; "));
    }')
  if printf '%s\n' "$verdict" | grep -q '^ERROR'; then
    _failed "openspec validate --archived"
    note "$(printf '%s\n' "$verdict" | sed -n 's/^ERROR //p')"
  else
    note "PASS openspec validate --archived"
  fi
  while IFS= read -r w; do [ -n "$w" ] && warn "$w"; done < <(printf '%s\n' "$verdict" | sed -n 's/^WARN //p')
}

# A hash of every file under a folder, names included: what a person was shown.
draft_hash() {
  local dir="$1" f
  [ -d "$dir" ] || { echo none; return; }
  (cd "$dir" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do
     printf '%s %s\n' "$f" "$(git hash-object "$f")"
   done) | git hash-object --stdin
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
  if [ "$cmd" = none ]; then note "SKIP tests (test_cmd: none)"; else run_retry "tests: $cmd" bash -c "$cmd"; fi
}
