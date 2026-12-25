#!/usr/bin/env bash
# Run the Dinosaur Park Godot frontend from a checkout with Tracy zones under
# Xvfb (software GL), record a trace and export per-zone timing statistics.
#
#   capture.sh REPO_DIR OUT_DIR SECONDS [extra tools/godot.sh args...]
#   capture.sh --compare OUT_A OUT_B        # side-by-side of two summary.csv
#   capture.sh --export OUT_DIR             # redo the CSVs from OUT_DIR/run.tracy
#
# Writes into OUT_DIR:
#   run.tracy      the trace (tracy-capture, Tracy 0.14.1)
#   zones.csv      tracy-csvexport aggregate per zone (inclusive time), quoted CSV
#   zones_self.csv the same with self time (children subtracted)
#   events.csv     every zone event and plot sample (tracy-csvexport -u -p)
#   summary.csv    per zone: count, total, mean, median, p95, p99, max (ms), plus
#                  "[frame interval]" (time between Zig frame starts) and plots
#   game.log       stdout and stderr of tools/godot.sh (build and game)
#   capture.log    tracy-capture output
#   meta.txt       revision, arguments, timings
#
# Environment:
#   TRACY_PORT            port the game listens on (default 8086)
#   CAPTURE_SKIP_S        leave events that start in the first N seconds of the
#                         trace out of summary.csv (default 0: everything)
#   CAPTURE_HOST_ONLY=1   rebuild only the traced host library, then launch with
#                         --no-build: skips the ReleaseSafe CLI rebuild and the
#                         Showcase regeneration that tools/godot.sh does after
#                         any source edit (about 4 instead of 6 minutes here). Needs
#                         one earlier full run of the same REPO_DIR. The cached
#                         saves and model pack are then from the older sources.
#   CAPTURE_START_TIMEOUT seconds to wait for the build and the Tracy port
#                         (default 3600)
#   CAPTURE_STATE_DIR     where caches live (default: $TMPDIR/dinopark-tracy, or /tmp)
#
# Caches (trial dir with the CLI, saves, model pack and profile, XDG dirs,
# TMPDIR) are kept per REPO_DIR under that directory, so a second run of the same
# checkout only rebuilds what changed. tools/godot.sh still runs `zig build
# godot -Dtracy=true` every time, so edited sources are always rebuilt.
# NOTE: tools/godot.sh writes into REPO_DIR itself: godot/bin (the traced host
# library), godot/.godot (import cache) and .zig-cache.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# tracy-capture, tracy-csvexport and godot may also sit in bin/ beside this script.
export PATH="$HOME/.local/bin:$HERE/bin:$PATH"

usage() { sed -n '2,39p' "$0" | sed 's/^# \{0,1\}//'; }

summarize() { # events.tsv summary.csv skip_seconds
	python3 -I - "$1" "$2" "$3" <<'PY'
import csv, sys
src, dst, skip = sys.argv[1], sys.argv[2], float(sys.argv[3]) * 1e9
zones, plots, order, starts = {}, {}, [], []
with open(src, newline="") as f:
    r = csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE)
    next(r)
    for row in r:
        name, t, dur, val = row[0], int(row[3]), row[4], row[6] if len(row) > 6 else ""
        if dur == "" and name == "Frame":
            name = "CPU usage % (Tracy's own plot, exported as Frame)"
        if t < skip:
            continue
        if dur == "":
            try:
                plots.setdefault(name, []).append(float(val))
            except ValueError:
                pass
            continue
        key = (name, row[1], row[2])
        if key not in zones:
            zones[key] = []
            order.append(key)
        zones[key].append(int(dur))
        if name == "Zig frame":
            starts.append(t)

def q(s, p):
    if not s:
        return 0.0
    i = p * (len(s) - 1)
    lo = int(i)
    hi = min(lo + 1, len(s) - 1)
    return s[lo] + (s[hi] - s[lo]) * (i - lo)

rows = []
def add(kind, name, file, line, vals, scale):
    s = sorted(vals)
    n = len(s)
    rows.append([kind, name, file, line, n] + ["%.4f" % (x * scale) for x in
                (sum(s), sum(s) / n, q(s, 0.5), q(s, 0.95), q(s, 0.99), s[0], s[-1])])

