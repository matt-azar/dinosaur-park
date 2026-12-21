#!/usr/bin/env bash
# Replay the measured dev snapshot with route timing in a disposable source copy.
set -euo pipefail
save=$(realpath "${1:?Pass the Showcase checkpoint}")
dest=$(realpath -m "${2:?Pass a new output directory}")
rev=${3:-b8f60a80}
mkdir "$dest"
git archive "$rev" src data | tar -x -C "$dest"
cd "$dest"
cat >src/measure.zig <<'ZIG'
const std = @import("std");
pub const main = @import("tests/benchmark.zig").main;
pub var trace_io: std.Io = undefined;
pub fn stamp() i96 {
    return std.Io.Timestamp.now(trace_io, .awake).toNanoseconds();
}
ZIG
build_replay() {
    zig build-exe -fno-llvm -O ReleaseFast --cache-dir cache --dep park --dep content \
        -Mroot=src/measure.zig -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig -femit-bin="$1"
}
replay_ticks() {
    "./$1" "$save" --threads 1 --warmup 2 --ticks 1450 >"$2.log" 2>&1
    grep '^DIGEST' "$2.log"
}
build_replay baseline
digest=$(replay_ticks baseline baseline)
python3 - <<'PY'
from pathlib import Path

def insert(file, line, timing):
    path = Path("src", file + ".zig")
    text = path.read_text()
    if text.count(line) != 1:
        raise SystemExit("Check instrumentation point in " + str(path))
    path.write_text(text.replace(line, line + "\n" + timing))

insert("tests/benchmark", "const io = init.io;", '@import("root").trace_io = io;')
insert("game/vehicles/vehicle_route", "var expanded: usize = 0;", """
    const route_start = @import("root").stamp();
    defer std.debug.print("ROUTE tick={d} role={s} from={d} to={d} home={} parking={} expanded={d} budget={d} ns={d}\\n",
        .{ park.world.get().tick, @tagName(e.role), from, to, leg.home, leg.parking != null, expanded, leg.budget, @import("root").stamp() - route_start });
""")
for name, args in [("maintenance", "s: *Simulation"), ("returnHome", "s: *Simulation, a: *Actor")]:
    insert("game/staff/dispatch", "fn " + name + "(" + args + ") !void {", """
    const dispatch_start = @import("root").stamp();
    defer {
        const elapsed = @import("root").stamp() - dispatch_start;
        if (elapsed > 500000) std.debug.print("CALL """ + name + """ tick={d} ns={d}\\n", .{s.time.tick, elapsed});
    }
""")
PY
build_replay traced
for i in 1 2 3; do
    result=$(replay_ticks traced "trace-$i")
    if [[ "$result" != "$digest" ]]; then echo "Replay digest mismatch" >&2; exit 1; fi
    grep -E '^(ROUTE|CALL|DIGEST)' "trace-$i.log"
done
