//! Headless throughput and shared sampling definitions for the SDL benchmark.
const std = @import("std");
const park = @import("park");
const sim = @import("../game/simulation/simulation.zig");
const Simulation = sim.Simulation;
const cfg = @import("../integration/clock.zig");
const format = @import("../saves/format.zig");
const walk = @import("benchmark_walk.zig");
const print = std.debug.print;
const billion = std.time.ns_per_s;

pub fn number(value: anytype) f64 {
    return @floatFromInt(value);
}

pub const Stats = struct {
    mean: f64,
    low1: f64,
    p50: u64,
    p95: u64,
    p99: u64,
    worst: u64,
    spikes: usize,

    // Match the shipping benchmark. Low 1% is the throughput of the
    // slowest group of frames, not the reciprocal of a single percentile.
    pub fn measure(intervals: []u64) Stats {
        std.debug.assert(intervals.len > 0);
        std.mem.sort(u64, intervals, {}, std.sort.asc(u64));
        var total: u64 = 0;
        var spikes: usize = 0;
        for (intervals) |ns| {
            total += ns;
            if (ns > 33 * std.time.ns_per_ms) spikes += 1;
        }
        const n = intervals.len;
        const count = @max(1, n / 100);
        var slow: u64 = 0;
        for (intervals[n - count ..]) |ns| slow += ns;
        return .{
            .mean = number(total) / number(n),
            .low1 = number(count) * billion / number(@max(1, slow)),
            .p50 = intervals[n / 2],
            .p95 = intervals[n * 95 / 100],
            .p99 = intervals[n * 99 / 100],
            .worst = intervals[n - 1],
            .spikes = spikes,
        };
    }
};

pub fn memory() void {
    if (comptime @import("builtin").os.tag == .linux)
        print("MEMORY peak_rss_kib={d}\n", .{std.posix.getrusage(std.posix.rusage.SELF).maxrss});
}

pub fn population(s: *const Simulation, label: []const u8) void {
    const p = if (s.population) |*p| p else return;
    if (s.catalog == null) {
        print("ROWS {s} tick={d} guests={d} dinosaurs={d}\n", .{ label, s.time.tick, p.registry.count(.guest), p.registry.count(.dinosaur) });
        return;
    }
    const c = @import("../game/survival/reserve.zig").census(s);
    const d = c.herbivores + c.carnivores;
    print("LIVE {s} tick={d} guests={d} parties={d} animals={d} dinosaurs={d} livestock={d} staff={d} vehicles={d} views={d} services={d} purchases={d}\n", .{
        label, s.time.tick, s.visits.count(), s.visits.parties.items.len, d + c.livestock, d, c.livestock, p.registry.count(.staff), p.registry.count(.vehicle), s.visits.stats.views, s.visits.stats.services, s.visits.stats.purchases,
    });
}

fn now(io: std.Io) u64 {
    return @intCast(std.Io.Timestamp.now(io, .awake).toNanoseconds());
}

fn positive(text: []const u8, limit: usize) !usize {
    const n = std.fmt.parseInt(usize, text, 10) catch return error.InvalidArguments;
    if (n == 0 or n > limit) return error.InvalidArguments;
    return n;
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len < 2 or std.mem.eql(u8, args[1], "--help")) {
        print("park-ticks SAVE [--threads N] [--warmup TICKS] [--ticks N] [--walk]\n", .{});
        return;
    }
    var threads: usize = 4;
    var warmup: usize = 240;
    var count: usize = 720;
    var walking = false;
    var pos: usize = 2;
    while (pos < args.len) : (pos += 1) {
        const key = args[pos];
        if (std.mem.eql(u8, key, "--walk")) {
            walking = true;
            continue;
        }
        pos += 1;
        if (pos >= args.len) return error.InvalidArguments;
        if (std.mem.eql(u8, key, "--threads")) threads = try positive(args[pos], park.jobs.MOST) else if (std.mem.eql(u8, key, "--warmup")) warmup = try positive(args[pos], 100000) else if (std.mem.eql(u8, key, "--ticks")) count = try positive(args[pos], 100000) else return error.InvalidArguments;
    }
    const a = init.gpa;
    const io = init.io;
    const intervals = try a.alloc(u64, count);
    defer a.free(intervals);
    const load = now(io);
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, args[1], a, .limited(format.max_bytes));
    defer a.free(bytes);
    const input = try format.Capture.parse(bytes);
    defer park.world.shutdown();
    try sim.loadMap(input, a);
    try park.jobs.start(io, threads);
    var s = try Simulation.init(input, a);
    defer s.deinit();
    try s.time.setSpeed(4);
    const loaded = now(io);
    print("LOAD save_ms={d:.3} threads={d} warmup_ticks={d}\n", .{ number(loaded - load) / 1e6, threads, warmup });
    population(&s, "load");
    if (walking) try walk.begin(&s, count);
    for (0..warmup) |_| try s.step();
    const walked = s.owner.walked;
    const tick = s.time.tick;
    population(&s, "start");
    const start = now(io);
    var previous = start;
    for (intervals) |*ns| {
        if (walking) try walk.step(&s, true);
        try s.step();
        const end = now(io);
        ns.* = end - previous;
        previous = end;
    }
    const elapsed = previous - start;
    const steps = s.time.tick - tick;
    if (steps != count or elapsed == 0) return error.SimulationInterrupted;
    const rate = number(steps) * billion / number(elapsed);
    const st = Stats.measure(intervals);
    print("TICKS ticks={d} elapsed_ms={d:.3} ticks_s={d:.2} game_x={d:.2} mean_us={d:.1} p50_us={d} p95_us={d} p99_us={d} worst_us={d} over33ms={d}\n", .{
        steps, number(elapsed) / 1e6, rate, rate / cfg.HZ, st.mean / 1000, st.p50 / 1000, st.p95 / 1000, st.p99 / 1000, st.worst / 1000, st.spikes,
    });
    memory();
    population(&s, "end");
    if (walking) try walk.finish(&s, walked, steps);
    print("DIGEST tick={d} sha256={x}\n", .{ s.time.tick, try s.digest(a) });
}

test "benchmark 1% low averages slowest intervals and counts strict spikes" {
    var data: [200]u64 = @splat(16_000_000);
    data[0] = 57_000_000;
    data[1] = 43_000_000;
    data[2] = 33_000_000;
    const result = Stats.measure(&data);
    try std.testing.expectEqual(43_000_000, result.p99);
    try std.testing.expectEqual(20, result.low1);
    try std.testing.expectEqual(2, result.spikes);
}
