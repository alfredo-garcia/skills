#!/usr/bin/env bash
# check_pr_scope.sh — CI check: a PR only touches the project its branch names (protocol §10, §16).
# Reference implementation; platform-engineer wires it as a REQUIRED status check (fitness
# function family "Project scope"). It is the real barrier: the local hook can't see shell writes.
#
#   check_pr_scope.sh [--base <ref>] [--branch <name>] [--labels "<l1>,<l2>"] [dir]
#
#   --base    ref to diff against (default: origin/<base_branch>, else <base_branch>)
#   --branch  source branch name (default: current branch; in CI pass the PR head ref)
#   --labels  the PR's labels, comma-separated (in CI: from the event payload)
#
# Rules:
#   * The branch prefix names the owner: a project_id (<project_id>/<id>-<slug>) or the workspace
#     (<workspace_id>/<id>-<slug>). Every changed file must belong to that owner: files under a
#     folder with SDLC.md belong to that project; every other file belongs to the workspace.
#   * Exception "consumer migration": a branch of a SHARED project with the PR label
#     `migration:consumers` may touch projects that declare it in shared_deps, if the shared
#     feature's PRD says `> Consumer migration: yes`; the PR must also carry `risk:high`.
#   * Exception "quick actions catalog": a project's PR may touch tools/quick/actions.sh, the
#     workspace's one catalog of manual commands (quick_actions_guide.md), to add or change its
#     own actions. The runner and anything else under tools/ stay workspace-only.
# Exit: 0 = in scope; 1 = violations (listed); 2 = can't evaluate (not a git repo, bad branch).
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"
BASE_REF=""; BRANCH=""; LABELS=""; DIR="$PWD"
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE_REF="$2"; shift 2 ;; --branch) BRANCH="$2"; shift 2 ;; --labels) LABELS="$2"; shift 2 ;;
    *) DIR="$1"; shift ;;
  esac
done
R="$(ws_git_root "$DIR")"; [ -z "$R" ] && { echo "SCOPE_ERROR: not a git repo"; exit 2; }
W="$(ws_root_of "$R")"; [ -z "$W" ] && W="$R"
BB="$(ws_base_branch "$W")"
if [ -z "$BASE_REF" ]; then git -C "$R" rev-parse --verify -q "origin/$BB" >/dev/null && BASE_REF="origin/$BB" || BASE_REF="$BB"; fi
[ -z "$BRANCH" ] && BRANCH="$(git -C "$R" branch --show-current)"
OWNER="$(echo "$BRANCH" | sed -nE 's#^(.*/)?([A-Za-z0-9._-]+)/[0-9]{3}[-_].*#\2#p')"
FID="$(echo "$BRANCH" | sed -nE 's#^(.*/)?[A-Za-z0-9._-]+/([0-9]{3})[-_].*#\2#p')"
[ -z "$OWNER" ] && { echo "SCOPE_ERROR: branch '$BRANCH' does not follow <owner>/<id>-<slug>"; exit 2; }
WSID="$(get_from "$W/WORKSPACE.md" workspace_id)"; WSID="${WSID:-ws}"
MAP="$(ws_map "$R")"
has_label() { split_list "$LABELS" | grep -qx "$1"; }

OWNER_KIND="project"; OWNER_REL=""; OWNER_TYPE=""
if [ "$OWNER" = "$WSID" ] && [ -f "$W/WORKSPACE.md" ]; then OWNER_KIND="workspace"
else
  line="$(echo "$MAP" | awk -F'\t' -v p="$OWNER" '$1==p' | head -1)"
  [ -z "$line" ] && { echo "SCOPE_ERROR: branch prefix '$OWNER' is neither a project_id nor the workspace_id"; exit 2; }
  OWNER_REL="$(echo "$line" | cut -f2)"; OWNER_TYPE="$(echo "$line" | cut -f4)"; OWNER_FR="$(echo "$line" | cut -f3)"
fi

MIGRATION=0
if [ "$OWNER_TYPE" = "shared" ] && has_label "migration:consumers"; then
  prd="$(ls "$R/$OWNER_REL/$OWNER_FR/${FID}"_*_prd.md 2>/dev/null | head -1)"
  if [ -n "$prd" ] && head -40 "$prd" | grep -qiE '^>[[:space:]]*Consumer migration:[[:space:]]*yes'; then MIGRATION=1
  else echo "NOTE: label migration:consumers present but the PRD of $OWNER/$FID lacks '> Consumer migration: yes'"; fi
  [ "$MIGRATION" -eq 1 ] && ! has_label "risk:high" && { echo "VIOLATION: a consumer migration PR must carry the label risk:high"; VIOL=1; }
fi

VIOL="${VIOL:-0}"; N=0; QUICK_CATALOG="tools/quick/actions.sh"; QUICK_TOUCHED=0
while IFS= read -r f; do
  [ -z "$f" ] && continue; N=$((N+1))
  p="$(ws_project_of "$R/$f" "$R")"
  if [ -z "$p" ]; then fo="$WSID"; fk="workspace"; else fo="$(get_from "$p/SDLC.md" project_id)"; fk="project"; fi
  if [ "$OWNER_KIND" = "workspace" ]; then
    [ "$fk" = "workspace" ] && continue
  else
    [ "$fk" = "project" ] && [ "$fo" = "$OWNER" ] && continue
    [ "$fk" = "workspace" ] && [ "$f" = "$QUICK_CATALOG" ] && { QUICK_TOUCHED=1; continue; }
    if [ "$MIGRATION" -eq 1 ] && [ "$fk" = "project" ]; then
      split_list "$(get_from "$p/SDLC.md" shared_deps)" | sed 's/@.*//; s#/$##' | grep -qx "$OWNER_REL" && continue
    fi
  fi
  echo "VIOLATION: $f belongs to '$fo' ($fk), but branch '$BRANCH' belongs to '$OWNER'"
  VIOL=1
done < <(git -C "$R" diff --name-only "$BASE_REF"...HEAD 2>/dev/null)
if [ "$VIOL" -ne 0 ]; then
  echo "SCOPE: FAIL — split the change: one PR per project (a change in another project is another feature there)."
  exit 1
fi
[ "$QUICK_TOUCHED" -eq 1 ] && echo "NOTE: $QUICK_CATALOG (workspace quick actions catalog) changed; allowed for a project's own actions"
echo "SCOPE: OK — $N files, all owned by '$OWNER'${MIGRATION:+$( [ "$MIGRATION" -eq 1 ] && echo ' (consumer migration)')}"
exit 0
