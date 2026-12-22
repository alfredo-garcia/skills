#!/usr/bin/env bash
# gh_board_sync.sh — keeps the GitHub tracker in line with the documents (work_tracking_guide.md §5b).
#
#   gh_board_sync.sh --issues 12,15 [--apply]    # the issues a skill touched (+ their parents)
#   gh_board_sync.sh --all [--apply]             # every SDLC issue of the repo (tech-lead Mode H)
#
# Options: --dir <path> (default: current directory) · --state-file <json> (offline: read the
# GitHub state from a file instead of gh; used by the tests) · --dump-state <json> (write the
# live state it read) · --repo <owner/name> (override github_repo).
#
# Default is a DRY RUN: it prints the desired state and the changes, and touches nothing. With
# --apply it makes the changes. Idempotent: a second run finds nothing to change.
#
# From the documents (never from the issues' own text) it recalculates, per issue:
#   * board Status (backlog / planned / in_progress / blocked / in_review / done) and the
#     project field (from the kind label), adding the issue to the board when it isn't there;
#   * the state labels `in-progress` / `blocked`;
#   * the native "blocked by" relations of features (Phase 0 gates, `hard`/`contract`
#     dependencies) and of Phase 0 steps (the gate table, protocol §8);
#   * closing Phase 0 steps whose line is approved/waived/n/a on the base branch, and Phase 0
#     parents whose children are all closed.
# Sources: the Phase 0 lines of SDLC.md / WORKSPACE.md (base branch = merged, read from
# origin/<base_branch> after a best-effort fetch, the local branch only without a remote; other branches =
# approved, not merged), the feature definition and PRD headers, the PRD "Depends on" table,
# the feature's branch documents, and which features are merged into the base branch (PRD there and,
# after a handoff, the impl plan or a Verified test plan too: a PRD merged alone is not a merge).
# Whatever it can't decide it lists under "Needs attention" instead of guessing.
#
# Issues are recognised by their `sdlc-ref:` body line (work_tracking_guide §4), with the
# title as fallback. Only issues created by the authenticated user or labeled `sdlc` are read.
# Requires python3, git and (live mode) gh authenticated; the board may need the token named
# by `board_token_env`.
set -uo pipefail
command -v python3 >/dev/null 2>&1 || { echo "NEEDS: python3"; exit 2; }
exec python3 - "$@" <<'PY'
import json, os, re, subprocess, sys

# ---------------------------------------------------------------- arguments
args = sys.argv[1:]
opt = {"apply": False, "all": False, "issues": [], "dir": os.getcwd(),
       "state_file": None, "dump_state": None, "repo": None}
i = 0
while i < len(args):
    a = args[i]
    if a == "--apply": opt["apply"] = True
    elif a == "--dry-run": opt["apply"] = False
    elif a == "--all": opt["all"] = True
    elif a in ("--issues", "--dir", "--state-file", "--dump-state", "--repo"):
        i += 1
        if i >= len(args): sys.exit(f"missing value for {a}")
        v = args[i]
        if a == "--issues":
            opt["issues"] += [int(x) for x in re.split(r"[,\s]+", v.replace("#", "")) if x]
        else:
            opt[a[2:].replace("-", "_")] = v
    elif a in ("-h", "--help"):
        print("usage: gh_board_sync.sh (--issues N,N | --all) [--apply] [--dir D] [--state-file F] [--dump-state F] [--repo O/R]")
        sys.exit(0)
    else:
        sys.exit(f"unknown option {a}")
    i += 1
if not opt["all"] and not opt["issues"]:
    sys.exit("say which issues: --issues N,N (the ones this step touched) or --all")

def run(cmd, cwd=None, env=None, check=False):
    p = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise RuntimeError(f"{' '.join(cmd[:4])}…: {p.stderr.strip()[:400]}")
    return p.stdout if p.returncode == 0 else None

# ---------------------------------------------------------------- repo, workspace, config
START = os.path.realpath(opt["dir"])
GIT = (run(["git", "-C", START, "rev-parse", "--show-toplevel"]) or "").strip()
if not GIT:
    print("NO_REPO: not inside a git repository"); sys.exit(2)
GIT = os.path.realpath(GIT)

def up_find(start, name, stop):
    d = start
    while True:
        if os.path.isfile(os.path.join(d, name)): return d
        if d == stop or d == "/": return None
        d = os.path.dirname(d)

W = GIT if os.path.isfile(os.path.join(GIT, "WORKSPACE.md")) else up_find(START, "WORKSPACE.md", "/")
PROJ = up_find(START, "SDLC.md", GIT)

def get_from_text(text, key):
    if not text: return ""
    m = re.search(r"^[ \t]*-[ \t]+" + re.escape(key) + r":(.*)$", text, re.M)
    if not m: return ""
    v = m.group(1)
    v = v.split(" #", 1)[0]
    return v.strip()

def read(path):
    try:
        with open(path, encoding="utf-8") as f: return f.read()
    except OSError: return ""

WS_TXT = read(os.path.join(W, "WORKSPACE.md")) if W else ""
PROJ_TXT = read(os.path.join(PROJ, "SDLC.md")) if PROJ else ""

def cfg(key, default=""):
    v = get_from_text(PROJ_TXT, key) or get_from_text(WS_TXT, key)
    return v if v and v.lower() != "none" else default

ROOT = W or GIT
if cfg("work_tracker", "github") != "github":
    print("work_tracker is not github: nothing to sync"); sys.exit(0)
