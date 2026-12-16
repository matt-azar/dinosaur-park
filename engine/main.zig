//! Headless Dinosaur Park. A process owns one park from load to shutdown.
const std = @import("std");
const park = @import("park");
const format = @import("format.zig");
const routes = @import("routes.zig");
const guests = @import("guests.zig");
const dinos = @import("dinos.zig");
const entities = @import("entities.zig");
const sim = @import("simulation.zig");
const Simulation = sim.Simulation;
const Writer = std.Io.Writer;

const usage =
    \\park verify FILE
    \\park ground FILE X_METERS Z_METERS
    \\park route FILE dinosaur|vehicle|bus FROM_CELL TO_CELL [WEIGHT]
    \\park run FILE TICKS [--save NEW_FILE]
    \\park pace FILE FPS SECONDS SPEED [--save NEW_FILE]
    \\park inspect FILE [guest|dinosaur|staff|vehicle SLOT]
    \\park remove FILE KIND SLOT GENERATION --save NEW_FILE
    \\Options after arguments: --threads N, --stats
    \\
;
const Command = enum { verify, ground, route, run, pace, inspect, remove };
const Args = []const [:0]const u8;
const Options = struct {
    args: Args,
    dest: ?[]const u8 = null,
    threads: usize = 1,
    stats: bool = false,
};

fn int(comptime T: type, str: []const u8) !T {
    return std.fmt.parseInt(T, str, 10) catch error.InvalidArguments;
}

fn coord(str: []const u8) !f64 {
    const v = std.fmt.parseFloat(f64, str) catch return error.InvalidArguments;
    if (!std.math.isFinite(v) or @abs(v) > 1e9) return error.InvalidArguments;
    return v;
}

fn options(cmd: Command, args: Args) !Options {
    var pos: usize = 0;
    while (pos < args.len and !std.mem.startsWith(u8, args[pos], "--")) pos += 1;
    const valid = switch (cmd) {
        .verify => pos == 0,
        .ground => pos == 2,
        .route => pos == 3 or pos == 4,
        .run => pos == 1,
        .pace, .remove => pos == 3,
        .inspect => pos == 0 or pos == 2,
    };
    if (!valid) return error.InvalidArguments;
    var opts = Options{ .args = args[0..pos] };
    var threads_set = false;
    while (pos < args.len) {
        const name = args[pos];
        pos += 1;
        if (std.mem.eql(u8, name, "--stats") and !opts.stats) {
            opts.stats = true;
            continue;
        }
        if (pos >= args.len or args[pos].len == 0 or std.mem.startsWith(u8, args[pos], "--")) return error.InvalidArguments;
        if (std.mem.eql(u8, name, "--threads") and !threads_set) {
            opts.threads = try int(usize, args[pos]);
            if (opts.threads == 0 or opts.threads > park.jobs.MOST) return error.InvalidThreadCount;
            threads_set = true;
        } else if (std.mem.eql(u8, name, "--save") and opts.dest == null and (cmd == .run or cmd == .pace or cmd == .remove)) {
            opts.dest = args[pos];
        } else return error.InvalidArguments;
        pos += 1;
    }
    if (cmd == .remove and opts.dest == null) return error.InvalidArguments;
    return opts;
}

fn advance(s: *Simulation, cmd: Command, args: Args) !void {
    if (cmd == .run) {
        for (0..try int(u32, args[0])) |_| try s.step();
        return;
    }
    const fps = try int(u32, args[0]);
    if (fps == 0 or fps > 1000) return error.InvalidArguments;
    const frames = @as(u64, fps) * try int(u32, args[1]);
    try s.time.setSpeed(try int(u8, args[2]));
    var previous: u64 = 0;
    for (0..frames) |i| {
        // Differences of cumulative timestamps avoid rounding every frame up.
        const now: u64 = @intCast((@as(u128, i + 1) * std.time.ns_per_s + fps - 1) / fps);
        try s.frame(now - previous);
        previous = now;
    }
}

fn report(s: *Simulation, out: *Writer, alloc: std.mem.Allocator) !void {
    try out.print("RUN tick={d} steps={d} phase={d} guests={d}", .{
        s.time.tick, s.time.tick - s.input.tick, s.time.phase, s.visitors.kernel.table.used,
    });
    if (s.population) |*p| try out.print(" dinosaurs={d} staff={d} vehicles={d} livestock={d}", .{
        p.registry.count(.dinosaur), p.registry.count(.staff), p.registry.count(.vehicle), p.herd.kernel.stock.used,
    });
    try out.print(" sha256={x}\n", .{try s.digest(alloc)});
}

