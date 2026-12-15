#!/usr/bin/env python3
"""PreToolUse hook: no product code without an approved PRD.

Runs before Write / Edit / MultiEdit / NotebookEdit. If the target file is source
code inside an SDLC project (a folder with SDLC.md), it checks the gates that
engineering-lead and product-manager define (project_context_protocol.md §8):

  1. Phase 0: product_vision and tech_foundations approved (or waived / n/a).
  2. The current git branch names a change (<main zone>/<id>-<slug>), where the main zone
     is a project_id or the workspace_id. One PR per change (protocol §16): a vertical change
     may also touch other projects and the workspace, so a branch of another zone is allowed
     when that change's spec is approved.
  3. The change's spec has `> Status: Approved`: the PRD (<features_root>/<id>_*_prd.md) of
     the branch's project, or the workspace change document (<changes_root>/<id>_*.md).

Workspace (protocol §16): when the repo root has WORKSPACE.md, every file outside the
projects belongs to the workspace (root files, docs_root, .github, `workspace_areas`). For
code there, the
branch must name an approved change: <workspace_id>/<id>-<slug> with an approved
<changes_root>/<id>_*.md, or a project's feature branch whose PRD is approved (a vertical
change that also touches the workspace; the PR carries the `ws` label, check_pr_scope.sh).

Mode comes from `- code_gate:` in SDLC.md (or WORKSPACE.md for workspace areas):
enforce | warn | off. Default: enforce when rigor is production, warn when personal.

Design rules:
  * Read-only. Never edits anything.
  * Fails OPEN: any unexpected error allows the edit (a broken hook must never
    brick the session). The error goes to stderr.
  * Outside an SDLC project or workspace, or for non-code files, it does nothing.
  * Stdlib only. Needs python3.

Known limit: it sees the file tools, not shell redirections (`echo > file.py`).
It is a guardrail against drift, not a security boundary; the CI scope check
(check_pr_scope.sh) is the real barrier.
"""
import json
import os
import re
import subprocess
import sys

CODE_EXT = {
    ".ts", ".tsx", ".js", ".jsx", ".mjs", ".cjs", ".vue", ".svelte", ".astro",
    ".py", ".rb", ".php", ".go", ".rs", ".java", ".kt", ".kts", ".scala",
    ".swift", ".m", ".mm", ".dart", ".cs", ".c", ".cc", ".cpp", ".h", ".hpp",
    ".sql", ".sh", ".bash", ".zsh", ".lua", ".ex", ".exs", ".css", ".scss",
    ".tf", ".hcl",
}
CONFIG_EXT = {".yml", ".yaml", ".json", ".toml"}  # code only inside workspace areas
OK_STATE = re.compile(r"^(approved|waived|n/a)\b", re.I)
BRANCH_RE = re.compile(r"^(?:[^/]+/)?(?P<prefix>[A-Za-z0-9._-]+)/(?P<id>\d{3})[-_]")


def out(decision, reason=None, context=None):
    spec = {"hookEventName": "PreToolUse"}
    if decision:  # None = only inject context, leave the normal permission flow alone
        spec["permissionDecision"] = decision
    if reason:
        spec["permissionDecisionReason"] = reason
    if context:
        spec["additionalContext"] = context
    print(json.dumps({"hookSpecificOutput": spec}))
    sys.exit(0)


def allow():
    sys.exit(0)


def find_upward(start, name, stop=None):
    d = start
    while True:
        if os.path.isfile(os.path.join(d, name)):
            return d
        if stop and d == stop:
            return None
        parent = os.path.dirname(d)
        if parent == d:
            return None
        d = parent


def parse_config(path):
    cfg = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"^\s*-\s+([A-Za-z_][\w]*):\s*(.*)$", line)
            if not m or m.group(1) in cfg:
                continue
            val = re.split(r"\s+#", m.group(2), maxsplit=1)[0].strip()
            cfg[m.group(1)] = val
    return cfg


def existing_dir(directory):
    d = directory
    while d and not os.path.isdir(d):
        d = os.path.dirname(d)
    return d


def git(directory, *args):
    try:
        r = subprocess.run(["git", "-C", existing_dir(directory), *args],
                           capture_output=True, text=True, timeout=3)
        return r.stdout.strip() if r.returncode == 0 else ""
    except Exception:
        return ""


def split_list(value):
    return [x.strip() for x in (value or "").split(",") if x.strip() and x.strip() != "none"]


def rel(path, root):
    return os.path.relpath(path, root).replace(os.sep, "/")


