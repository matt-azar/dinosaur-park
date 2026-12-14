#!/usr/bin/env bash
# Starts Codex and Grok Build on their tasks without Matt passing them on
# (Matt, 2026-12-14: "I want to automate the coordination process").
#
# Every few minutes it fetches `dev` in each agent's own clone and reads
# docs/handoffs/assignments.md there. When an agent's section says
# `Status: ready` with a task id it has not started before, it starts that
# agent headless in its clone, with a prompt to read AGENTS.md and do that task.
# The agent marks the task `claimed`, then `done` (or `blocked`) as it pushes.
# One run per agent at a time, never twice for the same id, each run limited in
# time and logged. The watcher itself only fetches: it never changes a clone,
# commits or pushes.
#
#   tools/agents/watch.sh --install   copy the watcher, make missing clones, write
#                                     the settings file and start it as a systemd
#                                     user service (dinopark-agents); then --check
#   tools/agents/watch.sh --check     what it would run, the clones, each task
#   tools/agents/watch.sh --once      one look, start what is ready, then exit
#   tools/agents/watch.sh --retry codex   let the agent's last task start again
#   tools/agents/watch.sh             look every DINOPARK_AGENTS_EVERY seconds
#
# To install or update it without touching a checkout's working tree:
#   git -C ~/Projects/dinosaur-park fetch -q origin dev && git -C ~/Projects/dinosaur-park show origin/dev:tools/agents/watch.sh > /tmp/dinopark-watch.sh && bash /tmp/dinopark-watch.sh --install
#
# Logs and state: ~/.local/state/dinopark-agents/ (watch.log, logs/<agent>-<id>-<time>.log,
# <agent>.pid, <agent>.started). Stop the watcher with
# `systemctl --user stop dinopark-agents`: a run already going carries on (stop
# it with `kill $(cat ~/.local/state/dinopark-agents/codex.pid)`).
#
# Settings (~/.config/dinopark/agents.env, written by --install; any of these
# can also come from the environment):
#   CODEX_CLONE, GROK_CLONE        the clones (~/Projects/dinosaur-park-codex, -grok)
#   CODEX_BIN, GROK_BIN            the programs (codex, grok)
#   CODEX_FLAGS, GROK_FLAGS        how they run unattended (below)
#   DINOPARK_AGENTS_EVERY          seconds between looks (180)
#   DINOPARK_AGENTS_MAX_RUN        longest run, as `timeout` reads it (3h)
#   DINOPARK_AGENTS_ONLY           "codex", "grok" or both (default both)
#
# Unattended means no questions and no approvals: `codex exec
# --dangerously-bypass-approvals-and-sandbox` and `grok -p ... --always-approve`
# (Matt trusts both agents, 2026-12-14). A run has Matt's git and GitHub access
# and his whole user account, like the agent he starts by hand. The rules in
# assignments.md ("Unattended runs") keep it to its clone and its task.
set -uo pipefail

CONF=${DINOPARK_AGENTS_CONF:-$HOME/.config/dinopark/agents.env}
# shellcheck disable=SC1090
[ -f "$CONF" ] && . "$CONF"
STATE=${DINOPARK_AGENTS_STATE:-$HOME/.local/state/dinopark-agents}
EVERY=${DINOPARK_AGENTS_EVERY:-180}
MAX_RUN=${DINOPARK_AGENTS_MAX_RUN:-3h}
ONLY=${DINOPARK_AGENTS_ONLY:-codex grok}
CODEX_CLONE=${CODEX_CLONE:-$HOME/Projects/dinosaur-park-codex}
GROK_CLONE=${GROK_CLONE:-$HOME/Projects/dinosaur-park-grok}
CODEX_BIN=${CODEX_BIN:-codex}
GROK_BIN=${GROK_BIN:-grok}
CODEX_FLAGS=${CODEX_FLAGS:---dangerously-bypass-approvals-and-sandbox}
GROK_FLAGS=${GROK_FLAGS:---always-approve}
ASSIGN=docs/handoffs/assignments.md
mkdir -p "$STATE/logs"
ACTIVE=docs/handoffs/ACTIVE.md
UNIT=dinopark-agents.service

