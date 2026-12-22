#!/usr/bin/env bash
# check_overlap.sh — conflict preflight: what other work in flight could collide with mine (protocol §15b).
# Read-only. Run it BEFORE any technical step that edits the repo (plan, task, ADR, standards, CI,
# release files, merge). It never decides anything: the skill reports its findings to the user.
#
#   check_overlap.sh [--paths "<p1>,<p2/>"] [--branch <ref>] [--base <ref>] [--no-prs] [dir]
#
#   --paths    files or folders (trailing "/") the step is about to touch. Needed when the branch
#              has no diff yet (planning, a new task); added to what the branch already changed.
#   --branch   my branch (default: the current one). On the base branch only --paths count.
#   --base     ref to compare against (default: origin/<base_branch>, else <base_branch>).
#   --no-prs   don't ask GitHub for open PRs (default: use `gh` when it's installed and logged in).
#
# What "other work in flight" means: every local or remote branch with commits not in the base
# branch (a worktree's branch included) and every open PR targeting the base branch whose files
# differ from mine. Run `git fetch -q` first when there is a remote, or branches pushed by other
# sessions are invisible.
#
# Output (one line each):
#   CONFLICT  <ref> [PR #n] [worktree:<path>] [last:<date>] files: <a,b>   real textual merge conflict
#                                                      (git merge-tree between my branch and theirs)
#   SAME_FILE <ref> [PR #n] ... files: <a,b>           both touch the same file: conflict likely later
#   NEAR      <ref> [PR #n] ... dirs: <d1,d2>          same folder, different files: usually fine
#   INFO      lockfile <ref> ...                       only a lockfile in common: resolved without
#                                                      asking (protocol §15), not a finding
#   OVERLAP_CHECK: CLEAR | FOUND — <n> conflicting, <n> same-file, <n> near (of <N> branches/PRs)
# Exit: 0 = clear (NEAR and INFO don't count); 1 = CONFLICT or SAME_FILE found; 2 = can't evaluate.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
. "$SCRIPT_DIR/ws_lib.sh"
BASE_REF=""; ME=""; PATHS=""; USE_PRS=1; DIR="$PWD"
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE_REF="$2"; shift 2 ;; --branch) ME="$2"; shift 2 ;;
    --paths) PATHS="$2"; shift 2 ;; --no-prs) USE_PRS=0; shift ;;
    *) DIR="$1"; shift ;;
  esac
done
R="$(ws_git_root "$DIR")"; [ -z "$R" ] && { echo "OVERLAP_ERROR: not a git repo"; exit 2; }
W="$(ws_root_of "$R")"; [ -z "$W" ] && W="$R"
BB="$(ws_base_branch "$W")"
if [ "$BB" = "main" ] && [ ! -f "$W/WORKSPACE.md" ]; then
  # a plain project: base_branch lives in SDLC.md
  S="$(ws_project_of "$DIR" "$R" 2>/dev/null)"; [ -n "$S" ] && { v="$(get_from "$S/SDLC.md" base_branch)"; [ -n "$v" ] && BB="$v"; }
fi
if [ -z "$BASE_REF" ]; then git -C "$R" rev-parse --verify -q "origin/$BB" >/dev/null && BASE_REF="origin/$BB" || BASE_REF="$BB"; fi
git -C "$R" rev-parse --verify -q "$BASE_REF" >/dev/null || { echo "OVERLAP_ERROR: base '$BASE_REF' not found"; exit 2; }
[ -z "$ME" ] && ME="$(git -C "$R" branch --show-current)"
ME_LOCAL="${ME#origin/}"
BB_LOCAL="${BASE_REF#origin/}"

is_lock() { case "${1##*/}" in package-lock.json|pnpm-lock.yaml|yarn.lock|bun.lockb|bun.lock|Podfile.lock|Package.resolved|Cargo.lock|go.sum|poetry.lock|uv.lock|Gemfile.lock|composer.lock|gradle.lockfile|*.lockfile) return 0 ;; esac; return 1; }
is_featdoc() { case "${1##*/}" in [0-9][0-9][0-9]_*) return 0 ;; esac; return 1; }  # per-feature docs have unique names

# ---- my files: what my branch already changed + the paths the step is about to touch
MINE=""
if [ -n "$ME" ] && [ "$ME_LOCAL" != "$BB_LOCAL" ] && git -C "$R" rev-parse --verify -q "$ME" >/dev/null; then
  MINE="$(git -C "$R" diff --name-only "$BASE_REF"..."$ME" 2>/dev/null)"
fi
PLANNED="$(split_list "$PATHS")"
# a planned folder ("dir/") matches every file under it: expand it against the files others changed
is_mine() {  # $1=file
  local p
  echo "$MINE" | grep -qxF -- "$1" && return 0
  while IFS= read -r p; do
    [ -z "$p" ] && continue
    case "$p" in */) case "$1" in "$p"*) return 0 ;; esac ;; *) [ "$1" = "$p" ] && return 0 ;; esac
  done <<< "$PLANNED"
  return 1
}
if [ -z "$MINE" ] && [ -z "$PLANNED" ]; then
  echo "OVERLAP_CHECK: nothing to compare (no commits on '$ME' beyond $BASE_REF and no --paths). Pass --paths with what the step will touch."
  exit 2
fi
HAVE_COMMITS=0; [ -n "$MINE" ] && HAVE_COMMITS=1