starts.sort()
gaps = [b - a for a, b in zip(starts, starts[1:])]
if gaps:
    add("frame", "[frame interval]", "", "", gaps, 1e-6)
for key in sorted(order, key=lambda k: -sum(zones[k])):
    add("zone", key[0], key[1], key[2], zones[key], 1e-6)
for name in sorted(plots):
    add("plot", name, "", "", plots[name], 1.0)
with open(dst, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["kind", "name", "src_file", "src_line", "count", "total_ms", "mean_ms",
                "median_ms", "p95_ms", "p99_ms", "min_ms", "max_ms"])
    w.writerows(rows)
PY
}

tsv_to_csv() { # in.tsv out.csv
	python3 -I -c '
import csv, sys
with open(sys.argv[1], newline="") as i, open(sys.argv[2], "w", newline="") as o:
    csv.writer(o).writerows(csv.reader(i, delimiter="\t", quoting=csv.QUOTE_NONE))
' "$1" "$2"
}

compare() { # OUT_A OUT_B
	python3 -I - "$1/summary.csv" "$2/summary.csv" <<'PY'
import csv, sys
def load(p):
    with open(p, newline="") as f:
        return {(r["kind"], r["name"]): r for r in csv.DictReader(f)}
a, b = load(sys.argv[1]), load(sys.argv[2])
keys = [k for k in a if k in b] + [k for k in a if k not in b] + [k for k in b if k not in a]
print("%-38s %7s %7s | %9s %9s %7s | %9s %9s %7s | %9s %9s" % (
    "zone (ms; plots in own units)", "nA", "nB", "meanA", "meanB", "d%", "medA", "medB", "d%", "p99A", "p99B"))
def f(r, c):
    return float(r[c]) if r else float("nan")
def pct(x, y):
    return "%+6.1f%%" % (100 * (y - x) / x) if x and x == x and y == y else "      -"
for k in keys:
    ra, rb = a.get(k), b.get(k)
    print("%-38s %7s %7s | %9.3f %9.3f %7s | %9.3f %9.3f %7s | %9.3f %9.3f" % (
        k[1][:38], ra["count"] if ra else "-", rb["count"] if rb else "-",
        f(ra, "mean_ms"), f(rb, "mean_ms"), pct(f(ra, "mean_ms"), f(rb, "mean_ms")),
        f(ra, "median_ms"), f(rb, "median_ms"), pct(f(ra, "median_ms"), f(rb, "median_ms")),
        f(ra, "p99_ms"), f(rb, "p99_ms")))
PY
}

case "${1:-}" in
	-h|--help|"") usage; exit 0 ;;
	--compare)
		[ $# -eq 3 ] || { usage >&2; exit 2; }
		compare "$2" "$3"; exit 0 ;;
	--export) # re-export an existing OUT_DIR/run.tracy
		[ $# -eq 2 ] || { usage >&2; exit 2; }
		export_only=1; OUT="$(readlink -f "$2")" ;;
	*) export_only=0 ;;
esac

export_all() {
	local sep=$'\t'
	tracy-csvexport -s "$sep" "$OUT/run.tracy" > "$OUT/.zones.tsv" 2>> "$OUT/capture.log"
	tracy-csvexport -s "$sep" -e "$OUT/run.tracy" > "$OUT/.zones_self.tsv" 2>> "$OUT/capture.log"
	tracy-csvexport -s "$sep" -u -p "$OUT/run.tracy" > "$OUT/.events.tsv" 2>> "$OUT/capture.log"
	tsv_to_csv "$OUT/.zones.tsv" "$OUT/zones.csv"
	tsv_to_csv "$OUT/.zones_self.tsv" "$OUT/zones_self.csv"
	tsv_to_csv "$OUT/.events.tsv" "$OUT/events.csv"
	summarize "$OUT/.events.tsv" "$OUT/summary.csv" "${CAPTURE_SKIP_S:-0}"
	rm -f "$OUT/.zones.tsv" "$OUT/.zones_self.tsv" "$OUT/.events.tsv"
}

