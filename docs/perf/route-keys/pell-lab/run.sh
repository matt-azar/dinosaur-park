#!/usr/bin/env bash
set -euo pipefail
lab=$(cd "$(dirname "$0")" && pwd)
repo=${DINOPARK_REPO:-$(cd "$lab/../../../.." && pwd)}
# Zig 0.17 must be on PATH (the cloud run used /workspace/.dinopark/.local/bin).
cd "$(mktemp -d)"
echo "Build directory $PWD"
git -C "$repo" archive 4ab3e65 native/src | tar -x
cd native/src
patch -p3 < "$lab/../pell.patch"
cp route.zig base.zig
sed -i 's/const alloc = gd.allocator;/const alloc = std.heap.c_allocator;/; /pub const Map = struct {/a\    masks: [3][]u8,' map.zig
cp "$lab/bench.zig" .
python3 "$lab/variants.py"
for v in base tour mask both prune all; do bash "$lab/build" "$v"; done
python3 "$lab/time.py"