# ---- other work in flight: branches ahead of the base, then open PRs
WT="$(git -C "$R" worktree list --porcelain 2>/dev/null | awk '/^worktree /{p=$2} /^branch /{sub("refs/heads/","",$2); print $2" "p}')"
PRS=""
if [ "$USE_PRS" -eq 1 ] && command -v gh >/dev/null 2>&1; then
  PRS="$(cd "$R" && gh pr list --state open --base "$BB_LOCAL" --limit 100 --json number,headRefName,isDraft,files \
        --jq '.[] | [.number, .headRefName, (if .isDraft then "draft" else "open" end), (.files | map(.path) | join(","))] | @tsv' 2>/dev/null)" || PRS=""
fi
pr_of() { echo "$PRS" | awk -F'\t' -v b="$1" '$2==b {print $1" "$3; exit}'; }

N=0; N_CONF=0; N_SAME=0; N_NEAR=0; SEEN=""
report() {  # $1=label (ref) $2=files-of-theirs (newline list) $3=prinfo "n state" or ""
  local ref="$1" theirs="$2" pri="$3" f d tag same="" lock="" near="" conf="" wt last extra
  N=$((N+1))
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    if is_mine "$f"; then if is_lock "$f"; then lock="$lock,$f"; else same="$same,$f"; fi; fi
  done <<< "$theirs"
  if [ "$HAVE_COMMITS" -eq 1 ] && git -C "$R" rev-parse --verify -q "$ref" >/dev/null; then
    conf="$(git -C "$R" merge-tree --write-tree --name-only "$ME" "$ref" 2>/dev/null | sed '1d' | sed '/^$/,$d' | grep -v -E '^(Auto-merging|CONFLICT|Merge)' | grep -v '^$' | tr '\n' ',')"
    conf="${conf%,}"
    # real conflicts in lockfiles alone are resolved without asking (§15)
    if [ -n "$conf" ]; then
      local keep="" c; while IFS= read -r c; do [ -n "$c" ] && ! is_lock "$c" && keep="$keep,$c"; done <<< "$(echo "$conf" | tr ',' '\n')"
      conf="${keep#,}"
    fi
  fi
  if [ -z "$same" ] && [ -z "$conf" ]; then
    # same folder, different files (skip per-feature documents, they never collide)
    while IFS= read -r f; do
      [ -z "$f" ] && continue; is_featdoc "$f" && continue; is_lock "$f" && continue
      d="$(dirname "$f")"; [ "$d" = "." ] && continue
      if echo "$MINE" | grep -q -E "^$(printf '%s' "$d" | sed 's/[][\.^$*+?(){}|/]/\\&/g')/[^/]+$" || echo "$PLANNED" | grep -q -E "^$(printf '%s' "$d" | sed 's/[][\.^$*+?(){}|/]/\\&/g')/"; then
        case ",$near," in *",$d/,"*) ;; *) near="$near,$d/" ;; esac
      fi
    done <<< "$theirs"
  fi
  wt="$(echo "$WT" | awk -v b="${ref#origin/}" '$1==b {print $2; exit}')"
  last="$(git -C "$R" log -1 --format=%cs "$ref" 2>/dev/null)"
  extra="${pri:+ PR #${pri% *} (${pri#* })}${wt:+ worktree:$wt}${last:+ last:$last}"
  same="${same#,}"; lock="${lock#,}"; near="${near#,}"
  if [ -n "$conf" ]; then N_CONF=$((N_CONF+1)); echo "CONFLICT  $ref$extra files: $conf"
  elif [ -n "$same" ]; then N_SAME=$((N_SAME+1)); echo "SAME_FILE $ref$extra files: $same"
  elif [ -n "$near" ]; then N_NEAR=$((N_NEAR+1)); echo "NEAR      $ref$extra dirs: $near"; fi
  [ -n "$lock" ] && echo "INFO      lockfile $ref$extra ($lock): resolved without asking (protocol §15)"
  return 0
}

for ref in $(git -C "$R" for-each-ref --format='%(refname:short)' refs/heads refs/remotes | grep -v '/HEAD$'); do
  l="${ref#origin/}"
  [ "$l" = "$BB_LOCAL" ] || [ "$l" = "$ME_LOCAL" ] && continue
  case "$ref" in origin) continue ;; esac
  case " $SEEN " in *" $l "*) continue ;; esac; SEEN="$SEEN $l"
  [ "$(git -C "$R" rev-list --count "$BASE_REF..$ref" 2>/dev/null || echo 0)" -gt 0 ] || continue
  # prefer the local copy of a branch when both exist
  use="$ref"; git -C "$R" rev-parse --verify -q "refs/heads/$l" >/dev/null && use="$l"
  theirs="$(git -C "$R" diff --name-only "$BASE_REF"..."$use" 2>/dev/null)"
  report "$use" "$theirs" "$(pr_of "$l")"
done
# open PRs whose branch this clone doesn't know (not fetched, or from a fork)
while IFS=$'\t' read -r num head state files; do
  [ -z "$num" ] && continue
  case " $SEEN " in *" $head "*) continue ;; esac; SEEN="$SEEN $head"
  [ "$head" = "$ME_LOCAL" ] && continue
  report "PR-branch:$head" "$(echo "$files" | tr ',' '\n')" "$num $state"
done <<< "$PRS"

if [ $((N_CONF + N_SAME)) -eq 0 ]; then
  echo "OVERLAP_CHECK: CLEAR — no conflicting work among $N other branches/PRs$([ "$N_NEAR" -gt 0 ] && echo " ($N_NEAR near)")"
  exit 0
fi
echo "OVERLAP_CHECK: FOUND — $N_CONF conflicting, $N_SAME same-file, $N_NEAR near (of $N other branches/PRs). Tell the user before editing (protocol §15b)."
exit 1
