#!/usr/bin/env bash
# Starts the local agents (Codex, Grok Build) on the Backlog's open items
# without Matt passing work on (Matt, 2026-12-14: "I want to automate the
# coordination process"; 2026-12-15: one backlog for any number of agents).
#
# Every few minutes it fetches `dev` in each agent's own clone and reads the
# Backlog in docs/handoffs/assignments.md there. When an agent is idle (no run
# going, no line of its name in docs/handoffs/ACTIVE.md, a clean clone) and the
# Backlog has an item that is `State: open`, whose `Needs:` this machine has and
# that this agent has started fewer than three times, the watcher pushes a
# provisional claim to dev BEFORE starting the model. The first push wins
# across hosts. A private index keeps the clone's checkout and index untouched.
# The agent replaces the dispatch token with its files and handoff, pushes
# that claim, then edits. Only the launching watcher can return an untouched
# reservation automatically, after checking its run has ended. A real claim
# gets at most one automatic recovery. Both count toward the three starts.
#
# Agents and names: DINOPARK_AGENTS_ONLY lists this machine's agents, each a
# kind with an optional number (`codex grok`, `codex codex-2`). Each has a clone
# of its own and signs as <Kind>@<host>[-<n>]: `Codex@dellpc`, `Grok Build@dellpc`,
# `Codex@dellpc-2`. The host is DINOPARK_AGENTS_HOST (written into the settings
# file by --install). What the machine has, for `Needs:`, is DINOPARK_AGENTS_CAN
# (default: the host's name, `gpu` except on mjapc, whose GPU runs are Matt's
# call, and `fal` when FAL_KEY is set).
#
# Keep a dinopark-agents workspace per host. In a separate pane beside the
# run tabs, tools/agents/status.sh --host mjapc shows shared claims, recent
# commits, backlog and live runs here and on mjapc. Repeat --host as needed.
# It refreshes every 5 seconds (--every N). Use --once for a single snapshot.
#
# herdr (Matt, 2026-12-14): when a herdr server is running, each run opens in a
# tab of its own ("codex@dellpc item-9") in the herdr workspace `dinopark-agents`,
# so Matt sees the agents at work, and herdr marks a tab working or done. The run
# is the same as without herdr (same command, limit and log). To step in, press
# Ctrl-C in its tab: the run ends and the tab is a shell in the agent's clone
# (`codex resume --last` there carries the session on by hand). Each agent
# keeps one tab: a finished run's tab stays until that agent's next run starts,
# which closes it first (so carry on by hand in a tab of your own, not that
# one). Without herdr (not installed, no server, or DINOPARK_AGENTS_HERDR=off)
# runs go on in the background. To watch both machines, open each one's
# `dinopark-agents` workspace in herdr over ssh, side by side; cloud agents run
# elsewhere and show only in their claims and commits.
#
# herdr's sidebar lists each run as an agent, working while it runs (2026-12-15).
# Two things in the run's script do it. HERDR_AGENT names the kind: the program
# runs under `timeout`, in a process group of its own, so herdr sees only bash
# and tee in front. And the tab's title carries a spinner: an unattended run
# prints a plain log, not the screen herdr reads a state from, and without the
# title it counts as idle throughout. (`herdr pane report-agent` does not do:
# herdr drops its reports once the agent's own integration has named its
# session.) An unattended run never asks anything, so it is never blocked.
#
# tools/agents/setup.sh does all of it on both machines, herdr's part included.
#
#   tools/agents/watch.sh --install   copy the watcher, make missing clones, write
#                                     the settings file and start it as a systemd
#                                     user service (dinopark-agents), until the PC
#                                     is turned off: not started at boot; then --check
#   tools/agents/watch.sh --check     the settings, each agent, its clone and the
#                                     item it would take now
#   tools/agents/watch.sh --once      one look, start what can start, then exit
#   tools/agents/watch.sh --retry codex   let the agent's last item start again (and
#                                     end a pause after a quick failure)
#   tools/agents/watch.sh             look every DINOPARK_AGENTS_EVERY seconds
#
# To install or update it without touching a checkout's working tree (dellpc;
# on another machine set its name, and which agents run there, the first time):
#   git -C ~/Projects/dinosaur-park fetch -q origin dev && git -C ~/Projects/dinosaur-park show origin/dev:tools/agents/watch.sh > /tmp/dinopark-watch.sh && DINOPARK_AGENTS_HOST=dellpc bash /tmp/dinopark-watch.sh --install
#   ... && DINOPARK_AGENTS_HOST=mjapc DINOPARK_AGENTS_ONLY=codex bash /tmp/dinopark-watch.sh --install
# --install writes DINOPARK_AGENTS_HOST and DINOPARK_AGENTS_ONLY given this way
# into the settings file, and makes each agent's clone if it is missing
# (~/Projects/dinosaur-park-codex, -grok, -codex-2: one clone per agent). The
# agent programs must be installed and signed in on that machine.
#
# Logs and state: ~/.local/state/dinopark-agents/ (watch.log, logs/<agent>-<id>-<time>.log,
# <agent>.pid, <agent>.current = "item log start-time", <agent>.started, <agent>.tab,
# <agent>.paused after a run failed within minutes, <agent>.resume for a
# pending or attempted recovery of an unfinished claim, <agent>.dispatch for
# the original state and dispatch token, dispatch.tsv for the dispatch events), where
# <agent> is the entry in DINOPARK_AGENTS_ONLY (codex, grok, codex-2). Stop the
# watcher with `systemctl --user stop dinopark-agents`: a run already going
# carries on (stop it with `kill $(cat ~/.local/state/dinopark-agents/codex.pid)`).
#
# Settings (~/.config/dinopark/agents.env, written by --install; any of these
# can also come from the environment):
#   DINOPARK_AGENTS_HOST           this machine's name in agent names (dellpc, mjapc)
#   DINOPARK_AGENTS_ONLY           this machine's agents ("codex grok")
#   DINOPARK_AGENTS_CAN            what it has for `Needs:` (see above)
#   CODEX_CLONE, GROK_CLONE, CODEX_2_CLONE, ...   the clones (~/Projects/dinosaur-park-<agent>)
#   CODEX_BIN, GROK_BIN            the programs (codex, grok)
#   CODEX_FLAGS, GROK_FLAGS        how they run unattended (below)
#   DINOPARK_AGENTS_EVERY          seconds between looks (180)
#   DINOPARK_AGENTS_MAX_RUN        longest run, as `timeout` reads it (3h)
#   DINOPARK_AGENTS_HERDR          auto (herdr when its server answers) or off
#   HERDR_BIN                      the herdr program (herdr)
# Each run loads this file too, so a line such as `export FAL_KEY=...` reaches
# the agent whether it runs in herdr or in the background. Keep it `chmod 600`.
#
# Unattended means no questions and no approvals: `codex exec
# --dangerously-bypass-approvals-and-sandbox` and `grok -p ... --always-approve`
# (Matt trusts both agents, 2026-12-14). A run has Matt's git and GitHub access
# and his whole user account, like the agent he starts by hand. The rules in
# assignments.md ("Unattended runs") keep it to its clone and its item.
set -uo pipefail

