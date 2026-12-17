#!/usr/bin/env bash
# Tests for document-templates/scripts/gh_board_sync.sh, offline (--state-file): a throwaway git
# workspace plus a JSON snapshot of the GitHub issues and board stand in for GitHub.
#
# Scenario (work_tracking_guide §5b): an idea is promoted to an initiative, a shared project is
# created inside a workspace whose Phase 0 (#1) is already closed, its charter is approved and
# merged, and the definition of its first feature is approved. Expected board: the initiative
# in_progress, the feature blocked by 0.2, Phase 0 with its gate relations.
#
#   bash plugins/sdlc-suite/tests/test_gh_board_sync.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd -P)"
SYNC="$HERE/../skills/document-templates/scripts/gh_board_sync.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok    $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL  $1"; }
has()  { grep -qE -- "$2" <<<"$OUT" && ok "$1" || { bad "$1  (expected /$2/)"; }; }
hasnt(){ grep -qE -- "$2" <<<"$OUT" && bad "$1  (unexpected /$2/)" || ok "$1"; }

# ---------------------------------------------------------------- fixture repo
R="$T/repo"; mkdir -p "$R"; cd "$R"
git init -q -b main; git config user.email t@t; git config user.name t
cat > WORKSPACE.md <<'EOF'
# WORKSPACE — Test
## Workspace
- workspace_id: ws
- rigor: production
- base_branch: main
## Paths
- docs_root: docs
- apps_root: apps
- shared_root: shared
- shared_prefix: shared-
## Phase 0 (workspace)
- strategy: approved (2026-11-01)
- tech_baseline: approved (2026-11-02)
- ui_baseline: approved (2026-11-03)
- platform_common: approved (2026-11-04)
- release_policy: approved (2026-11-05)
## Work tracking
- work_tracker: github
- github_repo: acme/mono
- decision_label: needs-decision
- board_url: https://github.com/orgs/acme/projects/1
- board_status_field: Status
- board_status_map: backlog=Backlog, planned=Todo, in_progress=In Progress, blocked=Blocked, in_review=In Review, done=Done
- board_project_field: Proyecto
- board_project_map: shared:pagos=Pagos, ws=Workspace
EOF
mkdir -p shared/pagos/docs/product shared/pagos/docs/features
cat > shared/pagos/SDLC.md <<'EOF'
# SDLC — Pagos
## Project
- project_id: shared-pagos
- type: shared
- shared_layer: domain
- name: Pagos
- surfaces: backend
## Paths
- docs_root: docs
- features_root: docs/features
## Phase 0
- product_vision: approved (2026-12-01)
- tech_foundations: pending
- test_strategy: pending
- standards_enforcement: pending
- ui_foundations: n/a
- platform_foundations: pending
- release_process: pending
EOF
printf '# Shared Charter\n\n> Project: `shared-pagos`\n> Status: Approved (2026-12-01)\n' > shared/pagos/docs/product/shared_charter.md
git add -A; git commit -qm "workspace + shared-pagos Phase 0.1"
git checkout -qb shared-pagos/001-cobros
printf '# Cobros\n\n> Project: `shared-pagos`\n> Status: Approved (2026-12-02)\n> Initiative: #7 · Issue: #16\n' > shared/pagos/docs/features/001_cobros.md
git add -A; git commit -qm "[shared-pagos/001] feature definition"
git checkout -q main

# ---------------------------------------------------------------- GitHub snapshot
state() {  # $1 = output file; $2 = python snippet that edits `issues` / `board`
python3 - "$1" "${2:-}" <<'PY'
import json, sys
def I(n, title, ref, labels=(), state="OPEN", parent=None, body="", blocked_by=(), board=None):
    return {"number": n, "db": 1000 + n, "title": title, "state": state, "author": "al",
            "labels": ["sdlc"] + list(labels), "parent": parent, "blocked_by": list(blocked_by),
            "body": body + f"\n<!-- sdlc-ref: {ref} -->", "board": board}
W = ["ws"]; P = ["phase-0", "shared:pagos"]
issues = [I(1, "[Phase 0] Workspace", "phase0 ws", ["phase-0"] + W, "CLOSED")]
for k, s in enumerate(["W.1", "W.2", "W.3", "W.4", "W.5"]):
    issues.append(I(2 + k, f"[Phase 0] ws {s}", f"phase0 ws {s}", ["phase-0"] + W, "CLOSED", 1))
issues += [
    I(7, "[Iniciativa] Cobros recurrentes", "initiative", ["idea", "initiative"] + W,
      board={"item": "it7", "Status": "Backlog"}),
    I(8, "[Phase 0] Proyectos", "phase0-projects", ["phase-0"] + W),
    I(9, "[Phase 0] shared-pagos", "phase0 shared-pagos", P, parent=8),
    I(10, "[Phase 0] shared-pagos 0.1 Shared Charter", "phase0 shared-pagos 0.1", P, parent=9),
    I(11, "[Phase 0] shared-pagos 0.2 Tech foundations", "phase0 shared-pagos 0.2", P, parent=9),
    I(12, "[Phase 0] shared-pagos 0.2b Test strategy", "phase0 shared-pagos 0.2b", P, parent=9),
    I(13, "[Phase 0] shared-pagos 0.2c Standards enforcement", "phase0 shared-pagos 0.2c", P, parent=9),
    I(14, "[Phase 0] shared-pagos 0.4 Platform", "phase0 shared-pagos 0.4", P, parent=9),
    I(15, "[Phase 0] shared-pagos 0.5 Release", "phase0 shared-pagos 0.5", P, parent=9),
    I(16, "[Feature] shared-pagos/001 Cobros", "feature shared-pagos/001", ["feature", "shared:pagos"], parent=7,
      body="Feature `shared-pagos/001` · Initiative: #7"),
    {"number": 17, "title": "[Idea] someone else's", "state": "OPEN", "author": "stranger", "labels": ["idea"], "body": ""},
]
opts = ["Backlog", "Todo", "In Progress", "Blocked", "In Review", "Done"]
board = {"id": "P1", "title": "Mono", "fields": {
    "Status": {"id": "F1", "options": {o: o for o in opts}},
    "Proyecto": {"id": "F2", "options": {"Pagos": "Pagos", "Workspace": "Workspace"}}}}
byn = {i["number"]: i for i in issues}
exec(sys.argv[2])
json.dump({"repo": "acme/mono", "viewer": "al", "board": board, "issues": issues}, open(sys.argv[1], "w"))
PY
}
run() { OUT="$(bash "$SYNC" --dir "$R/shared/pagos" --state-file "$1" "${@:2}" 2>&1)"; }

