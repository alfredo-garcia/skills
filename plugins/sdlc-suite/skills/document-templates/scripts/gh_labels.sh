#!/usr/bin/env bash
# gh_labels.sh — the SDLC suite's GitHub labels (work_tracking_guide.md §3).
# Default: prints the gh commands (dry run). With --apply: creates/updates them (idempotent, --force).
# With --workspace (protocol §16): also the kind labels `ws`, `app:<project_id>` and
# `shared:<domain>` (project_id without the workspace shared_prefix) for every project.
# Run --apply only after the user approves. Requires gh, authenticated, inside the project's repo.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"
APPLY=0; WSMODE=0
for a in "$@"; do case "$a" in --apply) APPLY=1 ;; --workspace) WSMODE=1 ;; esac; done
# The decision label comes from SDLC.md (decision_label), searched upward from the current directory.
DL="needs-decision"; d="$PWD"
while :; do
  if [ -f "$d/SDLC.md" ]; then
    v="$(grep -m1 -E '^[[:space:]]*-[[:space:]]+decision_label:' "$d/SDLC.md" | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]+#.*$//; s/[[:space:]]+$//')"
    [ -n "$v" ] && DL="$v"; break
  fi
  [ "$d" = "/" ] && break; d="$(dirname "$d")"
done
W="$(ws_root_of "$PWD")"
if [ -n "$W" ] && [ -z "$(get_from "$(ws_project_of "$PWD" "$W")/SDLC.md" decision_label 2>/dev/null)" ]; then
  v="$(get_from "$W/WORKSPACE.md" decision_label)"; [ -n "$v" ] && DL="$v"
fi
LABELS="feature:1D76DB story:5319E7 task:0E8A16 bug:D73A4A tech-debt:B60205 chore:C5DEF5 idea:FBCA04 phase-0:006B75
role:pm:BFD4F2 role:tech-lead:BFD4F2 role:qa:BFD4F2 role:eng:BFD4F2 role:ux:BFD4F2 role:platform:BFD4F2 role:release:BFD4F2 role:docs:BFD4F2
needs-triage:EDEDED in-progress:0052CC blocked:B60205 ${DL}:FF7619 risk:high:B60205 sdlc:5A5A5A
initiative:8250DF migration:consumers:D93F0B"
if [ "$WSMODE" -eq 1 ] && [ -n "$W" ]; then
  SPFX="$(get_from "$W/WORKSPACE.md" shared_prefix)"
  LABELS="$LABELS ws:000000"
  while IFS=$'\t' read -r pid rel fr ty; do
    [ -z "$pid" ] && continue
    if [ "$ty" = "shared" ]; then LABELS="$LABELS shared:${pid#$SPFX}:C2E0C6"; else LABELS="$LABELS app:${pid}:FEF2C0"; fi
  done < <(ws_map "$W")
fi
for entry in $LABELS; do
  color="${entry##*:}"; name="${entry%:*}"
  cmd=(gh label create "$name" --color "$color" --force)
  if [ "$APPLY" -eq 1 ]; then "${cmd[@]}" >/dev/null && echo "ok      $name" || echo "FAILED  $name"
  else printf '%q ' "${cmd[@]}"; echo; fi
done
[ "$APPLY" -eq 0 ] && echo "# dry run; re-run with --apply after the user approves"
exit 0