# Given on the command line of --install, before the settings file is read.
ARG_HOST=${DINOPARK_AGENTS_HOST:-}
ARG_ONLY=${DINOPARK_AGENTS_ONLY:-}
CONF=${DINOPARK_AGENTS_CONF:-$HOME/.config/dinopark/agents.env}
# shellcheck disable=SC1090
[ -f "$CONF" ] && . "$CONF"
# An invocation from another checkout (including a hook) must not redirect
# git -C, the claim's temporary index, or a push into the caller's repository.
for var in $(git rev-parse --local-env-vars); do unset "$var"; done
unset GIT_NAMESPACE GIT_QUARANTINE_PATH
STATE=${DINOPARK_AGENTS_STATE:-$HOME/.local/state/dinopark-agents}
EVERY=${DINOPARK_AGENTS_EVERY:-180}
MAX_RUN=${DINOPARK_AGENTS_MAX_RUN:-3h}
ONLY=${DINOPARK_AGENTS_ONLY:-codex grok}
HOST=${DINOPARK_AGENTS_HOST:-$(hostname -s 2>/dev/null || hostname)}
if [ -n "${DINOPARK_AGENTS_CAN:-}" ]; then
	CAN=$DINOPARK_AGENTS_CAN
else
	CAN=$HOST
	[ "$HOST" != mjapc ] && CAN="$CAN gpu"
	[ -n "${FAL_KEY:-}" ] && CAN="$CAN fal"
fi
CODEX_BIN=${CODEX_BIN:-codex}
GROK_BIN=${GROK_BIN:-grok}
CODEX_FLAGS=${CODEX_FLAGS:---dangerously-bypass-approvals-and-sandbox}
# grok -p ends when its prompt's turn does, after waiting at most 600 s for its
# own background work (a test suite it started); grok-8 was cut off there on
# 2026-12-14 with its full suite unrun. Give it up to two hours, inside the
# run's own time limit.
GROK_FLAGS=${GROK_FLAGS:---always-approve --background-wait-timeout 7200}
HERDR=${DINOPARK_AGENTS_HERDR:-auto}
HERDR_BIN=${HERDR_BIN:-herdr}
HERDR_WS=dinopark-agents
ASSIGN=docs/handoffs/assignments.md
mkdir -p "$STATE/logs"
ACTIVE=docs/handoffs/ACTIVE.md
UNIT=dinopark-agents.service

# An agent is a kind with an optional number: codex, grok, codex-2.
kind_of() { echo "${1%%-*}"; }
num_of() { case $1 in *-*) echo "-${1#*-}" ;; *) echo "" ;; esac; }
kind_name() { case $1 in codex) echo "Codex" ;; grok) echo "Grok Build" ;; esac; }
# The name it signs with: Codex@dellpc, Grok Build@dellpc, Codex@dellpc-2.
name_of() { local k; k=$(kind_name "$(kind_of "$1")"); [ -n "$k" ] && echo "$k@$HOST$(num_of "$1")"; }
# The name it signed with before 2026-12-15 19:00 UTC, while such runs end.
old_name_of() { [ "$1" = "$(kind_of "$1")" ] && kind_name "$1"; }
clone_of() {
	local v; v="$(printf '%s' "$1" | tr 'a-z-' 'A-Z_')_CLONE"
	echo "${!v:-$HOME/Projects/dinosaur-park-$1}"
}
bin_of() { case $(kind_of "$1") in codex) echo "$CODEX_BIN" ;; grok) echo "$GROK_BIN" ;; esac; }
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

# The Backlog's items, read from assignments.md on stdin, one a line in order:
# id, needs, suits, state, title, separated by tabs ("-" for a missing line).
backlog() {
	awk '
		function out() {
			if (id != "") printf "%s\t%s\t%s\t%s\t%s\n", id, needs, suits, state, title
			id = ""
		}
		/^## Backlog/ { on = 1; next }
		!on { next }
		/^## / { out(); exit }
		/^### / {
			out(); id = $2; title = $0; sub(/^### [^ ]+ *(·|-)? */, "", title)
			needs = "-"; suits = "-"; state = "-"; gn = gs = gt = 0; next
		}
		id != "" && /^Needs:/ && !gn { gn = 1; sub(/^Needs:[ \t]*/, ""); if ($0 != "") needs = $0 }
		id != "" && /^Suits:/ && !gs { gs = 1; sub(/^Suits:[ \t]*/, ""); if ($0 != "") suits = $0 }
		id != "" && /^State:/ && !gt { gt = 1; sub(/^State:[ \t]*/, ""); if ($0 != "") state = $0 }
		END { out() }'
}

# Whether this machine has every need in a `Needs:` line (gpu, fal, dellpc,
# mjapc; a word it does not know is no bar).
needs_met() {
	local need
	[ "$1" = "-" ] && return 0
	for need in $(printf '%s' "$1" | tr 'A-Z,;' 'a-z  '); do
		case $need in
			gpu|fal|dellpc|mjapc) case " $CAN " in *" $need "*) ;; *) return 1 ;; esac ;;
		esac
	done
	return 0
}

