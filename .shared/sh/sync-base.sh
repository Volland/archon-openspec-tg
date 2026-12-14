#!/usr/bin/env bash
# Brings ship's branch up to date with its base before the pull request, so the PR opens
# against the base it will merge into. Merges and never rebases (the branch may already
# be pushed). Always exits 0 and prints one JSON object:
#   {"synced": bool, "conflicted": bool, "behind": n, "base": "<branch>", "files": [...], "note": "..."}
# A conflicted merge is left in progress for the resolver node. Without an origin remote
# nothing is fetched and synced is false. A base origin doesn't have falls back to
# origin's default branch, and the PR targets that branch.
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

base="${INPUTS_BASE:-main}"
out() {  # out <synced> <conflicted> <behind> <base> <note> [files...]
  local s="$1" c="$2" b="$3" br="$4" n="$5"; shift 5
  S="$s" C="$c" B="$b" BR="$br" N="$n" node -e '
    const e = process.env;
    process.stdout.write(JSON.stringify({synced: e.S === "true", conflicted: e.C === "true",
      behind: Number(e.B), base: e.BR, files: process.argv.slice(1), note: e.N}))' "$@"
}

if ! git remote get-url origin >/dev/null 2>&1; then
  out false false 0 "$base" "no origin remote: nothing to sync"; exit 0
fi

if ! git ls-remote --exit-code --heads origin "$base" >/dev/null 2>&1; then
  fallback=$(git ls-remote --symref origin HEAD 2>/dev/null | sed -n 's|^ref: refs/heads/\([^[:space:]]*\).*|\1|p')
  if [ -z "$fallback" ]; then
    out false false 0 "$base" "origin has no branch '$base' and no default branch: nothing to sync"; exit 0
  fi
  echo "origin has no branch '$base'; using its default branch '$fallback'" >&2
  base="$fallback"
fi

if ! git fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" 2>/dev/null; then
  out false false 0 "$base" "git fetch origin $base failed"; exit 0
fi
behind=$(git rev-list --count "HEAD..origin/$base")
if [ "$behind" = 0 ]; then
  out true false 0 "$base" "up to date with origin/$base"; exit 0
fi

if git merge -q --no-edit -m "Merge origin/$base into $(git rev-parse --abbrev-ref HEAD)" "origin/$base" >/dev/null 2>&1; then
  out true false "$behind" "$base" "merged $behind commit(s) from origin/$base"
else
  files=()
  while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(git diff --name-only --diff-filter=U)
  out true true "$behind" "$base" "merging origin/$base conflicted; the merge is left in progress" ${files[@]+"${files[@]}"}
fi
