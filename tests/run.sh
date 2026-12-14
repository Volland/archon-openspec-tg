#!/usr/bin/env bash
# End-to-end tests for the pack. Needs git, node, openspec, tg and archon on PATH
# (or ARCHON set to the command that runs archon).
#
#   tests/run.sh
#
# 1. Builds a demo repo with OpenSpec + tg and one implemented, linked change.
# 2. Runs the pack's fixtures against it (AI steps stubbed, scripts real).
# 3. Runs the gate directly on two broken variants and expects it to fail:
#    a test without its verifies:: link, and a link to a requirement that does not exist.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCHON="${ARCHON:-archon}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export ARCHON_TELEMETRY_DISABLED=1

say() { printf '\n== %s\n' "$*"; }

make_demo() {
  local d="$1"
  mkdir -p "$d" && cd "$d"
  git init -q -b main
  git config user.email test@example.com && git config user.name test
  printf '{ "name": "demo", "version": "1.0.0", "scripts": { "test": "node --test" } }\n' > package.json
  openspec init --tools claude >/dev/null
  tg init --agent claude --spec openspec --yes --no-update-check >/dev/null
  local c=openspec/changes/add-greeting-shout
  mkdir -p "$c/specs/greeting" src test
  cat > "$c/proposal.md" <<'EOF'
# Add shouted greeting

## Why
Users want an emphatic greeting when they call greet with shout set to true.

## What Changes
- Add a shout option to greet.
EOF
  cat > "$c/specs/greeting/spec.md" <<'EOF'
## ADDED Requirements

### Requirement: Shouted greeting
The system SHALL return the greeting in upper case when shout is requested.

#### Scenario: Shout a name
- **WHEN** greet is called with name "Ada" and shout true
- **THEN** it returns "HELLO, ADA"
EOF
  printf '## 1. Implementation\n- [x] 1.1 Add shout option\n- [x] 1.2 Test the shout scenario\n' > "$c/tasks.md"
  cat > src/greet.mjs <<'EOF'
// @tg: implements:: [[openspec:greeting#Shouted greeting]]
export function greet(name, shout = false) {
  const s = `Hello, ${name}`;
  return shout ? s.toUpperCase() : s;
}
EOF
  cat > test/greet.test.mjs <<'EOF'
import { test } from 'node:test';
import assert from 'node:assert';
import { greet } from '../src/greet.mjs';
// @tg: verifies:: [[openspec:greeting#Shouted greeting#Shout a name]]
test('shout a name', () => { assert.equal(greet('Ada', true), 'HELLO, ADA'); });
EOF
  git add -A && git commit -qm demo
}

gate_pass() {  # prints true or false
  INPUTS_CHANGE=add-greeting-shout INPUTS_BASE=main INPUTS_TEST_CMD="npm test" \
    bash "$ROOT/.shared/sh/gate.sh" "$WORK/art" \
    | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(JSON.parse(s).pass))'
}

failures=0
expect() {  # expect <want> <got> <label>
  if [ "$1" = "$2" ]; then echo "ok   $3"; else echo "FAIL $3 (want $1, got $2)"; failures=$((failures+1)); fi
}

say "validate"
make_demo "$WORK/demo"; cd "$WORK"
$ARCHON validate workflows --workflow-source "$ROOT" --cwd "$WORK/demo"

say "fixtures"
# workflow test reads packs from the project, so install the pack the way
# `archon plugin copy` would: as a project pack at .archon/workflows/openspec-tg/.
mkdir -p "$WORK/demo/.archon/workflows/openspec-tg"
(cd "$ROOT" && git ls-files -co --exclude-standard | grep -v '^tests/' \
  | tar -cf - -T -) | tar -xf - -C "$WORK/demo/.archon/workflows/openspec-tg"
(cd "$WORK/demo" && git add -A && git commit -qm "pack under test")
$ARCHON workflow test openspec-tg --cwd "$WORK/demo"

say "gate"
variant() {  # variant <name> <command run inside the copy>
  rm -rf "$WORK/$1"; cp -r "$WORK/demo" "$WORK/$1"; cd "$WORK/$1"; eval "$2"; find . -name '*.bak' -delete
}
cd "$WORK/demo"
expect true "$(gate_pass)" "gate passes on the complete change"

variant unverified "sed -i.bak '/verifies::/d' test/greet.test.mjs"
expect false "$(gate_pass)" "gate fails when a scenario has no verifies:: link"

variant badlink "sed -i.bak '1s/.*/\\/\\/ @tg: implements:: [[openspec:greeting#No such requirement]]/' src/greet.mjs"
expect false "$(gate_pass)" "gate fails on a link to a missing requirement"

variant opentask "sed -i.bak 's/- \\[x\\] 1.2/- [ ] 1.2/' openspec/changes/add-greeting-shout/tasks.md"
expect false "$(gate_pass)" "gate fails with an open task"
cd "$WORK"

say "result"
if [ "$failures" -eq 0 ]; then echo "all passed"; else echo "$failures failed"; exit 1; fi