# Count the existing one-ID-per-line history, including recovery runs.
at_limit() {
	local count
	count=$(grep -cxF -- "$2" "$STATE/$1.started" 2>/dev/null)
	(( count >= 3 ))
}

# The item an agent should take now, from the Backlog text in $2: the first
# open item it can do below its start limit (and not given to another agent
# in this look, $TAKEN), those whose Suits names its kind first, then those
# with no Suits, then the rest. Prints "id<TAB>title", or nothing.
pick() {
	local agent=$1 text=$2 kind
	kind=$(kind_name "$(kind_of "$agent")")
	local first="" second="" third="" id needs suits state title
	while IFS=$'\t' read -r id needs suits state title; do
		[ -n "$id" ] || continue
		case $state in open|open[!a-zA-Z]*) ;; *) continue ;; esac
		needs_met "$needs" || continue
		at_limit "$agent" "$id" && continue
		case " $TAKEN " in *" $id "*) continue ;; esac
		if [ "$suits" = "-" ]; then
			[ -z "$second" ] && second="$id	$title"
		elif printf '%s' "$suits" | grep -qiF -- "$kind"; then
			[ -z "$first" ] && first="$id	$title"
		else
			[ -z "$third" ] && third="$id	$title"
		fi
	done < <(printf '%s\n' "$text" | backlog)
	if [ -n "$first" ]; then echo "$first"; elif [ -n "$second" ]; then echo "$second"; elif [ -n "$third" ]; then echo "$third"; fi
}

# An item's state on dev, or "not in the Backlog".
state_of() {
	local s
	s=$(printf '%s\n' "$2" | backlog | awk -F'\t' -v id="$1" '$1 == id { print $4; exit }')
	echo "${s:-not in the Backlog}"
}

# Unix time, agent name, item, event and detail. Failed pushes aren't starts.
event() {
	printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$(name_of "$1")" "$2" "$3" "$4" >> "$STATE/dispatch.tsv"
}

# Commit exactly the two claim files on top of the snapshot used by pick().
# A plain fast-forward push arbitrates simultaneous attempts. Never rebase a
# reservation or release over a human edit. Re-read the backlog on a conflict.
# Keep this in watch.sh: --install can run from a single copy outside a repo.
dispatch_commit() {
	python3 - "$@" "$ASSIGN" "$ACTIVE" <<'PY'
import datetime
import os
import re
import subprocess
import sys
import tempfile

repo, base, name, item, token, opened, action, assignments, active = sys.argv[1:]

def git(*args, data=None):
    result = subprocess.run(["git", *args], cwd=repo, input=data, stdout=subprocess.PIPE)
    if result.returncode:
        sys.exit("Dispatch failed at git " + args[0])
    return result.stdout.decode("utf-8")

def require(ok):
    if not ok:
        sys.exit("Invalid or changed reservation for " + item)

require(re.fullmatch(r"(?:item|pool)-[0-9]+", item) and re.fullmatch(r"[A-Za-z0-9]+", token))
require(re.fullmatch(r"[\w -]+@[\w.-]+", name) and re.fullmatch(r"open(?:\W.*)?", opened))
ranked = git("show", base + ":" + assignments).splitlines(keepends=True)
claims = git("show", base + ":" + active).splitlines(keepends=True)
starts = [i for i, line in enumerate(ranked) if line.startswith("### " + item + " ")]
require(len(starts) == 1 and claims.count("## Claimed\n") == 1)
start = starts[0] + 1
end = next((i for i in range(start, len(ranked)) if ranked[i].startswith("##")), len(ranked))
states = [i for i in range(start, end) if ranked[i].startswith("State: ")]
require(len(states) == 1)
i = states[0]
marker = f" · {name} · {item} dispatch {token} · files pending · handoff pending\n"
if action == "reserve":
    require(ranked[i].rstrip("\n") == "State: " + opened)
    require(not any(f" · {item} " in line or f" · {name} · " in line for line in claims))
    today = datetime.date.today().isoformat()
    ranked[i] = f"State: claimed {today} · {name}\n"
    claims.insert(claims.index("## Claimed\n") + 1, "- " + today + marker)
    title = "Claim: " + item
else:
    claim = re.fullmatch(r"State: claimed (\d{4}-\d\d-\d\d) · " + re.escape(name) + r"\n", ranked[i])
    require(action == "release" and claim)
    line = "- " + claim[1] + marker
    require(claims.count(line) == 1)
    claims.remove(line)
    ranked[i] = "State: " + opened + "\n"
    title = "Release unadopted dispatch for " + item

with tempfile.TemporaryDirectory() as temp:
    os.environ["GIT_INDEX_FILE"] = temp + "/index"
    git("read-tree", base)
    for path, lines in ((assignments, ranked), (active, claims)):
        obj = git("hash-object", "-w", "--stdin", data="".join(lines).encode()).strip()
        git("update-index", "--cacheinfo", "100644", obj, path)
    tree = git("write-tree").strip()
    commit = git("commit-tree", tree, "-p", base, "-m", title, "-m", "Agent: " + name).strip()
    git("push", "-q", "--no-follow-tags", "origin", commit + ":refs/heads/dev")
    print(commit)
PY
}

