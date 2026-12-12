//! Jobs: a kernel's loop over rows, split into chunks that may run on several
//! threads (docs/perf-overhaul-plan.md, "Threads").
//!
//! The rules a body must keep, so that the same rows come out with one thread
//! or many:
//!  - a chunk writes only its own rows, or its own slice of an output;
//!  - anything shared (a kill, a purchase, two rows meeting) goes to a list
//!    of the chunk's own (index it by the chunk number) and is applied by the
//!    caller afterward, chunk by chunk, so in row order;
//!  - random numbers come from `rng.at(seed, id, tick, salt)`;
//!  - nothing of the engine's is touched.
//!
//! Phase 0: chunks run in order on the calling thread, which is also what
//! `threads` = 1 and `--deterministic` will always do. The pool (workstream H)
//! goes behind `each` without changing how it is called.

/// Rows a chunk. Fixed, so the chunks (and their lists) do not depend on the
/// number of threads.
pub const CHUNK: usize = 256;

/// Threads a job may use (Sim.threads). 1: on the calling thread, in order.
pub var threads: usize = 1;

/// How many chunks `n` rows make.
pub inline fn chunks(n: usize) usize {
    return (n + CHUNK - 1) / CHUNK;
}

/// Runs `body(ctx, chunk, from, to)` for every chunk of rows [0, n), and
/// returns when all are done.
pub fn each(ctx: anytype, n: usize, comptime body: fn (@TypeOf(ctx), usize, usize, usize) void) void {
    var chunk: usize = 0;
    var from: usize = 0;
    while (from < n) : (chunk += 1) {
        const to = @min(n, from + CHUNK);
        body(ctx, chunk, from, to);
        from = to;
    }
}
