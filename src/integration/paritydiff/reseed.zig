//! Change the run's random stream without altering the loaded island, buildings,
//! or initial animal rows. Call after `Simulation.init` so `outpost.validate`
//! still checks the island's original seed.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;

// Mirrors Sim.seed_of("research") in src/game/research/research.zig.
const pcg_increment = 1442695040888963407 * 2 + 1;
fn researchSeed(seed: u64) u64 {
    var buf: [40]u8 = undefined;
    const key = std.fmt.bufPrint(&buf, "research {d}", .{@as(i64, @bitCast(seed))}) catch unreachable;
    var h: u32 = 5381;
    for (key) |c| h = h *% 33 +% c;
    var pcg = std.Random.Pcg{ .s = pcg_increment + @as(u64, h), .i = pcg_increment };
    _ = pcg.random().int(u32);
    return pcg.s;
}

pub fn apply(s: *Simulation, seed: u64) void {
    park.world.get().seed = seed;
    s.input.seed = seed;
    if (s.research) |*st| st.r.stream = researchSeed(seed);
    s.forecast = null;
}

test "parity diff reseed changes future digest without altering initial island" {
    const t = std.testing;
    const island = @import("../../world/island.zig");
    const Catalog = @import("../catalog.zig").Catalog;
    const Capture = @import("../../saves/format.zig").Capture;
    const sim = @import("../../game/simulation/simulation.zig");
    defer park.world.shutdown();

    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    const created = try island.createMode(t.allocator, &data, 42, 128, .reserve);
    defer t.allocator.free(created.bytes);

    var digests: [3][32]u8 = undefined;
    const seeds = [_]u64{ 101, 102, 101 };
    for (seeds, 0..) |seed, pass| {
        park.world.reset();
        const cap = try Capture.parse(created.bytes);
        try sim.loadMap(cap, t.allocator);
        var s = try Simulation.init(cap, t.allocator);
        defer s.deinit();
        apply(&s, seed);
        try t.expectEqual(seed, park.world.get().seed);
        try t.expectEqual(seed, s.input.seed);
        try t.expectEqual(@as(?@TypeOf(s.forecast.?), null), s.forecast);
        for (0..30) |_| {
            try s.step();
            s.events.clear();
        }
        digests[pass] = try s.digest(t.allocator);
    }
    try t.expect(!std.mem.eql(u8, &digests[0], &digests[1]));
    try t.expectEqualSlices(u8, &digests[0], &digests[2]);
}
