#!/usr/bin/env bash
# Compare a committed game revision with a trusted local Geonomos checkout.
# Only disposable archives are compiled. No fetches or package changes.
set -euo pipefail
if (( $# < 1 || $# > 3 )); then
    echo "Usage: $0 GEONOMOS_CHECKOUT [GEONOMOS_REV [GAME_REV]]" >&2
    exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
geo=$(git -C "$1" rev-parse --show-toplevel)
candidate=$(git -C "$geo" rev-parse --verify --end-of-options "${2:-HEAD}^{commit}")
game=$(git -C "$root" rev-parse --verify --end-of-options "${3:-HEAD}^{commit}")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir geo control observed
git -C "$geo" archive "$candidate" src tools/compare.zig | tar -x -C geo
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
cp -R control/. observed/
echo "game=$game geonomos=$candidate zig=$(zig version)"
sha256sum control/"$kernels"/rng.zig geo/src/rng.zig
zig test --dep geonomos --dep reference -Mroot=geo/tools/compare.zig \
    -Mgeonomos=geo/src/root.zig -Mreference=control/"$kernels"/rng.zig

# Interpose only in this temporary archive. The observer uses the original
# RNG for each draw and fails immediately on different bits or stream state.
cp "$here/rng-trial.zig" observed/"$kernels"/
for file in observed/"$kernels"/{standalone,world,animals}.zig; do
    grep -q '@import("rng.zig")' "$file"
    sed -i 's/@import("rng.zig")/@import("rng-trial.zig")/g' "$file"
done
build() {
    local name=$1
    shift
    local args=(-Mroot="$name/engine/main.zig")
    if [[ -f $name/src/main.zig ]]; then
        args=(--dep content -Mroot="$name/src/main.zig" -OReleaseSafe -Mcontent="$name/data/root.zig" -OReleaseSafe)
    fi
    zig build-exe -OReleaseSafe --dep park "${args[@]}" "$@" -femit-bin="$name/park"
}
build control -Mpark=control/"$kernels"/standalone.zig &
pid=$!
status=0
build observed --dep geonomos -Mpark=observed/"$kernels"/standalone.zig -Mgeonomos=geo/src/root.zig || status=$?
wait "$pid" || status=$?
if (( status != 0 )); then exit "$status"; fi

for name in control observed; do
    (
        cd "$name"
        mode=()
        if ./park --help | grep -Fq -- '--mode park|sandbox'; then mode=(--mode sandbox); fi
        ./park new 12345 128 "${mode[@]}" --save island >seed
        plan=engine/examples/operations.json
        if [[ -f data/examples/operations.json ]]; then plan=data/examples/operations.json; fi
        ./park commands island "$plan" 3320 --threads 4 --save staffed >opening
        ./park events staffed 169480 --threads 4 --save year >events
        ./park verify year >verified
    )
done
for file in seed island opening staffed events year verified; do
    cmp "control/$file" "observed/$file"
done
cat observed/verified
wc -l observed/events
sha256sum observed/{staffed,events,year}
echo "PASS identical island, opening, events and end-of-year save"