BASE = cfg("base_branch", "main")
WSID = get_from_text(WS_TXT, "workspace_id") or "ws"
DECISION = cfg("decision_label", "needs-decision")
BOARD_URL = cfg("board_url")
TOKEN_ENV = cfg("board_token_env")
STATUS_FIELD = cfg("board_status_field", "Status")
PROJECT_FIELD = cfg("board_project_field")
STATES = ["backlog", "planned", "in_progress", "blocked", "in_review", "done"]
DEFAULT_MAP = "backlog=Backlog, planned=Todo, in_progress=In Progress, blocked=Blocked, in_review=In Review, done=Done"

def parse_map(s):
    out = {}
    for part in (s or "").split(","):
        if "=" in part:
            k, v = part.split("=", 1); out[k.strip()] = v.strip()
    return out

STATUS_MAP = {**parse_map(DEFAULT_MAP), **parse_map(cfg("board_status_map"))}
PROJECT_MAP = parse_map(cfg("board_project_map"))

# ---------------------------------------------------------------- git helpers
def refs():
    out = run(["git", "-C", GIT, "for-each-ref", "--format=%(refname)", "refs/heads", "refs/remotes"]) or ""
    res = []
    for r in out.split():
        if r.endswith("/HEAD"): continue
        if r.startswith("refs/heads/"): short = r[len("refs/heads/"):]
        else: short = r.split("/", 3)[3] if r.count("/") >= 3 else r
        res.append((r, short))
    return res

