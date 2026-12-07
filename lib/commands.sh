# The commands every gitsync repo shares: the dispatcher, completion words, version, push and pull.

# Executables in $1, one name per line.
list_commands() {
    local f
    for f in "$1"/*; do
        [[ -f "$f" && -x "$f" ]] || continue
        printf '%s\n' "${f##*/}"
    done
}

# gitsync_dispatch BIN_DIR NAME [command [args...]]: run BIN_DIR/<command>; NAME is how usage names the caller.
gitsync_dispatch() {
    local bin_dir="$1" name="$2" cmd
    shift 2

    case "${1:-}" in
        ""|-h|--help|help)
            printf 'usage: %s <command> [args...]\n\ncommands:\n' "$name"
            list_commands "$bin_dir" | sed 's/^/  /'
            return 0
            ;;
        --commands)
            list_commands "$bin_dir"
            return 0
            ;;
    esac

    cmd="$1"
    shift
    if [[ ! -f "$bin_dir/$cmd" || ! -x "$bin_dir/$cmd" ]]; then
        printf '%s: unknown command: %s\n\n' "$name" "$cmd" >&2
        gitsync_dispatch "$bin_dir" "$name" >&2
        exit 1
    fi
    exec "$bin_dir/$cmd" "$@"
}

# The repo's own command, such as `dot`: bin/<command>, plus --complete for the shell completions.
gitsync_main() {
    if [[ "${1:-}" == --complete ]]; then
        complete_words "${2:-}"
        return 0
    fi
    gitsync_dispatch "$GITSYNC_DIR/bin" "$GITSYNC_COMMAND" "$@"
}

# "kind<TAB>word<TAB>description" for each word that can follow `<command> $1`: branches and recent commits
# after pull, a group's own commands after one of the .gitsync groups, else nothing (the shell completes files).
complete_words() {
    local sub="$1" remote ref group

    if [[ "$sub" == pull ]]; then
        remote="$(remote_name)"
        {
            git -C "$GITSYNC_DIR" for-each-ref --format='%(refname:short)%09%(subject)' refs/heads
            git -C "$GITSYNC_DIR" for-each-ref --format='%(refname:lstrip=3)%09%(subject)' "refs/remotes/$remote"
        } 2>/dev/null | awk -F '\t' '$1 != "HEAD" && !seen[$1]++ { print "branch\t" $0 }'
        ref="$remote/main"
        git -C "$GITSYNC_DIR" rev-parse --verify --quiet "$ref" >/dev/null || ref=main
        git -C "$GITSYNC_DIR" log -n 20 --format='commit on main%x09%h%x09%s' "$ref" 2>/dev/null
        return 0
    fi
    for group in ${GITSYNC_GROUPS[@]+"${GITSYNC_GROUPS[@]}"}; do
        [[ "$sub" == "$group" ]] || continue
        "$GITSYNC_DIR/bin/$group" --commands 2>/dev/null | sed "s/^/$GITSYNC_COMMAND $group command\t/; s/\$/\t/"
    done
}

version_usage() {
    printf 'usage: %s version [-l|--log]\n\n' "$GITSYNC_COMMAND"
    printf '  -l, --log   also list the commits a pull would bring in and those not yet pushed,\n'
    printf '              or the last 10 when up to date\n'
}

