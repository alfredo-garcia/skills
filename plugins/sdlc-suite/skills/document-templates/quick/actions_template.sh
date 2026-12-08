# tools/quick/actions.sh — catalog of the repo's quick actions, read by tools/quick/quick.
# Template from sdlc-suite (document-templates/quick/actions_template.sh); guide:
# document-templates/quick_actions_guide.md. Replace every example with the project's real
# commands; keep only actions whose command exists in the repo (or mark them with --needs).
#
# Format (one line per entry, plain bash, sourced by quick):
#   category <id> "<label>"
#   action <id> "<label>" '<command>' [--needs <path>] [--cmd <executable>] [--confirm]
#
#   <id>       unique, short, typed as `quick <id>` (letters, digits, . _ -)
#   <command>  single-quoted; runs with bash from the repo root
#   --needs    path (from the root) that must exist; until then the action shows "not available"
#              (e.g. an action of a project that doesn't exist yet)
#   --cmd      executable that must be on PATH (e.g. gh, docker, emulator)
#   --confirm  asks before running: for actions that change files, delete, or take long
#
# Maintenance rule: every PR that introduces a command a human runs by hand (start something,
# a maintenance task, a new script) adds its action here in the same PR; the reviewer checks it.
# In a monorepo this is the ONE catalog of the whole workspace: a project's action carries
# --needs <project folder> and is added in that project's own PR.
# Check it with: tools/quick/quick --check

category infra "Infrastructure"
action setup-check "Check the dev environment (changes nothing)" 'tools/setup/setup.sh --check' --needs tools/setup/setup.sh
action setup       "Set up / repair the dev environment"        'tools/setup/setup.sh' --needs tools/setup/setup.sh --confirm
action install     "Install dependencies"                       'pnpm install' --cmd pnpm
action ci          "CI runs of the current branch"              'gh run list --branch "$(git branch --show-current)" --limit 10' --cmd gh
action prs         "Open pull requests"                         'gh pr list' --cmd gh
action decisions   "Issues waiting for my decision"             'gh issue list --label needs-decision --assignee @me' --cmd gh

category claude "Claude"
action claude          "Open a Claude Code session here"   'claude' --cmd claude
action claude-continue "Continue the last session"         'claude --continue' --cmd claude
action claude-resume   "Pick a session to resume"          'claude --resume' --cmd claude
action worktrees       "List worktrees"                    'git worktree list'
action worktrees-prune "Prune stale worktrees"             'git worktree prune -v' --confirm
action claude-update   "Update Claude Code"                'claude update' --cmd claude

category tests "Tests & checks"
action test      "Run the tests"                 'pnpm test' --cmd pnpm
action lint      "Lint"                          'pnpm lint' --cmd pnpm
action typecheck "Type check"                    'pnpm typecheck' --cmd pnpm
action pre-pr    "Everything before opening a PR" 'pnpm lint && pnpm typecheck && pnpm test' --cmd pnpm

category misc "Manual tasks"
action status    "Branch status"                 'git status -sb && git log --oneline -5'
action format    "Format the code"               'pnpm format' --cmd pnpm --confirm
action storybook "Start Storybook of the web UI kit" 'pnpm --filter <ui-web-package> storybook' --needs '<path/to/ui-web>/package.json'
