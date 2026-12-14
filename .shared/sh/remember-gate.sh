#!/usr/bin/env bash
# The gate of one remember round. Always exits 0 and prints {"pass":…,"details":…}.
#
#   $1  artifacts dir     $2  JSON from remember-locate.sh ({change, capabilities, base, …})
#
#   tg check / tg validate / tg ontology check   links, schema, typed edges
#   tg sync                  every inverse and symmetric edge written on both ends
#   documented               every requirement of the change's capabilities has a lat.md section
#   no decided_by            the round added no decided_by edge (only people decide)
#   change named             lat.md mentions the change id
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

gate_init "${1:-.}" remember
loc="${2:?locate JSON}"
change=$(json_get "$loc" change)
base=$(json_get "$loc" base)
caps=()
while IFS= read -r c; do [ -n "$c" ] && caps+=("$c"); done < <(json_get "$loc" capabilities)

run "tg check" tg check
run "tg validate" tg validate
run "tg ontology check" tg ontology check

# tg sync without --write is a dry run; it names every edge still written on one end.
sync_out=$(tg sync 2>&1)
printf '== tg sync\n%s\n' "$sync_out" >> "$GATE_LOG"
if printf '%s' "$sync_out" | grep -q 'Every inverse and symmetric edge is written on both ends'; then
  note "PASS tg sync"
else
  fail "tg sync: edges written on one end only (run tg sync --write)"
  note "$(printf '%s\n' "$sync_out" | tail -n 20)"
fi

if [ "${#caps[@]}" -gt 0 ]; then
  undoc=()
  while IFS= read -r u; do [ -n "$u" ] && undoc+=("$u"); done < <(undocumented "${caps[@]}")
  if [ "${#undoc[@]}" -gt 0 ]; then fail "undocumented in lat.md: ${undoc[*]}"; else note "PASS documented"; fi
else
  note "SKIP documented (the change has no capabilities)"
fi

# Committed and uncommitted work since the round's base.
added=$(git diff "$base" -- . 2>/dev/null | grep -E '^\+[^+].*decided_by::' || true)
if [ -n "$added" ]; then fail "decided_by added (only people decide; leave status proposed)"; note "$added"
else note "PASS no decided_by"; fi

if grep -rqF -- "$change" lat.md 2>/dev/null; then note "PASS lat.md names $change"
else fail "lat.md does not mention the change id $change (put it in the Change section)"; fi

gate_json
