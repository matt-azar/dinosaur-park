#!/usr/bin/env bash
# Runs the headless tests of the game and prints one line each, then a total.
#
#   tools/test/run_all.sh [-q] [-j N] [-k PATTERN] [-u] [godot]
#
#   -q          the quick tier (QUICK below, about a minute on 4 cores): saves,
#               the tick checksums, the native library and one short run of
#               each mode. Run it after each change; the whole suite before the
#               push that finishes a piece of work (and CI runs it every night)
#   -j N        tests at a time (default: the machine's cores, at most 8; a
#               test takes up to about 0.9 GB of memory)
#   -k PATTERN  only tests whose line matches the grep pattern (with -q: of the
#               quick tier)
#   -u          write the times of this run into tools/test/durations.txt
#   godot       the Godot 4.7 binary (default: godot)
#   FAST=1      use the ReleaseFast library in bin/ for every test (what
#               ./play loads). The default is ReleaseSafe in this run's
#               directory, except dinotest, which times the release library.
#
# A test passes when its output has a line matching its PASS pattern and none
# with FAIL, script errors or exit leaks, and it ends within the limit. Logs are kept in
# $TMPDIR/dinopark-tests/run.XXXXXX/<name>.log. Exit status: the number of failures.
#
# Run the livestock timing test first on its own, then start the rest longest
# first, by tools/test/durations.txt (a test it does not
# list starts first of all), so the run does not end waiting on one long test.
# Most of a short test is Godot compiling the game's scripts (about 4.5 s) and
# building the park (about 3 s): a new check that needs the same park is
# cheaper as a part of an existing test than as a test of its own.
#
# A new test: one line in TESTS below, "name | game flags | PASS pattern",
# added by its owner at the end of its group. The pattern defaults to the name
# in capitals followed by " PASS". Flags that begin with a word in capitals
# are another kind of test:
#   SCENE path          runs a scene by itself
#   SAME F1 F2 flags    runs the flags at --fixed-fps F1 and F2 (a --ticks
#                       run; F:--flag adds a flag to that run alone, as
#                       60:--threads=1 60:--threads=8 for one thread and many)
#                       run): passes when both print the same TICKS line
#   REFUSE flags        the game must stop at startup, saying NATIVE FATAL
#                       and native/build.sh, with a failing exit status
#   SHELL path          runs a script of the repository (no game is started)
#
# The native library is built first (native/build.sh, a few seconds): the game
# does not start without it, or with one built from other sources. By default
# the build is ReleaseSafe, written only into this run's own directory, and
# the tests load that copy. bin/ is refreshed as the ReleaseFast library that
# ./play, the exports and the desktop and web builds load (NO_BUILD=1 skips
# that refresh). FAST=1 runs the whole suite on that ReleaseFast library.
# dinotest measures livestock step costs against the budgets for the shipped build,
# so that one test always loads bin/.
# The class cache is then refreshed when it is missing or any .gd file is
# newer than it (godot --import). NO_BUILD does not skip that: a new
# class_name needs no new library, and a stale cache makes every test print a
# parse error every frame. A failed import stops the run before the tests.
set -u
cd "$(dirname "$0")/../.."

CORES=$(nproc 2>/dev/null || echo 4)
JOBS=$((CORES < 8 ? CORES : 8))
ONLY=.
QUICK_ONLY=0
UPDATE=0
while getopts "j:k:qu" opt; do
	case $opt in
		j) JOBS=$OPTARG ;;
		k) ONLY=$OPTARG ;;
		q) QUICK_ONLY=1 ;;
		u) UPDATE=1 ;;
		*) exit 64 ;;
	esac
done
shift $((OPTIND - 1))
GODOT=${1:-godot}
LIMIT=${LIMIT:-900}
# Preserve compiled Zig artifacts across disposable test profiles.
export PARK_BUILD_DIR="$(realpath -m -- "${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}")"
export ZIG_GLOBAL_CACHE_DIR="${ZIG_GLOBAL_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/zig}"
DURATIONS=tools/test/durations.txt
TMPDIR=$(realpath -m -- "${TMPDIR:-/tmp}") || exit 1
export TMPDIR
logs=$TMPDIR/dinopark-tests
mkdir -p "$logs" || exit 1
OUT=$(mktemp -d "$logs/run.XXXXXX") || exit 1

