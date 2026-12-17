#!/usr/bin/env bash
# `dinopark-agents`: the one command for the agents on Matt's PCs (Matt, 2026-12-15: an
# interface that makes sense). Every command covers both PCs, from either one.
#
#   dinopark-agents            what every agent is doing
#   dinopark-agents start      start them (and update everything they need)
#   dinopark-agents stop       no new work; what is going on now is finished
#   dinopark-agents stop now   stop them at once, in the middle of their work
#   dinopark-agents watch      open herdr on them
#
# Nothing starts by itself when a PC is turned on. `dinopark-agents start` runs setup.sh,
# which also installs this command (~/.local/bin/dinopark-agents) on both PCs. watch.sh
# is what gives the agents their work.
set -uo pipefail
ALL="mjapc dellpc"
self=$(hostname -s 2>/dev/null || hostname)
repo=$HOME/Projects/dinosaur-park

# Run on each PC, sent over whole: $1 its name, $2 what to do.
on_host() {
	local state=${DINOPARK_AGENTS_STATE:-$HOME/.local/state/dinopark-agents} f agent pid item log at title mins time any=""
	case $2 in stop|stopnow) systemctl --user stop dinopark-agents ;; esac
	if [ "$(systemctl --user is-active dinopark-agents 2>/dev/null)" = active ]; then echo "$1: on"; else echo "$1: off"; fi
	for f in "$state"/*.current; do
		[ -f "$f" ] || continue
		agent=$(basename "$f" .current); pid=$(cat "$state/$agent.pid" 2>/dev/null)
		[ -n "$pid" ] && grep -q dinopark-agent-run "/proc/$pid/cmdline" 2>/dev/null || continue
		read -r item log at < "$f"
		any=1
		if [ "$2" = stopnow ]; then kill "$pid" && echo "  $agent: stopping $item"; continue; fi
		title=$(grep -F "started on item $item (" "$state/watch.log" 2>/dev/null | tail -n 1 | sed 's/.*started on item [^ ]* (\(.*\)) in .*/\1/')
		mins=$(( ($(date +%s) - ${at:-$(date +%s)}) / 60 )); time="$mins min"
		[ $mins -ge 60 ] && time="$((mins / 60)) h $((mins % 60)) min"
		echo "  $agent: ${title:-$item} ($item), $time"
	done
	[ -n "$any" ] || echo "  nothing running"
	# For `claims`, not shown: the agents the watcher starts here.
	echo "#watched $1 $(. "${DINOPARK_AGENTS_CONF:-$HOME/.config/dinopark/agents.env}" >/dev/null 2>&1; echo "${DINOPARK_AGENTS_ONLY:-codex grok}")"
	for f in "$state"/*.paused; do
		[ -f "$f" ] && echo "  $(basename "$f" .paused): paused, its last run failed at once"
	done
	return 0
}

each() {
	local host to
	for host in $ALL; do
		if [ "$host" = "$self" ]; then to=(bash -s); else to=(ssh -T -oBatchMode=yes -oConnectTimeout=6 "$host" bash -s); fi
		{ declare -f on_host; echo "on_host $host $1 < /dev/null"; } | timeout 15 "${to[@]}" 2>/dev/null \
			|| echo "$host: cannot reach it (is it on? If it is, run: ssh $host)"
	done
}

# Manual claims are independent of watcher PIDs. Use the same records and
# presentation as the status pane, including when a host is unavailable.
status() {
	local machine hosts=()
	for machine in $ALL; do
		[ "$machine" = "$self" ] || hosts+=(--host "$machine")
	done
	"$(dirname "$(readlink -f "$0")")/status.sh" --once --repo "$repo" "${hosts[@]}"
}

case "${1:-} ${2:-}" in
	" ")
		status
		echo; echo "dinopark-agents start | stop | stop now | watch" ;;
	"start ")
		git -C "$repo" fetch -q origin dev && setup=$(git -C "$repo" show origin/dev:tools/agents/setup.sh) || { echo "Could not fetch dev."; exit 1; }
		echo "Starting..."
		out=$(bash -c "$setup" setup.sh 2>&1) || { printf '%s\n' "$out" | grep -A3 -E 'PROBLEM|Not complete'; echo; }
		status ;;
	"stop ") each stop | grep -v "^#"; echo; echo "No new work will start. Anything listed is being finished (dinopark-agents stop now: end it)." ;;
	"stop now") each stopnow | grep -v "^#"; echo; echo "Unfinished changes are kept in the agents' own clones." ;;
	"watch ")
		tab=$(env -u HERDR_SOCKET_PATH herdr tab list 2>/dev/null | python3 -c '
import json, sys
print(next(t["tab_id"] for t in json.load(sys.stdin)["result"]["tabs"] if t["label"] == "agent status"))' 2>/dev/null)
		[ -n "$tab" ] || { echo "Nothing to watch yet: dinopark-agents start"; exit 1; }
		env -u HERDR_SOCKET_PATH herdr tab focus "$tab" >/dev/null
		[ "${HERDR_ENV:-}" = 1 ] || exec herdr ;;
	*) echo "dinopark-agents [start | stop | stop now | watch]"; exit 2 ;;
esac
