#!/usr/bin/env bash
# End-to-end tests for the pack. Needs git, node, openspec, tg and archon on PATH
# (or ARCHON set to the command that runs archon).
#
#   tests/run.sh
#
# 1. Builds a demo repo (tests/demo.sh) with OpenSpec + tg and one implemented, linked
#    change, in three states: open; merged (archived on a branch, merged to main); and
#    documented (merged, then its lat.md docs written as the remember agent would).
# 2. Runs each workflow's fixtures in the state they need (AI steps stubbed, scripts real).
# 3. Runs the gate scripts directly on broken variants and expects them to fail.
# 4. Runs ship's sync, final check and publish against a local origin and a fake gh.
# 5. Runs setup.sh on a blank repository, twice.
# Before all that, lints the pack itself for mistakes that would come back silently.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCHON="${ARCHON:-archon}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export ARCHON_TELEMETRY_DISABLED=1

. "$ROOT/tests/demo.sh"

say() { printf '\n== %s\n' "$*"; }

export PACK_DIR="$ROOT"
pass_of() { node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(JSON.parse(s).pass))'; }

gate_pass() {  # gate_pass [VAR=value...]: prints true or false
  env INPUTS_CHANGE=add-greeting-shout INPUTS_BASE=main INPUTS_TEST_CMD="npm test" "$@" \
    bash "$ROOT/.shared/sh/gate.sh" "$WORK/art" | pass_of
}

# verify_pass [VAR=value...]: verify.sh on what merged-changes.sh detects; true or false
verify_pass() {
  env INPUTS_TEST_CMD="npm test" "$@" bash -c '
    m=$(bash "$PACK_DIR/.shared/sh/merged-changes.sh") &&
    bash "$PACK_DIR/.shared/sh/verify.sh" "$0" "$m"' "$WORK/art" | pass_of
}

remember_gate() {  # remember-gate.sh against HEAD~1 (before the docs); prints its JSON
  local loc
  loc="{\"change\":\"add-greeting-shout\",\"capabilities\":[\"greeting\"],\"base\":\"$(git rev-parse HEAD~1)\"}"
  bash "$ROOT/.shared/sh/remember-gate.sh" "$WORK/art" "$loc"
}
remember_gate_pass() { remember_gate | pass_of; }
# remember_gate_fails <FAIL line prefix>: true when the gate fails with that line
remember_gate_fails() {
  remember_gate | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{
    const o=JSON.parse(s); console.log(!o.pass && o.details.split("\n").some(l=>l.startsWith("FAIL "+process.argv[1])))})' "$1"
}

failures=0
ok_if() { if "$@" >/dev/null 2>&1; then echo true; else echo false; fi; }
field() { node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(JSON.stringify(JSON.parse(s)[process.argv[1]])))' "$1"; }
json_get() { J="$1" node -e 'const v=JSON.parse(process.env.J)[process.argv[1]]; if (v != null) console.log(v)' "$2"; }
expect() {  # expect <want> <got> <label>
  if [ "$1" = "$2" ]; then echo "ok   $3"; else echo "FAIL $3 (want $1, got $2)"; failures=$((failures+1)); fi
}
# variant <from> <name> <command run inside the copy>: a broken copy of a demo state.
# Leave the edit uncommitted: verify reads the merge as HEAD~1..HEAD.
variant() {
  rm -rf "$WORK/$2"; cp -r "$WORK/$1" "$WORK/$2"; cd "$WORK/$2"; eval "$3"; find . -name '*.bak' -delete
}

