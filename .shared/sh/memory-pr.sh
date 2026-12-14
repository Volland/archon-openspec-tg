#!/usr/bin/env bash
# Pushes the remember run's branch and opens a pull request with the tg review of what
# it recorded. Commits anything the agent left uncommitted first. Prints the PR URL.
#
#   $1  JSON from remember-locate.sh     INPUTS_BASE  the branch the PR targets
set -euo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

loc="${1:?locate JSON}"
change=$(json_get "$loc" change)
base_ref=$(json_get "$loc" base)
target="${INPUTS_BASE:-main}"

git add -A lat.md
git diff --cached --quiet || git commit -q -m "tg: remember $change"

branch=$(git rev-parse --abbrev-ref HEAD)
[ "$branch" != HEAD ] && [ "$branch" != "$target" ] \
  || { echo "refusing to push: on '$branch', not a branch of its own" >&2; exit 1; }

body=$(mktemp)
trap 'rm -f "$body"' EXIT
{
  echo "Records the intent behind OpenSpec change \`$change\` in lat.md: the capability docs,"
  echo "the Change, its decisions and constraints. Written by the openspec-tg remember workflow."
  echo
  tg review --since "$base_ref" --format markdown 2>&1 || echo "(tg review exited non-zero)"
} > "$body"

git push -q -u origin "$branch"
gh pr create --base "$target" --head "$branch" --title "docs(lat.md): remember $change" --body-file "$body"