def under(r, prefix):
    prefix = prefix.strip("/")
    return bool(prefix) and prefix != "none" and (r == prefix or r.startswith(prefix + "/"))


def is_project_code(file_path, root, cfg):
    r = rel(file_path, root)
    if r.startswith(".."):
        return False
    skip = [cfg.get(k, "") for k in ("docs_root", "features_root", "prototypes")]
    skip += [".claude", ".github", ".git"]
    if any(under(r, s) for s in skip):
        return False
    return os.path.splitext(r)[1].lower() in CODE_EXT


def mode_for(cfg):
    rigor = cfg.get("rigor", "personal")
    return cfg.get("code_gate") or ("enforce" if rigor == "production" else "warn")


def decide(mode, scope, problems):
    howto = (
        "Run the owning SDLC skill to close the gap (product-manager for vision/PRD/workspace changes, "
        "tech-lead for tech foundations). Do not write code around the gate. Only the user can waive it, "
        "by approving a recorded waiver or setting '- code_gate: off'."
    )
    listing = "; ".join(problems)
    if mode == "enforce":
        out("deny", f"SDLC gate blocked this edit ({scope}): {listing}. {howto}")
    out(None, context=f"SDLC gate warning ({scope}, code_gate: warn): {listing}. {howto} Tell the user before continuing.")


def find_prd(features_root, feat_id):
    if os.path.isdir(features_root):
        for name in sorted(os.listdir(features_root)):
            if re.match(rf"^{feat_id}_.*_prd\.md$", name):
                return os.path.join(features_root, name)
    return None


def head_has(path, pattern, size=6000):
    with open(path, encoding="utf-8") as f:
        return re.search(pattern, f.read(size), re.I | re.M) is not None


def branch_spec_approved(prefix, feat_id, git_root):
    """One PR per change (protocol §16): is the spec of the branch's change approved?"""
    if not git_root:
        return False, "not in a git repo"
    ws_md = os.path.join(git_root, "WORKSPACE.md")
    if os.path.isfile(ws_md):
        wcfg = parse_config(ws_md)
        if wcfg.get("workspace_id", "ws") == prefix:
            changes = os.path.join(git_root, wcfg.get("changes_root", "docs/changes"))
            if os.path.isdir(changes):
                for name in sorted(os.listdir(changes)):
                    if re.match(rf"^{feat_id}_.*\.md$", name):
                        doc = os.path.join(changes, name)
                        if head_has(doc, r"^>\s*Status:\s*Approved\b"):
                            return True, ""
                        return False, f"workspace change {prefix}/{feat_id} is not 'Status: Approved'"
            return False, f"workspace change {prefix}/{feat_id} has no document"
    for dirpath, dirnames, filenames in os.walk(git_root):
        dirnames[:] = [d for d in dirnames if d not in (".git", "node_modules")]
        if rel(dirpath, git_root).count("/") > 4:
            dirnames[:] = []
        if "SDLC.md" not in filenames:
            continue
        other = parse_config(os.path.join(dirpath, "SDLC.md"))
        if other.get("project_id") != prefix:
            continue
        prd = find_prd(os.path.join(dirpath, other.get("features_root", "docs/features")), feat_id)
        if not prd:
            return False, f"feature {prefix}/{feat_id} has no PRD"
        if not head_has(prd, r"^>\s*Status:\s*Approved\b"):
            return False, f"the PRD of {prefix}/{feat_id} is not 'Status: Approved'"
        return True, ""
    return False, f"'{prefix}' is neither a project_id nor the workspace_id"


def check_project(file_path, root, cfg, branch, git_root):
    mode = mode_for(cfg)
    if mode not in ("enforce", "warn") or not is_project_code(file_path, root, cfg):
        allow()
    project_id = cfg.get("project_id", "")
    problems = []
    for key in ("product_vision", "tech_foundations"):
        if not OK_STATE.match(cfg.get(key, "pending")):
            problems.append(f"{key} is '{cfg.get(key, 'pending')}' in SDLC.md (needs approved, waived or n/a)")

    m = BRANCH_RE.search(branch or "")
    if not m:
        problems.append(
            f"the current branch ('{branch or 'unknown'}') does not name a feature; "
            f"work on a branch like '{project_id}/<id>-<slug>' (id = 3 digits)"
        )
    elif m.group("prefix") != project_id:
        ok, why = branch_spec_approved(m.group("prefix"), m.group("id"), git_root)
        if not ok:
            problems.append(
                f"you are on change '{m.group('prefix')}/{m.group('id')}' editing code of '{project_id}': "
                f"a vertical change may touch several zones in one PR (protocol §16), but its spec "
                f"must be approved first ({why}); the PR then carries this zone's label"
            )
    else:
        feat_id = m.group("id")
        prd = find_prd(os.path.join(root, cfg.get("features_root", "docs/features")), feat_id)
        if not prd:
            problems.append(f"feature {project_id}/{feat_id} has no PRD (<features_root>/{feat_id}_<slug>_prd.md)")
        elif not head_has(prd, r"^>\s*Status:\s*Approved\b"):
            problems.append(f"the PRD of feature {project_id}/{feat_id} ({os.path.basename(prd)}) is not 'Status: Approved'")
    if problems:
        decide(mode, f"project '{project_id}'", problems)
    allow()


