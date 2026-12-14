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
# 4. Runs setup.sh on a blank repository, twice.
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
expect() {  # expect <want> <got> <label>
  if [ "$1" = "$2" ]; then echo "ok   $3"; else echo "FAIL $3 (want $1, got $2)"; failures=$((failures+1)); fi
}
# variant <from> <name> <command run inside the copy>: a broken copy of a demo state.
# Leave the edit uncommitted: verify reads the merge as HEAD~1..HEAD.
variant() {
  rm -rf "$WORK/$2"; cp -r "$WORK/$1" "$WORK/$2"; cd "$WORK/$2"; eval "$3"; find . -name '*.bak' -delete
}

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
  "pr create"|"issue create") echo "gh $*" >> "$GH_LOG"; echo "https://example.test/1" ;;
  *) exit 1 ;;
esac
GH
chmod +x "$WORK/fakebin/gh"
export GH_LOG="$WORK/gh.log"
fakegh() { PATH="$WORK/fakebin:$PATH" "$@"; }
ok_if() { if "$@" >/dev/null 2>&1; then echo true; else echo false; fi; }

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
