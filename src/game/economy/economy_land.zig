//! Price the final landscape of one edit transaction. A brush that crosses
//! previous work, or two brushes touching the same corner, pays only once.
const std = @import("std");
const map = @import("park").map;
const Grid = @import("../../world/world_grid.zig").Grid;
const catalog = @import("../../integration/catalog.zig");
const Settings = catalog.Settings;
const decor = @import("../../world/edit_scenery.zig");
const fence = @import("../../world/edit_fence.zig");
const Row = @import("../../presentation/scenery.zig").Row;
const forest = @import("../../world/generation/forest.zig");

// scripts/world/bollards.gd, rocks.gd, gates.gd and ParkMap.FENCE_TYPES.
// The high fence costs three ordinary sections, a gate spans two leaves.
const bollard = 150;
const gate_rate = [_]u64{ 400, 1200 };
const high_ratio = 3;

pub fn upgradeCost(rate: u64) u64 {
    return (high_ratio - 1) * rate;
}

fn fenceCost(before_hp: []const f32, before_kind: []const u8, after_hp: []const f32, after_kind: []const u8, rate: u64, patches: *u64) u64 {
    var total: u64 = 0;
    for (before_hp, before_kind, after_hp, after_kind) |old, from, new, to| {
        if (new <= 0) continue;
        if (old != 0 and from == 0 and to == 1) {
            // FencePart.upgrade counts a destroyed ordinary section as
            // already paid for. The upgraded fence closes the gap now.
            total += upgradeCost(rate);
        } else if (old <= 0) {
            total += if (to == 0) rate else high_ratio * rate;
        } else if (old < new and from == to) {
            patches.* += 1;
        }
    }
    return total;
}

/// Merge the sorted keys of manual gates. Roads and tour tracks can also
/// open a gate without installing a player-built one. They incur no fee.
fn gateCost(before: *const Grid, after: *const Grid) !u64 {
    const n: usize = after.h.n;
    var old: usize = 0;
    var total: u64 = 0;
    for (after.hand) |key| {
        while (old < before.hand.len and before.hand[old] < key) old += 1;
        if (old < before.hand.len and before.hand[old] == key) continue;
        if (key < 0 or key >> 24 > 1) return error.InvalidGate;
        const vertical = key >> 24 == 1;
        const x: usize = @intCast(key & 0xfff);
        const z: usize = @intCast((key >> 12) & 0xfff);
        if (x > n or z > n or (if (vertical) z == n else x == n)) return error.InvalidGate;
        const kind = if (vertical) after.kind_v[z * (n + 1) + x] else after.kind_h[z * n + x];
        if (kind >= gate_rate.len) return error.InvalidGate;
        total += gate_rate[kind] / fence.gate_width;
    }
    return total;
}

/// MAP1 has no rock plane. Match earlier SCN1 rocks by cell, shape and
/// dimensions. A change in ground height alters only the rock's elevation.
fn sameRocks(grid: *const Grid, rows: []const Row, changes: []const decor.Change) !std.DynamicBitSet {
    var matched = try std.DynamicBitSet.initEmpty(grid.arena.child_allocator, changes.len);
    const n: usize = grid.h.n;
    const cell = grid.h.cell;
    for (rows) |row| {
        if (row.kind != .rock) continue;
        const x: usize = @intFromFloat(row.x / cell);
        const z: usize = @intFromFloat(row.z / cell);
        if (x >= n or z >= n) continue;
        const i = z * n + x;
        const change = changes[i];
        if (change.op != .rock or change.shape != row.variant or change.size >= 8 or change.shape >= decor.Rock.names.len) continue;
        // Width and depth use the fixed size ladder, independent of seed.
        const rock = forest.rockRow(0, n, cell, grid.heights, i, change.shape, change.size);
        if (row.width == rock.width and row.depth == rock.depth) matched.set(i);
    }
    return matched;
}

/// Use this when there is no prior scenery. Each surviving rock is new.
pub fn cost(before: *const Grid, after: *const Grid, changes: []const decor.Change, settings: *const Settings) !u64 {
    return costWithScenery(before, after, changes, settings, &.{});
}

/// Both grids have validated dimensions, at most 1024² cells. With all
/// rates widened before arithmetic, even u32 prices fit in a u64 total.
pub fn costWithScenery(before: *const Grid, after: *const Grid, changes: []const decor.Change, settings: *const Settings, rows: []const Row) !u64 {
    const quote = try invoice(before, after, changes, settings, rows);
    return quote.construction + quote.repairs;
}

pub const Invoice = struct {
    construction: u64 = 0,
    repairs: u64 = 0,
    patches: u64 = 0,

    pub fn pay(self: Invoice, s: *@import("../simulation/simulation.zig").Simulation, id: u64) void {
        if (self.construction != 0) s.economy.?.record(.{ .category = .construction, .amount = self.construction }, &s.events, s.time.tick, id);
        if (self.patches == 0) return;
        s.economy.?.record(.{ .category = .staff_work, .amount = self.repairs }, &s.events, s.time.tick, id);
        s.ops.stats.work_cost += self.repairs;
        s.ops.billed.patches += self.patches;
    }
};

