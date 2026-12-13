//! The game's native library: one entry point that registers every class.
//! A new class: a file with a `register()` and a line in `register` below, in
//! alphabetical order, added by the class's owner. Built by native/build.sh;
//! see docs/native.md.
const gd = @import("gdext.zig");
const world = @import("world.zig");
const jobs = @import("jobs.zig");
const rng = @import("rng.zig");
const rows = @import("rows.zig");

/// `DinoparkNative`: the library's core, as the script sees it (`Sim` and
/// `Native` in scripts/). Its VERSION is the core's (the binding, the world,
/// jobs, rows): each kernel class has its own.
const Core = struct {
    pub const VERSION: i64 = 4;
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
        // A job over 1,000 rows: every row once, chunks in order, sums by chunk.
        const Sum = struct {
            seen: [1000]u8 = @splat(0),
            by_chunk: [8]usize = @splat(0),
            last: usize = 0,
            ordered: bool = true,
            fn body(self: *@This(), c: usize, from: usize, to: usize) void {
                if (c < self.last) self.ordered = false;
                self.last = c;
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
    }
};

fn register() void {
    Core.register();
    @import("animal_kernel.zig").AnimalKernel.register();
    @import("draw_kernel.zig").DrawKernel.register();
    @import("guest_kernel.zig").GuestKernel.register();
    @import("map_kernel.zig").MapKernel.register();
    @import("tree_kernel.zig").TreeKernel.register();
}

fn unregister() void {
    world.shutdown();
}

export fn dinopark_native_init(get_proc: gd.c.GDExtensionInterfaceGetProcAddress, library: gd.c.GDExtensionClassLibraryPtr, r_init: [*c]gd.c.GDExtensionInitialization) gd.c.GDExtensionBool {
    return gd.start(get_proc, library, r_init, register, unregister);
}
