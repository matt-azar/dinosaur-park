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
#
# A test passes when its output has a line matching its PASS pattern and none
# with FAIL, and it ends by itself within the time limit. Logs are kept in
# $TMPDIR/dinopark-tests/<name>.log. Exit status: the number of failures.
#
# Tests start longest first, by tools/test/durations.txt (a test it does not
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
# does not start without it, or with one built from other sources. NO_BUILD=1
# skips that.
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
OUT=${TMPDIR:-/tmp}/dinopark-tests
DURATIONS=tools/test/durations.txt
mkdir -p "$OUT"
if [ -z "${NO_BUILD:-}" ]; then
	native/build.sh >"$OUT/native-build.log" 2>&1 || { cat "$OUT/native-build.log"; echo "The native library did not build."; exit 1; }
fi

# The quick tier: a save and load (plain, staged, an old save), the tick's
# checksum at two frame rates, the native library against its references, a
# park's books over two days, and each mode starting and playing a little
# (demo, new park, reserve, mission, exercise, title, building interiors).
QUICK="simtest tickrates nativetest savetest stagedsave migratetest ticktest refuse
	reservetest missiontest starttest titletest exercisetest interiortest
	guesttest movetest4 menutest"

TESTS='
simtest      | --demo --speed=4 --simtest=15000        | LEDGER PASS
scratch      | --scratch --speed=4 --simtest=15000 --nodraw | LEDGER PASS
savetest     | --demo --savetest=3000
brushtest    | --demo --brushtest
measuretest  | --demo --measuretest
speechtest   | --demo --speechtest
fencetest    | --demo --speed=4 --fencetest
fenceinspect | --demo --fenceinspect
containtest  | --demo --containtest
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
devedittest  | --devedittest
hittest      | --demo --hittest
camptest     | --reserve --speed=4 --camptest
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
nativeshow   | --showcase --nativetest                 | NATIVETEST PASS
refuse       | REFUSE --demo --nativestale
ticktest     | --demo --ticktest
tickrates    | SAME 30 144 --demo --speed=4 --ticks=4000
tickreserve  | SAME 30 144 --reserve --stock --speed=4 --ticks=1500 --unlocked
tickrest     | SAME 30 144 --resttest --speed=4 --ticks=6000 --unlocked
tickguests   | SAME 30 144 --guestticks --speed=1 --ticks=2400 --unlocked --spread
threadguests | SAME 60:--threads=1 60:--threads=8 --showcase --crowd=1500 --ticks=2000 --rowsum
threadreserve | SAME 60:--threads=1 60:--threads=8 --reserve --stock --stockx=4 --livestock=65 --speed=4 --ticks=2000 --rowsum
guesttest    | --demo --crowd=150 --guesttest
migratetest  | --migratetest
loadtest     | --cells=128 --staged --loadtest
loadclose    | --demo --staged --loadclose
stagedsave   | --demo --savetest=600 --staged          | SAVETEST PASS
rigtest      | SCENE tools/rigging/check.tscn
playgputest  | SHELL tools/test/play_gpu_test.sh
'

