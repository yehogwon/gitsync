# gitsync: a git repo's own command (`<command> pull|push|version` and bin/ subcommands) and its ● output.
# Source with GITSYNC_DIR set to the repo root; settings come from its .gitsync file (see README.md).

GITSYNC_HOME="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"

# Read $GITSYNC_DIR/.gitsync ("key=value" lines, # comments) into GITSYNC_* and UI_ACCENT; fail on unknown keys.
read_gitsync_config() {
    local config="$GITSYNC_DIR/.gitsync" key value

    if [[ ! -f "$config" ]]; then
        printf '  ✗ no .gitsync in %s\n' "$GITSYNC_DIR" >&2
        exit 1
    fi
    GITSYNC_COMMAND="" GITSYNC_TITLE="" UI_ACCENT='38;5;74'
    GITSYNC_SPINNER=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏) GITSYNC_GROUPS=()
    while IFS='=' read -r key value || [[ -n "$key" ]]; do
        case "$key" in
            ""|"#"*) ;;
            command) GITSYNC_COMMAND="$value" ;;
            title) GITSYNC_TITLE="$value" ;;
            accent) UI_ACCENT="$value" ;;
            spinner) read -r -a GITSYNC_SPINNER <<< "$value" ;;
            groups) read -r -a GITSYNC_GROUPS <<< "$value" ;;
            *) printf '  ✗ unknown key in %s: %s\n' "$config" "$key" >&2; exit 1 ;;
        esac
    done < "$config"
    if [[ -z "$GITSYNC_COMMAND" || -z "$GITSYNC_TITLE" ]]; then
        printf '  ✗ %s needs command= and title=\n' "$config" >&2
        exit 1
    fi
}

if [[ -z "${GITSYNC_DIR:-}" ]]; then
    printf '  ✗ GITSYNC_DIR is not set\n' >&2
    exit 1
fi
read_gitsync_config
source "$GITSYNC_HOME/lib/ui.sh"
source "$GITSYNC_HOME/lib/git.sh"
source "$GITSYNC_HOME/lib/commands.sh"