echo "1. Promote → shared project → charter approved → feature definition approved"
state "$T/s1.json"
run "$T/s1.json" --issues 16,10
has "initiative in_progress"                 '^#7 +initiative +in_progress +labels:in-progress'
has "initiative label in-progress"           '^label-add +#7 in-progress'
has "initiative board Backlog → In Progress" '^board-status +#7 Backlog → In Progress'
has "feature blocked by 0.2"                 '^#16 +feature shared-pagos/001 +blocked +labels:blocked blocked_by:#11 '
has "feature relation blocked by #11"        '^relate +#16 blocked by #11'
has "feature label blocked"                  '^label-add +#16 blocked'
has "feature added to the board"             '^board-add +#16'
has "feature project field Pagos"            '^board-project +#16 ∅ → Pagos'
has "0.1 done and closed (merged)"           '^close +#10 \(completed: product_vision: approved'
has "Phase 0 parent in_progress"             '^#9 +phase0 shared-pagos +in_progress'
has "projects umbrella in_progress"          '^#8 +phase0 projects +in_progress'
hasnt "only touched issues and parents"      '^#1[2-5] '
hasnt "stranger issue ignored"               '#17'
has "stranger issue counted as ignored"      '1 issue\(s\) ignored'

echo "2. Phase 0 relations (gate table, protocol §8) — whole workspace"
run "$T/s1.json" --all
has "0.2 planned, blocked by 0.1"            '^#11 +phase0 shared-pagos 0.2 +planned +blocked_by:#10 '
has "0.2b backlog ← 0.2"                     '^#12 +phase0 shared-pagos 0.2b +backlog +blocked_by:#11 '
has "0.2c backlog ← 0.2"                     '^#13 +phase0 shared-pagos 0.2c +backlog +blocked_by:#11 '
has "0.4 backlog ← 0.2"                      '^#14 +phase0 shared-pagos 0.4 +backlog +blocked_by:#11 '
has "0.5 backlog ← 0.2b and 0.4"             '^#15 +phase0 shared-pagos 0.5 +backlog +blocked_by:#12,#14 '
hasnt "no relation to met workspace gates"   'blocked by #[2-6]$'
hasnt "closed workspace Phase 0 untouched"   '^(close|label-add|relate) +#1 '
hasnt "nothing to decide by hand"            '^(UNMAPPED|NO_BLOCKER_ISSUE|MISSING_STEP|CLOSED_EARLY)'

echo "3. Idempotent: once applied, nothing to change"
state "$T/s2.json" '
S = {7:"In Progress",8:"In Progress",9:"In Progress",10:"Done",11:"Todo",12:"Backlog",13:"Backlog",14:"Backlog",15:"Backlog",16:"Blocked"}
for n, s in S.items(): byn[n]["board"] = {"item": f"it{n}", "Status": s, "Proyecto": "Pagos" if n >= 9 else "Workspace"}
for n in (1,2,3,4,5,6): byn[n]["board"] = {"item": f"it{n}", "Status": "Done", "Proyecto": "Workspace"}
byn[10]["state"] = "CLOSED"
for n in (7,8,9): byn[n]["labels"].append("in-progress")
byn[16]["labels"].append("blocked")
rel = {11:[10],12:[11],13:[11],14:[11],15:[12,14],16:[11]}
for n, b in rel.items(): byn[n]["blocked_by"] = b
'
run "$T/s2.json" --all
has "no changes on a second run"             '^\(nothing to change\)'