# A killed runner may have left a directory behind. Check old-style per-test
# homes too, including an open file below a home with no XDG variable left.
remove_stale() {
	python3 - <<'PYTHON'
import fcntl, os, shutil, stat
from contextlib import suppress
from pathlib import Path

proc = Path("/proc")
if not (proc / "self/environ").exists():
    raise SystemExit()
homes = set()
for path in Path(os.environ["TMPDIR"]).glob("dinopark-user.*"):
    try:
        info = path.lstat()
    except FileNotFoundError:
        continue
    if stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid():
        homes.add(os.fsencode(path))

def protect(data):
    if b"dinopark-user." in data:
        homes.difference_update([home for home in homes if home in data])

# A process or file can disappear between listing and reading it.
gone = (ProcessLookupError, FileNotFoundError, PermissionError)
for process in proc.glob("[0-9]*"):
    if not homes:
        break
    with suppress(*gone):
        protect((process / "environ").read_bytes())
    with suppress(*gone):
        for fd in (process / "fd").iterdir():
            with suppress(*gone):
                protect(os.readlink(os.fsencode(fd)))

# A shared lock also protects new runners when /proc access is restricted.
for home in homes:
    with suppress(FileNotFoundError, BlockingIOError):
        fd = os.open(home, os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            print("Removing stale test directory", os.fsdecode(home))
            shutil.rmtree(os.fsdecode(home))
        finally:
            os.close(fd)
PYTHON
}

# Bash defers traps during a foreground pipeline. Wait on a background job
# instead, with a private process group including xargs, timeout and Godot.
cleanup() {
	trap '' INT TERM HUP
	local group
	for group in $(jobs -p); do
		kill -TERM -- "-$group" 2>/dev/null || continue
		for i in {1..20}; do
			kill -0 -- "-$group" 2>/dev/null || break
			sleep 0.1
		done
		kill -KILL -- "-$group" 2>/dev/null || true
		wait "$group" 2>/dev/null || true
	done
	if [[ -n $RUN_HOME ]]; then rm -rf -- "$RUN_HOME"; fi
}
RUN_HOME=
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Serialize the scan and creation only. Keep the directory open in the
# runner and its children, even between tests and before the first exec.
exec 8<"$logs" || exit 1
flock 8 || exit 1
remove_stale || exit 1
RUN_HOME=$(mktemp -d "$TMPDIR/dinopark-user.XXXXXX") || exit 1
exec 9<"$RUN_HOME" || exit 1
flock -s 9 || exit 1
exec 8<&-

# Godot also writes user://logs/godot.log. Stop the producer on overflow
# so that copy cannot keep growing even if the writer ignores a broken pipe.
capture() {
	local file=$1 stream pid
	shift
	exec {stream}< <(exec "$@" 2>&1) || return 1
	pid=$!
	# Flush even short diagnostics before an interrupt kills the group.
	if ! stdbuf -o0 head -c 1048577 <&"$stream" >"$file" || [[ $(stat -c %s "$file") -gt 1048576 ]]; then
		kill -TERM "$pid" 2>/dev/null || true
		exec {stream}<&-
		wait "$pid" 2>/dev/null
		printf '\nFAIL: log truncated (1 MiB limit or write error)\n' >>"$file"
		return 1
	fi
	exec {stream}<&-
	wait "$pid"
}

# Godot rewrites .godot/global_script_class_cache.cfg on import, not when the
# game starts. A pull that adds a class_name leaves the cache stale until then.
CLASS_CACHE=.godot/global_script_class_cache.cfg

class_cache_stale() {
	[ -f "$CLASS_CACHE" ] || return 0
	local hit
	# A find failure counts as stale: import rather than test on a bad cache.
	hit=$(find . \( -path ./.git -o -path ./.godot \) -prune -o \
		-name '*.gd' -newer "$CLASS_CACHE" -print -quit) || return 0
	[ -n "$hit" ] && return 0
	# Restoring .godot alone can leave the class cache current but the
	# source files with no import metadata. Check in batches, not one
	# subprocess per asset. Godot may reuse an unchanged .import.
	if [ -d assets ]; then
		find assets -type f \( -iname '*.ttf' -o -iname '*.glb' -o -iname '*.ogg' -o \
			-iname '*.jpg' -o -iname '*.png' \) -exec bash -c '
			for file do [ -s "$file.import" ] && [ ! "$file" -nt "$0" ] || exit 1; done
			exit 0
		' "$CLASS_CACHE" {} + || return 0
	fi
	return 1
}

# Held only for the check and the import. Closed before the tests so a second
# suite in this clone is not blocked for the whole run. The check runs after
# the lock is held, so it sees an import the other suite just finished.
refresh_class_cache() {
	local start status=0
	mkdir -p .godot || return 1
	exec 7<>.godot/class-cache.lock || return 1
	if ! flock 7; then
		echo "Could not lock the class cache. Tests were not started."
		exec 7<&-
		return 1
	fi
	if class_cache_stale; then
		echo "Class cache or imported assets are stale. Importing before the tests."
		start=$SECONDS
		# Own process group, same as the native build, so the exit trap can
		# kill a stuck import. 180 s is well past a warm import (measured
		# under 15s when nothing changed).
		(set +m; capture "$OUT/import.log" timeout --foreground --kill-after=3 180 \
			"$GODOT" --headless --path "$PROJECT" --import) &
		# setup.sh rejects the same two strings. The failure this guards is a
		# parse error printed every frame once the tests start.
		if ! wait "$!" || grep -q "SCRIPT ERROR\|Parse Error" "$OUT/import.log"; then
			cat "$OUT/import.log"
			echo "The import failed. Tests were not started."
			status=1
		elif [ ! -s "$CLASS_CACHE" ]; then
			echo "The import left no class cache. Tests were not started."
			status=1
		else
			echo "Import finished in $((SECONDS - start))s."
		fi
	else
		echo "Class cache is current."
	fi
	exec 7<&-
	return "$status"
}

# Everything but bin/ is this tree, so Godot --path "$view" loads the checked
# library in the view's bin/ and no other run's library. project.godot is a
# real copy: the project root stays the view even if the engine resolves a
# symlink. .godot is the tree's own, shared the way a run on "." already shares it.
make_view() {
	local view=$1 entry base
	# Include the shared class cache even on the first run in a fresh clone.
	mkdir -p "$view/bin" .godot || return 1
	shopt -s nullglob
	for entry in "$PWD"/* "$PWD"/.[!.]* "$PWD"/..?*; do
		base=$(basename "$entry")
		case $base in
			bin|project.godot) continue ;;
		esac
		ln -s "$entry" "$view/$base"
	done
	shopt -u nullglob
	cp -a "$PWD/project.godot" "$view/project.godot"
}

PROJECT=.
set -m
# ReleaseFast into bin/ first, unless asked not to. A checked run still does
# this: dinotest loads it, and it must stay the shipped library, never ReleaseSafe.
if [ -z "${NO_BUILD:-}" ]; then
	(set +m; capture "$OUT/native-build.log" native/build.sh) &
	wait "$!" || { cat "$OUT/native-build.log"; echo "The native library did not build."; exit 1; }
fi
if [ -z "${FAST:-}" ]; then
	VIEW=$OUT/view
	make_view "$VIEW" || exit 1
	(set +m; capture "$OUT/native-safe.log" native/build.sh --safe "$VIEW/bin") &
	wait "$!" || { cat "$OUT/native-safe.log"; echo "The checked native library did not build."; exit 1; }
	PROJECT=$VIEW
fi

# The quick tier: a save and load (plain, staged, an old save), the tick's
# checksum at two frame rates, the native library against its references, a
# park's books over two days, and each mode starting and playing a little
# (demo, new park, reserve, mission, exercise, title, building interiors).
QUICK="articletest simtest tickrates nativetest savetest stagedsave migratetest ticktest refuse
	reservetest missiontest starttest titletest exercisetest interiortest
	guesttest movetest4 menutest"

TESTS='
engine       | SHELL bash tools/test/engine.sh
articletest  | --articletest                         | ARTICLETEST PASS
simtest      | --demo --speed=4 --simtest=15000        | LEDGER PASS
scratch      | --scratch --speed=4 --simtest=15000 --nodraw | LEDGER PASS
savetest     | --demo --savetest=3000
brushtest    | --demo --brushtest
measuretest  | --demo --measuretest
speechtest   | --demo --speechtest
fencetest    | --demo --speed=4 --fencetest
fenceinspect | --demo --fenceinspect
containtest  | --demo --containtest
fencestuck   | --demo --fencestucktest               | FENCESTUCKTEST PASS
dinostuck    | --showcase --speed=4 --nodraw --dinostucktest=7500 | DSTUCKTEST PASS
securitytest | --demo --securitytest
marketingtest | --demo --marketingtest
shoptest     | --demo --shoptest
tickettest   | --demo --tickettest
menutest     | --demo --menutest
icontest     | --demo --icontest
keytest      | --demo --keytest
lodgetest    | --demo --lodgetest
bollardtest  | --demo --speed=4 --bollardtest
shifttest    | --demo --speed=4 --shifttest
staffbustest | --demo --speed=4 --staffbustest
buslinetest  | --demo --speed=4 --buslinetest
audittest    | --demo --audittest
roadtest     | --demo --roadtest
bridgetest   | --demo --bridgetest
bustest      | --demo --bustest
stopgonetest | --demo --stopgonetest
busfencetest | --demo --speed=4 --busfencetest
garagetest   | --demo --speed=4 --garagetest
vehiclebody  | --showcase --speed=4 --vehiclebodytest=9000 | VBODYTEST PASS
viewtest     | --demo --viewtest
walktest     | --demo --walktest
slottest     | --demo --slottest
slotweb      | --demo --asweb --cells=128 --slottest | SLOTTEST PASS
stafftest    | --demo --stafftest
grasstest    | --demo --speed=4 --grasstest
cleantest    | --demo --speed=4 --cleantest
medtest      | --demo --medtest
flytest      | --demo --flytest
drivetest    | --demo --drivetest
playastest   | --playas=tyrannosaurus --deterministic --playastest
pigtest      | --playas=pig --deterministic --playastest | PLAYASTEST PASS
preytest     | --demo --preytest
swimpreytest | --demo --swimpreytest
jobtest      | --demo --jobtest
seattest     | --demo --seattest
hotkeytest   | --demo --hotkeytest
partytest    | --demo --partytest
storytest    | --demo --storytest
plottest     | --demo --plottest
venuetest    | --demo --venuetest
balloontest  | --demo --balloontest
scrolltest   | --demo --scrolltest --hovertest | HOVERTEST PASS
entrancetest | --demo --entrancetest
managertest  | --demo --managertest
asktest      | --demo --asktest
daytest      | --demo --daytest
dinotest     | --demo --dinotest
behaviortest | --demo --behaviortest
herdtest     | --demo --herdtest
breedtest    | --demo --speed=4 --breedtest
foraytest    | --demo --speed=4 --foraytest
titantest    | --demo --speed=4 --titantest
reservetest  | --reserve --speed=4 --reservetest
rifletest    | --reserve --speed=4 --rifletest
missiontest  | --mission=summit --speed=4 --missiontest
straytest    | --mission=stray --speed=4 --missiontest | MISSIONTEST PASS
cullmission  | --mission=cull --speed=4 --missiontest | MISSIONTEST PASS
rexmission   | --mission=rex --speed=4 --missiontest | MISSIONTEST PASS
pigmission   | --mission=pig --speed=4 --missiontest | MISSIONTEST PASS
devedittest  | --devedittest
hittest      | --demo --hittest
camptest     | --reserve --speed=4 --camptest
savedroptest | --cells=128 --savedroptest
swimpreyres  | --reserve --swimpreytest | SWIMPREYTEST PASS
wildtest     | --reserve --speed=4 --wildtest
animaltest   | --reserve --stock --animaltest
outposttest  | --reserve --speed=4 --outposttest
sighttest    | --demo --sighttest
exhibittest  | --demo --exhibittest
showtest     | --demo --showtest
tastetest    | --demo --tastetest
maptest      | --demo --speed=4 --maptest
bookstest    | --demo --bookstest
parktest     | --demo --speed=4 --parktest
scenerytest  | --demo --scenerytest
crowdtest    | --demo --crowdtest
relocatetest | --demo --speed=4 --relocatetest
achievetest  | --demo --achievetest
movetest1    | --demo --movetest --speed=1             | MOVETEST PASS
movetest2    | --demo --movetest --speed=2             | MOVETEST PASS
movetest4    | --demo --movetest --speed=4             | MOVETEST PASS
interiortest | --buildings --interiortest
officetest   | --demo --officetest
peopletest   | --peopletest
treetest     | --demo --treetest                       | TREETEST PASS
exercisetest | --exercisetest
starttest    | --starttest
rdtest       | --rdtest
soundtest    | --soundtest
paleo-one    | --paleotest=one                         | PACETEST PASS
paleo-two    | --paleotest=two                         | PACETEST PASS
paleo-aggr   | --paleotest=aggressive                  | PACETEST PASS
titletest    | --title --titletest
titleweb     | --title --asweb --titletest             | TITLETEST PASS
terraintest  | --terraintest
nativetest   | --nativetest
nativeshow   | --showcase --nativetest --checkroutes   | NATIVETEST PASS
refuse       | REFUSE --demo --nativestale
ticktest     | --demo --ticktest
tickrates    | SAME 30 144 --demo --speed=4 --ticks=4000
tickreserve  | SAME 30 144 --reserve --stock --speed=4 --ticks=1500 --unlocked
tickrest     | SAME 30 144 --resttest --speed=4 --ticks=6000 --unlocked
tickguests   | SAME 30 144 --guestticks --speed=1 --ticks=2400 --unlocked --spread
threadguests | SAME 60:--threads=1 60:--threads=8 --showcase --crowd=1500 --ticks=2000 --rowsum
threadreserve | SAME 60:--threads=1 60:--threads=8 --reserve --stock --stockx=4 --livestock=65 --speed=4 --ticks=2000 --rowsum
presetpark   | SAME 60:--preset=0 60:--preset=3 --demo --ticks=600 --deterministic
presetreserve | SAME 60:--preset=0 60:--preset=3 --reserve --stock --ticks=600 --deterministic
guesttest    | --demo --crowd=150 --guesttest
migratetest  | --migratetest
loadtest     | --cells=128 --staged --loadtest
loadclose    | --demo --staged --loadclose
stagedsave   | --demo --savetest=600 --staged          | SAVETEST PASS
posetest     | --demo --posetest
rigtest      | SCENE tools/rigging/check.tscn
playgputest  | SHELL tools/test/play_gpu_test.sh
'

# The nightly sample changes only the simulation seed, keeping the island
# fixed. Reproduce locally with ROTATING_SEED=N tools/test/run_all.sh -k seedcheck.
if [[ -n ${ROTATING_SEED:-} ]]; then
	[[ $ROTATING_SEED =~ ^[1-9][0-9]{0,8}$ ]] || { echo "Invalid ROTATING_SEED" >&2; exit 64; }
	TESTS+="seedcheck | SAME 30 144 --demo --speed=4 --ticks=1200 --rng=$ROTATING_SEED --rowsum
"
fi

run_one() {
	local name flags pass log start status
	IFS='|' read -r name flags pass <<<"$1"
	name=$(echo $name); flags=$(echo $flags); pass=$(echo $pass)
	[ -n "$pass" ] || pass="${name^^} PASS"
	log="$OUT/$name.log"
	start=$(date +%s)
	# Each test has a user data folder of its own (saves, settings,
	# achievements), so no test can touch the player's or another test's.
	local home="$RUN_HOME/$name"
	mkdir "$home" || return 1
	export XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache"
	# Keep dinotest on the same release library with or without FAST=1.
	local path=$PROJECT
	if [ "$name" = dinotest ] && [ -z "${FAST:-}" ]; then path=.; fi
	local engine=("$GODOT" --headless --path "$path")
	local timed=(timeout --foreground --kill-after=3)
	if [[ $flags == SHELL* ]]; then
		capture "$log" "${timed[@]}" "$LIMIT" ${flags#SHELL }
	elif [[ $flags == SCENE* ]]; then
		capture "$log" "${timed[@]}" "$LIMIT" "${engine[@]}" ${flags#SCENE }
	elif [[ $flags == SAME* ]]; then
		# The same tick run at two frame rates must end in the same state.
		local f1 f2 rest x1="" x2=""
		read -r _ f1 f2 rest <<<"$flags"
		[[ $f1 == *:* ]] && { x1=${f1#*:}; f1=${f1%%:*}; }
		[[ $f2 == *:* ]] && { x2=${f2#*:}; f2=${f2%%:*}; }
		capture "$log" "${timed[@]}" "$LIMIT" "${engine[@]}" --fixed-fps "$f1" -- $rest $x1
		status=$?
		if [ $status -eq 0 ]; then
			rm -rf "$home/data"
			capture "$log.2" "${timed[@]}" "$LIMIT" "${engine[@]}" --fixed-fps "$f2" -- $rest $x2
			status=$?
			cat "$log.2" >>"$log"; rm -f "$log.2"
		fi
		if [ $status -eq 0 ]; then
			if [ "$(grep -c '^TICKS ' "$log")" = 2 ] && [ "$(grep '^TICKS ' "$log" | sort -u | wc -l)" = 1 ]; then
				echo "${name^^} PASS: the same TICKS line at $f1 and $f2 fps $x1 $x2" >>"$log"
			else
				echo "$name FAIL: the TICKS lines at $f1 and $f2 fps $x1 $x2 differ" >>"$log"
			fi
		fi
		( exit $status )
	elif [[ $flags == REFUSE* ]]; then
		# The game ends itself with a kill: keep the shell's "Killed" line out of the results.
		{ capture "$log" "${timed[@]}" 120 "${engine[@]}" --fixed-fps 60 -- ${flags#REFUSE }; } 2>/dev/null
		status=$?
		if [ $status -ne 0 ] && [ $status -ne 124 ] && grep -q "NATIVE FATAL" "$log" && grep -q "native/build.sh" "$log" && ! grep -q "SCRIPT ERROR" "$log"; then
			echo "${name^^} PASS: stopped with status $status" >>"$log"
			( exit 0 )
		else
			echo "$name FAIL: the game did not refuse to start (status $status)" >>"$log"
			( exit 1 )
		fi
	else
		capture "$log" "${timed[@]}" "$LIMIT" "${engine[@]}" --fixed-fps 60 -- $flags
	fi
	status=$?
	rm -rf "$home"
	local verdict=PASS why=""
	local leaks='ObjectDB instances? .*leaked at exit|resources? still in use at exit'
	if [ $status -eq 124 ]; then verdict=FAIL; why="did not end in ${LIMIT}s"
	elif [ $status -ne 0 ]; then verdict=FAIL; why="exit status $status"
		if grep -q "FAIL" "$log"; then why="$why: $(grep -m1 "FAIL" "$log" | cut -c1-90)"; fi
	elif grep -q "FAIL" "$log"; then verdict=FAIL; why=$(grep -m1 "FAIL" "$log" | cut -c1-90)
	elif ! grep -q "$pass" "$log"; then verdict=FAIL; why="no \"$pass\""
	elif grep -q "SCRIPT ERROR" "$log"; then verdict=FAIL; why=$(grep -m1 -A1 "SCRIPT ERROR" "$log" | tr '\n' ' ' | cut -c1-90)
	elif grep -Eq "$leaks" "$log"; then verdict=FAIL; why=$(grep -Em1 "$leaks" "$log")
	fi
	printf '%-4s %-13s %4ds  %s\n' "$verdict" "$name" $(($(date +%s) - start)) "$why"
}
export -f run_one capture
export GODOT LIMIT OUT RUN_HOME PROJECT

LINES=$(echo "$TESTS" | grep -v '^\s*$' | grep -E -- "$ONLY")
if [ "$QUICK_ONLY" = 1 ]; then
	LINES=$(echo "$LINES" | awk -v q="$QUICK" 'BEGIN { n = split(q, a, /[ \t\n]+/); for (i = 1; i <= n; i++) if (a[i] != "") want[a[i]] = 1 }
		{ split($0, f, "|"); name = f[1]; gsub(/[ \t]/, "", name); if (name in want) print }')
fi
if [ -z "$LINES" ]; then
	echo "No test matches \"$ONLY\"."
	exit 1
fi
refresh_class_cache || exit 1
# Longest first (a test not in the durations file counts as the longest).
[ -f "$DURATIONS" ] || DURATIONS_IN=/dev/null
LINES=$(echo "$LINES" | awk 'FILENAME == ARGV[1] { if (!/^#/ && NF == 2) secs[$1] = $2; next }
	{ split($0, f, "|"); name = f[1]; gsub(/[ \t]/, "", name); printf "%d\t%s\n", (name in secs) ? secs[name] : 100000, $0 }' \
	"${DURATIONS_IN:-$DURATIONS}" - | sort -t$'\t' -k1,1nr -s | cut -f2-)

python3 tools/test/verification.py start "$OUT" "$PROJECT" "$GODOT" "$JOBS" "${DINOPARK_SUITE_WAIT:-0}" <<<"$LINES" || exit 1
START=$SECONDS
(
	set +m
	set -o pipefail
	# CPU time excludes preemption, but running the whole pool beside
	# dinotest still changes memory contention and clock speed. Keep both
	# original limits, all samples, and a single attempt. Use no global lock.
	{
		timing=$(grep -E '^dinotest[[:space:]]*\|' <<<"$LINES")
		if [[ -n $timing ]]; then
			(run_one "$timing") || exit 1
		fi
		others=$(grep -Ev '^dinotest[[:space:]]*\|' <<<"$LINES")
		if [[ -n $others ]]; then
			xargs -d '\n' -P "$JOBS" -I{} bash -c 'run_one "$1"' _ {} <<<"$others"
		fi
	} | tee "$OUT/results" >&2
) &
wait "$!" || { echo "Test runner failed. Logs: $OUT" >&2; exit 1; }
RESULT=$(<"$OUT/results")
WALL=$((SECONDS - START))
python3 tools/test/verification.py finish "$OUT" "$PROJECT" "$WALL" || exit 1
FAILED=$(echo "$RESULT" | grep -c '^FAIL')
TOTAL=$(echo "$RESULT" | grep -c .)
echo "Slowest: $(echo "$RESULT" | awk '{ sub(/s$/, "", $3); print $3, $2 }' | sort -nr | head -5 | awk '{ printf "%s%s %ds", (NR > 1 ? ", " : ""), $2, $1 }')"
if [ "$UPDATE" = 1 ]; then
	# This run's times over the file's, for the tests that ran; tests no longer in TESTS drop out.
	NAMES=$(echo "$TESTS" | grep -v '^\s*$' | cut -d'|' -f1 | tr -d ' \t')
	{
		echo "$RESULT" | awk '{ sub(/s$/, "", $3); print "new", $2, $3 }'
		awk '!/^#/ && NF == 2 { print "old", $1, $2 }' "$DURATIONS" 2>/dev/null
	} | awk -v names="$NAMES" 'BEGIN { n = split(names, a, "\n"); for (i = 1; i <= n; i++) keep[a[i]] = 1 }
		$2 in keep && !($2 in t) { t[$2] = $3 } END { for (k in t) print k, t[k] }' | sort -k2,2nr -k1,1 >"$OUT/durations.new"
	{
		echo "# Seconds each test took in the last run_all.sh -u (on $(nproc) cores, $JOBS at a time),"
		echo "# longest first. run_all.sh starts the tests in this order; a test not listed starts first."
		cat "$OUT/durations.new"
	} >"$DURATIONS"
	rm -f "$OUT/durations.new"
	echo "Times written to $DURATIONS."
fi
echo "$((TOTAL - FAILED)) of $TOTAL passed in $((WALL / 60)) min $((WALL % 60)) s ($JOBS at a time). Logs: $OUT"
exit "$FAILED"
