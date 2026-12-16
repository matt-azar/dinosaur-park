//! The game's native library: one entry point that registers every class.
//! A new class: a file with a `register()` and a line in `register` below, in
//! alphabetical order, added by the class's owner. Built by native/build.sh;
//! see docs/native.md.
const check = @import("check.zig");
const gd = @import("gdext.zig");
pub const park_host = gd; // Shared kernels use the engine's allocator and packed arrays.
// Only the extension can read the interpolated position from a live Node3D.
pub const guestViewPosition = @import("animal_kernel.zig").AnimalKernel.guestViewPosition;
const world = @import("world.zig");
const jobs = @import("jobs.zig");
const rng = @import("rng.zig");
const rows = @import("rows.zig");

/// `DinoparkNative`: the library's core, as the script sees it (`Sim` and
/// `Native` in scripts/). Its VERSION is the core's (the binding, the world,
/// jobs, rows): each kernel class has its own.
const Core = struct {
    pub const VERSION: i64 = 5;
    unused: u8 = 0, // never zero-sized: the binding allocates @sizeOf(Class)

    pub fn init(_: *Core) void {}
    pub fn deinit(_: *Core) void {}

    /// A new park: the world let go, the tick 0, the run's seed.
    pub fn reset(_: *Core, run_seed: i64) void {
        world.reset();
        world.get().seed = @bitCast(run_seed);
    }
    /// The tick about to run (Sim, before the systems step).
    pub fn beginTick(_: *Core, number: i64) void {
        // A negative tick would wrap the world's counter and the generators.
        check.holds(number >= 0, "a tick number is never negative");
        world.get().tick = @bitCast(number);
    }
    pub fn tick(_: *Core) i64 {
        return @bitCast(world.get().tick);
    }
    pub fn seed(_: *Core) i64 {
        return @bitCast(world.get().seed);
    }
    /// Threads a job may use (Sim.threads): 1 runs every chunk in order on the caller's.
    pub fn setThreads(_: *Core, n: i64) void {
        jobs.threads = @intCast(@max(1, n));
    }
    pub fn threads(_: *Core) i64 {
        return @intCast(jobs.threads);
    }
    /// Rows a chunk of a job (jobs.CHUNK).
    pub fn chunk(_: *Core) i64 {
        return @intCast(jobs.CHUNK);
    }
    /// The `k`th random number in [0, 1) of entity `id` this tick for purpose
    /// `salt`: what a kernel draws (world.random), for a GDScript reference.
    pub fn random(_: *Core, id: i64, salt: i64, k: i64) f64 {
        var r = world.get().random(@bitCast(id), @bitCast(salt));
        var i: i64 = 0;
        while (i < k) : (i += 1) _ = r.next();
        return r.float();
    }
    /// A check of the pieces every kernel leans on, for `--nativetest`: the
    /// allocator, a row table and the chunks of a job. 0 if all is well,
    /// otherwise the number of the step that failed.
    pub fn selfTest(_: *Core) i64 {
        const buf = gd.allocator.alloc(f64, 1000) catch return 1;
        defer gd.allocator.free(buf);
        if (@intFromPtr(buf.ptr) % @alignOf(f64) != 0) return 2;
        const wide = gd.allocator.alignedAlloc(u8, .@"64", 100) catch return 3;
        defer gd.allocator.free(wide);
        if (@intFromPtr(wide.ptr) % 64 != 0) return 4;
        var t: rows.Table = undefined;
        t.init(5);
        defer t.deinit();
        const a = t.add();
        const b = t.add();
        if (a != 0 or b != 1 or t.used != 2) return 5;
        t.row(1).?[3] = 7.5;
        t.remove(0);
        if (t.isLive(0) or !t.isLive(1) or t.row(0) != null) return 6;
        if (t.add() != 0 or t.row(0).?[3] != 0.0 or t.row(1).?[3] != 7.5) return 7;
        var i: usize = 0;
        while (i < 600) : (i += 1) _ = t.add();
        if (t.used != 602 or t.slots != 1024 or t.row(1).?[3] != 7.5) return 8;
        // A job over 1,000 rows: every row once, sums by chunk, on as many
        // threads as the game runs with.
        const Sum = struct {
            seen: [1000]u8 = @splat(0),
            by_chunk: [8]usize = @splat(0),
            fn body(self: *@This(), c: usize, from: usize, to: usize) void {
                for (from..to) |r| {
                    self.seen[r] += 1;
                    self.by_chunk[c] += r;
                }
            }
        };
        var sum: Sum = .{};
        jobs.each(&sum, 1000, Sum.body);
        for (sum.seen) |s| if (s != 1) return 9;
        if (jobs.chunks(1000) != 4 or jobs.chunks(0) != 0 or jobs.chunks(256) != 1 or sum.by_chunk[0] != 255 * 256 / 2) return 10;
        // And on four threads, with a list a chunk merged in row order: the
        // same as in order on one.
        if (probe(50_000, 4) != probe(50_000, 1)) return 15;
        // The same four numbers, the same draw; another id, tick or purpose, another.
        var r1 = rng.at(7, 3, 100, 1);
        var r2 = rng.at(7, 3, 100, 1);
        var r3 = rng.at(7, 4, 100, 1);
        var r4 = rng.at(7, 3, 101, 1);
        var r5 = rng.at(7, 3, 100, 2);
        const x = r1.next();
        if (x != r2.next() or x == r3.next() or x == r4.next() or x == r5.next()) return 11;
        const f = r1.float();
        if (f < 0.0 or f >= 1.0) return 12;
        // Reading an array never copies it: a second handle reads the very
        // same numbers, and only writing through one makes it a copy.
        var one = gd.PackedFloat64Array.init();
        defer one.deinit();
        one.resize(64);
        @memset(one.itemsMut(), 1.5);
        var two = one.share();
        defer two.deinit();
        if (one.items().ptr != two.items().ptr or two.items()[63] != 1.5) return 13;
        two.itemsMut()[0] = 2.5;
        if (one.items().ptr == two.items().ptr or one.items()[0] != 1.5 or two.items()[0] != 2.5) return 14;
        return 0;
    }

    /// A sum of every number in the animals' rows (dinosaurs, then goats and
    /// pigs, live rows in row order): what `--rowsum` adds to a run's TICKS
    /// line, so that runs on different numbers of threads can be compared to
    /// the bit (docs/perf/threads.md).
    pub fn rowsSum(_: *Core) i64 {
        const an = @import("animals.zig");
        const a = &world.get().animals;
        var h: u64 = 1469598103934665603;
        for (0..a.dinos.slots) |i| {
            if (a.d_live[i] == 0) continue;
            for (a.d_all[i * an.DINO_W ..][0..an.DINO_W]) |v| h = (h ^ @as(u64, @bitCast(v))) *% 1099511628211;
        }
        for (0..a.stock.slots) |i| {
            if (a.s_live[i] == 0) continue;
            for (a.s_all[i * an.STOCK_W ..][0..an.STOCK_W]) |v| h = (h ^ @as(u64, @bitCast(v))) *% 1099511628211;
        }
        return @bitCast(h);
    }

    var probe_out: []u64 = &.{};
    var probe_said: jobs.Lists(i32) = .{};
    /// A made-up job over `n` rows on `t` threads: each row's number written
    /// in its slot and every seventh row reported in its chunk's list. Answers
    /// a sum of what came out, the same for any `t` if the jobs keep their rules.
    fn probe(n: usize, t: usize) u64 {
        const keep = jobs.threads;
        jobs.threads = t;
        defer jobs.threads = keep;
        if (probe_out.len < n) {
            if (probe_out.len > 0) gd.allocator.free(probe_out);
            probe_out = gd.allocator.alloc(u64, n) catch return 0;
        }
        const out = probe_out[0..n];
        const Ctx = struct {
            out: []u64,
            said: jobs.Lists(i32) = .{},
            fn body(self: *@This(), c: usize, from: usize, to: usize) void {
                for (from..to) |r| {
                    // About as much work a row as a kernel's (some tens of ns).
                    var x: u64 = @as(u64, r) *% 0x9E3779B97F4A7C15;
                    for (0..24) |_| {
                        x ^= x >> 29;
                        x *%= 0xBF58476D1CE4E5B9;
                    }
                    self.out[r] = x;
                    if (r % 7 == 0) self.said.of(c).push(@intCast(r));
                }
            }
        };
        var ctx: Ctx = .{ .out = out, .said = probe_said };
        defer probe_said = ctx.said;
        ctx.said.ready(n);
        jobs.each(&ctx, n, Ctx.body);
        var all: @import("spatial.zig").List(i32) = .{};
        defer all.deinit();
        ctx.said.merge(&all);
        var h: u64 = 0;
        for (out) |x| h = (h ^ x) *% 1099511628211;
        for (all.slice(), 0..) |r, i| h = (h ^ (@as(u64, @intCast(r)) +% i)) *% 1099511628211;
        return h;
    }
    /// `reps` made-up jobs over `n` rows on `t` threads (the script times the
    /// call: what handing a job to other threads costs). A sum of what came out.
    /// Chunks run by the calling thread and by helpers in jobs handed to other
    /// threads, and how many times helpers were asked of the engine's pool.
    pub fn jobCounts(_: *Core) gd.Vector3 {
        return .{ .x = @floatFromInt(jobs.chunks_caller), .y = @floatFromInt(jobs.chunks_helpers.load(.monotonic)), .z = @floatFromInt(jobs.wakes) };
    }
    pub fn jobProbe(_: *Core, n: i64, reps: i64, t: i64) i64 {
        var h: u64 = 0;
        var i: i64 = 0;
        while (i < reps) : (i += 1) h +%= probe(@intCast(@max(0, n)), @intCast(@max(1, t)));
        return @bitCast(h);
    }

    fn register() void {
        const n = "DinoparkNative";
        gd.registerClass(Core, n);
        gd.registerMethod(Core, n, "reset", reset);
        gd.registerMethod(Core, n, "begin_tick", beginTick);
        gd.registerMethod(Core, n, "tick", tick);
        gd.registerMethod(Core, n, "seed", seed);
        gd.registerMethod(Core, n, "set_threads", setThreads);
        gd.registerMethod(Core, n, "threads", threads);
        gd.registerMethod(Core, n, "chunk", chunk);
        gd.registerMethod(Core, n, "random", random);
        gd.registerMethod(Core, n, "self_test", selfTest);
        gd.registerMethod(Core, n, "job_probe", jobProbe);
        gd.registerMethod(Core, n, "rows_sum", rowsSum);
        gd.registerMethod(Core, n, "job_counts", jobCounts);
    }
};

fn register() void {
    Core.register();
    @import("animal_kernel.zig").AnimalKernel.register();
    @import("draw_kernel.zig").DrawKernel.register();
    @import("guest_kernel.zig").GuestKernel.register();
    @import("map_kernel.zig").MapKernel.register();
    @import("pose_kernel.zig").PoseKernel.register();
    @import("tree_kernel.zig").TreeKernel.register();
}

fn unregister() void {
    jobs.quiet(); // the engine's pool is still up: its groups are let go here, not left for its exit
    world.shutdown();
}

export fn dinopark_native_init(get_proc: gd.c.GDExtensionInterfaceGetProcAddress, library: gd.c.GDExtensionClassLibraryPtr, r_init: [*c]gd.c.GDExtensionInitialization) gd.c.GDExtensionBool {
    return gd.start(get_proc, library, r_init, register, unregister);
}
