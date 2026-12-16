//! Headless Dinosaur Park. Each invocation owns a single park from load to shutdown.
const std = @import("std");
const park = @import("park");
const format = @import("format.zig");
const world = @import("world.zig");
const routes = @import("routes.zig");
const guests = @import("guests.zig");
const clock = @import("clock.zig");

const usage =
    \\park verify FILE
    \\park ground FILE X_METERS Z_METERS
    \\park route FILE dinosaur|vehicle|bus FROM_CELL TO_CELL [WEIGHT]
    \\park run FILE TICKS
    \\park pace FILE FPS SECONDS SPEED
    \\
;
const Command = enum { verify, ground, route, run, pace };

fn int(comptime T: type, str: []const u8) !T {
    return std.fmt.parseInt(T, str, 10) catch error.InvalidArguments;
}

fn coord(str: []const u8) !f64 {
    const v = std.fmt.parseFloat(f64, str) catch return error.InvalidArguments;
    if (!std.math.isFinite(v) or @abs(v) > 1e9) return error.InvalidArguments;
    return v;
}

fn simulate(capture: format.Capture, cmd: Command, args: []const [:0]const u8, alloc: std.mem.Allocator, out: *std.Io.Writer) !void {
    var batch = try guests.GuestBatch.init(capture.guests);
    defer batch.deinit();
    if (batch.version != @as(f64, @floatFromInt(capture.graph_version))) return error.InvalidGraphVersion;
    var time: clock.Clock = .{ .tick = capture.tick };
    const exact = cmd == .run;
    const fps = if (exact) 1 else try int(u32, args[0]);
    if (fps == 0 or fps > 1000) return error.InvalidArguments;
    const count = if (exact) try int(u32, args[0]) else @as(u64, fps) * try int(u32, args[1]);
    if (!exact) try time.setSpeed(try int(u8, args[2]));
    var previous: u64 = 0;
    for (0..count) |i| {
        var due: u8 = 1;
        if (!exact) {
            // Cumulative frame times preserve the fractional nanoseconds.
            const now: u64 = @intCast((@as(u128, i + 1) * std.time.ns_per_s + fps - 1) / fps);
            due = try time.frame(now - previous);
            previous = now;
        }
        for (0..due) |_| {
            park.world.get().tick = try time.step();
            batch.step(clock.TICK);
        }
    }
    var state = std.Io.Writer.Allocating.init(alloc);
    defer state.deinit();
    try batch.writeState(&state.writer);
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(state.written(), &digest, .{});
    try out.print("RUN tick={d} steps={d} phase={d} guests={d} sha256={x}\n", .{
        time.tick, time.tick - capture.tick, time.phase, batch.kernel.table.used, &digest,
    });
}

fn run(init: std.process.Init, out: *std.Io.Writer) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len == 2 and std.mem.eql(u8, args[1], "--help")) return out.writeAll(usage);
    if (args.len < 3) return error.InvalidArguments;
    const cmd = std.meta.stringToEnum(Command, args[1]) orelse return error.InvalidArguments;
    const rest = args[3..];
    const length_ok = switch (cmd) {
        .verify => rest.len == 0,
        .ground => rest.len == 2,
        .route => rest.len == 3 or rest.len == 4,
        .run => rest.len == 1,
        .pace => rest.len == 3,
    };
    if (!length_ok) return error.InvalidArguments;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[2], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    const capture = try format.Capture.parse(bytes);
    const simulation = park.world.get();
    defer park.world.shutdown();
    simulation.seed = capture.seed;
    simulation.tick = capture.tick;
    const m = &simulation.map;
    try world.load(m, capture.map, init.gpa);
    switch (cmd) {
        .ground => {
            const x = try coord(rest[0]);
            const z = try coord(rest[1]);
            try out.print("GROUND x={d} z={d} terrain={d} walking={d} road={d} water={d}\n", .{
                x, z, m.heightAt(x, z), m.groundY(x, z), m.roadY(x, z), m.water_level,
            });
        },
        .route => {
            const kind = std.meta.stringToEnum(park.route.Kind, rest[0]) orelse return error.InvalidArguments;
            const weight = if (rest.len == 4) try int(u32, rest[3]) else 1;
            var search: routes.Search = .{};
            defer search.deinit();
            const path = try search.find(m, kind, try int(i64, rest[1]), try int(i64, rest[2]), weight);
            try out.print("ROUTE cells={d} expanded={d}", .{ path.len, search.expanded() });
            for (path) |id| try out.print(" {d}", .{id});
            try out.writeByte('\n');
        },
        .verify => {
            try routes.verify(m, capture.routes, init.gpa);
            const g = try guests.verify(capture.guests, capture.graph_version);
            try out.print("PASS map={d} routes={d} ticks={d} guests={d} vehicles={d} moved={d} followers={d} separated={d} waypoints={d} needs={d} events={d} bit_differences={d}\n", .{
                m.n,      std.mem.readInt(u32, capture.routes[0..4], .little), g.ticks,     g.rows,     g.vehicles,
                g.moved,  g.followers,                                         g.separated, g.advanced, g.needs,
                g.events, g.bit_differences,
            });
        },
        .run, .pace => try simulate(capture, cmd, rest, init.gpa, out),
    }
}

pub fn main(init: std.process.Init) u8 {
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    run(init, &stdout.interface) catch |err| {
        if (err == error.InvalidArguments) {
            std.debug.print("{s}", .{usage});
        } else {
            std.debug.print("park: {s}\n", .{@errorName(err)});
        }
        return 1;
    };
    stdout.interface.flush() catch return 1;
    return 0;
}

test {
    _ = format;
    _ = world;
    _ = routes;
    _ = guests;
    _ = @import("clock_test.zig");
}
