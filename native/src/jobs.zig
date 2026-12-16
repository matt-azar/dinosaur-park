//! Jobs: a kernel's loop over rows, split into chunks that may run on several
//! threads (docs/perf-overhaul-plan.md, contract 4 "Threads"; docs/perf/threads.md).
//!
//! The rules a body must keep, so that the same rows come out with one thread
//! or many:
//!  - a chunk writes only its own rows, or its own slice of an output;
//!  - it reads another row only if no chunk of the same job writes that row
//!    (another kind's rows, rows written by an earlier job, the spatial index
//!    as of the tick's start, a copy the caller made before the job, as
//!    `dinoMove` does of where the dinosaurs stand), never another row of its
//!    own job;
//!  - anything shared (a kill, a purchase, two rows meeting, an answer for the
//!    script) goes to a list of the chunk's own (`Lists`, indexed by the
//!    chunk number) and is merged by the caller afterward, chunk by chunk, so
//!    in row order; or to a slot a row, read in row order afterward;
//!  - random numbers come from `rng.at(seed, id, tick, salt)` (world.random);
//!  - nothing of the engine's is touched but its allocator (`gd.allocator`),
//!    which any thread may use.
//!
//! How it runs. With `threads` 1 (also `--deterministic` and the browser),
//! or a job of a single chunk, the chunks run in order on the calling thread.
//! Otherwise the job goes in one slot (`Slot`). In standalone executables,
//! `start` creates persistent Zig threads. Each active participant gets one
//! chunk, then takes more until none remain. Each helper signals completion
//! before the caller releases the context and can post another job.
//!
//! In the extension the helpers run on the engine's
//! own thread pool (`WorkerThreadPool`, through
//! `worker_thread_pool_add_native_group_task`). They and the caller all take
//! chunks one at a time until none is left. The caller returns as soon
//! as every chunk is done: it never waits for a helper to wake. A helper that
//! finds nothing to do looks again for a short while (`IDLE_SPINS`), so the
//! jobs of one tick, which follow each other closely, find helpers awake, and
//! then ends. The pool's groups are let go later (`reap`), once they are done.
//! Which thread runs which chunk varies from run to run; what a chunk writes
//! does not, so neither does the result.
//!
//! Why the engine's pool and not threads of our own (2026-12-13, workstream H):
//! a thread started by Zig's `std.Thread` in a library without libc sets up
//! its thread-local block from the executable's start code, which a shared
//! library never runs, and glibc's own code (the engine's allocator among it)
//! cannot run on such a thread. The engine's threads are the platform's own,
//! already started, already as many as the machine has. So the library starts
//! no threads at all.
//!
//! A body must not call `each` itself: a job started from inside a job runs in
//! order on the thread that asks.
const std = @import("std");
const builtin = @import("builtin");
const check = @import("check.zig");
const storage = @import("storage.zig");
const gd = storage.host;
const List = @import("spatial.zig").List;

/// Rows a chunk. Fixed, so the chunks (and their lists) do not depend on the
/// number of threads.
pub const CHUNK: usize = 256;

/// Threads a job may use, the calling one included (Sim.threads). 1: on the
/// calling thread, in order.
pub var threads: usize = 1;

/// Never more than this many threads a job, whatever is asked.
pub const MOST: usize = 64;

/// How many chunks `n` rows make.
pub inline fn chunks(n: usize) usize {
    return (n + CHUNK - 1) / CHUNK;
}

/// Whether this build can hand work to other threads at all (not the browser's).
const can_thread = !builtin.single_threaded and !builtin.target.cpu.arch.isWasm();

/// Runs `body(ctx, chunk, from, to)` for every chunk of rows [0, n), and
/// returns when all are done. `ctx` is a pointer.
pub fn each(ctx: anytype, n: usize, comptime body: fn (@TypeOf(ctx), usize, usize, usize) void) void {
    if (comptime !can_thread) return inOrder(ctx, n, body);
    const total = chunks(n);
    const available = if (storage.is_godot) MOST else Workers.started + 1;
    const helpers = @min(threads, available, total) -| 1;
    if (in_job) return inOrder(ctx, n, body);
    in_job = true;
    defer in_job = false;
    if (helpers == 0) return inOrder(ctx, n, body);
    if (comptime storage.is_godot) {
        if (!Pool.ready()) return inOrder(ctx, n, body);
        Pool.reap(false);
    }
    const Erased = struct {
        fn run(p: usize, c: usize, from: usize, to: usize) void {
            body(@ptrFromInt(p), c, from, to);
        }
    };
    const reserved = if (storage.is_godot) 0 else helpers + 1;
    Slot.post(&Erased.run, @intFromPtr(ctx), n, total, reserved);
    if (comptime storage.is_godot) {
        Pool.wake(helpers);
        chunks_caller +%= Slot.work();
        Slot.finish(total);
    } else {
        Workers.dispatch(helpers);
    }
    jobs_run +%= 1;
}