say "pack lint"
# A node that runs a check script must declare a timeout above the gate's budget, or a
# hung test suite hangs the run (bash nodes have no default timeout).
lint_timeouts() {
  local f
  for f in "$ROOT"/*/*.yaml; do
    awk -v f="${f#$ROOT/}" '
      function check() { if (runs && !timed) print f ": node " id " runs a check script without a timeout" }
      /^[[:space:]]*- id:/ { check(); id=$3; runs=0; timed=0 }
      /\.shared\/sh\/(gate|verify|remember-gate|ship-final|diagnose-red|diagnose-green)\.sh/ { runs=1 }
      /^[[:space:]]*timeout:[[:space:]]*[0-9]/ { timed=1 }
      END { check() }' "$f"
  done
}
expect "" "$(lint_timeouts)" "every node that runs a check script declares a timeout"
# Public writes are scripts: no workflow tells an agent to push or open a PR.
expect "" "$(grep -lE 'gh pr create|git push' "$ROOT"/*/*.yaml "$ROOT"/*/commands/*.md 2>/dev/null || true)" \
  "no workflow or command asks an agent to push or open a pull request"
# Every .shared script a workflow names exists.
missing=""
for sh in $(grep -ohE '\.shared/sh/[a-z-]+\.sh' "$ROOT"/*/*.yaml | sort -u); do
  [ -f "$ROOT/$sh" ] || missing="$missing $sh"
done
expect "" "$missing" "every script a workflow names exists"

say "demo repos"
# workflow test reads packs from the project, so each state gets the pack installed
# (before the merge, so HEAD~1 stays the commit before it), minus the fixtures that need
# another state.
make_demo "$WORK/open"; install_pack "$WORK/open"
make_demo "$WORK/merged"; install_pack "$WORK/merged" remember/fixtures/recorded.stubs.yaml; merge_demo
make_demo "$WORK/documented"; install_pack "$WORK/documented" remember/fixtures/unrecorded.stubs.yaml
merge_demo; document_demo
cd "$WORK"; echo "open, merged, documented"

say "validate"
$ARCHON validate workflows --workflow-source "$ROOT" --cwd "$WORK/open"

say "fixtures: open change"
$ARCHON workflow test "$WORK/open/.archon/workflows/openspec-tg/check" --cwd "$WORK/open"
$ARCHON workflow test "$WORK/open/.archon/workflows/openspec-tg/ship" --cwd "$WORK/open"
$ARCHON workflow test "$WORK/open/.archon/workflows/openspec-tg/propose" --cwd "$WORK/open"
$ARCHON workflow test "$WORK/open/.archon/workflows/openspec-tg/diagnose" --cwd "$WORK/open"

say "fixtures: merged change"
$ARCHON workflow test "$WORK/merged/.archon/workflows/openspec-tg/verify" --cwd "$WORK/merged"
$ARCHON workflow test "$WORK/merged/.archon/workflows/openspec-tg/after-merge" --cwd "$WORK/merged"
$ARCHON workflow test "$WORK/merged/.archon/workflows/openspec-tg/remember" --cwd "$WORK/merged"

say "fixtures: documented change"
$ARCHON workflow test "$WORK/documented/.archon/workflows/openspec-tg/remember" --cwd "$WORK/documented"

say "gate"
cd "$WORK/open"
expect true "$(gate_pass)" "gate passes on the complete change"

variant open unverified "sed -i.bak '/verifies::/d' test/greet.test.mjs"
expect false "$(gate_pass)" "gate fails when a scenario has no verifies:: link"

variant open badlink "sed -i.bak '1s/.*/\\/\\/ @tg: implements:: [[openspec:greeting#No such requirement]]/' src/greet.mjs"
expect false "$(gate_pass)" "gate fails on a link to a missing requirement"

variant open opentask "sed -i.bak 's/- \\[x\\] 1.2/- [ ] 1.2/' openspec/changes/add-greeting-shout/tasks.md"
expect false "$(gate_pass)" "gate fails with an open task"

variant open redtest "sed -i.bak \"s/'HELLO, ADA'/'nope'/\" test/greet.test.mjs"
expect false "$(gate_pass)" "gate fails when a test fails"
expect true "$(gate_pass INPUTS_TEST_CMD=none)" "gate skips the tests with test_cmd none"

variant open operator "printf -- '- [ ] 1.3 [operator] Check the greeting on the live site\\n' >> openspec/changes/add-greeting-shout/tasks.md"
expect true "$(gate_pass)" "gate passes with an open [operator] task"
expect true "$(ok_if bash -c 'INPUTS_CHANGE=add-greeting-shout INPUTS_TEST_CMD=none bash "$PACK_DIR/.shared/sh/gate.sh" "$0" | grep -q "OPERATOR 1.3 Check the greeting"' "$WORK/art")" \
  "gate lists the [operator] task"

