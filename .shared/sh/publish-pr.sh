#!/usr/bin/env bash
# Pushes ship's branch and opens its pull request, or updates the one already open for
# the branch, then reads it back. Prints the PR URL as the last line. The title and body
# are built here, not by an agent:
#   title   the first heading of the archived proposal.md
#   body    the proposal's "Why", the tasks left to a person ([operator]), the checks
#           that were flaky this run, and tg review since the base
#
#   $1  artifacts dir    $2  base branch the PR targets (from sync-base.sh)
#   INPUTS_CHANGE
# Without an origin remote, it pushes nothing and says so (exit 0).
set -euo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

art="${1:-.}"
target="${2:-${INPUTS_BASE:-main}}"
change="${INPUTS_CHANGE:?}"
dir=$(change_dir "$change")
proposal="$dir/proposal.md"

title=$(sed -n 's/^#[[:space:]]\{1,\}//p' "$proposal" 2>/dev/null | head -n 1)
title="${title:-openspec: $change}"

body="$art/pr-body.md"
{
  if [ -f "$proposal" ]; then
    awk '/^## /{p = ($0 ~ /^## Why/)} p && !/^## /' "$proposal" | sed '/./,$!d'
  fi
  echo
  echo "OpenSpec change \`$change\`, archived in \`$dir\`."
  ops=$(operator_tasks "$dir/tasks.md")
  if [ -n "$ops" ]; then
    echo
    echo "## Left to the operator"
    echo
    echo "Only a person can check these. Check each one, then tick it in \`$dir/tasks.md\`;"
    echo "verify warns after the merge while any is open."
    echo
    printf '%s\n' "$ops" | sed 's/^/- [ ] /'
  fi
  if [ -s "$art/flaky.md" ]; then
    echo
    echo "## Flaky checks"
    echo
    echo "These failed once and passed when run again. Tell a known flake from one this change introduced."
    echo
    cat "$art/flaky.md"
  fi
  echo
  tg review --since "$target" --format markdown 2>&1 || echo "(tg review exited non-zero)"
} > "$body"

if ! git remote get-url origin >/dev/null 2>&1; then
  echo "SKIP no origin remote: push this branch and open the PR against $target yourself; the body is in $body"
  exit 0
fi
branch=$(git rev-parse --abbrev-ref HEAD)
[ "$branch" != HEAD ] && [ "$branch" != "$target" ] \
  || { echo "refusing to push: on '$branch', not a branch of its own" >&2; exit 1; }

command -v gh >/dev/null || { echo "gh is not installed: cannot open the pull request" >&2; exit 1; }

git push -q -u origin "$branch"
existing=$(gh pr list --head "$branch" --state open --json url -q '.[0].url' 2>/dev/null || true)
if [ -n "$existing" ]; then
  gh pr edit "$existing" --title "$title" --body-file "$body" >/dev/null
else
  gh pr create --base "$target" --head "$branch" --title "$title" --body-file "$body" >/dev/null
fi

# Read it back: the write "succeeding" and the PR existing are different facts.
view=$(gh pr view "$branch" --json url,state,baseRefName,headRefName 2>/dev/null || true)
[ -n "$view" ] || view='{}'
url=$(json_get "$view" url 2>/dev/null || true)
state=$(json_get "$view" state 2>/dev/null || true)
pr_base=$(json_get "$view" baseRefName 2>/dev/null || true)
if [ -z "$url" ] || [ "$state" != OPEN ] || [ "$pr_base" != "$target" ]; then
  echo "the pull request could not be read back as open against $target (got: ${view:-nothing})" >&2
  exit 1
fi
echo "$url"
