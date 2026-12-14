#!/usr/bin/env bash
# Fails the diagnose run (non-zero) before any agent starts when the setup is not ready.
# Prints {"start": "<sha>", "change_exists": bool}: the commit the run starts from.
set -euo pipefail

change="${INPUTS_CHANGE:?the change input is required}"

for tool in git node openspec tg; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing tool: $tool" >&2; exit 1; }
done
[ -d openspec ] || { echo "no openspec/ folder: run setup.sh or openspec init first" >&2; exit 1; }
printf '%s' "$change" | grep -qE '^[a-z0-9]+(-[a-z0-9]+)*$' \
  || { echo "change id '$change' is not kebab-case (for example fix-double-charge)" >&2; exit 1; }
if ls -d openspec/changes/archive/*-"$change" >/dev/null 2>&1; then
  echo "change $change is already archived; pick a new id" >&2; exit 1
fi
[ -z "$(git status --porcelain)" ] || { echo "the checkout has uncommitted changes: commit or stash them first" >&2; exit 1; }

exists=false; [ -d "openspec/changes/$change" ] && exists=true
printf '{"start":"%s","change_exists":%s}' "$(git rev-parse HEAD)" "$exists"
