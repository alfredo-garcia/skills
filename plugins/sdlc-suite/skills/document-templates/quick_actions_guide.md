# Guide: Quick Actions Catalog (`tools/quick/`)

> **What this is:** a good practice every project (or workspace) adopts when its development environment is set up: a small terminal menu, `quick`, that lists the commands a human runs by hand (start something, run the checks, maintenance, Claude sessions), grouped by topic, so nobody has to memorize them or dig through READMEs, `package.json` and old chats. The catalog is versioned in the repo and maintained like code: whoever introduces a manual command adds its action in the same PR.
>
> **Set up by:** `platform-engineer` Mode A (a project's dev environment) or Mode A-W (a monorepo workspace). **Maintained by:** every PR (engineering-lead Definition of Done, review checklist), and every role that suggests a manual command (protocol §5).
>
> **Reference files:** `quick/quick` (the runner, copied as is) and `quick/actions_template.sh` (the catalog's starting point). Format origin: the workspace change `ws/014` of the first workspace that adopted it.

---

## 1. What goes in the repo

```
tools/quick/
  quick        the runner (copy of document-templates/quick/quick, executable)
  actions.sh   the catalog (from document-templates/quick/actions_template.sh, with the project's real commands)
  README.md    usage, catalog format and the maintenance rule (§4)
```

- **One catalog per repo.** In a monorepo workspace it's **one catalog for the whole workspace**, at the repo root (`tools/quick/`), never one per project. Projects add their actions to that same file.
- The environment setup script (if the project has one, e.g. `tools/setup/setup.sh`) installs `quick` on the user's PATH as a **symlink** to `tools/quick/quick` (`~/.local/bin/quick`; no sudo), so the catalog is always the checkout's current one; its `--check` mode reports a missing link. Without a setup script, document `ln -s "$PWD/tools/quick/quick" ~/.local/bin/quick` in the README.
- The root `README.md` gets one line in its getting-started section pointing to `quick`.
- User-facing labels and category names are written in `SDLC.md`'s (or `WORKSPACE.md`'s) `docs_language`; ids and commands stay as they are. The runner's own messages may be translated too.

## 2. The runner

| Invocation | Does |
|---|---|
| `quick` | menu: topic → action, driven by the arrow keys: **↑/↓** move, **→** opens the topic, runs the action or confirms a `--confirm` one, **←** goes back (or exits at the top, or cancels a confirmation); also Enter, `1`-`9` to pick, `q` to quit (and `j`/`k`/`h`/`l`). The action's output stays in the normal terminal scrollback. Shows the command before running it (so it's learned) |
| `QUICK_PLAIN=1 quick` | the numbered menu (type the number, `0` goes back or exits); also used automatically when stdin/stdout isn't a terminal or `TERM=dumb` |
| `quick <id>` | runs one action directly (`quick storybook`) |
| `quick -l` | lists every action (topic, id, label, command) without running anything |
| `quick --check` | validates the catalog (unique ids, every action inside a topic, known options, no empty topic); exits 1 naming the line |

- **Root:** the git checkout or worktree you're in, if it has `tools/quick/actions.sh` (each worktree uses its own catalog); otherwise the repo where the script lives. Commands run from the root.
- **Portable:** bash 3.2 (macOS) compatible, no associative arrays, no `mapfile`, no sudo.
- **Availability:** an action with `--needs <path>` or `--cmd <executable>` shows "not available" (with the reason) while the path or executable is missing, so the catalog can carry actions of a project that doesn't exist yet.

## 3. Catalog format (`actions.sh`)

Plain bash, sourced by the runner, one line per entry:

```bash
category tests "Tests & checks"
action lint "Lint" 'pnpm lint'
action storybook "Start Storybook of the web UI kit" 'pnpm --filter @acme/ui-web storybook' --needs shared/ui/ui-web/package.json
action reset-db "Reset the local database" 'pnpm db:reset' --cmd docker --confirm
```

- `category <id> "<label>"` opens a topic; the actions after it belong to it.
- `action <id> "<label>" '<command>' [options]`: `<id>` unique, short (letters, digits, `. _ -`), typed as `quick <id>`; `<command>` single-quoted, run with bash from the root.
- Options: `--needs <path>` (a path from the root that must exist), `--cmd <executable>` (must be on PATH), `--confirm` (asks before running: actions that change files, delete, or take long). Quote any value with `<` `>` or spaces.

**Topics** (always these four, in this order; add another only with a reason):

| id | Holds |
|---|---|
| `infra` | environment setup and its check, dependency install, emulators/simulators, local services (database, containers), CI status of the branch, open PRs, issues waiting for a decision (`needs-decision`) |
| `claude` | open, continue and resume Claude Code sessions, list and prune worktrees, update Claude Code |
| `tests` | tests, lint, type check, format check, the project's checks, the combined "before a PR" run |
| `misc` | manual tasks: start a dev server or Storybook, format, changesets, branch status, maintenance scripts |

**Initial content:** only commands that already exist in the repo (package scripts, setup script, `gh`, `git`, `claude`). An action for something not built yet carries `--needs` on its folder. Never a command with a secret in it: secrets come from the environment, as everywhere else.

## 4. The maintenance rule

> Every PR that introduces a command a human runs by hand (start something, a maintenance task, a new script) adds its action to the quick actions catalog in the same PR. The reviewer checks it.

- Part of the technical Definition of Done of every task (`engineering-lead`) and of the review checklist (`pr-reviewer`, CI review): a missing action is a **should-fix** finding.
- **Any role that suggests a manual command to the user in a session** checks the catalog first (protocol §5): if the action exists, it says `quick <id>` next to the command; if not, it proposes adding it (id, label, command, options), as part of the current PR when there is one, or as a one-line change otherwise.
- **In a monorepo**, a project's PR may edit `tools/quick/actions.sh` to add or change that project's actions (marked with `--needs <project folder>`): it's the one workspace file `check_pr_scope.sh` lets a project PR touch. Changing the runner, the topics or another project's actions is a workspace change.
- `quick --check` runs in the verification of the PR that touches the catalog; wiring it into CI (report mode first) is `platform-engineer`'s call.
