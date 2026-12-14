---
groups:
  - name: Propose
    blurb: Draft, validate, your answer, until you approve the change as shown
    kind: plan
    stages: [propose]
  - name: Check
    blurb: Deterministic gate, no agents
    kind: check
    stages: [check]
  - name: Ship
    blurb: Implement, gate, review, approve, archive, sync, final check, PR
    kind: build
    stages: [ship]
  - name: Diagnose
    blurb: Reproduce a bug (proven red), fix it (proven green), record it as a scenario
    kind: fix
    stages: [diagnose]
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

## propose

```
preflight ─▶ ┌ shape (rounds) ─────────────────────────────┐ ─▶ commit
 (bash)      │ draft ─▶ validate ─▶ review                  │    (bash)
             │ (agent)  (bash)      (you: wait, approval)   │
             └ until a bare approval of the valid draft,    ┘
               unchanged since it was shown
```

1. **preflight** checks the tools, that `openspec/` exists, that the id is kebab-case
   and not already archived. An open change with that id is revised.
2. **shape**, one round per answer, one agent session throughout:
   - **draft** creates the change (`openspec new change`) or revises it, following
     `openspec instructions <artifact>` for the proposal, specs, design and tasks, and
     Typed Graph for the capabilities, decisions and constraints it touches. It returns
     a summary and its open questions, each with a recommended answer.
   - **validate** (a script): a titled proposal with Why and What Changes; at least one
     delta spec; a 50+ character Purpose for a new capability; tasks, with `[operator]`
     only where it starts a task; `openspec validate --strict`. It records a hash of the
     draft.
   - **review** waits for you (approval form). Approve with no comment to accept the
     draft; reject, or approve with text, to revise it.
   The loop ends only when the answer is a bare approval, the draft validated, and its
   hash still matches what you were shown.
3. **commit** checks the hash once more and commits `openspec/changes/<id>/`.

## ship

```
preflight ─▶ brief ─▶ ┌ rounds (≤4) ──────────────────────────────┐ ─▶ approve ─▶ archive ─▶ sync ─▶ [resolve] ─▶ final ─▶ publish
 (bash)     (agent,    │ implement ─▶ gate ─▶ report ─▶ review     │    (you)     (bash)    (bash)   (agent, only   (bash)    (bash)
            read-only) │ (agent)     (bash)  (bash)    (agent, ro)│                                 on conflict)
                       └ until gate.pass and review.verdict=ready ─┘
```

1. **preflight** fails the run before any agent starts if `git`, `node`, `openspec`
   or `tg` is missing, the change folder is missing, or the change does not validate.
2. **brief** (read-only) reads the change and runs `tg context`, `tg search` and
   `tg trace --gaps` on the code it will touch.
3. **rounds**, up to four, each starting fresh:
   - **implement** works through `tasks.md`, ticks tasks, adds the `@tg` links.
   - **gate** (a script) checks: tasks ticked (`[operator]` tasks are listed, not
     failed), `openspec validate --strict`, `tg check`,
     `tg trace <capabilities> --gaps --strict`, `tg drift --since <base>`, tests. It
     prints `{pass, details}` and never fails the run. Each command has a time limit;
     a failing test command runs once more and a pass then is marked `FLAKY`.
   - **report** collects `tg impact`, `tg drift` and `tg review` for the reviewer.
   - **review** (read-only) maps every scenario to its test and every requirement
     to its code, checks the links really hold, and returns `ready` or `changes`.
4. **approve** pauses for a person.
5. **archive** runs `openspec archive --yes` (delta specs merge into
   `openspec/specs/`), `tg check` again, and commits.
6. **sync** merges `origin/<base>` into the branch (never a rebase), so the PR opens
   against the base it will land on. No origin: nothing to sync. A base origin does
   not have falls back to origin's default branch.
7. **resolve** (only on a conflict, fresh context) settles the conflicts keeping both
   sides' intent and commits the merge, or aborts it, which cancels the run.
8. **final** (a script) is the one check of the final tree: `verify.sh` on this change
   (specs, archived tasks, links, trace, drift, tests), and the branch must contain
   `origin/<base>`. It fails the run with the `archon workflow resume` command to use.
9. **publish** (a script) builds the title and body from the archived proposal (its
   "Why", the `[operator]` tasks, flaky checks, `tg review`), pushes, opens the PR or
   updates the open one, and reads it back.

## diagnose

```
preflight ─▶ reproduce ─▶ red ─▶ fix ─────────────▶ green ─▶ gate
 (bash)      (agent)     (bash)  (agent, resumes    (bash)   (bash)
                │                 reproduce)          │
                └▶ no-loop (cancel)  └▶ not-fixed (cancel)
```

1. **preflight** checks the tools, the change id and a clean checkout, and records the
   start commit.
2. **reproduce** builds one command that fails on the bug and names the symptom string
   its output shows. It may add files but not change existing ones. No loop: the run is
   cancelled.
3. **red** (a script) runs the command: it must fail, show the symptom, and run against
   files unchanged since the start.
4. **fix** continues reproduce's session: hypotheses against the loop (`[DEBUG-n]`
   logging), the fix, the OpenSpec change (proposal with the root cause, a scenario for
   the correct behaviour, tasks ticked), a regression test with `@tg: verifies::`, and a
   commit.
5. **green** (a script): committed and clean, no `[DEBUG-` line added, the loop passes,
   the regression test passes, is linked, and fails with the fix reverted (existing
   files put back as at the start, the test kept). The checkout is then restored.
6. **gate** is ship's gate on the fix change; the run returns it.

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
