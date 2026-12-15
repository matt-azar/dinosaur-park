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
    return 0
}

here=$(cd -- "$(dirname -- "$0")/../.." && pwd)
exec python3 - "$here" "$(declare -f read_runs)" "$@" <<'PY'
import argparse
from collections import Counter
import os
import re
import shutil
import subprocess
import sys
import time
import unicodedata

repo, reader = sys.argv[1:3]
parser = argparse.ArgumentParser(prog="status.sh", description="Dinosaur Park agent status")
parser.add_argument("--repo", default=repo, metavar="PATH")
parser.add_argument("--host", action="append", default=[], metavar="NAME", help="also read runs over SSH (repeatable)")
parser.add_argument("--once", action="store_true", help="print one snapshot and exit")
parser.add_argument("--every", type=int, default=5, metavar="N", help="refresh interval in seconds (default 5)")
args = parser.parse_args(sys.argv[3:])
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


def shared(lines):
    # Explicit destination also works in a single-branch clone of master.
    try:
        git("fetch", "-q", "--no-tags", "--no-recurse-submodules", "--no-write-fetch-head", "--no-auto-maintenance",
            "origin", "refs/heads/dev:refs/remotes/origin/dev")
    except (OSError, subprocess.SubprocessError):
        lines.append("Fetch failed. Using cached origin/dev if available.")
    rev = git("rev-parse", "--verify", "origin/dev").strip()
    now = int(time.time())
    active = "docs/handoffs/ACTIVE.md"
    # Blame the same snapshot as the log and backlog, even if the watcher fetches.
    claims = git("show", f"{rev}:{active}").splitlines()
    times = re.findall(r"^committer-time (\d+)$", git("blame", "--line-porcelain", rev, "--", active), re.M)
    lines.append("CLAIMS   origin/dev " + rev[:8])
    for i, line in enumerate(claims):
        if not re.match(r"^- \d{4}-\d\d-\d\d · ", line):
            continue
        _, name, area, *_ = line.split(" · ")
        age = duration(now - int(times[i]))
        lines.append(f"  {age:>6}  {name}  {area}")

    lines.append("AGENTS   latest commit in 24h")
    seen = set()
    log = git("log", "--since=24 hours ago", "--format=%ct%x00%h%x00%s%x00%B%x00", rev)
    fields = log.split("\0")
    for i in range(0, len(fields) - 1, 4):
        stamp, sha, subject, body = fields[i:i+4]
        for name in re.findall(r"^Agent:[ \t]*(.+)$", body, re.M):
            name = name.strip()
            if name and name not in seen:
                lines.append(f"  {duration(now - int(stamp)):>6}  {name}  {sha}  {subject}")
                seen.add(name)

    doc = git("show", f"{rev}:docs/handoffs/assignments.md")
    backlog = doc.split("## Backlog\n", 1)[1].split("\n## ", 1)[0]
    counts = Counter()
    upcoming = []
    for section in re.split(r"^### ", backlog, flags=re.M)[1:]:
        title = section.splitlines()[0]
        state = re.search(r"^State: (\w+)", section, re.M)
        if not state:
            continue
        counts[state[1]] += 1
        if state[1] == "open" and len(upcoming) < 4:
            needs = re.search(r"^Needs: (.+)", section, re.M)
            item, _, area = title.partition(" · ")
            upcoming.append(f"  {item}  [{needs[1] if needs else 'anywhere'}]  {area}")
    lines.append("BACKLOG  " + "  ".join(f"{n} {s}" for s, n in sorted(counts.items())))
    lines.extend(upcoming)


def runs(lines, host):
    cmd = ["bash", "-s"]
    if host:
        cmd = ["ssh", "-T", "-oBatchMode=yes", "-oConnectTimeout=4", "-oStrictHostKeyChecking=yes",
               "-oUpdateHostKeys=no", "-oClearAllForwardings=yes", "--", host, *cmd]
    label = host or os.getenv("DINOPARK_AGENTS_HOST") or os.uname().nodename
    try:
        output = subprocess.check_output(cmd, input=reader + "\nread_runs\n", timeout=6,
                                         stderr=subprocess.PIPE, encoding="utf-8", errors="replace")
    except (OSError, subprocess.SubprocessError):
        lines.append(f"  {label}  " + ("SSH unavailable" if host else "cannot read runs"))
        return
    if not output:
        lines.append(f"  {label}  no live runs")
    for row in output.split("\n"):
        fields = row.split("\t", 4)
        if len(fields) == 5 and fields[2].lstrip("-").isdigit():
            agent, item, elapsed, tab, last = fields
            where = f"  tab {tab}" if tab else ""
            lines.append(f"  {agent}@{label}  {item}  {duration(elapsed)}{where}")
            lines.append("    " + last)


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


def display():
    lines = []
    failed = False
    try:
        shared(lines)
    except (OSError, subprocess.SubprocessError, IndexError, ValueError):
        lines.append("Cannot read origin/dev. Check --repo and the handoff files.")
        failed = True
    lines.append("RUNS     " + time.strftime("%H:%M:%S"))
    for host in [None, *args.host]:
        runs(lines, host)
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