/// Every chunk in order on the calling thread: what one thread does, and the
/// reference the many-thread runs are held to.
pub fn inOrder(ctx: anytype, n: usize, comptime body: fn (@TypeOf(ctx), usize, usize, usize) void) void {
    var chunk: usize = 0;
    var from: usize = 0;
    while (from < n) : (chunk += 1) {
        const to = @min(n, from + CHUNK);
        check.holds(from < to and to <= n, "a job chunk stays inside its rows");
        body(ctx, chunk, from, to);
        from = to;
    }
}

/// Jobs handed to other threads since the library was loaded (for tests).
pub var jobs_run: u64 = 0;
/// Chunks of those jobs run by the calling thread and by helpers, and how
/// many times helpers were asked of the pool (for tests and docs/perf/threads.md).
pub var chunks_caller: usize = 0;
pub var chunks_helpers: std.atomic.Value(usize) = .init(0);
pub var wakes: usize = 0;
/// The caller sets this before waking helpers. A nested job runs in order.
var in_job = false;

/// The job under way: the one place helpers look for work. `state` packs the
/// job's number (high 32 bits) and its next chunk (low 32); `LOCKED` in the
/// low half while a new job is being put in. A helper reads the job's
/// function, context and size, then claims a chunk by moving `state` on from
/// exactly what it read: if a new job came in meanwhile, the claim fails and
/// it reads again. So a chunk always runs with its own job's function.
const Slot = struct {
    const LOCKED: u64 = 0xFFFF_FFFF;
    // Each on a cache line of its own: claims and counts do not slow the
    // reads of the job, nor each other.
    var state: std.atomic.Value(u64) align(64) = .init(LOCKED);
    var run: std.atomic.Value(usize) align(64) = .init(0);
    var ctx: std.atomic.Value(usize) = .init(0);
    var rows: std.atomic.Value(usize) = .init(0);
    var total: std.atomic.Value(usize) = .init(0);
    var done: std.atomic.Value(usize) align(64) = .init(0);
    var number: u64 align(64) = 0; // the job's number (main thread only)

    /// A new job (main thread, the last one finished).
    fn post(f: *const fn (usize, usize, usize, usize) void, c: usize, n: usize, t: usize, reserved: usize) void {
        state.store((number << 32) | LOCKED, .seq_cst);
        run.store(@intFromPtr(f), .release);
        ctx.store(c, .release);
        rows.store(n, .release);
        total.store(t, .release);
        done.store(0, .release);
        number = (number + 1) & 0xFFFF_FFFF;
        state.store((number << 32) | reserved, .seq_cst);
    }
    /// Standalone workers each have a first chunk reserved at post time.
    /// The caller handles chunk zero even if all helpers wake first.
    fn assigned(first: usize) usize {
        const f: *const fn (usize, usize, usize, usize) void = @ptrFromInt(run.load(.acquire));
        execute(f, ctx.load(.acquire), rows.load(.acquire), first);
        return 1 + work();
    }
    inline fn execute(f: *const fn (usize, usize, usize, usize) void, c: usize, n: usize, chunk: usize) void {
        const from = chunk * CHUNK;
        const to = @min(n, from + CHUNK);
        check.holds(from < to and to <= n, "a job chunk stays inside its rows");
        f(c, chunk, from, to);
        if (storage.is_godot) _ = done.fetchAdd(1, .acq_rel);
    }
    /// Takes and runs chunks of whatever job is in the slot until none is
    /// left. How many it ran.
    fn work() usize {
        var ran: usize = 0;
        while (true) {
            const s = state.load(.seq_cst);
            const next = s & LOCKED;
            if (next == LOCKED) return ran;
            const t = total.load(.acquire);
            if (next >= t) return ran;
            const f: *const fn (usize, usize, usize, usize) void = @ptrFromInt(run.load(.acquire));
            const c = ctx.load(.acquire);
            const n = rows.load(.acquire);
            if (state.cmpxchgWeak(s, s + 1, .seq_cst, .monotonic) != null) continue;
            execute(f, c, n, @intCast(next));
            ran += 1;
        }
    }
    /// Main thread: waits for the chunks still running on helpers.
    fn finish(t: usize) void {
        while (done.load(.acquire) < t) std.atomic.spinLoopHint();
    }
};

