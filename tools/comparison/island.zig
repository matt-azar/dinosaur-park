//! Dump a playable map in the same layout as island.gd. Pass a seed,
//! size in cells and the path to a new binary survey, in that order.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const island = @import("src/world/island.zig");
const Capture = @import("src/saves/format.zig").Capture;
const Catalog = @import("src/integration/catalog.zig").Catalog;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 4) return error.ExpectedSeedSizeAndPath;
    const seed = try std.fmt.parseInt(u64, args[1], 10);
    const n = try std.fmt.parseInt(u32, args[2], 10);
    const a = init.gpa;
    var catalog = try Catalog.defaults(a);
    defer catalog.deinit();
    defer park.world.shutdown();
    try park.jobs.start(init.io, 1);
    const made = try island.create(a, &catalog, seed, n);
    defer a.free(made.bytes);
    var s = try sim.Simulation.init(try Capture.parse(made.bytes), a);
    defer s.deinit();
    const m = &park.world.get().map;
    if (m.n != n or m.field.cell != 2 or m.water_level != 0) return error.ScaleDrift;
    const vertices = std.mem.sliceAsBytes(m.field.heights);
    const buffer = try a.alloc(u8, vertices.len + n * n);
    defer a.free(buffer);
    @memcpy(buffer[0..vertices.len], vertices);
    const tags = buffer[vertices.len..];
    for (m.flags, m.sea, m.tree, tags) |flags, sea, tree, *tag| {
        tag.* = @intFromBool(flags & park.map.WATER != 0);
        if (sea != 0) tag.* |= 2;
        if (tree != 0) tag.* |= 4;
        if (tree == park.map.TREE_GIANT) tag.* |= 8;
    }
    for (s.scenery.rows) |row| {
        if (row.kind != .rock) continue;
        const c = m.cellOf(row.x, row.z);
        tags[@intCast(c.z * m.n + c.x)] |= 16;
    }
    var drift: f64 = 0;
    var z: u32 = 1;
    while (z < n) : (z += 5) {
        var x: u32 = 1;
        while (x < n) : (x += 5) {
            const at = m.heightAt(@floatFromInt(x * 2), @floatFromInt(z * 2));
            drift = @max(drift, @abs(at - m.field.heights[z * (n + 1) + x]));
        }
    }
    if (drift >= 0.001) return error.HeightDrift;
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[3], .data = buffer });
    std.debug.print("ISLAND cells={d} meters={d} landing=({d}, {d}) height_bytes={d} drift={d}\n", .{ n, n * 2, made.landing % n, made.landing / n, vertices.len, drift });
}