pub fn invoice(before: *const Grid, after: *const Grid, changes: []const decor.Change, settings: *const Settings, rows: []const Row) !Invoice {
    var patches: u64 = 0;
    if (before.h.n != after.h.n or changes.len != after.water.len) return error.InvalidEditBounds;
    var total: u64 = 0;
    total += fenceCost(before.hp_h, before.kind_h, after.hp_h, after.kind_h, settings.cost_fence, &patches);
    total += fenceCost(before.hp_v, before.kind_v, after.hp_v, after.kind_v, settings.cost_fence, &patches);
    total += try gateCost(before, after);
    // Rectangular sculpting has no brush radius. Count changed vertices
    // directly so an arbitrary batch cannot pay for a single brush stroke.
    for (before.heights, after.heights, 0..) |a, b, index| {
        if (a == b) continue;
        if (after.bank_grades.get(index)) |bank| {
            if (bank.before == a and bank.after == b) continue;
        }
        total += settings.cost_terrain;
    }

    var old_rocks: ?std.DynamicBitSet = null;
    defer if (old_rocks) |*bits| bits.deinit();
    for (changes, 0..) |change, i| {
        // Charge the deck instead of its path, track or road. Stairs count
        // as deck. The road below a crossing is a separate improvement.
        const deck = after.bridge[i] & 3;
        if (after.bridge[i] != before.bridge[i]) {
            total += switch (deck) {
                0 => @as(u64, 0),
                map.BRIDGE_FOOT => settings.cost_footbridge,
                map.BRIDGE_ROAD => settings.cost_road_bridge,
                map.BRIDGE_TRACK => settings.cost_track_bridge,
                else => unreachable,
            };
        }
        if (deck != map.BRIDGE_FOOT and before.path[i] == 0 and after.path[i] != 0) total += settings.cost_path;
        if (deck != map.BRIDGE_ROAD and before.road[i] == 0 and after.road[i] != 0) total += settings.cost_road;
        if (deck != map.BRIDGE_TRACK and before.track[i] == 0 and after.track[i] != 0) total += settings.cost_track;
        if (before.bollard[i] == 0 and after.bollard[i] != 0) total += bollard;
        if (decor.covered(after, i)) continue;
        if (after.water[i] == 0 and before.tree[i] != after.tree[i]) {
            total += switch (after.tree[i]) {
                0 => @as(u64, 0),
                map.TREE => settings.cost_tree,
                map.TREE_GIANT => settings.cost_giant_tree,
                else => return error.InvalidTree,
            };
        }
        if (change.low == .plant and after.water[i] == 0) total += settings.cost_low_plant;
        if (change.op == .rock) {
            if (change.size >= decor.Rock.sizes or change.shape >= decor.Rock.names.len) return error.InvalidRock;
            if (rows.len != 0) {
                if (old_rocks == null) old_rocks = try sameRocks(after, rows, changes);
                if (old_rocks.?.isSet(i)) continue;
            }
            total += decor.Rock.cost(change.size);
        }
    }
    return .{ .construction = total, .patches = patches, .repairs = patches * settings.repair_cost };
}

const t = std.testing;
const road = @import("../../world/edit_transport.zig");
const land = @import("../../world/edit_ground.zig");
const side = 20;
const Scene = [side * side]decor.Change;

fn testGrid() !Grid {
    const g = try Grid.init(t.allocator, side, 2, 0);
    @memset(g.heights, 1);
    return g;
}

test "a path extension crosses a road, adds bollards and keeps only the surviving tour track" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    var settings = c.data().settings;
    var old = try testGrid();
    defer old.deinit();
    var g = try testGrid();
    defer g.deinit();
    for ([_]*Grid{ &old, &g }) |grid| try road.apply(grid, .path, 1, 4, 5, 1);
    const changes: Scene = @splat(.{});
    try road.apply(&g, .path, 3, 4, 12, 1);
    try road.apply(&g, .road, 7, 1, 4, 8);
    try road.apply(&g, .bollard, 1, 4, 1, 1);
    try road.apply(&g, .track, 5, 12, 8, 2);
    try road.apply(&g, .track, 9, 12, 6, 2);
    try t.expectEqual(9 * 15 + 32 * 25 + 150 + 20 * 30, try cost(&old, &g, &changes, &settings));
    settings.cost_track = 100_000_000;
    settings.cost_path = 100_000_000;
    settings.cost_road = 100_000_000;
    try t.expectEqual(6_100_000_150, try cost(&old, &g, &changes, &settings));
    try t.expectEqual(0, try cost(&g, &old, &changes, &settings));
    try t.expectError(error.InvalidEditBounds, cost(&old, &g, changes[1..], &settings));
}

