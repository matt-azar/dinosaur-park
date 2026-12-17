#!/usr/bin/env bash
# The viewer is optional. The headless build never downloads the graphics SDK.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [[ ${1:-} == --help ]]; then
    echo 'Run engine/view.sh with no arguments for the title, or --title-test [--output PREFIX] for a temporary visit.'
    echo 'Usage: engine/view.sh [--benchmark | --ui-test | --shot | --check | --edit-test | --build-test | --finance-test | --visitors-test | --staff-test | --window-test] PARK|--continue [--mute] [--save-on-exit] [--threads N] [--save NEW_FILE] [--models PACK|none] [--quality low|medium|high|ultra]'
    echo 'Use --shot with --output NEW.png [--camera X,Y,Z,DIST,YAW,PITCH] [--ticks N] [--size WxH] [--frames N].'
    echo 'Use --check for offscreen software rendering. See engine/README.md for controls.'
    exit 0
fi
out=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}
mkdir -p "$out/bin"
out=$(cd "$out" && pwd)
software=false
case ${1:-} in
    --shot|--check|--edit-test|--build-test|--finance-test|--visitors-test|--staff-test|--window-test) software=true ;;
esac
if $software; then
    sdk=$("$here/viewer/setup.sh" --software)
else
    sdk=$("$here/viewer/setup.sh")
fi
# A full build step lets Zig reuse the linked executable between pictures,
# while still tracking the Zig source, generated bindings and embedded shaders.
(cd "$here" && zig build viewer -Doptimize=ReleaseSafe -Dviewer-sdk="$sdk" \
    --cache-dir "$out/cache" --prefix "$out")
# An explicit pack (or "none") always wins. Reuse cached art without a
# Godot install. Only a source checkout's first launch needs conversion.
explicit=false
for arg in "$@"; do
    if [[ $arg == --models ]]; then explicit=true; fi
done
if ! $explicit && [[ -z ${PARK_MODELS:-} ]]; then
    if [[ ! -f $out/models.dp ]] && command -v "${GODOT:-godot}" >/dev/null; then
        if ! "$here/models.sh" "$out/models.dp" >&2 && [[ ! -f $out/models.dp ]]; then
            echo 'Model conversion failed. Using stand-ins.' >&2
        fi
    fi
    if [[ -f $out/models.dp ]]; then
        export PARK_MODELS="$out/models.dp"
    elif ! command -v "${GODOT:-godot}" >/dev/null; then
        echo 'No model pack found. Using stand-ins. Pass --models PACK to load park art.' >&2
    fi
fi
if $software; then
    # shellcheck source=/dev/null
    source "$sdk/software.sh"
else
    export LD_LIBRARY_PATH="$sdk/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
export PARK_CREDITS="${PARK_CREDITS:-$here/../assets/licenses/credits.txt}"
export PARK_AUDIO="${PARK_AUDIO:-$here/../assets}"
export PARK_STAFF="${PARK_STAFF:-$here/../assets/staff}"
export PARK_ADVICE="${PARK_ADVICE:-$here/../assets/dave}"
exec "$out/bin/park-view" "$@"