/// A list a chunk, for what a job's rows report: each chunk pushes to its own
/// (`of(chunk)`), and `merge` puts them one after another in chunk order,
/// which is row order, as one thread would have pushed them.
pub fn Lists(comptime T: type) type {
    return struct {
        /// A cache line each, so that two chunks pushing at once never
        /// share one.
        const Part = struct { l: List(T) align(64) = .{} };
        parts: []Part = &.{},
        const Self = @This();

        /// Room for the chunks of `n` rows, every list empty. Before the job,
        /// on the calling thread.
        pub fn ready(self: *Self, n: usize) void {
            const need = chunks(n);
            if (self.parts.len < need) {
                const more = gd.allocator.alloc(Part, @max(need, 8)) catch return;
                @memcpy(more[0..self.parts.len], self.parts);
                for (more[self.parts.len..]) |*p| p.* = .{};
                if (self.parts.len > 0) gd.allocator.free(self.parts);
                self.parts = more;
            }
            for (self.parts) |*p| p.l.clear();
        }
        /// The list of chunk `c` (from inside the job: only chunk `c`'s body).
        pub inline fn of(self: *Self, c: usize) *List(T) {
            check.holds(c < self.parts.len, "a job list is indexed by its own chunk");
            return &self.parts[c].l;
        }
        /// `into` emptied and given every chunk's list, in chunk order.
        pub fn merge(self: *Self, into: *List(T)) void {
            into.clear();
            var n: usize = 0;
            for (self.parts) |*p| n += p.l.len;
            into.reserve(n);
            for (self.parts) |*p| {
                for (p.l.slice()) |v| into.push(v);
            }
        }
        pub fn deinit(self: *Self) void {
            for (self.parts) |*p| p.l.deinit();
            if (self.parts.len > 0) gd.allocator.free(self.parts);
            self.* = .{};
        }
    };
}

/// Configure the standalone pool on the main thread, after a world reset.
/// The count includes the caller. The io must outlive the pool. halt(),
/// quiet() and world shutdown all join every worker and restore serial mode.
pub fn start(io: std.Io, count: usize) !void {
    if (count == 0 or count > MOST) return error.InvalidThreadCount;
    if (comptime storage.is_godot or !can_thread) {
        if (count != 1) return error.ThreadsUnavailable;
        return;
    }
    if (in_job) return error.JobInProgress;
    try Workers.configure(io, count, Workers.spawn);
}

/// One caller, one job at a time. Each worker has its own wakeup permit so
/// a fast worker cannot consume a second worker's assignment. All completion
/// permits are collected before changing the slot, pool or stop flag.
const Workers = struct {
    var io: std.Io = undefined;
    var started: usize = 0;
    var handles: [MOST - 1]std.Thread = undefined;
    var wake: [MOST - 1]std.Io.Semaphore = @splat(.{});
    var finished: std.Io.Semaphore = .{};
    var stopping = false;

    fn spawn(i: usize) std.Thread.SpawnError!std.Thread {
        return std.Thread.spawn(.{}, worker, .{i});
    }

    fn configure(input: std.Io, count: usize, comptime launch: anytype) !void {
        stop();
        errdefer stop();
        io = input;
        while (started < count - 1) : (started += 1)
            handles[started] = try launch(started);
        threads = count;
    }

    fn worker(i: usize) void {
        while (true) {
            wake[i].waitUncancelable(io);
            if (stopping) return;
            _ = chunks_helpers.fetchAdd(Slot.assigned(i + 1), .monotonic);
            finished.post(io);
        }
    }

    fn dispatch(helpers: usize) void {
        wakes +%= 1;
        for (wake[0..helpers]) |*sem| sem.post(io);
        chunks_caller +%= Slot.assigned(0);
        for (0..helpers) |_| finished.waitUncancelable(io);
    }

    fn stop() void {
        check.holds(!in_job, "cannot stop the pool inside a job");
        stopping = true;
        for (wake[0..started]) |*sem| sem.post(io);
        for (handles[0..started]) |thread| thread.join();
        stopping = false;
        started = 0;
        threads = 1;
    }
};