cd "$WORK/open"
rm -f "$WORK/art/flaky.md" "$WORK/flaky-once"
flaky="test -f '$WORK/flaky-once' || { touch '$WORK/flaky-once'; echo 'first run fails'; exit 1; }"
expect true "$(gate_pass INPUTS_TEST_CMD="$flaky")" "gate passes a test command that fails once, then passes"
expect true "$(ok_if grep -q 'first run fails' "$WORK/art/flaky.md")" "gate records the flaky run in flaky.md"
expect false "$(gate_pass INPUTS_TEST_CMD='exit 1')" "gate still fails a test command that fails twice"
t0=$(date +%s)
expect false "$(gate_pass INPUTS_TEST_CMD='sleep 120' INPUTS_CHECK_TIMEOUT_MINUTES=0.05)" "gate fails a test command past its time limit"
expect true "$([ $(( $(date +%s) - t0 )) -lt 30 ] && echo true || echo false)" "a timed-out command is stopped and not run again"

say "propose"
pvalid() { INPUTS_CHANGE="${1:-add-greeting-shout}" bash "$ROOT/.shared/sh/propose-validate.sh" "$WORK/art"; }
approved() { INPUTS_CHANGE=add-greeting-shout ok_if bash "$ROOT/.shared/sh/propose-approved.sh" "$@"; }
cd "$WORK/open"
shown=$(pvalid)
expect true "$(field pass <<<"$shown")" "propose validate passes the complete change"
hash=$(json_get "$shown" hash)
expect true "$([ ${#hash} -ge 40 ] && echo true || echo false)" "propose validate records the draft's hash"
expect false "$(pvalid add-dark-mode | field pass)" "propose validate fails when there is no draft"

variant open nowhy "sed -i.bak '/^## Why/d' openspec/changes/add-greeting-shout/proposal.md"
expect false "$(pvalid | field pass)" "propose validate fails a proposal without Why"
variant open nopurpose "sed -i.bak '/^## Purpose/,/^## ADDED/{/^## ADDED/!d;}' openspec/changes/add-greeting-shout/specs/greeting/spec.md"
expect false "$(pvalid | field pass)" "propose validate fails a new capability without a Purpose"
variant open badoperator "printf -- '- [ ] 1.3 Check the live site [operator]\\n' >> openspec/changes/add-greeting-shout/tasks.md"
expect false "$(pvalid | field pass)" "propose validate fails an [operator] marker that does not start the task"
variant open goodoperator "printf -- '- [ ] 1.3 [operator] Check the live site\\n' >> openspec/changes/add-greeting-shout/tasks.md"
expect true "$(pvalid | field pass)" "propose validate passes an [operator] task"

cd "$WORK/open"
expect true "$(approved approve '' true "$hash")" "a bare approval of the valid draft as shown ends the loop"
expect false "$(approved approve 'rename it' true "$hash")" "an approval with a comment is a revision"
expect false "$(approved reject '' true "$hash")" "a rejection is a revision"
expect false "$(approved approve '' false "$hash")" "an approval of an invalid draft is a revision"
variant open edited "echo '- [ ] 1.3 Tidy up' >> openspec/changes/add-greeting-shout/tasks.md"
expect false "$(approved approve '' true "$hash")" "an approval of a draft that changed since it was shown is a revision"
expect false "$(ok_if env INPUTS_CHANGE=add-greeting-shout bash "$ROOT/.shared/sh/propose-commit.sh" "$shown")" \
  "propose commit refuses a draft that changed after approval"
shown2=$(pvalid)
expect true "$(ok_if env INPUTS_CHANGE=add-greeting-shout bash "$ROOT/.shared/sh/propose-commit.sh" "$shown2")" \
  "propose commit commits the approved draft"
expect "openspec: propose add-greeting-shout" "$(git log -1 --format=%s)" "the commit names the change"
expect true "$(ok_if git diff --quiet HEAD)" "nothing of the draft is left uncommitted"

