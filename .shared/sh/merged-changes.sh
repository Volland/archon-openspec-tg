#!/usr/bin/env bash
# Which OpenSpec changes a merge landed, and the capabilities they touch.
# Prints {"changes":[…],"capabilities":[…],"since":"<ref>"}.
#   INPUTS_CHANGE  one change id, comma-separated ids, or empty to detect
#   INPUTS_SINCE   the commit before the merge (default HEAD~1)
set -euo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

since="${INPUTS_SINCE:-}"; [ -n "$since" ] || since="HEAD~1"
git rev-parse -q --verify "$since^{commit}" >/dev/null || { echo "no such commit: $since" >&2; exit 1; }

if [ -n "${INPUTS_CHANGE:-}" ]; then
  changes=$(printf '%s\n' "${INPUTS_CHANGE//,/$'\n'}" | sed 's/^ *//;s/ *$//' | grep -v '^$' || true)
else
  # A change lands as a new folder openspec/changes/archive/YYYY-MM-DD-<id>/
  changes=$(git diff --name-only --diff-filter=A "$since" HEAD -- openspec/changes/archive/ \
    | sed -nE 's#^openspec/changes/archive/[0-9]{4}-[0-9]{2}-[0-9]{2}-([^/]+)/.*#\1#p' | sort -u)
fi

caps=""
for id in $changes; do
  dir=$(change_dir "$id")
  [ -n "$dir" ] && caps+="$(change_caps "$dir")"$'\n'
done
caps=$(printf '%s' "$caps" | grep -v '^$' | sort -u || true)

C=$(printf '%s\n' "$changes" | json_lines) P=$(printf '%s\n' "$caps" | json_lines) S="$since" node -e \
  'process.stdout.write(JSON.stringify({changes: JSON.parse(process.env.C), capabilities: JSON.parse(process.env.P), since: process.env.S}))'
