#!/usr/bin/env bash
# workspace_board.sh — global view of every feature in flight across the workspace, without
# GitHub (protocol §15–§16). A feature is "in flight" while its branch exists and its PRD is not
# on the base branch yet (feature docs reach the base branch only when merged).
#
#   workspace_board.sh [dir]
#
# One line per feature: qualified id, phase, title, branch, and BLOCKED_BY / NEEDS_DECISION
# notes. Phases, from the documents on the branch:
#   DEFINITION (feature doc only) · PRD_DRAFT · PRD_APPROVED · PROTOTYPE (UX Flow pending) ·
#   TESTS (test plan, no implementation plan) · BUILDING (implementation plan) · HANDOFF (ready
#   for development, not picked up) · VERIFIED (test plan verified, waiting for merge).
# Workspace changes (ws/<id>) are listed too. The base branch is read from origin/<base_branch>
# when it exists (git fetch to refresh it), the local branch only without a remote. Read-only.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"
START="$(cd "${1:-$PWD}" && pwd -P)"
W="$(ws_root_of "$START")"; [ -z "$W" ] && W="$(ws_git_root "$START")"
[ -z "$W" ] && { echo "NO_WORKSPACE: not inside a workspace or git repo"; exit 2; }
BASE="$(ws_base_ref "$W")"  # origin/<base> when fetched, else the local branch
WSID="$(get_from "$W/WORKSPACE.md" workspace_id)"; WSID="${WSID:-ws}"
CH="$(get_from "$W/WORKSPACE.md" changes_root)"; CH="${CH:-docs/changes}"
echo "== Workspace board (features in flight; base: $BASE) =="
N=0
REFS="$(git -C "$W" for-each-ref --format='%(refname:short)' refs/heads refs/remotes | grep -v '/HEAD$')"
board_project() {  # $1=pid $2=dir (repo-relative features dir)
  local pid="$1" dir="$2" SEEN="" ref ln f id txt phase title hd bl ds dq dt nd
  for ref in $(echo "$REFS" | grep -E "(^|/)${pid}/[0-9]{3}-"); do
    ln="${ref#origin/}"; case " $SEEN " in *" $ln "*) continue ;; esac; SEEN="$SEEN $ln"
    id="$(echo "$ln" | grep -oE "${pid}/[0-9]{3}" | cut -d/ -f2)"
    feature_merged "$W" "$dir" "$id" "$BASE" && continue  # merged (a PRD merged alone doesn't count)
    files="$(git -C "$W" ls-tree --name-only "$ref" -- "$dir/" 2>/dev/null | grep -E "/${id}_")"
    prd="$(echo "$files" | grep -E '_prd\.md$' | head -1)"
    phase="DEFINITION"; title="$(echo "$ln" | sed -E "s|.*${pid}/[0-9]{3}-||")"; bl=""; nd=""
    if [ -n "$prd" ]; then
      txt="$(git -C "$W" show "$ref:$prd" 2>/dev/null)"
      title="$(echo "$txt" | grep -m1 -E '^# ' | sed -E 's/^# (PRD:)?[[:space:]]*//')"
      hd="$(echo "$txt" | head -40)"
      if echo "$hd" | grep -qiE '^>[[:space:]]*Status:[[:space:]]*Approved'; then phase="PRD_APPROVED"; else phase="PRD_DRAFT"; fi
      echo "$hd" | grep -qiE '^>[[:space:]]*Prototype:[[:space:]]*required' && ! echo "$files" | grep -q '_ux_flow\.md$' && [ "$phase" = "PRD_APPROVED" ] && phase="PROTOTYPE"
      echo "$files" | grep -q '_test_plan\.md$' && phase="TESTS"
      echo "$files" | grep -q '_impl_plan\.md$' && phase="BUILDING"
      echo "$hd" | grep -iE '^>[[:space:]]*Handoff:' | grep -qi 'ready for development' && ! echo "$hd" | grep -qi 'picked up' && phase="HANDOFF"
      tp="$(echo "$files" | grep -E '_test_plan\.md$' | head -1)"
      [ -n "$tp" ] && git -C "$W" show "$ref:$tp" 2>/dev/null | head -20 | grep -qiE '^>[[:space:]]*Status:[[:space:]]*Verified' && phase="VERIFIED"
      while read -r dq dt; do
        [ -z "$dq" ] && continue
        ds="$(dep_state "$dq" "$dt" "$W")"; [ "$ds" != "OK" ] && bl="$bl $dq($dt: $ds)"
      done < <(echo "$txt" | dep_rows)
      echo "$txt" | grep -qiE '\[PROPOSED\]' && nd=" open-proposals"
    fi
    printf '%-24s %-13s %s  [%s]%s%s\n' "$pid/$id" "$phase" "${title:-?}" "$ln" "${bl:+  BLOCKED_BY:$bl}" "${nd:+  NEEDS_DECISION:$nd}"
    N=$((N+1))
  done
}
while IFS=$'\t' read -r pid rel fr ty; do
  [ -z "$pid" ] && continue
  dir="$fr"; [ "$rel" != "." ] && dir="$rel/$fr"
  board_project "$pid" "$dir"
done < <(ws_map "$W")
if [ -f "$W/WORKSPACE.md" ]; then
  SEEN=""
  for ref in $(echo "$REFS" | grep -E "(^|/)${WSID}/[0-9]{3}-"); do
    ln="${ref#origin/}"; case " $SEEN " in *" $ln "*) continue ;; esac; SEEN="$SEEN $ln"
    id="$(echo "$ln" | grep -oE "${WSID}/[0-9]{3}" | cut -d/ -f2)"
    git -C "$W" ls-tree --name-only "$BASE" -- "$CH/" 2>/dev/null | grep -qE "/${id}_" && continue
    doc="$(git -C "$W" ls-tree --name-only "$ref" -- "$CH/" 2>/dev/null | grep -E "/${id}_" | head -1)"
    st="CHANGE_DRAFT"; [ -n "$doc" ] && git -C "$W" show "$ref:$doc" 2>/dev/null | head -20 | grep -qiE '^>[[:space:]]*Status:[[:space:]]*Approved' && st="CHANGE_APPROVED"
    printf '%-24s %-13s %s  [%s]\n' "$WSID/$id" "$st" "$(echo "$ln" | sed -E "s|.*${WSID}/[0-9]{3}-||")" "$ln"
    N=$((N+1))
  done
fi
[ "$N" -eq 0 ] && echo "(nothing in flight)"
echo "== $N in flight =="
exit 0
