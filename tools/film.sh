#!/usr/bin/env bash
# Picture one animal, person, vehicle, building or spot while the game runs.
# See .claude/skills/park-playtest/SKILL.md.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"

usage() {
	cat <<'HELP'
Usage: tools/film.sh SUBJECT [OPTIONS]

Opens a park in the Godot frontend, finds SUBJECT, follows it with a camera
and writes a sheet of stills (sheet.png, each stamped with the time and what
the subject is doing) and every still at full size. With --clip it also
writes clip.mp4. Runs without a display or a GPU. It uses its own profile
and a copy of the save, never a player's.

SUBJECT  a species or part of its name (tyrannosaurus), an animal's own name,
         carnivore, herbivore, dinosaur, goat, pig, guest, a staff role or
         vehicle (ranger, bus), a building (welcome), a spot in meters
         ("310,275"), or list to print what the park has

What it does:
  --when WORDS     Run the park undrawn until one is doing this, for example
                   hunt, stalking, eat, drink, sleep, doze, flee, fight,
                   in_water, flying, swooping, carrying, ride, dead.
                   Several: hunt,ambush
  --within S       Give up on --when after S seconds of park time (600)
  --need WHAT      Make it hungry, thirsty, tired, thin or lame first
  --nth N          Take another one of the same kind (0 is the first)
  --play [first|third]  Take the animal over and use the player's own camera
                   and interface
  --keys "1 +W; 3 -W; 3.5 F"   With --play: at 1 s hold W, at 3 s let go,
                   at 3.5 s tap F

What it writes:
  --seconds S      Park time to cover (8)
  --stills N       Stills on the sheet (9)
  --clip           Also a video, at --fps N (15)
  --out DIR        Where (a new directory under /tmp, printed at the end)
  --size WxH       Of one still (640x360)
  --quality Q      low, medium, high or ultra (medium)
  --no-caption     Leave out the stamp and the marker over the subject

Camera:
  --angle A        side, front, back, quarter, above, or foot, which is a
                   visitor's eye level (side). It moves round if trees, hills
                   or buildings are in the way
  --zoom Z         Above 1 is closer (1)
  --turn DEG       Turn the camera round it by this much
  --light T        Clear light at this fraction of a day, 0.08 morning, 0.3
                   noon, 0.92 evening, or "real" for the park's own (0.3)

Park (the Showcase, or a new reserve with --reserve):
  --showcase, --reserve, --save FILE

  --no-build       Use the host library as it is
  --release        Optimized host library: minutes to build, faster to run
  --gpu            Draw on this machine's GPU, under the shared lock
HELP
}

root="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
if [[ $# -eq 0 || $1 == -h || $1 == --help ]]; then usage; exit 0; fi
subject=$1; shift
if [[ $subject == --* ]]; then echo "tools/film.sh: name a subject first, such as: tools/film.sh tyrannosaurus" >&2; exit 2; fi

out="" size=640x360 quality=medium light=0.3 fps=15 clip=0 gpu=0 save=""
park=(--showcase) build=(--quick) film=()
value() { [[ $# -ge 2 ]] || { echo "tools/film.sh: missing value for $1" >&2; exit 2; }; }
while [[ $# -gt 0 ]]; do
	case "$1" in
		-h|--help) usage; exit 0 ;;
		--when|--within|--need|--nth|--keys|--seconds|--stills|--angle|--zoom|--turn)
			value "$@"; film+=("--film_${1#--}" "$2"); shift 2 ;;
		--play)
			if [[ ${2:-} == first || ${2:-} == third ]]; then film+=(--film_play "$2"); shift 2
			else film+=(--film_play third); shift; fi ;;
		--fps) value "$@"; fps=$2; shift 2 ;;
		--clip) clip=1; film+=(--film_clip); shift ;;
		--no-caption) film+=(--film_no_caption); shift ;;
		--out) value "$@"; out=$2; shift 2 ;;
		--size) value "$@"; size=$2; shift 2 ;;
		--quality) value "$@"; quality=$2; shift 2 ;;
		--light) value "$@"; light=$2; shift 2 ;;
		--showcase|--reserve) park=("$1"); shift ;;
		--save) value "$@"; save=$2; shift 2 ;;
		--no-build) build=(--no-build); shift ;;
		--release) build=(); shift ;;
		--gpu) gpu=1; shift ;;
		*) echo "tools/film.sh: unknown option $1 (see --help)" >&2; exit 2 ;;
	esac
done

if [[ $(hostname) == mjapc && -z ${DINOPARK_MJAPC_OK:-} ]]; then
	echo "tools/film.sh: this is Matt's laptop. Runs here wait for his say (then set DINOPARK_MJAPC_OK=1)." >&2
	exit 1
fi

export PATH="$HOME/.local/bin:$PATH"
"$root/tools/environment/godot.sh"

[[ -n $out ]] || out="$(mktemp -d /tmp/film.XXXXXX)"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
rm -f "$out"/frame-*.png "$out"/frame-*.jpg "$out/sheet.png" "$out/clip.mp4" "$out/film.log"

# Its own profile, settings and saves. The compiled shaders stay from run to
# run, and the build caches are shared, so nothing starts over.
export DINOPARK_TRIAL_DIR="${DINOPARK_TRIAL_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/trial}"
own="${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/film"
work="$(mktemp -d "${TMPDIR:-/tmp}/dinopark-film.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$own"/{data,config} "$work/profile"
export XDG_DATA_HOME="$own/data" XDG_CONFIG_HOME="$own/config" PARK_PROFILE="$work/profile"
if [[ -n $save ]]; then
	cp -- "$save" "$work/film.save"
	park=(--save "$work/film.save")
fi
[[ $light == real ]] || film+=(--light_time "$light")

run=("$root/tools/godot.sh" "${park[@]}" "${build[@]}" --quality "$quality" --size "$size" --profile "$work/profile" --mute)
if [[ $gpu -eq 1 ]]; then
	mkdir -p "$HOME/.cache/dinopark-agents"
	# A turn (tools/turn.sh) holds the lock already.
	[[ ${DINOPARK_HAS_TURN:-} == 1 ]] || run=(flock "$HOME/.cache/dinopark-agents/gpu.lock" "${run[@]}")
else
	run+=(--xvfb)
fi
status=0
# A script error leaves Godot open, so no run lasts forever.
timeout -k 5 "${DINOPARK_FILM_LIMIT:-900}" "${run[@]}" -- --film "$subject" --film_out "$out" --film_fps "$fps" "${film[@]}" >"$out/film.log" 2>&1 || status=$?
grep -A100 '^FILM ' "$out/film.log" | grep '^FILM\|^[a-z_]* [0-9]*$' | sed 's/^FILM //' || true
[[ $subject == list && $status -eq 0 ]] && exit 0
if [[ $status -ne 0 || ! -s $out/sheet.png ]]; then
	grep -q '^FILM ' "$out/film.log" || tail -n 25 "$out/film.log" >&2
	echo "tools/film.sh: no pictures. Full log: $out/film.log" >&2
	exit 1
fi
if [[ $clip -eq 1 ]]; then
	ffmpeg -v error -y -framerate "$fps" -i "$out/frame-%04d.jpg" -c:v libx264 -crf 20 -pix_fmt yuv420p -movflags +faststart "$out/clip.mp4"
	rm -f "$out"/frame-*.jpg
	echo "clip:  $out/clip.mp4"
fi
echo "sheet: $out/sheet.png"
