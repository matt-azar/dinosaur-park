#!/usr/bin/env bash
# Runs every headless test of the game and prints one line each, then a total.
#
#   tools/test/run_all.sh [-j N] [-k PATTERN] [godot]
#
#   -j N        tests at a time (default 4)
#   -k PATTERN  only tests whose name matches the grep pattern
#   godot       the Godot 4.7 binary (default: godot)
#
# A test passes when its output has a line matching its PASS pattern and none
# with FAIL, and it ends by itself within the time limit. Logs are kept in
# $TMPDIR/dinopark-tests/<name>.log. Exit status: the number of failures.
#
# A new test: one line in TESTS below, "name | game flags | PASS pattern".
# The pattern defaults to the name in capitals followed by " PASS".
set -u
cd "$(dirname "$0")/../.."

JOBS=4
ONLY=.
while getopts "j:k:" opt; do
	case $opt in
		j) JOBS=$OPTARG ;;
		k) ONLY=$OPTARG ;;
		*) exit 64 ;;
	esac
done
shift $((OPTIND - 1))
GODOT=${1:-godot}
LIMIT=${LIMIT:-900}
OUT=${TMPDIR:-/tmp}/dinopark-tests
mkdir -p "$OUT"

TESTS='
simtest      | --demo --speed=4 --simtest=15000        | LEDGER PASS
scratch      | --scratch --speed=4 --simtest=15000     | LEDGER PASS
savetest     | --demo --savetest=3000
brushtest    | --demo --brushtest
measuretest  | --demo --measuretest
speechtest   | --demo --speechtest
fencetest    | --demo --fencetest
fenceinspect | --demo --fenceinspect
containtest  | --demo --containtest
securitytest | --demo --securitytest
marketingtest | --demo --marketingtest
tickettest   | --demo --tickettest
menutest     | --demo --menutest
icontest     | --demo --icontest
keytest      | --demo --keytest
lodgetest    | --demo --lodgetest
bollardtest  | --demo --speed=4 --bollardtest
shifttest    | --demo --speed=4 --shifttest
audittest    | --demo --audittest
roadtest     | --demo --roadtest
bridgetest   | --demo --bridgetest
bustest      | --demo --bustest
viewtest     | --demo --viewtest
walktest     | --demo --walktest
slottest     | --demo --slottest
stafftest    | --demo --stafftest
grasstest    | --demo --grasstest
cleantest    | --demo --speed=4 --cleantest
medtest      | --demo --medtest
flytest      | --demo --flytest
drivetest    | --demo --drivetest
preytest     | --demo --preytest
jobtest      | --demo --jobtest
seattest     | --demo --seattest
hotkeytest   | --demo --hotkeytest
partytest    | --demo --partytest
storytest    | --demo --storytest
plottest     | --demo --plottest
venuetest    | --demo --venuetest
balloontest  | --demo --balloontest
scrolltest   | --demo --scrolltest
entrancetest | --demo --entrancetest
managertest  | --demo --managertest
asktest      | --demo --asktest
daytest      | --demo --daytest
dinotest     | --demo --dinotest
behaviortest | --demo --behaviortest
herdtest     | --demo --herdtest
titantest    | --demo --speed=4 --titantest
reservetest  | --reserve --speed=4 --reservetest
rifletest    | --reserve --speed=4 --rifletest
missiontest  | --mission=summit --speed=4 --missiontest
straytest    | --mission=stray --speed=4 --missiontest | MISSIONTEST PASS
devedittest  | --devedittest
hittest      | --demo --hittest
camptest     | --reserve --speed=4 --camptest
wildtest     | --reserve --speed=4 --wildtest
outposttest  | --reserve --speed=4 --outposttest
sighttest    | --demo --sighttest
exhibittest  | --demo --exhibittest
showtest     | --demo --showtest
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
exercisetest | --exercisetest
starttest    | --starttest
rdtest       | --rdtest
soundtest    | --soundtest
paleo-one    | --paleotest=one                         | PACETEST PASS
paleo-two    | --paleotest=two                         | PACETEST PASS
paleo-aggr   | --paleotest=aggressive                  | PACETEST PASS
titletest    | --title --titletest
terraintest  | --terraintest
nativetest   | --nativetest
nativeoff    | --nativetest --nonative                 | NATIVETEST PASS
guesttest    | --demo --crowd=150 --guesttest
guestoff     | --demo --crowd=150 --guesttest --nonative | GUESTTEST PASS
migratetest  | --migratetest
rigtest      | SCENE tools/rigging/check.tscn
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
	if [[ $flags == SCENE* ]]; then
		XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
			timeout "$LIMIT" "$GODOT" --headless --path . ${flags#SCENE } >"$log" 2>&1
	else
		XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
			timeout "$LIMIT" "$GODOT" --headless --path . --fixed-fps 60 -- $flags >"$log" 2>&1
	fi
	status=$?
	rm -rf "$home"
	local verdict=PASS why=""
	if [ $status -eq 124 ]; then verdict=FAIL; why="did not end in ${LIMIT}s"
	elif [ $status -ne 0 ]; then verdict=FAIL; why="exit status $status"
	elif ! grep -q "$pass" "$log"; then verdict=FAIL; why="no \"$pass\""
	elif grep -q "FAIL" "$log"; then verdict=FAIL; why=$(grep -m1 "FAIL" "$log" | cut -c1-90)
	elif grep -q "SCRIPT ERROR" "$log"; then verdict=FAIL; why=$(grep -m1 -A1 "SCRIPT ERROR" "$log" | tr '\n' ' ' | cut -c1-90)
	fi
	printf '%-4s %-13s %4ds  %s\n' "$verdict" "$name" $(($(date +%s) - start)) "$why"
}
export -f run_one
export GODOT LIMIT OUT

RESULT=$(echo "$TESTS" | grep -v '^\s*$' | grep -E "$ONLY" | xargs -d '\n' -P "$JOBS" -I{} bash -c 'run_one "$1"' _ {} | tee /dev/stderr)
FAILED=$(echo "$RESULT" | grep -c '^FAIL')
TOTAL=$(echo "$RESULT" | grep -c .)
if [ "$TOTAL" -eq 0 ]; then
	echo "No test matches \"$ONLY\"."
	exit 1
fi
echo "$((TOTAL - FAILED)) of $TOTAL passed. Logs: $OUT"
exit "$FAILED"
