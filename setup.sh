#!/usr/bin/env bash
# Set up a repository for the openspec-tg Archon pack. Safe to run again: every step
# checks first and skips what is already done. Commits nothing.
#
#   curl -fsSL https://raw.githubusercontent.com/Volland/archon-openspec-tg/main/setup.sh | bash
#   bash setup.sh [options]          # from a clone of this repository
#
# Options:
#   --dir <path>          the repository to set up (default: the current directory)
#   --agent <list>        coding agents, comma-separated: claude, codex (default: claude)
#   --version <tag>       pack version to install (default: the latest release tag)
#   --no-install          do not npm-install missing OpenSpec / Typed Graph CLIs; fail instead
#   --skip-plugin         do not install or update the Archon pack (and its skill)
#   -h, --help
#
# Environment: ARCHON, the command that runs archon (default: archon).
set -euo pipefail

PACK_ID="Volland/archon-openspec-tg"
PACK_REPO="https://github.com/Volland/archon-openspec-tg"
SETTINGS_KEY="Volland.openspec-tg"
SKILL_NAME="openspec-tg"
ARCHON="${ARCHON:-archon}"

# Everything runs inside main, called on the last line: piped through `curl | bash`, bash
# has then read the whole script, so no command below can swallow the rest of it as stdin.
main() {
dir="."
agents="claude"
version=""
install_clis=true
skip_plugin=false

usage() {
  if [ -f "$0" ] && grep -q 'openspec-tg Archon pack' "$0"; then sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
  else echo "Options: --dir <path> --agent claude,codex --version <tag> --no-install --skip-plugin. See $PACK_REPO"; fi
}
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2:?--dir needs a path}"; shift 2 ;;
    --agent) agents="${2:?--agent needs a list}"; shift 2 ;;
    --version) version="${2:?--version needs a tag}"; shift 2 ;;
    --no-install) install_clis=false; shift ;;
    --skip-plugin) skip_plugin=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
done

if [ -t 1 ]; then B=$'\033[1m'; G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; D=$'\033[2m'; N=$'\033[0m'
else B=""; G=""; Y=""; R=""; D=""; N=""; fi
step() { printf '\n%s%s%s\n' "$B" "$*" "$N"; }
done_() { printf '  %s✓%s %s\n' "$G" "$N" "$*"; }
skip() { printf '  %s·%s %s %s(already done)%s\n' "$D" "$N" "$*" "$D" "$N"; }
warn() { printf '  %s!%s %s\n' "$Y" "$N" "$*"; }
die() { printf '  %s✗%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
run_archon() { $ARCHON "$@"; }   # not named archon: with ARCHON=archon it would call itself

for a in ${agents//,/ }; do
  case "$a" in claude|codex) ;; *) die "--agent: '$a' is not supported (claude, codex)" ;; esac
done

# --- 1. tools ---------------------------------------------------------------------
step "1/6 Tools"
have git || die "git is missing"
have node || die "node is missing: install Node 22.12 or later"
node -e 'const [a,b]=process.versions.node.split(".").map(Number); process.exit(a>22||(a===22&&b>=12)?0:1)' \
  || die "node $(node -v) is too old: openspec-tg needs Node 22.12 or later"
done_ "git, node $(node -v)"
have npm || die "npm is missing"
run_archon version >/dev/null 2>&1 || die "archon is missing: install it from https://archon.diy, then run 'archon setup'"
done_ "archon ($(run_archon version 2>/dev/null | head -n 1 | sed 's/^ *//'))"
if have gh; then
  if gh auth status >/dev/null 2>&1; then done_ "gh, logged in"; else warn "gh is not logged in: ship and remember open pull requests with it (gh auth login)"; fi
else
  warn "gh is missing: ship and remember open pull requests with it (https://cli.github.com)"
fi

npm_tool() {  # npm_tool <command> <package>
  if have "$1"; then done_ "$1 $("$1" --version 2>/dev/null | head -n 1)"; return; fi
  $install_clis || die "$1 is missing: npm install -g $2"
  echo "  → npm install -g $2"
  npm install -g "$2" >/dev/null || die "npm install -g $2 failed"
  have "$1" || die "$1 is still not on PATH after installing $2 (check npm's global bin folder)"
  done_ "$1 $("$1" --version 2>/dev/null | head -n 1) (installed)"
}
npm_tool openspec @fission-ai/openspec@latest
npm_tool tg @typedgraph/cli

# --- 2. repository ----------------------------------------------------------------
step "2/6 Repository"
cd "$dir" || die "no such folder: $dir"
git rev-parse --show-toplevel >/dev/null 2>&1 || die "$(pwd) is not a git repository (git init first)"
cd "$(git rev-parse --show-toplevel)"
done_ "$(pwd)"

# --- 3. OpenSpec and Typed Graph ---------------------------------------------------
step "3/6 OpenSpec and Typed Graph"
if [ -f openspec/config.yaml ] || [ -d openspec/specs ]; then
  skip "openspec init"
else
  openspec init --tools "$agents" >/dev/null || die "openspec init failed"
  done_ "openspec init --tools $agents"