say "diagnose"
# A bug planted in the open demo (shout is ignored), then fixed with a regression test.
loop="node --test test/greet.test.mjs"
red() { ok_if bash "$ROOT/.shared/sh/diagnose-red.sh" "$WORK/art" "$start" "$@"; }
green() { ok_if bash "$ROOT/.shared/sh/diagnose-green.sh" "$WORK/art" "$start" "$loop" "${1:-$fixjson}"; }
# green_refuses <FAIL line prefix>: true when green fails, and fails for that reason
green_refuses() {
  local out
  if out=$(bash "$ROOT/.shared/sh/diagnose-green.sh" "$WORK/art" "$start" "$loop" "$fixjson" 2>&1); then echo false; return; fi
  printf '%s\n' "$out" | grep -q "^FAIL $1" && echo true || { printf '%s\n' "$out" | grep '^FAIL' >&2; echo false; }
}
regression() {  # regression <file> <assertion>: a regression test linked to the scenario
  printf '%s\n' "import { test } from 'node:test';" "import assert from 'node:assert';" \
    "import { greet } from '../src/greet.mjs';" "${3:-// @tg: verifies:: [[openspec:greeting#Shouted greeting#Shout a name]]}" \
    "test('shout regression', () => { $2 });" > "$1"
}
fixjson='{"regression_cmd":"node --test test/shout-regression.test.mjs","regression_files":["test/shout-regression.test.mjs"]}'

variant open dbug "sed -i.bak 's/return shout ? s.toUpperCase() : s;/return s;/' src/greet.mjs && rm src/greet.mjs.bak && git commit -qam 'bug: shout ignored'"
start=$(git rev-parse HEAD)
expect true "$(red "$loop" "HELLO, ADA")" "red: the loop fails on the bug and shows the symptom"
expect false "$(red "$loop" "no such text")" "red: refused when the output does not show the symptom"
expect false "$(red true "HELLO")" "red: refused when the loop passes"
echo '// edited' >> src/greet.mjs
expect false "$(red "$loop" "HELLO, ADA")" "red: refused when the code changed since the start"
git checkout -q src/greet.mjs

variant dbug dfixed "sed -i.bak 's/return s;/return shout ? s.toUpperCase() : s;/' src/greet.mjs && rm src/greet.mjs.bak"
regression test/shout-regression.test.mjs "assert.equal(greet('Bob', true), 'HELLO, BOB');"
git add -A && git commit -qm "fix: shout"
expect true "$(green)" "green: passes a committed fix whose regression test catches the bug"
expect true "$(ok_if test -z "$(git status --porcelain)")" "green: the checkout is restored after reverting the fix"
expect "return shout ? s.toUpperCase() : s;" "$(grep -o 'return shout.*' src/greet.mjs)" "green: the fix is back in place"

variant dfixed ddebug "echo '// [DEBUG-1] trace' >> src/greet.mjs && git commit -qam debug"
expect true "$(green_refuses 'no debug')" "green: refused with a [DEBUG- line left in"
variant dfixed ddirty "echo '// wip' >> src/greet.mjs"
expect true "$(green_refuses 'committed: uncommitted')" "green: refused with uncommitted changes"
variant dbug dweak "sed -i.bak 's/return s;/return shout ? s.toUpperCase() : s;/' src/greet.mjs && rm src/greet.mjs.bak"
regression test/shout-regression.test.mjs "assert.equal(greet('Bob'), 'Hello, Bob');"
git add -A && git commit -qm "fix with a weak test"
expect true "$(green_refuses 'regression: the test passes with the fix reverted')" "green: refused when the regression test passes without the fix"
variant dbug dunlinked "sed -i.bak 's/return s;/return shout ? s.toUpperCase() : s;/' src/greet.mjs && rm src/greet.mjs.bak"
regression test/shout-regression.test.mjs "assert.equal(greet('Bob', true), 'HELLO, BOB');" "// no link"
git add -A && git commit -qm "fix without a link"
expect true "$(green_refuses 'regression: no regression file carries')" "green: refused when the regression test carries no verifies:: link"
cd "$WORK/dbug"
expect true "$(green_refuses 'committed: nothing was committed')" "green: refused when nothing was committed"

