#!/usr/bin/env bash
# Linux x86_64. Build two isolated copies from committed files. The
# candidate archive omits the game's generator, so a fallback cannot link.
set -euo pipefail
legacy=false
if [[ ${1:-} == --legacy-host ]]; then legacy=true; shift; fi
if (( $# != 4 )); then
    echo "Usage: $0 [--legacy-host] GEONOMOS_CHECKOUT GEONOMOS_REV GAME_REV NEW_DIRECTORY" >&2
    exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
geo=$(git -C "$1" rev-parse --show-toplevel)
candidate=$(git -C "$geo" rev-parse --verify --end-of-options "$2^{commit}")
game=$(git -C "$root" rev-parse --verify --end-of-options "$3^{commit}")
mkdir -- "$4"
cd "$4"
mkdir control candidate geonomos
export XDG_DATA_HOME=$PWD/data XDG_CONFIG_HOME=$PWD/config XDG_CACHE_HOME=$PWD/cache
export ZIG_GLOBAL_CACHE_DIR=$PWD/cache/zig
printf 'game=%s\ngeonomos=%s\nzig=%s\n' "$game" "$candidate" "$(zig version)" | tee versions
paths=(engine native/src)
if "$legacy"; then
    paths=(.)
    printf 'godot=%s\n' "$(godot --version)" >>versions
fi
git -C "$root" archive "$game" -- "${paths[@]}" | tar -x -C control
git -C "$root" archive "$game" -- "${paths[@]}" ':(exclude)native/src/rng.zig' | tar -x -C candidate
git -C "$geo" archive "$candidate" src | tar -x -C geonomos
test ! -e candidate/native/src/rng.zig
sha256sum control/native/src/rng.zig geonomos/src/rng.zig >>versions
for file in candidate/native/src/{standalone,world,animals,main}.zig; do
    grep -q '@import("rng.zig")' "$file"
    sed -i 's/@import("rng.zig")/@import("geonomos").rng/g' "$file"
done
# Expose the public Geonomos module only to the native module of each
# disposable host. Keep the game's existing "park" interface.
sed -i '/const park = b.createModule/i\    const geo = b.createModule(.{ .root_source_file = b.path("../../geonomos/src/root.zig"), .target = target, .optimize = optimize });' candidate/engine/build.zig
sed -i '/root_source_file = b.path("..\/native\/src\/standalone.zig"),/a\        .imports = \&.{.{ .name = "geonomos", .module = geo }},' candidate/engine/build.zig
grep -q 'module = geo' candidate/engine/build.zig
if ! "$legacy"; then
    for name in control candidate; do
        sdk=$("$name/engine/viewer/setup.sh")
        (cd "$name/engine"; zig build install viewer -Doptimize=ReleaseSafe -Dviewer-sdk="$sdk")
    done
    bash "$here/rng-candidate-standalone.sh" | tee compare.log
    exit 0
fi
sed -i 's|"$source_file" -femit-bin|--dep geonomos -Mroot="$source_file" -Mgeonomos=../geonomos/src/root.zig -femit-bin|' candidate/native/build.sh
grep -q 'dep geonomos' candidate/native/build.sh
pids=()
for name in control candidate; do
    (cd "$name/engine"; zig build -Doptimize=ReleaseSafe) >"$name.cli.log" 2>&1 &
    pids+=("$!")
    (cd "$name"; bash native/build.sh linux) >"$name.native-build.log" 2>&1 &
    pids+=("$!")
done
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=$?; done
if (( status != 0 )); then tail -n 15 ./*.log; exit "$status"; fi
for name in control candidate; do
    sha256sum "$name/engine/zig-out/bin/park" "$name/bin/libdinopark.linux.x86_64.so" >>versions
done
# Godot generates both .godot and resource-adjacent .import files.
for name in control candidate; do
    godot --headless --path "$name" --import >"$name.import.log" 2>&1
    test -s "$name/.godot/extension_list.cfg"
done
python3 "$here/rng-candidate.py" "$PWD" | tee compare.log
