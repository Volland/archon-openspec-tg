#!/usr/bin/env bash
# Demo-repo builders shared by tests/run.sh. Source it.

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
## Purpose
Greet people by name, plainly or emphatically, so every caller gets a friendly reply.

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

# merge_demo: in the current demo repo, archive the change on a branch and merge it
# into main with a merge commit, the way a pull request lands. HEAD~1 is then main
# before the merge.
merge_demo() {
  git checkout -qb ship-add-greeting-shout
  openspec archive add-greeting-shout --yes >/dev/null
  git add -A && git commit -qm "openspec: archive add-greeting-shout"
  git checkout -q main
  git merge -q --no-ff ship-add-greeting-shout -m "Merge add-greeting-shout"
}

# install_pack <demo> [path...]: install the pack under test the way `archon plugin copy`
# would, as a project pack at .archon/workflows/openspec-tg/, and commit it. The paths
# (pack-relative) are left out: a fixture that needs another state of the demo repo.
install_pack() {
  local demo="$1"; shift
  local dest="$demo/.archon/workflows/openspec-tg" p
  mkdir -p "$dest"
  (cd "$ROOT" && git ls-files -co --exclude-standard | grep -v '^tests/' \
    | tar -cf - -T -) | tar -xf - -C "$dest"
  for p in "$@"; do rm -f "$dest/$p"; done
  (cd "$demo" && git add -A && git commit -qm "pack under test")
}

# document_demo: what the remember workflow's record agent writes for the merged change,
# done by hand, then committed: the capability doc, its index entry, the Change, one
# Decision and the code's link to it.
document_demo() {
  cat > lat.md/greeting.md <<'EOF2'
---
openspec: [greeting]
---

# Greeting

How the project greets people by name, and when it shouts.

## Shouted greeting

`greet(name, true)` upper-cases the whole greeting, so callers get an emphatic reply
without formatting it themselves. See [[openspec:greeting#Shouted greeting]].
EOF2
  printf -- '- [[greeting]] — how the project greets people, plainly or shouted\n' >> lat.md/lat.md
  tg record Change --title "Add shouted greeting" \
    --summary "OpenSpec change add-greeting-shout: greet can shout the greeting in upper case." \
    --body $'### Why\n\nUsers want an emphatic greeting when they call greet with shout set to true.\n\n### What changes\n\nAdds a shout option to greet.' \
    --write >/dev/null
  tg record Decision --title "Shout by upper-casing the whole greeting" \
    --summary "Shouting upper-cases the finished greeting rather than only the name." \
    --body $'### Context\n\nThe greeting is built once; upper-casing at the end keeps one code path for both forms.' \
    --edge "changed_by:: [[changes#Add shouted greeting]]" --write >/dev/null
  { echo '// @tg: implements:: [[decisions#Shout by upper-casing the whole greeting]]'; cat src/greet.mjs; } > src/greet.mjs.new
  mv src/greet.mjs.new src/greet.mjs
  tg sync --write >/dev/null
  git add -A && git commit -qm "tg: remember add-greeting-shout"
}