# The agent's run that is going, if any: its pid.
running() {
	local pid
	pid=$(cat "$STATE/$1.pid" 2>/dev/null) || return 1
	[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && grep -q "dinopark-agent-run" "/proc/$pid/cmdline" 2>/dev/null && echo "$pid"
}

# A missing pid by itself is not proof that a run has ended. A wrapper in a
# late herdr tab must either hold this lock, or see the expired launch below.
idle() (
	local agent=$1 previous out started
	exec 7>"$STATE/$agent.pid.lock" || exit 1
	flock -n 7 || exit 1
	if [ -f "$STATE/$agent.current" ]; then
		read -r previous out < "$STATE/$agent.current" || exit 1
		started=${out##* }; out=${out% *}
		if [ ! -e "$out" ]; then
			[[ $started =~ ^[0-9]+$ ]] && (( $(date +%s) - started >= 120 )) || exit 1
			echo "[watch] launcher did not start, exit 125" > "$out" || exit 1
		fi
	fi
	exit 0
)

prompt_for() {
	local agent=$1 id=$2 title=$3 clone=$4 name
	name=$(name_of "$agent")
	if [ "${5:-}" = resume ]; then
		cat <<PROMPT
You are $name, running unattended in your own clone ($clone) on $HOST. Nobody can answer questions. Read AGENTS.md and follow it. Your last run ended without closing $id ("$title") on dev. Resume that claim only. Check the latest dev, your local work and handoff first. Preserve unfinished edits. If the claim is no longer yours, stop. Otherwise finish the item or release it according to docs/handoffs/assignments.md. Sign everything as $name and end every commit with \`Agent: $name\`. Push each working stage and your final handoff, State and claim removal. Never leave the item claimed. Then stop.
PROMPT
		return
	fi
	cat <<PROMPT
You are $name, running unattended in your own clone ($clone) on $HOST. Nobody can answer questions. Read AGENTS.md and follow it. Work only on $id ("$title"). The watcher has already pushed a provisional claim on dev. Pull the latest dev first. Check both State in docs/handoffs/assignments.md and the exact "$id dispatch $5" marker in docs/handoffs/ACTIVE.md belong to $name. Stop immediately if either is missing or changed. Before editing, replace that marker line with your own full claim including files and handoff. Push this as its own Claim commit and verify it succeeded. If another push displaced the marker, stop without touching their work. Follow the backlog rules, push each working stage, and finish or release the item with your handoff, State and claim removal pushed. Sign everything as $name and end every commit with \`Agent: $name\`. Then stop.
PROMPT
}

# herdr's answers are JSON, read with python3. `jget KEY.PATH` prints the string
# there; `jget ws LABEL` the id of the workspace with that label. Fails if none.
jget() {
	python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
if sys.argv[1] == "ws":
    def walk(x):
        if isinstance(x, dict):
            if x.get("label") == sys.argv[2] and isinstance(x.get("workspace_id"), str):
                print(x["workspace_id"]); sys.exit(0)
            for v in x.values(): walk(v)
        elif isinstance(x, list):
            for v in x: walk(v)
    walk(d); sys.exit(1)
if sys.argv[1] == "ok":
    sys.exit(0 if isinstance(d, dict) and "result" in d else 1)
for k in sys.argv[1].split("."):
    d = d.get(k) if isinstance(d, dict) else None
if not isinstance(d, str) or not d: sys.exit(1)
print(d)' "$@"
}

# Whether runs open in herdr: not turned off, installed, python3 there to read
# its answers, and a server that answers.
herdr_up() {
	[ "$HERDR" != off ] && command -v "$HERDR_BIN" >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1 \
		&& timeout 10 "$HERDR_BIN" workspace list 2>/dev/null | jget ok
}

# Open a herdr tab for a run in workspace $HERDR_WS (made the first time) and
# type the run into its shell. Prints the tab id. Fails if herdr says no.
herdr_open() {
	local label=$1 clone=$2 run=$3 ws answer pane tab
	ws=$(timeout 10 "$HERDR_BIN" workspace list 2>/dev/null | jget ws "$HERDR_WS")
	if [ -n "$ws" ]; then
		answer=$(timeout 10 "$HERDR_BIN" tab create --workspace "$ws" --cwd "$clone" --label "$label" --no-focus 2>>"$STATE/watch.log") || return 1
	else
		answer=$(timeout 10 "$HERDR_BIN" workspace create --cwd "$clone" --label "$HERDR_WS" --no-focus 2>>"$STATE/watch.log") || return 1
	fi
	pane=$(printf '%s' "$answer" | jget result.root_pane.pane_id) || return 1
	tab=$(printf '%s' "$answer" | jget result.tab.tab_id) || tab=""
	# Typed into whatever shell the pane has (bash, zsh, fish), so plain quoting.
	timeout 10 "$HERDR_BIN" pane run "$pane" "bash '$run'" >/dev/null 2>>"$STATE/watch.log" || return 1
	echo "${tab:-$pane}"
}

start_run() {
	local agent=$1 id=$2 title=$3 clone=$4
	local bin; bin=$(bin_of "$agent")
	local when; when=$(date '+%Y%m%d-%H%M%S-%N')
	local out="$STATE/logs/$agent-$id-$when.log"
	local pf="$STATE/logs/$agent-$id-$when.prompt"
	# The run's own script. "dinopark-agent-run" in its name, so in its command
	# line, is how `running` knows it. It writes its pid, runs the agent in the
	# clone limited in time, and copies everything to the log (and to its herdr
	# tab, when it has one), its exit status at the end.
	local run="$STATE/logs/$agent-$id-$when.dinopark-agent-run"
	mkdir -p "$STATE/logs"
	prompt_for "$agent" "$id" "$title" "$clone" "$5" > "$pf" || return 1
	local cmd
	case $(kind_of "$agent") in
		codex) cmd="exec \"\$BIN\" exec $CODEX_FLAGS -C \"\$CLONE\" -o \"\$OUT.last\" \"\$(cat \"\$PROMPT\")\"" ;;
		grok) cmd="exec \"\$BIN\" -p \"\$(cat \"\$PROMPT\")\" --cwd \"\$CLONE\" $GROK_FLAGS" ;;
	esac
	{
		echo "#!/usr/bin/env bash"
		echo "# $(name_of "$agent"), item $id: written by tools/agents/watch.sh"
		# The settings file's exports (FAL_KEY and the like) reach the agent
		# because the run loads the file itself: a run in a herdr tab has the
		# herdr server's environment, not the watcher's (until 2026-12-15 those
		# runs had no FAL_KEY and fal answered 401). First, so the run's own
		# variables below win.
		printf 'CONF=%q\n' "$CONF"
		echo '[ -f "$CONF" ] && . "$CONF"'
		printf 'export BIN=%q CLONE=%q OUT=%q PROMPT=%q\n' "$bin" "$clone" "$out" "$pf"
		printf 'export DINOPARK_AGENT_NAME=%q\n' "$(name_of "$agent")"
		printf 'export HERDR_AGENT=%q\n' "$(kind_of "$agent")"
		printf 'TITLE=%q\n' "$(name_of "$agent") $id"
		printf 'export TMPDIR=%q\n' "$HOME/.cache/dinopark-agents/tmp/$agent"
		printf 'CMD=%q MAX=%q PIDFILE=%q\n' "$cmd" "$MAX_RUN" "$STATE/$agent.pid"
		printf 'CURRENT=%q\n' "$STATE/$agent.current"
		cat <<'RUN'
# Never two at once (a herdr tab that started late beside a background run).
old=$(cat "$PIDFILE" 2>/dev/null)
if [ -n "$old" ] && [ "$old" != $$ ] && kill -0 "$old" 2>/dev/null && grep -q dinopark-agent-run "/proc/$old/cmdline" 2>/dev/null; then
	echo "[watch] this task is already running (pid $old)"; exit 0
fi
# A late tab and the background launch can both pass the pid check.
# Only the winner may clear the previous run's temporary files.
exec 9>"$PIDFILE.lock" || exit 1
flock -n 9 || exit 0
# The background fallback may already have finished, or this old tab's
# reservation may have been returned since the tab was opened.
[ ! -e "$OUT" ] && grep -qF -- " $OUT " "$CURRENT" || exit 0
echo $$ > "$PIDFILE"
cd "$CLONE" || { echo "[watch] clone unavailable, exit 1" > "$OUT"; exit 1; }
# The tab's title, from which herdr reads the run's state (a spinner: working).
# To the terminal itself, so it stays out of the log; a background run has none.
title() { [ -n "${HERDR_PANE_ID:-}" ] && { printf '\033]0;%s\007' "$1" > /dev/tty; } 2>/dev/null; }
title "⠋ $TITLE"
# Everything from here goes to the log too. tee ignores Ctrl-C (-i), so the
# run's last lines are still written.
exec > >(tee -ia "$OUT") 2>&1
tee_pid=$!
echo "[watch] $(date "+%F %T") starting in $CLONE: $BIN (limit $MAX)"
[ ! -L "$TMPDIR" ] && mkdir -p -m 700 "$TMPDIR" &&
	find "$TMPDIR" -mindepth 1 -delete || exit 1
# `timeout` keeps the agent in a process group of its own, which Ctrl-C in the
# tab does not reach, so pass Ctrl-C and `kill` on: timeout ends the whole group
# (and kills what is left after 120 s). The agent runs in the background because
# bash holds a trap back until a foreground command ends, and under `set -m`
# because it would otherwise start with Ctrl-C ignored.
agent_pid=
trap 'echo "[watch] stopping the agent"; [ -n "$agent_pid" ] && kill -TERM "$agent_pid" 2>/dev/null' INT TERM
set -m
timeout --kill-after=120 "$MAX" bash -c "$CMD" 9>&- < /dev/null &
agent_pid=$!
set +m
wait "$agent_pid"; code=$?
# A signal ends `wait` early: wait again until the agent is really gone.
while kill -0 "$agent_pid" 2>/dev/null; do wait "$agent_pid"; code=$?; done
echo "[watch] $(date "+%F %T") ended, exit $code"
exec > /dev/null 2>&1
wait "$tee_pid"
title "$TITLE ended"
RUN
	} > "$run" || return 1
	rm -f "${STATE:?}/${agent:?}.pid"
	echo "$id $out $(date +%s)" > "$STATE/$agent.current" || return 1
	echo "$id" >> "$STATE/$agent.started"
	if [ "$5" = resume ]; then
		echo "tried $id" > "$STATE/$agent.resume"
		event "$agent" "$id" recovery -
	else
		event "$agent" "$id" launched "$5"
	fi
	local where="" tab old_tab
	# One herdr tab per agent (Matt, 2026-12-14: they piled up, one a run). We
	# only get here when `running` found no run of this agent, so the tab of its
	# last run is finished: close it (its output is in that run's log).
	old_tab=$(cat "$STATE/$agent.tab" 2>/dev/null)
	if [ -n "$old_tab" ] && herdr_up; then
		timeout 10 "$HERDR_BIN" tab close "$old_tab" >/dev/null 2>>"$STATE/watch.log" || true
		rm -f "${STATE:?}/${agent:?}.tab"
	fi
	if herdr_up && tab=$(herdr_open "$(name_of "$agent" | tr 'A-Z ' 'a-z-') $id" "$clone" "$run"); then
		# The run writes its pid once the tab's shell has started it.
		local i
		for i in $(seq 1 30); do [ -s "$STATE/$agent.pid" ] && break; sleep 1; done
		if [ -s "$STATE/$agent.pid" ]; then
			where="in herdr ($HERDR_WS, tab $tab)"
			echo "$tab" > "$STATE/$agent.tab"
		else
			log "$(name_of "$agent"): herdr tab $tab did not start the run in 30 s: running it in the background instead"
			timeout 10 "$HERDR_BIN" tab close "$tab" >/dev/null 2>&1 || true
		fi
	fi
	if [ -z "$where" ]; then
		# Its own session: a closed terminal or a stopped watcher leaves it going.
		( setsid bash "$run" 8>&- < /dev/null > /dev/null 2>&1 & echo $! > "$STATE/$agent.pid" )
		where="in the background"
	fi
	log "$(name_of "$agent"): started on item $id ($title) $where (pid $(cat "$STATE/$agent.pid" 2>/dev/null), log $out)"
	notify "$(name_of "$agent") started item $id $where"
}

# Items given to an agent in this look, so no two agents start on one item.
TAKEN=""

fetch_dev() {
	git -C "$1" fetch -q --no-tags origin refs/heads/dev:refs/remotes/origin/dev &&
		git -C "$1" rev-parse --verify refs/remotes/origin/dev
}

clean_clone() {
	local changes
	changes=$(git --no-optional-locks -C "$1" status --porcelain) && [ -z "$changes" ] &&
		git -C "$1" merge-base --is-ancestor HEAD "$2"
}

# One look at one agent.
look() {
	local agent=$1 name clone
	name=$(name_of "$agent"); clone=$(clone_of "$agent")
	if [ -z "$name" ]; then
		log "unknown agent '$agent' in DINOPARK_AGENTS_ONLY (a kind is codex or grok, with an optional number: codex-2)"
		return
	fi
	if [ ! -d "$clone/.git" ]; then
		say_once "$agent" "no clone at $clone (tools/agents/watch.sh --install makes it)"
		return
	fi
	local pid
	if pid=$(running "$agent"); then
		say_once "$agent" "running (pid $pid)"
		return
	fi
	if ! idle "$agent"; then
		say_once "$agent" "waiting for launcher or live run"
		return
	fi
	local rev claims token opened expected="" marker="$STATE/$agent.dispatch"
	if ! rev=$(fetch_dev "$clone" 2>>"$STATE/watch.log"); then
		say_once "$agent" "could not fetch dev in $clone"
		return
	fi
	claims=$(git -C "$clone" show "$rev:$ACTIVE" 2>/dev/null) || { say_once "$agent" "no $ACTIVE on dev"; return; }
	if [ -f "$marker" ]; then
		# Only undo our own EXACT temporary line after this agent is idle.
		# No time-based stealing of a claim, even if the other PC is offline.
		read -r expected token opened < "$marker" || { say_once "$agent" "cannot read $marker"; return; }
		if grep -qF -- " · $name · $expected dispatch $token · " <<<"$claims"; then
			if ! clean_clone "$clone" "$rev"; then
				say_once "$agent" "WARNING: $expected still reserved but $clone has unfinished work. Review before releasing"
				return
			fi
			local released
			if ! released=$(dispatch_commit "$clone" "$rev" "$name" "$expected" "$token" "$opened" release 2>>"$STATE/watch.log"); then
				event "$agent" "$expected" error "$rev"
				say_once "$agent" "unable to return reservation for $expected, will recheck dev"
				return
			fi
			rev=$released
			event "$agent" "$expected" released "$rev"
			log "$name: returned untouched reservation for $expected to the backlog"
			claims=$(git -C "$clone" show "$rev:$ACTIVE") || return
		elif grep -qF -- " · $name · $expected dispatch " <<<"$claims"; then
			say_once "$agent" "WARNING: another dispatch owns $expected. Review before starting"
			return
		elif [ -f "$STATE/$agent.current" ]; then
			event "$agent" "$expected" adopted "$rev"
		fi
		rm -f "$marker" || return
	fi
	local text
	text=$(git -C "$clone" show "$rev:$ASSIGN" 2>/dev/null) || { say_once "$agent" "no $ASSIGN on dev"; return; }
	# The agent may have taken a different item after a race. Match the
	# exact signed owner on dev, including the number on a second clone.
	local owned title resume="" previous="" id
	owned=$(printf '%s\n' "$text" | backlog | awk -F '\t' -v owner="$name" '
		$4 ~ /^claimed / { split($4, a, " · "); if (a[2] == owner) { print $1 "\t" $5; exit } }')
	id=${owned%%	*}
	title=${owned#*	}
	if [ -f "$STATE/$agent.resume" ]; then
		read -r resume previous < "$STATE/$agent.resume"
		if [ "$previous" != "$id" ]; then
			rm -f "${STATE:?}/${agent:?}.resume"
			resume=""
		fi
	fi
	# A run that ended since the last look: say how it left its item.
	if [ -f "$STATE/$agent.current" ]; then
		local ended_id ended_log ended_at how last
		read -r ended_id ended_log < "$STATE/$agent.current"
		ended_at=${ended_log##* }
		ended_log=${ended_log% *}
		if [ -n "$id" ] && [ -z "$resume" ] && { [ -z "$expected" ] || [ "$id" = "$expected" ]; }; then
			resume=pending
			echo "$resume $id" > "$STATE/$agent.resume"
		fi
		rm -f "${STATE:?}/${agent:?}.current"
		last=$(tail -n 1 "$ended_log" 2>/dev/null)
		how="item $ended_id ended: on dev it is $(state_of "$ended_id" "$text")"
		log "$name: $how ($last)"
		event "$agent" "$ended_id" ended "${id:--}"
		notify "$name: $how"
		# A run that failed within minutes (the program not signed in, a bad
		# flag) would fail the same way on every item: stop starting this agent
		# until --retry.
		if [[ $ended_at =~ ^[0-9]+$ ]] && [ $(( $(date +%s) - ended_at )) -lt 600 ] && printf '%s' "$last" | grep -q 'exit [1-9]'; then
			echo "$ended_id" > "$STATE/$agent.paused"
			log "$name: paused: the run on $ended_id failed within minutes ($last); see its log, then tools/agents/watch.sh --retry $agent"
			notify "$name paused after a quick failure on $ended_id"
		fi
	fi
	if [ "$resume" = tried ] || { [ -n "$resume" ] && at_limit "$agent" "$id"; }; then
		say_once "$agent" "WARNING: $id still claimed after recovery or start limit; review and release it"
		return
	fi
	if [ -f "$STATE/$agent.paused" ]; then
		say_once "$agent" "paused since a quick failure on $(cat "$STATE/$agent.paused"): tools/agents/watch.sh --retry $agent starts it again"
		return
	fi
	if ! command -v "$(bin_of "$agent")" >/dev/null 2>&1; then
		say_once "$agent" "'$(bin_of "$agent")' is not on PATH: not starting"
		return
	fi
	if [ "$resume" = pending ]; then
		# Only the same watcher run's unfinished work can resume in a
		# dirty clone. No cleanup or checkout before the agent sees it.
		TAKEN="$TAKEN $id"
		start_run "$agent" "$id" "$title" "$clone" resume
		return
	fi
	local old
	claims=$(sed -n '/^## Claimed/,$p' <<<"$claims")
	old=$(old_name_of "$agent")
	if printf '%s\n' "$claims" | grep -qF -- "· $name ·" || { [ -n "$old" ] && printf '%s\n' "$claims" | grep -qF -- "· $old ·"; }; then
		say_once "$agent" "$ACTIVE has a claim of ${name}'s: not starting (it may be running by hand)"
		return
	fi
	if ! clean_clone "$clone" "$rev"; then
		say_once "$agent" "$clone has uncommitted or unpushed changes: not starting"
		return
	fi
	if [ -n "$id" ]; then
		say_once "$agent" "$id claims $name in the backlog but not in $ACTIVE: review before starting"
		return
	fi
	local item
	item=$(pick "$agent" "$text")
	if [ -z "$item" ]; then
		say_once "$agent" "no open item it can do (has: $CAN): idle"
		return
	fi
	id=${item%%	*}; title=${item#*	}
	# Write the recovery record before the push. Even if the push response
	# is lost, the next look can recognize this token and return the item.
	local pending reserved latest
	pending=$(mktemp "$STATE/$agent.XXXXXXXXXXXX") || return
	token=${pending##*.}
	opened=$(state_of "$id" "$text")
	printf '%s %s %s\n' "$id" "$token" "$opened" > "$pending" && mv "$pending" "$marker" || return
	if ! reserved=$(dispatch_commit "$clone" "$rev" "$name" "$id" "$token" "$opened" reserve 2>>"$STATE/watch.log"); then
		if latest=$(fetch_dev "$clone" 2>>"$STATE/watch.log") && [ "$latest" != "$rev" ]; then
			event "$agent" "$id" race "$latest"
			log "$name: dev moved before $id could be confirmed"
			# Try another eligible item on fresh dev, at most once per look.
			if [ "${2:-}" != retry ]; then look "$agent" retry; fi
		else
			event "$agent" "$id" error "$rev"
			say_once "$agent" "could not reserve $id on dev, not launching (see watch.log)"
		fi
		return
	fi
	event "$agent" "$id" reserved "$reserved"
	TAKEN="$TAKEN $id"
	echo "started $id" > "$STATE/$agent.said"
	start_run "$agent" "$id" "$title" "$clone" "$token"
}

look_all() (
	# A simultaneous --once must not be mistaken for a crashed launcher.
	exec 8>"$STATE/watch.lock" || exit 1
	flock -n 8 || exit 0
	local agent
	TAKEN=""
	for agent in $ONLY; do look "$agent"; done
)

check() {
	local agent bad=0
	echo "Settings: ${CONF} ($( [ -f "$CONF" ] && echo found || echo "not written: defaults" ))"
	echo "State and logs: $STATE"
	echo "This machine: $HOST, has: $CAN (for Needs:)"
	echo "Looks every ${EVERY}s, a run at most $MAX_RUN"
	for program in python3 flock; do
		if ! command -v "$program" >/dev/null; then echo "$program NOT on PATH (required for dispatch)"; bad=1; fi
	done
	if [ -n "${FAL_KEY:-}" ]; then echo "FAL_KEY: set (each run loads the settings file)"
	else echo "FAL_KEY: not set (items that need fal are not started here; export FAL_KEY=... in $CONF)"; fi
	if [ "$HERDR" = off ]; then echo "herdr: off (DINOPARK_AGENTS_HERDR=off), runs go in the background"
	elif ! command -v "$HERDR_BIN" >/dev/null 2>&1; then echo "herdr: '$HERDR_BIN' not on PATH, runs go in the background"
	elif ! command -v python3 >/dev/null 2>&1; then echo "herdr: found, but no python3 to read its answers, runs go in the background"
	elif herdr_up; then echo "herdr: $(command -v "$HERDR_BIN") answers, runs open in its workspace $HERDR_WS"
	else echo "herdr: $(command -v "$HERDR_BIN") found but no server answers now, runs go in the background (start herdr to watch them)"
	fi
	TAKEN=""
	for agent in $ONLY; do
		local name clone bin
		name=$(name_of "$agent"); clone=$(clone_of "$agent"); bin=$(bin_of "$agent")
		echo
		if [ -z "$name" ]; then echo "$agent: UNKNOWN (a kind is codex or grok, with an optional number: codex-2)"; bad=1; continue; fi
		echo "$name ($agent)"
		if command -v "$bin" >/dev/null 2>&1; then
			echo "  program: $(command -v "$bin") ($("$bin" --version 2>/dev/null | head -n 1))"
			local help flag
			if [ "$(kind_of "$agent")" = codex ]; then help=$("$bin" exec --help 2>&1); else help=$("$bin" --help 2>&1); fi
			for flag in $( [ "$(kind_of "$agent")" = codex ] && echo "$CODEX_FLAGS -C -o" || echo "-p --cwd $GROK_FLAGS"); do
				case $flag in -*) ;; *) continue ;; esac
				if printf '%s' "$help" | grep -q -- "${flag%%=*}"; then echo "  flag $flag: known"
				elif [ "$(kind_of "$agent")" = grok ] && "$bin" $GROK_FLAGS --help >/dev/null 2>&1 < /dev/null; then echo "  flag $flag: accepted (not in its --help)"
				else echo "  flag $flag: NOT in its --help"; bad=1; fi
			done
		else
			echo "  program: '$bin' NOT on PATH ($PATH)"; bad=1
		fi
		if [ -d "$clone/.git" ]; then
			echo "  clone: $clone, on $(git -C "$clone" branch --show-current), $( [ -n "$(git --no-optional-locks -C "$clone" status --porcelain)" ] && echo "UNCOMMITTED CHANGES" || echo clean)"
			if ! git -C "$clone" var GIT_AUTHOR_IDENT >/dev/null 2>&1 || ! git -C "$clone" var GIT_COMMITTER_IDENT >/dev/null 2>&1; then
				echo "  Git identity NOT configured for dispatch"; bad=1
			fi
			if fetch_dev "$clone" >/dev/null 2>&1; then
				local text item
				text=$(git -C "$clone" show "origin/dev:$ASSIGN" 2>/dev/null)
				item=$(pick "$agent" "$text")
				if [ -n "$item" ]; then
					echo "  would take: ${item%%	*} (${item#*	})"
					TAKEN="$TAKEN ${item%%	*}"
				else
					echo "  would take: nothing (no open item it can do)"
				fi
			else
				echo "  could not fetch dev"; bad=1
			fi
		else
			echo "  clone: NONE at $clone"; bad=1
		fi
		local pid
		if pid=$(running "$agent"); then echo "  running: pid $pid ($(cut -d' ' -f1,2 "$STATE/$agent.current" 2>/dev/null))"; fi
		[ -f "$STATE/$agent.resume" ] && echo "  claim recovery: $(cat "$STATE/$agent.resume")"
		[ -f "$STATE/$agent.paused" ] && echo "  PAUSED after a quick failure on $(cat "$STATE/$agent.paused") (--retry $agent)"
	done
	echo
	if command -v systemctl >/dev/null 2>&1; then
		echo "Service: $(systemctl --user is-active "$UNIT" 2>/dev/null || true)"
	fi
	return $bad
}

# Write NAME=VALUE into the settings file, replacing a line of that name.
set_conf() {
	local key=$1 value=$2 line
	line="$key=$(printf '%q' "$value")"
	if grep -q "^$key=" "$CONF" 2>/dev/null; then
		local tmp; tmp=$(mktemp)
		# Through the environment: `awk -v` would eat the backslash in
		# `codex\ grok`, and loading that line would then run `grok`.
		K="$key" LINE="$line" awk 'index($0, ENVIRON["K"] "=") == 1 { print ENVIRON["LINE"]; next } { print }' "$CONF" > "$tmp" && cat "$tmp" > "$CONF"
		rm -f "${tmp:?}"
	else
		printf '%s\n' "$line" >> "$CONF"
	fi
}

do_install() {
	# The repository's address, from wherever one is known: the checkout this
	# copy of the watcher came from, an agent's clone, Matt's checkout.
	local self; self=$(readlink -f "$0")
	local url="" d agent
	for d in "$(dirname "$self")/../.." $(for agent in $ONLY; do clone_of "$agent"; done) "$HOME/Projects/dinosaur-park"; do
		url=$(git -C "$d" remote get-url origin 2>/dev/null) && [ -n "$url" ] && break
	done
	local home=$HOME/.local/share/dinopark-agents
	mkdir -p "$home" "$STATE" "$(dirname "$CONF")"
	[ "$self" = "$home/watch.sh" ] || install -m 755 "$self" "$home/watch.sh" || return 1
	echo "Watcher copied to $home/watch.sh (run --install again after a change to it on dev)"
	if [ ! -f "$CONF" ]; then
		cat > "$CONF" <<CONFIG
# Settings of tools/agents/watch.sh (written by --install $(date +%F)).
# PATH as it was when the watcher was installed, so the service finds codex and grok.
PATH=$(printf '%q' "$PATH")
# CODEX_CLONE=~/Projects/dinosaur-park-codex   (and GROK_CLONE, CODEX_2_CLONE, ...)
# CODEX_BIN=codex
# GROK_BIN=grok
# CODEX_FLAGS="--dangerously-bypass-approvals-and-sandbox"
# GROK_FLAGS="--always-approve --background-wait-timeout 7200"
# DINOPARK_AGENTS_CAN="dellpc gpu fal"
# DINOPARK_AGENTS_EVERY=180
# DINOPARK_AGENTS_MAX_RUN=3h
# DINOPARK_AGENTS_HERDR=auto
# HERDR_BIN=herdr
# Exported lines reach every run, e.g. the fal key for model work:
# export FAL_KEY=<key from https://fal.ai/dashboard/keys>
CONFIG
		chmod 600 "$CONF"
		echo "Settings written: $CONF"
	else
		echo "Settings kept: $CONF"
	fi
	# The machine's name and its agents: as given now, else as the file has
	# them, else the defaults, so they are written down once.
	HOST=${ARG_HOST:-$HOST}; ONLY=${ARG_ONLY:-$ONLY}
	set_conf DINOPARK_AGENTS_HOST "$HOST"
	set_conf DINOPARK_AGENTS_ONLY "$ONLY"
	if [ -z "${DINOPARK_AGENTS_CAN:-}" ]; then
		CAN=$HOST
		[ "$HOST" != mjapc ] && CAN="$CAN gpu"
		[ -n "${FAL_KEY:-}" ] && CAN="$CAN fal"
	fi
	echo "This machine: $HOST, agents: $ONLY (in $CONF)"
	for agent in $ONLY; do
		local clone; clone=$(clone_of "$agent")
		if [ ! -d "$clone/.git" ]; then
			echo "Making the clone of $(name_of "$agent"): $clone"
			{ [ -n "$url" ] && git clone -q -b dev "$url" "$clone" && (cd "$clone" && tools/setup.sh --no-import); } \
				|| echo "  could not make it: do it by hand (docs/handoffs/assignments.md, Local and cloud)"
		fi
	done
	if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
		mkdir -p "$HOME/.config/systemd/user"
		cat > "$HOME/.config/systemd/user/$UNIT" <<UNITFILE
[Unit]
Description=Dinosaur Park: start the local agents on open Backlog items (tools/agents/watch.sh)

[Service]
ExecStart=$home/watch.sh
Restart=on-failure
RestartSec=60
# Stopping the watcher leaves a run that is going alone.
KillMode=process

[Install]
WantedBy=default.target
UNITFILE
		systemctl --user daemon-reload
		# Started now, never at boot (Matt, 2026-12-15): agents must not begin
		# work because a PC was turned on. `systemctl --user enable` is his call.
		systemctl --user restart "$UNIT"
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
		# Let an agent's last item start again at the next look (its id leaves
		# the started list), and end a pause after a quick failure.
		agent=${2:-}; [ -n "$(name_of "$agent" 2>/dev/null)" ] || { echo "--retry <agent> (one of: $ONLY)"; exit 2; }
		rm -f "${STATE:?}/${agent:?}.paused" "${STATE:?}/${agent:?}.said"
		last=$(tail -n 1 "$STATE/$agent.started" 2>/dev/null)
		# Only an explicit retry can grant a second recovery.
		if [ -n "$last" ] && grep -qxF "tried $last" "$STATE/$agent.resume" 2>/dev/null; then
			echo "pending $last" > "$STATE/$agent.resume"
		fi
		[ -n "$last" ] && sed -i "\$d" "$STATE/$agent.started" && log "$(name_of "$agent"): item $last may start again" ;;
	--check) check ;;
	--once) look_all ;;
	"")
		log "watcher started on $HOST (every ${EVERY}s, agents: $ONLY, has: $CAN)"
		while true; do
			look_all
			sleep "$EVERY"
		done ;;
	*) sed -n '2,/^set -uo/p' "$0" | sed '$d'; exit 2 ;;
esac
