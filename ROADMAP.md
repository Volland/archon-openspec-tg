# Roadmap

What the pack covers today, and what comes next. Much of this comes from reading
[lril-sdlc-archon](https://github.com/seanrobertwright/lril-sdlc-archon), another Archon
pack, whose changelog records the failures it met in real runs.

## Where the pack sits in the lifecycle

| Stage | Today |
|---|---|
| Set up a project | `setup.sh` |
| Shape an idea into a change | `propose` (v0.4) |
| Build and review | `ship` |
| Check on demand | `check` |
| Bring the branch up to date, open the PR | `ship` (v0.3) |
| After the merge: verify, then remember | `after-merge`, `verify`, `remember` |
| Hard bugs | `diagnose` (v0.5) |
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

## v0.4: `propose` (done)

Shape a change inside Archon: an agent drafts the OpenSpec change round by round
(following `openspec instructions` and Typed Graph), a script validates it (strict
validation, a 50+ character Purpose for a new capability, `[operator]` placement) and
records a hash of the draft, and the run waits for the person. Only a bare approval of a
valid draft, unchanged since it was shown, ends the loop; the commit checks the hash
again. A reply with a comment, a rejection, or an edit after the gate is a revision.

## v0.5: `diagnose` (done)

A bug becomes a scenario. An agent builds a feedback loop; a script proves it fails on
the unfixed code with the symptom (red). The same session fixes the cause and records
the correct behaviour as a scenario with a linked regression test. A script proves the
fix (green): committed, no `[DEBUG-` lines, the loop passes, and the regression test
fails with the fix reverted, so a test that passes either way is refused. The run ends
with ship's gate on the fix change.

## Next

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
