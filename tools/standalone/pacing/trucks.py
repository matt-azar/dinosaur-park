"""Prepare a disposable dev snapshot for controlled maintenance truck comparisons.

Only the path planner for a maintenance vehicle switches variants. The map, live
driver, collision response, dispatch and simulation are from the same revision.
The old solver is the parent of the initial clearance-cache change.
"""
import argparse
import os
import re
from pathlib import Path
from statistics import median
import subprocess

OLD = "0b54e3e431f63cba487c865b9fab6eed05b70c99^"
MODES = ("old", "exact", "double", "triple")
ROUTE = "src/game/vehicles/vehicle_route.zig"
CLEAR = "src/game/vehicles/vehicle_clearance.zig"
HEADER = "fn solveAround(a: Allocator, m: *const Map, e: *const entities.Entity, to: i32, path: *walk.Path, leg: Leg) !bool {"
WRAPPER = r"""
    if (e.role != .maintenance) return instrumented(a, m, e, to, path, leg);
    const probe = @import("root").truck_probe;
    probe.expanded = 0;
    const start = probe.now();
    const found = try switch (probe.variant) {
        .old => @import("route_old.zig").instrumented(a, m, e, to, path, leg),
        .exact => instrumented(a, m, e, to, path, leg),
        .double => @import("route_double.zig").instrumented(a, m, e, to, path, leg),
        .triple => @import("route_triple.zig").instrumented(a, m, e, to, path, leg),
    };
    const elapsed = probe.now() - start;
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(std.mem.sliceAsBytes(path.cells.items), &digest, .{});
    const parking: i32 = if (leg.parking) |stops| stops.actor.crew.parking else -1;
    std.debug.print("TRUCK {s} tick={d} ns={d} expanded={d} goal={d} home={} found={} parking={d} cells={d} sha256={x}\n",
        .{ @tagName(probe.variant), park.world.get().tick, elapsed, probe.expanded, to, leg.home,
            found, parking, path.cells.items.len, digest });
    return found;
}
"""
PROBE = """
const std = @import("std");
pub var io: std.Io = undefined;
pub var expanded: usize = 0;
pub var variant: enum { old, exact, double, triple } = .exact;
pub fn init(args: std.process.Init) void {
    io = args.io;
    const name = args.environ_map.get("TRUCK_MODE") orelse "exact";
    variant = std.meta.stringToEnum(@TypeOf(variant), name) orelse @panic("unknown TRUCK_MODE");
}
pub fn now() i96 {
    return std.Io.Timestamp.now(io, .awake).toNanoseconds();
}
"""


def replace(text, needle, value):
    if text.count(needle) != 1:
        raise ValueError(f"Expected exactly one {needle!r}. Check the instrumentation against this revision.")
    return text.replace(needle, value)


def instrument(code, variant):
    if variant == "exact":
        code = replace(code, "const Leg = struct {", "pub const Leg = struct {")
        code = replace(code, HEADER, HEADER + WRAPPER + "\n" + HEADER.replace("solveAround", "instrumented"))
    else:
        begin = code.index("const Leg = struct {")
        end = code.index("};", begin) + 2
        code = code[:begin] + 'const Leg = @import("vehicle_route.zig").Leg;' + code[end:]
        code = replace(code, HEADER, HEADER.replace("fn solveAround", "pub fn instrumented"))
        # Private helpers outside the copied search may still refer to its original name.
        code = code.replace("solveAround(", "instrumented(")
    return replace(code, "var expanded: usize = 0;",
                   'var expanded: usize = 0;\n    defer @import("root").truck_probe.expanded = expanded;')


