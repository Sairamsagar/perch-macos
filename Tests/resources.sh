#!/bin/bash
# Sample the installed Quindeo process. Run once with the tray compact and
# again with the tray expanded after the interface has settled.
set -euo pipefail

samples="${1:-31}"
if [[ ! "$samples" =~ ^[0-9]+$ ]] || ((samples < 2)); then
    echo "Provide a sample count of at least two." >&2
    exit 2
fi

binary="$HOME/Applications/Quindeo.app/Contents/MacOS/Quindeo"
pid=$(/bin/ps -axo pid=,comm= | /usr/bin/awk -v binary="$binary" '
    { pid = $1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "") }
    $0 == binary && !found++ { print pid }
')
if [[ -z "$pid" ]]; then
    echo 'Quindeo is not running from ~/Applications.' >&2
    exit 1
fi

/usr/bin/pmset -g batt
/usr/bin/top -l "$samples" -s 1 -pid "$pid" -stats pid,command,cpu,time,mem,idlew,threads,power -n 1 |
    /usr/bin/awk '/^[[:space:]]*PID .*POWER/ && !header++ { print } $1 ~ /^[0-9]+$/ && $2 == "Quindeo" { print }'

echo
echo "Quindeo sleep assertions"
if ! /usr/bin/pmset -g assertions | /usr/bin/awk -v prefix="pid $pid(" '
    index($0,prefix) { print; found = 1 }
    END { exit !found }
'; then
    echo "No assertion found for PID $pid."
fi
