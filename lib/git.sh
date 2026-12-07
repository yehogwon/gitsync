# The git side of pull, push and version, run in the repo at $GITSYNC_DIR. Needs ui.sh.

remote_name() {
    git -C "$GITSYNC_DIR" config branch.main.remote 2>/dev/null || echo origin
}

# Fetch every branch of the remote, dropping ones deleted there, so `pull <branch>` and completion see them.
fetch_all() {
    local out

    if ! out="$(GIT_TERMINAL_PROMPT=0 git -C "$GITSYNC_DIR" fetch --quiet --prune "$(remote_name)" 2>&1 < /dev/null)"; then
        err "git fetch failed"
        err_output "$out"
        return 1
    fi
}

# git pull in $1, quietly (extra arguments go to git pull); on failure, an error with git's output.
git_pull() {
    local dir="$1" out
    shift

    if ! out="$(GIT_TERMINAL_PROMPT=0 git -C "$dir" pull --quiet "$@" 2>&1 < /dev/null)"; then
        err "git pull failed"
        err_output "$out"
        return 1
    fi
}

# Check out $1: a local or remote branch (pulled when it tracks one), else a commit (detached HEAD).
checkout_ref() {
    local ref="$1" remote out

    remote="$(remote_name)"
    if git -C "$GITSYNC_DIR" show-ref --verify --quiet "refs/heads/$ref" \
        || git -C "$GITSYNC_DIR" show-ref --verify --quiet "refs/remotes/$remote/$ref"; then
        out="$(git -C "$GITSYNC_DIR" checkout --quiet "$ref" 2>&1)" || { err "could not switch to $ref"; err_output "$out"; return 1; }
        git -C "$GITSYNC_DIR" rev-parse --verify --quiet '@{u}' >/dev/null || return 0
        git_pull "$GITSYNC_DIR" --ff-only
    elif git -C "$GITSYNC_DIR" rev-parse --verify --quiet "$ref^{commit}" >/dev/null; then
        out="$(git -C "$GITSYNC_DIR" checkout --quiet --detach "$ref" 2>&1)" || { err "could not check out $ref"; err_output "$out"; return 1; }
    else
        err "no branch or commit named $ref"
        return 1
    fi
}

# Move modules/gitsync to the latest gitsync main; one line when it moved.
update_gitsync() {
    local sub="$GITSYNC_DIR/modules/gitsync" before="" after out

    [[ ! -e "$sub/.git" ]] || before="$(git -C "$sub" rev-parse --short HEAD)"
    if ! out="$(GIT_TERMINAL_PROMPT=0 git -C "$GITSYNC_DIR" submodule update --init --remote --checkout --quiet modules/gitsync 2>&1 < /dev/null)"; then
        err "could not update modules/gitsync"
        err_output "$out"
        return 1
    fi
    after="$(git -C "$sub" rev-parse --short HEAD)"
    [[ "$before" == "$after" ]] || ok "gitsync updated  $UI_DIM${before:-none} → $after$UI_RESET"
}

# "path hash" for each submodule's checked-out commit, leaving out modules/gitsync (update_gitsync's own line)
submodule_heads() {
    git -C "$GITSYNC_DIR" submodule status --recursive 2>/dev/null \
        | awk '{sub(/^[ +U-]/, ""); if ($2 != "modules/gitsync") print $2, substr($1, 1, 7)}'
}

# Check out every submodule at its recorded commit (modules/gitsync has update = none, so it is skipped),
# then one line for the submodules and one per submodule that moved. Nothing when the repo has none.
update_submodules() {
    local before path hash old total=0 moved=0 out lines=()

    before="$(submodule_heads)"
    if ! out="$(GIT_TERMINAL_PROMPT=0 git -C "$GITSYNC_DIR" submodule update --init --recursive --quiet 2>&1 < /dev/null)"; then
        err "could not update submodules"
        err_output "$out"
        return 1
    fi
    while read -r path hash; do
        total=$((total + 1))
        old="$(awk -v p="$path" '$1 == p {print $2}' <<< "$before")"
        [[ "$old" != "$hash" ]] || continue
        moved=$((moved + 1))
        lines+=("$path ${old:-new} → $hash")
    done < <(submodule_heads)
    (( total )) || return 0
    ok "submodules: $total checked out, $moved moved"
    for path in ${lines[@]+"${lines[@]}"}; do
        note "$path"
    done
}

