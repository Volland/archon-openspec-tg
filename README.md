# openspec-tg: an Archon pack for OpenSpec + Typed Graph

Ship [OpenSpec](https://github.com/Fission-AI/OpenSpec) changes to reviewed pull
requests with [Archon](https://archon.diy), while [Typed Graph](https://typedgraph.org)
(`tg`) proves that every requirement is implemented and every scenario is verified.

Tests can pass while a scenario has no test. This pack's gate cannot: it fails when a
requirement has no `implements::` link in the code, when a scenario has no
`verifies::` link on a test, or when a link points at a requirement that does not exist.
After the merge, `verify` checks the specs again on the merged commit and `remember`
writes the change's intent (why, what was decided, what it constrains) into the Typed
Graph docs, so the next agent that touches the code finds it.

| Entrypoint | What it does | Agents |
|---|---|---|
| `Volland/openspec-tg:propose` | Shape an idea into an OpenSpec change with you: draft → validate → your answer, round by round. Commits only a draft you approved with no comment, unchanged since you saw it | Claude or Codex |
| `Volland/openspec-tg:check` | Gate + graph report for one change. Completes with pass true or false | none |
| `Volland/openspec-tg:ship` | Implement → gate → review (≤4 rounds) → your approval → `openspec archive` → merge the base → final check → PR (opened by a script, read back) | Claude or Codex |
| `Volland/openspec-tg:diagnose` | A hard bug: a feedback loop proven red → the fix → proven green (the regression test must fail with the fix reverted) → an OpenSpec scenario with a linked test → ship's gate | Claude or Codex |
| `Volland/openspec-tg:verify` | After a merge: spec health on the merged commit + spec report; opens an issue when it fails. Completes with pass true or false | none |
| `Volland/openspec-tg:remember` | Spec memory: records a change's intent in `lat.md/` (capability docs, Change, decisions, constraints), gated by tg (≤3 rounds) → docs PR | Claude or Codex |
| `Volland/openspec-tg:after-merge` | `verify`, then `remember` for each change the merge landed when verify passed | Claude or Codex |

How the stages fit together: [how-it-works.md](how-it-works.md). Longer articles, with diagrams: the site in [docs/](docs/index.html) (served by GitHub Pages from `/docs`).

## Requirements

- Archon 0.19.0 or later with a provider (`archon setup`)
- Node 22.12+, `git`, and `gh` logged in (for the PR step)
- OpenSpec and Typed Graph CLIs: `npm install -g @fission-ai/openspec@latest @typedgraph/cli`

## Set up a project

In the repository, one command:

```bash
curl -fsSL https://raw.githubusercontent.com/Volland/archon-openspec-tg/main/setup.sh | bash
```

`setup.sh` is safe to run again: each step checks first and skips what is already done.
It commits nothing.

1. Checks git, Node 22.12+, archon and gh, and installs the `openspec` and `tg` CLIs with
   npm when they are missing.
2. Runs `openspec init` and `tg init --spec openspec` (links, MCP, skills, the
   `lat.md/` docs folder), unless the project has them.
3. Installs the pack at the latest release (`archon plugin add`, or `plugin update` from
   an older version) and adds its skill to `.claude/skills/` and `.agents/skills/`.
4. Writes `.archon/packs/Volland.openspec-tg.yaml` with the detected test command
   (pnpm, yarn, bun, npm, cargo, go, pytest or make) and base branch.
5. Checks the result with `tg check` and `archon workflow list`.

It always installs the latest release, so this command never goes stale. To pin one,
pass a tag from [Releases](https://github.com/Volland/archon-openspec-tg/releases):
`… | bash -s -- --version <tag>`. To update later, run it again.

Options: `--agent claude,codex`, `--version <tag>` (default: the latest release),
`--no-install` (fail rather than npm-install a missing CLI), `--skip-plugin`,
`--dir <repo>`. From a clone: `bash setup.sh --help`.

By hand, the same steps:

```bash
npm install -g @fission-ai/openspec@latest @typedgraph/cli
archon plugin add Volland/archon-openspec-tg@<tag>   # a tag from Releases, e.g. the latest
archon skill add --pack Volland/archon-openspec-tg   # teaches your coding agent the pack
openspec init --tools claude
tg init --agent claude --spec openspec       # links, MCP (.mcp.json), skills, OpenSpec rules
```

Settings, in `.archon/packs/Volland.openspec-tg.yaml` (setup writes the first two):

```yaml
settings:
  test_cmd: "pnpm test"   # default: npm test; "none" skips the tests
  base: develop           # default: main
  verify_scope: all       # default: change (what the merge landed); all: every capability
  docs_required: true     # default: false (verify only warns of undocumented requirements)
  open_issue: false       # default: true (verify opens an issue when it fails)
  check_timeout_minutes: "45"   # default: 20; the limit on one check command
```

### Tasks only a person can check

Some tasks no agent can finish: "check the greeting on the live site". Mark them in
`tasks.md` with `[operator]` after the number:

```markdown
- [ ] 1.3 [operator] Check the greeting on the live site
```

The gate lists them (`OPERATOR …`) instead of failing on them, and the pull request
carries them under "Left to the operator". Check each one and tick it in the archived
`tasks.md` before or after the merge. `verify` warns while any is still open; every
other open task still fails it.

### Time limits and flaky tests

Every check command runs under a limit (`check_timeout_minutes`, default 20). A command
past it is stopped with everything it started, recorded as timed out and not run again.
A whole gate has 55 minutes, under the one-hour timeout its node declares, so it always
returns a verdict. The record in the run's artifacts (`gate.log`, `verify.log`) names
the command that is running while a gate is still going.

A test command that fails runs once more. If it then passes it counts, marked `FLAKY`
in the gate's details and listed in `flaky.md` and the pull request, so a reviewer can
tell a known flake from one the change introduced.

## Use

```bash
# 1. Shape the change with propose, answering each round (or /opsx:propose in your agent):
archon workflow run Volland/openspec-tg:propose --input change=add-dark-mode \
  "Let users switch the UI to a dark theme"
archon workflow attention        # read the round; approve with no comment to commit it
# 2. Check it at any time, for free:
archon workflow run Volland/openspec-tg:check --input change=add-dark-mode "check"
# 3. Ship it:
archon workflow run Volland/openspec-tg:ship --input change=add-dark-mode "ship"
archon workflow attention        # answer the approval when it pauses
#    A hard bug instead: reproduce, prove, fix, prove, then ship the fix change
archon workflow run Volland/openspec-tg:diagnose --input change=fix-double-charge \
  "Checkout charges the card twice when the gateway times out"
# 4. After the pull request merges, on the merged main:
archon workflow run Volland/openspec-tg:after-merge "after merge"
#    or each step on its own:
archon workflow run Volland/openspec-tg:verify "verify"
archon workflow run Volland/openspec-tg:remember --input change=add-dark-mode "remember"
```

`propose` pauses after every round with the draft's summary, its open questions (each
with a recommended answer) and the validation. Reject, or approve with a comment, and
your text is the next round's instruction ("yes" takes the recommendations). Approve
with no comment and the change is committed exactly as shown: a draft that does not
validate, or that changed after you saw it, is never committed. The full draft is in
`openspec/changes/<id>/` in the run's worktree.

`verify` finds the changes the merge landed by the new
`openspec/changes/archive/<date>-<id>/` folders between `HEAD~1` and `HEAD`. Pass
`--input since=<commit before the merge>` when the merge is not the last commit, or
`--input change=<id>,<id>` to name them. Run it in a checkout of the merged branch.

A new capability needs a real `## Purpose` (50 characters or more) in its delta spec:
`openspec archive` otherwise writes a placeholder, and `verify`'s
`openspec validate --specs --strict` fails on it.

## Run it after every merge

Archon starts a workflow when another run ends through a trigger file in
`ARCHON_HOME/triggers/`. To run `after-merge` whenever the sdlc pack's merge queue
merges a pull request (its run ends with outcome `merged`), write this file outside the
triggers folder, fill in the host, user and checkout, and add it:

```json
{
  "version": 1,
  "sourceInstanceId": "openspec-after-merge",
  "binding": {
    "bindingId": "openspec-after-merge",
    "bindingRevision": null,
    "hostId": "<archon host id>",
    "runAsUserId": "<archon user id>",
    "resource": "openspec-after-merge",
    "overlap": "queue",
    "launch": {
      "cwd": "/path/to/your/repo",
      "workflowName": "Volland/openspec-tg:after-merge",
      "inputs": {},
      "isolation": { "kind": "default" }
    }
  },
  "on": { "runEnded": { "workflowName": "archon-merge-queue", "outcome": "merged" } }
}
```

```bash
archon trigger add openspec-after-merge.json
archon trigger check                       # validates it against the workflow it starts
archon trigger remove openspec-after-merge # turns it off
```

`verify` runs in the launch checkout as it stands, so `cwd` must be a clone that is on
the base branch and up to date when the merge queue ends (pull it in your deploy hook, or
run after-merge from CI on `main` instead: `archon workflow run
Volland/openspec-tg:after-merge "after merge"`). Any other merge source works the same
way: run `after-merge` on the merged commit. Registering the file starts runs on every
merge; `remember` opens one docs pull request per merged change.

## The links the gate checks

```js
// @tg: implements:: [[openspec:<capability>#<Requirement>]]
export function greet(name, shout = false) { /* … */ }

// @tg: verifies:: [[openspec:<capability>#<Requirement>#<Scenario>]]
test('shout a name', () => { /* … */ });
```

Links resolve against the open change's delta spec before archive and against
`openspec/specs/` after it. `tg init --spec openspec` adds tasks for them to every new
`tasks.md`.

## Change it for one project

```bash
archon plugin copy Volland/archon-openspec-tg   # becomes .archon/workflows/openspec-tg/, yours to edit
```

## Roadmap

[ROADMAP.md](ROADMAP.md): what v0.3 hardened, and what comes next (`propose`,
`diagnose`, two review axes, `retro`).

## Develop

```bash
tests/run.sh          # builds demo repos (open, merged, documented), validates, runs every
                      # fixture, tests the gates, the gh steps and setup.sh
ARCHON="bun <Archon>/packages/cli/src/cli.ts" tests/run.sh   # against Archon from source
archon workflow run ship --workflow-source . --cwd ~/some/repo --input change=<id> "try"
```

## License

MIT