say "verify"
cd "$WORK/merged"
detected=$(bash "$ROOT/.shared/sh/merged-changes.sh")
expect '{"changes":["add-greeting-shout"],"capabilities":["greeting"],"since":"HEAD~1"}' "$detected" \
  "merged-changes finds the change the merge archived"
expect true "$(verify_pass)" "verify passes on the merged change"
warned=$(INPUTS_TEST_CMD=none bash "$ROOT/.shared/sh/verify.sh" "$WORK/art" "$detected" \
  | grep -q 'WARN undocumented in lat.md: openspec:greeting#Shouted greeting' && echo true || echo false)
expect true "$warned" \
  "verify warns of the undocumented requirement"
expect false "$(verify_pass INPUTS_DOCS_REQUIRED=true)" "verify fails on it with docs_required"

variant merged archivedtask "sed -i.bak 's/- \\[x\\] 1.2/- [ ] 1.2/' openspec/changes/archive/*-add-greeting-shout/tasks.md"
expect false "$(verify_pass)" "verify fails when an archived change has an open task"

variant merged archivedoperator "printf -- '- [ ] 1.3 [operator] Check the greeting on the live site\\n' >> openspec/changes/archive/*-add-greeting-shout/tasks.md"
expect true "$(verify_pass)" "verify passes when an archived change has only [operator] tasks open"
expect true "$(ok_if bash -c 'INPUTS_TEST_CMD=none bash "$PACK_DIR/.shared/sh/verify.sh" "$0" "$(bash "$PACK_DIR/.shared/sh/merged-changes.sh")" | grep -q "WARN .*operator checks still open: 1.3 Check the greeting"' "$WORK/art")" \
  "verify warns of the open [operator] task"

variant open leftopen "git commit -q --allow-empty -m 'merge without archive'"
expect false "$(verify_pass INPUTS_CHANGE=add-greeting-shout)" "verify fails when a merged change is still open"

cd "$WORK/documented"
expect true "$(verify_pass INPUTS_SINCE=HEAD~2 INPUTS_DOCS_REQUIRED=true)" \
  "verify passes with docs_required once remember's docs are in"

say "remember gate"
cd "$WORK/documented"
expect true "$(remember_gate_pass)" "remember gate passes on the recorded docs"

cd "$WORK/merged"
expect true "$(remember_gate_fails 'undocumented in lat.md')" "remember gate fails before anything is recorded"

variant documented decidedby "printf '%s\\n' '- decided_by:: [[changes#Add shouted greeting]]' >> lat.md/decisions.md"
expect true "$(remember_gate_fails 'decided_by added')" "remember gate fails on an added decided_by"

variant documented noindex "sed -i.bak '/\\[\\[greeting\\]\\]/d' lat.md/lat.md"
expect true "$(remember_gate_fails 'tg check')" "remember gate fails on a missing index entry"
cd "$WORK"

say "publish (gh faked)"
# memory-pr.sh and open-issue.sh against a local bare remote and a gh that only logs.
mkdir -p "$WORK/fakebin"
cat > "$WORK/fakebin/gh" <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
  "auth status") exit 0 ;;
  "pr create"|"issue create"|"pr edit") echo "gh $*" >> "$GH_LOG"; echo "https://example.test/1" ;;
  "pr list") echo "${FAKE_PR_LIST:-}" ;;
  "pr view") echo "${FAKE_PR_VIEW:-{\"url\":\"https://example.test/1\",\"state\":\"OPEN\",\"baseRefName\":\"main\"}}" ;;
  *) exit 1 ;;
esac
GH
chmod +x "$WORK/fakebin/gh"
export GH_LOG="$WORK/gh.log"
fakegh() { PATH="$WORK/fakebin:$PATH" "$@"; }

