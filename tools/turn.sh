#!/usr/bin/env bash
# One heavy job at a time on the whole computer, and none while it is hot
# (Matt, 2026-12-25: dellpc overheated).
#
#   tools/turn.sh COMMAND...    Wait for the turn, then run COMMAND
#
# The test, build, benchmark and film scripts call this by themselves. Put it
# before anything else heavy, such as `tools/turn.sh zig build test`. ./play
# and ./view never wait, and jobs wait while a game is open. A computer whose
# processor does not say how warm it is, such as a cloud container, never waits.
#
# The turn is the lock ~/.local/state/heavy-job.lock, shared with every project
# on the computer, and then gpu.lock (docs/handoffs/assignments.md). Skyrise's
# scripts/heavy takes the same two in the same order: change both together.
# Everything COMMAND starts is part of its turn. Never take gpu.lock or
# suite.lock inside one: the job would wait for itself or for a job that waits
# for it. Such a wait is ended with a message.
#
# A job starts at 70 °C or less. After a hot moment, or a job of over a minute,
# the computer must first stay cool for two minutes. A job is paused once the
# processor stays at 92 °C, or the graphics card at 86, for 12 seconds. It goes
# on at 72 and 70, and says so: measure again after a pause. One busy core can
# take dellpc from 65 to 97 °C in two seconds.
# DINOPARK_SKIP_TURN=1 is for Matt: it never waits.
set -euo pipefail

[[ $# -ge 1 ]] || { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

# DINOPARK_HAS_TURN is 1 inside a turn, and "none" where there is no turn to
# take. Scripts with either one don't come here again.
without() {
	export DINOPARK_HAS_TURN="${DINOPARK_HAS_TURN:-none}"
	exec "$@"
}
[[ -z ${DINOPARK_HAS_TURN:-}${DINOPARK_SKIP_TURN:-} ]] || without "$@"
for word in "$@"; do
	case $word in
		-h|--help|--list) without "$@" ;;
		*/gpu.lock|*/suite.lock) echo "turn.sh: leave out the flock on $word. The turn covers it." >&2; exit 2 ;;
	esac
done

# Not XDG_STATE_HOME: isolated runs change that, and the lock must stay one.
turn_lock="$HOME/.local/state/heavy-job.lock"
gpu_lock="$HOME/.cache/dinopark-agents/gpu.lock"
tick="${DINOPARK_HEAT_TICK:-3}" # seconds between looks at the temperature

# The processor's temperature in °C, or nothing if it can't be read.
processor_heat() {
	local sensor name heat
	for sensor in "${DINOPARK_SENSORS:-/sys/class/hwmon}"/hwmon*; do
		name=$(cat "$sensor/name" 2>/dev/null) || continue
		[[ $name == coretemp || $name == k10temp ]] || continue
		heat=$(cat "$sensor/temp1_input" 2>/dev/null) || continue
		[[ $heat =~ ^[0-9]+$ ]] && echo $((heat / 1000)) && return
	done
	return 0
}

card_heat() {
	local heat
	heat=$(timeout 5 nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader 2>/dev/null | head -n 1) || true
	heat=${heat%%.*}
	if [[ $heat =~ ^[0-9]+$ ]]; then echo "$heat"; else echo 0; fi
}

[[ -n $(processor_heat) ]] && command -v flock >/dev/null || without "$@"

# True if something that started this has the file open, as a lock's holder does.
held_above() { # FILE
	local file pid=$$ open
	file=$(stat -L -c %d:%i "$1" 2>/dev/null) || return 1
	while [[ $pid =~ ^[0-9]+$ ]] && ((pid > 1)); do
		open=$(stat -L -c %d:%i "/proc/$pid/fd/"* 2>/dev/null) || true
		[[ $'\n'$open$'\n' != *$'\n'$file$'\n'* ]] || return 0
		pid=$(awk '/^PPid:/ {print $2}' "/proc/$pid/status" 2>/dev/null) || return 1
	done
	return 1
}

files=()
take() { # FILE. Held until this job and all it started have ended.
	local open
	exec {open}>>"$1"
	files+=("$open")
	flock -n "$open" && return
	echo "turn.sh: waiting for another heavy job to end: $(tail -n 1 "$turn_lock" 2>/dev/null)" >&2
	flock "$open"
}

