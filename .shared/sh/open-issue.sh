#!/usr/bin/env bash
# Opens one issue for a failed post-merge verification, with the gate's details and the
# spec report. Never fails the run: without gh, a login or a remote it prints
# "issue: skipped (<why>)" and exits 0. Prints the issue URL otherwise.
#
#   $1  artifacts dir (reads spec-report.md)     $2  the gate's details
set -uo pipefail

artifacts="${1:-.}"
details="${2:-}"
skip() { echo "issue: skipped ($1)"; exit 0; }

command -v gh >/dev/null 2>&1 || skip "gh is not installed"
[ -n "$(git remote 2>/dev/null)" ] || skip "the repository has no remote"
gh auth status >/dev/null 2>&1 || skip "gh is not logged in"

head=$(git rev-parse --short HEAD)
body="$artifacts/issue.md"
{
  echo "Post-merge spec verification failed at \`$head\`."
  echo
  echo '```'
  printf '%s\n' "$details"
  echo '```'
  echo
  [ -f "$artifacts/spec-report.md" ] && cat "$artifacts/spec-report.md"
} > "$body"

if url=$(gh issue create --title "Spec verification failed after merge ($head)" --body-file "$body" 2>&1); then
  echo "$url"
else
  echo "issue: skipped (gh issue create failed: $(printf '%s' "$url" | tail -n 1))"
fi