def check_workspace(file_path, ws_root, branch):
    wcfg = parse_config(os.path.join(ws_root, "WORKSPACE.md"))
    r = rel(file_path, ws_root)
    if r.startswith(".."):
        allow()
    # Every file outside the projects belongs to the workspace (protocol §16; same rule as
    # check_pr_scope.sh). `workspace_areas` names the zones and their owners.
    ext = os.path.splitext(r)[1].lower()
    is_code = ext in CODE_EXT or (ext in CONFIG_EXT and (under(r, ".github") or "/" not in r))
    if r in ("WORKSPACE.md", "CLAUDE.md", "README.md") or under(r, wcfg.get("docs_root", "docs")):
        is_code = False  # documents: owned by their skills, approved by the user
    if not is_code:
        allow()
    mode = mode_for(wcfg)
    if mode not in ("enforce", "warn"):
        allow()
    ws_id = wcfg.get("workspace_id", "ws")
    problems = []
    m = BRANCH_RE.search(branch or "")
    if m and m.group("prefix") != ws_id:
        # a project's change that also touches the workspace (one PR per change, protocol §16)
        ok, why = branch_spec_approved(m.group("prefix"), m.group("id"), ws_root)
        if ok:
            allow()
        problems.append(
            f"'{r}' is a workspace area; change '{m.group('prefix')}/{m.group('id')}' may touch it "
            f"in the same PR once its spec is approved ({why})"
        )
    elif not m:
        problems.append(
            f"'{r}' is a workspace area (protocol §16); work on a change branch like '{ws_id}/<id>-<slug>' "
            f"with an approved spec (current branch: '{branch or 'unknown'}')"
        )
    else:
        changes = os.path.join(ws_root, wcfg.get("changes_root", "docs/changes"))
        doc = None
        if os.path.isdir(changes):
            for name in sorted(os.listdir(changes)):
                if re.match(rf"^{m.group('id')}_.*\.md$", name):
                    doc = os.path.join(changes, name)
                    break
        if not doc:
            problems.append(f"workspace change {ws_id}/{m.group('id')} has no document in {wcfg.get('changes_root', 'docs/changes')}")
        elif not head_has(doc, r"^>\s*Status:\s*Approved\b"):
            problems.append(f"workspace change {ws_id}/{m.group('id')} ({os.path.basename(doc)}) is not 'Status: Approved'")
    if problems:
        decide(mode, f"workspace '{ws_id}'", problems)
    allow()


def main():
    try:
        event = json.load(sys.stdin)
    except Exception:
        allow()

    tool_input = event.get("tool_input") or {}
    file_path = tool_input.get("file_path") or tool_input.get("notebook_path")
    if not file_path:
        allow()
    file_path = os.path.abspath(file_path)
    directory = os.path.dirname(file_path)
    branch = git(directory, "rev-parse", "--abbrev-ref", "HEAD")
    git_root = git(directory, "rev-parse", "--show-toplevel") or None

    ws_root = None
    if git_root and os.path.isfile(os.path.join(git_root, "WORKSPACE.md")):
        ws_root = git_root
    else:
        ws_root = find_upward(directory, "WORKSPACE.md")

    root = find_upward(directory, "SDLC.md")
    if root:
        cfg = parse_config(os.path.join(root, "SDLC.md"))
        if ws_root:  # inherited values (protocol §16): an empty key takes the WORKSPACE.md value
            wcfg = parse_config(os.path.join(ws_root, "WORKSPACE.md"))
            for key in ("rigor", "code_gate"):
                if not cfg.get(key) and wcfg.get(key):
                    cfg[key] = wcfg[key]
        check_project(file_path, root, cfg, branch, git_root)

    if ws_root:
        check_workspace(file_path, ws_root, branch)
    allow()


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as e:  # fail open
        print(f"prd_gate: ignored internal error: {e}", file=sys.stderr)
        sys.exit(0)
