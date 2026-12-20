//! What the autosave takes inside a frame, with and without the digest
//! (docs/perf/route-queue/README.md). Usage: checkpoint FILE.
const std = @import("std");
const park = @import("park");
const sim = @import("game/simulation/simulation.zig");
const format = @import("saves/format.zig");
const save = @import("saves/save.zig");
const print = std.debug.print;
fn now(io: std.Io) u64 {
    return @intCast(std.Io.Timestamp.now(io, .awake).toNanoseconds());
}
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const a = init.gpa;
    const io = init.io;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, args[1], a, .limited(format.max_bytes));
    defer a.free(bytes);
    const input = try format.Capture.parse(bytes);
    defer park.world.shutdown();
    try sim.loadMap(input, a);
    try park.jobs.start(io, 4);
    var s = try sim.Simulation.init(input, a);
    defer s.deinit();
    for (0..30) |_| try s.step();
    var sealed_ns: [7]u64 = undefined;
    var open_ns: [7]u64 = undefined;
    var seal_ns: [7]u64 = undefined;
    var same = true;
    var len: usize = 0;
    for (0..7) |i| {
        var t0 = now(io);
        const whole = try s.checkpoint(a);
        sealed_ns[i] = now(io) - t0;
        t0 = now(io);
        const open = try s.checkpointOpen(a);
        open_ns[i] = now(io) - t0;
        t0 = now(io);
        save.seal(open);
        seal_ns[i] = now(io) - t0;
        same = same and std.mem.eql(u8, whole, open);
        len = whole.len;
        a.free(whole);
        a.free(open);
    }
    std.mem.sort(u64, &sealed_ns, {}, std.sort.asc(u64));
    std.mem.sort(u64, &open_ns, {}, std.sort.asc(u64));
    std.mem.sort(u64, &seal_ns, {}, std.sort.asc(u64));
    print("CHECKPOINT bytes={d} in_frame_before_ms={d:.3} in_frame_after_ms={d:.3} seal_on_worker_ms={d:.3} identical={}\n", .{
        len, @as(f64, @floatFromInt(sealed_ns[3])) / 1e6, @as(f64, @floatFromInt(open_ns[3])) / 1e6, @as(f64, @floatFromInt(seal_ns[3])) / 1e6, same,
    });
}