# What a pull in $1 from commit $2 to HEAD brought in, as one line: commits pulled with old → new hash,
# or up to date. Then the changelog. With $3, the branch or commit checked out instead: one line naming it,
# then how many commits it moved back, then the changelog of those it moved forward.
pull_summary() {
    local dir="$1" before after upstream back

    before="$(git -C "$dir" rev-parse --short "$2")"
    after="$(git -C "$dir" rev-parse --short HEAD)"
    upstream="$(git -C "$dir" rev-parse --abbrev-ref '@{u}' 2>/dev/null || echo upstream)"
    if [[ -n "${3:-}" ]]; then
        ok "checked out $3  $UI_DIM$before → $after$UI_RESET"
        back="$(git -C "$dir" rev-list --count "$after..$before")"
        (( back == 0 )) || note "moved back $(plural "$back" commit)"
        [[ -z "$(git -C "$dir" rev-list -n 1 "$before..$after")" ]] || changelog "$dir" "$before" "$after"
    elif [[ "$before" == "$after" ]]; then
        ok "up to date with $upstream"
    else
        ok "pulled $(plural "$(git -C "$dir" rev-list --count "$before..$after")" commit)  $UI_DIM$before → $after$UI_RESET"
        changelog "$dir" "$before" "$after"
    fi
}

CHANGELOG_MAX=20

# What a pull brought in: files and lines changed, then "hash subject" per commit, newest first.
changelog() {
    local dir="$1" range="$2..$3" n stat

    stat="$(git -C "$dir" diff --shortstat "$2" "$3" | awk '{
        a = 0; d = 0
        for (i = 2; i <= NF; i++) { if ($i ~ /^insertion/) a = $(i - 1); if ($i ~ /^deletion/) d = $(i - 1) }
        printf "%d file%s changed, +%d −%d", $1, ($1 == 1 ? "" : "s"), a, d
    }')"
    [[ -z "$stat" ]] || note "$stat"
    n="$(git -C "$dir" rev-list --count --no-merges "$range")"
    commit_lines "$dir" -n "$CHANGELOG_MAX" "$range"
    (( n <= CHANGELOG_MAX )) || note "… and $(( n - CHANGELOG_MAX )) more"
}

# "hash area: subject" per commit of git log in $1 (the rest are git log arguments), subjects aligned
# past the longest area. A subject with no "area: " prefix gets an italic "unknown:".
commit_lines() {
    local dir="$1" hash subject area w=0 i re='^([A-Za-z0-9._/-]+(, [A-Za-z0-9._/-]+)*): (.*)$'
    local -a hashes=() areas=() subjects=()
    shift
    while IFS=$'\t' read -r hash subject; do
        if [[ "$subject" =~ $re ]]; then
            area="${BASH_REMATCH[1]}:" subject="${BASH_REMATCH[3]}"
        else
            area="unknown:"
        fi
        hashes+=("$hash") areas+=("$area") subjects+=("$subject")
        (( ${#area} <= w )) || w=${#area}
    done < <(git --no-pager -C "$dir" log --no-merges --format='%h%x09%s' "$@")
    (( ${#hashes[@]} > 0 )) || return 0
    for i in "${!hashes[@]}"; do
        printf '    %s%s%s %s%-*s%s %s\n' "$UI_DIM" "${hashes[i]}" "$UI_RESET" \
            "$([[ "${areas[i]}" == unknown: ]] && echo "$UI_ITALIC" || echo "$UI_AREA")" "$w" "${areas[i]}" "$UI_RESET" "${subjects[i]}"
    done
}

# git push in $1 (extra arguments go to git push), as one line.
git_push_line() {
    local dir="$1" upstream="" ahead="" out
    shift

    [[ -z "$(git -C "$dir" status --porcelain)" ]] || warn "uncommitted changes stay behind; commit them to push them"
    if (( $# == 0 )) && upstream="$(git -C "$dir" rev-parse --abbrev-ref '@{u}' 2>/dev/null)"; then
        ahead="$(git -C "$dir" rev-list --count "$upstream..HEAD")"
    fi
    if ! out="$(GIT_TERMINAL_PROMPT=0 git -C "$dir" push --quiet "$@" 2>&1 < /dev/null)"; then
        err "git push failed"
        err_output "$out"
        return 1
    fi
    if [[ -z "$upstream" ]]; then
        ok "pushed"
    elif (( ahead == 0 )); then
        ok "nothing to push; up to date with $upstream"
    else
        ok "pushed $(plural "$ahead" commit) to $upstream  $UI_DIM$(git -C "$dir" rev-parse --short HEAD)$UI_RESET"
    fi
}
