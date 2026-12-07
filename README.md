# gitsync

The git side of a dotfiles-style repo, shared as a submodule. Used by [dotfiles](https://github.com/yehogwon/dotfiles) (`dot`) and dotfiles.agents (`agents`).

It provides:

- **`pull`, `push`, `version`**: the three git commands every such repo has.
- **A dispatcher**: `<command> <subcommand>` runs `bin/<subcommand>`, with shell completion.
- **● output**: the header-and-marks style these commands print, for the repo's other scripts to reuse.

## Commands

| Command | What it does |
| --- | --- |
| `<command> pull [<commit>]` | Fetches every branch, then pulls the checked-out branch (`--ff-only`), or switches to a branch or checks out a commit hash. Prints the commits it brought in, then checks out the other submodules at their recorded commits and says which moved. `pull main` goes back to `main`. |
| `<command> push [<git push args>]` | Pushes committed changes to the upstream; warns when uncommitted changes stay behind. |
| `<command> version [-l\|--log]` | Shows the checked-out commit and how far it is from `<remote>/main`. `--log` lists incoming and unpushed commits, or the last 10 when up to date. |

## Setup

### 1. Add the submodule

```sh
git submodule add https://github.com/yehogwon/gitsync modules/gitsync
git config -f .gitmodules submodule.modules/gitsync.branch main
git config -f .gitmodules submodule.modules/gitsync.ignore all
git config -f .gitmodules submodule.modules/gitsync.update none
```

The path must be `modules/gitsync`. The repo follows gitsync's `main` rather than a pinned commit: `pull` moves the submodule to the latest `main` before it runs the freshly pulled `bin/pull`.

- `update = none` keeps `git submodule update` and `clone --recurse-submodules` from resetting it to the recorded commit.
- `ignore = all` keeps the moved submodule out of `git status`.

### 2. Write `.gitsync` at the repo root

`key=value` lines; `#` starts a comment, and an unknown key is an error.

| Key | Required | Meaning | Default |
| --- | --- | --- | --- |
| `command` | yes | Command name, in usage lines and hints | |
| `title` | yes | Bold subject of ● headers | |
| `accent` | no | ANSI color of headers and commit areas | `38;5;74` |
| `spinner` | no | Space-separated frames shown while `version` fetches | `⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏` |
| `groups` | no | Subcommands whose own subcommands complete from `bin/<group> --commands` | none |

```sh
command=dot
title=dotfiles
```

### 3. Add the loader, `bin/lib/gitsync.sh`

It checks out the submodule on a checkout that predates it, then sources gitsync:

```bash
# Load gitsync from modules/gitsync, checking it out first on a checkout that predates it.
GITSYNC_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
if [[ ! -f "$GITSYNC_DIR/modules/gitsync/lib/gitsync.sh" ]] \
    && ! GIT_TERMINAL_PROMPT=0 git -C "$GITSYNC_DIR" submodule update --init --remote --checkout --quiet modules/gitsync < /dev/null; then
    printf '  ✗ could not check out modules/gitsync\n' >&2
    exit 1
fi
source "$GITSYNC_DIR/modules/gitsync/lib/gitsync.sh"
```

### 4. Add the commands in `bin/`

Each sources the loader and calls one function:

| Script | Calls |
| --- | --- |
| `bin/version` | `gitsync_version "$@"` |
| `bin/push` | `gitsync_push "$@"` |
| `bin/pull` | `gitsync_pull "$@"`, then the repo's own steps |

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/lib/gitsync.sh"
gitsync_version "$@"
```

`gitsync_pull` runs twice. The first call pulls, updates `modules/gitsync`, and `exec`s the freshly pulled `bin/pull`, so it never returns. The second call prints what the pull brought in, updates the other submodules and returns, and `bin/pull` goes on with its own steps.

### 5. Put the command on `PATH`

A script such as `shell/bin/dot` sources the loader and calls `gitsync_main "$@"`, which runs `bin/<subcommand>`:

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(cd -P -- "$(dirname -- "$0")/../.." && pwd)/bin/lib/gitsync.sh"
gitsync_main "$@"
```

### 6. Enable completion

From the shell's rc file (bash or zsh):

```sh
. "$REPO/modules/gitsync/shell/completions" && gitsync_complete dot
```

It completes subcommands, branches and recent `main` commits after `pull`, and a group's own subcommands after a `groups` entry.

## Using it in other scripts

Any script in the repo can source `bin/lib/gitsync.sh` and use:

| Function | Output |
| --- | --- |
| `header SUBJECT [DETAIL]` | `● SUBJECT DETAIL`, the subject bold and the detail dim |
| `ok`, `warn`, `err` | `✓`, `!`, `✗` lines (`err` goes to stderr) |
| `reloaded`, `skip`, `note` | `↺` line, dim `–` line, dim indented line |
| `plural N WORD` | `1 commit`, `3 commits` |
| `counts N LABEL ...` | `2 new, 23 unchanged`, leaving out zeros |
| `head_hash` | Short hash of the repo's `HEAD` |
| `gitsync_dispatch BIN_DIR NAME "$@"` | A nested dispatcher over the executables in `BIN_DIR` |

Colors appear only on a terminal and never with `NO_COLOR` set. `UI_NESTED=1` drops the header, for a command run by another.

## Layout

| Path | Contents |
| --- | --- |
| `lib/gitsync.sh` | Entry point: reads `.gitsync`, sources the rest |
| `lib/commands.sh` | Dispatcher, completion words, `version`, `push`, `pull` |
| `lib/git.sh` | Fetch, pull, checkout, push and changelog helpers |
| `lib/ui.sh` | ● output helpers |
| `shell/completions` | bash and zsh completion |
