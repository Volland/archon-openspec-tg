#!/usr/bin/env bash
# The spec health report for what a merge landed. Prints markdown and keeps a copy in
# the run's artifacts, with the tg schema as SHACL beside it. Never fails the run: a tg
# error is shown, not fatal.
#
#   $1  artifacts dir     $2  JSON from merged-changes.sh
#   INPUTS_VERIFY_SCOPE=all reports every capability in openspec/specs.
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

artifacts="${1:-.}"
merged="${2:-}"; [ -n "$merged" ] || merged='{"changes":[],"capabilities":[],"since":"HEAD~1"}'
since=$(json_get "$merged" since)
out="$artifacts/spec-report.md"
mkdir -p "$artifacts"
caps=()
while IFS= read -r c; do [ -n "$c" ] && caps+=("$c"); done < <(scope_caps "$merged")

# One row per capability: requirements, and how many are implemented / verified /
# documented. Removed requirements are not counted.
cap_table() {
  tg trace "$@" --json 2>/dev/null | node -e '
    let s=""; process.stdin.on("data",d=>s+=d).on("end",()=>{
      let rows=[]; try { rows=JSON.parse(s) } catch { console.log("(tg trace --json gave no JSON)"); return }
      const by = {};
      for (const r of rows) {
        if (r.requirement.status === "removed") continue;
        const c = by[r.requirement.capability] ??= {n:0, i:0, v:0, d:0};
        c.n++; c.i += !!r.implemented; c.v += !!r.verified; c.d += !!r.documented;
      }
      console.log("| Capability | Requirements | Implemented | Verified | Documented |");
      console.log("|---|---|---|---|---|");
      for (const [k, c] of Object.entries(by).sort())
        console.log(`| ${k} | ${c.n} | ${c.i} | ${c.v} | ${c.d} |`);
    })'
}

{
  echo "# Spec report (since $since)"
  echo
  echo "Changes merged: $(json_get "$merged" changes | tr '\n' ' ')"
  echo
  echo "## Capabilities"
  if [ "${#caps[@]}" -gt 0 ]; then cap_table "${caps[@]}"; else echo "(none in scope)"; fi
  echo
  echo "## tg review"
  tg review --since "$since" --format markdown 2>&1 || echo "(tg review exited non-zero)"
  echo
  echo "## Schema"
  if tg schema export "$artifacts/spec-schema.ttl" --format shacl >/dev/null 2>&1; then
    echo "The tg schema as SHACL: spec-schema.ttl in the run's artifacts."
  else
    echo "(tg schema export failed)"
  fi
} > "$out"

cat "$out"
