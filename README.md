# gitsync

*The git side of a dotfiles-style repo: `<command> pull`, `push` and `version`, a `<command> <subcommand>` dispatcher with shell completion, and the ● output they share. Used by [dotfiles](https://github.com/yehogwon/dotfiles) (`dot`) and dotfiles.agents (`agents`).*

## Adding it to a repo

```sh
git submodule add https://github.com/yehogwon/gitsync modules/gitsync
git config -f .gitmodules submodule.modules/gitsync.branch main
git config -f .gitmodules submodule.modules/gitsync.ignore all
git config -f .gitmodules submodule.modules/gitsync.update none
```

The repo follows gitsync's `main` rather than a pinned commit: `pull` moves `modules/gitsync` to the latest `main` before it runs the freshly pulled `bin/pull`. `update = none` keeps a plain `git submodule update` (and `clone --recurse-submodules`) from putting it back on the recorded commit, and `ignore = all` keeps the moved submodule out of `git status`. The path must be `modules/gitsync`.

Then, in the repo:

- **`.gitsync`** at the root, `key=value` lines:

  ```sh
  command=dot                     # the command name, in usage lines and hints
  title=dotfiles                  # the bold subject of ● headers
  accent=38;5;74                  # ANSI color of headers and commit areas (default 38;5;74)
  spinner=⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏     # frames shown while `version` fetches (this is the default)
  groups=herdr                    # commands whose own subcommands complete from `bin/<group> --commands`
  ```

- **`bin/lib/gitsync.sh`**, which checks out the submodule when a checkout predates it and sources gitsync:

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

- **`bin/version`** and **`bin/push`**, which source it and call `gitsync_version "$@"` or `gitsync_push "$@"`.
- **`bin/pull`**, which calls `gitsync_pull "$@"` and then runs the repo's own steps. The first run never returns (it runs the freshly pulled `bin/pull`); the second prints what the pull brought in and returns.
- **The command on `PATH`**, such as `shell/bin/dot`, which sources `bin/lib/gitsync.sh` and calls `gitsync_main "$@"` to run `bin/<command>`.
- **Completion**: source `modules/gitsync/shell/completions` from the shell, then `gitsync_complete dot`.

Other scripts in the repo can source `bin/lib/gitsync.sh` for the ● output (`header`, `ok`, `warn`, `skip`, `note`, `err`, `plural`, `counts`, `head_hash`) and `gitsync_dispatch BIN_DIR NAME "$@"` for a nested dispatcher such as `agents herdr`.
