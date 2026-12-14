#!/usr/bin/env bash
# Proves the feedback loop is red: it fails on the unfixed code, and its output names the
# symptom. Exits non-zero, saying why, when it does not. The record is red.log.
#
#   $1 artifacts dir   $2 start commit   $3 loop command   $4 symptom (a fixed string)
# Each run of the command has the check_timeout_minutes limit.
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

art="${1:-.}" start="${2:?start}" cmd="${3:-}" symptom="${4:-}"
gate_init "$art" red
[ -n "$cmd" ] || { echo "FAIL no feedback-loop command" >&2; exit 1; }
[ -n "$symptom" ] || { echo "FAIL no symptom to look for" >&2; exit 1; }

# The loop must run against the code as it was: new files (the loop's own test) are fine,
# changes to files that existed at the start are not.
touched=$(git diff --name-only --diff-filter=MD "$start" -- . ':!openspec' ':!lat.md' || true)
if [ -n "$touched" ]; then
  echo "FAIL the code changed since the run started, so this would not prove the bug:" >&2
  printf '%s\n' "$touched" >&2
  exit 1
fi

_attempt "feedback loop" bash -c "$cmd"
case "$RUN_CODE" in
  0)   echo "FAIL the feedback loop passes on the unfixed code: it does not reproduce the bug" >&2
       printf '%s\n' "$RUN_OUT" | tail -n 20 >&2; exit 1 ;;
  124) echo "FAIL the feedback loop timed out after $(_dur "$RUN_SECS"): make it reproduce the bug faster" >&2; exit 1 ;;
  125) echo "FAIL $RUN_OUT" >&2; exit 1 ;;
esac
if ! printf '%s' "$RUN_OUT" | grep -qF -- "$symptom"; then
  echo "FAIL the feedback loop fails, but its output does not show the symptom: $symptom" >&2
  printf '%s\n' "$RUN_OUT" | tail -n 20 >&2
  exit 1
fi
echo "red: the loop fails on the unfixed code (exit $RUN_CODE) and shows: $symptom"
