const std = @import("std");
const park = @import("park");
const t = std.testing;
const woodland = @import("woodland.zig");
const plants = @import("wild_plants.zig");
const forest = @import("../../world/generation/forest.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Capture = @import("../../saves/format.zig").Capture;
const HZ = @import("../../integration/clock.zig").HZ;

const Island = struct {
    data: @import("../../integration/catalog.zig").Catalog,
    bytes: []u8,
    s: Simulation,

    fn open(self: *Island, seed: u64, n: u32, mode: anytype) !void {
        self.data = try .defaults(t.allocator);
        errdefer self.data.deinit();
        const made = try @import("../../world/island.zig").createMode(t.allocator, &self.data, seed, n, mode);
        errdefer t.allocator.free(made.bytes);
        self.bytes = made.bytes;
        self.s = try .init(try Capture.parse(made.bytes), t.allocator);
    }
    fn close(self: *Island) void {
        self.s.deinit();
        self.data.deinit();
        t.allocator.free(self.bytes);
        park.world.shutdown();
    }
    /// The woods and lakes alone, a second at a time.
    fn pass(self: *Island, seconds: usize) !void {
        const s = &self.s;
        for (0..seconds) |_| {
            s.time.tick += HZ;
            park.world.get().tick = s.time.tick;
            const b = &s.population.?.herd;
            b.kernel.pasture.clock += 1;
            try @import("../../world/lakes.zig").advance(s);
            plants.tend(s);
            try @import("wild_trees.zig").advance(s);
        }
    }
};

fn countRocks(s: *const Simulation) usize {
    var rocks: usize = 0;
    for (s.scenery.rows) |row| rocks += @intFromBool(row.kind == .rock);
    return rocks;
}

fn count(m: *const park.map.Map) usize {
    return m.tree.len - std.mem.countScalar(u8, m.tree, 0);
}

test "woods seed, grow and die for a year without filling the island, on few edits" {
    var land: Island = undefined;
    try land.open(7, 128, .reserve);
    defer land.close();
    const s = &land.s;
    const m = &park.world.get().map;
    const before = try t.allocator.dupe(u8, m.tree);
    defer t.allocator.free(before);
    const began = count(m);
    const rocks = countRocks(s);
    var alone: usize = 0;
    var last = s.input.graph_version;
    for (0..60) |_| {
        for (0..480) |_| {
            const drop = m.lake_drop;
            try land.pass(1);
            if (s.input.graph_version != last and m.lake_drop == drop) alone += 1;
            last = s.input.graph_version;
        }
        try t.expect(count(m) < began * 5 / 4 and count(m) > began / 2);
    }
    // No seedling comes up through a rock.
    try t.expectEqual(rocks, countRocks(s));
    // The lakes carry most changes. A day never takes two edits for trees.
    try t.expect(alone < 60);
    var came: usize = 0;
    var went: usize = 0;
    for (before, m.tree) |was, now| {
        came += @intFromBool(was == 0 and now != 0);
        went += @intFromBool(was != 0 and now == 0);
    }
    try t.expect(came > began / 10 and went > began / 10);
    // Each tree on the map is drawn once, in its own cell.
    var drawn: usize = 0;
    for (s.scenery.rows) |row| switch (row.kind) {
        .conifer, .cycad, .broadleaf, .giant => {
            const c = m.cellOf(row.x, row.z);
            try t.expect(m.treeAt(c.x, c.z) != 0);
            drawn += 1;
        },
        else => {},
    };
    try t.expectEqual(count(m), drawn);
}

test "woods go on the same after a save" {
    var land: Island = undefined;
    try land.open(42, 128, .reserve);
    defer land.close();
    try land.pass(17 * 480 + 77);
    const bytes = try land.s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    try land.pass(3 * 480);
    const expected = try land.s.digest(t.allocator);
    var again = Island{ .data = undefined, .bytes = undefined, .s = undefined };
    park.world.reset();
    const capture = try Capture.parse(bytes);
    try @import("../simulation/simulation.zig").loadMap(capture, t.allocator);
    again.s = try .init(capture, t.allocator);
    defer again.s.deinit();
    try again.pass(3 * 480);
    try t.expectEqual(expected, try again.s.digest(t.allocator));
}

test "a seedling comes up in tall grass, not where a herd grazes, and grows into a tree" {
    var land: Island = undefined;
    try land.open(7, 128, .reserve);
    defer land.close();
    const s = &land.s;
    const m = &park.world.get().map;
    const b = &s.population.?.herd;
    const grass = b.kernel.grass();
    const day = b.kernel.tune.Game_DAY_LENGTH;
    grass.clock = 100 * day;
    // Two bare places with nothing near them.
    var spots: [2]i32 = undefined;
    var found: usize = 0;
    for (m.tree, 0..) |_, i| {
        const x: i32 = @intCast(i % 128);
        const z: i32 = @intCast(i / 128);
        if (found == 2 or m.treeFraction(x, z, 4) > 0 or !@import("../../world/edit_scenery.zig").plantable(m, x, z) or
            m.cellHeight(x, z) - m.water_level < 1.2 or m.cellHeight(x, z) - m.water_level > 12) continue;
        if (found == 1 and @abs(@rem(spots[0], 128) - x) + @abs(@divTrunc(spots[0], 128) - z) < 12) continue;
        spots[found] = @intCast(i);
        found += 1;
    }
    try t.expectEqual(2, found);
    for (spots) |cell| try plants.update(b, .{ .cell = cell, .last = grass.clock - 13 * day, .leaves = 0, .fruit = 0, .stage = .seed });
    _ = grass.graze(park.animals.Ground.now(), @rem(spots[1], 128), @divTrunc(spots[1], 128), 0.8);
    s.time.tick = 480 * HZ;
    try woodland.advance(s);
    try t.expectEqual(park.map.TREE, m.tree[@intCast(spots[0])]);
    try t.expectEqual(0, m.tree[@intCast(spots[1])]);
    try t.expect(!plants.now(b, spots[1]).seed());
    const small = height(s, spots[0]);
    try t.expect(plants.now(b, spots[0]).stage == .sapling and small < 3);

    grass.clock += 21 * day;
    s.time.tick += 480 * HZ;
    try woodland.advance(s);
    try t.expect(plants.now(b, spots[0]).stage == .growing);
    try t.expectApproxEqRel(small * 5, height(s, spots[0]), 1e-3);
}

fn height(s: *const Simulation, cell: i32) f32 {
    const m = &park.world.get().map;
    for (s.scenery.rows) |row| {
        const c = m.cellOf(row.x, row.z);
        if (c.x == @rem(cell, m.n) and c.z == @divTrunc(cell, m.n)) return row.height;
    }
    return 0;
}

test "a sapling stripped bare dies where a grown tree lives" {
    var land: Island = undefined;
    try land.open(7, 128, .reserve);
    defer land.close();
    const b = &land.s.population.?.herd;
    const day = b.kernel.tune.Game_DAY_LENGTH;
    var worst: [2]f64 = @splat(0);
    for ([_]@FieldType(@import("../dinosaurs/ecology.zig").Plant, "stage"){ .sapling, .growing }, &worst) |stage, *strain| {
        b.kernel.pasture.clock = 0;
        var row = @import("../dinosaurs/ecology.zig").Plant{ .cell = 1, .leaves = 0, .fruit = 0.1, .stage = stage };
        while (b.kernel.pasture.clock < 12 * day) {
            b.kernel.pasture.clock += 1;
            plants.growth(b, &row);
            strain.* = @max(strain.*, row.strain);
        }
    }
    try t.expectEqual(1, worst[0]);
    try t.expect(worst[1] < 1);
}