name_of() { case $1 in codex) echo "Codex" ;; grok) echo "Grok Build" ;; esac; }
clone_of() { case $1 in codex) echo "$CODEX_CLONE" ;; grok) echo "$GROK_CLONE" ;; esac; }
bin_of() { case $1 in codex) echo "$CODEX_BIN" ;; grok) echo "$GROK_BIN" ;; esac; }
stamp() { date '+%Y-%m-%d %H:%M:%S'; }
log() { mkdir -p "$STATE"; echo "$(stamp) $*" >> "$STATE/watch.log"; echo "$(stamp) $*"; }

# A line said once: repeated looks that find the same thing stay quiet.
say_once() {
	local agent=$1; shift
	local f="$STATE/$agent.said"
	if [ "$(cat "$f" 2>/dev/null)" != "$*" ]; then
		echo "$*" > "$f"
		log "$(name_of "$agent"): $*"
	fi
}

notify() {
	command -v notify-send >/dev/null 2>&1 && notify-send "Dinosaur Park agents" "$*" >/dev/null 2>&1 || true
}

# "id status" of an agent's task, read from assignments.md on stdin: the first
# `Task:` and `Status:` lines of its section ("## Codex", "## Grok Build").
task_of() {
	awk -v want="## $1" '
		$0 == want { on = 1; next }
		on && /^## / { exit }
		on && /^Task:/ && id == "" { id = $2 }
		on && /^Status:/ && st == "" { st = $2 }
		END { print (id == "" ? "-" : id), (st == "" ? "-" : st) }'
}

