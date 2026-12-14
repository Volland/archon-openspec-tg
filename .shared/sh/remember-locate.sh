#!/usr/bin/env bash
# Finds what the record agent works from, for one change (open or archived). Fails the
# run when the change does not exist. Prints
#   {"change","dir","capabilities":[…],"proposal","design","base","since","harvest"}
# base: HEAD now, what the gate diffs against. since: the day the change folder was
# first committed. harvest: candidate decisions from agent sessions since then, as a
# file in the artifacts (empty when tg has no sessions).
#
#   $1  artifacts dir     INPUTS_CHANGE  the change id
set -euo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

artifacts="${1:-.}"
change="${INPUTS_CHANGE:?the change input is required}"
mkdir -p "$artifacts"

dir=$(change_dir "$change")
[ -n "$dir" ] || { echo "no change $change: neither openspec/changes/$change nor an archived copy" >&2; exit 1; }
[ -f "$dir/proposal.md" ] || { echo "no proposal.md in $dir" >&2; exit 1; }
design=""; [ -f "$dir/design.md" ] && design="$dir/design.md"

since=$(git log --reverse --format=%as -- "openspec/changes/$change" "$dir" 2>/dev/null | head -n 1)
[ -n "$since" ] || since=$(date +%F)

# Best effort: sessions make harvest useful, but a project without them still records.
harvest="$artifacts/harvest.md"
tg sessions index --since "$since" >/dev/null 2>&1 || true
if ! tg harvest --since "$since" --format md > "$harvest" 2>&1; then
  printf '(no harvest: %s)\n' "$(tail -n 1 "$harvest")" > "$harvest"
fi

C="$change" D="$dir" P="$dir/proposal.md" G="$design" B="$(git rev-parse HEAD)" S="$since" H="$harvest" \
CAPS="$(change_caps "$dir" | json_lines)" node -e '
  const e = process.env;
  process.stdout.write(JSON.stringify({change: e.C, dir: e.D, capabilities: JSON.parse(e.CAPS),
    proposal: e.P, design: e.G, base: e.B, since: e.S, harvest: e.H}))'