variant documented publish "git init -q --bare '$WORK/origin.git' && git remote add origin '$WORK/origin.git'"
loc="{\"change\":\"add-greeting-shout\",\"base\":\"$(git rev-parse HEAD~1)\"}"
expect false "$(ok_if fakegh bash "$ROOT/.shared/sh/memory-pr.sh" "$loc")" "memory-pr refuses to push the base branch"
git checkout -qb remember-add-greeting-shout
echo "Shouting is for emphasis only." >> lat.md/greeting.md   # left uncommitted by the agent
expect "https://example.test/1" "$(fakegh bash "$ROOT/.shared/sh/memory-pr.sh" "$loc")" "memory-pr opens the docs PR"
expect true "$(ok_if git diff --quiet HEAD)" "memory-pr commits what the agent left uncommitted"
expect "$(git rev-parse HEAD)" "$(git ls-remote --heads origin remember-add-greeting-shout | cut -f1)" \
  "memory-pr pushes the branch"
expect true "$(ok_if grep -qF -- '--base main --head remember-add-greeting-shout' "$GH_LOG")" \
  "memory-pr targets the base branch"
expect "https://example.test/1" "$(fakegh bash "$ROOT/.shared/sh/open-issue.sh" "$WORK/art" "FAIL x")" \
  "open-issue opens an issue"
git remote remove origin
expect "issue: skipped (the repository has no remote)" "$(fakegh bash "$ROOT/.shared/sh/open-issue.sh" "$WORK/art" "FAIL x")" \
  "open-issue skips without a remote"
cd "$WORK"

say "ship: sync, final check, publish"
# ship_branch <name>: a copy of the open demo, pushed to its own origin, on a ship branch
# with the change archived, as ship leaves it after approval.
ship_branch() {
  variant open "$1" "git init -q --bare -b main '$WORK/$1.git' && git remote add origin '$WORK/$1.git' && git push -q origin main"
  git checkout -qb ship-add-greeting-shout
  INPUTS_CHANGE=add-greeting-shout bash "$ROOT/.shared/sh/archive.sh" >/dev/null
}
# on_origin <repo> <command>: commit to origin's main from a clone of it
on_origin() {
  rm -rf "$WORK/clone" && git clone -q "$WORK/$1.git" "$WORK/clone" &&
  (cd "$WORK/clone" && git config user.email t@example.com && git config user.name t && eval "$2")
}
final() { INPUTS_CHANGE=add-greeting-shout INPUTS_TEST_CMD="npm test" bash "$ROOT/.shared/sh/ship-final.sh" "$WORK/art" run-1 main "$@"; }

ship_branch shipclean
on_origin shipclean "echo '# Demo' > README.md && git add README.md && git commit -qm readme && git push -q origin main"
synced=$(bash "$ROOT/.shared/sh/sync-base.sh")
expect "true 1 false" "$(field synced <<<"$synced") $(field behind <<<"$synced") $(field conflicted <<<"$synced")" \
  "sync fetches the base and reports how far behind it is"
expect true "$(ok_if git merge-base --is-ancestor origin/main HEAD)" "sync merges the base into the branch"
expect true "$(ok_if test -f README.md)" "the base's commit is on the branch"
expect true "$(ok_if final true)" "the final check passes on the merged tree"

ship_branch shipconflict
sed -i.bak 's/Hello, /Hi, /' src/greet.mjs && rm src/greet.mjs.bak && git commit -qam "branch: hi"
on_origin shipconflict "sed -i.bak 's/Hello, /Hey, /' src/greet.mjs && rm src/greet.mjs.bak && git commit -qam 'base: hey' && git push -q origin main"
synced=$(bash "$ROOT/.shared/sh/sync-base.sh")
expect true "$(field conflicted <<<"$synced")" "sync reports a conflicted merge"
expect '["src/greet.mjs"]' "$(field files <<<"$synced")" "sync names the conflicted files"
expect false "$(ok_if final true)" "the final check fails while the merge is in progress"
git merge --abort
expect false "$(ok_if final true)" "the final check fails when the merge was given up"

variant open shipnoorigin "git checkout -qb ship-x"
expect false "$(bash "$ROOT/.shared/sh/sync-base.sh" | field synced)" "sync skips without an origin remote"

