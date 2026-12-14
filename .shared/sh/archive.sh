#!/usr/bin/env bash
# After approval: merge the change's delta specs into openspec/specs/, move the
# change to openspec/changes/archive/, re-check the graph (links now resolve
# against openspec/specs/) and commit. Fails the run if anything breaks.
set -euo pipefail

change="${INPUTS_CHANGE:?}"

openspec archive "$change" --yes
tg check
git add -A openspec
git commit -q -m "openspec: archive $change"
echo "archived $change"