def prepare(dest, revision):
    dest.mkdir()
    with subprocess.Popen(["git", "archive", revision, "src", "data", "build.zig", "build.zig.zon"],
                          stdout=subprocess.PIPE) as archive:
        subprocess.run(["tar", "-x", "-C", dest], stdin=archive.stdout, check=True)
    if archive.returncode:
        raise SystemExit("Could not extract source snapshot")

    route = dest / ROUTE
    current = route.read_text()
    route.write_text(instrument(current, "exact"))
    old = subprocess.check_output(["git", "show", f"{OLD}:{ROUTE}"], text=True)
    route.with_name("route_old.zig").write_text(instrument(old, "old"))

    # Duplicate just the kernel sweep in the snapshot. The collision step of
    # ordinary driving and other roles stays at BODY_STEP, even in a coarse trial.
    kernel = dest / "src/kernels/map.zig"
    source = kernel.read_text()
    start = source.index("    pub fn sweepAmong(")
    end = source.index("\n    }", start) + len("\n    }")
    sweep = source[start:end]
    extra = []
    clearance = dest / CLEAR
    for name, factor in (("double", 2), ("triple", 3)):
        method = "sweepTruck" + name.title()
        coarse = replace(sweep, "move / BODY_STEP", f"move / (BODY_STEP * {factor})")
        extra.append(replace(coarse, "fn sweepAmong(", f"fn {method}("))
        file = f"clearance_{name}.zig"
        checks, oracle = clearance.read_text().split("fn fullSweep(")
        if checks.count(".sweepAmong(") != 2:
            raise ValueError("Check the turn and straight sweep calls against this revision")
        clearance.with_name(file).write_text(checks.replace(".sweepAmong(", f".{method}(")
                                             + "fn fullSweep(" + oracle)
        route.with_name(f"route_{name}.zig").write_text(
            instrument(replace(current, "vehicle_clearance.zig", file), name))
    kernel.write_text(source[:end] + "\n" + "\n".join(extra) + source[end:])

    # The matrix uses the unsplit, unmodified kernel sweep as its reference.
    clearance.write_text(replace(clearance.read_text(), "fn fullSweep(", "pub fn fullSweep("))
    matrix = Path(__file__).with_name("truck_clearance.zig")
    (dest / "src/truck_clearance.zig").write_text(matrix.read_text())
    (dest / "src/truck_probe.zig").write_text(PROBE)
    (dest / "src/measure.zig").write_text(
        'pub const truck_probe = @import("truck_probe.zig");\n'
        'pub fn main(init: @import("std").process.Init) !void {\n'
        '    truck_probe.init(init);\n    try @import("tests/benchmark.zig").main(init);\n}\n')
    main = "pub fn main(init: std.process.Init) u8 {"
    for name in ("view.zig", "main.zig"):
        entry = dest / "src" / name
        entry.write_text(replace(entry.read_text(), main, 'pub const truck_probe = @import("truck_probe.zig");\n'
                                 + main + "\n    truck_probe.init(init);"))


def replay(dest, exe, save):
    # Each solver runs once in each position and follows every other solver once.
    orders = ((0, 1, 3, 2), (1, 2, 0, 3), (2, 3, 1, 0), (3, 0, 2, 1))
    dest.mkdir()
    for i, order in enumerate(orders + orders[::-1], 1):
        for index in order:
            mode = MODES[index]
            with (dest / f"{i:02}-{mode}.log").open("x") as log:
                subprocess.run([exe, save, "--threads", "1", "--warmup", "2", "--ticks", "1450"],
                               env=dict(os.environ, TRUCK_MODE=mode), stdout=log,
                               stderr=subprocess.STDOUT, check=True)


def check(dest):
    reference = None
    samples = {mode: [] for mode in MODES}
    for path in sorted(dest.glob("*.log")):
        events, times, digests = [], [], []
        mode = None
        for line in path.read_text().splitlines():
            if line.startswith("DIGEST "):
                if not re.fullmatch(r"DIGEST tick=\d+ sha256=[0-9a-f]{64}", line):
                    raise ValueError(f"Invalid digest in {path}")
                digests.append(line)
            if line.startswith("TRUCK "):
                _, variant, *pairs = line.split()
                if variant not in MODES or (mode is not None and mode != variant):
                    raise ValueError(f"Mixed solver modes in {path}")
                mode = variant
                fields = dict(pair.split("=", 1) for pair in pairs)
                times.append(int(fields.pop("ns")) / 1e6)
                if (fields.keys() != {"tick", "expanded", "goal", "home", "found", "parking", "cells", "sha256"}
                        or not re.fullmatch("[0-9a-f]{64}", fields["sha256"])):
                    raise ValueError(f"Missing or invalid route data in {path}")
                events.append(fields)
        if not events or len(digests) != 1 or min(times) <= 0:
            raise ValueError(f"Missing truck searches, times or final digest in {path}")
        if reference is None:
            reference = events, digests
        if reference != (events, digests):
            raise ValueError(f"Route, parking, expansion count or replay digest changed in {path}")
        samples[mode].append(times)
    if not samples["old"] or len({len(s) for s in samples.values()}) != 1:
        raise ValueError("Expected equal numbers of old, exact, double and triple replays")
    print("Matching replays per mode", len(samples["old"]), reference[1][0])
    print("Median search time in ms")
    print("tick leg expanded", *MODES)
    for i, event in enumerate(reference[0]):
        leg = "homebound" if event["home"] == "true" else "outbound"
        print(event["tick"], leg, event["expanded"],
              *(f"{median(row[i] for row in runs):.3f}" for runs in samples.values()))
    print("Median sum per replay", *(f"{median(map(sum, runs)):.3f}" for runs in samples.values()))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="snapshot or replay log directory")
    actions = parser.add_mutually_exclusive_group()
    actions.add_argument("--revision", help="extract this revision into a new directory (default HEAD)")
    actions.add_argument("--replay", nargs=2, metavar=("EXE", "SAVE"), help="run 8 replays per mode and check the logs")
    actions.add_argument("--check", action="store_true", help="verify and summarize existing replay logs")
    args = parser.parse_args()
    if args.replay or args.check:
        if args.replay:
            replay(args.directory, *args.replay)
        check(args.directory)
    else:
        commit = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options",
                                          (args.revision or "HEAD") + "^{commit}"], text=True).strip()
        prepare(args.directory, commit)
        print("Prepared", commit, "in", args.directory)
