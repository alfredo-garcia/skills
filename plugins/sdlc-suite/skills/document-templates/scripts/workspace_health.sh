#!/usr/bin/env bash
# workspace_health.sh — evidence for tech-lead Mode H (workspace health review), ONLY on request.
#
#   workspace_health.sh [dir]
#
# Collects the signals of degradation across the workspace (protocol §16):
#   * T2 deviations per surface (and surfaces where several apps deviate: "baseline to review")
#   * pins expired or expiring within 30 days, majors behind / unsupported
#   * deprecated items in shared contracts (usage must be checked with the stack's tooling)
#   * dated exceptions in Enforcement Maps (§17 rows with a date already past)
#   * Phase 0 lines in "review needed"
#   * features BLOCKED_BY and dependency cycles
# Read-only; it prints evidence, tech-lead writes the report.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"
START="$(cd "${1:-$PWD}" && pwd -P)"
W="$(ws_root_of "$START")"
[ -z "$W" ] && { echo "NO_WORKSPACE"; exit 2; }
T="$(today)"; SOON="$(date -d '+30 days' +%Y-%m-%d 2>/dev/null || date -v+30d +%Y-%m-%d 2>/dev/null || echo "$T")"
echo "== Workspace health evidence ($T) =="

echo; echo "--- T2 deviations ---"
DEV="$(bash "$SCRIPT_DIR/workspace_registry.sh" "$W" | awk '/^PROJECT:/{p=$2} /^  deviation:/{sub(/^  deviation: /,""); print p" · "$0}')"
if [ -z "$DEV" ]; then echo "(none)"; else
  echo "$DEV"
  echo "$DEV" | awk -F' · ' '{print $2}' | sort | uniq -c | awk '$1>=2{$1=$1; print "BASELINE_TO_REVIEW: surface \""substr($0, index($0,$2))"\" has "$1" deviating apps"}'
fi

echo; echo "--- Pins ---"
NP=0
while IFS= read -r f; do
  pid="$(get_from "$f" project_id)"
  while IFS= read -r pin; do
    [ -z "$pin" ] && continue; NP=$((NP+1))
    path="$(echo "$pin" | awk '{print $1}')"; range="$(echo "$pin" | awk '{print $2}')"
    rev="$(echo "$pin" | grep -oE 'review:[0-9]{4}-[0-9]{2}-[0-9]{2}' | cut -d: -f2)"
    st="ok"; [ -z "$rev" ] && st="NO_REVIEW_DATE"
    [ -n "$rev" ] && [[ "$rev" < "$T" ]] && st="PIN_EXPIRED"
    [ -n "$rev" ] && [ "$st" = "ok" ] && [[ "$rev" < "$SOON" ]] && st="EXPIRES_SOON"
    sd="$W/$path"; sdocs="$(get_from "$sd/SDLC.md" docs_root)"
    cur="$(grep -m1 -oiE '^>[[:space:]]*Current version:[[:space:]]*[0-9]+\.[0-9]+\.[0-9]+' "$sd/${sdocs:-docs}/contract.md" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
    pm="$(echo "$range" | grep -oE '[0-9]+' | head -1)"; cm="${cur%%.*}"
    [ -n "$pm" ] && [ -n "$cm" ] && [ $((cm - pm)) -ge 2 ] && st="$st UNSUPPORTED_MAJOR"
    echo "$pid → $path $range (review ${rev:-?}; current ${cur:-?}): $st"
  done < <(ws_pins "$f")
done < <(ws_projects "$W")
[ "$NP" -eq 0 ] && echo "(no pins: everyone on latest)"

echo; echo "--- Deprecated in shared contracts (check usage in consumers) ---"
ND=0
while IFS= read -r f; do
  [ "$(get_from "$f" type)" = "shared" ] || continue
  P="$(dirname "$f")"; c="$P/$(get_from "$f" docs_root | sed 's/^$/docs/')/contract.md"
  [ -f "$c" ] || continue
  grep -niE 'deprecated' "$c" | sed "s|^|$(get_from "$f" project_id): |" && ND=1
done < <(ws_projects "$W")
[ "$ND" -eq 0 ] && echo "(none)"

echo; echo "--- Dated exceptions in Enforcement Maps (§17) ---"
WSD="$(get_from "$W/WORKSPACE.md" docs_root)"; WSD="${WSD:-docs}"
EXC="$( { echo "$W/$WSD/architecture/tech_baseline.md"
  ws_projects "$W" | while read -r f; do d="$(get_from "$f" docs_root)"; echo "$(dirname "$f")/${d:-docs}/context/tech_standards.md"; done; } \
  | while read -r ts; do
      [ -f "$ts" ] || continue
      awk '/^##[[:space:]]+17\.?[[:space:]]+Enforcement Map/{f=1;next} /^##[[:space:]]/{f=0} f' "$ts" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' | while read -r dt; do
        [[ "$dt" < "$T" ]] && echo "EXPIRED_EXCEPTION: ${ts#$W/} has a §17 date $dt in the past"
      done
    done | sort -u )"
NE=0; [ -n "$EXC" ] && { echo "$EXC"; NE=1; }
[ "$NE" -eq 0 ] && echo "(none)"

echo; echo "--- Review needed ---"
grep -HnE '^[[:space:]]*-[[:space:]]+[a-z_]+:[[:space:]]*review needed' "$W/WORKSPACE.md" $(ws_projects "$W") 2>/dev/null | sed "s|^$W/||" || echo "(none)"

echo; echo "--- Blocked features and cycles ---"
bash "$SCRIPT_DIR/workspace_board.sh" "$W" | grep -E 'BLOCKED_BY' || echo "(no blocked features in flight)"
bash "$SCRIPT_DIR/list_handoffs.sh" --workspace "$W" | grep -E '^CYCLE' || true

echo; echo "--- Duplication between apps ---"
echo "Run the duplication check of the workspace Enforcement Map (non-blocking family) and attach its latest report."
echo "== end =="
exit 0
