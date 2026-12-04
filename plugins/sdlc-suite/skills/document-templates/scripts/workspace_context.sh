#!/usr/bin/env bash
# workspace_context.sh — Step 0 for a WORKSPACE session (protocol §16): a session opened at the
# repo root, in a workspace area (.github, platform, tools, the workspace docs) or anywhere
# outside every project. project_context.sh delegates here automatically in that case.
#
#   workspace_context.sh [dir]
#
# Prints the WORKSPACE.md configuration, the workspace Phase 0 (W.1–W.5), the baseline
# documents, the workspace areas, the workspace changes (ws/<id>), the project registry and
# git state. Read-only.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"
START="$(cd "${1:-$PWD}" && pwd -P)"
W="$(ws_root_of "$START")"
if [ -z "$W" ]; then
  echo "NO_WORKSPACE: no WORKSPACE.md in the repo root or above $START"
  echo "-> Offer Workspace Init (protocol §16) if this repo will hold several projects, or Project Init (§7) for a single project."
  exit 2
fi
WC="$W/WORKSPACE.md"
g() { get_from "$WC" "$1"; }
DOCS_REL="$(g docs_root)"; DOCS_REL="${DOCS_REL:-docs}"; D="$W/$DOCS_REL"
CH_REL="$(g changes_root)"; CH_REL="${CH_REL:-docs/changes}"
WSID="$(g workspace_id)"; WSID="${WSID:-ws}"
echo "== SDLC workspace context =="
echo "WORKSPACE_ROOT: $W"
echo "TEMPLATES:      $(cd "$SCRIPT_DIR/.." && pwd -P)"
echo "workspace_id:   $WSID   (branches and change ids: $WSID/<id>-<slug>)"
echo "name:           $(g name | sed 's/^$/<MISSING>/')"
echo "docs_language:  $(g docs_language | sed 's/^$/<MISSING>/')"
echo "rigor:          $(g rigor | sed 's/^$/personal/')   (default for new projects)"
echo "docs_root:      $DOCS_REL     changes_root: $CH_REL"
echo "apps_root:      $(g apps_root | sed 's/^$/apps/')     shared_root: $(g shared_root | sed 's/^$/shared/')     shared_prefix: $(g shared_prefix | sed 's/^$/<none>/')"
echo "workspace_areas: root files, $DOCS_REL, .github$(split_list "$(g workspace_areas)" | grep -v '^\.github$' | sed 's/^/, /' | tr -d '\n')"
echo "versioning:     shared_support_window=$(g shared_support_window | sed 's/^$/6m/')  pin_max_duration=$(g pin_max_duration | sed 's/^$/6m/')"
echo "ci:             ci_mode=$(g ci_mode | sed 's/^$/per_task/')  ci_nightly=$(g ci_nightly | sed 's/^$/off/')"
TD="$(g technical_decisions)"; TD="${TD:-user}"
if [ "$TD" = "auto" ] && ! sed -n '/^## Decision mode log/,/^## /p' "$WC" | grep -E '^[[:space:]]*-[[:space:]]+[0-9]{4}-' | tail -1 | grep -qE ':[[:space:]]*auto,[[:space:]]*requested by'; then
  TD="user  <WARNING: 'auto' without a matching last log entry; treat as 'user' (protocol §14)>"
fi
echo "technical_decisions: $TD"
echo
echo "--- Phase 0 (workspace) ---"
for k in strategy tech_baseline ui_baseline platform_common release_policy; do echo "$k: $(g $k | sed 's/^$/pending/')"; done
echo
echo "--- Workspace documents ---"
show() { if [ -f "$2" ]; then echo "FOUND    $1: ${2#$W/}"; else echo "MISSING  $1: ${2#$W/}"; fi; }
show "Strategy (W.1)         " "$D/strategy/strategy.md"
show "Tech baseline (W.2)    " "$D/architecture/tech_baseline.md"
[ -d "$D/architecture/tech_baseline" ] && find "$D/architecture/tech_baseline" -maxdepth 1 -name '*.md' | sort | sed "s|^$W/|FOUND    Tech baseline surface : |"
show "Reference architecture " "$D/architecture/reference_architecture.md"
show "UI baseline (W.3)      " "$D/design/ui_baseline.md"
show "Platform common (W.4)  " "$D/platform/platform_common.md"
show "Release policy (W.5)   " "$D/release/release_policy.md"
if [ -f "$D/architecture/tech_baseline.md" ]; then
  grep -qE '^##[[:space:]]+17\.?[[:space:]]+Enforcement Map' "$D/architecture/tech_baseline.md" && echo "         Enforcement Map (§17): present" || echo "         Enforcement Map (§17): MISSING (tech-lead Mode E)"
fi
[ -d "$D/architecture/adr" ] && echo "Workspace ADRs: $(find "$D/architecture/adr" -maxdepth 1 -type f -name '*.md' | wc -l | tr -d ' ')"
echo
echo "--- Workspace changes ($CH_REL) ---"
if [ -d "$W/$CH_REL" ]; then
  found=0
  for c in "$W/$CH_REL"/[0-9][0-9][0-9]_*.md; do
    [ -f "$c" ] || continue; found=1
    st="$(grep -m1 -oiE '^>[[:space:]]*Status:[[:space:]]*[A-Za-z ]+' "$c" | sed -E 's/^>[[:space:]]*Status:[[:space:]]*//')"
    echo "$WSID/$(basename "$c" | cut -c1-3)  $(basename "$c")  [${st:-no status}]"
  done
  [ "$found" -eq 0 ] && echo "(none)"
else echo "(changes root does not exist yet)"; fi
echo
bash "$SCRIPT_DIR/workspace_registry.sh" "$W" | sed '1,2d'
echo
echo "--- Work tracking ---"
echo "work_tracker: $(g work_tracker | sed 's/^$/none/')   decision_label: $(g decision_label | sed 's/^$/needs-decision/')   decision_assignee: $(g decision_assignee | sed 's/^$/<none>/')"
echo "labels: app:<project_id>, shared:<domain>, ws (one per issue, protocol §13)"
echo
echo "--- Git ---"
if git -C "$W" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "current branch: $(git -C "$W" branch --show-current 2>/dev/null)   base: $(ws_base_branch "$W")"
else echo "not a git repo"; fi
echo "== end =="
exit 0
