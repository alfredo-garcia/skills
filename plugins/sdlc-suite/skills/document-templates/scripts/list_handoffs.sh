#!/usr/bin/env bash
# list_handoffs.sh — features whose product work is done and that wait for the technical team.
#
#   list_handoffs.sh <features_root>      one project
#   list_handoffs.sh --workspace [dir]    every project of the workspace (protocol §16)
#
# Looks at every local and remote-tracking branch of the project (branch_pattern
# <project_id>/<id>-<slug>) for a PRD whose header says `Handoff: ready for development (date)`.
# Prints one line per feature: STATE id branch prd date, where STATE is
#   READY       nobody has picked it up and every dependency allows starting;
#   BLOCKED_BY  a dependency in the PRD's "Depends on" table is not satisfied (protocol §15):
#               hard = not merged yet; contract = its PRD isn't approved yet;
#   PICKED_UP   a technical session already took it (`picked up (date)`),
# plus the worktree path if the branch is checked out somewhere. With --workspace, ids are
# qualified (<project_id>/<id>) and dependency cycles are reported as CYCLE (an error).
# Run `git fetch` first when there's a remote. Read-only.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"

EDGES=""
list_one() {  # $1=features_root  $2=qualify (0/1)
  local FEATURES_ROOT="$1" Q="$2" probe d FOUND GR ABS REL PID WT COUNT SEEN ref local_name f HEAD_TXT LINE ID STATE DATE P FULL deps dq dt ds BL
  probe="$FEATURES_ROOT"
  while [ ! -d "$probe" ] && [ "$probe" != "/" ] && [ "$probe" != "." ]; do probe="$(dirname "$probe")"; done
  probe="$(cd "$probe" && pwd -P)"
  d="$probe"; FOUND=""
  while :; do [ -f "$d/SDLC.md" ] && { FOUND="$d"; break; }; [ "$d" = "/" ] && break; d="$(dirname "$d")"; done
  [ -z "$FOUND" ] && { echo "ERROR: '$FEATURES_ROOT' is not inside a project (no SDLC.md above it)."; return 3; }
  GR="$(ws_git_root "$FOUND")"
  [ -z "$GR" ] && { echo "NOT_A_GIT_REPO: handoffs need branches"; return 0; }
  if [ -d "$FEATURES_ROOT" ]; then ABS="$(cd "$FEATURES_ROOT" && pwd -P)"; else ABS="$(cd "$(dirname "$FEATURES_ROOT")" && pwd -P)/$(basename "$FEATURES_ROOT")"; fi
  case "$ABS" in "$GR"/*) REL="${ABS#$GR/}" ;; *) echo "ERROR: features root outside the repo"; return 3 ;; esac
  PID="$(get_from "$FOUND/SDLC.md" project_id)"
  WT="$(git -C "$GR" worktree list --porcelain 2>/dev/null | awk '/^worktree /{p=$2} /^branch /{sub("refs/heads/","",$2); print $2" "p}')"
  COUNT=0; SEEN=""
  for ref in $(git -C "$GR" for-each-ref --format='%(refname:short)' refs/heads refs/remotes | grep -v '/HEAD$' | grep -E "(^|/)${PID}/[0-9]{3}-"); do
    local_name="${ref#origin/}"
    case " $SEEN " in *" $local_name "*) continue ;; esac   # local and origin copy: report once (local first)
    for f in $(git -C "$GR" ls-tree --name-only "$ref" -- "$REL/" 2>/dev/null | grep -E '/[0-9]{3}_[^/]*_prd\.md$'); do
      FULL="$(git -C "$GR" show "$ref:$f" 2>/dev/null)"
      HEAD_TXT="$(echo "$FULL" | head -40)"
      LINE="$(echo "$HEAD_TXT" | grep -i -E '^>[[:space:]]*Handoff:' | head -1)"
      echo "$LINE" | grep -qi 'ready for development' || continue
      ID="$(basename "$f" | cut -c1-3)"
      case "$ref" in *"/$PID/$ID-"*|"$PID/$ID-"*) ;; *) continue ;; esac  # the PRD belongs to this branch's feature
      STATE=READY; echo "$LINE" | grep -qi 'picked up' && STATE=PICKED_UP
      BL=""
      deps="$(echo "$FULL" | dep_rows)"
      while read -r dq dt; do
        [ -z "$dq" ] && continue
        EDGES="$EDGES$dq $PID/$ID"$'\n'
        ds="$(dep_state "$dq" "$dt" "$GR")"
        [ "$ds" != "OK" ] && BL="$BL $dq($dt: $ds)"
      done <<< "$deps"
      [ -n "$BL" ] && [ "$STATE" = "READY" ] && STATE="BLOCKED_BY"
      DATE="$(echo "$LINE" | grep -o -E 'ready for development \([0-9-]+\)' | grep -o -E '[0-9]{4}-[0-9]{2}-[0-9]{2}')"
      P="$(echo "$WT" | awk -v b="$local_name" '$1==b{print $2}')"
      local SHOWID="$ID"; [ "$Q" = "1" ] && SHOWID="$PID/$ID"
      echo "$STATE $SHOWID $ref $(basename "$f") ${DATE:-?}${P:+ worktree:$P}${BL:+ blocked_by:$BL}"
      COUNT=$((COUNT+1)); SEEN="$SEEN $local_name"
    done
  done
  [ "$COUNT" -eq 0 ] && [ "$Q" = "0" ] && echo "NO_HANDOFFS (no feature branch has a PRD marked 'Handoff: ready for development')"
  return 0
}

if [ "${1:-}" = "--workspace" ]; then
  START="$(cd "${2:-$PWD}" && pwd -P)"
  W="$(ws_root_of "$START")"; [ -z "$W" ] && W="$(ws_git_root "$START")"
  [ -z "$W" ] && { echo "NO_WORKSPACE"; exit 2; }
  OUT=""
  while IFS=$'\t' read -r pid rel fr ty; do
    [ -z "$pid" ] && continue
    dir="$W/$fr"; [ "$rel" != "." ] && dir="$W/$rel/$fr"
    OUT="$OUT$(list_one "$dir" 1)"$'\n'
  done < <(ws_map "$W")
  OUT="$(echo "$OUT" | grep -v '^$')"
  [ -z "$OUT" ] && echo "NO_HANDOFFS (no feature branch in the workspace has a PRD marked 'Handoff: ready for development')" || echo "$OUT"
  # Edges were collected in subshells; recompute them for cycle detection.
  EDGES=""
  while IFS=$'\t' read -r pid rel fr ty; do
    [ -z "$pid" ] && continue
    dir="$fr"; [ "$rel" != "." ] && dir="$rel/$fr"
    for ref in $(git -C "$W" for-each-ref --format='%(refname:short)' refs/heads refs/remotes | grep -v '/HEAD$' | grep -E "(^|/)${pid}/[0-9]{3}-"); do
      for f in $(git -C "$W" ls-tree --name-only "$ref" -- "$dir/" 2>/dev/null | grep -E '/[0-9]{3}_[^/]*_prd\.md$'); do
        id="$(basename "$f" | cut -c1-3)"
        while read -r dq dt; do [ -n "$dq" ] && EDGES="$EDGES$dq $pid/$id"$'\n'; done < <(git -C "$W" show "$ref:$f" 2>/dev/null | dep_rows)
      done
    done
  done < <(ws_map "$W")
  if [ -n "$EDGES" ]; then
    CYC="$(printf '%s' "$EDGES" | sort -u | tsort 2>&1 >/dev/null | grep -v 'input contains a loop' | sed -E 's/^tsort:[[:space:]]*//' | tr '\n' ' ')"
    [ -n "$CYC" ] && echo "CYCLE: dependency loop among: $CYC— fix the 'Depends on' tables (product-manager); nothing in the loop can start"
  fi
  exit 0
fi

list_one "${1:?Usage: list_handoffs.sh <features_root> | --workspace [dir]}" 0
exit $?
