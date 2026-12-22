#!/usr/bin/env bash
# Read the shared dev backlog and this host's watcher state. No watcher
# installation is needed on the machine that displays the pane.
set -eu

# Send this same reader to each host. Never source the watcher or agents.env:
# the pane needs no credentials, setup steps or writable state directory.
read_runs() {
    local state=${DINOPARK_AGENTS_STATE:-$HOME/.local/state/dinopark-agents}
    local file base pid item log start tab last
    for file in "$state"/*.current; do
        [[ -f $file ]] || continue
        base=${file%.current}
        pid=$(cat "$base.pid") || continue
        [[ $pid =~ ^[1-9][0-9]*$ ]] && grep -q dinopark-agent-run "/proc/$pid/cmdline" || continue
        read -r item log < "$file" || [[ -n $log ]] || continue
        start=${log##* }
        if [[ $log == *" "* && $start =~ ^[0-9]+$ ]]; then
            log=${log% *}
        else
            start=$(stat -c %Y "$file") || continue
        fi
        tab=$(cat "$base.tab") || tab=''
        last=''
        if [[ -f $log ]]; then
            last=$(tail -c 4096 -- "$log" | tail -n 1)
        fi
        printf '%s\t%s\t%s\t%s\t%s\n' "${base##*/}" "$item" "$(( $(date +%s) - 10#$start ))" "$tab" "${last:-waiting for output}"
    done 2>/dev/null
    # Send only event names and suite counters, never log contents or prompts.
    if [[ ${1:-} == metrics ]]; then
        local since=$(( $(date +%s) - 7 * 86400 ))
        if [[ -r $state/dispatch.tsv ]]; then
            awk -F '\t' -v t="$since" '$1 >= t && NF == 5 {print "@event\t" $4}' "$state/dispatch.tsv"
        fi
        if [[ -r $state/suites.tsv ]]; then
            awk -F '\t' -v t="$since" '$1 >= t && NF == 7 {print "@suite\t" $0}' "$state/suites.tsv"
        fi
    fi
    return 0
}

helpers=$(dirname "$(readlink -f "$0")")
here=$(cd -- "$helpers/../.." && pwd)
exec python3 -IB - "$helpers" "$here" "$(declare -f read_runs)" "$@" <<'PY'
import argparse
from pathlib import Path
from collections import Counter, defaultdict
import os
import re
import shutil
import subprocess
import sys
import time
import unicodedata

helpers, repo, reader = sys.argv[1:4]
sys.path.insert(0, helpers)
import records
parser = argparse.ArgumentParser(prog="status.sh", description="Dinosaur Park agent status")
parser.add_argument("--repo", default=repo, metavar="PATH")
parser.add_argument("--host", action="append", default=[], metavar="NAME", help="also read runs over SSH (repeatable)")
parser.add_argument("--once", action="store_true", help="print one snapshot and exit")
parser.add_argument("--metrics", action="store_true", help="show seven days of launch and suite statistics")
parser.add_argument("--check-claims", action="store_true",
                    help="check staged claims and exit without fetching or contacting hosts")
parser.add_argument("--every", type=int, default=5, metavar="N", help="refresh interval in seconds (default 5)")
args = parser.parse_args(sys.argv[4:])
if args.every < 1:
    parser.error("--every must be positive")
for host in args.host:
    if not re.fullmatch(r"[\w][\w.@:-]*", host):
        parser.error("invalid host name")
tty = sys.stdout.isatty() and os.getenv("TERM") != "dumb"


def duration(seconds):
    seconds = max(0, int(seconds))
    if seconds < 60:
        return f"{seconds}s"
    if seconds < 3600:
        return f"{seconds // 60}m"
    if seconds < 86400:
        return f"{seconds // 3600}h{seconds % 3600 // 60:02}m"
    return f"{seconds // 86400}d{seconds % 86400 // 3600:02}h"


def git(*cmd):
    return subprocess.check_output(["git", "-C", args.repo, *cmd], stderr=subprocess.PIPE,
                                   timeout=15, encoding="utf-8", errors="replace",
                                   env=dict(os.environ, GIT_TERMINAL_PROMPT="0",
                                            GIT_SSH_COMMAND="ssh -oBatchMode=yes -oStrictHostKeyChecking=yes -oUpdateHostKeys=no"))


def snapshot(rev):
    tasks = records.read(args.repo, rev)
    warnings = []
    handoffs = defaultdict(set)
    for item, r in tasks.items():
        handoffs[r["handoff"]].add(item)
    if rev:
        check_handoffs(rev, tasks, handoffs, warnings)
    return tasks, warnings


def check_handoffs(rev, items, handoffs, warnings):
    # Like handoffs.sh, inspect just the first eight lines. One Git read
    # covers all handoffs at the same revision as the backlog.
    headers = defaultdict(list)
    try:
        rows = git("grep", "--no-color", "--no-heading", "--no-column", "-n", "-m", "8",
                   "", rev, "--", "docs/handoffs/*.md")
    except subprocess.CalledProcessError as error:
        if error.returncode == 1:
            return
        raise
    for row in rows.splitlines():
        _, path, _, line = row.split(":", 3)
        headers[path].append(line)
    for path, lines in headers.items():
        header = "\n".join(lines)
        if not re.search(r"^Status:\s*open\b", header, re.M):
            continue
        # A split item may share its handoff with a successor. Legacy
        # notes with no item number can stay open for review.
        ids = handoffs[path]
        if not ids:
            match = re.search(r"\b(?:pool|item)-\d+\b", path + "\n" + header, re.I)
            if not match:
                continue
            ids.add(match[0].lower())
        if all(item not in items or items[item]["state"] == "done" for item in ids):
            states = ", ".join(f"{item} {'done' if item in items else 'missing'}" for item in sorted(ids))
            warnings.append(f"{path} still open ({states})")


def shared(lines, live):
    # Explicit destination also works in a single-branch clone of master.
    try:
        git("fetch", "-q", "--no-tags", "--no-recurse-submodules", "--no-write-fetch-head", "--no-auto-maintenance",
            "origin", "refs/heads/dev:refs/remotes/origin/dev")
    except (OSError, subprocess.SubprocessError):
        lines.append("Fetch failed. Using cached origin/dev if available.")
    rev = git("rev-parse", "--verify", "origin/dev").strip()
    now = int(time.time())
    tasks, warnings = snapshot(rev)
    lines.append("CLAIMS   origin/dev " + rev[:8])
    owners = []
    for item, record in tasks.items():
        if record["state"] not in records.LIVE:
            continue
        name, mode = record["owner"], record["mode"]
        owners.append(name)
        if mode == "watcher":
            observed = next((agents for host, agents in live.items()
                             if re.search(r"@" + re.escape(host) + r"(?:-\d+)?$", name)), None)
            if observed is None:
                mode = "watcher, host unknown"
            elif (name, item) in observed:
                mode = "watcher, running"
            elif record["state"] == "reserved":
                mode = "watcher, reserved"
            else:
                mode = "watcher, check recovery"
                warnings.append(f"{item} claimed by {name} with no matching watcher run")
        lines.append(f"  {item}  {name}  [{mode}]  {record['title']}")
        if records.activity(record):
            lines.append("    " + records.activity(record))
        lines.append("    " + record["handoff"])

    recent = {}
    log = git("log", "--since=24 hours ago", "--format=%ct%x00%h%x00%s%x00%B%x00", rev)
    fields = log.split("\0")
    for i in range(0, len(fields) - 1, 4):
        stamp, sha, subject, body = fields[i:i+4]
        for name in re.findall(r"^Agent:[ \t]*(.+)$", body, re.M):
            name = name.strip()
            if name and name not in recent:
                recent[name] = (now - int(stamp), sha, subject)
    for name in owners:
        if name not in recent or recent[name][0] >= 7200:
            warnings.append(f"{name} has no signed commit on dev in 2h")
    for item in records.silent(args.repo, rev, tasks, now):
        warnings.append(f"{item} has lapsed. The next work.py change releases it")
    lines.extend("  WARNING  " + w for w in warnings)
    lines.append("AGENTS   latest commit in 24h")
    for name, (age, sha, subject) in recent.items():
        lines.append(f"  {duration(age):>6}  {name}  {sha}  {subject}")

    counts = Counter(records.state(tasks, item) for item in tasks)
    lines.append("BACKLOG  " + "  ".join(f"{n} {s}" for s, n in sorted(counts.items())))
    for item, r in tasks.items():
        status = records.state(tasks, item)
        if status == "open":
            lines.append(f"  {item}  [{', '.join(r.get('needs', [])) or 'anywhere'}]  {r['title']}")
        elif status in ("waiting", "blocked"):
            lines.append(f"  {item}  [{status}]  {r['next']}")


def runs(lines, host, live, events, suites):
    cmd = ["bash", "-s"]
    if host:
        cmd = ["ssh", "-T", "-oBatchMode=yes", "-oConnectTimeout=4", "-oStrictHostKeyChecking=yes",
               "-oUpdateHostKeys=no", "-oClearAllForwardings=yes", "--", host, *cmd]
    label = host or os.getenv("DINOPARK_AGENTS_HOST") or os.uname().nodename
    try:
        output = subprocess.check_output(cmd, input=reader + ("\nread_runs metrics\n" if args.metrics else "\nread_runs\n"), timeout=6,
                                         stderr=subprocess.PIPE, encoding="utf-8", errors="replace")
    except (OSError, subprocess.SubprocessError):
        lines.append(f"  {label}  " + ("SSH unavailable" if host else "cannot read runs"))
        return
    machine = label.split("@")[-1].split(".")[0]
    agents = live.setdefault(machine, set())
    for row in output.split("\n"):
        if row.startswith("@event\t"):
            events[row.split("\t")[1]] += 1
            continue
        if row.startswith("@suite\t"):
            parts = row.split("\t")
            if len(parts) == 8 and all(x.isdecimal() for x in parts[3:]):
                suites.append((parts[2], *map(int, parts[3:])))
            continue
        fields = row.split("\t", 4)
        if len(fields) == 5 and fields[2].lstrip("-").isdigit():
            agent, item, elapsed, tab, last = fields
            kind, sep, number = agent.partition("-")
            title = {"codex": "Codex", "grok": "Grok Build"}.get(kind, kind)
            agents.add((f"{title}@{machine}{sep}{number}", item))
            where = f"  tab {tab}" if tab else ""
            lines.append(f"  {agent}@{label}  {item}  {duration(elapsed)}{where}")
            lines.append("    " + last)
    if not agents:
        lines.append(f"  {label}  no live watcher runs")


def clip(line, width):
    # A log may contain color codes or terminal controls. Only emit plain text.
    line = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", line)
    out = []
    for ch in line:
        if not ch.isprintable():
            ch = " "
        width -= 2 if unicodedata.east_asian_width(ch) in "WF" else 1
        if width < 0:
            break
        out.append(ch)
    return "".join(out)


if args.check_claims:
    try:
        _, warnings = snapshot("")
    except (OSError, subprocess.SubprocessError, IndexError, ValueError) as error:
        print(f"Invalid staged assignments: {error}", file=sys.stderr)
        sys.exit(1)
    for warning in warnings:
        print(clip(warning, len(warning) * 2))
    if not warnings:
        print("Staged assignment records and claims are consistent.")
    sys.exit(int(bool(warnings)))


def display():
    lines = []
    failed = False
    run_lines = []
    live = {}
    events, suites = Counter(), []
    for host in [None, *args.host]:
        runs(run_lines, host, live, events, suites)
    if args.metrics:
        installed = Path.home() / ".local/share/dinopark-agents"
        source = Path(args.repo) / "tools/agents"
        if (installed / "watch.sh").is_file() and (source / "watch.sh").is_file():
            files = ("watch.sh", "dispatch.py", "records.py", "work.py", "status.sh", "agents.sh")
            stale = [f for f in files if not (installed / f).is_file()
                     or (installed / f).read_bytes() != (source / f).read_bytes()]
            if stale:
                run_lines.append("  WARNING  installed agent tools differ from checkout: " + ", ".join(stale))
        run_lines.append("LAST 7 DAYS   reporting hosts only")
        run_lines.append("  " + "  ".join(f"{k} {events[k]}" for k in
                          ("reserved", "launched", "race", "released", "recovery", "error")))
        keys = Counter(row[0] for row in suites if row[-1])
        repeats = sum(keys.values()) - len(keys)
        run_lines.append(f"  {len(suites)} runs, {repeats} repeated inputs, "
                         f"{sum(s[2] for s in suites)} failed tests, "
                         f"{duration(sum(s[4] for s in suites))} waiting for suite.lock")
    try:
        shared(lines, live)
    except (OSError, subprocess.SubprocessError, IndexError, ValueError) as error:
        lines.append(f"Cannot read origin/dev. {error}")
        failed = True
    lines.append("RUNS     " + time.strftime("%H:%M:%S"))
    lines.extend(run_lines)
    width = shutil.get_terminal_size((100, 24)).columns
    if tty and not args.once:
        print("\033[H\033[2J", end="")
    for line in lines:
        text = clip(line, width)
        if tty and "NO_COLOR" not in os.environ and line.startswith(("CLAIMS ", "AGENTS ", "BACKLOG ", "RUNS ")):
            text = "\033[1;36m" + text + "\033[0m"
        print(text)
    sys.stdout.flush()
    return failed


try:
    while True:
        failed = display()
        if args.once:
            sys.exit(int(failed))
        time.sleep(args.every)
except KeyboardInterrupt:
    pass
PY
