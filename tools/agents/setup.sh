#!/usr/bin/env bash
# One command that sets up the local agents and the view of them on Matt's
# machines (Matt, 2026-12-15: "one command that sets everything up"):
#
#   tools/agents/setup.sh                 mjapc and dellpc, from either of them
#   tools/agents/setup.sh mjapc           only the machines named
#
# On each machine, over ssh for the other one:
#   - the watcher and the status pane's script, from the latest dev, installed
#     and running (watch.sh --install: runs already going carry on)
#   - herdr's integrations for the machine's agents
#   - a herdr server, if none answers
#   - the other machines in herdr's sidebar, and a tab "agent status" in the
#     workspace dinopark-agents: status.sh, with the other machines' runs
# Matt's command for all of it is `dinopark-agents` (agents.sh), which this installs and
# `dinopark-agents start` runs. Then run `herdr` on either machine. Running this again updates everything; it
# changes no checkout's working tree, and a machine it cannot reach is named at
# the end. The other machines' part needs ssh without a question: Tailscale may
# ask for a check in the browser first (`ssh mjapc` once, by hand).
set -uo pipefail

ALL="mjapc dellpc"

# Everything below runs on the machine itself: $1 its name, then the others'.
host_setup() {
	local me=$1; shift
	local repo=$HOME/Projects/dinosaur-park home=$HOME/.local/share/dinopark-agents
	local conf=$HOME/.config/dinopark/agents.env bad=0 reach="" other agent f
	# The default herdr server, the one the watcher uses, not the one of a
	# herdr pane this was started in.
	unset HERDR_ENV HERDR_SOCKET_PATH HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID
	say() { echo "  $*"; }
	fail() { echo "  PROBLEM: $*"; bad=1; }
	echo "$me"

	git -C "$repo" fetch -q origin dev || { fail "could not fetch dev in $repo"; return 1; }
	local tmp; tmp=$(mktemp -d)
	mkdir -p "$home"
	for f in watch.sh status.sh agents.sh records.py work.py dispatch.py; do
		git -C "$repo" show "origin/dev:tools/agents/$f" > "$tmp/$f" || { fail "no tools/agents/$f on dev"; rm -rf "${tmp:?}"; return 1; }
	done
	install -m 755 "$tmp/status.sh" "$tmp/agents.sh" "$home/"
	mkdir -p "$HOME/.local/bin" && ln -sfn "$home/agents.sh" "$HOME/.local/bin/dinopark-agents"
	# Its name for an hour on 2026-12-15.
	[ "$(readlink "$HOME/.local/bin/agents")" = "$home/agents.sh" ] && rm "$HOME/.local/bin/agents"

	# herdr before the watcher, so a run the watcher starts at once has its tab.
	local herdr=0
	if ! command -v herdr >/dev/null 2>&1; then
		fail "herdr is not installed: runs go on in the background"
	else
		if ! timeout 10 herdr workspace list >/dev/null 2>&1; then
			systemd-run --user --quiet --collect --unit=dinopark-herdr herdr server
			for _ in 1 2 3 4 5 6 7 8 9 10; do timeout 10 herdr workspace list >/dev/null 2>&1 && break; sleep 1; done
		fi
		if timeout 10 herdr workspace list >/dev/null 2>&1; then herdr=1; say "herdr: server running"
		else fail "herdr: its server does not answer"; fi
	fi

	# The machine's agents stay as its settings have them. The first time,
	# mjapc runs Codex only and any other machine both.
	local only=""
	[ "$me" = mjapc ] && ! grep -q '^DINOPARK_AGENTS_ONLY=' "$conf" 2>/dev/null && only=codex
	if DINOPARK_AGENTS_HOST=$me DINOPARK_AGENTS_ONLY=$only timeout 600 bash "$tmp/watch.sh" --install --start > "$tmp/out" 2>&1; then
		say "watcher: installed, $(systemctl --user is-active dinopark-agents 2>/dev/null)"
	else
		fail "watcher: --install found something wrong:"; grep -E 'NOT|NONE|PAUSED|UNKNOWN|could not' "$tmp/out" | sed 's/^ */    /'
	fi
	sed -n 's/^This machine: .*, agents: \(.*\) (in .*/  agents: \1/p; s/^  running: /  running: /p' "$tmp/out"
	local agents; agents=$(sed -n 's/^This machine: .*, agents: \(.*\) (in .*/\1/p' "$tmp/out")
	rm -rf "${tmp:?}"
	[ $herdr = 1 ] || return 1

	for agent in $(printf '%s\n' $agents | sed 's/-.*//' | sort -u); do
		if herdr integration install "$agent" >/dev/null 2>&1; then say "herdr: $agent integration installed"
		else fail "herdr: could not install the $agent integration"; fi
	done

	for other in "$@"; do
		if ! timeout 10 ssh -n -oBatchMode=yes -oConnectTimeout=5 -oStrictHostKeyChecking=yes "$other" true >/dev/null 2>&1; then
			say "note: $me cannot show $other's agents until you run 'ssh $other' once on $me"
			continue
		fi
		reach="$reach $other"
		if herdr machine list --json 2>/dev/null | python3 -c '
import json, sys
sys.exit(not any(sys.argv[1] in (m["label"], m["target"]) for m in json.load(sys.stdin)))' "$other" 2>/dev/null; then
			say "herdr: $other is in the sidebar"
		elif timeout 60 herdr machine add "$other" --label "$other" >/dev/null 2>&1; then say "herdr: added $other to the sidebar"
		else fail "herdr: could not add $other (try: herdr machine add $other)"; fi
	done

	# The status pane, opened anew so that it runs the script just installed.
	# It fetches through Matt's checkout, not an agent's clone, so that it never
	# meets an agent's own fetch there.
	local ids ws tabs cmd pane
	ids=$(herdr workspace list | python3 -c '
import json, sys
print(next((w["workspace_id"] for w in json.load(sys.stdin)["result"]["workspaces"] if w["label"] == "dinopark-agents"), ""))')
	ws=$ids
	cmd="'$home/status.sh' --repo '$repo' --every 15"
	for other in $reach; do cmd="$cmd --host $other"; done
	if [ -n "$ws" ]; then
		tabs=$(herdr tab list | python3 -c '
import json, sys
for t in json.load(sys.stdin)["result"]["tabs"]:
    if t["workspace_id"] == sys.argv[1] and t["label"] == "agent status": print(t["tab_id"])' "$ws")
		pane=$(herdr tab create --workspace "$ws" --cwd "$repo" --label "agent status" --no-focus)
	else
		tabs=""
		pane=$(herdr workspace create --cwd "$repo" --label dinopark-agents --no-focus)
	fi
	ids=$(printf '%s' "$pane" | python3 -c '
import json, sys
r = json.load(sys.stdin)["result"]
print(r["root_pane"]["pane_id"], r["tab"]["tab_id"])' 2>/dev/null)
	if [ -n "$ids" ] && herdr pane run "${ids% *}" "$cmd" >/dev/null; then
		[ -n "$ws" ] || herdr tab rename "${ids#* }" "agent status" >/dev/null
		for f in $tabs; do herdr tab close "$f" >/dev/null 2>&1; done
		say "herdr: tab \"agent status\" in dinopark-agents${reach:+, with$reach}"
	else
		fail "herdr: could not open the status tab"
	fi
	return $bad
}

hosts=${*:-$ALL}
self=$(hostname -s 2>/dev/null || hostname)
bad=""
for host in $hosts; do
	others=""
	for o in $ALL; do [ "$o" != "$host" ] && others="$others $o"; done
	if [ "$host" = "$self" ]; then to=(bash -l -s); else to=(ssh -T -oBatchMode=yes -oConnectTimeout=8 "$host" bash -l -s); fi
	# The function goes over whole, then is called with nothing to read, so
	# nothing it starts can eat the script.
	{ declare -f host_setup; printf 'host_setup %q %s < /dev/null\n' "$host" "$others"; } | timeout 900 "${to[@]}" || bad="$bad $host"
	echo
done
if [ -n "$bad" ]; then echo "Not complete on:$bad (see above). The rest is set up; run this again after fixing it."
else echo "All set up."; fi
echo "To watch: run herdr, and open dinopark-agents under each machine."
[ -z "$bad" ]
