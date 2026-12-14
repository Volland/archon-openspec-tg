#!/usr/bin/env bash
# Post-merge verification of the specs on the merged commit. Always exits 0 and
# prints {"pass":…,"details":…,"undocumented":[…],"changes":[…]}.
#
#   $1  artifacts dir     $2  JSON from merged-changes.sh
# Settings: INPUTS_VERIFY_SCOPE (change|all), INPUTS_DOCS_REQUIRED (true|false),
#           INPUTS_TEST_CMD ("none" skips the tests)
#
# Spec health, whole project:
#   openspec validate --specs --strict      every current spec is well formed
#   openspec validate --archived            every archived change finished its tasks
#                                           ([operator] tasks still open only warn)
#   tg check / tg validate / tg ontology check   links, schema, typed edges
# For what the merge landed (or every capability with verify_scope: all):
#   no merged change is still open (it was archived before the merge)
#   tg trace <caps> --gaps --strict         every requirement implemented and verified
#   documented                              every requirement explained in lat.md
#   tg drift --since <before the merge>     nothing the merge touched lost its intent
#   tests
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

gate_init "${1:-.}" verify
undoc=()
merged="${2:-}"; [ -n "$merged" ] || merged='{"changes":[],"capabilities":[],"since":"HEAD~1"}'
changes=$(json_get "$merged" changes); since=$(json_get "$merged" since)
scope="${INPUTS_VERIFY_SCOPE:-change}"
caps=()
while IFS= read -r c; do [ -n "$c" ] && caps+=("$c"); done < <(scope_caps "$merged")
note "scope: $scope · changes: $(printf "%s" "${changes:-none}" | tr "\n" " ") · capabilities: ${caps[*]:-none} · since: $since"

run "openspec validate --specs --strict" openspec validate --specs --strict --no-interactive
archived_check

for id in $changes; do
  if [ -d "openspec/changes/$id" ]; then
    fail "change $id merged but still open: run openspec archive $id"
  fi
done

run "tg check" tg check
run "tg validate" tg validate
run "tg ontology check" tg ontology check

if [ "${#caps[@]}" -gt 0 ]; then
  run "tg trace ${caps[*]} --gaps --strict" tg trace "${caps[@]}" --gaps --strict
  undoc=()
  while IFS= read -r u; do [ -n "$u" ] && undoc+=("$u"); done < <(undocumented "${caps[@]}")
  if [ "${#undoc[@]}" -gt 0 ]; then
    msg="undocumented in lat.md: ${undoc[*]} (run the remember workflow)"
    if [ "${INPUTS_DOCS_REQUIRED:-false}" = true ]; then fail "$msg"; else warn "$msg"; fi
  else
    note "PASS documented"
  fi
else
  note "SKIP tg trace (no capabilities in scope)"
fi

run "tg drift --since $since" tg drift --since "$since"

run_tests

gate_json "{\"undocumented\":$(printf '%s\n' ${undoc[@]+"${undoc[@]}"} | json_lines),\"changes\":$(printf '%s\n' "$changes" | json_lines)}"