# The agent's run that is going, if any: its pid.
running() {
	local pid
	pid=$(cat "$STATE/$1.pid" 2>/dev/null) || return 1
	[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && grep -q "dinopark-agent-run" "/proc/$pid/cmdline" 2>/dev/null && echo "$pid"
}

prompt_for() {
	local agent=$1 id=$2 clone=$3
	cat <<EOF
You are $(name_of "$agent"), started unattended by tools/agents/watch.sh because docs/handoffs/assignments.md on dev says \`Status: ready\` for your task $id. Nobody is watching this run and nobody can answer a question, so never ask one. Work only in this clone ($clone). Read AGENTS.md and follow it: it points you to CLAUDE.md and to your task under your name in docs/handoffs/assignments.md. Do task $id exactly as written there, under "Rules for every assignment" and "Unattended runs" in that file: claim it, push each working stage, and end with your status line set to done (or blocked, with the reason) and pushed. Then stop.
EOF
}

start_run() {
	local agent=$1 id=$2 clone=$3
	local bin; bin=$(bin_of "$agent")
	local when; when=$(date '+%Y%m%d-%H%M%S')
	local out="$STATE/logs/$agent-$id-$when.log"
	local pf="$STATE/logs/$agent-$id-$when.prompt"
	mkdir -p "$STATE/logs"
	prompt_for "$agent" "$id" "$clone" > "$pf"
	local cmd
	case $agent in
		codex) cmd="exec \"\$BIN\" exec $CODEX_FLAGS -C \"\$CLONE\" -o \"\$OUT.last\" \"\$(cat \"\$PROMPT\")\"" ;;
		grok) cmd="exec \"\$BIN\" -p \"\$(cat \"\$PROMPT\")\" --cwd \"\$CLONE\" $GROK_FLAGS" ;;
	esac
	# The run: its own session (a closed terminal or a stopped watcher leaves
	# it going), limited in time, its exit status written at the end of its log.
	# "dinopark-agent-run" in its command line is how `running` knows it.
	(
		cd "$clone" || exit 1
		BIN=$bin CLONE=$clone OUT=$out PROMPT=$pf CMD=$cmd MAX=$MAX_RUN exec setsid bash -c '
			# dinopark-agent-run
			echo "[watch] $(date "+%F %T") starting in $CLONE: $BIN (limit $MAX)"
			timeout --kill-after=120 "$MAX" bash -c "$CMD"
			code=$?
			echo "[watch] $(date "+%F %T") ended, exit $code"
			exit $code' dinopark-agent-run < /dev/null >> "$out" 2>&1
	) &
	echo $! > "$STATE/$agent.pid"
	echo "$id" >> "$STATE/$agent.started"
	echo "$id $out" > "$STATE/$agent.current"
	log "$(name_of "$agent"): started on task $id (pid $!, log $out)"
	notify "$(name_of "$agent") started task $id"
}

# One look at one agent.
look() {
	local agent=$1 name clone
	name=$(name_of "$agent"); clone=$(clone_of "$agent")
	if [ ! -d "$clone/.git" ]; then
		say_once "$agent" "no clone at $clone (tools/agents/watch.sh --install makes it)"
		return
	fi
	local pid
	if pid=$(running "$agent"); then
		say_once "$agent" "running (pid $pid)"
		return
	fi
	if ! git -C "$clone" fetch -q origin dev 2>>"$STATE/watch.log"; then
		say_once "$agent" "could not fetch dev in $clone"
		return
	fi
	local text id status
	text=$(git -C "$clone" show "origin/dev:$ASSIGN" 2>/dev/null) || { say_once "$agent" "no $ASSIGN on dev"; return; }
	read -r id status < <(printf '%s\n' "$text" | task_of "$name")
	# A run that ended since the last look: say how it left its task.
	if [ -f "$STATE/$agent.current" ]; then
		local ended_id ended_log
		read -r ended_id ended_log < "$STATE/$agent.current"
		rm -f "$STATE/$agent.current"
		local how="task $ended_id ended: status on dev is now ${status:-?}"
		[ "$id" != "$ended_id" ] && how="task $ended_id ended (dev now names task $id, $status)"
		log "$name: $how ($(tail -n 1 "$ended_log" 2>/dev/null))"
		notify "$name: $how"
	fi
	if [ "$status" != "ready" ]; then
		say_once "$agent" "task $id is $status: nothing to start"
		return
	fi
	if grep -qxF -- "$id" "$STATE/$agent.started" 2>/dev/null; then
		say_once "$agent" "task $id is still ready on dev but was started before: not starting it again (see its log; a new task needs a new id)"
		return
	fi
	if git -C "$clone" show "origin/dev:$ACTIVE" 2>/dev/null | sed -n '/^## Claimed/,$p' | grep -q -- "· $name ·"; then
		say_once "$agent" "task $id is ready, but $ACTIVE already has a claim of $name's: not starting (it may be running by hand)"
		return
	fi
	if [ -n "$(git -C "$clone" status --porcelain 2>/dev/null)" ]; then
		say_once "$agent" "task $id is ready, but $clone has uncommitted changes: not starting (look at them, commit or clean them)"
		return
	fi
	if ! command -v "$(bin_of "$agent")" >/dev/null 2>&1; then
		say_once "$agent" "task $id is ready, but '$(bin_of "$agent")' is not on PATH"
		return
	fi
	echo "started $id" > "$STATE/$agent.said"
	start_run "$agent" "$id" "$clone"
}

look_all() {
	local agent
	for agent in $ONLY; do look "$agent"; done
}

check() {
	local agent bad=0
	echo "Settings: ${CONF} ($( [ -f "$CONF" ] && echo found || echo "not written: defaults" ))"
	echo "State and logs: $STATE"
	echo "Looks every ${EVERY}s, a run at most $MAX_RUN"
	for agent in $ONLY; do
		local name clone bin
		name=$(name_of "$agent"); clone=$(clone_of "$agent"); bin=$(bin_of "$agent")
		echo
		echo "$name"
		if command -v "$bin" >/dev/null 2>&1; then
			echo "  program: $(command -v "$bin") ($("$bin" --version 2>/dev/null | head -n 1))"
			local help flag
			if [ "$agent" = codex ]; then help=$("$bin" exec --help 2>&1); else help=$("$bin" --help 2>&1); fi
			for flag in $( [ "$agent" = codex ] && echo "$CODEX_FLAGS -C -o" || echo "-p --cwd $GROK_FLAGS"); do
				case $flag in -*) ;; *) continue ;; esac
				if printf '%s' "$help" | grep -q -- "${flag%%=*}"; then echo "  flag $flag: known"; else echo "  flag $flag: NOT in its --help"; bad=1; fi
			done
		else
			echo "  program: '$bin' NOT on PATH ($PATH)"; bad=1
		fi
		if [ -d "$clone/.git" ]; then
			echo "  clone: $clone, on $(git -C "$clone" branch --show-current), $( [ -n "$(git -C "$clone" status --porcelain)" ] && echo "UNCOMMITTED CHANGES" || echo clean)"
			if git -C "$clone" fetch -q origin dev 2>/dev/null; then
				local id status
				read -r id status < <(git -C "$clone" show "origin/dev:$ASSIGN" 2>/dev/null | task_of "$name")
				echo "  task on dev: $id, status $status$(grep -qxF -- "$id" "$STATE/$agent.started" 2>/dev/null && echo " (started before)")"
			else
				echo "  could not fetch dev"; bad=1
			fi
		else
			echo "  clone: NONE at $clone"; bad=1
		fi
		local pid
		if pid=$(running "$agent"); then echo "  running: pid $pid ($(cut -d' ' -f2 "$STATE/$agent.current" 2>/dev/null))"; fi
	done
	echo
	if command -v systemctl >/dev/null 2>&1; then
		echo "Service: $(systemctl --user is-active "$UNIT" 2>/dev/null || true)"
	fi
	return $bad
}

do_install() {
	# The repository's address, from wherever one is known: the checkout this
	# copy of the watcher came from, an agent's clone, Matt's checkout.
	local self; self=$(readlink -f "$0")
	local url="" d
	for d in "$(dirname "$self")/../.." "$GROK_CLONE" "$CODEX_CLONE" "$HOME/Projects/dinosaur-park"; do
		url=$(git -C "$d" remote get-url origin 2>/dev/null) && [ -n "$url" ] && break
	done
	local home=$HOME/.local/share/dinopark-agents
	mkdir -p "$home" "$STATE" "$(dirname "$CONF")"
	[ "$self" = "$home/watch.sh" ] || install -m 755 "$self" "$home/watch.sh"
	echo "Watcher copied to $home/watch.sh (run --install again after a change to it on dev)"
	if [ ! -f "$CONF" ]; then
		cat > "$CONF" <<EOF
# Settings of tools/agents/watch.sh (written by --install $(date +%F)).
# PATH as it was when the watcher was installed, so the service finds codex and grok.
PATH=$(printf '%q' "$PATH")
CODEX_CLONE=$(printf '%q' "$CODEX_CLONE")
GROK_CLONE=$(printf '%q' "$GROK_CLONE")
# CODEX_BIN=codex
# GROK_BIN=grok
# CODEX_FLAGS="--dangerously-bypass-approvals-and-sandbox"
# GROK_FLAGS="--always-approve"
# DINOPARK_AGENTS_EVERY=180
# DINOPARK_AGENTS_MAX_RUN=3h
# DINOPARK_AGENTS_ONLY="codex grok"
EOF
		echo "Settings written: $CONF"
	else
		echo "Settings kept: $CONF"
	fi
	local agent
	for agent in $ONLY; do
		local clone; clone=$(clone_of "$agent")
		if [ ! -d "$clone/.git" ]; then
			echo "Making $(name_of "$agent")'s clone: $clone"
			{ [ -n "$url" ] && git clone -q -b dev "$url" "$clone" && (cd "$clone" && tools/setup.sh --no-import); } \
				|| echo "  could not make it: do it by hand (docs/handoffs/assignments.md, Local and cloud)"
		fi
	done
	if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
		mkdir -p "$HOME/.config/systemd/user"
		cat > "$HOME/.config/systemd/user/$UNIT" <<EOF
[Unit]
Description=Dinosaur Park: start Codex and Grok Build on ready tasks (tools/agents/watch.sh)

[Service]
ExecStart=$home/watch.sh
Restart=on-failure
RestartSec=60
# Stopping the watcher leaves a run that is going alone.
KillMode=process

[Install]
WantedBy=default.target
EOF
		systemctl --user daemon-reload
		systemctl --user enable --now "$UNIT" && systemctl --user restart "$UNIT"
		echo "Service $UNIT started (systemctl --user status $UNIT, journalctl --user -u $UNIT)"
	else
		echo "No systemd user session here. Run it in tmux instead:"
		echo "  tmux new -d -s dinopark-agents $home/watch.sh"
	fi
	echo
	check
}

case ${1:-} in
	--install) do_install ;;
	--retry)
		# Start an agent's last task again at the next look (its id leaves the started list).
		agent=${2:-}; [ -n "$(name_of "$agent")" ] || { echo "--retry codex|grok"; exit 2; }
		last=$(tail -n 1 "$STATE/$agent.started" 2>/dev/null)
		[ -n "$last" ] && sed -i "\$d" "$STATE/$agent.started" && rm -f "$STATE/$agent.said" && log "$(name_of "$agent"): task $last may start again" ;;
	--check) check ;;
	--once) look_all ;;
	"")
		log "watcher started (every ${EVERY}s, agents: $ONLY)"
		while true; do
			look_all
			sleep "$EVERY"
		done ;;
	*) sed -n '2,40p' "$0"; exit 2 ;;
esac
