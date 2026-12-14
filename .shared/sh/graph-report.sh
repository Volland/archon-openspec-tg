#!/usr/bin/env bash
# Prints the Typed Graph view of the branch for the reviewer, and keeps a copy
# in the run's artifacts. Never fails the round: a tg error is shown, not fatal.
set -uo pipefail

artifacts="${1:-.}"
base="${INPUTS_BASE:-main}"
out="$artifacts/graph-report.md"
mkdir -p "$artifacts"

{
  echo "# Typed Graph report (since $base)"
  echo
  echo "## tg impact"
  tg impact --since "$base" 2>&1 || echo "(tg impact exited non-zero)"
  echo
  echo "## tg drift"
  tg drift --since "$base" 2>&1 || echo "(tg drift reported findings or failed)"
  echo
  echo "## tg review"
  tg review --since "$base" --format markdown 2>&1 || echo "(tg review exited non-zero)"
} > "$out"

cat "$out"