echo "4. 0.2 approved, not merged → in_review; the feature stays blocked"
git -C "$R" checkout -qb ws/0.2-pagos-tech
sed -i 's/^- tech_foundations: pending/- tech_foundations: approved (2026-12-05)/' "$R/shared/pagos/SDLC.md"
git -C "$R" commit -qam "0.2 approved"; git -C "$R" checkout -q main
run "$T/s2.json" --all
has "0.2 in_review"                          '^#11 +phase0 shared-pagos 0.2 +in_review +labels:in-progress'
hasnt "0.2 not closed before the merge"      '^close +#11'
has "feature still blocked"                  '^#16 .* blocked '

echo "5. 0.2 merged → done and closed; the feature unblocks (relation and label removed)"
git -C "$R" merge -q --no-edit ws/0.2-pagos-tech
run "$T/s2.json" --all
has "0.2 closed"                             '^close +#11 \(completed: tech_foundations: approved'
has "feature in_progress"                    '^#16 +feature shared-pagos/001 +in_progress +labels:in-progress'
has "feature relation removed"               '^unrelate +#16 blocked by #11'
has "feature label blocked removed"          '^label-rm +#16 blocked'
has "0.2b now planned"                       '^#12 +phase0 shared-pagos 0.2b +planned'

echo "6. Pending decision → blocked on the board, labels untouched"
state "$T/s3.json" 'byn[7]["labels"].append("needs-decision")'
run "$T/s3.json" --issues 7
has "initiative blocked while waiting"       '^#7 +initiative +blocked .*waiting for a decision'
hasnt "no blocked label for a decision"      '^label-add +#7 blocked'

echo "7. Closed by hand before the merge is reported, not reopened"
git -C "$R" reset -q --hard HEAD~1 2>/dev/null || true
state "$T/s4.json" 'byn[11]["state"] = "CLOSED"'
run "$T/s4.json" --all
has "closed early reported"                  '^CLOSED_EARLY #11'

echo "8. Unmapped Phase 0 issue is listed, not guessed"
state "$T/s5.json" 'issues.append({"number": 30, "title": "[Phase 0] cosas", "state": "OPEN", "author": "al", "labels": ["sdlc", "phase-0"], "body": ""})'
run "$T/s5.json" --all
has "unmapped listed"                        '^UNMAPPED #30'

echo "9. Dry run by default"
run "$T/s1.json" --issues 16
has "dry run banner"                         'dry run, re-run with --apply'

echo "10. Handoff documents merged before the code → not merged; with the impl plan → merged"
git -C "$R" checkout -q main; mkdir -p "$R/shared/pagos/docs/features"
printf '# PRD: Cobros\n\n> Project: `shared-pagos`\n> Status: Approved (2026-12-06)\n> Handoff: ready for development (2026-12-06)\n' > "$R/shared/pagos/docs/features/001_cobros_prd.md"
git -C "$R" add -A; git -C "$R" commit -qm "docs-only merge"
run "$T/s2.json" --issues 16
hasnt "PRD alone is not a merge"             '^#16 +feature shared-pagos/001 +in_review'
has "docs-only merge reported"               'documents are on main but not its code'
printf '# Impl plan\n' > "$R/shared/pagos/docs/features/001_cobros_impl_plan.md"
git -C "$R" add -A; git -C "$R" commit -qm "code merged"
run "$T/s2.json" --issues 16
has "with the impl plan it is merged"        '^#16 +feature shared-pagos/001 +in_review'

echo "11. Local base branch behind origin (main checkout of a worktree monorepo) → origin wins"
git -C "$R" checkout -q main
git clone -q --bare "$R" "$T/origin.git"
git clone -q "$T/origin.git" "$T/clone"; C="$T/clone"
git -C "$C" config user.email t@t; git -C "$C" config user.name t
sed -i 's/^- tech_foundations: pending/- tech_foundations: approved (2026-12-07)/' "$C/shared/pagos/SDLC.md"
git -C "$C" commit -qam "0.2 merged"; git -C "$C" push -q origin main
git -C "$C" reset -q --hard HEAD~1   # local main stays behind origin/main
runc() { OUT="$(bash "$SYNC" --dir "$C/shared/pagos" --state-file "$1" "${@:2}" 2>&1)"; }
state "$T/s6.json"
runc "$T/s6.json" --all
has "0.2 merged on origin is closed"         '^close +#11 \(completed: tech_foundations: approved'
has "0.2b unblocked by origin's 0.2"         '^#12 +phase0 shared-pagos 0.2b +planned'
state "$T/s7.json" 'byn[11]["state"] = "CLOSED"'
runc "$T/s7.json" --all
hasnt "no CLOSED_EARLY from a stale local main" '^CLOSED_EARLY #11'
git -C "$C" remote remove origin    # no remote: the local branch is used
runc "$T/s7.json" --all
has "without a remote, the local branch"     '^CLOSED_EARLY #11'

echo; echo "== $PASS passed, $FAIL failed =="
[ "$FAIL" -eq 0 ]
