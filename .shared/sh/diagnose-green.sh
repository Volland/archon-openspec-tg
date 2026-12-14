#!/usr/bin/env bash
# Proves the fix. Exits non-zero, with the failures, unless every check holds:
#   committed     the fix is committed and nothing is left uncommitted
#   no debug      no added line carries a [DEBUG- marker
#   loop green    the feedback loop now passes
#   regression    the regression test passes, its files carry a @tg: verifies:: link, and
#                 it FAILS with the fix reverted (existing files put back as they were at
#                 the start, the regression test kept): a test that passes either way
#                 proves nothing
# The record is green.log; the checkout is restored whatever happens.
#
#   $1 artifacts dir   $2 start commit   $3 loop command   $4 fix output JSON
#      ({regression_cmd, regression_files: [...]})
set -uo pipefail
. "$PACK_DIR/.shared/sh/lib.sh"

art="${1:-.}" start="${2:?start}" cmd="${3:-}" fix="${4:-}"
[ -n "$fix" ] || fix='{}'
gate_init "$art" green
reg_cmd=$(json_get "$fix" regression_cmd 2>/dev/null || true)
reg_files=()
while IFS= read -r f; do [ -n "$f" ] && reg_files+=("$f"); done < <(json_get "$fix" regression_files 2>/dev/null || true)

if [ -n "$(git status --porcelain)" ]; then
  fail "committed: uncommitted changes are left"
  note "$(git status --short | head -n 20)"
elif [ "$(git rev-list --count "$start..HEAD")" = 0 ]; then
  fail "committed: nothing was committed since the run started"
else
  note "PASS committed ($(git rev-list --count "$start..HEAD") commit(s))"
fi

debug=$(git diff "$start" HEAD | grep -E '^\+' | grep -F '[DEBUG-' || true)
if [ -n "$debug" ]; then fail "no debug: [DEBUG- lines are left in the diff"; note "$debug"; else note "PASS no debug"; fi

if [ -n "$cmd" ]; then run "loop green: $cmd" bash -c "$cmd"; else fail "loop green: no feedback-loop command"; fi

if [ -z "$reg_cmd" ] || [ "${#reg_files[@]}" -eq 0 ]; then
  fail "regression: the fix named no regression test command or files"
else
  linked=false
  for f in "${reg_files[@]}"; do
    [ -f "$f" ] || fail "regression: $f does not exist"
    grep -q '@tg: verifies::' "$f" 2>/dev/null && linked=true
  done
  $linked && note "PASS regression is linked (@tg: verifies::)" \
    || fail "regression: no regression file carries a @tg: verifies:: link to a scenario"
  run "regression passes: $reg_cmd" bash -c "$reg_cmd"

  # Revert the fix: every existing file the run changed, except the regression test and
  # the spec and docs folders, back to the start. Then the regression test must fail.
  revert=()
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    keep=false
    for r in "${reg_files[@]}"; do [ "$f" = "$r" ] && keep=true; done
    $keep || revert+=("$f")
  done < <(git diff --name-only --diff-filter=MD "$start" HEAD -- . ':!openspec' ':!lat.md')
  if [ "${#revert[@]}" -eq 0 ]; then
    fail "regression: the fix changed no existing file, so it cannot be reverted to show the test fails without it"
  elif [ -z "$(git status --porcelain)" ]; then
    restore() { git checkout -q HEAD -- . 2>/dev/null; git reset -q; for f in "${revert[@]}"; do git cat-file -e "HEAD:$f" 2>/dev/null || rm -f "$f"; done; }
    trap restore EXIT
    git checkout -q "$start" -- "${revert[@]}"
    _attempt "regression without the fix" bash -c "$reg_cmd"
    restore; trap - EXIT
    case "$RUN_CODE" in
      0) fail "regression: the test passes with the fix reverted (${revert[*]}), so it does not catch the bug" ;;
      124|125) fail "regression: the test did not finish with the fix reverted" ;;
      *) note "PASS regression fails without the fix (reverted: ${revert[*]})" ;;
    esac
    [ -z "$(git status --porcelain)" ] || fail "the checkout was not restored after reverting the fix"
  fi
fi

printf '%s' "$GATE_DETAILS"
[ "$GATE_PASS" = true ] || exit 1
