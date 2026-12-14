---
groups:
  - name: Check
    blurb: Deterministic gate, no agents
    kind: check
    stages: [check]
  - name: Ship
    blurb: Implement, gate, review, approve, archive, PR
    kind: build
    stages: [ship]
  - name: After merge
    blurb: Verify the merged specs, then record each change's intent in lat.md
    kind: memory
    stages: [after-merge, verify, remember]
---

# How openspec-tg works

Three layers, each doing one job:

- **OpenSpec** says what to build: `openspec/changes/<id>/` holds the proposal, the
  delta specs (requirements with scenarios) and the tasks.
- **Typed Graph** says where that intent lives in the code: `implements::` edges from
  code to requirements, `verifies::` edges from tests to scenarios, and drift when code
  changes without its intent.
- **Archon** runs the process and keeps the record.

Before merge, `ship` and `check` prove the code matches the change. After merge,
`verify` proves the specs on the merged commit are still healthy and `remember` writes
the change's intent into `lat.md/` (the spec memory later agents read), both started by
`after-merge`.

## ship

```
preflight ─▶ brief ─▶ ┌ rounds (≤4) ──────────────────────────────┐ ─▶ approve ─▶ archive ─▶ pr
 (bash)     (agent,    │ implement ─▶ gate ─▶ report ─▶ review     │    (you)     (bash)    (agent)
            read-only) │ (agent)     (bash)  (bash)    (agent, ro)│
                       └ until gate.pass and review.verdict=ready ─┘
```

1. **preflight** fails the run before any agent starts if `git`, `node`, `openspec`
   or `tg` is missing, the change folder is missing, or the change does not validate.
2. **brief** (read-only) reads the change and runs `tg context`, `tg search` and
   `tg trace --gaps` on the code it will touch.
3. **rounds**, up to four, each starting fresh:
   - **implement** works through `tasks.md`, ticks tasks, adds the `@tg` links.
   - **gate** (a script) checks: tasks ticked, `openspec validate --strict`,
     `tg check`, `tg trace <capabilities> --gaps --strict`, `tg drift --since <base>`,
     tests. It prints `{pass, details}` and never fails the run.
   - **report** collects `tg impact`, `tg drift` and `tg review` for the reviewer.
   - **review** (read-only) maps every scenario to its test and every requirement
     to its code, checks the links really hold, and returns `ready` or `changes`.
4. **approve** pauses for a person.
5. **archive** runs `openspec archive --yes` (delta specs merge into
   `openspec/specs/`), `tg check` again, and commits.
6. **pr** pushes and opens the pull request with `tg review` in its body.

## check

The gate and the report on their own: no agents, no worktree, no changes to the
checkout. Completes with `pass` true or false.

## after-merge

```
verify ─▶ remember × each merged change (one at a time, only when verify passed)
(child)    (child run, own worktree and docs PR)
```

Bind it to whatever reports a merge, for example the sdlc merge queue's `merged`
outcome (README, "Run it after every merge").

## verify

No agents, no worktree, no changes to the checkout. Completes with `pass` true or false.

1. **detect** finds the changes the merge landed: each new
   `openspec/changes/archive/<date>-<id>/` between `since` (default `HEAD~1`) and
   `HEAD`, or the `change` input, and the capabilities under their `specs/`.
2. **gate** (a script) checks the whole project's spec health, then what the merge landed:
   - `openspec validate --specs --strict`: every current spec is well formed (a new
     capability needs a real `## Purpose` in its delta spec)
   - `openspec validate --archived`: every archived change finished its tasks
   - no merged change is still open under `openspec/changes/<id>/`
   - `tg check`, `tg validate`, `tg ontology check`
   - `tg trace <capabilities> --gaps --strict`: every requirement implemented and verified
   - documented: every requirement has a `lat.md` section citing it. A warning by
     default; a failure with `docs_required: true`
   - `tg drift --since <before the merge>`, then the tests (`test_cmd: none` skips them)

   `verify_scope: all` traces every capability in `openspec/specs/` instead.
3. **report** writes `spec-report.md`: implemented / verified / documented counts per
   capability, `tg review` of the merge, and the tg schema as SHACL (`spec-schema.ttl`).
4. **issue**, when the gate failed and `open_issue` is on, opens an issue with the
   details and the report. Without `gh`, a login or a remote it prints why and skips.

## remember

```
locate ─▶ ┌ memory (≤3) ─────────────┐ ─▶ pr
 (bash)   │ record ─▶ gate           │    (bash)
          │ (agent)  (bash)          │
          └ until gate.pass ─────────┘
```

1. **locate** finds the change, open or archived, its capabilities, proposal and
   design, indexes past agent sessions (`tg sessions index`, best effort) and writes
   `tg harvest`'s candidate decisions since the change began to `harvest.md`.
2. **record** (agent) writes, with `tg record` and plain edits to `lat.md/`: a doc per
   capability (`openspec: [<capability>]` frontmatter, a section per requirement citing
   `[[openspec:<capability>#<Requirement>]]`) and its index entry; the Change; the
   decisions from design.md and the harvest, each `changed_by::` the Change; constraints
   on requirements; and `// @tg: implements:: [[decisions#<title>]]` above the code that
   realises a decision. It never writes `decided_by` (only people decide).
3. **gate** (a script): `tg check`, `tg validate`, `tg ontology check`, `tg sync` has
   nothing to write, every requirement of the change's capabilities documented, no
   `decided_by` added since locate, and `lat.md/` names the change id. Three failed
   rounds fail the run.
4. **pr** commits what is left, pushes the run's branch and opens a docs-only pull
   request with `tg review` in its body.

## Why the gate uses tg

Tests can pass while a scenario has no test, or while a test proves something else.
`tg trace --gaps --strict` fails when a requirement has no `implements::` edge or a
scenario has no `verifies::` edge; `tg check` fails when an edge points at a
requirement that does not exist. Links resolve against the open change's delta spec
before archive and against `openspec/specs/` after it.
