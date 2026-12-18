"""Prepare a disposable dev snapshot for controlled maintenance truck comparisons.

Only the path planner for a maintenance vehicle switches variants. The map, live
driver, collision response, dispatch and simulation are from the same revision.
The old solver is the parent of the initial clearance-cache change.
"""
import argparse
from pathlib import Path
import subprocess

OLD = "0b54e3e4^"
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
    for name, factor in (("double", 2), ("triple", 3)):
        method = "sweepTruck" + name.title()
        coarse = replace(sweep, "move / BODY_STEP", f"move / (BODY_STEP * {factor})")
        extra.append(replace(coarse, "fn sweepAmong(", f"fn {method}("))
        clearance = dest / CLEAR
        file = f"clearance_{name}.zig"
        clearance.with_name(file).write_text(clearance.read_text().replace(".sweepAmong(", f".{method}("))
        route.with_name(f"route_{name}.zig").write_text(
            instrument(replace(current, "vehicle_clearance.zig", file), name))
    kernel.write_text(source[:end] + "\n" + "\n".join(extra) + source[end:])

    (dest / "src/truck_probe.zig").write_text(PROBE)
    (dest / "src/measure.zig").write_text(
        'pub const truck_probe = @import("truck_probe.zig");\n'
        'pub fn main(init: @import("std").process.Init) !void {\n'
        '    truck_probe.init(init);\n    try @import("tests/benchmark.zig").main(init);\n}\n')
    view = dest / "src/view.zig"
    main = "pub fn main(init: std.process.Init) u8 {"
    view.write_text(replace(view.read_text(), main, 'pub const truck_probe = @import("truck_probe.zig");\n'
                            + main + "\n    truck_probe.init(init);"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="new directory outside the checkout")
    parser.add_argument("--revision", default="HEAD")
    args = parser.parse_args()
    commit = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options",
                                      args.revision + "^{commit}"], text=True).strip()
    prepare(args.directory, commit)
    print("Prepared", commit, "in", args.directory)