run_one() {
	local name flags pass log start status
	IFS='|' read -r name flags pass <<<"$1"
	name=$(echo $name); flags=$(echo $flags); pass=$(echo $pass)
	[ -n "$pass" ] || pass="${name^^} PASS"
	log="$OUT/$name.log"
	start=$(date +%s)
	# Each test has a user data folder of its own (saves, settings,
	# achievements), so no test can touch the player's or another test's.
	local home
	home=$(mktemp -d "${TMPDIR:-/tmp}/dinopark-user.XXXXXX")
	if [[ $flags == SHELL* ]]; then
		timeout "$LIMIT" ${flags#SHELL } >"$log" 2>&1
	elif [[ $flags == SCENE* ]]; then
		XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
			timeout "$LIMIT" "$GODOT" --headless --path . ${flags#SCENE } >"$log" 2>&1
	elif [[ $flags == SAME* ]]; then
		# The same tick run at two frame rates must end in the same state.
		local f1 f2 rest x1="" x2=""
		read -r _ f1 f2 rest <<<"$flags"
		[[ $f1 == *:* ]] && { x1=${f1#*:}; f1=${f1%%:*}; }
		[[ $f2 == *:* ]] && { x2=${f2#*:}; f2=${f2%%:*}; }
		XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
			timeout "$LIMIT" "$GODOT" --headless --path . --fixed-fps "$f1" -- $rest $x1 >"$log" 2>&1
		status=$?
		if [ $status -eq 0 ]; then
			rm -rf "$home/data"
			XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
				timeout "$LIMIT" "$GODOT" --headless --path . --fixed-fps "$f2" -- $rest $x2 >"$log.2" 2>&1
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
		{ XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
			timeout 120 "$GODOT" --headless --path . --fixed-fps 60 -- ${flags#REFUSE } >"$log" 2>&1; } 2>/dev/null
		status=$?
		if [ $status -ne 0 ] && [ $status -ne 124 ] && grep -q "NATIVE FATAL" "$log" && grep -q "native/build.sh" "$log" && ! grep -q "SCRIPT ERROR" "$log"; then
			echo "${name^^} PASS: stopped with status $status" >>"$log"
			( exit 0 )
		else
			echo "$name FAIL: the game did not refuse to start (status $status)" >>"$log"
			( exit 1 )
		fi
	else
		XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
			timeout "$LIMIT" "$GODOT" --headless --path . --fixed-fps 60 -- $flags >"$log" 2>&1
	fi
	status=$?
	rm -rf "$home"
	local verdict=PASS why=""
	if [ $status -eq 124 ]; then verdict=FAIL; why="did not end in ${LIMIT}s"
	elif [ $status -ne 0 ]; then verdict=FAIL; why="exit status $status"
		if grep -q "FAIL" "$log"; then why="$why: $(grep -m1 "FAIL" "$log" | cut -c1-90)"; fi
	elif ! grep -q "$pass" "$log"; then verdict=FAIL; why="no \"$pass\""
	elif grep -q "FAIL" "$log"; then verdict=FAIL; why=$(grep -m1 "FAIL" "$log" | cut -c1-90)
	elif grep -q "SCRIPT ERROR" "$log"; then verdict=FAIL; why=$(grep -m1 -A1 "SCRIPT ERROR" "$log" | tr '\n' ' ' | cut -c1-90)
	fi
	printf '%-4s %-13s %4ds  %s\n' "$verdict" "$name" $(($(date +%s) - start)) "$why"
}
export -f run_one
export GODOT LIMIT OUT

LINES=$(echo "$TESTS" | grep -v '^\s*$' | grep -E -- "$ONLY")
if [ "$QUICK_ONLY" = 1 ]; then
	LINES=$(echo "$LINES" | awk -v q="$QUICK" 'BEGIN { n = split(q, a, /[ \t\n]+/); for (i = 1; i <= n; i++) if (a[i] != "") want[a[i]] = 1 }
		{ split($0, f, "|"); name = f[1]; gsub(/[ \t]/, "", name); if (name in want) print }')
fi
if [ -z "$LINES" ]; then
	echo "No test matches \"$ONLY\"."
	exit 1
fi
# Longest first (a test not in the durations file counts as the longest).
[ -f "$DURATIONS" ] || DURATIONS_IN=/dev/null
LINES=$(echo "$LINES" | awk 'FILENAME == ARGV[1] { if (!/^#/ && NF == 2) secs[$1] = $2; next }
	{ split($0, f, "|"); name = f[1]; gsub(/[ \t]/, "", name); printf "%d\t%s\n", (name in secs) ? secs[name] : 100000, $0 }' \
	"${DURATIONS_IN:-$DURATIONS}" - | sort -t$'\t' -k1,1nr -s | cut -f2-)

START=$SECONDS
RESULT=$(echo "$LINES" | xargs -d '\n' -P "$JOBS" -I{} bash -c 'run_one "$1"' _ {} | tee /dev/stderr)
WALL=$((SECONDS - START))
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
		$2 in keep && !($2 in t) { t[$2] = $3 } END { for (k in t) print k, t[k] }' | sort -k2,2nr -k1,1 >"$DURATIONS.new"
	{
		echo "# Seconds each test took in the last run_all.sh -u (on $(nproc) cores, $JOBS at a time),"
		echo "# longest first. run_all.sh starts the tests in this order; a test not listed starts first."
		cat "$DURATIONS.new"
	} >"$DURATIONS"
	rm -f "$DURATIONS.new"
	echo "Times written to $DURATIONS."
fi
echo "$((TOTAL - FAILED)) of $TOTAL passed in $((WALL / 60)) min $((WALL % 60)) s ($JOBS at a time). Logs: $OUT"
exit "$FAILED"
