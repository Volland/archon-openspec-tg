#!/usr/bin/env bash
# propose's loop condition. Exits 0 only when the person approved with no comment, the
# draft they were shown was valid, and it is unchanged since they were shown it. Anything
# else (a reject, an approval with a comment, an invalid or edited draft) is a revision.
#
#   $1 decision  $2 text  $3 pass (from validate)  $4 hash shown    INPUTS_CHANGE
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

decision="${1:-}" text="${2:-}" pass="${3:-}" shown="${4:-}"
[ "$decision" = approve ] || { echo "not approved ($decision): revising"; exit 1; }
[ -z "$(printf '%s' "$text" | tr -d '[:space:]')" ] || { echo "approved with a comment: revising"; exit 1; }
[ "$pass" = true ] || { echo "approved, but the draft shown did not validate: revising"; exit 1; }
now=$(draft_hash "openspec/changes/${INPUTS_CHANGE:?}")
[ "$now" = "$shown" ] || { echo "the draft changed after it was shown: showing it again"; exit 1; }
echo "approved as shown"
