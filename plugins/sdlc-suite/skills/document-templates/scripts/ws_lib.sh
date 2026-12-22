#!/usr/bin/env bash
# ws_lib.sh — helpers shared by the SDLC scripts (sourced, never run directly).
# Read-only: nothing here creates, modifies or deletes files.

# "- key: value" lines; strips trailing " # comment" and surrounding whitespace.
get_from() {  # $1=file $2=key
  local line
  line="$(grep -m1 -E "^[[:space:]]*-[[:space:]]+$2:" "$1" 2>/dev/null)" || { echo ""; return; }
  line="${line#*:}"
  line="${line%% \#*}"
  echo "$line" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//'
}
split_list() { echo "$1" | tr ',' '\n' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v -E '^(none)?$'; }
is_safe_rel() {  # relative, no .., not absolute
  case "$1" in /*|~*) return 1 ;; esac
  case "/$1/" in */../*) return 1 ;; esac
  return 0
}

# Git root of a directory (physical path), or empty.
ws_git_root() {
  local g; g="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 0
  [ -n "$g" ] && (cd "$g" && pwd -P)
}

# Workspace root: the git root if it holds WORKSPACE.md, else the nearest WORKSPACE.md upward.
ws_root_of() {  # $1=dir
  local g d; g="$(ws_git_root "$1")"
  if [ -n "$g" ] && [ -f "$g/WORKSPACE.md" ]; then echo "$g"; return; fi
  d="$1"
  while :; do
    [ -f "$d/WORKSPACE.md" ] && { echo "$d"; return; }
    [ "$d" = "/" ] && return
    d="$(dirname "$d")"
  done
}

# Every project (folder with SDLC.md) under a root, depth <= 5, one SDLC.md path per line.
ws_projects() {  # $1=root
  find "$1" -maxdepth 6 \( -name node_modules -o -name .git \) -prune -o -type f -name SDLC.md -print 2>/dev/null | sort
}

# Project root (folder with SDLC.md) owning a path, or empty.
ws_project_of() {  # $1=path (file or dir, may not exist) $2=stop dir (workspace/git root)
  local d="$1"
  [ -d "$d" ] || d="$(dirname "$d")"
  while :; do
    [ -f "$d/SDLC.md" ] && { echo "$d"; return; }
    [ "$d" = "$2" ] || [ "$d" = "/" ] && return
    d="$(dirname "$d")"
  done
}

# Pins of an SDLC.md: lines "- pin: <path> <range> review:YYYY-MM-DD reason: ..."
ws_pins() { grep -E '^[[:space:]]*-[[:space:]]+pin:' "$1" 2>/dev/null | sed -E 's/^[^:]*:[[:space:]]*//'; }

today() { date +%Y-%m-%d; }

# ---------- Workspace map and cross-project dependencies (protocol §15–§16) ----------

# One line per project: "<project_id>\t<path relative to $1>\t<features_root>\t<type>"
ws_map() {  # $1=workspace/git root
  local f pid rel fr ty
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    pid="$(get_from "$f" project_id)"; [ -z "$pid" ] && continue
    rel="$(dirname "${f#$1/}")"; [ "$rel" = "$1" ] && rel="."
    fr="$(get_from "$f" features_root)"; fr="${fr:-docs/features}"
    ty="$(get_from "$f" type)"; ty="${ty:-app}"
    printf '%s\t%s\t%s\t%s\n' "$pid" "$rel" "$fr" "$ty"
  done < <(ws_projects "$1")
}

ws_base_branch() {  # $1=workspace root
  local b; b="$(get_from "$1/WORKSPACE.md" base_branch)"; echo "${b:-main}"
}

# The ref to read the base branch from: origin/<base> when it exists (in a monorepo with worktrees
# the main checkout's local branch often lags behind the remote), the local branch otherwise.
ws_base_ref() {  # $1=workspace root (or any dir in its repo)
  local b; b="$(ws_base_branch "$1")"
  if git -C "$1" rev-parse -q --verify "refs/remotes/origin/$b^{commit}" >/dev/null 2>&1; then echo "origin/$b"
  else echo "$b"; fi
}

# Dependencies declared in a PRD/handoff text (stdin): rows "| <pid>/<NNN> | hard|contract | …"
# Prints "<qualified-id> <type>"; a row without a valid type counts as hard.
dep_rows() {
  grep -E '^\|[[:space:]]*`?[A-Za-z0-9._-]+/[0-9]{3}`?[[:space:]]*\|' \
  | sed -E 's/^\|[[:space:]]*`?([A-Za-z0-9._-]+\/[0-9]{3})`?[[:space:]]*\|[[:space:]]*`?([A-Za-z]*)`?.*/\1 \2/' \
  | awk '{t=tolower($2); if (t!="contract") t="hard"; print $1, t}' | sort -u
}

# Is a dependency satisfied?  $1=qualified id  $2=hard|contract  $3=workspace root
# hard:     its PRD (or workspace change doc) exists on the base branch = merged (feature docs live
#           only on the feature branch until merge, protocol §15).
# contract: its PRD says "Status: Approved" on any branch (to START building); merge still needs hard.
# Prints OK, or a reason.
# feature_merged W dir id base → 0 when the feature's code is merged into base: its PRD is there and,
# if that PRD carries a "Handoff: ready for development" line, its impl plan or a Verified test plan is
# there too. A PRD that reached the base branch alone (a docs-only merge before the code) doesn't count.
feature_merged() {
  local W="$1" dir="$2" id="$3" base="$4" files prd tp
  files="$(git -C "$W" ls-tree --name-only "$base" -- "$dir/" 2>/dev/null | grep -E "/${id}_[^/]*\.md$")"
  prd="$(echo "$files" | grep -E '_prd\.md$' | head -1)"
  [ -z "$prd" ] && return 1
  git -C "$W" show "$base:$prd" 2>/dev/null | head -40 | grep -iE '^>[[:space:]]*Handoff:' | grep -qi 'ready for development' || return 0
  echo "$files" | grep -qE '_impl_plan\.md$' && return 0
  tp="$(echo "$files" | grep -E '_test_plan\.md$' | head -1)"
  [ -n "$tp" ] && git -C "$W" show "$base:$tp" 2>/dev/null | head -20 | grep -qiE '^>[[:space:]]*Status:[[:space:]]*Verified' && return 0
  return 1
}

dep_state() {
  local q="$1" ty="$2" W="$3" pid id base line rel fr wsid ref f
  pid="${q%/*}"; id="${q#*/}"; base="$(ws_base_ref "$W")"
  wsid="$(get_from "$W/WORKSPACE.md" workspace_id)"; wsid="${wsid:-ws}"
  if [ "$pid" = "$wsid" ]; then
    rel="."; fr="$(get_from "$W/WORKSPACE.md" changes_root)"; fr="${fr:-docs/changes}"
    f="$(git -C "$W" ls-tree --name-only "$base" -- "$fr/" 2>/dev/null | grep -E "/${id}_[^/]*\.md$" | head -1)"
    [ -n "$f" ] && { echo OK; return; }
    echo "pending merge (workspace change)"; return
  fi
  line="$(ws_map "$W" | awk -F'\t' -v p="$pid" '$1==p' | head -1)"
  [ -z "$line" ] && { echo "unknown project '$pid'"; return; }
  rel="$(echo "$line" | cut -f2)"; fr="$(echo "$line" | cut -f3)"
  local dir="$fr"; [ "$rel" != "." ] && dir="$rel/$fr"
  if feature_merged "$W" "$dir" "$id" "$base"; then echo OK; return; fi
  if [ "$ty" = "contract" ]; then
    for ref in $(git -C "$W" for-each-ref --format='%(refname:short)' refs/heads refs/remotes | grep -v '/HEAD$'); do
      f="$(git -C "$W" ls-tree --name-only "$ref" -- "$dir/" 2>/dev/null | grep -E "/${id}_[^/]*_prd\.md$" | head -1)"
      [ -z "$f" ] && continue
      git -C "$W" show "$ref:$f" 2>/dev/null | head -40 | grep -qiE '^>[[:space:]]*Status:[[:space:]]*Approved' && { echo OK; return; }
    done
    echo "contract not approved yet"; return
  fi
  echo "pending merge"
}
