#!/usr/bin/env bash
# Exercise both development launchers without an SDK, compiler or display.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
work=$(cd "$work" && pwd)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work"/{bin,game/tools/desktop,game/src/viewer}
cp view "$work/game/"
cp tools/view.sh "$work/game/tools/"
cp tools/desktop/pick_gpu.sh "$work/game/tools/desktop/"
cd "$work/game"
ln -s "$PWD/view" "$work/bin/dinopark-view"
out="$work/test build"

# Report build and launch arguments one per line to catch quoting errors.
printf '%s\n' '#!/bin/sh' 'echo "$HOME/sdk"' > src/viewer/setup.sh
echo 'prepare_starts() { echo "$1"; }' > tools/standalone-starts.sh
cat > "$work/bin/zig" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$HOME/build.args"
EOF
chmod +x src/viewer/setup.sh "$work/bin/zig"
for prefix in "$out" "$out/ReleaseFast" "$out/Debug"; do
    mkdir -p "$prefix/bin"
    printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$0" "$@"' > "$prefix/bin/park-view"
    chmod +x "$prefix/bin/park-view"
done

check_launch() {
    local mode=$1 prefix=$out
    shift
    if [[ $mode != ReleaseSafe ]]; then prefix+="/$mode"; fi
    : > "$work/build.args"
    env -i PATH="$work/bin:$PATH" HOME="$work" DINOPARK_GPU=integrated \
        PARK_BUILD_DIR="$out" PARK_CREDITS=none PARK_MODELS=none "$@" </dev/null > "$work/actual"
    grep -Fxq -- "-Doptimize=$mode" "$work/build.args"
    grep -Fxq -- "$prefix" "$work/build.args"
    diff -u - "$work/actual"
}

check_launch ReleaseSafe ./view <<EOF
$out/bin/park
$out/bin/park-view
EOF
check_launch Debug ./view --debug <<EOF
$out/Debug/bin/park
$out/Debug/bin/park-view
EOF
check_launch Debug dinopark-view 'My Park.save' --debug --mute <<EOF
$out/Debug/bin/park-view
My Park.save
--mute
EOF
if ./view --debug --release-fast --help 2>"$work/error"; then exit 1; fi
grep -q -- '--debug or --release-fast' "$work/error"
check_launch ReleaseFast dinopark-view --release-fast <<EOF
$out/ReleaseFast/bin/park
$out/ReleaseFast/bin/park-view
EOF
check_launch ReleaseFast ./view --benchmark 'My Park.save' --release-fast --quality high <<EOF
$out/ReleaseFast/bin/park-view
--benchmark
My Park.save
--quality
high
EOF
# Updating an older model cache must not trigger a second compiler mode.
touch "$out/models-owner.dp"
cat > tools/models.sh <<'EOF'
#!/bin/sh
echo "$PARK_EXE" > "$HOME/writer"
touch "$1"
EOF
chmod +x tools/models.sh
env -i PATH="$work/bin:$PATH" HOME="$work" DINOPARK_GPU=integrated \
    PARK_BUILD_DIR="$out" PARK_CREDITS=none ./view --debug >/dev/null
grep -Fxq "$out/Debug/bin/park" "$work/writer"
[[ -f $out/models-shelter.dp ]]

cd "$work"
check_launch ReleaseSafe dinopark-view --title <<EOF
$out/bin/park
$out/bin/park-view
--title
EOF
echo 'LAUNCHER PASS'
