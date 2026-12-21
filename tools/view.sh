#!/usr/bin/env bash
# The viewer is optional. The headless build never downloads the graphics SDK.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# Consume the build option before deciding which SDK and starter parks
# the viewer needs. All other arguments keep their order and quoting.
optimize=ReleaseSafe
viewer_args=()
for arg in "$@"; do
    case $arg in
        --debug) mode=Debug ;;
        --release-fast) mode=ReleaseFast ;;
        *) viewer_args+=("$arg"); continue ;;
    esac
    if [[ $optimize != ReleaseSafe && $optimize != "$mode" ]]; then
        echo 'Choose either --debug or --release-fast.' >&2
        exit 2
    fi
    optimize=$mode
done
set -- "${viewer_args[@]}"
if [[ ${1:-} == --help ]]; then
    echo 'Run tools/view.sh with no arguments for the title, or --title-test [--output PREFIX] for a temporary visit.'
    echo 'Use dinopark-view --debug or ./view --debug for quicker rebuilds. The game may run slower.'
    echo 'dinopark-view --release-fast or ./view --release-fast builds with ReleaseFast. The default is ReleaseSafe.'
    echo 'Usage: tools/view.sh [--title | --title-test | --play-test | --challenge-test]'
    echo '       tools/view.sh [--benchmark | --ui-test | --shot | --shot-list | --check | --edit-test | --build-test | --finance-test | --visitors-test | --staff-test | --window-test] PARK|--continue [--mute] [--save-on-exit] [--size WxH] [--threads N] [--save NEW_FILE] [--models PACK|none] [--quality low|medium|high|ultra]'
    echo 'Use --shot with --output NEW.png [--hud] [--camera X,Y,Z,DIST,YAW,PITCH] [--fov DEG] [--light-time DAY_FRACTION] [--ticks N] [--size WxH] [--frames N].'
    echo 'For scheduled input, use --title or PARK followed by --inputbot="0:F3;1:mark;3:quit".'
    echo 'Use --shot-list PARK --views VIEWS.json --output DIRECTORY with the same camera and timing defaults. This uses the desktop GPU offscreen.'
    echo 'VIEWS.json is an array of up to 128 views, e.g. [{"name":"gate","camera":[193,4.4,53,27,-0.84,0.52],"quality":"high","fov":55,"light_time":0.5,"hud":true}]. Only name is required.'
    echo 'Add advance_ticks (1..15) to advance from the previous view and retain animation history. Omit it to reset poses at the current tick.'
    echo 'Use --benchmark with [--route showcase|overview|walk] [--speed 1|2|4] [--warmup S] [--seconds S] [--output NEW.csv].'
    echo 'Use --check for offscreen software rendering. See docs/game-guide.md for controls.'
    exit 0
fi
out=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}
mkdir -p "$out/bin"
out=$(cd "$out" && pwd)
# Keep build modes separate so a simultaneous test or default
# launch cannot replace the viewer or CLI between build and use.
prefix=$out
if [[ $optimize != ReleaseSafe ]]; then
    prefix="$out/$optimize"
    echo "Dinosaur Park · $optimize" >&2
fi
software=false
case ${1:-} in
    --shot|--check|--edit-test|--build-test|--finance-test|--visitors-test|--staff-test|--window-test) software=true ;;
esac
if $software; then
    sdk=$("$here/../src/viewer/setup.sh" --software)
else
    sdk=$("$here/../src/viewer/setup.sh")
fi
# A full build step lets Zig reuse the linked executable between pictures,
# while still tracking the Zig source, generated bindings and embedded shaders.
steps=(viewer)
case ${1:-} in
    ''|--title|--inputbot|--inputbot=*|--title-test|--play-test|--challenge-test)
        if [[ -z ${PARK_STARTER:-} || -z ${PARK_SHOWCASE:-} ]]; then steps+=(install); fi ;;
esac
(cd "$here/.." && zig build "${steps[@]}" "-Doptimize=$optimize" -Dviewer-sdk="$sdk" \
    --cache-dir "$out/cache" --prefix "$prefix")
# Match the two parks shipped with the packages. Do this only on launch
# through the title. A screenshot of a particular save needs neither recipe.
if (( ${#steps[@]} > 1 )); then
    # shellcheck source=standalone-starts.sh
    source "$here/standalone-starts.sh"
    prepare_starts "$prefix/bin/park" "$out/starts"
fi
# Use the same notices and art as a packaged game. An explicit pack or
# --models none is still useful when working on the renderer in isolation.
if [[ -z ${PARK_CREDITS:-} ]]; then
    python3 -B "$here/standalone/notices.py" "$out/notices"
    export PARK_CREDITS="$out/notices/credits.txt"
fi
explicit=false
for arg in "$@"; do
    if [[ $arg == --models ]]; then explicit=true; fi
done
if ! $explicit && [[ -z ${PARK_MODELS:-} ]]; then
    # Refresh older packs that still have the printed diagram in the shelter.
    pack="$out/models-shelter.dp"
    if [[ -n ${PARK_MESHOPT_SRC:-} ]]; then
        key=$(python3 -B "$here/standalone/art/meshopt.py" --source "$PARK_MESHOPT_SRC" --cache-key)
        pack="$out/models-shelter-meshopt-$key.dp"
    fi
    if [[ ! -f $pack ]]; then
        # Reuse the title's freshly built pack writer, including in Debug.
        writer=${PARK_EXE:-}
        if (( ${#steps[@]} > 1 )); then writer=${writer:-$prefix/bin/park}; fi
        PARK_EXE="$writer" "$here/models.sh" "$pack" >&2 || {
            # A second launcher may have published the same pack first.
            [[ -f $pack ]] || exit 1
        }
    fi
    export PARK_MODELS="$pack"
fi
if $software; then
    # shellcheck source=/dev/null
    source "$sdk/software.sh"
else
    export LD_LIBRARY_PATH="$sdk/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
# Development play echoes game notices and periodic timing to the terminal.
export PARK_CONSOLE="${PARK_CONSOLE:-1}"
export PARK_AUDIO="${PARK_AUDIO:-$here/../assets}"
export PARK_STAFF="${PARK_STAFF:-$here/../assets/staff}"
export PARK_ADVICE="${PARK_ADVICE:-$here/../assets/dave}"
exec "$prefix/bin/park-view" "$@"