# A game somebody opened. No script's own game can be running: this has the turn.
open_game() {
	pgrep -a -u "$(id -u)" 'godot|DinosaurPark|park-view' 2>/dev/null | grep -vE -- ' (--headless|--editor|-e)( |$)' | head -n 1 | cut -c1-90
}

below() { # PROCESS. Everything it started, and what those started.
	local child
	for child in $(pgrep -P "$1"); do
		echo "$child"
		below "$child"
	done
}

# Runs beside the job until it ends, and signals nothing but the job.
watch_job() { # PROCESS
	local job=$1 began=$SECONDS hot=0 paused=() stuck="" heat card child words now
	trap '((${#paused[@]} == 0)) || kill -CONT "${paused[@]}" 2>/dev/null; exit' EXIT TERM INT HUP
	# A log that is a file is shared, so the job doesn't write over this. A pipe
	# is opened only to speak: whoever reads it waits until all have closed it.
	say() { if [[ -f /dev/fd/3 ]]; then echo "turn.sh: $1" >&3; else echo "turn.sh: $1" >>"/proc/$job/fd/2"; fi || true; }
	while kill -0 "$job"; do
		sleep "$tick"
		heat=$(processor_heat) card=$(card_heat)
		if ((${#paused[@]})); then
			((${heat:-0} <= 72 && card <= 70)) || continue
			kill -CONT "${paused[@]}"
			paused=()
			say "going on, processor $heat °C, card $card °C"
			continue
		fi
		if ((${heat:-0} < 92 && card < 86)); then hot=0
		elif ((++hot >= 4)); then
			hot=0
			paused=($job $(below "$job"))
			kill -STOP "${paused[@]}"
			say "paused, too hot: processor $heat °C, card $card °C. Times measured in this run are wrong"
			continue
		fi
		# A flock with nothing under it is still waiting. Twice in a row: stuck.
		now=""
		for child in $job $(below "$job"); do
			[[ $(cat "/proc/$child/comm") == flock && -z $(pgrep -P "$child") ]] || continue
			words=$(tr '\0' ' ' <"/proc/$child/cmdline")
			[[ $words == */gpu.lock\ * || $words == */suite.lock\ * ]] || continue
			now+=" $child "
			[[ $stuck == *" $child "* ]] || continue
			say "ended a flock that would wait forever. Leave it out, the turn covers it: $words"
			kill "$child"
		done
		stuck=$now
	done
	((SECONDS - began < 60)) || touch "$turn_lock.long"
}

mkdir -p "$(dirname "$turn_lock")" "$(dirname "$gpu_lock")"
if ! held_above "$gpu_lock"; then # Else the caller has what every turn needs.
	if ! held_above "$turn_lock"; then
		take "$turn_lock"
		echo "$(date '+%F %T') $PWD: $*" >"$turn_lock"
	fi
	take "$gpu_lock"
	touch "$gpu_lock" # work.py prunes what nobody wrote to for days.
fi
export DINOPARK_HAS_TURN=1

told=""
while game=$(open_game) && [[ -n $game ]]; do
	[[ -n $told ]] || echo "turn.sh: waiting until this game is closed: $game" >&2
	told=1
	sleep "$tick"
done

need=1 cool=0 looks=0 told=""
ended=$(stat -c %Y "$turn_lock.long" 2>/dev/null) || ended=0
(($(date +%s) - ended >= 120)) || need=40
while :; do
	heat=$(processor_heat) card=$(card_heat)
	if ((${heat:-0} <= 70 && card <= 65)); then
		((++cool < need)) || break
	else
		cool=0 need=40
	fi
	[[ -n $told ]] || echo "turn.sh: letting the computer cool first, processor $heat °C, card $card °C" >&2
	told=1
	if ((++looks > 600)); then
		echo "turn.sh: stopped, the computer did not cool down in half an hour (processor $heat °C, card $card °C). Tell Matt." >&2
		exit 1
	fi
	sleep "$tick"
done

# Started through a shell that ends, so the job never waits for it. It lets go
# of the locks and the output, or it would hold up whoever waits for those.
(
	for file in "${files[@]}"; do exec {file}>&-; done
	if [[ -f /dev/fd/2 ]]; then exec 3>&2; else exec 3>/dev/null; fi
	watch_job "$$" </dev/null >/dev/null 2>&1 &
)
exec "$@"