/// The engine's thread pool, looked up once on the main thread.
const Pool = struct {
    var asked = false;
    var obj: ?*anyopaque = null;
    var add_fn: gd.c.GDExtensionInterfaceWorkerThreadPoolAddNativeGroupTask = null;
    var wait_bind: gd.c.GDExtensionMethodBindPtr = null;
    var done_bind: gd.c.GDExtensionMethodBindPtr = null;
    var no_text: gd.String = .{};
    /// Helpers looking for work now (they count themselves out as they end).
    var awake: std.atomic.Value(usize) = .init(0);
    /// Set while the library lets go: helpers end at once.
    var stop: std.atomic.Value(bool) = .init(false);
    /// Groups handed to the pool and not yet let go (main thread only).
    var groups: [MOST]i64 = undefined;
    var groups_n: usize = 0;

    /// How many times a helper with nothing to do looks again before it ends
    /// (a pause hint each: some tens of microseconds in all, longer than the
    /// gap between two jobs of a tick, far shorter than a frame).
    const IDLE_SPINS: usize = 20_000;

    fn ready() bool {
        if (!asked) {
            asked = true;
            if (gd.get_proc == null) return false;
            var n = gd.name("WorkerThreadPool");
            obj = gd.proc(gd.c.GDExtensionInterfaceGlobalGetSingleton, "global_get_singleton").?(&n);
            add_fn = gd.proc(gd.c.GDExtensionInterfaceWorkerThreadPoolAddNativeGroupTask, "worker_thread_pool_add_native_group_task");
            // WorkerThreadPool.wait_for_group_task_completion(group_id: int) and
            // is_group_task_completed(group_id: int) -> bool (extension_api.json).
            wait_bind = gd.methodBind("WorkerThreadPool", "wait_for_group_task_completion", 1286410249);
            done_bind = gd.methodBind("WorkerThreadPool", "is_group_task_completed", 1116898809);
        }
        return obj != null and add_fn != null and wait_bind != null and done_bind != null;
    }

    /// Enough helpers awake for a job that may use `want` besides the caller.
    fn wake(want: usize) void {
        const now = awake.load(.acquire);
        if (now >= want) return;
        if (groups_n == groups.len) reap(true);
        const more = want - now;
        wakes +%= 1;
        _ = awake.fetchAdd(more, .acq_rel);
        const t: i32 = @intCast(more);
        groups[groups_n] = add_fn.?(obj, helper, null, t, t, 1, &no_text);
        groups_n += 1;
    }

    /// One helper: takes chunks while there are any, looks again for a while,
    /// then ends.
    fn helper(_: ?*anyopaque, _: u32) callconv(.c) void {
        var idle: usize = 0;
        while (idle < IDLE_SPINS and !stop.load(.monotonic)) {
            const got = Slot.work();
            if (got > 0) {
                _ = chunks_helpers.fetchAdd(got, .monotonic);
                idle = 0;
            } else {
                idle += 1;
                std.atomic.spinLoopHint();
            }
        }
        _ = awake.fetchSub(1, .acq_rel);
    }

    /// Lets go of the groups that are done (`all`: waits for every one).
    fn reap(all: bool) void {
        var kept: usize = 0;
        for (groups[0..groups_n]) |g| {
            var finished: u8 = 0;
            if (!all) {
                const args = [_]gd.c.GDExtensionConstTypePtr{&g};
                gd.callBind(done_bind, .{ .ptr = obj }, &args, &finished);
            }
            if (all or finished != 0) {
                const args = [_]gd.c.GDExtensionConstTypePtr{&g};
                gd.callBind(wait_bind, .{ .ptr = obj }, &args, null);
            } else {
                groups[kept] = g;
                kept += 1;
            }
        }
        groups_n = kept;
    }
};

/// Every helper ended and every group let go (main thread): before the world
/// is made anew.
pub fn quiet() void {
    if (comptime !storage.is_godot) return halt();
    if (!Pool.asked or Pool.obj == null) return;
    Pool.stop.store(true, .release);
    Pool.reap(true);
    Pool.stop.store(false, .release);
}

/// The library is being unloaded: helpers end and none is left running our
/// code. The engine is not called (its pool may be gone already): groups
/// not let go by now are the engine's to drop.
pub fn halt() void {
    if (comptime !storage.is_godot) {
        if (comptime can_thread) Workers.stop();
        return;
    }
    Pool.stop.store(true, .release);
    while (Pool.awake.load(.acquire) > 0) std.atomic.spinLoopHint();
    Pool.stop.store(false, .release);
}