test "water decks replace ordinary paving charges and an overpass keeps the new road below" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const settings = &c.data().settings;
    const changes: Scene = @splat(.{});
    for ([_]road.Tool{ .bridge_foot, .bridge_road, .bridge_track }, [_]usize{ 1, 4, 2 }, [_]u64{ 120, 200, 160 }, [_]u64{ 15, 25, 30 }) |tool, lanes, deck, bank| {
        var old = try testGrid();
        defer old.deinit();
        var g = try testGrid();
        defer g.deinit();
        for ([_]*Grid{ &old, &g }) |grid| {
            for (0..side + 1) |z| @memset(grid.heights[z * (side + 1) + 8 ..][0..4], -4);
            grid.updateWater();
        }
        try road.apply(&g, tool, 7, 4, 5, lanes);
        try t.expectEqual(lanes * (5 * deck + 2 * bank), try cost(&old, &g, &changes, settings));
        try t.expectEqual(0, try cost(&g, &g, &changes, settings));
        try t.expectEqual(0, try cost(&g, &old, &changes, settings));
    }
    var old = try testGrid();
    defer old.deinit();
    var g = try testGrid();
    defer g.deinit();
    try road.apply(&g, .road, 0, 7, side, 4);
    try road.apply(&g, .bridge_foot, 8, 7, 2, 4);
    try t.expectEqual(4 * side * 25 + 2 * (4 + 4) * 120, try cost(&old, &g, &changes, settings));
    try road.apply(&g, .remove_bridge, 8, 8, 1, 1);
    try t.expectEqual(4 * side * 25, try cost(&old, &g, &changes, settings));
}

test "a gate spans two leaves, opening is free, and an upgrade pays the difference" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const settings = &c.data().settings;
    const changes: Scene = @splat(.{});
    var old = try testGrid();
    defer old.deinit();
    var g = try testGrid();
    defer g.deinit();
    for ([_]*Grid{ &old, &g }) |grid| {
        try fence.apply(grid, .fence, .x, 2, 2, 6);
        try fence.apply(grid, .gate, .x, 4, 2, 2);
    }
    try fence.apply(&g, .open_gate, .x, 4, 2, 2);
    try t.expectEqual(0, try cost(&old, &g, &changes, settings));
    try fence.apply(&g, .gate, .x, 2, 2, 2);
    try fence.apply(&g, .high_fence, .x, 4, 2, 2);
    try fence.apply(&g, .fence, .z, 9, 11, 3);
    try fence.apply(&g, .high_fence, .z, 12, 11, 3);
    try fence.apply(&g, .gate, .z, 12, 11, 2);
    try t.expectEqual(400 + 2 * 120 + 3 * 60 + 3 * 180 + 1200, try cost(&old, &g, &changes, settings));
    try fence.apply(&g, .ungate, .z, 12, 11, 2);
    try t.expectEqual(400 + 2 * 120 + 3 * 60 + 3 * 180, try cost(&old, &g, &changes, settings));
    try t.expectEqual(0, try cost(&g, &old, &changes, settings));
}

test "overlapping and reverted terrain strokes only bill unique changed corners" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const settings = &c.data().settings;
    const changes: Scene = @splat(.{});
    var old = try testGrid();
    defer old.deinit();
    var g = try testGrid();
    defer g.deinit();
    try land.apply(&g, .raise, 2, 3, 3, 4, 0.5);
    try land.apply(&g, .raise, 4, 3, 2, 4, 0.5);
    try t.expectEqual(25 * 10, try cost(&old, &g, &changes, settings));
    try land.apply(&g, .level, 2, 3, 4, 4, 1);
    try t.expectEqual(0, try cost(&old, &g, &changes, settings));
}

test "only the final tree and rock survive overlapping placements, clearing and paving" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const settings = &c.data().settings;
    var changes: Scene = @splat(.{});
    var old = try testGrid();
    defer old.deinit();
    var g = try testGrid();
    defer g.deinit();
    old.tree[2 * side + 3] = map.TREE;
    try decor.apply(&g, &changes, .tree, 3, 2, 5, 1, 0, 0);
    try decor.apply(&g, &changes, .clear, 4, 2, 4, 1, 0, 0);
    try decor.apply(&g, &changes, .giant_tree, 4, 2, 1, 1, 0, 0);
    g.water[2 * side + 6] = 1;
    try decor.apply(&g, &changes, .rock, 6, 2, 1, 1, 3, 7);
    try decor.apply(&g, &changes, .rock, 7, 2, 1, 1, 2, 1);
    try decor.apply(&g, &changes, .rock, 8, 2, 1, 1, 0, 2);
    try decor.apply(&g, &changes, .tree, 9, 2, 2, 1, 0, 0);
    try road.apply(&g, .path, 8, 2, 2, 1);
    try t.expectEqual(150 + 160 + 40 + 25 + 30, try cost(&old, &g, &changes, settings));
    const existing = forest.rockRow(1234, side, 2, old.heights, 2 * side + 6, 3, 7);
    const smaller = forest.rockRow(1234, side, 2, old.heights, 2 * side + 7, 2, 0);
    try t.expectEqual(150 + 40 + 25 + 30, try costWithScenery(&old, &g, &changes, settings, &.{ existing, smaller }));
    changes[2 * side + 7].size = 8;
    try t.expectError(error.InvalidRock, costWithScenery(&old, &g, &changes, settings, &.{existing}));
}
