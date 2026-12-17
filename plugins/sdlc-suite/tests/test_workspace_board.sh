#!/usr/bin/env bash
# Tests for document-templates/scripts/workspace_board.sh: the base branch is read from
# origin/<base_branch> when it exists, so a main checkout whose local base lags behind the remote
# (monorepo with worktrees) doesn't list merged features as in flight or block on them.
#
#   bash plugins/sdlc-suite/tests/test_workspace_board.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd -P)"
BOARD="$HERE/../skills/document-templates/scripts/workspace_board.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok    $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL  $1"; }
has()  { grep -qE -- "$2" <<<"$OUT" && ok "$1" || { bad "$1  (expected /$2/)"; }; }
hasnt(){ grep -qE -- "$2" <<<"$OUT" && bad "$1  (unexpected /$2/)" || ok "$1"; }
g() { git -C "$C" "$@"; }

# ---------------------------------------------------------------- fixture: origin + clone
R="$T/seed"; mkdir -p "$R/shared/pagos/docs/features"; cd "$R"
git init -q -b main; git config user.email t@t; git config user.name t
printf '# WORKSPACE\n- workspace_id: ws\n- base_branch: main\n' > WORKSPACE.md
printf '# SDLC\n- project_id: shared-pagos\n- type: shared\n- features_root: docs/features\n' > shared/pagos/SDLC.md
touch shared/pagos/docs/features/.gitkeep
git add -A; git commit -qm init
git clone -q --bare "$R" "$T/origin.git"
git clone -q "$T/origin.git" "$T/clone"; C="$T/clone"
g config user.email t@t; g config user.name t
F="shared/pagos/docs/features"
# 001: branch with an approved PRD, merged into main on origin
g checkout -qb shared-pagos/001-cobros
printf '# PRD: Cobros\n\n> Status: Approved (2026-12-05)\n' > "$C/$F/001_cobros_prd.md"
g add -A; g commit -qm "[shared-pagos/001] prd"; g push -q origin shared-pagos/001-cobros
g checkout -q main; g merge -q --no-ff -m "merge 001" shared-pagos/001-cobros; g push -q origin main
# 002: depends hard on 001
g checkout -qb shared-pagos/002-reembolsos
printf '# PRD: Reembolsos\n\n> Status: Draft\n\n| Feature | Type |\n|---|---|\n| shared-pagos/001 | hard |\n' > "$C/$F/002_reembolsos_prd.md"
g add -A; g commit -qm "[shared-pagos/002] prd"; g push -q origin shared-pagos/002-reembolsos
g checkout -q main; g reset -q --hard HEAD~1   # local main stays behind origin/main
g checkout -q shared-pagos/002-reembolsos

echo "1. Local base behind origin → origin wins"
OUT="$(bash "$BOARD" "$C" 2>&1)"
has   "base read from origin"              'base: origin/main'
hasnt "merged 001 not in flight"           '^shared-pagos/001 '
has   "002 in flight"                      '^shared-pagos/002 +PRD_DRAFT'
hasnt "002 not blocked by merged 001"      'BLOCKED_BY'

echo "2. No remote → the local branch"
g remote remove origin
OUT="$(bash "$BOARD" "$C" 2>&1)"
has   "base is the local branch"           'base: main\) =='
has   "001 in flight on stale local main"  '^shared-pagos/001 '
has   "002 blocked by 001"                 'BLOCKED_BY: shared-pagos/001\(hard: pending merge\)'

echo; echo "== $PASS passed, $FAIL failed =="
[ "$FAIL" -eq 0 ]