test "standalone workers meet the caller inside a job, persist, and run nested jobs locally" {
    if (comptime storage.is_godot or !can_thread) return error.SkipZigTest;
    const Probe = struct {
        ready: [2]std.Io.Semaphore = @splat(.{}),
        ids: [2]std.Thread.Id = undefined,
        met: [2]bool = @splat(false),

        const Nested = struct {
            owner: std.Thread.Id,
            count: usize = 0,
            fn visit(self: *@This(), _: usize, _: usize, _: usize) void {
                if (std.Thread.getCurrentId() == self.owner) self.count += 1;
            }
        };

        fn visit(self: *@This(), c: usize, _: usize, _: usize) void {
            const io = std.testing.io;
            self.ids[c] = std.Thread.getCurrentId();
            self.ready[c].post(io);
            // A serial implementation must fail this check without hanging.
            self.ready[1 - c].waitTimeout(io, .{ .duration = .{ .raw = .fromSeconds(5), .clock = .awake } }) catch return;
            var nested = Nested{ .owner = self.ids[c] };
            each(&nested, CHUNK * 3, Nested.visit);
            self.met[c] = nested.count == 3;
        }
    };
    try start(std.testing.io, 2);
    defer halt();
    var previous: ?std.Thread.Id = null;
    for (0..3) |_| {
        var ctx: Probe = .{};
        each(&ctx, CHUNK + 1, Probe.visit);
        try std.testing.expect(ctx.met[0] and ctx.met[1]);
        try std.testing.expectEqual(std.Thread.getCurrentId(), ctx.ids[0]);
        try std.testing.expect(ctx.ids[1] != ctx.ids[0]);
        if (previous) |id| try std.testing.expectEqual(id, ctx.ids[1]);
        previous = ctx.ids[1];
    }
}

test "standalone dispatch visits each chunk once, with stable boundaries and counts" {
    if (comptime storage.is_godot or !can_thread) return error.SkipZigTest;
    const Probe = struct {
        n: usize,
        hits: [18]std.atomic.Value(u32) = @splat(.init(0)),
        fn visit(self: *@This(), c: usize, from: usize, to: usize) void {
            if (from != CHUNK * c or to != @min(self.n, from + CHUNK)) return;
            _ = self.hits[c].fetchAdd(1, .monotonic);
        }
    };
    defer halt();
    for ([_]usize{ 1, 2, 4, 1, 3 }) |count| {
        try start(std.testing.io, count);
        for (0..20) |_| {
            for ([_]usize{ 0, 1, CHUNK - 1, CHUNK, CHUNK + 1, CHUNK * 4, CHUNK * 17 + 3 }) |n| {
                var ctx = Probe{ .n = n };
                const before = chunks_helpers.load(.monotonic);
                const caller = chunks_caller;
                each(&ctx, n, Probe.visit);
                for (&ctx.hits, 0..) |*hits, c|
                    try std.testing.expectEqual(@as(u32, @intFromBool(c < chunks(n))), hits.load(.monotonic));
                const ran = chunks_helpers.load(.monotonic) - before;
                const active = @min(count, chunks(n));
                try std.testing.expect(ran >= active -| 1);
                try std.testing.expectEqual(if (active > 1) chunks(n) else 0, ran + (chunks_caller - caller));
            }
        }
    }
}

test "standalone partial startup joins spawned workers and permits restart" {
    try std.testing.expectError(error.InvalidThreadCount, start(std.testing.io, 0));
    try std.testing.expectError(error.InvalidThreadCount, start(std.testing.io, MOST + 1));
    if (comptime storage.is_godot or !can_thread) {
        try std.testing.expectError(error.ThreadsUnavailable, start(std.testing.io, 2));
        return;
    }
    const FailSecond = struct {
        fn launch(i: usize) std.Thread.SpawnError!std.Thread {
            if (i == 1) return error.SystemResources;
            return Workers.spawn(i);
        }
    };
    defer halt();
    try std.testing.expectError(error.SystemResources, Workers.configure(std.testing.io, 3, FailSecond.launch));
    try std.testing.expectEqual(0, Workers.started);
    try std.testing.expectEqual(1, threads);
    try start(std.testing.io, 3);
    try std.testing.expectEqual(2, Workers.started);
    quiet();
    halt();
    try std.testing.expectEqual(0, Workers.started);
    try std.testing.expectEqual(1, threads);
}
