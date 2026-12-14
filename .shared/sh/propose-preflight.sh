#!/usr/bin/env bash
# Fails the propose run (non-zero) before any agent starts when the setup is not ready.
set -euo pipefail

change="${INPUTS_CHANGE:?the change input is required}"

for tool in git node openspec tg; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing tool: $tool" >&2; exit 1; }
done
[ -d openspec ] || { echo "no openspec/ folder: run setup.sh or openspec init first" >&2; exit 1; }
printf '%s' "$change" | grep -qE '^[a-z0-9]+(-[a-z0-9]+)*$' \
  || { echo "change id '$change' is not kebab-case (for example add-dark-mode)" >&2; exit 1; }
if ls -d openspec/changes/archive/*-"$change" >/dev/null 2>&1; then
  echo "change $change is already archived; pick a new id" >&2; exit 1
fi

if [ -d "openspec/changes/$change" ]; then
  echo "revising open change $change"
else
  echo "new change $change"
fi