# version [-l|--log]: show the checked-out commit and how far it is from the upstream main;
# --log also lists the commits a pull would bring in and those not yet pushed, or the last 10 when up to date
gitsync_version() {
    local show_log=0
    case "$#:${1:-}" in
        0:) ;;
        1:--log|1:-l) show_log=1 ;;
        1:--help|1:-h) version_usage; return 0 ;;
        *) version_usage >&2; exit 1 ;;
    esac

    local remote upstream fetch_pid fetched hash subject width room ahead behind base changes i
    remote="$(git -C "$GITSYNC_DIR" config branch.main.remote 2>/dev/null || echo origin)"
    upstream="$remote/main"

    # A read-only fetch needs no auth, and GitHub answers HTTPS much faster than SSH,
    # so fetch a git@github.com remote over HTTPS, falling back to the remote itself.
    fetch() {
        local url
        url="$(git -C "$GITSYNC_DIR" remote get-url "$remote" 2>/dev/null || true)"
        if [[ "$url" =~ ^(ssh://)?git@github\.com[:/](.+)$ ]]; then
            GIT_TERMINAL_PROMPT=0 git -C "$GITSYNC_DIR" fetch --quiet "https://github.com/${BASH_REMATCH[2]}" \
                "+refs/heads/main:refs/remotes/$upstream" && return 0
        fi
        GIT_TERMINAL_PROMPT=0 git -C "$GITSYNC_DIR" fetch --quiet "$remote" main
    }

    fetch < /dev/null > /dev/null 2>&1 &
    fetch_pid=$!
    if [[ -t 0 && -t 1 ]]; then
        # Keys typed meanwhile still echo, but are dropped before the shell gets them back.
        tty_state="$(stty -g)"
        restore() {
            perl -MPOSIX -e 'tcflush(0, TCIFLUSH)' 2>/dev/null || true
            stty "$tty_state"
            printf '\r\e[K\e[?25h'
        }
        trap restore EXIT
        trap 'exit 130' INT TERM
        printf '\e[?25l'
        i=0
        while kill -0 "$fetch_pid" 2>/dev/null; do
            printf '\r\e[%sm%s\e[0m checking version' "$UI_ACCENT" "${GITSYNC_SPINNER[i++ % ${#GITSYNC_SPINNER[@]}]}"
            sleep 0.1
        done
        restore
        trap - EXIT INT TERM
    fi
    fetched=1
    wait "$fetch_pid" || fetched=0

    # Commit time as "<two largest units> ago (<clock time>)", e.g. "1 day 3 hr ago (yesterday 20:25)".
    when() { date -r "$1" "+$2" 2>/dev/null || date -d "@$1" "+$2"; }

    ago() {
        local t="$1" now s i v r out clock
        local names=(year month week day hr min) secs=(31536000 2592000 604800 86400 3600 60)
        now="$(date +%s)"
        s=$(( now - t ))
        (( s < 60 )) && { echo "just now"; return; }

        for (( i = 0; i < ${#secs[@]}; i++ )); do (( s >= secs[i] )) && break; done
        unit() { [[ "$2" == hr || "$2" == min ]] && echo "$1 $2" || plural "$1" "$2"; }
        v=$(( s / secs[i] ))
        out="$(unit "$v" "${names[i]}")"
        if (( i + 1 < ${#secs[@]} )); then
            r=$(( s % secs[i] / secs[i + 1] ))
            (( r > 0 )) && out+=" $(unit "$r" "${names[i + 1]}")"
        fi

        if [[ "$(when "$t" %F)" == "$(when "$now" %F)" ]]; then clock="$(when "$t" %H:%M)"
        elif [[ "$(when "$t" %F)" == "$(when $(( now - 86400 )) %F)" ]]; then clock="yesterday $(when "$t" %H:%M)"
        elif (( s < 86400 * 6 )); then clock="$(when "$t" '%a %H:%M')"
        elif [[ "$(when "$t" %Y)" == "$(when "$now" %Y)" ]]; then clock="$(when "$t" '%b %-d')"
        else clock="$(when "$t" %F)"
        fi
        echo "$out ago ($clock)"
    }

    line() { ui_mark "$@"; }

    hash="$(git -C "$GITSYNC_DIR" rev-parse --short HEAD)"
    subject="$(git --no-pager -C "$GITSYNC_DIR" log -1 --format=%s HEAD)"
    width="$(tput cols 2>/dev/null || echo 80)"
    room=$(( width - ${#hash} - 4 ))
    (( ${#subject} <= room )) || subject="${subject:0:room-1}…"
    printf "${UI_BOLD}●$UI_RESET ${UI_BOLD}%s$UI_RESET %s\n" "$hash" "$subject"
    printf "  ${UI_DIM}%s$UI_RESET\n" "committed $(ago "$(git --no-pager -C "$GITSYNC_DIR" log -1 --format=%ct HEAD)")"

    if ! git -C "$GITSYNC_DIR" rev-parse --verify --quiet "$upstream" >/dev/null; then
        line "$UI_RED" ✗ "$upstream not found"
        exit 1
    fi

    read -r ahead behind < <(git -C "$GITSYNC_DIR" rev-list --left-right --count "HEAD...$upstream")

    if (( ahead == 0 && behind == 0 )); then
        line "$UI_GREEN" ✓ "up to date with $upstream"
    elif (( ahead == 0 )); then
        line "$UI_YELLOW" ↓ "$(plural "$behind" commit) behind $upstream ${UI_DIM}($GITSYNC_COMMAND pull)$UI_RESET"
    elif (( behind == 0 )); then
        line "$UI_YELLOW" ↑ "$(plural "$ahead" commit) ahead of $upstream ${UI_DIM}($GITSYNC_COMMAND push)$UI_RESET"
    else
        line "$UI_YELLOW" ↕ "$(plural "$behind" commit) behind, $ahead ahead of $upstream"
    fi
    if (( show_log && ahead + behind == 0 )); then
        commit_lines "$GITSYNC_DIR" -n 10 HEAD
    elif (( show_log )); then
        base="$(git -C "$GITSYNC_DIR" merge-base HEAD "$upstream")"
        label() { (( ahead > 0 && behind > 0 )) && printf '  %s%s%s\n' "$UI_DIM" "$1" "$UI_RESET"; return 0; }
        if (( behind > 0 )); then label incoming; changelog "$GITSYNC_DIR" "$base" "$upstream"; fi
        if (( ahead > 0 )); then label unpushed; changelog "$GITSYNC_DIR" "$base" HEAD; fi
    fi
    (( fetched )) || line "$UI_RED" ! "could not fetch; as of the last fetch"

    changes="$(git -C "$GITSYNC_DIR" status --porcelain | wc -l | tr -d ' ')"
    (( changes == 0 )) || line "$UI_YELLOW" ± "$(plural "$changes" "uncommitted change")"
}

# push: push committed changes in the checkout to its upstream
gitsync_push() {
    header "$GITSYNC_TITLE" "$(head_hash)"
    git_push_line "$GITSYNC_DIR" "$@"
}

pull_usage() {
    printf 'usage: %s pull [<commit>]\n\n' "$GITSYNC_COMMAND"
    printf '  <commit>   a branch name to switch to and pull, or a commit hash to check out;\n'
    printf '             `%s pull main` goes back to main\n' "$GITSYNC_COMMAND"
}

# pull [<commit>]: fetch every branch, then pull the checked-out branch or check out <commit> (a branch name
# or a hash), then move modules/gitsync to the latest gitsync main and run the freshly pulled bin/pull as
# `pull --pulled-from <commit before the pull> [<commit>]`. That second run prints what the pull brought in,
# updates the other submodules and returns, and the repo's bin/pull goes on with its own steps. Keep accepting --pulled-from without <commit>:
# older checkouts run the new bin/pull that way.
gitsync_pull() {
    local before

    case "$#:${1:-}" in
        [23]:--pulled-from)
            pull_summary "$GITSYNC_DIR" "$2" "${3:-}"
            update_submodules || exit 1
            return 0
            ;;
        1:-h|1:--help) pull_usage; exit 0 ;;
        0:|1:[!-]*) ;;
        *) pull_usage >&2; exit 1 ;;
    esac

    header "$GITSYNC_TITLE" "$(head_hash)"
    before="$(git -C "$GITSYNC_DIR" rev-parse HEAD)"
    fetch_all || exit 1
    if (( $# )); then
        checkout_ref "$1" || exit 1
    elif ! git -C "$GITSYNC_DIR" symbolic-ref --quiet HEAD >/dev/null; then
        err "not on a branch (at $(git -C "$GITSYNC_DIR" rev-parse --short HEAD))"
        note "run \`$GITSYNC_COMMAND pull main\` to go back"
        exit 1
    else
        git_pull "$GITSYNC_DIR" --ff-only || exit 1
    fi
    update_gitsync || exit 1
    exec "$GITSYNC_DIR/bin/pull" --pulled-from "$before" "$@"
}
