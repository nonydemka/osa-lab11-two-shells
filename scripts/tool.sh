#!/usr/bin/env bash
# Lab 11 -- small admin tool, bash version (twin of tool.ps1).
#
#   ./tool.sh                 interactive menu
#   ./tool.sh disk            show disk usage
#   ./tool.sh largest [path]  ten largest files under path (default: .)
#   ./tool.sh logs            last twenty log entries
#   ./tool.sh users           currently logged-on users
#
# The non-interactive form is what cron / the systemd timer calls.
set -euo pipefail

trap 'echo "tool.sh: command failed (exit $?) at line $LINENO: $BASH_COMMAND" >&2' ERR

die() {
    echo "tool.sh: $*" >&2
    exit 1
}

show_disk() {
    df -h -x tmpfs -x devtmpfs 2>/dev/null || df -h
}

show_largest() {
    local path="${1:-.}"
    [[ -e "$path" ]] || die "path '$path' does not exist."
    [[ -d "$path" ]] || die "'$path' is a file, not a directory. Give a directory to search."
    [[ -r "$path" ]] || die "no permission to read '$path'. Try: sudo $0 largest '$path'"
    # unreadable subdirectories are skipped, not fatal
    find "$path" -xdev -type f -printf '%s\t%p\n' 2>/dev/null \
        | sort -rn | head -n 10 \
        | awk -F'\t' '{ printf "%10.1f MiB  %s\n", $1/1048576, $2 }'
}

show_logs() {
    if command -v journalctl >/dev/null 2>&1; then
        journalctl -n 20 --no-pager
    elif [[ -r /var/log/syslog ]]; then
        tail -n 20 /var/log/syslog
    else
        die "no journalctl and /var/log/syslog is not readable. Run with sudo or install systemd-journal access."
    fi
}

show_users() {
    local logged
    logged="$(who)"
    # who lists only sessions with a terminal; say so instead of printing nothing
    echo "Terminal logins (who):"
    if [[ -n "$logged" ]]; then
        echo "$logged"
    else
        echo "  none"
    fi
    if command -v loginctl >/dev/null 2>&1; then
        echo "All sessions, including ssh without a terminal (loginctl):"
        SYSTEMD_COLORS=0 loginctl list-sessions --no-legend --no-pager
    fi
}

run_action() {
    case "$1" in
        1 | disk) show_disk ;;
        2 | largest) show_largest "${2:-.}" ;;
        3 | logs) show_logs ;;
        4 | users) show_users ;;
        *) return 1 ;;
    esac
}

menu() {
    local choice path
    while true; do
        cat <<'EOF'

  1) Disk usage
  2) Ten largest files under a path
  3) Last twenty log entries
  4) Logged-on users
  q) Quit
EOF
        read -r -p "Choose 1-4 or q: " choice || exit 0
        case "$choice" in
            q | Q) exit 0 ;;
            2)
                read -r -p "Path [.]: " path || exit 0
                ( show_largest "${path:-.}" ) || true
                ;;
            1 | 3 | 4) ( run_action "$choice" ) || true ;;
            *) echo "'$choice' is not on the menu. Type 1, 2, 3, 4 or q." >&2 ;;
        esac
    done
}

if [[ $# -eq 0 ]]; then
    menu
fi

action="$1"
shift
case "$action" in
    disk | logs | users)
        [[ $# -eq 0 ]] || die "'$action' takes no arguments."
        ;;
    largest)
        [[ $# -le 1 ]] || die "'largest' takes one path. Quote paths with spaces."
        ;;
    *)
        echo "tool.sh: unknown action '$action'. Use one of: disk, largest [path], logs, users." >&2
        exit 2
        ;;
esac
run_action "$action" "$@"
