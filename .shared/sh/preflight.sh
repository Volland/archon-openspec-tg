#!/usr/bin/env bash
# Fails the run (non-zero) before any AI spend when the setup is not ready.
set -euo pipefail

change="${INPUTS_CHANGE:?the change input is required}"

for tool in git node openspec tg; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing tool: $tool" >&2; exit 1; }
done

dir="openspec/changes/$change"
[ -d "$dir" ] || { echo "no change folder: $dir (run /opsx:propose first)" >&2; exit 1; }
[ -f "$dir/tasks.md" ] || { echo "no tasks.md in $dir" >&2; exit 1; }

openspec validate "$change" --strict --no-interactive

open=$(grep -cE '^[[:space:]]*- \[ \]' "$dir/tasks.md" || true)
done_=$(grep -cE '^[[:space:]]*- \[[xX]\]' "$dir/tasks.md" || true)
echo "change: $change"
echo "tasks: $open open, $done_ done"