# The base branch is read from the remote: in a monorepo with worktrees the main checkout's
# local branch often lags behind, and reading it gives false states (gates "not approved",
# CLOSED_EARLY on merged steps). Live runs fetch it first (best effort); the local branch is
# used only when there is no remote copy.
if not opt["state_file"]:
    run(["git", "-C", GIT, "fetch", "--quiet", "origin", f"+refs/heads/{BASE}:refs/remotes/origin/{BASE}"],
        env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
REFS = refs()
BASE_REF = next((r for r, s in REFS if r == f"refs/remotes/origin/{BASE}"), None) or \
           next((r for r, s in REFS if r.startswith("refs/remotes/") and s == BASE), None) or \
           next((r for r, s in REFS if r == f"refs/heads/{BASE}"), None)
_show_cache = {}
def show(ref, path):
    """File content at ref ('WORKTREE' = the checked-out files); '' if missing."""
    if not ref: return ""
    key = (ref, path)
    if key not in _show_cache:
        if ref == "WORKTREE": _show_cache[key] = read(os.path.join(GIT, path))
        else: _show_cache[key] = run(["git", "-C", GIT, "show", f"{ref}:{path}"]) or ""
    return _show_cache[key]

_ls_cache = {}
def ls(ref, d):
    if not ref: return []
    key = (ref, d)
    if key not in _ls_cache:
        if ref == "WORKTREE":
            p = os.path.join(GIT, d)
            _ls_cache[key] = sorted(os.listdir(p)) if os.path.isdir(p) else []
        else:
            out = run(["git", "-C", GIT, "ls-tree", "--name-only", ref, "--", d.rstrip("/") + "/"]) or ""
            _ls_cache[key] = [os.path.basename(x) for x in out.split("\n") if x]
    return _ls_cache[key]

def rel_to_git(path):
    r = os.path.relpath(path, GIT)
    return "" if r == "." else r

def j(*parts):
    return "/".join(p.strip("/") for p in parts if p and p != ".")

def header(text, n=60):
    return [l for l in text.split("\n")[:n] if l.lstrip().startswith(">")]

def hdr_match(text, pattern):
    return any(re.match(r"^>\s*" + pattern, l, re.I) for l in header(text))

# ---------------------------------------------------------------- projects
STEPS = ["0.1", "0.2", "0.2b", "0.2c", "0.3", "0.4", "0.5"]
STEP_KEY = {"0.1": "product_vision", "0.2": "tech_foundations", "0.2b": "test_strategy",
            "0.2c": "standards_enforcement", "0.3": "ui_foundations",
            "0.4": "platform_foundations", "0.5": "release_process",
            "W.1": "strategy", "W.2": "tech_baseline", "W.3": "ui_baseline",
            "W.4": "platform_common", "W.5": "release_policy"}
STEP_DOCS = {"0.1": ["product/product_vision.md", "product/shared_charter.md"],
             "0.2": ["context/tech_standards.md", "architecture/hl_architecture.md"],
             "0.2b": ["quality/test_strategy.md"], "0.2c": [],
             "0.3": ["context/ui_standards.md"], "0.4": ["platform/platform_foundations.md"],
             "0.5": ["release/release_process.md"],
             "W.1": ["strategy/strategy.md"], "W.2": ["architecture/tech_baseline.md"],
             "W.3": ["design/ui_baseline.md"], "W.4": ["platform/platform_common.md"],
             "W.5": ["release/release_policy.md"]}
WS_OF = {"0.1": "W.1", "0.2": "W.2", "0.3": "W.3", "0.4": "W.4", "0.5": "W.5"}

def gates(step, rigor):
    """Direct predecessors of a Phase 0 step (protocol §8 / §16), transitive ones left out."""
    g = {"0.1": [], "0.2": ["0.1"], "0.2b": ["0.2"], "0.2c": ["0.2"], "0.3": ["0.2"],
         "0.4": ["0.2"], "0.5": ["0.4"] + (["0.2b"] if rigor == "production" else []),
         "W.1": [], "W.2": ["W.1"], "W.3": ["W.2"], "W.4": ["W.2"], "W.5": ["W.4"]}[step]
    return list(g)

PROJECTS = {}
for dp, dn, fn in os.walk(ROOT):
    dn[:] = [d for d in dn if d not in (".git", "node_modules")]
    if dp[len(ROOT):].count(os.sep) > 6: dn[:] = []
    if "SDLC.md" in fn:
        txt = read(os.path.join(dp, "SDLC.md"))
        pid = get_from_text(txt, "project_id")
        if not pid: continue
        rel = rel_to_git(dp)
        def pget(k, d=""):
            v = get_from_text(txt, k) or get_from_text(WS_TXT, k)
            return v if v else d
        ptype = pget("type", "app")
        spfx = get_from_text(WS_TXT, "shared_prefix")
        kind = (f"shared:{pid[len(spfx):] if spfx and pid.startswith(spfx) else pid}"
                if ptype == "shared" else f"app:{pid}") if W else None
        PROJECTS[pid] = {"pid": pid, "rel": rel, "type": ptype, "kind": kind,
                         "rigor": pget("rigor", "personal"),
                         "docs": j(rel, pget("docs_root", "docs")),
                         "features": j(rel, pget("features_root", "docs/features")),
                         "surfaces": pget("surfaces", "none"),
                         "sdlc": j(rel, "SDLC.md")}

APPROVED_RE = re.compile(r"^(approved|waived|review needed)", re.I)

def other_refs():
    return [r for r, s in REFS if r != BASE_REF] + ["WORKTREE"]

def phase0_state(scope, step, issue_labels):
    """scope = project id or WSID. Returns (state, why)."""
    if scope == WSID:
        wrel = rel_to_git(W) if W else ""
        cfgfile, docs = j(wrel, "WORKSPACE.md"), j(wrel, get_from_text(WS_TXT, "docs_root") or "docs")
    else:
        p = PROJECTS[scope]; cfgfile, docs = p["sdlc"], p["docs"]
    key = STEP_KEY[step]
    base_line = get_from_text(show(BASE_REF, cfgfile), key)
    if base_line.lower().startswith("n/a"): return "na", f"{key}: n/a on {BASE}"
    if APPROVED_RE.match(base_line): return "done", f"{key}: {base_line} on {BASE}"
    approved_elsewhere = started = False
    for ref in other_refs():
        v = get_from_text(show(ref, cfgfile), key)
        if APPROVED_RE.match(v or ""): approved_elsewhere = True
    for ref in [BASE_REF] + other_refs():
        for d in STEP_DOCS[step]:
            t = show(ref, j(docs, d))
            if t:
                started = True
                if ref != BASE_REF and hdr_match(t, r"Status:\s*Approved"): approved_elsewhere = True
    if approved_elsewhere: return "in_review", "approved, not merged into " + BASE
    if started or "in-progress" in issue_labels: return "in_progress", "document started"
    return "pending", ""

# ---------------------------------------------------------------- features
DEP_ROW = re.compile(r"^\|\s*`?([A-Za-z0-9._-]+/[0-9]{3})`?\s*\|\s*`?([A-Za-z]*)`?")
def dep_rows(text):
    out = []
    for l in text.split("\n"):
        m = DEP_ROW.match(l)
        if m:
            t = m.group(2).lower(); out.append((m.group(1), "contract" if t == "contract" else "hard"))
    return sorted(set(out))

SUFFIXES = ("_prd.md", "_ux_flow.md", "_test_plan.md", "_impl_plan.md", "_handoff.md",
            "_changelog.md", "_claude_design_prompt.md")

def feature_files(p, fid, ref):
    return [f for f in ls(ref, p["features"]) if f.startswith(fid + "_")]

def prd_on_base(p, fid):
    return any(f.endswith("_prd.md") for f in feature_files(p, fid, BASE_REF))

def merged_on_base(p, fid):
    """The feature's code is merged into the base branch. A PRD there is not enough when it carries
    a "Handoff: ready for development" line (documents merged before the code): then the impl plan
    or a Verified test plan must be on the base branch too."""
    files = feature_files(p, fid, BASE_REF)
    prd = next((f for f in files if f.endswith("_prd.md")), None)
    if not prd: return False
    if not hdr_match(show(BASE_REF, j(p["features"], prd)), r"Handoff:.*ready for development"): return True
    if any(f.endswith("_impl_plan.md") for f in files): return True
    tp = next((f for f in files if f.endswith("_test_plan.md")), None)
    return bool(tp) and hdr_match(show(BASE_REF, j(p["features"], tp)), r"Status:\s*Verified")

def feature_branch(p, fid):
    pat = re.compile(r"(^|/)" + re.escape(p["pid"]) + "/" + fid + r"-")
    cands = [r for r, s in REFS if pat.search(s)]
    loc = [r for r in cands if r.startswith("refs/heads/")]
    return (loc or cands or [None])[0]

def change_merged(cid):
    d = j(rel_to_git(W) if W else "", get_from_text(WS_TXT, "changes_root") or "docs/changes")
    return any(f.startswith(cid + "_") for f in ls(BASE_REF, d))

def dep_state(q, typ, need_merge):
    pid, fid = q.split("/")
    if pid == WSID:
        return "ok" if change_merged(fid) else "pending merge (workspace change)"
    if pid not in PROJECTS: return f"unknown project '{pid}'"
    p = PROJECTS[pid]
    if merged_on_base(p, fid): return "ok"
    if prd_on_base(p, fid) and typ != "contract": return "pending merge (only its documents are on the base branch)"
    if typ == "contract" and not need_merge:
        for r, s in REFS:
            for f in feature_files(p, fid, r):
                if f.endswith("_prd.md") and hdr_match(show(r, j(p["features"], f)), r"Status:\s*Approved"):
                    return "ok"
        return "contract not approved yet"
    return "pending merge"

def feature_state(q, labels):
    """Returns dict: state, why, gates [(kind, ref, why)], notes."""
    pid, fid = q.split("/")
    res = {"state": None, "why": "", "gates": [], "notes": []}
    if pid not in PROJECTS:
        res["notes"].append(f"unknown project '{pid}'"); return res
    p = PROJECTS[pid]
    if merged_on_base(p, fid):
        res.update(state="in_review", why=f"merged into {BASE}; closes after documentation"); return res
    if prd_on_base(p, fid):
        res["notes"].append(f"{q}: its documents are on {BASE} but not its code (docs merged before the code; protocol §15)")
    ref = feature_branch(p, fid)
    if not ref:
        res["notes"].append(f"no branch {pid}/{fid}-* found (git fetch?)"); return res
    files = feature_files(p, fid, ref)
    doc = next((f for f in files if not f.endswith(SUFFIXES)), None)
    prd = next((f for f in files if f.endswith("_prd.md")), None)
    tp = next((f for f in files if f.endswith("_test_plan.md")), None)
    doc_t = show(ref, j(p["features"], doc)) if doc else ""
    prd_t = show(ref, j(p["features"], prd)) if prd else ""
    tp_t = show(ref, j(p["features"], tp)) if tp else ""
    # 1. Definition approved? (`Status:` line of the feature doc; without the line, the
    #    [Feature] issue itself is the record: it is created only on approval.)
    if doc_t and hdr_match(doc_t, r"Status:\s*Draft"):
        res.update(state="planned", why="definition in draft"); return res
    prd_ok = bool(prd_t) and hdr_match(prd_t, r"Status:\s*Approved")
    has = lambda suf: any(f.endswith(suf) for f in files)
    proto_pending = prd_ok and hdr_match(prd_t, r"Prototype[^:]*:\s*required") and not has("_ux_flow.md")
    verified = bool(tp_t) and hdr_match(tp_t, r"Status:\s*Verified")
    handoff = bool(prd_t) and hdr_match(prd_t, r"Handoff:.*ready for development")
    tp_ok = bool(tp_t) and hdr_match(tp_t, r"Status:\s*(Approved|Verified)")
    impl_stage = has("_impl_plan.md") or handoff or verified or \
        (prd_ok and not proto_pending and (tp_ok or p["rigor"] != "production"))
    prod = p["rigor"] == "production"
    # 2. Phase 0 gates of the NEXT step (protocol §8 gate table)
    need = []
    if not prd_ok: need = ["0.1", "0.2"]                         # PRD (Mode B / L)
    elif impl_stage: need = ["0.2"]   # implementation (0.2c no longer gates it, protocol §8)
    else:
        need = ["0.2"] + (["0.2b"] if prod and not tp_ok else [])  # test plan
        if proto_pending: need.append("0.3")                       # prototype + UX Flow
    for st in need:
        s, why = phase0_state(pid, st, [])
        if s not in ("done", "na"):
            res["gates"].append(("phase0", (pid, st), f"{STEP_KEY[st]} not approved"))
    # 3. Dependencies block implementation (and merge) only (protocol §15)
    if impl_stage and prd_t:
        for dq, dt in dep_rows(prd_t):
            ds = dep_state(dq, dt, need_merge=verified)
            if ds.startswith("unknown"): res["notes"].append(f"Depends on {dq}: {ds}")
            elif ds != "ok": res["gates"].append(("feature", dq, f"{dq} ({dt}): {ds}"))
    if res["gates"]:
        res.update(state="blocked", why="; ".join(g[2] for g in res["gates"]))
    elif verified:
        res.update(state="in_review", why="verified, waiting for merge")
    else:
        res.update(state="in_progress", why="definition approved")
    return res

# ---------------------------------------------------------------- GitHub state
def gh(cmd, board=False, check=True):
    env = dict(os.environ)
    if board and TOKEN_ENV:
        tok = os.environ.get(TOKEN_ENV)
        if not tok: raise RuntimeError(f"NEEDS: export {TOKEN_ENV} (board_token_env) with a token that can write the board")
        env["GH_TOKEN"] = tok
    return run(["gh"] + cmd, cwd=GIT, env=env, check=check)

def gql(query, board=False, **vars):
    cmd = ["api", "graphql", "-f", f"query={query}"]
    for k, v in vars.items():
        cmd += (["-F", f"{k}={v}"] if isinstance(v, int) else ["-f", f"{k}={v}"])
    return json.loads(gh(cmd, board=board))

def live_state():
    repo = opt["repo"] or cfg("github_repo", "origin")
    if repo == "origin":
        repo = (gh(["repo", "view", "--json", "nameWithOwner", "-q", ".nameWithOwner"]) or "").strip()
    owner, name = repo.split("/")
    viewer = (gh(["api", "user", "--jq", ".login"]) or "").strip()
    issues, after, with_parent = [], None, True
    while True:
        par = "parent { number }" if with_parent else ""
        q = """query($o:String!,$n:String!,$a:String){repository(owner:$o,name:$n){issues(first:100,after:$a,
          states:[OPEN,CLOSED]){pageInfo{hasNextPage endCursor} nodes{number databaseId id title body state
          author{login} labels(first:50){nodes{name}} assignees(first:10){nodes{login}} %s}}}}""" % par
        try:
            d = gql(q, o=owner, n=name, **({"a": after} if after else {}))
        except RuntimeError:
            if with_parent: with_parent = False; continue
            raise
        con = d["data"]["repository"]["issues"]
        for n in con["nodes"]:
            issues.append({"number": n["number"], "db": n["databaseId"], "node": n["id"],
                           "title": n["title"], "body": n["body"] or "", "state": n["state"],
                           "author": (n.get("author") or {}).get("login"),
                           "labels": [x["name"] for x in n["labels"]["nodes"]],
                           "assignees": [x["login"] for x in n["assignees"]["nodes"]],
                           "parent": (n.get("parent") or {}).get("number") if with_parent else None,
                           "blocked_by": None, "board": None})
        if not con["pageInfo"]["hasNextPage"]: break
        after = con["pageInfo"]["endCursor"]
    board = None
    if BOARD_URL:
        m = re.search(r"github\.com/(orgs|users)/([^/]+)/projects/(\d+)", BOARD_URL)
        if not m: raise RuntimeError(f"board_url not understood: {BOARD_URL}")
        kind = "organization" if m.group(1) == "orgs" else "user"
        q = """query($l:String!,$n:Int!){%s(login:$l){projectV2(number:$n){id title fields(first:50){nodes{
          ... on ProjectV2SingleSelectField{id name options{id name}}}}}}}""" % kind
        pj = gql(q, board=True, l=m.group(2), n=int(m.group(3)))["data"][kind]["projectV2"]
        fields = {f["name"]: {"id": f["id"], "options": {o["name"]: o["id"] for o in f["options"]}}
                  for f in pj["fields"]["nodes"] if f}
        board = {"id": pj["id"], "title": pj["title"], "fields": fields}
        items, after = {}, None
        while True:
            q = """query($id:ID!,$a:String){node(id:$id){... on ProjectV2{items(first:100,after:$a){
              pageInfo{hasNextPage endCursor} nodes{id content{... on Issue{number repository{nameWithOwner}}}
              fieldValues(first:30){nodes{... on ProjectV2ItemFieldSingleSelectValue{name
              field{... on ProjectV2SingleSelectField{name}}}}}}}}}}"""
            d = gql(q, board=True, id=pj["id"], **({"a": after} if after else {}))
            con = d["data"]["node"]["items"]
            for it in con["nodes"]:
                c = it.get("content") or {}
                if c.get("repository", {}).get("nameWithOwner", "").lower() != repo.lower(): continue
                vals = {v["field"]["name"]: v["name"] for v in it["fieldValues"]["nodes"] if v and v.get("field")}
                items[c["number"]] = {"item": it["id"], **vals}
            if not con["pageInfo"]["hasNextPage"]: break
            after = con["pageInfo"]["endCursor"]
        for iss in issues: iss["board"] = items.get(iss["number"])
    return {"repo": repo, "viewer": viewer, "board": board, "issues": issues}

def load_blocked_by(st, numbers):
    for iss in st["issues"]:
        if iss["number"] in numbers and iss.get("blocked_by") is None:
            out = gh(["api", "--paginate", f"repos/{st['repo']}/issues/{iss['number']}/dependencies/blocked_by",
                      "--jq", ".[].number"], check=False)
            iss["blocked_by"] = [int(x) for x in (out or "").split()] if out is not None else []

OFFLINE = bool(opt["state_file"])
try:
    STATE = json.load(open(opt["state_file"])) if OFFLINE else live_state()
except (RuntimeError, ValueError, OSError) as e:
    print(f"GH_ERROR: {e}"); sys.exit(2)
for iss in STATE["issues"]:
    iss.setdefault("labels", []); iss.setdefault("body", ""); iss.setdefault("parent", None)
    iss.setdefault("board", None); iss.setdefault("assignees", [])
    iss["state"] = iss.get("state", "OPEN").upper()
    if OFFLINE: iss.setdefault("blocked_by", [])

# Security (guide §8): only issues created by the user or labeled sdlc.
viewer = STATE.get("viewer")
ISSUES = {i["number"]: i for i in STATE["issues"] if "sdlc" in i["labels"] or (viewer and i.get("author") == viewer)}
SKIPPED = len(STATE["issues"]) - len(ISSUES)

# ---------------------------------------------------------------- classify issues
REF_RE = re.compile(r"sdlc-ref:\s*([^\n]*?)\s*(?:-->)?\s*$", re.M)
STEP_RE = r"(0\.1|0\.2b|0\.2c|0\.2|0\.3|0\.4|0\.5|W\.[1-5])"
def classify(iss):
    m = REF_RE.search(iss["body"])
    if m:
        t = m.group(1).split()
        if t and t[0] == "initiative": return ("initiative",)
        if t and t[0] == "phase0-projects": return ("phase0", "projects", None)
        if t and t[0] == "phase0" and len(t) >= 2:
            return ("phase0", t[1], t[2] if len(t) > 2 else None)
        if t and t[0] in ("feature", "story", "task", "change") and len(t) >= 2:
            return (t[0], t[1])
        return ("unknown", " ".join(t))
    title = iss["title"]
    if "initiative" in iss["labels"] or title.startswith("[Iniciativa]"): return ("initiative",)
    m = re.match(r"\[Feature\]\s+`?([A-Za-z0-9._-]+/[0-9]{3})\b", title)
    if m: return ("feature", m.group(1))
    m = re.match(r"\[Phase 0\]\s+(?:`?([A-Za-z0-9._-]+)`?\s+)?" + STEP_RE + r"\b", title)
    if m: return ("phase0", m.group(1), m.group(2))
    if title.startswith("[Phase 0]") or "phase-0" in iss["labels"]:
        return ("phase0?",)
    for pfx, k in (("[Story]", "story"), ("[Task]", "task"), ("[Bug]", "bug"), ("[Debt]", "debt"), ("[Idea]", "idea")):
        if title.startswith(pfx): return (k, None)
    return ("other",)

for n, iss in ISSUES.items():
    iss["kind"] = classify(iss)
    if iss["parent"] is None:
        m = re.search(r"^Parent:\s*#(\d+)", iss["body"], re.M)
        if m: iss["parent"] = int(m.group(1))
# Phase 0 children without an explicit scope take their parent's.
for n, iss in ISSUES.items():
    k = iss["kind"]
    if k[0] == "phase0" and k[2] and not k[1]:
        par = ISSUES.get(iss["parent"])
        if par and par["kind"][0] == "phase0" and par["kind"][1]: iss["kind"] = ("phase0", par["kind"][1], k[2])
        else: iss["kind"] = ("phase0?",)

def find(pred):
    return [n for n, i in ISSUES.items() if pred(i)]
def phase0_issue(scope, step):
    r = find(lambda i: i["kind"][:3] == ("phase0", scope, step))
    return r[0] if r else None
def feature_issue(q):
    r = find(lambda i: i["kind"][:2] in (("feature", q), ("change", q)))
    return r[0] if r else None
def children(n):
    return [c for c, i in ISSUES.items() if i["parent"] == n]

# ---------------------------------------------------------------- desired state
ATTN = []       # needs attention (not decided)
DES = {}        # number -> {status, why, add_labels, rm_labels, blockers:set, owned:set, close}

def kind_label(iss):
    return next((l for l in iss["labels"] if l.startswith(("app:", "shared:")) or l == "ws"), None)

def state_labels(status):
    if status == "blocked": return {"blocked"}, {"in-progress"}
    if status in ("in_progress", "in_review"): return {"in-progress"}, {"blocked"}
    return set(), {"in-progress", "blocked"}

def desire(n, status, why, labels=True, blockers=(), owned=(), close=None):
    iss = ISSUES[n]
    if iss["state"] == "CLOSED" and status != "done":
        if iss["kind"][0] in ("phase0",) and status in ("in_progress", "pending", "planned", "backlog", "in_review"):
            ATTN.append(f"CLOSED_EARLY #{n} {iss['title']!r}: closed but the documents say {status} ({why}); reopen it or record the waiver in SDLC.md")
        status, why = "done", "closed"
    add, rm = state_labels(status) if labels else (set(), set())
    DES[n] = {"status": status, "why": why, "add": add, "rm": rm,
              "blockers": set(blockers), "owned": set(owned), "close": close}

def phase0_scope_ok(scope):
    return scope == WSID or scope in PROJECTS

# 1. Phase 0 children
for n, iss in ISSUES.items():
    k = iss["kind"]
    if k[0] != "phase0" or not k[2] or k[1] == "projects": continue
    scope, step = k[1], k[2]
    if not phase0_scope_ok(scope):
        ATTN.append(f"UNKNOWN_SCOPE #{n} {iss['title']!r}: no project '{scope}' in the repo"); continue
    st, why = phase0_state(scope, step, iss["labels"])
    rigor = PROJECTS[scope]["rigor"] if scope in PROJECTS else get_from_text(WS_TXT, "rigor")
    preds = [(scope, g) for g in gates(step, rigor)]
    if scope != WSID and W and step in WS_OF: preds.append((WSID, WS_OF[step]))
    blk, owned = set(), set()
    for ps, pstep in preds:
        b = phase0_issue(ps, pstep)
        if b and ps == WSID and phase0_state(ps, pstep, [])[0] in ("done", "na"): continue  # met workspace gate: no relation
        if b: blk.add(b); owned.add(b)
        elif ps == scope: ATTN.append(f"MISSING_STEP {scope} {pstep}: #{n} ({step}) needs a blocker issue for it")
    if st == "pending":
        unmet = [pstep for ps, pstep in preds if phase0_state(ps, pstep, [])[0] not in ("done", "na")]
        st, why = ("backlog", "waiting for " + ", ".join(unmet)) if unmet else ("planned", "gates met")
    close = None
    if st == "na": st, close = "done", ("not planned", why)
    elif st == "done": close = ("completed", why)
    desire(n, st, why, blockers=blk, owned=owned, close=close)

# 2. Phase 0 parents (project, workspace) and the projects umbrella
def parent_from_children(n, kids):
    sts = [DES[c]["status"] for c in kids if c in DES] or []
    closed = [c for c in kids if ISSUES[c]["state"] == "CLOSED" or (DES.get(c) or {}).get("close")]
    if kids and len(closed) == len(kids): return "done", "all steps done or n/a", ("completed", "all children closed")
    if any(s in ("in_progress", "in_review", "done", "blocked") for s in sts) or closed:
        return "in_progress", "a step has started", None
    return "planned", "no step started", None

for n, iss in ISSUES.items():
    k = iss["kind"]
    if k[0] == "phase0" and k[1] != "projects" and not k[2]:
        kids = [c for c in find(lambda i: i["kind"][0] == "phase0" and i["kind"][1] == k[1] and i["kind"][2])]
        if not kids: ATTN.append(f"NO_CHILDREN #{n} {iss['title']!r}: Phase 0 parent without step issues"); continue
        st, why, close = parent_from_children(n, kids)
        desire(n, st, why, close=close)
for n, iss in ISSUES.items():
    if iss["kind"][:2] == ("phase0", "projects"):
        kids = children(n) or find(lambda i: i["kind"][0] == "phase0" and i["kind"][1] not in (WSID, "projects") and not i["kind"][2])
        if not kids: desire(n, "planned", "no project yet"); continue
        if all(ISSUES[c]["state"] == "CLOSED" or (DES.get(c) or {}).get("close") for c in kids):
            st, why, close = "done", "every project's Phase 0 closed", ("completed", "every project's Phase 0 is closed")
        else:
            st, why, close = "in_progress", "a project's Phase 0 is open", None
        desire(n, st, why, close=close)

# 3. Features
for n, iss in ISSUES.items():
    k = iss["kind"]
    if k[0] != "feature": continue
    if iss["state"] == "CLOSED": desire(n, "done", "closed"); continue
    fs = feature_state(k[1], iss["labels"])
    for note in fs["notes"]: ATTN.append(f"FEATURE #{n} {k[1]}: {note}")
    if fs["state"] is None: continue
    blk, unresolved = set(), []
    for g in fs["gates"]:
        b = phase0_issue(*g[1]) if g[0] == "phase0" else feature_issue(g[1])
        if b: blk.add(b)
        else: unresolved.append(g[2])
    if unresolved:
        ATTN.append(f"NO_BLOCKER_ISSUE #{n} {k[1]}: blocked ({'; '.join(unresolved)}) but there is no issue to point the relation at")
    owned = set(find(lambda i: i["kind"][0] in ("phase0", "feature", "change")))
    desire(n, fs["state"], fs["why"], blockers=blk, owned=owned)

# 4. Initiatives (after features)
def feature_children(n):
    kids = set(children(n))
    kids |= set(find(lambda i: i["kind"][0] == "feature" and re.search(r"Initiative:\s*#%d\b" % n, i["body"])))
    return [c for c in kids if ISSUES[c]["kind"][0] == "feature"]

for n, iss in ISSUES.items():
    if iss["kind"][0] != "initiative": continue
    if iss["state"] == "CLOSED": desire(n, "done", "closed"); continue
    kids = feature_children(n)
    if not kids: desire(n, "planned", "promoted, no feature approved yet"); continue
    if all(ISSUES[c]["state"] == "CLOSED" for c in kids):
        ATTN.append(f"READY_TO_CLOSE #{n} {iss['title']!r}: every feature is closed; product-manager closes it (with the reason for any discarded one)")
    desire(n, "in_progress", f"{len(kids)} feature(s) with approved definition")

# 5. Everything else on the board: closed = done; labels say in progress / blocked; never touch labels.
for n, iss in ISSUES.items():
    if n in DES: continue
    k = iss["kind"][0]
    if k in ("unknown", "phase0?"):
        ATTN.append(f"UNMAPPED #{n} {iss['title']!r}: add its `sdlc-ref:` line (work_tracking_guide §4)"); continue
    if iss["state"] == "CLOSED": st = "done"
    elif "blocked" in iss["labels"]: st = "blocked"
    elif "in-progress" in iss["labels"]: st = "in_progress"
    else: st = None
    if st is None and iss["board"] and iss["board"].get(STATUS_FIELD): continue  # leave it as it is
    desire(n, st or "backlog", "from its labels", labels=False)

# Decision pending: blocked on the board while it waits (labels and assignee stay as they are).
for n, d in DES.items():
    iss = ISSUES[n]
    if iss["state"] == "OPEN" and DECISION in iss["labels"]:
        d["status"], d["why"] = "blocked", f"waiting for a decision ({DECISION})"

# ---------------------------------------------------------------- scope and diff
scope = set(ISSUES) if opt["all"] else set(x for x in opt["issues"] if x in ISSUES)
for x in opt["issues"]:
    if x not in ISSUES: ATTN.append(f"NOT_FOUND #{x}: not in the repo, or not created by you / labeled sdlc")
# parents of the touched issues
for x in list(scope):
    p = ISSUES[x]["parent"]
    while p and p in ISSUES and p not in scope:
        scope.add(p); p = ISSUES[p]["parent"]
    k = ISSUES[x]["kind"]
    if k[0] == "feature":
        scope |= set(i for i in find(lambda i: i["kind"][0] == "initiative") if x in feature_children(i))
    if k[0] == "phase0" and k[2]:
        scope |= set(find(lambda i: i["kind"][0] == "phase0" and i["kind"][1] == k[1] and not i["kind"][2]))

if not OFFLINE:
    load_blocked_by(STATE, {n for n in scope if n in DES and (DES[n]["owned"] or DES[n]["blockers"])})

BOARD = STATE.get("board")
OPS = []
def status_name(s): return STATUS_MAP.get(s, s)

if BOARD:
    sf = BOARD["fields"].get(STATUS_FIELD)
    if not sf: ATTN.append(f"BOARD: no single-select field '{STATUS_FIELD}' on the board (board_status_field)")
    else:
        for s in STATES:
            if STATUS_MAP.get(s) not in sf["options"]:
                ATTN.append(f"BOARD: option '{STATUS_MAP.get(s)}' ({s}) missing in field '{STATUS_FIELD}' (board_status_map)")
    if PROJECT_FIELD and PROJECT_FIELD not in BOARD["fields"]:
        ATTN.append(f"BOARD: no single-select field '{PROJECT_FIELD}' on the board (board_project_field)")

for n in sorted(scope):
    if n not in DES: continue
    iss, d = ISSUES[n], DES[n]
    # board
    if BOARD:
        cur = iss["board"]
        if cur is None: OPS.append(("board-add", n, ""))
        want = status_name(d["status"])
        if (cur or {}).get(STATUS_FIELD) != want:
            OPS.append(("board-status", n, f"{(cur or {}).get(STATUS_FIELD) or '∅'} → {want}"))
        if PROJECT_FIELD:
            kl = kind_label(iss)
            opt_name = PROJECT_MAP.get(kl or "", PROJECT_MAP.get("*"))
            if not opt_name: ATTN.append(f"BOARD #{n}: no board_project_map entry for kind label {kl or '(none)'}")
            elif (cur or {}).get(PROJECT_FIELD) != opt_name:
                OPS.append(("board-project", n, f"{(cur or {}).get(PROJECT_FIELD) or '∅'} → {opt_name}"))
    # labels (open issues only)
    if iss["state"] == "OPEN" and not d["close"]:
        for l in sorted(d["add"] - set(iss["labels"])): OPS.append(("label-add", n, l))
    for l in sorted(d["rm"] & set(iss["labels"])): OPS.append(("label-rm", n, l))
    # blocked-by relations
    have = set(iss.get("blocked_by") or [])
    for b in sorted(d["blockers"] - have): OPS.append(("relate", n, b))
    if iss["kind"][0] == "feature":  # features: drop the sdlc relations that no longer block
        for b in sorted((have & d["owned"]) - d["blockers"]): OPS.append(("unrelate", n, b))
    # close
    if d["close"] and iss["state"] == "OPEN": OPS.append(("close", n, d["close"]))

# ---------------------------------------------------------------- report
mode = "APPLY" if opt["apply"] else "dry run"
print(f"== gh_board_sync ({mode}) · repo {STATE.get('repo', '?')} · base {BASE} · board: {BOARD_URL or 'none (labels and relations only)'} ==")
print("--- Desired state ---")
def ref_of(iss):
    k = iss["kind"]
    if k[0] == "phase0": return f"phase0 {k[1]}" + (f" {k[2]}" if k[2] else "")
    return " ".join(x for x in k if x)
for n in sorted(scope):
    if n not in DES: continue
    d, iss = DES[n], ISSUES[n]
    lab = sorted((set(iss["labels"]) | (d["add"] if iss["state"] == "OPEN" and not d["close"] else set())) - d["rm"])
    lab = [l for l in lab if l in ("in-progress", "blocked", DECISION)]
    extra = (" labels:" + ",".join(lab)) if lab else ""
    if d["blockers"]: extra += " blocked_by:" + ",".join(f"#{b}" for b in sorted(d["blockers"]))
    if d["close"] or iss["state"] == "CLOSED": extra += " closed"
    print(f"#{n:<5} {ref_of(iss):<28} {d['status']:<11}{extra}   ({d['why']})")
print("--- Changes ---")
for op, n, v in OPS:
    if op == "close": print(f"close        #{n} ({v[0]}: {v[1]})")
    elif op in ("relate", "unrelate"): print(f"{op:<12} #{n} blocked by #{v}")
    else: print(f"{op:<12} #{n} {v}")
if not OPS: print("(nothing to change)")
print("--- Needs attention (not decided) ---")
for a in ATTN: print(a)
if not ATTN: print("(none)")
if SKIPPED: print(f"({SKIPPED} issue(s) ignored: not created by you nor labeled sdlc)")

if opt["dump_state"]:
    json.dump(STATE, open(opt["dump_state"], "w"), indent=1, default=list)

if not opt["apply"]:
    print(f"== {len(OPS)} change(s); dry run, re-run with --apply ==")
    sys.exit(0)
if OFFLINE:
    print("== --apply ignored with --state-file (offline) =="); sys.exit(0)

# ---------------------------------------------------------------- apply
repo = STATE["repo"]
fails = 0
def item_of(n):
    iss = ISSUES[n]
    if iss["board"] is None:
        d = gql("mutation($p:ID!,$c:ID!){addProjectV2ItemById(input:{projectId:$p,contentId:$c}){item{id}}}",
                board=True, p=BOARD["id"], c=iss["node"])
        iss["board"] = {"item": d["data"]["addProjectV2ItemById"]["item"]["id"]}
    return iss["board"]["item"]
def set_select(n, field, option):
    f = BOARD["fields"][field]; oid = f["options"][option]
    gql("mutation($p:ID!,$i:ID!,$f:ID!,$o:String!){updateProjectV2ItemFieldValue(input:{projectId:$p,itemId:$i,fieldId:$f,value:{singleSelectOptionId:$o}}){projectV2Item{id}}}",
        board=True, p=BOARD["id"], i=item_of(n), f=f["id"], o=oid)
    ISSUES[n]["board"][field] = option
for op, n, v in OPS:
    try:
        if op == "board-add": item_of(n)
        elif op == "board-status": set_select(n, STATUS_FIELD, v.split(" → ")[1])
        elif op == "board-project": set_select(n, PROJECT_FIELD, v.split(" → ")[1])
        elif op == "label-add": gh(["issue", "edit", str(n), "--repo", repo, "--add-label", v])
        elif op == "label-rm": gh(["issue", "edit", str(n), "--repo", repo, "--remove-label", v])
        elif op == "relate":
            gh(["api", "-X", "POST", f"repos/{repo}/issues/{n}/dependencies/blocked_by", "-F", f"issue_id={ISSUES[v]['db']}"])
        elif op == "unrelate":
            gh(["api", "-X", "DELETE", f"repos/{repo}/issues/{n}/dependencies/blocked_by/{ISSUES[v]['db']}"])
        elif op == "close":
            gh(["issue", "close", str(n), "--repo", repo, "--reason", v[0],
                "--comment", f"Closed by gh_board_sync: {v[1]}."])
        print(f"ok      {op} #{n}")
    except (RuntimeError, KeyError) as e:
        fails += 1; print(f"FAILED  {op} #{n}: {e}")
print(f"== applied {len(OPS) - fails}/{len(OPS)} ==")
sys.exit(1 if fails else 0)
PY
