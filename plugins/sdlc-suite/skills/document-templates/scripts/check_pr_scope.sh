#!/usr/bin/env bash
# check_pr_scope.sh — CI check: one PR per change, every zone it touches labeled (protocol §16).
# Reference implementation; platform-engineer wires it as a REQUIRED status check (fitness
# function family "Change scope"). It is the real barrier: the local hook can't see shell writes.
#
#   check_pr_scope.sh [--base <ref>] [--branch <name>] [--labels "<l1>,<l2>"] [dir]
#
#   --base    ref to diff against (default: origin/<base_branch>, else <base_branch>)
#   --branch  source branch name (default: current branch; in CI pass the PR head ref)
#   --labels  the PR's labels, comma-separated (in CI: from the event payload). Without it
#             (a local run) missing labels are listed as NOTE, not as violations.
#
# Rules:
#   * A vertical change may touch the workspace and one or more projects in the same PR.
#     Never split one change into chained PRs.
#   * The branch is named by the change's MAIN zone: a project_id (<project_id>/<id>-<slug>)
#     or the workspace (<workspace_id>/<id>-<slug>); that zone owns the change's spec.
#   * Every zone the PR touches carries its kind label on the PR: app:<project_id>,
#     shared:<project_id without shared_prefix>, or ws (files outside every project).
#   * tools/quick/actions.sh (the workspace's quick actions catalog) counts as the zone of the
#     branch when a project adds its own actions there (quick_actions_guide.md).
# Exit: 0 = in scope; 1 = violations (listed); 2 = can't evaluate (not a git repo, bad branch).
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"
BASE_REF=""; BRANCH=""; LABELS=""; HAVE_LABELS=0; DIR="$PWD"
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE_REF="$2"; shift 2 ;; --branch) BRANCH="$2"; shift 2 ;;
    --labels) LABELS="$2"; HAVE_LABELS=1; shift 2 ;;
    *) DIR="$1"; shift ;;
  esac
done
R="$(ws_git_root "$DIR")"; [ -z "$R" ] && { echo "SCOPE_ERROR: not a git repo"; exit 2; }
W="$(ws_root_of "$R")"; [ -z "$W" ] && W="$R"
BB="$(ws_base_branch "$W")"
if [ -z "$BASE_REF" ]; then git -C "$R" rev-parse --verify -q "origin/$BB" >/dev/null && BASE_REF="origin/$BB" || BASE_REF="$BB"; fi
[ -z "$BRANCH" ] && BRANCH="$(git -C "$R" branch --show-current)"
OWNER="$(echo "$BRANCH" | sed -nE 's#^(.*/)?([A-Za-z0-9._-]+)/[0-9]{3}[-_].*#\2#p')"
[ -z "$OWNER" ] && { echo "SCOPE_ERROR: branch '$BRANCH' does not follow <main zone>/<id>-<slug>"; exit 2; }
WSID="$(get_from "$W/WORKSPACE.md" workspace_id)"; WSID="${WSID:-ws}"
SPFX="$(get_from "$W/WORKSPACE.md" shared_prefix)"
MAP="$(ws_map "$R")"
has_label() { split_list "$LABELS" | grep -qx "$1"; }
kind_label() {  # $1=project_id ("" = workspace)
  [ -z "$1" ] && { echo "ws"; return; }
  local ty; ty="$(echo "$MAP" | awk -F'\t' -v p="$1" '$1==p {print $4}' | head -1)"
  if [ "$ty" = "shared" ]; then echo "shared:${1#"$SPFX"}"; else echo "app:$1"; fi
}

if [ "$OWNER" = "$WSID" ] && [ -f "$W/WORKSPACE.md" ]; then MAIN_LABEL="ws"
else
  echo "$MAP" | awk -F'\t' -v p="$OWNER" '$1==p' | grep -q . || { echo "SCOPE_ERROR: branch prefix '$OWNER' is neither a project_id nor the workspace_id"; exit 2; }
  MAIN_LABEL="$(kind_label "$OWNER")"
fi

ZONES=""; N=0; QUICK_CATALOG="tools/quick/actions.sh"
while IFS= read -r f; do
  [ -z "$f" ] && continue; N=$((N+1))
  if [ "$f" = "$QUICK_CATALOG" ]; then z="$MAIN_LABEL"
  else
    p="$(ws_project_of "$R/$f" "$R")"
    if [ -z "$p" ]; then z="ws"; else z="$(kind_label "$(get_from "$p/SDLC.md" project_id)")"; fi
  fi
  case " $ZONES " in *" $z "*) ;; *) ZONES="$ZONES $z" ;; esac
done < <(git -C "$R" diff --name-only "$BASE_REF"...HEAD 2>/dev/null)
case " $ZONES " in *" $MAIN_LABEL "*) ;; *) [ -n "$ZONES" ] && echo "NOTE: the branch names '$OWNER' but the PR doesn't touch it; name the branch after the change's main zone" ;; esac

VIOL=0
for z in $ZONES; do
  if [ "$HAVE_LABELS" -eq 1 ]; then
    has_label "$z" || { echo "VIOLATION: the PR touches zone '$z' but doesn't carry the label '$z'"; VIOL=1; }
  else
    echo "NOTE: zone '$z' touched; the PR needs the label '$z'"
  fi
done
if [ "$VIOL" -ne 0 ]; then
  echo "SCOPE: FAIL — label every zone the change touches (one PR per change, protocol §16)."
  exit 1
fi
echo "SCOPE: OK — $N files, main zone '$MAIN_LABEL', zones:${ZONES:- none}"
exit 0
