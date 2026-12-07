# Output in the style of `<command> version`: a ● header naming what the command acts on, then one indented line
# per event. Colors only on a terminal, never with NO_COLOR. UI_NESTED=1 drops the header (a command run by another).
# UI_ACCENT comes from the repo's .gitsync.

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    UI_BOLD=$'\e[1;'"${UI_ACCENT}m" UI_AREA=$'\e['"${UI_ACCENT}m" UI_ITALIC=$'\e[3m' UI_DIM=$'\e[2m' UI_GREEN=$'\e[32m' UI_YELLOW=$'\e[33m' UI_RED=$'\e[31m' UI_RESET=$'\e[0m'
else
    UI_BOLD='' UI_AREA='' UI_ITALIC='' UI_DIM='' UI_GREEN='' UI_YELLOW='' UI_RED='' UI_RESET=''
fi
if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
    UI_ERR_RED=$'\e[31m' UI_ERR_RESET=$'\e[0m'
else
    UI_ERR_RED='' UI_ERR_RESET=''
fi

# header SUBJECT [DETAIL]: the subject in bold, a detail such as a hash or version dim after it.
header() {
    [[ -z "${UI_NESTED:-}" ]] || return 0
    printf '%s●%s %s%s%s' "$UI_BOLD" "$UI_RESET" "$UI_BOLD" "$1" "$UI_RESET"
    [[ -z "${2:-}" ]] || printf ' %s%s%s' "$UI_DIM" "$2" "$UI_RESET"
    printf '\n'
}

head_hash() { git -C "$GITSYNC_DIR" rev-parse --short HEAD 2>/dev/null || true; }

ui_mark() {
    printf '  %s%s%s %s\n' "$1" "$2" "$UI_RESET" "$3"
}

ok() { ui_mark "$UI_GREEN" ✓ "$*"; }
reloaded() { ui_mark "$UI_GREEN" ↺ "$*"; }
warn() { ui_mark "$UI_YELLOW" ! "$*"; }
skip() { printf '  %s– %s%s\n' "$UI_DIM" "$*" "$UI_RESET"; }
note() { printf '    %s%s%s\n' "$UI_DIM" "$*" "$UI_RESET"; }
err() { printf '  %s✗%s %s\n' "$UI_ERR_RED" "$UI_ERR_RESET" "$*" >&2; }

# A failed command's own output, indented under the ✗ line.
err_output() {
    [[ -n "$1" ]] && printf '%s\n' "$1" | sed 's/^/    /' >&2
    return 0
}

# "1 commit", "3 commits"
plural() { (( $1 == 1 )) && echo "1 $2" || echo "$1 $2s"; }

# "2 new, 23 unchanged" from count/label pairs, leaving out the zeros.
counts() {
    local out=""
    while (( $# >= 2 )); do
        (( $1 == 0 )) || out+="${out:+, }$1 $2"
        shift 2
    done
    printf '%s\n' "$out"
}
