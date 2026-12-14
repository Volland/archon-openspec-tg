#!/usr/bin/env bash
# ship's one check on the final tree: after the archive, the merge with the base and any
# conflict resolution. Runs verify.sh as the post-merge check would (this change's
# capabilities, docs only warned: remember writes them after the merge). Prints the
# result; exits non-zero when it fails, so the run stops before anything is pushed.
#
#   $1  artifacts dir   $2  the run id, for the resume hint
#   $3  the base sync-base.sh used   $4  whether it synced (true: HEAD must contain origin/<base>)
#   INPUTS_CHANGE, INPUTS_BASE
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

art="${1:-.}"
change="${INPUTS_CHANGE:?}"
base="${3:-${INPUTS_BASE:-main}}"

if git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  echo "FAIL a merge is still in progress: resolve it and commit, or git merge --abort" >&2
  exit 1
fi

if [ "${4:-false}" = true ] && ! git merge-base --is-ancestor "origin/$base" HEAD; then
  echo "FAIL the branch does not contain origin/$base: the merge with the base was not completed" >&2
  exit 1
fi

dir=$(change_dir "$change")
caps=()
[ -n "$dir" ] && while IFS= read -r c; do [ -n "$c" ] && caps+=("$c"); done < <(change_caps "$dir")
since=$(git merge-base HEAD "origin/$base" 2>/dev/null || git merge-base HEAD "$base" 2>/dev/null || echo HEAD~1)
merged=$(C="$change" S="$since" node -e '
  process.stdout.write(JSON.stringify({changes: [process.env.C], capabilities: process.argv.slice(1), since: process.env.S}))' \
  ${caps[@]+"${caps[@]}"})

result=$(INPUTS_VERIFY_SCOPE=change INPUTS_DOCS_REQUIRED=false bash "$PACK_DIR/.shared/sh/verify.sh" "$art" "$merged")
details=$(json_get "$result" details)
printf '%s\n' "$details"
if [ "$(json_get "$result" pass)" != true ]; then
  echo "The final check failed on the merged tree. Fix it on this branch, then resume:" >&2
  echo "  archon workflow resume ${2:-<run-id>}" >&2
  exit 1
fi
