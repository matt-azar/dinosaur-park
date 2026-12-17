#!/usr/bin/env bash
# Linux x86_64. Build two isolated copies from committed files. The
# candidate archive omits the game's generator, so a fallback cannot link.
set -euo pipefail
if (( $# != 4 )); then
    echo "Usage: $0 GEONOMOS_CHECKOUT GEONOMOS_REV GAME_REV NEW_DIRECTORY" >&2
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
paths=(engine)
kernels=engine/src/kernels
if git -C "$root" cat-file -e "$game:src/main.zig" 2>/dev/null; then
    paths=(src data build.zig build.zig.zon)
    kernels=src/kernels
elif git -C "$root" cat-file -e "$game:native/src/standalone.zig" 2>/dev/null; then
    paths+=(native/src)
    kernels=native/src
fi
git -C "$root" archive "$game" -- "${paths[@]}" | tar -x -C control
git -C "$root" archive "$game" -- "${paths[@]}" ":(exclude)$kernels/rng.zig" | tar -x -C candidate
git -C "$geo" archive "$candidate" src | tar -x -C geonomos
test ! -e candidate/"$kernels"/rng.zig
sha256sum control/"$kernels"/rng.zig geonomos/src/rng.zig >>versions
for file in candidate/"$kernels"/{standalone,world,animals}.zig; do
    grep -q '@import("rng.zig")' "$file"
    sed -i 's/@import("rng.zig")/@import("geonomos").rng/g' "$file"
done
# Expose the public Geonomos module only to the park module of each
# disposable host. Keep the game's existing "park" interface.
pkg=engine
sdk_dir=engine/viewer
geo_path=../../geonomos/src/root.zig
if [[ -f candidate/build.zig ]]; then
    pkg=.
    sdk_dir=src/viewer
    geo_path=../geonomos/src/root.zig
fi
export pkg
sed -i '/const park = b.createModule/i\    const geo = b.createModule(.{ .root_source_file = b.path("'"$geo_path"'"), .target = target, .optimize = optimize });' "candidate/$pkg/build.zig"
sed -i '/root_source_file = .*standalone[.]zig/a\        .imports = \&.{.{ .name = "geonomos", .module = geo }},' "candidate/$pkg/build.zig"
grep -q 'module = geo' "candidate/$pkg/build.zig"
for name in control candidate; do
    sdk=$("$name/$sdk_dir/setup.sh")
    (cd "$name/$pkg"; zig build install viewer -Doptimize=ReleaseSafe -Dviewer-sdk="$sdk")
done
bash "$here/rng-candidate-standalone.sh" | tee compare.log