ship_branch shippublish
rm -f "$GH_LOG"
git checkout -q main
expect false "$(ok_if fakegh env INPUTS_CHANGE=add-greeting-shout bash "$ROOT/.shared/sh/publish-pr.sh" "$WORK/art" main)" \
  "publish refuses to push the base branch"
git checkout -q ship-add-greeting-shout
printf -- '- [ ] 1.3 [operator] Check the greeting on the live site\n' >> openspec/changes/archive/*-add-greeting-shout/tasks.md
git commit -qam "operator task"
printf -- '- `tests: npm test`: failed, then passed when run again\n' > "$WORK/art/flaky.md"
url=$(INPUTS_CHANGE=add-greeting-shout fakegh bash "$ROOT/.shared/sh/publish-pr.sh" "$WORK/art" main)
expect "https://example.test/1" "$url" "publish opens the PR and prints its URL"
expect "$(git rev-parse HEAD)" "$(git ls-remote --heads origin ship-add-greeting-shout | cut -f1)" "publish pushes the branch"
expect true "$(ok_if grep -qF -- "--base main --head ship-add-greeting-shout --title Add shouted greeting" "$GH_LOG")" \
  "publish titles the PR from the proposal and targets the base"
body="$WORK/art/pr-body.md"
expect true "$(ok_if grep -q 'Users want an emphatic greeting' "$body")" "the PR body has the proposal's Why"
expect true "$(ok_if grep -q -- '- \[ \] 1.3 Check the greeting on the live site' "$body")" "the PR body lists the [operator] task"
expect true "$(ok_if grep -q 'npm test`: failed, then passed' "$body")" "the PR body lists the flaky check"
rm -f "$GH_LOG"
FAKE_PR_LIST=https://example.test/1 fakegh env INPUTS_CHANGE=add-greeting-shout bash "$ROOT/.shared/sh/publish-pr.sh" "$WORK/art" main >/dev/null
expect true "$(ok_if grep -q '^gh pr edit https://example.test/1' "$GH_LOG")" "publish updates the PR already open for the branch"
expect false "$(ok_if fakegh env FAKE_PR_VIEW='{"url":"https://example.test/1","state":"OPEN","baseRefName":"develop"}' \
  INPUTS_CHANGE=add-greeting-shout bash "$ROOT/.shared/sh/publish-pr.sh" "$WORK/art" main)" \
  "publish fails when the PR does not read back against the base"
cd "$WORK"

say "setup"
# setup.sh on a blank repository, then again. --skip-plugin keeps it offline: installing
# the pack fetches the published release from GitHub.
setup() { bash "$ROOT/setup.sh" --skip-plugin "$@" >"$WORK/setup.log" 2>&1; }
mkdir -p "$WORK/blank" && cd "$WORK/blank" && git init -q -b main
printf '{ "name": "blank", "scripts": { "test": "node --test" } }\n' > package.json
settings=.archon/packs/Volland.openspec-tg.yaml
expect true "$(ok_if setup)" "setup succeeds on a blank repository"
expect true "$(ok_if test -f openspec/config.yaml -a -f lat.md/lat.md -a -f .mcp.json)" "setup runs openspec init and tg init"
expect true "$(ok_if grep -q 'test_cmd: "npm test"' "$settings")" "setup writes settings with the detected test command"
echo '# edited by hand' >> "$settings"; before=$(cksum < "$settings")
expect true "$(ok_if setup)" "setup succeeds when run again"
expect 3 "$(grep -c 'already done' "$WORK/setup.log")" "a second run skips openspec init, tg init and the settings"
expect "$before" "$(cksum < "$settings")" "a second run keeps the project's settings"
expect true "$(ok_if bash -c "cat '$ROOT/setup.sh' | bash -s -- --skip-plugin --dir '$WORK/blank'")" \
  "setup works piped through bash"
mkdir -p "$WORK/notgit" && cd "$WORK/notgit"
expect false "$(ok_if setup)" "setup refuses a folder that is not a git repository"
expect false "$(ok_if setup --agent cursor)" "setup refuses an unsupported agent"
cd "$WORK"

say "result"
if [ "$failures" -eq 0 ]; then echo "all passed"; else echo "$failures failed"; exit 1; fi
