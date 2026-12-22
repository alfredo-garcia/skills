#!/usr/bin/env bash
# Tests for document-templates/scripts/check_overlap.sh (conflict preflight, protocol §15b),
# on a throwaway git repo (no GitHub: --no-prs).
#
#   bash plugins/sdlc-suite/tests/test_check_overlap.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd -P)"
CHK="$HERE/../skills/document-templates/scripts/check_overlap.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok    $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL  $1"; }
has()  { grep -qE -- "$2" <<<"$OUT" && ok "$1" || bad "$1  (expected /$2/)"; }
hasnt(){ grep -qE -- "$2" <<<"$OUT" && bad "$1  (unexpected /$2/)" || ok "$1"; }
run()  { OUT="$(bash "$CHK" --no-prs "$@" 2>&1)"; RC=$?; }

R="$T/repo"; mkdir -p "$R"; cd "$R"
git init -q -b main; git config user.email t@t; git config user.name t
cat > SDLC.md <<'X'
# SDLC — Test
- project_id: app
- base_branch: main
X
mkdir -p src docs; printf 'one\ntwo\nthree\n' > src/a.js; printf 'x\n' > src/b.js; echo '{}' > package-lock.json
git add -A; git commit -qm base
mk() {  # $1=branch  then file:content pairs
  local b="$1"; shift; git checkout -q -b "$b" main
  for kv in "$@"; do f="${kv%%:*}"; mkdir -p "$(dirname "$f")"; printf '%b\n' "${kv#*:}" > "$f"; done
  git add -A; git commit -qm "$b"; git checkout -q main
}
mk app/001-mine   'src/a.js:ONE\ntwo\nthree' 'package-lock.json:{"m":1}'
mk app/002-clash  'src/a.js:uno\ntwo\nthree'                  # same lines as mine: real conflict
mk app/003-same   'src/a.js:one\ntwo\nTHREE'                   # same file, other lines: no textual conflict
mk app/004-near   'src/c.js:c'                                  # same folder, other file
mk app/005-lock   'package-lock.json:{"x":1}'
mk app/006-docs   'docs/006_x_prd.md:prd'
git checkout -q app/001-mine

echo "with commits on my branch:"
run
has "exit 1 when there are findings"          '^'; [ "$RC" -eq 1 ] && ok "rc=1" || bad "rc=$RC expected 1"
has "real conflict detected"                  'CONFLICT  app/002-clash .*files: src/a.js'
has "same file, no textual conflict"          'SAME_FILE app/003-same .*files: src/a.js'
has "same folder is only NEAR"                'NEAR      app/004-near .*dirs: src/'
has "lockfile is INFO, not a finding"         'INFO      lockfile app/005-lock'
hasnt "lockfile not reported as same-file"    '(SAME_FILE|CONFLICT) +app/005-lock'
hasnt "per-feature docs never collide"        'app/006-docs'
has "summary counts"                          'FOUND — 1 conflicting, 1 same-file, 1 near'

echo "planning on the base branch (no commits), with --paths:"
git checkout -q main
run --paths "src/a.js"
[ "$RC" -eq 1 ] && ok "rc=1" || bad "rc=$RC expected 1"
has "planned file overlaps every branch touching it" 'SAME_FILE app/001-mine'
hasnt "no textual conflict claimed without my commits"  '^CONFLICT'
run --paths "docs/other/"
[ "$RC" -eq 0 ] && ok "clear path: rc=0" || bad "clear path: rc=$RC expected 0"
has "CLEAR summary" 'OVERLAP_CHECK: CLEAR'
run
[ "$RC" -eq 2 ] && ok "nothing to compare: rc=2" || bad "nothing to compare: rc=$RC expected 2"

echo "a merged branch is no longer in flight:"
git merge -q --no-edit app/001-mine; git branch -q -d app/001-mine
git checkout -q -b app/007-new main
run --paths "src/a.js"
hasnt "merged branch not listed" 'app/001-mine'

echo; echo "passed: $PASS  failed: $FAIL"; [ "$FAIL" -eq 0 ]
