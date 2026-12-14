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
---

# How openspec-tg works

Three layers, each doing one job:

- **OpenSpec** says what to build: `openspec/changes/<id>/` holds the proposal, the
  delta specs (requirements with scenarios) and the tasks.
- **Typed Graph** says where that intent lives in the code: `implements::` edges from
  code to requirements, `verifies::` edges from tests to scenarios, and drift when code
  changes without its intent.
- **Archon** runs the process and keeps the record.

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

## Why the gate uses tg

Tests can pass while a scenario has no test, or while a test proves something else.
`tg trace --gaps --strict` fails when a requirement has no `implements::` edge or a
scenario has no `verifies::` edge; `tg check` fails when an edge points at a
requirement that does not exist. Links resolve against the open change's delta spec
before archive and against `openspec/specs/` after it.
