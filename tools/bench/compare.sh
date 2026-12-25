#!/usr/bin/env bash
# The fixed performance benchmark: build two commits and run both, back to
# back on this machine, on the frozen parks in tests/bench/parks/ with the
# same camera route and a fixed 1/60 s step, then print a side-by-side table.
# Every frame of both builds shows the same scene, so only the code differs.
# See docs/profiling.md ("Fixed benchmark").
#
#   tools/bench/compare.sh [OPTIONS] BASE [NEW]
#
# BASE and NEW are git revisions (NEW defaults to HEAD). "." means this
# checkout as it is, uncommitted edits included. Both must have the fixed
# benchmark (item-213, December 21, 2026, or later).
#
# Options:
#   --parks LIST     small,medium,huge or any of them (default: all three)
#   --quality Q      low, medium, high, ultra or all (default: high)
#   --size WxH       window size (default: 1280x720)
#   --repeat N       runs of each build per park, alternating A B, B A ... (default: 2)
#   --shot S         seconds of route per shot, at 60 frames a second (default: 12)
#   --warm S         seconds of warm-up before the shots (default: 4)
#   --xvfb           software rendering under Xvfb (cloud checks only: no GPU figures)
#   --out DIR        where runs and summary.txt go (default: under the state dir)
#   --no-build       reuse each worktree's last build
#
# Environment:
#   BENCH_STATE_DIR  results and per-build Godot data
#                    (default: ~/.cache/dinopark-bench)
#   BENCH_GPU_LOCK   lock file each windowed run waits for
#                    (default: ~/.cache/dinopark-agents/gpu.lock)
#
# Each build gets its own git worktree (from tools/agents/copies.py, which limits
# them and removes one untouched for 3 days), build cache, model pack and Godot user
# folder (so its own shader cache), never the player's profile or this
# checkout's build. The first run of each build on each park is an untimed
# priming run: it builds and compiles shaders. Results: OUT/summary.txt and
# OUT/<park>/<A|B>-<n>/report.{txt,csv} with every frame.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"

usage() { sed -n '2,34p' "$0" | sed 's/^# \{0,1\}//'; }

parks="small,medium,huge"
quality=high
size=1280x720
repeat=2
shot=12
warm=4
xvfb=0
out=""
build=1
revs=()
while [ $# -gt 0 ]; do
	case "$1" in
		-h|--help) usage; exit 0 ;;
		--parks) parks="$2"; shift 2 ;;
		--quality) quality="$2"; shift 2 ;;
		--size) size="$2"; shift 2 ;;
		--repeat) repeat="$2"; shift 2 ;;
		--shot) shot="$2"; shift 2 ;;
		--warm) warm="$2"; shift 2 ;;
		--xvfb) xvfb=1; shift ;;
		--out) out="$2"; shift 2 ;;
		--no-build) build=0; shift ;;
		-*) echo "compare.sh: unknown option $1" >&2; exit 2 ;;
		*) revs+=("$1"); shift ;;
	esac
done
[ ${#revs[@]} -ge 1 ] && [ ${#revs[@]} -le 2 ] || { usage >&2; exit 2; }
[ ${#revs[@]} -eq 2 ] || revs+=(HEAD)
case "${quality,,}" in
	low|0) q=0 ;; medium|1) q=1 ;; high|2) q=2 ;; ultra|3) q=3 ;; all) q=all ;;
	*) echo "compare.sh: unknown quality $quality" >&2; exit 2 ;;
esac

state="${BENCH_STATE_DIR:-$HOME/.cache/dinopark-bench}"
lock="${BENCH_GPU_LOCK:-$HOME/.cache/dinopark-agents/gpu.lock}"
mkdir -p "$state" "$(dirname "$lock")"
[ -n "$out" ] || out="$state/results/$(date +%Y-%m-%d_%H-%M-%S)"
mkdir -p "$out"
out="$(cd "$out" && pwd)"

# A revision's tree: "." is this checkout, anything else a detached worktree.
trees=()
labels=()
for rev in "${revs[@]}"; do
	if [ "$rev" = "." ]; then
		trees+=("$repo")
		labels+=("working tree ($(git -C "$repo" rev-parse --short=10 HEAD) + edits)")
		continue
	fi
	sha="$(git -C "$repo" rev-parse --verify "$rev^{commit}")"
	tree="$state/worktrees/${sha:0:12}"
	# A tree from before copies.py is used where it is. A new one counts toward its limit.
	[ -d "$tree" ] || tree="$("$repo/tools/agents/copies.py" get "bench-${sha:0:12}" --from "$sha")"
	trees+=("$tree")
	labels+=("$rev ($(git -C "$repo" log -1 --format='%h %s' "$sha" | cut -c1-70))")
done
for i in 0 1; do
	if ! grep -q bench_fixed "${trees[$i]}/godot/scripts/benchmark.gd" 2>/dev/null; then
		echo "compare.sh: ${revs[$i]} predates the fixed benchmark (item-213). Pick a newer revision." >&2
		exit 1
	fi
