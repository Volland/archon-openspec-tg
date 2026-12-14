#!/usr/bin/env bash
# Commits the approved change, exactly as shown. Fails if the draft changed since the
# person approved it or no longer validates. Prints the change folder and the commit.
#
#   $1  the approved round's validate output ({pass, details, hash})    INPUTS_CHANGE
set -euo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

change="${INPUTS_CHANGE:?}"
dir="openspec/changes/$change"
shown=$(json_get "${1:?the approved round}" hash 2>/dev/null || true)
[ -n "$shown" ] || { echo "no draft hash in the approved round's output: $1" >&2; exit 1; }

[ "$(draft_hash "$dir")" = "$shown" ] \
  || { echo "the draft changed after it was approved; run propose again" >&2; exit 1; }
openspec validate "$change" --strict --no-interactive >/dev/null

git add -A "$dir"
if git diff --cached --quiet; then
  echo "$dir is already committed as approved"
else
  git commit -q -m "openspec: propose $change"
  echo "committed $dir"
fi
echo "commit: $(git rev-parse --short HEAD)"
echo "next: archon workflow run Volland/openspec-tg:ship --input change=$change \"ship $change\""