fn verify(input: format.Capture, out: *Writer, alloc: std.mem.Allocator) !void {
    const m = &park.world.get().map;
    try routes.verify(m, input.routes, alloc);
    const g = try guests.verify(input.guests, input.graph_version);
    if (input.kind == .capture) {
        const a = try dinos.verify(input.dinos, input.tick);
        var s = try Simulation.init(input, alloc);
        defer s.deinit();
        const r = &s.population.?.registry;
        try out.print("HERD dinosaurs={d} feeders={d} moved={d} due={d} events={d} turns={d} bit_differences={d}\n", .{
            a.rows, a.feeders, a.moved, a.due, a.events, a.turning, a.bit_differences,
        });
        try out.print("WORLD staff={d} vehicles={d} scenery={d}\n", .{ r.count(.staff), r.count(.vehicle), s.scenery.rows.len });
    }
    try out.print("PASS map={d} routes={d} ticks={d} guests={d} vehicles={d} moved={d} followers={d} separated={d} waypoints={d} needs={d} events={d} bit_differences={d}\n", .{
        m.n, std.mem.readInt(u32, input.routes[0..4], .little), g.ticks, g.rows, g.vehicles, g.moved, g.followers, g.separated, g.advanced, g.needs, g.events, g.bit_differences,
    });
}

fn resident(s: *Simulation, cmd: Command, args: Args, out: *Writer) !void {
    const p = if (s.population) |*p| p else return error.CaptureRequired;
    const reg = &p.registry;
    const kind = std.meta.stringToEnum(entities.Kind, args[0]) orelse return error.InvalidArguments;
    const h = reg.handle(kind, try int(u32, args[1])) orelse return error.NoSuchEntity;
    if (cmd == .remove) {
        if (h.generation != try int(u32, args[2]) or !try p.remove(&s.visitors, h)) return error.StaleHandle;
        return;
    }
    const e = reg.get(h).?;
    try out.print("ENTITY kind={s} slot={d} generation={d} number={d} role={s} x={d} y={d} z={d} vx={d} vz={d} visible={}\n", .{
        @tagName(h.kind), h.index, h.generation, e.number, @tagName(e.role), e.x, e.y, e.z, e.vx, e.vz, e.visible,
    });
}

fn run(init: std.process.Init, out: *Writer) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len == 2 and std.mem.eql(u8, args[1], "--help")) return out.writeAll(usage);
    if (args.len < 3) return error.InvalidArguments;
    const cmd = std.meta.stringToEnum(Command, args[1]) orelse return error.InvalidArguments;
    const opts = try options(cmd, args[3..]);
    const rest = opts.args;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[2], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    const input = try format.Capture.parse(bytes);
    if (input.kind == .legacy and opts.dest != null) return error.CaptureRequired;
    defer park.world.shutdown();
    try sim.loadMap(input, init.gpa);
    try park.jobs.start(init.io, opts.threads);
    const m = &park.world.get().map;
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
        .verify, .run, .pace, .inspect, .remove => {
            if (cmd == .verify and input.kind != .save) {
                try verify(input, out, init.gpa);
            } else {
                var s = try Simulation.init(input, init.gpa);
                defer s.deinit();
                switch (cmd) {
                    .run, .pace => try advance(&s, cmd, rest),
                    .inspect, .remove => if (rest.len != 0) try resident(&s, cmd, rest, out),
                    .verify => {
                        const again = try s.checkpoint(init.gpa);
                        defer init.gpa.free(again);
                        if (!std.mem.eql(u8, bytes, again)) return error.CheckpointMismatch;
                        try out.writeAll("PASS checkpoint round trip\n");
                    },
                    else => unreachable,
                }
                if (opts.dest) |path| try s.saveTo(init.gpa, init.io, path);
                if (cmd == .inspect) try out.print("PARK source={s} cells={d} seed={d} speed={d} paused={} scenery={d}\n", .{
                    @tagName(input.kind), m.n, input.seed, s.time.speed, s.time.paused, s.scenery.rows.len,
                });
                try report(&s, out, init.gpa);
                if (opts.stats) {
                    const a = &s.dinosaur_stats;
                    try out.print("ACTIVITY guest_routes={d} decisions={d} dinosaur_routes={d} meals={d} meat_meals={d} hunts={d} kills={d} releases={d} drinks={d} rests={d} blocked={d} deaths={d}\n", .{
                        s.guest_routes, a.decisions, a.routes, a.meals, a.meat_meals, a.hunts, a.kills, a.releases, a.drinks, a.rests, a.blocked, a.deaths,
                    });
                }
            }
        },
    }
    if (opts.stats) try out.print("JOBS threads={d} caller_chunks={d} worker_chunks={d}\n", .{
        park.jobs.threads, park.jobs.chunks_caller, park.jobs.chunks_helpers.load(.monotonic),
    });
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
    _ = @import("world.zig");
    _ = routes;
    _ = guests;
    _ = dinos;
    _ = entities;
    _ = @import("population.zig");
    _ = @import("guest_routes.zig");
    _ = @import("behavior.zig");
    _ = @import("save.zig");
    _ = @import("view_test.zig");
    _ = @import("clock_test.zig");
}