done
if [ "${trees[0]}" = "${trees[1]}" ] && [ "${revs[0]}" != "${revs[1]}" ]; then
	echo "compare.sh: both revisions are the same commit; running it twice (an A/A check)" >&2
fi

# Each build keeps its own data folder (Godot's shader cache) and trial
# folder (park CLI and model pack), named by its tree.
slot() { echo "$state/user/$(basename "$1")$( [ "$1" = "$repo" ] && echo "-checkout" )"; }

# The frozen parks: each build reads its own tree's copy (converted with the
# save format, the same park), or this checkout's if it has none. The camera
# route always comes from this checkout.
park_file() { # tree name
	local src="$1/tests/bench/parks/$2.save.gz"
	[ -f "$src" ] || src="$repo/tests/bench/parks/$2.save.gz"
	local dst
	dst="$(slot "$1")/parks/$2.save"
	mkdir -p "$(dirname "$dst")"
	if [ ! -s "$dst" ] || [ "$src" -nt "$dst" ]; then
		gzip -dc "$src" > "$dst.new" && mv -f "$dst.new" "$dst"
	fi
	echo "$dst"
}

run() { # index park out_dir shot warm build?
	local tree="${trees[$1]}" u
	u="$(slot "$tree")"
	mkdir -p "$u"/{data,config,profile,tmp} "$3"
	local save route
	save="$(park_file "$tree" "$2")"
	route="$repo/tests/bench/parks/$2.route.json"
	local args=(--mute --size "$size" --fixed-fps 60 --save "$save" --profile "$u/profile" --benchmark "$q")
	[ "$6" = 1 ] || args+=(--no-build)
	[ $xvfb -eq 0 ] || args+=(--xvfb)
	args+=(-- --nohud --bench_fixed --bench_route "$route" --bench_shot "$4" --bench_warm "$5" --bench_out "$3")
	local cmd=(env XDG_DATA_HOME="$u/data" XDG_CONFIG_HOME="$u/config" TMPDIR="$u/tmp"
		DINOPARK_TRIAL_DIR="$u/trial" "$tree/tools/godot.sh" "${args[@]}")
	if [ $xvfb -eq 0 ] && [ "$6" = 0 ]; then
		# A turn (tools/turn.sh) holds the lock already.
		[ "${DINOPARK_HAS_TURN:-}" = 1 ] || cmd=(flock "$lock" "${cmd[@]}")
		cmd=(timeout 30m "${cmd[@]}")
	fi
	if ! "${cmd[@]}" > "$3/game.log" 2>&1; then
		echo "compare.sh: run failed, see $3/game.log" >&2
		return 1
	fi
	grep -q M4_BENCH_PASS "$3/game.log" || { echo "compare.sh: no result, see $3/game.log" >&2; return 1; }
}

IFS=, read -r -a park_list <<< "$parks"
for p in "${park_list[@]}"; do
	[ -f "$repo/tests/bench/parks/$p.save.gz" ] || { echo "compare.sh: no frozen park '$p'" >&2; exit 2; }
done

{
	echo "Fixed benchmark, $(date '+%Y-%m-%d %H:%M %Z') on $(hostname)"
	echo "Quality $quality, window $size, ${shot} s a shot, ${warm} s warm-up, $repeat runs each, $( [ $xvfb -eq 1 ] && echo 'Xvfb software GL' || echo 'GPU' )"
} > "$out/meta.txt"
: > "$out/runs.tsv"

# Priming: builds each tree once and compiles each park's shaders, untimed.
first=1
for p in "${park_list[@]}"; do
	for i in 0 1; do
		[ $i -eq 1 ] && [ "${trees[0]}" = "${trees[1]}" ] && continue
		echo "compare.sh: priming ${revs[$i]} on $p$( [ $first -eq 1 ] && [ $build -eq 1 ] && echo ' (building)')" >&2
		b=0
		[ $first -eq 1 ] && [ $build -eq 1 ] && b=1
		run $i "$p" "$out/prime/$p-$i" 0.2 0.2 $b
	done
	first=0
done
rm -rf "$out/prime"

name=(A B)
for r in $(seq 1 "$repeat"); do
	order=(0 1)
	[ $((r % 2)) -eq 1 ] || order=(1 0)
	for p in "${park_list[@]}"; do
		for i in "${order[@]}"; do
			d="$out/$p/${name[$i]}-$r"
			echo "compare.sh: run $r of $repeat, $p, ${name[$i]} = ${revs[$i]}" >&2
			run $i "$p" "$d" "$shot" "$warm" 0
			printf '%s\t%s\t%s\t%s\n' "$p" "${name[$i]}: ${labels[$i]}" "$r" "$d" >> "$out/runs.tsv"
		done
	done
done

python3 -I "$here/compare.py" "$out" | tee "$out/summary.txt"
echo "compare.sh: results in $out" >&2