for tool in tracy-capture tracy-csvexport python3; do
	command -v "$tool" >/dev/null 2>&1 || { echo "capture.sh: $tool not found on PATH" >&2; exit 1; }
done

if [ $export_only -eq 1 ]; then
	[ -s "$OUT/run.tracy" ] || { echo "capture.sh: no $OUT/run.tracy" >&2; exit 1; }
	export_all
	echo "capture.sh: wrote $OUT/zones.csv and $OUT/summary.csv"
	exit 0
fi

[ $# -ge 3 ] || { usage >&2; exit 2; }
REPO="$(readlink -f "$1")"
mkdir -p "$2"
OUT="$(readlink -f "$2")"
SECS="$3"
shift 3
[[ "$SECS" =~ ^[0-9]+$ ]] && [ "$SECS" -gt 0 ] || { echo "capture.sh: SECONDS must be a positive whole number, got: $SECS" >&2; exit 2; }
[ -x "$REPO/tools/godot.sh" ] || { echo "capture.sh: $REPO/tools/godot.sh not found" >&2; exit 1; }
for tool in godot zig xvfb-run; do
	command -v "$tool" >/dev/null 2>&1 || { echo "capture.sh: $tool not found on PATH" >&2; exit 1; }
done

STATE_ROOT="${CAPTURE_STATE_DIR:-${TMPDIR:-/tmp}/dinopark-tracy}"
key="$(printf '%s' "$REPO" | sha1sum | cut -c1-10)"
STATE="$STATE_ROOT/$(basename "$REPO")-$key"
mkdir -p "$STATE"/{trial,xdg/data,xdg/config,xdg/cache,tmp} "$STATE_ROOT/zig-global"
export DINOPARK_TRIAL_DIR="$STATE/trial"
export XDG_DATA_HOME="$STATE/xdg/data" XDG_CONFIG_HOME="$STATE/xdg/config" XDG_CACHE_HOME="$STATE/xdg/cache"
export TMPDIR="$STATE/tmp"
export ZIG_GLOBAL_CACHE_DIR="$STATE_ROOT/zig-global"
export TRACY_PORT="${TRACY_PORT:-8086}"
unset DINOPARK_TRACY PARK_PROFILE

port_listening() {
	local hex
	hex="$(printf '%04X' "$TRACY_PORT")"
	local f
	for f in /proc/net/tcp /proc/net/tcp6; do
		[ -r "$f" ] || continue
		if awk -v p=":$hex" '$2 ~ (p "$") && $4 == "0A" { f = 1 } END { exit !f }' "$f"; then return 0; fi
	done
	return 1
}

if port_listening; then
	echo "capture.sh: something already listens on port $TRACY_PORT (another traced game?). Set TRACY_PORT to another port." >&2
	exit 1
fi

GAME=""
CAP=""
group_alive() { [ -n "$GAME" ] && kill -0 -- "-$GAME" 2>/dev/null; }
stop_game() {
	if [ -n "$CAP" ] && kill -0 "$CAP" 2>/dev/null; then kill -TERM "$CAP" 2>/dev/null || true; fi
	if group_alive; then
		kill -TERM -- "-$GAME" 2>/dev/null || true
		for _ in $(seq 1 50); do group_alive || break; sleep 0.2; done
		if group_alive; then kill -KILL -- "-$GAME" 2>/dev/null || true; fi
	fi
	[ -n "$GAME" ] && wait "$GAME" 2>/dev/null || true
}
trap stop_game EXIT
trap 'exit 130' INT TERM

rm -f "$OUT/run.tracy" "$OUT/zones.csv" "$OUT/zones_self.csv" "$OUT/events.csv" "$OUT/summary.csv" "$OUT/capture.log"
t0=$(date +%s)
{
	echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
	echo "repo: $REPO"
	echo "head: $(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo unknown)"
	echo "dirty_files: $(git -C "$REPO" status --porcelain 2>/dev/null | wc -l)"
	echo "command: tools/godot.sh --tracy --xvfb --mute $*"
	echo "seconds: $SECS"
	echo "tracy_port: $TRACY_PORT"
	echo "state: $STATE"
} > "$OUT/meta.txt"

if [ "${CAPTURE_HOST_ONLY:-0}" = 1 ]; then
	if [ ! -x "$DINOPARK_TRIAL_DIR/bin/park" ] || [ ! -s "$DINOPARK_TRIAL_DIR/models.dp" ]; then
		echo "capture.sh: CAPTURE_HOST_ONLY needs one earlier full run of $REPO (no CLI or model pack in $DINOPARK_TRIAL_DIR)" >&2
		exit 1
	fi
	echo "capture.sh: building the traced host library only..." >&2
	if ! (cd "$REPO" && zig build godot -Doptimize="${DINOPARK_OPTIMIZE:-ReleaseFast}" -Dtracy=true) > "$OUT/build.log" 2>&1; then
		echo "capture.sh: zig build godot failed. Last lines of $OUT/build.log:" >&2
		tail -n 25 "$OUT/build.log" >&2
		exit 1
	fi
	echo "host_build_s: $(( $(date +%s) - t0 ))" >> "$OUT/meta.txt"
	set -- --no-build "$@"
fi

# Its own session and process group, so that exactly what it starts (godot.sh,
# xvfb-run, Xvfb, godot) can be stopped afterwards.
setsid "$REPO/tools/godot.sh" --tracy --xvfb --mute "$@" > "$OUT/game.log" 2>&1 &
GAME=$!

echo "capture.sh: game starting (pid $GAME), building and waiting for port $TRACY_PORT... (log: $OUT/game.log)" >&2
deadline=$(( t0 + ${CAPTURE_START_TIMEOUT:-3600} ))
until port_listening; do
	if ! kill -0 "$GAME" 2>/dev/null; then
		echo "capture.sh: the game ended before opening the Tracy port. Last lines of $OUT/game.log:" >&2
		tail -n 25 "$OUT/game.log" >&2
		exit 1
	fi
	if [ "$(date +%s)" -ge "$deadline" ]; then
		echo "capture.sh: timed out waiting for the Tracy port" >&2
		exit 1
	fi
	sleep 0.2
done
t1=$(date +%s)
echo "capture.sh: port open after $(( t1 - t0 )) s, capturing $SECS s..." >&2

tracy-capture -a 127.0.0.1 -p "$TRACY_PORT" -o "$OUT/run.tracy" -f -s "$SECS" > "$OUT/capture.log" 2>&1 &
CAP=$!
cap_rc=0
wait "$CAP" || cap_rc=$?
CAP=""
t2=$(date +%s)

# A game that quits by itself (--benchmark) closes the connection first: give it a moment to finish.
if [ $(( t2 - t1 )) -lt "$SECS" ]; then
	for _ in $(seq 1 50); do kill -0 "$GAME" 2>/dev/null || break; sleep 0.2; done
fi
game_state="still running when the capture ended (stopped by capture.sh)"
if ! kill -0 "$GAME" 2>/dev/null; then
	game_rc=0
	wait "$GAME" || game_rc=$?
	game_state="exited by itself with status $game_rc"
fi
stop_game
GAME=""

{
	echo "startup_s: $(( t1 - t0 ))"
	echo "capture_s: $(( t2 - t1 ))"
	echo "tracy_capture_status: $cap_rc"
	echo "game: $game_state"
} >> "$OUT/meta.txt"

if [ ! -s "$OUT/run.tracy" ]; then
	echo "capture.sh: tracy-capture wrote no trace (status $cap_rc). See $OUT/capture.log and $OUT/game.log" >&2
	exit 1
fi
export_all
t3=$(date +%s)
echo "export_s: $(( t3 - t2 ))" >> "$OUT/meta.txt"
echo "total_s: $(( t3 - t0 ))" >> "$OUT/meta.txt"
frames="$(awk -F, '$1 == "frame" { print $5 + 1 }' "$OUT/summary.csv")"
echo "frames: ${frames:-0}" >> "$OUT/meta.txt"
echo "capture.sh: done in $(( t3 - t0 )) s (${frames:-0} frames, game $game_state). $OUT/zones.csv $OUT/summary.csv" >&2
if [ "${frames:-0}" -lt 2 ]; then
	echo "capture.sh: no frames were recorded. Last lines of $OUT/game.log:" >&2
	tail -n 15 "$OUT/game.log" >&2
	exit 3
fi
