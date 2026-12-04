#!/usr/bin/env bash
# workspace_registry.sh — the registry of every project in a workspace (protocol §16), GENERATED
# from each project's SDLC.md. There is never a hand-written registry table.
#
#   workspace_registry.sh [dir]
#
# One block per project: id, type (and shared layer), path, rigor (inherited or own), surfaces,
# Phase 0 summary, shared dependencies (latest or pinned) and T2 deviations from the baseline
# (rows of the "Deviations" section of its tech_standards.md). Read-only.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"
START="$(cd "${1:-$PWD}" && pwd -P)"
W="$(ws_root_of "$START")"
[ -z "$W" ] && { echo "NO_WORKSPACE: no WORKSPACE.md in the repo root or above $START"; exit 2; }
WC="$W/WORKSPACE.md"
echo "== Workspace registry (generated from SDLC.md files) =="
echo "WORKSPACE_ROOT: $W"
N=0; NAPP=0; NSH=0
while IFS= read -r f; do
  [ -z "$f" ] && continue
  N=$((N+1))
  pid="$(get_from "$f" project_id)"; ty="$(get_from "$f" type)"; ty="${ty:-app}"
  [ "$ty" = "shared" ] && NSH=$((NSH+1)) || NAPP=$((NAPP+1))
  rig="$(get_from "$f" rigor)"; rnote=""; [ -z "$rig" ] && { rig="$(get_from "$WC" rigor)"; rnote=" (inherited)"; }
  layer=""; [ "$ty" = "shared" ] && layer=" layer:$(get_from "$f" shared_layer | sed 's/^$/<missing>/')"
  P="$(dirname "$f")"; rel="${P#$W/}"
  echo
  echo "PROJECT: ${pid:-<no project_id>}  type:$ty$layer  path:$rel  rigor:${rig:-personal}$rnote"
  echo "  surfaces: $(get_from "$f" surfaces | sed 's/^$/<missing>/')"
  ph=""; for k in product_vision tech_foundations ui_foundations platform_foundations release_process; do
    v="$(get_from "$f" "$k")"; v="${v%% (*}"; ph="$ph $k=${v:-pending}"; done
  echo "  phase0:$ph"
  deps="$(split_list "$(get_from "$f" shared_deps)")"
  if [ -n "$deps" ]; then
    while IFS= read -r d; do
      p="${d%@*}"; pin="$(ws_pins "$f" | awk -v x="$p" '$1==x' | head -1)"
      if [ -n "$pin" ]; then echo "  uses: $p  pinned $(echo "$pin" | awk '{print $2, $3}')"; else echo "  uses: $p  latest"; fi
    done <<< "$deps"
  fi
  dr="$(get_from "$f" docs_root)"; ts="$P/${dr:-docs}/context/tech_standards.md"
  if [ -f "$ts" ]; then
    awk 'tolower($0) ~ /^##[[:space:]]+.*deviations/{f=1;next} /^##[[:space:]]/{f=0} f && /^\|/ && !/^\|[- |]+\|$/' "$ts" | tail -n +2 \
      | sed -E 's/^\|[[:space:]]*//; s/[[:space:]]*\|[[:space:]]*/ · /g; s/ · $//' | sed 's/^/  deviation: /'
  fi
done < <(ws_projects "$W")
echo
echo "TOTAL: $N projects ($NAPP apps, $NSH shared)"
exit 0
