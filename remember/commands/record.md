Record the intent behind OpenSpec change "$locate.output.change" in this project's
Typed Graph docs (lat.md/). Edit only lat.md/ and `@tg` comment lines in code.

The change: $locate.output.dir
- proposal: $locate.output.proposal
- design (empty when there is none): $locate.output.design
- capabilities: $locate.output.capabilities
- candidate decisions and constraints from past agent sessions: $locate.output.harvest

Previous round's gate result (empty on the first round). Fix every FAIL first:
$LOOP_PREV.gate.output.details

Use Typed Graph: the mcp__tg__* tools if present, otherwise the `tg` CLI. Search
before you write anything (`tg locate`, `tg search`) and extend what exists rather
than adding a duplicate. When a new decision replaces an older one, link it with
`supersedes:: [[decisions#<older title>]]`.

1. **Capability doc**, one per capability: `lat.md/<capability>.md` with frontmatter
   `openspec: [<capability>]`, a leading paragraph saying what the capability is for,
   then one `## <Requirement>` section per requirement in
   `openspec/specs/<capability>/spec.md` (the change's delta spec if it is still open).
   Each section explains the requirement in the project's terms and cites
   `[[openspec:<capability>#<Requirement>]]`. Every section needs a leading paragraph.
   `tg trace <capability> --json` then reports each requirement `documented`.
2. **Index**: add `- [[<capability>]] — <what it is for>` to `lat.md/lat.md`. No
   `<describe>` placeholder may remain.
3. **Change**: `tg record Change --title "<the proposal's first heading>" --summary
   "<≤250 chars naming the change id $locate.output.change>" --body "### Why\n\n…\n\n### What changes\n\n…" --write`.
   Body headings are `###`: a `##` heading becomes a separate section. Every
   subsection needs a leading paragraph.
4. **Decisions**, from design.md and the harvest candidates that hold for this change:
   `tg record Decision --title … --summary … --body "### Context\n\n…\n\n### Decision\n\n…\n\n### Consequences\n\n…"
   --edge "changed_by:: [[changes#<Change title>]]" --write`, plus
   `--edge "motivated_by:: [[…]]"` when another section motivates it. Real content,
   never the template's sentences. Let tg choose the file (do not pass `--file`).
   Do not use `part_of:: [[openspec:<capability>]]`: tg refuses it without `#<Requirement>`.
5. **Code → decision**: on the line above the code that realises a decision,
   `// @tg: implements:: [[decisions#<title>]]` (the comment syntax of the file's
   language). `tg refs "decisions#<title>"` must then list it.
6. **Constraints** the change introduces: `tg record Constraint --title … --summary …
   --edge "constrains:: [[openspec:<capability>#<Requirement>]]" --write`, with the
   `source` property the type requires.
7. Never write `decided_by` (only people decide); leave every status `proposed`.
8. Finish with `tg sync --write`, then `tg check`, and commit lat.md/ and the comment
   lines: `tg: remember $locate.output.change`.
