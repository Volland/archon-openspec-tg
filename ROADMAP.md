# Roadmap

What the pack covers today, and what comes next. Much of this comes from reading
[lril-sdlc-archon](https://github.com/seanrobertwright/lril-sdlc-archon), another Archon
pack, whose changelog records the failures it met in real runs.

## Where the pack sits in the lifecycle

| Stage | Today |
|---|---|
| Set up a project | `setup.sh` |
| Shape an idea into a change | outside Archon (`/opsx:propose`) |
| Build and review | `ship` |
| Check on demand | `check` |
| Bring the branch up to date, open the PR | `ship` (v0.3) |
| After the merge: verify, then remember | `after-merge`, `verify`, `remember` |
| Hard bugs | not yet |
| Learn from finished runs | not yet |

## v0.3: hardening `ship` (done)

- **A script opens the pull request and reads it back.** Before, an agent pushed and ran
  `gh pr create`, and nothing checked the result.
- **Sync with the base before the PR.** Merge `origin/<base>` (never rebase), a fresh
  resolver for conflicts, then one final check of the merged tree.
- **Flaky tests.** A failing test command runs once more; a pass then counts, marked flaky
  in the record and the PR.
- **Time limits.** A limit per check command (`check_timeout_minutes`), a 55-minute budget
  per gate, a `timeout:` on every node that runs checks. A timed-out command is stopped
  with everything it started.
- **`[operator]` tasks.** Tasks only a person can check no longer block the gate; the PR
  lists them and `verify` warns while they are open.
- **The pack tests itself.** `tests/run.sh` lints the workflows: check nodes declare a
  timeout, no prompt pushes or opens a PR, every named script exists.

## Next

### `propose`: shape a change inside Archon
An interactive workflow: interview the user, draft the OpenSpec change (proposal,
design, delta specs with a Purpose of 50+ characters, tasks with `[operator]` where
needed), gate on `openspec validate --strict`, and pause at a `wait: attention` gate
after every round. The change is committed only when the user approves the draft
exactly as shown: the gate records a hash of the draft, and a reply with a comment, or a
draft changed since the gate, is a revision, not an approval.

### `diagnose`: a bug becomes a scenario
Build a feedback loop that reproduces the bug, prove it fails on the unfixed code with
the user's symptom (red), fix, and prove it passes (green) with a regression test that
carries a `verifies::` link to a new or modified scenario. No `[DEBUG-` lines left behind.
The run ends in a change that `ship` or `check` can take further.

### Two review axes
Split `ship`'s reviewer into two fresh, parallel reviewers: the spec axis (every scenario
to the test that asserts its THEN, driven by `tg trace`) and the standards axis (the
diff against the project's coding standards). A script puts both reports side by side,
with no winner across axes.

### `retro`: learn from finished runs
Read a finished run's transcript and artifacts and propose changes to the agent's
environment, most severe first: mechanical mistakes become gate checks, judgement calls
become coding standards. Findings worth keeping go to `lat.md/` through `tg harvest`.

### Smaller items
- Bash only: say in the README that the pack needs a POSIX shell (no native Windows).
- `remember`'s PR: reuse publish-pr's read-back.
