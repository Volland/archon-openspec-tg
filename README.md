# openspec-tg: an Archon pack for OpenSpec + Typed Graph

Ship [OpenSpec](https://github.com/Fission-AI/OpenSpec) changes to reviewed pull
requests with [Archon](https://archon.diy), while [Typed Graph](https://typedgraph.org)
(`tg`) proves that every requirement is implemented and every scenario is verified.

Tests can pass while a scenario has no test. This pack's gate cannot: it fails when a
requirement has no `implements::` link in the code, when a scenario has no
`verifies::` link on a test, or when a link points at a requirement that does not exist.

| Entrypoint | What it does | Agents |
|---|---|---|
| `Volland/openspec-tg:check` | Gate + graph report for one change. Completes with pass true or false | none |
| `Volland/openspec-tg:ship` | Implement → gate → review (≤4 rounds) → your approval → `openspec archive` → PR | Claude or Codex |

How the stages fit together: [how-it-works.md](how-it-works.md).

## Requirements

- Archon 0.19.0 or later with a provider (`archon setup`)
- Node 22.12+, `git`, and `gh` logged in (for the PR step)
- OpenSpec and Typed Graph CLIs: `npm install -g @fission-ai/openspec@latest @typedgraph/cli`

## Install

```bash
archon plugin add Volland/archon-openspec-tg@v0.1.0
archon skill add --pack Volland/archon-openspec-tg   # optional: teaches your coding agent to use it
```

In each repository:

```bash
openspec init --tools claude
tg init --agent claude --spec openspec       # links, MCP (.mcp.json), skills, OpenSpec rules
```

Optional settings, in `.archon/packs/Volland.openspec-tg.yaml`:

```yaml
settings:
  test_cmd: "pnpm test"   # default: npm test
  base: develop           # default: main
```

## Use

```bash
# 1. In your agent session, write and agree the change:
#      /opsx:propose add-dark-mode
# 2. Check it at any time, for free:
archon workflow run Volland/openspec-tg:check --input change=add-dark-mode "check"
# 3. Ship it:
archon workflow run Volland/openspec-tg:ship --input change=add-dark-mode "ship"
archon workflow attention        # answer the approval when it pauses
```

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

## Develop

```bash
tests/run.sh          # builds a demo repo, validates, runs the fixtures, tests the gate
archon workflow run ship --workflow-source . --cwd ~/some/repo --input change=<id> "try"
```

## License

MIT
