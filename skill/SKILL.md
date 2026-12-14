---
name: openspec-tg
description: Set up a project for, ship, check, verify or remember an OpenSpec change with the Volland/openspec-tg Archon pack. Use when the user asks to implement, ship or check an OpenSpec change ("ship change add-dark-mode", "is change X done?", "run openspec-tg") after its proposal is agreed, or after a merge to verify the specs and record the change's intent in lat.md ("did the merge leave the specs healthy?", "remember change X"), or to set a repository up for it ("set up openspec-tg here").
---

# openspec-tg

Archon runs an agreed OpenSpec change to a reviewed pull request. Typed Graph (`tg`)
proves every requirement is implemented and every scenario verified.

## Set up a project

When the project has no `openspec/` folder, no `lat.md/` (or `tg.md/`) folder, or no
`.archon/packs/Volland.openspec-tg.yaml`, set it up first. Ask the user before you run
it: it can install npm packages globally and writes files into the repository.

```bash
curl -fsSL https://raw.githubusercontent.com/Volland/archon-openspec-tg/main/setup.sh | bash
# options: --agent claude,codex   --version <tag>   --no-install   --dir <repo>
```

It checks git, Node 22.12+, archon and gh, and installs the OpenSpec and tg CLIs when
they are missing. Then it runs `openspec init` and `tg init --spec openspec`, installs
the pack and this skill, and writes the settings with the detected test command. It
skips every step that is already done and commits nothing. Show the user what it wrote
(`git status`), and set `test_cmd` in the settings file if it reports none. Commit only
when they agree.

## Before running

1. The change exists: `openspec/changes/<id>/` with `proposal.md`, `tasks.md` and
   delta specs. If not, shape it first: run the `propose` workflow
   (`archon workflow run Volland/openspec-tg:propose --input change=<id> "<the idea>"`)
   and relay each round to the user, or write it with `/opsx:propose <id>`. Do not
   start `ship` on a proposal the user has not agreed. When relaying a propose round,
   answer only with the user's words: a bare approval commits the draft as shown.
2. `openspec validate <id> --strict` passes.
3. The project has `tg init --spec openspec` (a `lat.md/` or `tg.md/` folder and
   `.mcp.json` with a `tg` server).

## Check a change (no agents, no cost)

```bash
archon workflow run Volland/openspec-tg:check --input change=<id> "check <id>"
```

Completes with `pass` true or false and lists each failing check: open tasks,
`openspec validate`, `tg check` (broken links), `tg trace --gaps --strict`
(unimplemented or unverified requirements), `tg drift`, tests.

## Ship a change

```bash
archon workflow run Volland/openspec-tg:ship --input change=<id> --detach "ship <id>"
archon workflow wait <run-id>          # returns at the approval gate or the end
```

The run implements in up to 4 rounds, each gated by the same checks as `check`
and reviewed against the scenarios. It then pauses for approval. Show the user
the last review and `graph-report.md` from the run's artifacts, and answer only
with their decision:

```bash
archon workflow attention              # prints the open approval and its exact answer commands
archon workflow answer --ref <run-id>:<occurrence> --choose approve   # or: --choose reject --text "why"
```

On approve the change is archived into `openspec/specs/`, the branch is merged with its
base, the final tree is checked once more, and a script opens the pull request.

A task only a person can check is written `- [ ] 1.3 [operator] <task>` in `tasks.md`.
The gate lists it instead of failing, and the PR shows it under "Left to the operator".
Tick it once the user has checked it.

## Hard bugs

For a bug that needs investigating, run `diagnose` with a fix change id and the symptom
in the user's words:

```bash
archon workflow run Volland/openspec-tg:diagnose --input change=fix-<what> "<the symptom>"
```

It reproduces the bug before any fix (a script proves the loop fails with the symptom),
and proves the fix afterwards: the regression test must fail with the fix reverted. Its
result is ship's gate on the fix change; ship that change as usual.

## After the pull request merges

On a checkout of the merged branch:

```bash
archon workflow run Volland/openspec-tg:after-merge "after merge"
```

It runs `verify`, then `remember` for each change the merge landed when verify passed.
Each can run on its own:

- `verify` (no agents, no cost): `openspec validate --specs --strict` and `--archived`,
  no merged change still open, `tg check` / `validate` / `ontology check`,
  `tg trace --gaps --strict` on the merged capabilities, every requirement documented in
  `lat.md` (a warning unless `docs_required: true`), `tg drift`, tests. Writes
  `spec-report.md` to the run's artifacts and, on failure, opens an issue.
  It detects the merged changes from `HEAD~1`; pass `--input since=<commit>` or
  `--input change=<id>,<id>` when that is wrong.
- `remember --input change=<id>`: an agent records the change in `lat.md/` (a doc per
  capability with a section per requirement, the Change, decisions, constraints, code
  links to decisions) in up to 3 gated rounds, then opens a docs-only pull request.
  Review that pull request with the user like any other; it never sets `decided_by`, so
  every decision stays `proposed` until a person decides it.

When `verify` warns `undocumented in lat.md`, offer `remember` for that change.

## Links the gate checks

- Code: `// @tg: implements:: [[openspec:<capability>#<Requirement>]]` above the
  function, class or file that realises the requirement.
- Tests: `// @tg: verifies:: [[openspec:<capability>#<Requirement>#<Scenario>]]`
  directly above the test.
- Names must match the delta spec exactly; a renamed requirement breaks the links.

## Settings

Per project, in `.archon/packs/Volland.openspec-tg.yaml`:

```yaml
settings:
  test_cmd: "pnpm test"   # default: npm test; "none" skips the tests
  base: develop           # default: main
  verify_scope: all       # default: change
  docs_required: true     # default: false
  open_issue: false       # default: true
  check_timeout_minutes: "45"   # default: 20
```