fi
if [ -d lat.md ] || [ -d tg.md ]; then
  skip "tg init"
else
  tg init --agent "$agents" --spec openspec --yes --no-update-check >/dev/null || die "tg init failed"
  done_ "tg init --agent $agents --spec openspec (lat.md/, links, MCP, skills)"
fi

# --- 4. Archon pack and its skill --------------------------------------------------
step "4/6 Archon pack"
if $skip_plugin; then
  warn "skipped (--skip-plugin)"
else
  if [ -z "$version" ]; then
    version=$(git ls-remote --tags --refs --sort=-v:refname "$PACK_REPO" 'v*' 2>/dev/null \
      | head -n 1 | sed 's#.*refs/tags/##' || true)
  fi
  want="$PACK_ID${version:+@$version}"
  installed=$(run_archon plugin list 2>/dev/null | awk -v id="$PACK_ID" '$1==id {print $3}' | head -n 1)
  if [ -z "$installed" ]; then
    run_archon plugin add "$want" >/dev/null || die "archon plugin add $want failed"
    done_ "archon plugin add $want"
  elif [ -n "$version" ] && [ "$installed" != "$version" ]; then
    run_archon plugin update "$want" >/dev/null || die "archon plugin update $want failed"
    done_ "archon plugin update $want (was $installed)"
  else
    skip "$PACK_ID ${installed}"
  fi
  if run_archon skill add --pack "$PACK_ID" >/dev/null 2>&1; then
    done_ "skill $SKILL_NAME in .claude/skills/ and .agents/skills/"
  else
    warn "archon skill add --pack $PACK_ID failed: a $SKILL_NAME skill folder from elsewhere may be in the way"
  fi
fi

# --- 5. settings ------------------------------------------------------------------
step "5/6 Settings"
settings=".archon/packs/$SETTINGS_KEY.yaml"
if [ -f "$settings" ]; then
  skip "$settings"
else
  if [ -f pnpm-lock.yaml ]; then test_cmd="pnpm test"
  elif [ -f yarn.lock ]; then test_cmd="yarn test"
  elif [ -f bun.lockb ] || [ -f bun.lock ]; then test_cmd="bun test"
  elif [ -f package.json ] && node -e 'process.exit(require("./package.json").scripts?.test ? 0 : 1)' 2>/dev/null; then test_cmd="npm test"
  elif [ -f Cargo.toml ]; then test_cmd="cargo test"
  elif [ -f go.mod ]; then test_cmd="go test ./..."
  elif [ -f pyproject.toml ] || [ -f pytest.ini ]; then test_cmd="pytest"
  elif [ -f Makefile ] && grep -q '^test:' Makefile; then test_cmd="make test"
  else test_cmd="none"; fi
  base=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##' || true)
  [ -n "$base" ] || base=$(git branch --show-current 2>/dev/null || true)
  [ -n "$base" ] || base=main
  mkdir -p .archon/packs
  cat > "$settings" <<EOF
# openspec-tg settings for this repository: https://github.com/Volland/archon-openspec-tg
settings:
  test_cmd: "$test_cmd"   # the command the gates run; "none" skips the tests
  base: $base   # the branch pull requests target and drift is measured from
  # verify_scope: change  # change: what a merge landed; all: every capability
  # docs_required: false  # true: verify fails on requirements lat.md does not explain
  # open_issue: true      # verify opens an issue when it fails
EOF
  done_ "$settings (test_cmd: $test_cmd, base: $base)"
  if [ "$test_cmd" = none ]; then warn "no test command found: set test_cmd in $settings so the gates run your tests"; fi
fi

# --- 6. check ---------------------------------------------------------------------
step "6/6 Check"
ok=true
if tg check >/dev/null 2>&1; then done_ "tg check"; else warn "tg check reports problems: run 'tg check'"; ok=false; fi
if ! $skip_plugin; then
  workflows=$(run_archon workflow list 2>/dev/null || true)
  if printf '%s\n' "$workflows" | grep -q 'openspec-tg:ship'; then done_ "archon sees Volland/openspec-tg:ship"
  else warn "archon workflow list does not show the pack's workflows"; ok=false; fi
fi

if $ok; then printf '\n%sReady.%s Review and commit what setup wrote:\n' "$B" "$N"
else printf '\n%sSet up, with the warnings above.%s Fix them, then review and commit what setup wrote:\n' "$Y" "$N"; fi
printf '  git add -A openspec lat.md .archon .claude .agents .mcp.json 2>/dev/null; git commit -m "Set up openspec-tg"\n'
printf '\nNext:\n'
printf '  1. In your agent: /opsx:propose <change-id>, and agree the proposal\n'
printf '  2. archon workflow run Volland/openspec-tg:check --input change=<change-id> "check"\n'
printf '  3. archon workflow run Volland/openspec-tg:ship  --input change=<change-id> "ship"\n'
printf '  Guide: https://volland.github.io/archon-openspec-tg/articles/setup.html\n'
$ok || exit 1
}

main "$@" </dev/null
